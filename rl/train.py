"""Continuous training loop: imitation warm start, then PPO self-play against a league.

Every episode is a real headless match. Checkpoints are written to the
checkpoint directory so training resumes after a restart.
"""

import argparse
import glob
import os
import random
import time
from pathlib import Path

import numpy as np
import torch
from torch import nn

from policy import OBS_SIZE, ActorCritic, load_state_compatible
from protocol import run_episode

ROOT = Path(__file__).resolve().parent.parent


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--project", default=os.environ.get("GODOT_PROJECT", str(ROOT / "voip-3d")))
    parser.add_argument("--checkpoints", default=os.environ.get("RL_CHECKPOINTS", str(ROOT / "rl" / "checkpoints")))
    parser.add_argument("--iterations", type=int, default=1000000, help="PPO iterations; training resumes from latest.pt")
    parser.add_argument("--episodes-per-iter", type=int, default=2)
    parser.add_argument("--minutes", type=int, default=5, help="Match length; the game accepts 5-90 in 5-minute steps")
    parser.add_argument("--scenario", default="match", choices=(
        "match", "empty_goal", "run_to_score_with_keeper",
        "pass_and_shoot_with_keeper", "3_vs_1_with_keeper"),
        help="Training situation; academy scenarios end on goal, turnover, stoppage or timeout")
    parser.add_argument("--bc-episodes", type=int, default=4)
    parser.add_argument("--bc-epochs", type=int, default=4)
    parser.add_argument("--eval-every", type=int, default=5)
    parser.add_argument("--eval-episodes", type=int, default=2)
    parser.add_argument("--league-size", type=int, default=8)
    parser.add_argument("--seed", type=int, default=1)
    return parser.parse_args()


class Transition:
    __slots__ = ("obs", "move", "sprint", "ball", "logp", "value", "reward", "done", "adv", "ret")

    def __init__(self, obs, move, sprint, ball, logp, value):
        self.obs = obs
        self.move = move
        self.sprint = sprint
        self.ball = ball
        self.logp = logp
        self.value = value
        self.reward = 0.0
        self.done = False
        self.adv = 0.0
        self.ret = 0.0


def load_checkpoint(path):
    return torch.load(path, map_location="cpu")


def save_checkpoint(path, net, **meta):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    torch.save({"model": net.state_dict(), **meta}, path)


def clip_move(value):
    return float(max(-1.0, min(1.0, value)))


def policy_actions(net, agents, deterministic, sink=None):
    """Return Godot actions for agents. Learner transitions are appended to sink (dict name -> Transition)."""
    names = list(agents)
    if not names:
        return {}
    obs = torch.tensor([agents[name]["o"] for name in names], dtype=torch.float32)
    with torch.no_grad():
        out = net.act(obs, deterministic=deterministic)
    actions = {}
    for index, name in enumerate(names):
        move = out["move"][index].tolist()
        sprint = int(out["sprint"][index].item())
        ball = int(out["ball"][index].item())
        actions[name] = {"m": [clip_move(move[0]), clip_move(move[1])], "s": sprint, "b": ball}
        if sink is not None and agents[name]["side"] == "learner":
            sink[name] = Transition(
                obs=agents[name]["o"],
                move=move,
                sprint=sprint,
                ball=ball,
                logp=float(out["logp"][index]),
                value=float(out["value"][index]),
            )
    return actions


def run_match(godot, project, minutes, learner, opponent, mode, on_step, scenario="match"):
    return run_episode(
        godot, project,
        learner=learner, opponent=opponent, mode=mode, minutes=minutes, on_step=on_step, scenario=scenario,
    )


