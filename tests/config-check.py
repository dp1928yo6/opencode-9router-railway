#!/usr/bin/env python3
"""Validate the config files this repo ships.

The OpenCode config is JSON with // line comments, so plain json.loads
cannot read it; everything after the comment lines is valid JSON.
"""

import json
import pathlib

import yaml

ROOT = pathlib.Path(__file__).resolve().parent.parent


def strip_jsonc(text):
    return "\n".join(
        line for line in text.splitlines() if not line.lstrip().startswith("//")
    )


def main():
    yaml.safe_load((ROOT / "deploy/docker-compose.yml").read_text())
    json.loads((ROOT / "railway.json").read_text())
    json.loads(strip_jsonc((ROOT / "scripts/opencode-provider.jsonc").read_text()))
    print("configs ok")


if __name__ == "__main__":
    main()
