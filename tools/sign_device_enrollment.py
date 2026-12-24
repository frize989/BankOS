#!/usr/bin/env python3
"""Create a signed NOVA Bank device-enrollment request offline.

Private Ed25519/X25519 keys must be generated and stored outside Minecraft.
This tool only signs the public enrollment metadata; it never sends the keys.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROLES = {"atm", "banker", "shop", "backup", "monitoring"}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ed25519-private-key", required=True)
    parser.add_argument("--ed25519-public-hex", required=True)
    parser.add_argument("--x25519-public-hex", required=True)
    parser.add_argument("--installation-id", required=True)
    parser.add_argument("--requested-role", choices=sorted(ROLES), required=True)
    parser.add_argument("--computer-id", default="")
    parser.add_argument("--software-version", required=True)
    parser.add_argument("--provisioning-id", required=True)
    parser.add_argument("--output", default="-")
    args = parser.parse_args()

    try:
        private_key = Path(args.ed25519_private_key)
        if not private_key.is_file():
            raise ValueError("Ed25519 private key file does not exist")
        ed_public = bytes.fromhex(args.ed25519_public_hex)
        x_public = bytes.fromhex(args.x25519_public_hex)
        if len(ed_public) != 32 or len(x_public) != 32:
            raise ValueError("both public keys must be 32 bytes (64 hex characters)")
        for name, value, limit, allow_empty in (
            ("installation_id", args.installation_id, 128, False),
            ("computer_id", args.computer_id, 64, True),
            ("software_version", args.software_version, 64, False),
            ("provisioning_id", args.provisioning_id, 96, False),
        ):
            if len(value) > limit or (not allow_empty and not value):
                raise ValueError(f"invalid {name}")
            if any(ch in value for ch in "\r\n\0"):
                raise ValueError(f"invalid characters in {name}")

        proof = {
            "protocol": "NOVA-DEVICE-ENROLL-V1",
            "installation_id": args.installation_id,
            "ed25519_public_key": ed_public.hex(),
            "x25519_public_key": x_public.hex(),
            "requested_role": args.requested_role,
            "computer_id": args.computer_id,
            "software_version": args.software_version,
            "provisioning_id": args.provisioning_id,
        }
        canonical = json.dumps(proof, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
        with tempfile.TemporaryDirectory(prefix="nova-device-enroll-") as directory:
            message = Path(directory) / "proof.json"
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

        request = dict(proof)
        request["device_id"] = "dev-" + hashlib.sha256(ed_public).hexdigest()[:24]
        request["signature"] = signature.hex()
        output = json.dumps(request, separators=(",", ":"), ensure_ascii=False) + "\n"
        if args.output == "-":
            sys.stdout.write(output)
        else:
            Path(args.output).write_text(output, encoding="utf-8", newline="\n")
        return 0
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
