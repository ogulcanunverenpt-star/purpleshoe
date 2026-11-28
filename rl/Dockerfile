# Headless RL training image: Godot 4.7 (headless) + Python with CPU-only PyTorch.
# Build from the repository root so the Godot project in voip-3d/ is in context:
#   docker build -f rl/Dockerfile -t purpleshoe-rl .
# Smoke test (runs the real match controller headless with AI players):
#   docker run --rm purpleshoe-rl

FROM python:3.12-slim-bookworm

ARG GODOT_VERSION=4.7-stable

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 \
    && curl -fsSL -o /tmp/godot.zip \
       "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip" \
    && unzip -q /tmp/godot.zip -d /opt/godot \
    && mv "/opt/godot/Godot_v${GODOT_VERSION}_linux.x86_64" /usr/local/bin/godot \
    && chmod 755 /usr/local/bin/godot \
    && rm -rf /tmp/godot.zip /var/lib/apt/lists/*

WORKDIR /app

# Single dependency install step: CPU torch + numpy.
COPY rl/requirements.txt ./rl/requirements.txt
RUN pip install --no-cache-dir -r rl/requirements.txt

COPY voip-3d ./voip-3d
COPY rl ./rl

# Import project assets once at build time so the first run does not pay for it.
RUN godot --headless --path /app/voip-3d --import

RUN useradd --create-home --uid 1000 trainer \
    && mkdir -p /app/checkpoints \
    && chown -R trainer:trainer /app
USER trainer

ENV GODOT_BIN=/usr/local/bin/godot \
    GODOT_PROJECT=/app/voip-3d \
    RL_CHECKPOINTS=/app/checkpoints \
    PYTHONUNBUFFERED=1

VOLUME ["/app/checkpoints"]

CMD ["python", "rl/smoke_test.py"]
