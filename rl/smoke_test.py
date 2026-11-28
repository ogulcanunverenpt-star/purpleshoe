"""End-to-end check: one imitation episode and one RL episode against real headless Godot."""

import os
import sys

from policy import OBS_SIZE, ActorCritic
from protocol import run_episode
from train import ROOT, policy_actions


def main():
    godot = os.environ.get("GODOT_BIN", "godot")
    project = os.environ.get("GODOT_PROJECT", str(ROOT / "voip-3d"))

    imitate = run_episode(godot, project, learner="red", opponent="scripted", mode="imitate", minutes=5,
                          on_step=lambda _a, _r: {})
    samples = imitate.get("samples", [])
    if not samples:
        print("FAIL imitation produced no samples", flush=True)
        return 1
    if len(samples[0]["o"]) != OBS_SIZE:
        print(f"FAIL observation size {len(samples[0]['o'])} != {OBS_SIZE}", flush=True)
        return 1
    print(f"PASS imitation samples={len(samples)}", flush=True)

    net = ActorCritic()
    steps = {"count": 0}

    def on_step(agents, _reward):
        steps["count"] += 1
        return policy_actions(net, agents, False)

    rl = run_episode(godot, project, learner="red", opponent="scripted", mode="rl", minutes=5, on_step=on_step)
    if steps["count"] == 0:
        print("FAIL RL episode produced no steps", flush=True)
        return 1
    print(f"PASS rl steps={steps['count']} score={rl['red']}-{rl['blue']}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
