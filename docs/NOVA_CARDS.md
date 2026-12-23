# NOVA Cards 0.5.0

## Hardware
- ATM computer 253: attach a CC:Tweaked disk drive.
- Banker computer 250: attach a CC:Tweaked disk drive.
- Insert a standard writable CC:Tweaked floppy disk to issue a card.

## Card issuance
On the banker workstation choose `6. Issue bank card`, enter an existing NOVA ID, and insert a blank floppy disk. The server registers a unique card ID and links it to the account. The banker writes the card ID to `nova_card.txt` on the disk.

## ATM card detection
On the ATM choose `1. Insert bank card / Check card`. Insert the floppy disk first. The ATM reads the card ID and asks the server to check that it is registered and active.

## Security limitation
This release only demonstrates card issuance and server-side card recognition. It does NOT implement PIN authentication, encrypted Rednet transport, card cloning protection, cryptographic signatures, or secure customer authorization. A card ID alone is not proof of identity. Therefore the ATM blocks account access after recognizing a card. Legacy ATM balance/history access has been removed and the server rejects ATM account queries until encrypted PIN authentication is implemented. Banker account tools remain available.
