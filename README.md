# NOVA Bank

NOVA Bank is an experimental in-game banking system for Minecraft 1.21.1 NeoForge and CC:Tweaked. All project text and terminal output are in English. No external banking service is used.

## Device assignments
- 251: Central Server
- 250: Banker Workstation
- 252: Shop Terminal
- 253: ATM

## Banking features
- Persistent central account database at `data/bank.db`, with backup.
- Banker account creation, manual credit/debit, balance and transaction history.
- Bank card issuance to standard CC:Tweaked floppy disks.
- ATM card recognition and server-side active-card lookup.
- Automatic update and role startup.

## Encrypted Rednet transport
- Requests and responses are encrypted with ChaCha20-Poly1305.
- BLAKE3 derives separate directional keys from the shared 32-byte network secret.
- Each direction uses a persistent monotonic counter to form unique per-message nonces.
- The receiver authenticates the packet before accepting its payload and rejects stale/replayed counters.
- Counter state is stored in `data/secure_*.dat`; do not delete or roll these files back.
- The shared secret is stored locally in `data/network.key` and must never be committed or shared.

Run `crypto_test` on each computer after updating to check local encryption, tamper rejection, decryption, and replay rejection. This is a local component test; it does not prove that the four computers have matching keys or that the network is secure.

## Disk drives
Attach a CC:Tweaked disk drive to the Banker (250) and ATM (253). Use a blank writable floppy disk to issue a card. Keep the network-key floppy offline and physically secure.

## Update
Update the central server first, then the terminals. Run `nova update` and reboot each computer.

## Features still locked
- ATM balance/history access is blocked until customer PIN authentication is implemented and tested.
- Transfers and shop payments are disabled.
- Card recognition is not customer authentication.

## Security limitations
This is experimental software for a trusted private Minecraft world and test marks only. All four computers hold the same shared network secret, so a compromised or malicious registered computer can impersonate another device. Rednet computer IDs are not cryptographic identities. Key generation entropy depends on the CC:Tweaked environment and is not hardware-certified. Lua software and the game environment are not suitable for real-world banking or high-value secrets.
