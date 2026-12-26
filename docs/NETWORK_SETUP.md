# Central BankOS Server and Client Setup

This guide brings up the authenticated device channel, separate user login, server-side RBAC, and the early central ledger service. After copying files to a computer, boot into the NOVA menu with startup.lua; the menu exposes setup and banking diagnostics. This is still an early development system, not production banking.

## 1. Prepare the central server

Create the empty journal once on a new server:

~~~text
lua src/server/initialize_database.lua
~~~

The script requires a typed confirmation and refuses to overwrite an existing journal. It does not create administrator credentials, devices, accounts, or funds.

On a trusted workstation, generate a static server X25519 identity:

~~~powershell
python tools/provision_server_key.py --output-dir server-keys --export-runtime-hex
~~~

Transfer server-x25519-runtime.hex securely to /keys/server-x25519-runtime.hex on the central computer. Keep the PEM backup encrypted and offline. Copy config/server.example.lua to /config/bankos-server.lua, then set the installation ID. Use the same ID in every device enrollment request and client configuration.

Initialize the primary NOVA ADMIN on the server:

~~~powershell
python tools/provision_admin_key.py --output-dir admin-keys
~~~

Keep admin-signing-private.pem offline. Copy the printed public key hex. On the central computer, run:

~~~text
lua src/server/bootstrap_admin.lua
~~~

Paste the public key and type the exact owner confirmation phrase shown by the script. Record the generated admin ID.

## 2. Provision and import a device

On a trusted workstation, generate device identity keys:

~~~powershell
python tools/provision_device_keys.py --output-dir device-keys --export-x25519-runtime-hex
~~~

Keep the Ed25519 signing key offline. Transfer the X25519 runtime key securely to /keys/device-x25519-runtime.hex on the device. Never copy the Ed25519 private key into Minecraft.

Create the signed enrollment request:

~~~powershell
python tools/sign_device_enrollment.py --ed25519-private-key device-keys/device-ed25519-private.pem --ed25519-public-hex YOUR_ED25519_PUBLIC_HEX --x25519-public-hex YOUR_X25519_PUBLIC_HEX --installation-id YOUR_INSTALLATION_ID --requested-role atm --computer-id 42 --software-version 0.1.0-dev --provisioning-id atm-lobby-01 --output atm-lobby-01.enrollment.json
~~~

Transfer the JSON request to /data/enrollments/atm-lobby-01.json on the central computer, then run:

~~~text
lua src/server/import_enrollment.lua
~~~

The script verifies the offline Ed25519 signature and adds the device in pending state. It cannot approve or activate a device. Review the request list with lua src/server/pending_enrollments.lua before creating the approval command.

## 3. Approve with NOVA ADMIN

On the central computer, start the local signed-command console:

~~~text
lua src/server/admin_console.lua
~~~

On the trusted workstation, create a short-lived primary-admin command. PowerShell example:

~~~powershell
$now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
python tools/sign_admin_command.py --private-key admin-keys/admin-signing-private.pem --installation-id YOUR_INSTALLATION_ID --admin-id YOUR_ADMIN_ID --command-id approve-atm-lobby-01 --issued-at $now --expires-at "$($now + 30000)" --operation device.enroll.approve --target dev-REPLACE_WITH_DEVICE_FINGERPRINT --params-json '{"assigned_role":"atm"}' --output approve-atm-lobby-01.admin-command.json
~~~

Paste the complete one-line JSON envelope into the local NOVA ADMIN console. Only a primary administrator may approve a pending device. Approval changes the device to active and initializes its server-side handshake counters in the same journal commit.

The console does not accept unsigned commands. It currently has no destructive confirmation-token provider, so destructive operations such as process stop, device disable, and device revoke intentionally fail closed. Do not remove that guard to make a command work.

## 4. Initialize user authentication

After the central database exists, initialize the durable authentication challenge counter once:

~~~text
lua src/server/initialize_auth.lua
~~~

Do not delete or recreate the database to reset authentication counters. A missing counter state is a maintenance condition.

## 5. Provision a user credential

On a trusted workstation, create a customer passphrase verifier bundle:

~~~powershell
python tools/provision_user_credential.py --user-id customer_001 --display-name "Customer One" --role customer --output customer_001.user-credential.json
~~~

