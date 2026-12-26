# In-Game Smoke Tests

Run these tests only on a disposable CC:Tweaked computer with the repository installed at the root. Do not run them against a live banking installation or production data.

Run each test individually from the computer terminal:

```text
lua tests/in_game/crypto_smoke.lua
lua tests/in_game/updater_recovery_smoke.lua
lua tests/in_game/supervisor_smoke.lua
lua tests/in_game/admin_registry_smoke.lua
lua tests/in_game/admin_verify_smoke.lua
lua tests/in_game/admin_dispatch_smoke.lua
lua tests/in_game/database_ledger_smoke.lua
lua tests/in_game/database_corruption_smoke.lua
lua tests/in_game/bank_service_smoke.lua
lua tests/in_game/device_registry_smoke.lua
lua tests/in_game/network_counter_store_smoke.lua
lua tests/in_game/network_protocol_smoke_v2.lua
lua tests/in_game/rednet_transport_smoke.lua
lua tests/in_game/user_registry_smoke.lua
lua tests/in_game/auth_service_smoke.lua
lua tests/in_game/bank_authorization_smoke.lua
```

The tests use temporary files under `/data` and remove them after successful completion. If a fixture path already exists, the test should refuse to overwrite it. If a test fails midway, inspect and preserve the fixture before rerunning.

The RFC Ed25519/X25519 test-vector keys and signatures in tests are public test material only. Never reuse them for an actual installation. Network protocol tests use mock device/database records for the in-memory handshake path and cover peer binding, replay, tampering, expiry, server restart, forged server proof, and disable/re-enable session invalidation; the counter-store test exercises the local journal, durable request IDs, and a legacy counter migration separately. Admin dispatch tests include the device-approval callback path but use a fake verifier. The user-auth tests cover SCRAM-style challenge-response, single-use challenges, password rejection, user lockout state, user disable invalidation, and account ownership authorization. The bank authorization test checks customer and banker account listing scopes, disabled-user invalidation, transaction status, idempotency lookup, and fixture funding. It does not implement a production deposit workflow. No smoke test is a live banking integration.

These scripts are committed test fixtures, not evidence that the tests have been executed. Record the Minecraft version, CC:Tweaked version, result, and any runtime errors when performing real in-game validation.
