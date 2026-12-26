#!/usr/bin/env python3
"""Build a deterministic BankOS release manifest from explicitly listed files."""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAX_FILE_SIZE = 262144
MAX_TOTAL_SIZE = 2097152
MAX_FILES = 128


def allowed(path: str) -> bool:
    if not path or path.startswith("/") or "\\" in path or ":" in path or ".." in path or "//" in path:
        return False
    if path == "nova.lua":
        return True
    if path in {"config/server.example.lua", "config/client.example.lua", "config/role.example.lua"}:
        return True
    if path == "lib/updater.lua":
        return False
    if path.startswith(("lib/", "src/", "vendor/ccryptolib/")):
        return path.endswith(".lua") or path == "vendor/ccryptolib/LICENSE"
    return False


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True, help="GitHub release tag, e.g. v0.2.0")
    parser.add_argument("--version", required=True, help="Human-readable version")
    parser.add_argument("--sequence", required=True, type=int, help="Strictly increasing release number")
    parser.add_argument("--files", nargs="+", required=True, help="Repository-relative files to include")
    parser.add_argument("--output", default="release/manifest.json")
    args = parser.parse_args()

    if args.sequence < 1:
        parser.error("--sequence must be a positive integer")
    if not args.tag or len(args.tag) > 80 or not all(c.isalnum() or c in "._-" for c in args.tag):
        parser.error("invalid --tag")

    if len(args.files) > MAX_FILES:
        parser.error(f"at most {MAX_FILES} files may be included")

    entries = []
    seen = set()
    total = 0
    for relative in args.files:
        if not allowed(relative):
            parser.error(f"file path is not permitted by the boot updater: {relative}")
        if relative in seen:
            parser.error(f"duplicate file: {relative}")
        seen.add(relative)
        source = (ROOT / relative).resolve()
        if ROOT not in source.parents or not source.is_file():
            parser.error(f"file does not exist inside repository: {relative}")
        data = source.read_bytes()
        if not data or len(data) > MAX_FILE_SIZE:
            parser.error(f"file size outside allowed range: {relative}")
        total += len(data)
        if total > MAX_TOTAL_SIZE:
            parser.error(f"release exceeds {MAX_TOTAL_SIZE} bytes")
        entries.append({
            "path": relative,
            "size": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        })

    manifest = {
        "format": 1,
        "tag": args.tag,
        "version": args.version,
        "sequence": args.sequence,
        "min_bootloader": 1,
        "files": entries,
    }
    output = ROOT / args.output
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(f"Wrote {output.relative_to(ROOT)} with {len(entries)} files ({total} bytes).")
    print("Sign this exact file with: python tools/sign_release.py sign")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
