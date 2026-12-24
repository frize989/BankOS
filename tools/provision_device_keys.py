#!/usr/bin/env python3
"""Generate offline Ed25519 and X25519 device identity keys with OpenSSL.

Run this on a trusted workstation, never inside CC:Tweaked. The private PEM
files are written locally and must never be committed or copied to Minecraft.
"""
from __future__ import annotations

import argparse
import os
import subprocess
import sys
import tempfile
from pathlib import Path


def run(*command: str) -> bytes:
    return subprocess.run(command, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout


def public_hex(private_path: Path) -> str:
    der = run("openssl", "pkey", "-in", str(private_path), "-pubout", "-outform", "DER")
    if len(der) < 32:
        raise ValueError(f"OpenSSL returned a short public key for {private_path.name}")
    return der[-32:].hex()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", default="device-keys")
    args = parser.parse_args()
    output_dir = Path(args.output_dir)

    try:
        if output_dir.exists() and any(output_dir.iterdir()):
            raise ValueError(f"refusing to overwrite non-empty directory: {output_dir}")
        output_dir.mkdir(parents=True, exist_ok=True)
        ed_private = output_dir / "device-ed25519-private.pem"
        x_private = output_dir / "device-x25519-private.pem"

        run("openssl", "genpkey", "-algorithm", "ED25519", "-out", str(ed_private))
        run("openssl", "genpkey", "-algorithm", "X25519", "-out", str(x_private))
        try:
            os.chmod(ed_private, 0o600)
            os.chmod(x_private, 0o600)
        except OSError:
            pass

        ed_public = public_hex(ed_private)
        x_public = public_hex(x_private)
        print("Offline device keys generated.")
        print(f"Ed25519 private key: {ed_private}")
        print(f"X25519 private key:  {x_private}")
        print(f"Ed25519 public hex:  {ed_public}")
        print(f"X25519 public hex:   {x_public}")
        print()
        print("Keep both private PEM files offline. Back them up securely.")
        print("Never commit them, paste them into chat, or copy them to the Minecraft computer.")
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
