# Network Diagnostic Setup

This guide brings up the early authenticated device channel and a ping-only server. After copying files to a computer, boot into the NOVA menu with startup.lua; the menu exposes the setup and diagnostic scripts. It does not configure production banking, customer login, or payment operations.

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

## 4. Start the diagnostic server

On the central computer:

~~~text
lua src/server/main.lua
~~~

The server opens attached Rednet modems and accepts authenticated device sessions. Its only successful application operation is system.ping; all other message types receive operation_not_enabled. It does not call bank_service.lua or the ledger.

The server requires an existing healthy database and /keys/server-x25519-runtime.hex. It never initializes a missing database or counter record during normal startup.

## 5. Prepare the device client

Copy config/client.example.lua to /config/bankos-client.lua and set:
- the installation ID,
- the active device ID returned by enrollment,
- the central computer's Rednet ID,
- the pinned server X25519 public key printed by the server key provisioning tool.

The device must have /keys/device-x25519-runtime.hex. Initialize the per-device counter journal once:

~~~text
lua src/client/initialize_counters.lua
~~~

This script refuses to overwrite an existing journal and asks for a typed confirmation. Never copy a counter journal between devices or reset it to fix a connection problem.

Run the diagnostic ping:

~~~text
lua src/client/ping.lua
~~~

A successful result confirms the device handshake, server proof, encrypted request/response frame, and the server's diagnostic handler. It does not prove that customer authentication, banker authentication, financial authorization, or transfers work.

## Optional automatic diagnostic startup

By default, nova.lua shows its interactive menu on every boot. To automatically start the ping-only server or run one client ping after the mandatory updater check, copy config/role.example.lua to /config/bankos-role.lua and set auto_start = true with role = diagnostic_server or role = diagnostic_client. Do not configure any other role value; financial roles are not implemented. The local role file is never overwritten by the updater.

## Current limitations

- Device enrollment is imported from a file, not sent over Rednet.
- The admin console is local-only; signed commands are not transported over Rednet.
- The admin confirmation-token workflow is not implemented. Destructive commands fail closed.
- The Rednet adapters are started manually, not by the role boot process.
- Static-static X25519 has no forward secrecy. CC:Tweaked files are not secure key storage.
- The append-only database hash chain has no anti-rollback guarantee.
- The protocol and transport tests are committed smoke tests; they have not been run in Minecraft.
