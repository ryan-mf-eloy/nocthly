#!/usr/bin/env python3
"""Stands in for a command-line app: replays a transcript and records what it was given.

Installed in a temporary folder as `claude`, `codex` or `agy`, next to its transcripts:
  <name>.version, <name>.status   for the version and sign-in commands
  <name>.1, <name>.2, ...         for each run, in order; the last one repeats

A transcript has one step per line:
  > {json}   read a line and check that it contains this; `{{id}}` in later lines is its id
  < text     write a line; it does not need to be JSON
  ! text     write a line to the error output
  ~ 50       wait, in milliseconds
  = 3        exit with this status
  * 200000   write this many bytes of output lines without waiting
  ...        wait until interrupted, recording the signal
"""
import json
import os
import signal
import sys
import time

here = os.path.dirname(os.path.realpath(__file__))
name = os.path.basename(sys.argv[0])
arguments = sys.argv[1:]


def path(suffix):
    return os.path.join(here, f"{name}.{suffix}")


def choose():
    if arguments == ["--version"]:
        return "version"
    if arguments in (["auth", "status"], ["login", "--status"]):
        return "status"
    run = 1
    while os.path.exists(path(f"{run}.log")):
        run += 1
    return str(run)


kind = choose()
log = open(path(f"{kind}.log"), "a", buffering=1)


def record(entry, value):
    log.write(json.dumps({entry: value}) + "\n")


def contains(actual, expected):
    if isinstance(expected, dict):
        return isinstance(actual, dict) and all(k in actual and contains(actual[k], v) for k, v in expected.items())
    if isinstance(expected, list):
        return isinstance(actual, list) and len(actual) == len(expected) and all(map(contains, actual, expected))
    return actual == expected


def fail(message):
    sys.stderr.write(f"fake {name}: {message}\n")
    sys.stderr.flush()
    os._exit(97)


def on_signal(number, _):
    record("signal", signal.Signals(number).name)
    os._exit(128 + number)


signal.signal(signal.SIGINT, on_signal)
signal.signal(signal.SIGTERM, on_signal)

record("arguments", arguments)
record("environment", dict(os.environ))
record("folder", os.getcwd())
for index, argument in enumerate(arguments[:-1]):
    if argument in ("--system-prompt-file", "--mcp-config"):
        file = arguments[index + 1]
        record(argument, {"text": open(file).read(), "mode": oct(os.stat(file).st_mode & 0o777), "path": file})

script = kind
while not os.path.exists(path(script)):
    if not script.isdigit() or int(script) <= 1:
        fail(f"no transcript for {arguments}")
    script = str(int(script) - 1)

last_id = None
for step in open(path(script), encoding="utf-8"):
    step = step.rstrip("\n")
    if not step or step.startswith("#"):
        continue
    if step == "...":
        while True:
            time.sleep(1)
    action, value = step[0], step[2:].replace("{{id}}", json.dumps(last_id))
    if action == ">":
        line = sys.stdin.readline()
        if not line:
            fail(f"input ended, expected {value}")
        message = json.loads(line)
        record("input", message)
        if not contains(message, json.loads(value)):
            fail(f"expected {value}\ngot {line}")
        if "method" in message and "id" in message:
            last_id = message["id"]
    elif action == "<":
        sys.stdout.write(value + "\n")
        sys.stdout.flush()
    elif action == "!":
        sys.stderr.write(value + "\n")
        sys.stderr.flush()
    elif action == "~":
        time.sleep(int(value) / 1000)
    elif action == "=":
        sys.exit(int(value))
    elif action == "*":
        written = 0
        while written < int(value):
            written += sys.stdout.write("x" * 99 + "\n")
        sys.stdout.flush()
    else:
        fail(f"unknown step {step}")

# The real programs end when their input does.
for line in sys.stdin:
    record("input", json.loads(line))
