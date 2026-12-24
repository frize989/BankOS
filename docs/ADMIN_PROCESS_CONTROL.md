# NOVA ADMIN — Authority and Process Control

## Authority model
The primary NOVA ADMIN identity is the root authority for this BankOS installation. Its credential is a signing key, not a magic username or a role selected in an installer. The central server pins the administrator public key and verifies each privileged command.

Additional administrators receive explicit permission grants. No administrator may silently elevate their own permissions.

## Signed command envelope
Each command is bound to:
- installation ID
- administrator ID
- target device/service/session
- operation and parameters
- unique command ID and nonce
- issued-at and expiry
- required confirmation/approval token
- signature over canonical serialization

The server rejects expired, replayed, malformed, out-of-scope, or revoked commands.

## Process and service manager

BankOS will include an internal supervisor for named BankOS services, such as network listener, ATM service, banker service, shop service, monitoring agent, backup worker, and updater worker.

The supervisor tracks service ID, device ID, state, start time, heartbeat, restart count, and last exit reason. Services must cooperate with cancellation/shutdown events and release locks/resources before exit.

### Supported administrative actions
- list/status BankOS services
- request graceful stop
- force-stop a non-responsive BankOS worker where the runtime permits
- restart a BankOS service
- disable/enable a service
- terminate a user session
- revoke a device and invalidate its sessions
- isolate a device from banking operations
- request controlled computer shutdown/reboot
- initiate installation-wide emergency shutdown

### Important CC:Tweaked limitation
CC:Tweaked is not a general-purpose operating system process manager. Lua programs are not isolated OS processes, and there is no universal safe API to kill arbitrary unrelated Lua programs or Minecraft/Windows processes. BankOS can manage only work it starts and supervises. Cooperative cancellation is preferred. A forced stop may require terminating the owning BankOS runtime; that behavior must be tested and documented for the target version.

The updater/bootloader and recovery path must not be remotely killable by ordinary service-control permissions. Emergency shutdown must preserve transaction journal state and must never interrupt a commit halfway without recovery metadata.

## Destructive-operation safeguards
- Show exact target and impact before confirmation.
- Use a short-lived confirmation token bound to the exact command.
- Require second-person approval for configurable high-impact operations.
- Audit request, authorization decision, execution, and result.
- Never expose private keys, PINs, or session secrets in process listings or logs.

## Planned command family
- nova admin processes
- nova admin process status <id>
- nova admin process stop <id>
- nova admin process kill <id>
- nova admin process restart <id>
- nova admin device revoke <id>
- nova admin session terminate <id>
- nova admin shutdown

The first implementation layer is now present:
- `lib/admin_registry.lua`: local primary-key bootstrap, delegated administrator grants, and delegated revocation.
- `lib/admin.lua`: Ed25519 command verification, operation allowlist, permission checks, expiry checks, and persistent replay-ID consumption.
- `lib/admin_dispatch.lua`: dispatches authorized process operations to the cooperative supervisor and supports fail-closed callback hooks for other services.
- `lib/supervisor.lua`: starts, stops, restarts, lists, and detaches BankOS event handlers.

Implemented process command operations are `process.list`, `process.status`, `process.stop`, `process.force_stop`, and `process.restart`. Destructive commands require a configured confirmation verifier. Callback-backed device/session/system/admin operations are not active until their server-side handlers are wired in.

The command names above are internal operation identifiers, not a finished chat command parser or user interface.
