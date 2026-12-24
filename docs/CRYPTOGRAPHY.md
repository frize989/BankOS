# Cryptographic Design and Runtime Gate

## Required separation of purpose

The design uses distinct keys for device identity signatures, administrator signatures, ephemeral session key agreement, directional session encryption, database encryption, backup encryption, and release signing. The release-signing private key stays outside the repository and outside game computers.

Preferred primitives from the project specification are Ed25519, X25519, ChaCha20-Poly1305, SHA-256 or BLAKE3, HKDF, and Argon2id. A primitive is not considered available merely because it is named in this document.

## CC:Tweaked compatibility gate

The base CC:Tweaked Lua environment does not provide a standard, documented API for the complete preferred suite. The project must select and audit compatible implementations before enabling production mode. No custom cryptographic algorithm may be written as a shortcut.

For every bundled implementation, record upstream project, exact version/commit, license, source provenance, supported Lua version, test vectors, known limitations, and reproducible verification procedure.

If an approved AEAD/signature implementation is unavailable:
- do not silently downgrade to plaintext;
- do not invent encryption using XOR or math.random;
- do not claim cryptographic authentication;
- disable production banking mode or explicitly run a clearly labeled development-only mode.

## Key hierarchy

- Release signing key (offline maintainer custody) signs release manifests.
- Administrator signing key (owner-controlled credential medium where practical) signs privileged command envelopes.
- Device identity key (unique per computer) authenticates device during enrollment and handshake.
- Ephemeral session root derives separate client-to-server and server-to-client AEAD keys using HKDF and explicit domain separation.
- Database key encrypts database records or encrypted database segments.
- Backup key independently encrypts backup packages.

No private production key is committed to GitHub. No single key is reused across these purposes.

## Passwords and PINs

PINs/passwords are never stored in plaintext or transmitted as reusable plaintext Rednet fields. Use a reviewed password KDF with unique salts and server-side verification, plus rate limiting and lockout. If Argon2id cannot be supported, the replacement must be explicitly reviewed and documented; fast unsalted hashes are not acceptable.

## Nonces and counters

AEAD nonces must never repeat under the same key. Counters must survive restart or be replaced by fresh session keys before sending further encrypted messages. Sequence numbers are authenticated. Counter rollback or uncertain state forces session re-establishment.

## Randomness

Lua math.random is not a cryptographic random source. The implementation must identify a trustworthy entropy source available in the actual deployment and test it. If no suitable source exists, key generation and secure session establishment cannot be honestly claimed secure. Do not derive cryptographic keys from computer IDs, timestamps, usernames, or predictable game state.

## Key rotation and recovery

Rotation is versioned and staged:
1. create new key material using the approved cryptographic provider;
2. distribute new public metadata or wrapped data keys through authenticated control flow;
3. verify all required devices/records can use the new key;
4. re-encrypt or re-wrap existing data;
5. verify backups and recovery;
6. retire old key only after a documented recovery window.

A lost administrator private key must not be reconstructed from a server-side plaintext copy. Recovery requires a separately provisioned recovery credential and a documented owner-controlled procedure.

## Current provider decision

See `docs/CRYPTO_PROVIDER_AUDIT.md`. BankOS vendors a pinned CCryptoLib snapshot for ChaCha20-Poly1305 and PBKDF2, and uses the Classic Peripherals Cryptographic Accelerator for secure random bytes, Ed25519, X25519, SHA-256, and HMAC-SHA-256. HKDF is implemented in the adapter using the accelerator HMAC API. The adapter does not use CCryptoLib's timing-seeded random fallback. Production mode fails closed if the accelerator is unavailable. PBKDF2-HMAC-SHA-256 is a documented deviation from Argon2id and requires in-game performance/security review.
