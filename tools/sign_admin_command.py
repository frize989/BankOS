#!/usr/bin/env python3
"""Sign a NOVA ADMIN command envelope offline using an Ed25519 PEM key.

The private key must remain on the trusted operator workstation. The resulting
JSON contains only the signature and public command fields.
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path


def checked_field(name: str, value: str, limit: int) -> str:
    if len(value) < 1 or len(value) > limit or any(ch in value for ch in "\r\n\0"):
        raise ValueError(f"{name} must be 1..{limit} characters without line breaks")
    return value


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--private-key", default="admin-signing-private.pem")
    parser.add_argument("--installation-id", required=True)
    parser.add_argument("--admin-id", required=True)
    parser.add_argument("--command-id", required=True)
    parser.add_argument("--issued-at", required=True, type=int, help="Unix epoch milliseconds")
    parser.add_argument("--expires-at", required=True, type=int, help="Unix epoch milliseconds")
    parser.add_argument("--operation", required=True)
    parser.add_argument("--target", default="")
    parser.add_argument("--params-json", default="{}", help="Compact single-line JSON object")
    parser.add_argument("--confirmation", default="")
    parser.add_argument("--output", default="-", help="Output JSON file, or - for stdout")
    args = parser.parse_args()

    try:
        private_key = Path(args.private_key)
        if not private_key.is_file():
            raise ValueError(f"private key not found: {private_key}")
        if args.expires_at <= args.issued_at or args.expires_at - args.issued_at > 60000:
            raise ValueError("command validity must be positive and no longer than 60 seconds")
        for name, value, limit in (
            ("installation_id", args.installation_id, 128),
            ("admin_id", args.admin_id, 64),
            ("command_id", args.command_id, 96),
            ("operation", args.operation, 64),
            ("target", args.target, 128),
            ("params_json", args.params_json, 8192),
            ("confirmation", args.confirmation, 256),
        ):
            if value and checked_field(name, value, limit) != value:
                raise ValueError(f"invalid {name}")
        parsed = json.loads(args.params_json)
        if not isinstance(parsed, dict):
            raise ValueError("--params-json must be a JSON object")
        params = json.dumps(parsed, separators=(",", ":"), ensure_ascii=False)
        if params != args.params_json:
            raise ValueError("--params-json must already be compact canonical JSON")

        fields = [
            "NOVA-ADMIN-COMMAND-V1",
            args.installation_id,
            args.admin_id,
            args.command_id,
            str(args.issued_at),
            str(args.expires_at),
            args.operation,
            args.target,
            args.params_json,
            args.confirmation,
        ]
        canonical = "\n".join(fields).encode("utf-8")

        with tempfile.TemporaryDirectory(prefix="nova-admin-sign-") as directory:
            message = Path(directory) / "command.bin"
            signature_path = Path(directory) / "signature.bin"
            message.write_bytes(canonical)
            subprocess.run(
                ["openssl", "pkeyutl", "-sign", "-inkey", str(private_key),
                 "-rawin", "-in", str(message), "-out", str(signature_path)],
                check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            )
            signature = signature_path.read_bytes()
        if len(signature) != 64:
            raise ValueError("OpenSSL returned an unexpected Ed25519 signature length")

        envelope = {
            "installation_id": args.installation_id,
            "admin_id": args.admin_id,
            "command_id": args.command_id,
            "issued_at": args.issued_at,
            "expires_at": args.expires_at,
            "operation": args.operation,
            "target": args.target,
            "params_json": args.params_json,
            "confirmation": args.confirmation,
            "signature": signature.hex(),
        }
        output = json.dumps(envelope, separators=(",", ":"), ensure_ascii=False) + "\n"
        if args.output == "-":
            sys.stdout.write(output)
        else:
            Path(args.output).write_text(output, encoding="utf-8", newline="\n")
        return 0
    except (ValueError, OSError, json.JSONDecodeError, subprocess.CalledProcessError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