def collect_rl_episode(net, opponents, args, learner, opponent):
    """Play one episode. Returns (trajectories, final_result)."""
    trajectories = {}
    finished_steps = []
    pending = {}
    opponent_net = random.choice(opponents) if opponent == "policy" and opponents else None
    if opponent == "policy" and opponent_net is None:
        opponent = "scripted"

    def on_step(agents, reward):
        nonlocal pending
        for name, transition in pending.items():
            transition.reward = reward
            if name not in agents and (args.scenario == "match" or not agents):
                transition.done = True
            trajectory_name = name if args.scenario == "match" else "academy"
            trajectories.setdefault(trajectory_name, []).append(transition)
        learner_agents = {name: a for name, a in agents.items() if a["side"] == "learner"}
        opponent_agents = {name: a for name, a in agents.items() if a["side"] != "learner"}
        pending = {}
        actions = policy_actions(net, learner_agents, False, sink=pending)
        if opponent_agents and opponent_net is not None:
            actions.update(policy_actions(opponent_net, opponent_agents, False))
        return actions

    result = run_match(args.godot, args.project, args.minutes, learner, opponent, "rl", on_step, args.scenario)
    for name, transition in pending.items():
        transition.reward = float(result["r"])
        transition.done = True
        trajectory_name = name if args.scenario == "match" else "academy"
        trajectories.setdefault(trajectory_name, []).append(transition)
    finished_steps.extend(trajectories.values())
    return finished_steps, result


def compute_advantages(trajectories, gamma=0.99, lam=0.95, bootstrap=None):
    batch = []
    for traj_index, steps in enumerate(trajectories):
        tail_value = 0.0 if bootstrap is None else bootstrap[traj_index]
        advantage = 0.0
        for index in reversed(range(len(steps))):
            step = steps[index]
            if step.done:
                next_value = 0.0
                advantage = 0.0
            elif index == len(steps) - 1:
                next_value = tail_value
                advantage = 0.0
            else:
                next_value = steps[index + 1].value
            delta = step.reward + gamma * next_value - step.value
            advantage = delta + gamma * lam * advantage
            step.adv = advantage
            step.ret = advantage + step.value
            batch.append(step)
    return batch


def ppo_update(net, optimizer, batch, epochs=4, minibatch=512, clip=0.2, value_coef=0.5, entropy_coef=0.01):
    if not batch:
        return {}
    obs = torch.tensor([t.obs for t in batch], dtype=torch.float32)
    move = torch.tensor([t.move for t in batch], dtype=torch.float32)
    sprint = torch.tensor([t.sprint for t in batch], dtype=torch.float32)
    ball = torch.tensor([t.ball for t in batch], dtype=torch.long)
    old_logp = torch.tensor([t.logp for t in batch], dtype=torch.float32)
    adv = torch.tensor([t.adv for t in batch], dtype=torch.float32)
    ret = torch.tensor([t.ret for t in batch], dtype=torch.float32)
    adv = (adv - adv.mean()) / (adv.std() + 1e-8)
    stats = {}
    for _ in range(epochs):
        order = torch.randperm(len(batch))
        for start in range(0, len(batch), minibatch):
            index = order[start:start + minibatch]
            logp, entropy, value = net.evaluate(obs[index], move[index], sprint[index], ball[index])
            ratio = torch.exp(logp - old_logp[index])
            surrogate = torch.min(ratio * adv[index], torch.clamp(ratio, 1 - clip, 1 + clip) * adv[index])
            value_loss = (value - ret[index]).pow(2).mean()
            loss = -surrogate.mean() + value_coef * value_loss - entropy_coef * entropy.mean()
            optimizer.zero_grad()
            loss.backward()
            nn.utils.clip_grad_norm_(net.parameters(), 0.5)
            optimizer.step()
            stats = {"policy_loss": float(-surrogate.mean().detach()), "value_loss": float(value_loss.detach())}
    return stats


def behavior_clone(net, optimizer, samples, epochs):
    if not samples:
        return {}
    obs = torch.tensor([s["o"] for s in samples], dtype=torch.float32)
    move = torch.tensor([s["m"] for s in samples], dtype=torch.float32)
    sprint = torch.tensor([float(s["s"]) for s in samples], dtype=torch.float32)
    ball = torch.tensor([int(s["b"]) for s in samples], dtype=torch.long)
    loss_value = 0.0
    for _ in range(epochs):
        order = torch.randperm(len(samples))
        for start in range(0, len(samples), 512):
            index = order[start:start + 512]
            move_mean, sprint_logit, ball_logits, _ = net(obs[index])
            loss = (
                nn.functional.mse_loss(move_mean, move[index])
                + nn.functional.binary_cross_entropy_with_logits(sprint_logit, sprint[index])
                + nn.functional.cross_entropy(ball_logits, ball[index])
            )
            optimizer.zero_grad()
            loss.backward()
            optimizer.step()
            loss_value = float(loss.detach())
    return {"bc_loss": loss_value, "samples": len(samples)}


