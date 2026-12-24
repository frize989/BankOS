# CC:Tweaked Compatibility and Limitations

## Target
Minecraft 1.21.1, NeoForge, CC:Tweaked. Advanced Peripherals is optional and must be detected at runtime. The core bank must not crash if an optional peripheral is missing.

## Runtime constraints
- Lua environment is constrained; do not assume native filesystem permissions, secure enclave, TPM, process isolation, or OS-level service manager.
- CC:Tweaked HTTP must be enabled by server configuration for GitHub updates.
- Rednet depends on available wired/wireless modems and loaded chunks/network topology.
- Computer IDs are identifiers, not secrets or cryptographic identities.
- Floppy disks are copyable media, not secure hardware.
- Monitors, printers, speakers, and Advanced Peripherals are optional capabilities.
- Filesystem durability and rename semantics must be tested on the exact mod/runtime build.
- The base runtime does not provide the full preferred cryptographic suite as a standard API.
- A cryptographically secure random source cannot be assumed from math.random.
- Production crypto requires Classic Peripherals' `cryptographic_accelerator` peripheral; if it is absent or disconnects, crypto-dependent operations must fail closed.

## Capability detection
At startup, discover peripherals by type/capability rather than assuming a side or exact device. Feature modules must degrade to terminal and keyboard interaction when monitors/printers/optional peripherals are absent.

## Security modes
Production mode must refuse to enable financial operations when mandatory cryptographic verification or durable storage prerequisites are missing. Development mode may support simulation with a persistent visible warning and test-only data. It must never be confused with production mode.

## Required production dependency

Classic Peripherals supports Minecraft 1.21.1 and NeoForge. Its Cryptographic Accelerator exposes random bytes, Ed25519, X25519, SHA-256, and HMAC APIs. BankOS uses the accelerator API directly for entropy and asymmetric operations. Do not enable production banking without it.
