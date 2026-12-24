# CC:Tweaked Compatibility and Optional Peripherals

## Target
Minecraft 1.21.1, NeoForge, CC:Tweaked. Advanced Peripherals is optional. The core bank must boot in terminal mode when it is absent.

## Runtime constraints
- Do not assume filesystem permissions, secure enclave, TPM, process isolation, or OS-level service manager.
- CC:Tweaked HTTP must be enabled for GitHub updates.
- Rednet depends on available modems and loaded chunks/network topology.
- Computer IDs are identifiers, not secrets or cryptographic identities.
- Floppy disks are copyable media, not secure hardware.
- Monitors, printers, speakers, and Advanced Peripherals are optional.
- Filesystem durability and rename semantics must be tested on the exact runtime.
- Base CC:Tweaked has no documented cryptographically secure random API.
- Advanced Peripherals does not provide cryptographic entropy or a cryptographic accelerator.

## Advanced Peripherals support
The optional adapter is lib/advanced_peripherals.lua. It discovers devices by peripheral type and method, never by fixed side.

| Capability | Peripheral type on 1.21.1 | BankOS use |
|---|---|---|
| Chat | chat_box | Notices and operator messages |
| Player presence | player_detector | Proximity only; never authentication |
| World scan | geo_scanner | Optional site diagnostics |
| Player inventory | inventory_manager | Explicit item/card workflows |
| Applied Energistics 2 | me_bridge | Optional treasury stockroom |
| Refined Storage | rs_bridge | Optional treasury stockroom |
| Environment | environment_detector | Optional telemetry |
| Redstone | redstone_integrator | Status indicators |
| Colony | colony_integrator | Optional settlement integration |

Missing peripherals never prevent boot. Player/world information is never proof of identity, authorization, account ownership, or transaction approval. On 1.21.1 the documented identifiers use underscore names; earlier versions may use camelCase.

## Security modes
Production mode must refuse financial operations when cryptographic verification, key provisioning, anti-replay, or durable storage prerequisites are missing. Development mode may simulate with a persistent warning and test-only data.

## Cryptography status
BankOS vendors CCryptoLib for software SHA-256, Ed25519 verification, X25519 operations, ChaCha20-Poly1305 and PBKDF2. Key generation and signing are offline provisioning tasks. In-game random generation is disabled because base CC:Tweaked has no documented secure entropy source. Production remains blocked until key provisioning, durable nonce counters, replay protection, and recovery are implemented and tested.

No Classic Peripherals dependency is used or required.
