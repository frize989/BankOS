# NOVA Bank

NOVA Bank is an experimental in-game banking system for Minecraft 1.21.1 NeoForge and CC:Tweaked. All project text and terminal output are in English. No external banking service is used.

## Devices
- 251: Central server and persistent database
- 250: Banker workstation
- 252: Shop terminal
- 253: ATM

## Existing banking functions
- Persistent account database at `data/bank.db` and backup at `data/bank.db.bak`.
- Banker account creation, manual mark credit/debit, balance and transaction history.
- Floppy card issuance and server-side card recognition.
- ATM account access, transfers, and shop payments remain locked pending customer authentication.

## Encrypted Rednet transport
- Requests and responses use ChaCha20-Poly1305 authenticated encryption.
- BLAKE3 context-based derivation creates a separate key for each direction.
- A 96-bit nonce is formed from a 32-bit keyed-context digest and a persistent 64-bit counter.
- The receiver authenticates before deserializing and accepting a message.
- Per-peer transmit and receive counters are persisted under `data/secure_*.dat`.
- Do not delete, restore, or roll back these counter files while retaining the same network key.
- The shared 32-byte network secret is stored locally at `data/network.key`; never commit or share it.

Run `crypto_test` on all four computers. It tests both directions, altered-tag rejection, replay rejection, and persistent counters using a local peer simulation. It does not test actual Rednet delivery.

## Key handling
Generate the network secret on computer 251 with `crypto_setup create`, then install it on the other devices with `crypto_setup install`. Compare fingerprints using `crypto_setup verify`. Keep the key floppy offline and secure.

## Still disabled
- Customer PIN enrollment and verification.
- ATM balance and transaction history.
- Transfers between accounts.
- Shop payments.

These remain disabled until customer authentication, rate limiting, recovery behavior, and device identity have been implemented and tested.

## Security limitations
This is experimental software for a trusted private Minecraft world and test marks only. Every terminal currently stores the same network secret. Therefore a compromised terminal can derive other devices' directional keys and impersonate them; Rednet computer IDs are not cryptographic identities. Key-generation entropy depends on the CC:Tweaked environment and is not hardware-certified. Lua software in a Minecraft world is not suitable for real-world banking or high-value secrets.
