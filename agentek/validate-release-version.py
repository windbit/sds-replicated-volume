#!/usr/bin/env python3
"""Проверяет версию release в JSON на stdin."""

import json
import re
import sys


VERSION_PATTERN = re.compile(r"v(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)")


def validate_version(data):
    version = data.get("version") if isinstance(data, dict) else None
    if not isinstance(version, str) or not VERSION_PATTERN.fullmatch(version):
        raise ValueError("Unsupported release version; expected vMAJOR.MINOR.PATCH")
    return version


def main():
    try:
        version = validate_version(json.load(sys.stdin))
    except (json.JSONDecodeError, ValueError) as error:
        print(str(error), file=sys.stderr)
        return 1
    print(version)
    return 0


if __name__ == "__main__":
    sys.exit(main())
