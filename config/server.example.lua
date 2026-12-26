-- Copy to /config/bankos-server.lua and set the installation ID.
-- This file is local runtime configuration and must not be committed.
return {
    installation_id = "REPLACE_WITH_INSTALLATION_ID",
    database_path = "/data/bankos.journal",
    server_key_path = "/keys/server-x25519-runtime.hex",
    session_ttl_ms = 300000,
    max_sessions = 128,
    max_wire_bytes = 140000,
    max_hello_bytes = 4096,
    rate_window_ms = 10000,
    max_messages_per_sender = 30,

    -- Authenticated banking service limits.
    user_session_ttl_ms = 300000,
    user_max_sessions = 128,
    auth_max_pending_challenges = 256,
    auth_rate_window_ms = 60000,
    auth_requests_per_window = 10,
    auth_rate_buckets = 1024,
    bank_rate_window_ms = 10000,
    bank_requests_per_window = 20,
    bank_rate_buckets = 1024,
}
