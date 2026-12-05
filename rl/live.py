"""Long-running trainer that learns from real matches.

The Godot game server (see voip-3d/world.gd) opens one TCP connection per match
using RL_TRAINER_PORT (default 7777). This process answers each step with actions and,
after enough transitions have been collected, runs a PPO update. It keeps
listening between matches, so learning continues as long as games are played.

    python rl/live.py --port 7777 --checkpoints rl/checkpoints
"""

import argparse
import json
import os
import socketserver
import sys
import threading
from pathlib import Path

import torch

sys.path.insert(0, str(Path(__file__).resolve().parent))

from torch.distributions import Categorical

from policy import ActorCritic, load_state_compatible  # noqa: E402
from train import ROOT, compute_advantages, load_checkpoint, policy_actions, ppo_update, save_checkpoint  # noqa: E402


class LiveTrainer:
    def __init__(self, checkpoint_dir, batch_transitions, seed, deterministic=False, flush_transitions=1024):
        torch.manual_seed(seed)
        self.deterministic = deterministic
        self.flush_transitions = flush_transitions
        self.checkpoint_dir = Path(checkpoint_dir)
        self.league_dir = self.checkpoint_dir / "league"
        self.latest_path = self.checkpoint_dir / "latest.pt"
        self.batch_transitions = batch_transitions
        self.lock = threading.Lock()
        self.net = ActorCritic()
        self.optimizer = torch.optim.Adam(self.net.parameters(), lr=3e-4)
        self.iteration = 0
        self.episodes = 0
        self.buffer = []
        self.buffer_size = 0
        if self.latest_path.exists():
            checkpoint = load_checkpoint(self.latest_path)
            exact = load_state_compatible(self.net, checkpoint["model"])
            if exact and "optimizer" in checkpoint:
                self.optimizer.load_state_dict(checkpoint["optimizer"])
            elif not exact:
                print("Action head grew; optimizer state reset", flush=True)
            self.iteration = int(checkpoint.get("iteration", 0))
            print(f"Loaded {self.latest_path} at iteration {self.iteration}", flush=True)

    def add_episode(self, trajectories, result):
        with self.lock:
            self.episodes += 1
            steps = [trajectory for trajectory in trajectories if trajectory]
            self.buffer.extend(steps)
            self.buffer_size += sum(len(trajectory) for trajectory in steps)
            print(
                f"episode {self.episodes}: red={result.get('red')} blue={result.get('blue')} "
                f"total_reward={result.get('r', 0.0):+.2f} buffer={self.buffer_size}",
                flush=True,
            )
            if self.buffer_size >= self.batch_transitions:
                self._update()

    def add_partial(self, trajectories, bootstrap):
        """Learn mid-match from unfinished trajectories, bootstrapping with the current value estimate."""
        with self.lock:
            batch = compute_advantages(trajectories, bootstrap=bootstrap)
            if batch:
                self._train(batch)

    def relabel_ball(self, transition, executed):
        """Re-score the ball head for the action the bridge actually executed (e.g. a forced shot)."""
        if executed == transition.ball:
            return
        with self.lock:
            obs = torch.tensor([transition.obs], dtype=torch.float32)
            with torch.no_grad():
                _, _, ball_logits, _ = self.net(obs)
            dist = Categorical(logits=ball_logits)
            old = dist.log_prob(torch.tensor([transition.ball])).item()
            new = dist.log_prob(torch.tensor([executed])).item()
        transition.logp += new - old
        transition.ball = executed

    def _update(self):
        batch = compute_advantages(self.buffer)
        self.buffer = []
        self.buffer_size = 0
        if batch:
            self._train(batch)

    def _train(self, batch):
        stats = ppo_update(self.net, self.optimizer, batch)
        self.iteration += 1
        state = {"iteration": self.iteration}
        save_checkpoint(self.latest_path, self.net, optimizer=self.optimizer.state_dict(), **state)
        self.league_dir.mkdir(parents=True, exist_ok=True)
        save_checkpoint(self.league_dir / f"snapshot_{self.iteration:06d}.pt", self.net)
        print(f"update {self.iteration}: transitions={len(batch)} stats={stats}", flush=True)

    def act(self, agents):
        with self.lock:
            sink = {}
            actions = policy_actions(self.net, agents, self.deterministic, sink=sink)
        return actions, sink


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        trainer = self.server.trainer
        episode = {}
        pending = {}
        team_reward = 0.0
        print(f"Match connected from {self.client_address[0]}:{self.client_address[1]}", flush=True)
        for raw in self.rfile:
            message = json.loads(raw)
            kind = message.get("type")
            if kind == "step":
                reward = float(message["r"])
                team_reward += reward
                agents = message["agents"]
                for name, transition in pending.items():
                    executed = agents.get(name, {}).get("x")
                    if executed is not None:
                        trainer.relabel_ball(transition, int(executed))
                    transition.reward = reward
                    episode.setdefault(name, []).append(transition)
                learner = {name: a for name, a in agents.items() if a["side"] == "learner"}
                actions, pending = trainer.act(learner)
                self.wfile.write((json.dumps({"a": actions}) + "\n").encode())
                self.wfile.flush()
                if sum(len(steps) for steps in episode.values()) >= trainer.flush_transitions:
                    names = list(episode)
                    bootstrap = [pending[name].value if name in pending else 0.0 for name in names]
                    trainer.add_partial([episode[name] for name in names], bootstrap)
                    episode = {}
            elif kind == "done":
                reward = float(message["r"])
                for name, transition in pending.items():
                    transition.reward = reward
                    transition.done = True
                    episode.setdefault(name, []).append(transition)
                pending = {}
                result = {key: message.get(key) for key in ("red", "blue")}
                result["r"] = team_reward + reward
                trainer.add_episode(list(episode.values()), result)
                return


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=int(os.environ.get("RL_TRAINER_PORT", "7777")))
    parser.add_argument("--checkpoints", default=os.environ.get("RL_CHECKPOINTS", str(ROOT / "rl" / "checkpoints")))
    parser.add_argument("--batch-transitions", type=int, default=4096, help="Transitions collected before each PPO update")
    parser.add_argument("--flush-transitions", type=int, default=1024,
                        help="Mid-match transitions collected before a PPO update, so learning happens during the match")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--deterministic", action="store_true",
                        help="Use mean movement. Ball actions are always sampled so shots and passes keep being explored.")
    return parser.parse_args()


def main():
    args = parse_args()
    trainer = LiveTrainer(args.checkpoints, args.batch_transitions, args.seed, args.deterministic, args.flush_transitions)
    server = socketserver.ThreadingTCPServer((args.host, args.port), Handler)
    server.daemon_threads = True
    server.allow_reuse_address = True
    server.trainer = trainer
    print(f"Listening for matches on {args.host}:{args.port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("Stopping trainer", flush=True)
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
