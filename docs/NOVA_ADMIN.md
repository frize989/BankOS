# NOVA ADMIN Registry and Service Supervisor

## First primary administrator
The initial registry is created locally on the BankOS server by lua src/server/bootstrap_admin.lua. Generate the Ed25519 keypair offline with python tools/provision_admin_key.py; import only the printed public key. The private key never enters the game. Bootstrap requires the exact local confirmation phrase INITIALIZE NOVA ADMIN ON THIS COMPUTER and refuses to overwrite an existing registry.

The administrator ID is derived from the first 12 bytes of SHA-256(public key). It is an identifier, not a secret.

## Delegated administrators
Only the primary NOVA ADMIN can use the registry management API to grant or revoke delegated administrators. Delegated permissions can include process list/status/stop/force-stop/restart, session termination, and selected device lifecycle operations. System-wide actions and credential management are not delegable. The primary key cannot be revoked through the ordinary delegated revocation method; a separate recovery ceremony is required.

## Signing commands offline
The operator can sign a command envelope on a trusted workstation with `tools/sign_admin_command.py` and an Ed25519 private PEM key. Example:

```powershell
python tools/sign_admin_command.py --private-key admin-signing-private.pem --installation-id YOUR_INSTALLATION_ID --admin-id YOUR_ADMIN_ID --command-id cmd-unique-001 --issued-at 1700000000000 --expires-at 1700000030000 --operation process.list --output command.json
```

Use current Unix epoch milliseconds for timestamps and a new command ID every time. The confirmation-token workflow is not implemented yet, so destructive operations are currently rejected even if the command is signed. Do not generate or assume a valid token. Do not send the private key to the Minecraft computer. The signed JSON envelope is the only artifact sent to BankOS. Run lua src/server/admin_console.lua to open the local signed-command console. It accepts a pasted one-line JSON envelope and routes verified operations through the dispatcher. It is local-only; signed admin commands are not transported over Rednet.

## Signed commands
`lib/admin.lua` verifies an Ed25519 signature over a newline-delimited canonical command payload. It checks installation binding, administrator status, time window, operation allowlist, permission, and command replay. The command ID is persisted before authorization is returned, so a crash can consume a command but cannot make it reusable.

Destructive commands require a short-lived confirmation token and an injected server-side `verifyConfirmation` callback. If that verifier is not configured, destructive commands are denied. A signature alone is not treated as a confirmation.

## Service supervisor
`lib/supervisor.lua` manages only BankOS service handlers registered by BankOS. Services expose a short, non-blocking event handler and optional stop hook. The supervisor dispatches events and records service transitions.

`forceStop` detaches the registered handler. It does not kill an arbitrary Lua program, Minecraft process, or Windows process. Handlers must never block on `os.pullEvent` or perform long synchronous work. The updater and bootloader are outside the remotely managed service set.

`lib/admin_dispatch.lua` connects the verifier to the cooperative supervisor. `lib/admin_console.lua` provides a local console that accepts signed JSON envelopes only; it does not offer unsigned bypass commands. Wire the registry callback as `function(op, params, actor) return registry:handleCommand(op, params, actor) end`. It implements process list/status/stop/force-stop/restart and exposes callback hooks for session termination, device lifecycle, administrator registry changes, and system control. The local console wires device approval/enable/disable/revoke to the device registry and user credential approval/disable/enable/revoke to the user registry. Device and user enrollment approvals are primary-only. Destructive commands, including process stop and device disable/revoke, fail closed because a confirmation-token verifier is not configured; no confirmation bypass is provided.

## In-game smoke tests
Run on a disposable CC:Tweaked computer after installing the repository files:
- `lua tests/in_game/supervisor_smoke.lua`
- `lua tests/in_game/admin_registry_smoke.lua`
- `lua tests/in_game/admin_verify_smoke.lua`
- `lua tests/in_game/admin_dispatch_smoke.lua`

The tests use public test-vector keys and temporary files. They are committed but have not yet been executed in Minecraft.

## Filesystem and audit caveats
The registry, replay state and audit logs are ordinary CC:Tweaked files. A world/server operator with filesystem access can alter them. This is not tamper-proof storage or a secure enclave. Production authorization remains blocked until server-side integration, durable storage semantics, signed-command provisioning, and recovery are tested.
