"""Exercise academy episodes through the real Godot match and TCP bridge."""

import os
from pathlib import Path

from protocol import run_episode


ROOT = Path(__file__).resolve().parent.parent
SCENARIOS = (
    "empty_goal",
    "run_to_score_with_keeper",
    "pass_and_shoot_with_keeper",
    "3_vs_1_with_keeper",
)


def episode(scenario, team, ball_action):
    seen = []

    def act(agents, _reward):
        assert len(agents) == 1, f"Expected one controlled attacker, got {len(agents)}"
        for agent in agents.values():
            assert agent["side"] == "learner"
            assert len(agent["o"]) == 32
            if scenario == "empty_goal":
                assert all(abs(agent["o"][index]) <= 1.0 for index in (17, 18, 20, 21)), agent["o"]
        seen.append(agents)
        return {name: {"m": [0.0, 0.0], "s": 0, "b": ball_action} for name in agents}

    result = run_episode(
        os.environ.get("GODOT_BIN", "godot"),
        os.environ.get("GODOT_PROJECT", str(ROOT / "voip-3d")),
        learner=team,
        opponent="scripted",
        mode="rl",
        minutes=5,
        scenario=scenario,
        on_step=act,
    )
    assert seen, f"No policy decisions in {scenario} ({team})"
    return result


def passing_episode(team):
    initial = None
    received = False

    def act(agents, _reward):
        nonlocal initial, received
        assert len(agents) == 1
        name, agent = next(iter(agents.items()))
        obs = agent["o"]
        first = initial is None
        if first:
            initial = name
        if name != initial and obs[11] == 1.0:
            received = True
        dx, dz = obs[6], obs[7]
        distance = max((dx * dx + dz * dz) ** 0.5, 0.001)
        return {name: {"m": [dx / distance, dz / distance], "s": 1, "b": 1 if first else 0}}

    run_episode(
        os.environ.get("GODOT_BIN", "godot"),
        os.environ.get("GODOT_PROJECT", str(ROOT / "voip-3d")),
        learner=team,
        opponent="scripted",
        mode="rl",
        minutes=5,
        scenario="pass_and_shoot_with_keeper",
        on_step=act,
    )
    assert received, f"The {team} receiver never took possession after the pass"


def main():
    for team in ("red", "blue"):
        idle = episode("empty_goal", team, 0)
        assert idle["outcome"] == "timeout", idle
        assert idle["red"] == idle["blue"] == 0, idle
        shot = episode("empty_goal", team, 2)
        assert shot["outcome"] == "goal", shot
        assert shot[team] == 1, shot
        assert shot["r"] > 0.0, shot
        for scenario in SCENARIOS[1:]:
            result = episode(scenario, team, 2)
            assert result["outcome"] in ("goal", "goal_conceded", "possession_lost", "stoppage", "timeout"), result
            print(f"PASS {scenario} {team}: {result['outcome']}", flush=True)
        passing_episode(team)
        print(f"PASS pass reception {team}", flush=True)
        print(f"PASS empty_goal {team}: idle and shot", flush=True)


if __name__ == "__main__":
    main()
