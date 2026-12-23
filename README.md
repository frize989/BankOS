# NOVA Bank

NOVA Bank is an experimental in-game banking system for Minecraft 1.21.1 NeoForge and CC:Tweaked. All project text and terminal output are in English.

## Device assignments
- 251: Central Server
- 250: Banker Workstation
- 252: Shop Terminal
- 253: ATM

## Core 0.5.0
- Persistent central account database and backup.
- Banker account creation and manual credit/debit.
- Banker balance and transaction history screens.
- Banker card issuance to standard CC:Tweaked floppy disks.
- ATM floppy card detection and server-side active-card lookup.
- Automatic update and role startup.

## Disk drives
Attach a CC:Tweaked disk drive to the Banker (250) and ATM (253). Use a blank writable floppy disk to issue a card.

## Update
Restart the server first, then terminals. Each computer downloads the latest files and settings during startup. Or run `nova update`.

## Security status
PIN authentication and encrypted Rednet transport are not implemented. Card recognition is not authentication; ATM account access is blocked by both the ATM menu and server-side authorization. Legacy ATM account queries are disabled. Transfers and shop payments remain disabled. Use only a trusted test world and test marks.
