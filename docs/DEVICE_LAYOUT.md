# NOVA Bank Device Layout

## Start with a small test room
Place one central server computer and one ATM computer. Connect a modem to each.

~~~text
[ATM COMPUTER] )))) wireless Rednet (((( [CENTRAL SERVER]
     MODEM                                  MODEM
~~~

Keep both computers close together for the first test. If using wired modems, connect them with network cable.

## Expand after the connection test works
- Central server: one computer with a modem. Configure `role = "server"`.
- Banker workstation: one computer with a modem. Configure `role = "banker"`.
- ATMs: one computer with a modem at each ATM location. Configure `role = "atm"`.
- Shop terminals: one computer with a modem at each checkout. Configure `role = "shop"`.

Set the correct `server_id` on every client. Keep `config/local.lua` specific to each computer.

## Automatic startup
After the role is configured, restart the computer. It checks for updates and launches the configured role automatically. The server computer should be started before the client terminals.

Monitors and disk drives can be added later. This foundation release does not use them yet. Keep the central server in a protected room.