def evaluate(net, args, episodes):
    """Mean goal difference for the learner against the scripted opponent (deterministic policy)."""
    margins = []
    for _ in range(episodes):
        learner = random.choice(["red", "blue"])
        result = run_match(
            args.godot, args.project, args.minutes, learner, "scripted", "rl",
            lambda agents, _reward: policy_actions(net, agents, True), args.scenario,
        )
        margin = result["red"] - result["blue"]
        margins.append(margin if learner == "red" else -margin)
    return float(np.mean(margins))


def main():
    args = parse_args()
    random.seed(args.seed)
    torch.manual_seed(args.seed)
    checkpoint_dir = Path(args.checkpoints)
    league_dir = checkpoint_dir / "league"
    latest_path = checkpoint_dir / "latest.pt"
    best_path = checkpoint_dir / "best.pt"

    net = ActorCritic()
    optimizer = torch.optim.Adam(net.parameters(), lr=3e-4)
    state = {"iteration": 0, "bc_done": False, "best_margin": -1e9}
    if latest_path.exists():
        checkpoint = load_checkpoint(latest_path)
        exact = load_state_compatible(net, checkpoint["model"])
        if exact:
            optimizer.load_state_dict(checkpoint["optimizer"])
        state.update({key: checkpoint[key] for key in state if key in checkpoint})
        print(f"Resumed from {latest_path} at iteration {state['iteration']}", flush=True)

    if not state["bc_done"]:
        samples = []
        for episode in range(args.bc_episodes):
            learner = "red" if episode % 2 == 0 else "blue"
            result = run_match(args.godot, args.project, args.minutes, learner, "scripted", "imitate", lambda _a, _r: {}, args.scenario)
            samples.extend(result.get("samples", []))
            print(f"Imitation episode {episode + 1}: {len(samples)} samples", flush=True)
        stats = behavior_clone(net, optimizer, samples, args.bc_epochs)
        print(f"Behavior cloning done: {stats}", flush=True)
        state["bc_done"] = True
        save_checkpoint(latest_path, net, optimizer=optimizer.state_dict(), **state)

    for _ in range(args.iterations):
        started = time.time()
        iteration = state["iteration"] + 1
        league = sorted(glob.glob(str(league_dir / "snapshot_*.pt")))
        opponents = []
        for path in league[-args.league_size:]:
            snapshot = ActorCritic()
            snapshot.load_state_dict(load_checkpoint(path)["model"])
            snapshot.eval()
            opponents.append(snapshot)

        trajectories = []
        margins = []
        outcomes = {}
        for _episode in range(args.episodes_per_iter):
            learner = random.choice(["red", "blue"])
            opponent = "policy" if args.scenario == "match" and opponents and random.random() < 0.5 else "scripted"
            steps, result = collect_rl_episode(net, opponents, args, learner, opponent)
            trajectories.extend(steps)
            if args.scenario != "match":
                outcome = result["outcome"]
                outcomes[outcome] = outcomes.get(outcome, 0) + 1
            margin = result["red"] - result["blue"]
            margins.append(margin if learner == "red" else -margin)

        batch = compute_advantages(trajectories)
        stats = ppo_update(net, optimizer, batch)
        state["iteration"] = iteration
        save_checkpoint(latest_path, net, optimizer=optimizer.state_dict(), **state)
        save_checkpoint(league_dir / f"snapshot_{iteration:06d}.pt", net)
        for old in sorted(glob.glob(str(league_dir / "snapshot_*.pt")))[:-args.league_size * 4]:
            os.remove(old)

        message = (
            f"iter {iteration}: transitions={len(batch)} mean_margin={np.mean(margins):+.2f} "
            f"stats={stats} seconds={time.time() - started:.1f}"
        )
        if outcomes:
            message += f" outcomes={outcomes}"
        if args.eval_every > 0 and iteration % args.eval_every == 0:
            margin = evaluate(net, args, args.eval_episodes)
            message += f" eval_vs_scripted={margin:+.2f}"
            if margin >= state["best_margin"]:
                state["best_margin"] = margin
                save_checkpoint(best_path, net, iteration=iteration, best_margin=margin)
                message += " (new best)"
        save_checkpoint(latest_path, net, optimizer=optimizer.state_dict(), **state)
        print(message, flush=True)


if __name__ == "__main__":
    main()
