# NOVA Bank Device Layout

Current assignments:
- Computer 251: Central Server
- Computer 250: Banker Workstation
- Computer 252: Shop Terminal
- Computer 253: ATM

Connect a modem to every computer. Keep the central server in a protected room and powered on.

~~~text
[250 BANKER] ----\
[252 SHOP] ------- MODEM / REDNET ---- [251 CENTRAL SERVER]
[253 ATM] --------/                          |
                                         [GitHub settings]
~~~

Each computer downloads its role from `settings.lua` using its own computer ID. Restart computers after changing assignments on GitHub.
