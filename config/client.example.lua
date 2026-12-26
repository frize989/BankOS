-- Copy to /config/bankos-client.lua and fill in the endpoint values.
-- This file is local runtime configuration and must not be committed.
return {
    installation_id = "REPLACE_WITH_INSTALLATION_ID",
    device_id = "REPLACE_WITH_APPROVED_DEVICE_ID",
    rednet_server_id = 0,
    pinned_server_x25519_public_key = "REPLACE_WITH_64_HEX_CHAR_PUBLIC_KEY",
    device_x25519_key_path = "/keys/device-x25519-runtime.hex",
    counter_database_path = "/data/network-counters.journal",
    request_timeout_seconds = 5,
}
