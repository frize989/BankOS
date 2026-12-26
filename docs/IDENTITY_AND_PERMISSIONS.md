# Identity, Enrollment, NOVA ADMIN Lifecycle, and Permissions

## Identity domains
BankOS keeps these identities separate:
- Device identity: identifies one computer and proves possession of its device credential.
- Customer identity: NOVA ID, used for customer-facing banking.
- Banker identity: staff account with explicit permissions.
- Administrator identity: signed administrative authority.
- Session identity: short-lived authenticated connection state.

A computer ID, device name, role string, or floppy label is never an authentication credential.

## Device provisioning lifecycle
UNPROVISIONED -> ENROLLMENT_PENDING -> REGISTERED -> ACTIVE
                                      -> DISABLED
                                      -> REVOKED

1. Installer generates separate Ed25519 and X25519 device keys offline; the server derives the stable device ID from the Ed25519 public-key fingerprint.
2. The Ed25519 signing private key stays offline. The X25519 private key is securely imported to the endpoint runtime for authenticated transport.
3. Installer records role as a requested role, not an authorized role.
4. Installer transfers the offline-signed enrollment JSON to the server and imports it with the local enrollment utility.
5. Server verifies the Ed25519 signature, marks the device pending, and grants no permissions.
6. Primary NOVA ADMIN reviews the device ID, requested role, computer ID, software version, and provisioning ID.
7. Primary administrator signs a short-lived device.enroll.approve command offline; the local NOVA ADMIN console verifies and executes it.
8. Approval atomically activates the device, assigns its server-approved role, and initializes replay counters.
9. Device performs the authenticated X25519 handshake; this proves device identity only, not a customer or banker login.
10. Revocation invalidates sessions and rejects future requests. Re-enrollment requires a fresh approval.

Copying a device data folder must not create a second trusted device. If a private credential is copied, treat the original identity as compromised and revoke it.

## Device enrollment implementation

`lib/device_registry.lua` implements a first enrollment registry layer. A device submits its Ed25519 public key, X25519 public key, requested role, computer ID, software version, provisioning ID, installation ID, and an Ed25519 proof over the canonical request. The server derives the device ID from the signing public-key fingerprint and stores the device as `pending`.

The request signature proves possession of the offline-provisioned Ed25519 private key and binds the device's Ed25519 and X25519 public keys. It does not itself authenticate a Rednet session or authorize the requested role. The server administrator must approve the pending device and assign its actual role. Approval atomically activates the device, writes the initial server-side replay-counter record, and records the audit event. The registry supports disable, re-enable, and terminal revoke transitions with permission checks and journaled audit events. The live network protocol uses the registered X25519 key for static Diffie-Hellman and HMAC handshake proof; it does not use the Ed25519 signing key at runtime.

Create keys and signed enrollment requests on a trusted workstation:

```powershell
python tools/provision_device_keys.py --output-dir device-keys --export-x25519-runtime-hex
python tools/sign_device_enrollment.py --ed25519-private-key device-keys/device-ed25519-private.pem --ed25519-public-hex YOUR_ED25519_PUBLIC_HEX --x25519-public-hex YOUR_X25519_PUBLIC_HEX --installation-id YOUR_INSTALLATION_ID --requested-role atm --computer-id 42 --software-version 0.1.0-dev --provisioning-id atm-lobby-01 --output atm-lobby-01.enrollment.json
```

The first tool generates separate Ed25519 and X25519 keys with OpenSSL. The Ed25519 signing private key stays offline and is used by the second tool to sign the public enrollment metadata. For network use, explicitly export the X25519 runtime scalar and securely transfer it to /keys on the endpoint; it must never be committed or pasted into chat. Keep both PEM backups encrypted and offline. The .gitignore excludes generated key directories, runtime key exports, and enrollment artifacts.

Enrollment import is currently a local file workflow, not a Rednet enrollment endpoint. The signed-command admin console can approve a pending device after reviewing its metadata with src/server/pending_enrollments.lua. The device/session protocol binds sessions to the Rednet sender ID observed at handshake and checks the device auth_epoch on every server frame. Device disable, re-enable, or revoke increments the epoch and invalidates prior sessions. Device authentication alone is not sufficient to accept financial requests.

## User credential provisioning and login

User passphrases are converted offline into SCRAM-style verifier bundles by tools/provision_user_credential.py. The bundle contains a random salt, PBKDF2 parameters, StoredKey, and ServerKey; it does not contain the plaintext passphrase. Importing the bundle creates a pending user. Only a primary-signed user.enroll.approve command can activate the user and assign the requested role.

