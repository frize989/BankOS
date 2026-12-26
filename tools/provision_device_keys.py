#!/usr/bin/env python3
"""Generate offline Ed25519 and X25519 device identity keys with OpenSSL.

Run on a trusted workstation. The Ed25519 signing key stays offline. A live
BankOS network client must import its X25519 private key; exporting that key
is an explicit, security-sensitive option.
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
    parser.add_argument(
        "--export-x25519-runtime-hex",
        action="store_true",
        help="also export the X25519 private scalar as a hex file for secure transfer to the endpoint",
    )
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
        print("Keep both PEM files in encrypted offline storage with secure backups.")
        print("The Ed25519 private key is used only to sign enrollment material and must stay offline.")
        if args.export_x25519_runtime_hex:
            private_der = run("openssl", "pkey", "-in", str(x_private), "-outform", "DER")
            if len(private_der) < 32:
                raise ValueError("OpenSSL returned a short X25519 private key")
            runtime_key = output_dir / "device-x25519-runtime.hex"
            runtime_key.write_text(private_der[-32:].hex() + "\n", encoding="ascii")
            try:
                os.chmod(runtime_key, 0o600)
            except OSError:
                pass
            print(f"X25519 runtime private key export: {runtime_key}")
            print("Transfer this file securely to the device's /keys directory; never commit or paste it.")
            print("Anyone who reads this file can impersonate this device and derive its recorded sessions.")
        else:
            print("No runtime key was exported. Use --export-x25519-runtime-hex when provisioning a live network device.")
        print("CC:Tweaked filesystem access is not a secure enclave; protect the endpoint and its /keys directory.")
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
