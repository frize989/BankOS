-- Public configuration only. Never put private signing keys here.
return {
    bankos_version = "0.1.0-dev",
    release_sequence = 0,

    -- Set this to the 64-character lowercase/uppercase hex Ed25519 public key
    -- used to sign release/manifest.json. Keep the matching private key offline.
    -- Empty means updates are checked but never installed.
    release_public_key = "",

    github_api = "https://api.github.com/repos/frize989/BankOS/releases/latest",
    github_raw = "https://raw.githubusercontent.com/frize989/BankOS",
}