The device must authenticate first. The user then completes a separate one-time challenge-response bound to the device's current encrypted session. Passphrases are processed locally by lib/auth_client.lua and are never transmitted. The server consumes the challenge, applies five failed-proof attempts followed by a five-minute lockout, and stores the authenticated user session in memory only. Disabling, re-enabling, or revoking a user increments auth_epoch and invalidates earlier user sessions. Accounts whose owner is no longer an active customer in this installation are filtered from account lists and denied for read/transfer operations.

Current policy:
- Customer: ATM or shop device; may list/read only active accounts owned by their NOVA ID and transfer only from their own active accounts.
- Banker: banker device; may list active customer accounts, open accounts for active customers, and read active account/history records. Banker transfers are disabled.
- Merchant: shop device; login is available, but payment operations are not implemented.

lib/authorization.lua checks user session validity, role permissions, and account ownership for every bank_service operation. Client-supplied request fields cannot override owner or role values. PBKDF2 runs in CC:Tweaked Lua during login; benchmark the configured iteration count on target hardware. Password reset and account recovery are not implemented.

## NOVA ADMIN target lifecycle
The following describes the intended full lifecycle. Only offline key provisioning, local primary bootstrap, signed short-lived commands, replay checks, and local device approval are implemented today. Interactive administrator login sessions, challenge-response login, key rotation/recovery, and remote command transport remain incomplete.

1. Create: initialize the first administrator through a local, owner-controlled bootstrap ceremony while the server is in an uninitialized administrative state.
2. Provision: generate the Ed25519 signing key in a trusted offline environment; import only its public key and display the public fingerprint for verification.
3. Pin: register the public key and administrator ID on the central server. The private key is not uploaded.
4. Login: server issues a fresh challenge; the credential signs a transcript bound to installation ID, server identity, challenge, and protocol version.
5. Session: server creates a short-lived admin session with explicit scope and expiry.
6. Operate: each privileged command is separately signed and checked for permission, freshness, target, and confirmation.
7. Logout/expiry: invalidate the session and its outstanding command tokens.
8. Rotate: enroll a replacement public key, verify access, then retire the previous key after a recovery window.
9. Revoke: mark the administrator credential revoked and invalidate sessions.
10. Recover: use a separately provisioned recovery credential and documented owner-controlled procedure. The server must not keep a plaintext copy of the primary private key.

## Permission model

Authorization is server-side and deny-by-default. Permissions are named capabilities, not client-side menu visibility.

| Role | Default scope |
|---|---|
| Customer | Own account balances/history and transfers from owned accounts on ATM/shop devices |
| Banker | Open customer accounts and read account/history records on an approved banker device; transfers disabled |
| Merchant | Authentication on an approved shop device; payment actions not implemented yet |
| ATM | Customer-facing requests; no direct ledger write |
| Shop Terminal | Merchant payment requests; no direct ledger write |
| Backup Server | Receive/store backup artifacts; restore only if separately granted |
| Monitoring | Read health and permitted metrics |
| Delegated Administrator | Explicitly granted administrative capabilities |
| Primary NOVA ADMIN | Intended full installation administration, subject to server verification and audit; current destructive actions remain disabled |

Example capabilities:
- device.read, device.enroll.approve, device.disable, device.revoke
- customer.read, customer.create, customer.disable, customer.restore
- account.read, account.open, account.freeze, account.adjust
- transaction.read, transaction.refund.authorize, transaction.report
- banker.manage, merchant.manage, card.issue, card.revoke
- backup.create, backup.read, backup.restore
- config.read, config.change, software.update
- process.read, process.stop, process.force_stop, process.restart
- system.shutdown, admin.credential.rotate, admin.credential.revoke

Primary authority is represented by a server-recognized administrator identity and policy, not by a client-supplied boolean or role name. Every grant, revoke, and use of privileged capability is audited. No delegated administrator may grant themselves additional capabilities.

## Destructive action target flow
This flow is a design target. The current NOVA ADMIN verifier has no configured confirmation-token provider, so destructive operations are deliberately rejected before execution.

1. Client requests operation and target.
2. Server checks permission and returns a preview describing exact effects.
3. Client displays the preview and asks for explicit confirmation.
4. Client submits a short-lived confirmation token bound to the exact operation, target, and request ID.
5. Server rechecks session, permission, target state, and token before execution.
6. Server records result and audit event.
7. High-impact actions may require a second distinct administrator approval.
