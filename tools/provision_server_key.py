#!/usr/bin/env python3
"""Provision the central server's static X25519 identity key with OpenSSL.

Run on a trusted workstation. The private PEM is the offline backup. Exporting
the runtime hex file is optional and should be done only for secure transfer to
the BankOS server computer.
"""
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
    parser.add_argument("--output-dir", default="server-keys")
    parser.add_argument("--export-runtime-hex", action="store_true")
    args = parser.parse_args()
    output_dir = Path(args.output_dir)

    try:
        if output_dir.exists() and any(output_dir.iterdir()):
            raise ValueError(f"refusing to overwrite non-empty directory: {output_dir}")
        output_dir.mkdir(parents=True, exist_ok=True)
        private_path = output_dir / "server-x25519-private.pem"
        run("openssl", "genpkey", "-algorithm", "X25519", "-out", str(private_path))
        try:
            os.chmod(private_path, 0o600)
        except OSError:
            pass

        public_der = run("openssl", "pkey", "-in", str(private_path), "-pubout", "-outform", "DER")
        if len(public_der) < 32:
            raise ValueError("OpenSSL returned a short X25519 public key")
        print("Server X25519 identity generated.")
        print(f"Server public key hex: {public_der[-32:].hex()}")
        print(f"Offline private-key backup: {private_path}")

        if args.export_runtime_hex:
            private_der = run("openssl", "pkey", "-in", str(private_path), "-outform", "DER")
            if len(private_der) < 32:
                raise ValueError("OpenSSL returned a short X25519 private key")
            runtime_path = output_dir / "server-x25519-runtime.hex"
            runtime_path.write_text(private_der[-32:].hex() + "\n", encoding="ascii")
            try:
                os.chmod(runtime_path, 0o600)
            except OSError:
                pass
            print(f"Runtime private-key export: {runtime_path}")
            print("Transfer securely to /keys on the central BankOS computer; never commit or paste it.")
        else:
            print("No runtime private key was exported. Add --export-runtime-hex for first-time server setup.")

        print("Keep the PEM backup offline and encrypted. CC:Tweaked is not a secure enclave.")
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