The tool prompts for a passphrase twice. Use a unique passphrase of at least 16 characters. The plaintext passphrase is never written to the file; the bundle contains a random salt and SCRAM-style verifier keys. The default 20,000 PBKDF2 iterations must be benchmarked on the target CC:Tweaked computer; raising the value improves offline guessing resistance but increases login CPU time. The client yields periodically during the pure-Lua PBKDF2 loop so other CC:Tweaked tasks can run.

Transfer the bundle securely to /data/user-enrollments/customer_001.json on the server and import it:

~~~text
lua src/server/import_user.lua
~~~

Review pending credentials:

~~~text
lua src/server/pending_users.lua
~~~

Approve a customer only with a primary-signed NOVA ADMIN command:

~~~powershell
$now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
python tools/sign_admin_command.py --private-key admin-keys/admin-signing-private.pem --installation-id YOUR_INSTALLATION_ID --admin-id YOUR_ADMIN_ID --command-id approve-customer-001 --issued-at $now --expires-at "$($now + 30000)" --operation user.enroll.approve --target customer_001 --params-json '{"assigned_role":"customer"}' --output approve-customer-001.admin-command.json
~~~

Paste the complete envelope into the local NOVA ADMIN console. The approved role must match the role requested in the credential bundle. Banker credentials require an explicitly requested banker role and a primary approval; banker logins work only from an approved banker device.

## 6. Start the central server

On the central computer:

~~~text
lua src/server/main.lua
~~~

The server opens attached Rednet modems and accepts authenticated device sessions. It supports system.ping, user authentication challenge/proof/logout, and the early bank_service operations account.list, account.balance, account.open, transaction.history, transaction.status, and transaction.transfer. Every financial request requires both an active device session and a separate active user session. User roles, account ownership, request schemas, and per-user operation rate limits are checked server-side.

The server requires an existing healthy database, initialized auth_meta counter, active device registry, and /keys/server-x25519-runtime.hex. It never initializes a missing database or authentication counter during normal startup.

## 7. Prepare the device client

Copy config/client.example.lua to /config/bankos-client.lua and set:
- the installation ID,
- the active device ID returned by enrollment,
- the central computer's Rednet ID,
- the pinned server X25519 public key printed by the server key provisioning tool.

The device must have /keys/device-x25519-runtime.hex. Initialize the per-device counter journal once:

~~~text
lua src/client/initialize_counters.lua
~~~

This script refuses to overwrite an existing journal and asks for a typed confirmation. New counter journals also initialize the durable request ID counter. Existing devices whose journals predate this field must run lua src/client/migrate_request_counter.lua once from the NOVA menu; the migration preserves handshake counters and does not reset them. Never copy a counter journal between devices or reset it to fix a connection problem.

Run the customer/banker terminal:

~~~text
lua src/client/banking_terminal.lua
~~~

The terminal performs device authentication, then SCRAM-style user challenge-response. Customers on ATM/shop devices can list only their own active accounts, view balances/history, and transfer from their own accounts. Bankers on banker devices can list active accounts with owner IDs, view account data, and open accounts for active customers. Merchant operations are not enabled. Transfers display a preview and require typing TRANSFER. The client durably saves the exact payload and a generated request ID before sending; after a timeout, use Reconcile pending transfer and never invent a new ID for the same payment. The terminal does not create initial funds; account funding/deposits are not implemented yet.

The separate ping utility remains available:

~~~text
lua src/client/ping.lua
~~~

## Optional automatic diagnostic startup

By default, nova.lua shows its interactive menu on every boot. To automatically start the central BankOS server or run one client ping after the mandatory updater check, copy config/role.example.lua to /config/bankos-role.lua and set auto_start = true with role = central_server or role = diagnostic_client. Auto-starting central_server enables user authentication and the currently implemented account operations; only enable it on the intended central computer. The local role file is never overwritten by the updater.

## Current limitations

- Device and user enrollment are imported from local files, not submitted over Rednet.
- The admin console is local-only; signed commands are not transported over Rednet.
- The admin confirmation-token workflow is not implemented. Destructive admin commands fail closed.
- User registration uses a SCRAM-style challenge-response but is an early implementation; PBKDF2 login performance must be benchmarked in-game.
- Password reset, credential recovery, customer card/PIN workflows, banker second-person approval, merchant payments, deposits, cash withdrawals, and initial account funding are not implemented.
- The Rednet server is launched manually or through optional local central_server auto-start, not by a production role supervisor.
- Static-static X25519 has no forward secrecy. CC:Tweaked files are not secure key storage.
- The append-only database hash chain has no anti-rollback guarantee.
- The protocol and service tests are committed smoke tests; they have not been run in Minecraft.
