-- Optional local boot behavior. Copy to /config/bankos-role.lua.
-- This example deliberately defaults to the interactive menu.
return {
    auto_start = false,
    role = "menu", -- menu | diagnostic_server | diagnostic_client
}
