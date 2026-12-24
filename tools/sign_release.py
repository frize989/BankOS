#!/usr/bin/env python3
"""Create an offline Ed25519 release key and sign an exact manifest byte stream.

Requires OpenSSL 1.1.1+ (Ed25519 support). Never place the private key in Git.
"""
from __future__ import annotations

import argparse
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ED25519_SPKI_PREFIX = bytes.fromhex("302a300506032b6570032100")


def run_openssl(*args: str) -> bytes:
    try:
        result = subprocess.run(
            ["openssl", *args],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
    except FileNotFoundError as exc:
        raise RuntimeError("OpenSSL was not found. Install OpenSSL 1.1.1+ and retry.") from exc
    except subprocess.CalledProcessError as exc:
        message = exc.stderr.decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"OpenSSL failed: {message}") from exc
    return result.stdout


def init_key(args: argparse.Namespace) -> None:
    private_path = Path(args.private_key)
    public_path = Path(args.public_key)
    if private_path.exists() or public_path.exists():
        raise RuntimeError("Refusing to overwrite an existing key file.")
    private_path.parent.mkdir(parents=True, exist_ok=True)
    public_path.parent.mkdir(parents=True, exist_ok=True)

    run_openssl("genpkey", "-algorithm", "ED25519", "-out", str(private_path))
    try:
        run_openssl("pkey", "-in", str(private_path), "-pubout", "-out", str(public_path))
        der = run_openssl("pkey", "-pubin", "-in", str(public_path), "-outform", "DER")
        if len(der) != len(ED25519_SPKI_PREFIX) + 32 or not der.startswith(ED25519_SPKI_PREFIX):
            raise RuntimeError("OpenSSL returned an unexpected Ed25519 public-key encoding.")
        if os.name != "nt":
            os.chmod(private_path, 0o600)
    except Exception:
        # Keep a generated private key for recovery rather than silently deleting it.
        raise

    print("Private signing key created at:", private_path)
    print("Keep it offline and make an encrypted backup. Never commit or upload it.")
    print("Public key (paste this hex into settings.lua release_public_key):")
    print(der[-32:].hex())


def sign_manifest(args: argparse.Namespace) -> None:
    private_path = Path(args.private_key)
    manifest_path = Path(args.manifest)
    signature_path = Path(args.signature)
    if not private_path.is_file():
        raise RuntimeError(f"Private key not found: {private_path}")
    if not manifest_path.is_file():
        raise RuntimeError(f"Manifest not found: {manifest_path}")

    manifest_bytes = manifest_path.read_bytes()
    if not manifest_bytes:
        raise RuntimeError("Manifest is empty.")

    with tempfile.TemporaryDirectory(prefix="bankos-sign-") as temp_dir:
        temp_sig = Path(temp_dir) / "manifest.sig.bin"
        temp_pub = Path(temp_dir) / "release-public.pem"
        run_openssl(
            "pkeyutl", "-sign", "-inkey", str(private_path),
            "-rawin", "-in", str(manifest_path), "-out", str(temp_sig),
        )
        run_openssl(
            "pkey", "-in", str(private_path), "-pubout", "-out", str(temp_pub),
        )
        run_openssl(
            "pkeyutl", "-verify", "-pubin", "-inkey", str(temp_pub),
            "-rawin", "-in", str(manifest_path), "-sigfile", str(temp_sig),
        )
        signature = temp_sig.read_bytes()

    if len(signature) != 64:
        raise RuntimeError(f"Unexpected Ed25519 signature length: {len(signature)} bytes")
    signature_path.parent.mkdir(parents=True, exist_ok=True)
    signature_path.write_text(signature.hex() + "\n", encoding="ascii", newline="\n")
    print(f"Signed {manifest_path} -> {signature_path}")
    print("Signature verified locally. Publish manifest.json and manifest.sig at the same release tag.")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    init_parser = sub.add_parser("init", help="generate an offline Ed25519 release keypair")
    init_parser.add_argument("--private-key", default="release-signing-private.pem")
    init_parser.add_argument("--public-key", default="release-signing-public.pem")
    init_parser.set_defaults(func=init_key)

    sign_parser = sub.add_parser("sign", help="sign release/manifest.json")
    sign_parser.add_argument("--private-key", default="release-signing-private.pem")
    sign_parser.add_argument("--manifest", default="release/manifest.json")
    sign_parser.add_argument("--signature", default="release/manifest.sig")
    sign_parser.set_defaults(func=sign_manifest)

    args = parser.parse_args()
    try:
        args.func(args)
    except RuntimeError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
