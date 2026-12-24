# Cryptographic Provider Audit — Software-only profile

## Decision
BankOS uses vendored CCryptoLib as its software cryptographic provider. Classic Peripherals is not required, supported, or referenced as a dependency. Advanced Peripherals is optional and is not a cryptographic provider.

This removes the Classic Peripherals requirement but does not create a secure random source. Production banking remains blocked until offline key provisioning, nonce/counter management, replay protection and recovery are implemented and tested.

## CCryptoLib source record
- Repository: https://github.com/migeyel/ccryptolib
- License: MIT; upstream license is copied to vendor/ccryptolib/LICENSE.
- Pinned source commit: 14489aa1ec408f8a07e1292be5ef91dfe8567c74.
- The pinned upstream commit is unsigned according to GitHub commit verification metadata.
- Do not update vendored source from a moving branch without a new audit, immutable pin, license review, vectors and runtime tests.

## Primitive mapping
| BankOS purpose | Provider |
|---|---|
| SHA-256 | CCryptoLib software |
| HMAC-SHA-256 | BankOS adapter over CCryptoLib SHA-256 |
| HKDF | RFC 5869 in BankOS adapter |
| Ed25519 verification | CCryptoLib software |
| X25519 | CCryptoLib software with imported keys |
| Authenticated encryption | CCryptoLib ChaCha20-Poly1305 |
| Password/PIN KDF | CCryptoLib PBKDF2-HMAC-SHA-256 |
| Key generation entropy | Offline provisioning only |
| Release/admin signing | Offline signing environment only |

## Entropy policy
CCryptoLib may initialize a timing-noise PRNG when no hardware entropy source is found. BankOS never calls initAuto, initWithTiming or any timing fallback. No Krist service, timestamp, computer ID or math.random value is accepted as key-generation entropy.

The adapter returns an error for randomBytes, Ed25519 signing/keypair generation and X25519 keypair generation. Private keys are provisioned from a trusted offline environment. The protocol must use persistent authenticated sequence counters and prove nonce uniqueness across restarts.

## Advanced Peripherals
Optional convenience integration: chat_box, player_detector, geo_scanner, inventory_manager, me_bridge, rs_bridge, environment_detector, redstone_integrator and colony_integrator. It does not provide cryptographic entropy or secure key storage. Player/world data is never authentication.

## Release blockers
1. The upstream CCryptoLib commit is unsigned; independent source review remains required.
2. The software adapter has not been run inside Minecraft/CC:Tweaked.
3. In-game known-answer tests have not yet been executed.
4. Lua execution is not guaranteed constant-time.
5. The world/server operator can inspect local files and runtime state.
6. Offline key generation/provisioning tooling and owner-controlled recovery are not implemented.
7. Durable AEAD nonce counters, replay protection and session lifecycle are not implemented.
8. PBKDF2 is a deviation from Argon2id and needs runtime benchmarking/rate-limit review.

If self-tests fail, a required key is absent, a counter is corrupt/rolled back, or authentication state is uncertain, sensitive banking operations must stop.
