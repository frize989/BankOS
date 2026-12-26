#!/usr/bin/env python3
"""Create an offline NOVA user credential bundle (SCRAM-style verifier only).

The passphrase is never written to the output file. Keep the passphrase in a
password manager and transfer the generated JSON to the server securely.
"""
from __future__ import annotations

import argparse
import getpass
import hashlib
import hmac
import json
import re
import secrets
import sys
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--user-id", required=True)
    parser.add_argument("--display-name", required=True)
    parser.add_argument("--role", choices=("customer", "banker", "merchant"), default="customer")
    parser.add_argument("--iterations", type=int, default=20000)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    try:
        if not re.fullmatch(r"[A-Za-z0-9_-]{3,48}", args.user_id):
            raise ValueError("--user-id must be 3..48 letters, digits, underscore or hyphen")
        if not args.display_name or len(args.display_name) > 64 or any(c in args.display_name for c in "\r\n\0"):
            raise ValueError("--display-name must be 1..64 characters")
        if not 10000 <= args.iterations <= 200000:
            raise ValueError("--iterations must be between 10000 and 200000")

        password = getpass.getpass("New passphrase (minimum 16 characters): ")
        confirmation = getpass.getpass("Confirm passphrase: ")
        if password != confirmation:
            raise ValueError("passphrases do not match")
        if len(password) < 16 or len(password) > 256:
            raise ValueError("passphrase must be 16..256 characters")
        if password.strip() != password:
            raise ValueError("leading/trailing whitespace is not allowed")

        salt = secrets.token_bytes(16)
        salted = hashlib.pbkdf2_hmac(
            "sha256", password.encode("utf-8"), salt, args.iterations, dklen=32
        )
        client_key = hmac.new(salted, b"NOVA Client Key", hashlib.sha256).digest()
        stored_key = hashlib.sha256(client_key).digest()
        server_key = hmac.new(salted, b"NOVA Server Key", hashlib.sha256).digest()

        bundle = {
            "format": 1,
            "user_id": args.user_id,
            "display_name": args.display_name,
            "requested_role": args.role,
            "salt": salt.hex(),
            "iterations": args.iterations,
            "stored_key": stored_key.hex(),
            "server_key": server_key.hex(),
        }
        output = Path(args.output)
        if output.exists():
            raise ValueError(f"refusing to overwrite existing file: {output}")
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(bundle, separators=(",", ":"), ensure_ascii=False) + "\n",
                          encoding="utf-8", newline="\n")
        try:
            output.chmod(0o600)
        except OSError:
            pass

        print("NOVA user credential bundle created.")
        print(f"User ID: {args.user_id}")
        print(f"Requested role: {args.role}")
        print(f"PBKDF2-HMAC-SHA256 iterations: {args.iterations}")
        print(f"Output: {output}")
        print("The passphrase is not stored. Keep the bundle private until it is imported.")
        print("Use a unique, long passphrase. This is an early CC:Tweaked implementation; benchmark KDF time in-game.")
        return 0
    except (OSError, ValueError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
