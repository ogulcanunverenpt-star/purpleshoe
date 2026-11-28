"""Actor-critic policy shared by the learner and league opponents."""

import torch
from torch import nn
from torch.distributions import Bernoulli, Categorical, Normal

OBS_SIZE = 32
NUM_BALL_ACTIONS = 7


def load_state_compatible(net: nn.Module, state: dict) -> bool:
    """Load a checkpoint even when the action head grew. Returns True if every tensor matched exactly."""
    own = net.state_dict()
    exact = True
    for name, tensor in state.items():
        if name not in own:
            continue
        if own[name].shape == tensor.shape:
            own[name] = tensor.clone()
        else:
            exact = False
            rows = min(own[name].shape[0], tensor.shape[0])
            own[name][:rows] = tensor[:rows]
    net.load_state_dict(own)
    return exact


class ActorCritic(nn.Module):
    def __init__(self, hidden: int = 128):
        super().__init__()
        self.body = nn.Sequential(
            nn.Linear(OBS_SIZE, hidden),
            nn.Tanh(),
            nn.Linear(hidden, hidden),
            nn.Tanh(),
        )
        self.move_mean = nn.Linear(hidden, 2)
        self.move_log_std = nn.Parameter(torch.full((2,), -0.5))
        self.sprint_logit = nn.Linear(hidden, 1)
        self.ball_logits = nn.Linear(hidden, NUM_BALL_ACTIONS)
        self.value = nn.Linear(hidden, 1)

    def forward(self, obs: torch.Tensor):
        hidden = self.body(obs)
        return (
            self.move_mean(hidden),
            self.sprint_logit(hidden).squeeze(-1),
            self.ball_logits(hidden),
            self.value(hidden).squeeze(-1),
        )

    def act(self, obs: torch.Tensor, deterministic: bool = False):
        mean, sprint_logit, ball_logits, value = self(obs)
        std = self.move_log_std.exp().expand_as(mean)
        normal = Normal(mean, std)
        bernoulli = Bernoulli(logits=sprint_logit)
        categorical = Categorical(logits=ball_logits)
        if deterministic:
            move = mean
            sprint = (sprint_logit > 0).float()
        else:
            move = normal.sample()
            sprint = bernoulli.sample()
        # Ball actions are always sampled: argmax never picks shots, so the policy would never explore them.
        ball = categorical.sample()
        logp = normal.log_prob(move).sum(-1) + bernoulli.log_prob(sprint) + categorical.log_prob(ball)
        return {"move": move, "sprint": sprint, "ball": ball, "logp": logp, "value": value}

    def evaluate(self, obs: torch.Tensor, move: torch.Tensor, sprint: torch.Tensor, ball: torch.Tensor):
        mean, sprint_logit, ball_logits, value = self(obs)
        std = self.move_log_std.exp().expand_as(mean)
        normal = Normal(mean, std)
        bernoulli = Bernoulli(logits=sprint_logit)
        categorical = Categorical(logits=ball_logits)
        logp = normal.log_prob(move).sum(-1) + bernoulli.log_prob(sprint) + categorical.log_prob(ball)
        entropy = normal.entropy().sum(-1) + bernoulli.entropy() + categorical.entropy()
        return logp, entropy, value
