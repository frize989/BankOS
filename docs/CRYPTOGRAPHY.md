# Cryptographic Design and Runtime Gate

## Software provider
BankOS vendors CCryptoLib at pinned upstream commit 14489aa1ec408f8a07e1292be5ef91dfe8567c74 (MIT). No cryptographic mod or hardware accelerator is required. lib/crypto.lua uses software SHA-256, HMAC-SHA-256, HKDF, Ed25519 verification, X25519 with imported keys, ChaCha20-Poly1305 and PBKDF2-HMAC-SHA-256.

## Entropy limitation
Base CC:Tweaked has no documented cryptographically secure random API. Advanced Peripherals does not solve this.
- math.random, timestamps, computer IDs, usernames and game state are never accepted as key-generation entropy.
- CCryptoLib timing-seeded PRNG fallback is never initialized or used.
- In-game random key generation and random nonce generation are disabled.
- Long-term private keys and release/admin signing keys must be generated in a trusted offline environment and provisioned to the intended computer.
- Any session protocol must use durable authenticated counters or a reviewed fresh-key scheme; an AEAD nonce must never repeat under the same key.
- Production banking remains blocked until key provisioning, counter durability, replay protection and recovery are implemented and tested.

## Supported adapter operations
SHA-256, HMAC-SHA-256, RFC 5869 HKDF, Ed25519 public-key derivation and verification, X25519 public-key derivation/shared-secret calculation with imported private keys, ChaCha20-Poly1305, and PBKDF2-HMAC-SHA-256.

## Deliberately unavailable operations
randomBytes, in-game Ed25519 signing/keypair generation, and in-game X25519 keypair generation. These are offline provisioning tasks. No fallback to plaintext, XOR, timing PRNG, AES-CBC-only encryption or math.random.

## Key hierarchy
Use distinct keys for device identity, administrator authorization, session key agreement, directional session encryption, database encryption, backup encryption and release signing. Never reuse keys across purposes. No private production key is committed to GitHub.

## Passwords and PINs
Never store PINs/passwords in plaintext or transmit reusable plaintext over Rednet. Use PBKDF2-HMAC-SHA-256 with unique provisioned salts, server-side verification, rate limiting and lockout. PBKDF2 is a documented deviation from preferred Argon2id and requires benchmarking on actual computers.

## Runtime gate
The adapter must pass SHA-256, RFC 8032 Ed25519 verification, RFC 7748 X25519 and ChaCha20-Poly1305 round-trip/tamper tests in Minecraft. These tests have not yet been executed in-game. Primitive tests alone do not approve production banking.
