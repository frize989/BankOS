#!/usr/bin/env python3
"""Generate an offline Ed25519 keypair for NOVA ADMIN command signing."""
from __future__ import annotations

import argparse
import os
import subprocess
import sys
from pathlib import Path


def run(*command: str) -> bytes:
    return subprocess.run(command, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", default="admin-keys")
    args = parser.parse_args()
    output_dir = Path(args.output_dir)

    try:
        if output_dir.exists() and any(output_dir.iterdir()):
            raise ValueError(f"refusing to overwrite non-empty directory: {output_dir}")
        output_dir.mkdir(parents=True, exist_ok=True)
        private_path = output_dir / "admin-signing-private.pem"
        run("openssl", "genpkey", "-algorithm", "ED25519", "-out", str(private_path))
        try:
            os.chmod(private_path, 0o600)
        except OSError:
            pass
        public_der = run("openssl", "pkey", "-in", str(private_path), "-pubout", "-outform", "DER")
        if len(public_der) < 32:
            raise ValueError("OpenSSL returned a short Ed25519 public key")
        print("Offline NOVA ADMIN signing key generated.")
        print(f"Public key hex: {public_der[-32:].hex()}")
        print(f"Private key: {private_path}")
        print("Keep the private PEM encrypted and offline. Never copy it to Minecraft or Git.")
        print("Import only the public key during the local NOVA ADMIN bootstrap ceremony.")
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
