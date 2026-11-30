"""Runs one headless Godot match and exchanges newline-delimited JSON with it."""

import json
import os
import socket
import subprocess
import tempfile


def run_episode(godot_bin, project_dir, *, learner, opponent, mode, minutes, on_step, timeout=900,
                scenario="match"):
    """Run one match. on_step(agents, reward) returns actions for the agents Godot asks about.

    Returns the final "done" message from Godot.
    """
    listener = socket.create_server(("127.0.0.1", 0))
    listener.settimeout(120)
    port = listener.getsockname()[1]
    command = [
        godot_bin,
        "--headless",
        "--fixed-fps", "60",
        "--path", project_dir,
        "-s", "res://rl_training/rl_runner.gd",
        "--",
        f"--port={port}",
        f"--learner={learner}",
        f"--opponent={opponent}",
        f"--mode={mode}",
        f"--minutes={minutes}",
        f"--scenario={scenario}",
    ]
    log = tempfile.NamedTemporaryFile(mode="w+", suffix=".log", delete=False)
    process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT)
    try:
        connection, _ = listener.accept()
    except OSError:
        process.kill()
        raise RuntimeError("Godot did not connect. Log: " + _tail(log.name))
    finally:
        listener.close()

    result = None
    connection.settimeout(timeout)
    reader = connection.makefile("r", encoding="utf-8")
    writer = connection.makefile("w", encoding="utf-8")
    try:
        while True:
            line = reader.readline()
            if not line:
                raise RuntimeError("Godot closed the connection early. Log: " + _tail(log.name))
            message = json.loads(line)
            if message["type"] == "done":
                result = message
                break
            actions = on_step(message["agents"], float(message["r"]))
            writer.write(json.dumps({"a": actions}) + "\n")
            writer.flush()
    finally:
        writer.close()
        reader.close()
        connection.close()
        try:
            process.wait(timeout=120)
        except subprocess.TimeoutExpired:
            process.kill()
        log.close()

    if process.returncode != 0 or result is None:
        raise RuntimeError(f"Godot episode failed (exit {process.returncode}). Log: {_tail(log.name)}")
    os.unlink(log.name)
    return result


def _tail(path, lines=30):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return "".join(handle.readlines()[-lines:])
