# NOVA Bank Roadmap

All user-facing software text, source comments, and documentation must remain in English.

## Phase 1 - Foundation
- [x] Clean repository and installer
- [x] Central server startup
- [x] ATM, banker, and shop launch commands
- [x] Rednet connection test
- [ ] Verify on the user's Minecraft world, including restore and payment-refund tests

## Phase 2 - Core banking
- [x] Persistent account database
- [ ] Customer identity and account creation
- [x] Transaction ledger
- [x] Balance inquiry and transfers
- [x] Backup and restore

## Phase 3 - Banking terminals
- [x] Banker permissions and account management
- [x] ATM interface
- [x] NOVA Pay shop payments
- [x] Transaction receipts and audit log

## Phase 4 - Cards and security
- [x] Floppy-based bank cards
- [x] PIN verification
- [ ] Cryptographic authentication and protected storage, using a reviewed compatible implementation
- [ ] Recovery and key rotation procedures

## Phase 5 - Physical currency and interoperability
- [ ] Item deposit workflow with inventory verification
- [ ] Reserve accounting
- [ ] NOVA Interbank Network (NIN)


## Recent implementation batch
- [x] Block and unblock bank cards
- [x] Block and unblock accounts
- [x] Close zero-balance accounts after active cards are blocked
- [x] Customer PIN change at the ATM
- [x] Banker audit view with originating computer ID
- [x] One-time shop payment refunds by original transaction ID
- [x] Local payment receipts
- [x] Configurable per-transaction transfer and payment limits
- [ ] Runtime verification on CC:Tweaked; Lua changes have not yet been tested in the Minecraft world
- [x] Per-account daily transfer and payment limits
- [x] Ledger-based duplicate mutation request rejection
- [x] Account lifecycle guards for card activation and closed accounts
- [ ] Per-employee permissions, encrypted database/backups, per-device keys, key rotation, physical item custody, and multi-branch settlement remain future work
