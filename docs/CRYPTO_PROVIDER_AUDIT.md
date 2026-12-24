# Cryptographic Provider Audit — Phase 2

## Decision summary

**Selected integration candidate:** CCryptoLib (MIT, vendored at an immutable upstream commit) plus the Classic Peripherals Cryptographic Accelerator.

**Production gate:** the provider is fail-closed. A BankOS computer must have a compatible `cryptographic_accelerator` peripheral attached and pass the adapter self-tests before crypto-dependent services may start. There is no software-randomness fallback.

This is a provider selection, not a claim that the complete system has passed security review.

## Upstream dependency records

### CCryptoLib
- Repository: https://github.com/migeyel/ccryptolib
- License: MIT; upstream license is copied to `vendor/ccryptolib/LICENSE`.
- Pinned source commit: `14489aa1ec408f8a07e1292be5ef91dfe8567c74`.
- The pinned upstream commit is unsigned according to GitHub's commit verification metadata.
- Vendored source is retained under `vendor/ccryptolib/`; do not update it from a moving branch. Any update requires a new audit, immutable pin, license review, vector tests, and CC:Tweaked runtime tests.

Relevant modules in the vendored source include ChaCha20-Poly1305 AEAD, ChaCha20, Poly1305, SHA-256/PBKDF2, Ed25519, X25519, BLAKE3, and supporting arithmetic/packing modules. BankOS currently uses the upstream AEAD implementation and PBKDF2 implementation. It deliberately does not call CCryptoLib's random initialization, Ed25519, or X25519 fallback code.

### Classic Peripherals
- Project: https://modrinth.com/project/classicperipherals
- Documentation: https://peripherals.proto.land/peripherals/cryptographic-accelerator/
- License: MIT.
- The project lists Minecraft 1.21.1 and NeoForge compatibility.
- The Cryptographic Accelerator exposes secure random bytes, SHA-256/SHA-512, HMAC-SHA-256/HMAC-SHA-512, Ed25519 signing/verification, and X25519 key exchange.
- The adapter requires the peripheral methods `randomBytes`, `sha256`, `hmacSha256`, `derivePublicKey`, `sign`, `verify`, `deriveEcdhPublicKey`, and `computeSharedSecret`.

Classic Peripherals becomes a **required mod for production BankOS security**, not an optional Advanced Peripherals integration. Advanced Peripherals remains optional. Install the Cryptographic Accelerator block and connect it to each computer that runs crypto-dependent BankOS services.

## Primitive mapping

| BankOS purpose | Provider |
|---|---|
| Secure random bytes | Classic Peripherals Cryptographic Accelerator `randomBytes` |
| Device/admin signatures | Accelerator Ed25519 `derivePublicKey`, `sign`, `verify` |
| Ephemeral key agreement | Accelerator X25519 `deriveEcdhPublicKey`, `computeSharedSecret` |
| SHA-256 | Accelerator `sha256(data, false)` raw output |
| HMAC-SHA-256 | Accelerator `hmacSha256(key, data, false)` raw output |
| Session key derivation | RFC 5869 HKDF using the accelerator HMAC API |
| Authenticated encryption | Vendored CCryptoLib ChaCha20-Poly1305 AEAD |
| Password/PIN verifier KDF | Vendored CCryptoLib PBKDF2-HMAC-SHA-256; deviation from preferred Argon2id |

The accelerator documentation says hash methods return hexadecimal by default. The adapter explicitly requests binary output with `false`. This is checked by startup self-tests.

AES-CBC is exposed by the peripheral but is not selected for BankOS payload encryption because CBC alone does not provide authenticated encryption. ChaCha20-Poly1305 is used for AEAD.

## Entropy policy

CCryptoLib documents that CC:Tweaked lacks a high-quality entropy source and offers both a trusted-web-source seed and VM instruction-timing fallback. BankOS does not use either path. It calls the Cryptographic Accelerator's `randomBytes` method directly and fails closed if the accelerator is missing or disconnected.

No Krist node, external entropy service, timestamp, computer ID, or `math.random` value is accepted as the sole source of production key material.

## Known gaps and release blockers

1. The upstream CCryptoLib commit is unsigned. Pinning protects repeatability, not upstream authenticity. Independent source review and local blob-hash verification remain required.
2. The adapter smoke test has been added but has not been run inside Minecraft/CC:Tweaked.
3. Hardware API return encodings and method behavior must be confirmed against the exact installed Classic Peripherals build in-game.
4. PBKDF2 is a documented deviation from Argon2id. Its iteration count must be benchmarked on actual CC:Tweaked computers and chosen with rate limits/lockout.
5. Lua execution is not guaranteed constant-time. Endpoint operators can inspect local files and runtime state.
6. ChaCha20-Poly1305 implementation must pass the vendored upstream vectors and BankOS tamper tests before production use.
7. HKDF implementation must pass RFC 5869 test vectors before session protocol integration.
8. The peripheral is a modded software interface, not tamper-proof secure hardware. A world/server operator may still control the runtime.

## Operational rule

If the accelerator is missing, any required method fails, a self-test fails, or the peripheral disconnects, crypto-dependent banking services must stop accepting new sensitive operations. Do not silently downgrade to timing-seeded PRNG, plaintext, AES-CBC, or a homemade cipher.
