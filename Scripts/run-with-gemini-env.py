#!/usr/bin/env python3
"""Launch an installed Debug simulator build using the repository's local key."""
import os
from pathlib import Path
import subprocess
import sys


def read_key(path):
    # Read data only; never execute the env file as shell code.
    values = [line.partition("=")[2].strip() for line in path.read_text().splitlines()
              if line.strip().startswith("GEMINI_API_KEY=")]
    if len(values) != 1 or not values[0] or any(c.isspace() for c in values[0]):
        raise ValueError("Set one nonempty GEMINI_API_KEY in .env, without quotes or spaces.")
    if values[0].startswith(("'", '"')) or values[0].endswith(("'", '"')):
        raise ValueError("Enter GEMINI_API_KEY without quotes.")
    return values[0]


def main():
    path = Path(__file__).resolve().parent.parent / ".env"
    try:
        key = read_key(path)
    except (OSError, ValueError) as error:
        print("Unable to read Gemini configuration: " + str(error), file=sys.stderr)
        return 1
    environment = dict(os.environ, SIMCTL_CHILD_GEMINI_API_KEY=key)
    # Pass credentials only in the child environment, never command arguments.
    return subprocess.run([
        "xcrun", "simctl", "launch", "--terminate-running-process",
        sys.argv[1] if len(sys.argv) > 1 else "booted", "com.alilui.animebox"
    ], env=environment, check=False).returncode


if __name__ == "__main__":
    sys.exit(main())
