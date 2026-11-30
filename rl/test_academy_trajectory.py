import unittest
from types import SimpleNamespace
from unittest.mock import patch

from policy import ActorCritic, OBS_SIZE
from train import collect_rl_episode


class AcademyTrajectoryTest(unittest.TestCase):
    def test_control_transfer_keeps_one_trajectory(self):
        args = SimpleNamespace(
            godot="godot", project="project", minutes=5, scenario="pass_and_shoot_with_keeper"
        )

        def fake_match(_godot, _project, _minutes, _learner, _opponent, _mode, on_step, _scenario):
            on_step({"first": {"o": [0.0] * OBS_SIZE, "side": "learner"}}, 0.0)
            on_step({"receiver": {"o": [0.0] * OBS_SIZE, "side": "learner"}}, 0.5)
            return {"r": 1.0, "red": 1, "blue": 0}

        with patch("train.run_match", side_effect=fake_match):
            trajectories, _ = collect_rl_episode(ActorCritic(), [], args, "red", "scripted")

        self.assertEqual(len(trajectories), 1)
        self.assertEqual(len(trajectories[0]), 2)
        self.assertFalse(trajectories[0][0].done)
        self.assertEqual(trajectories[0][0].reward, 0.5)
        self.assertTrue(trajectories[0][1].done)
        self.assertEqual(trajectories[0][1].reward, 1.0)


if __name__ == "__main__":
    unittest.main()
