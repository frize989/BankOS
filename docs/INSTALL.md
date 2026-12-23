# NOVA Bank Installation and Auto-Update

## Requirements
- Minecraft 1.21.1 with NeoForge.
- CC:Tweaked installed and working.
- One computer and one modem for each bank terminal.
- A modem connected to the central server computer.
- CC:Tweaked HTTP enabled for downloading updates.

## Initial installation
On every computer, enter:

~~~lua
wget https://raw.githubusercontent.com/frize989/BankOS/main/install.lua install.lua
install
~~~

The installer downloads the current programs and creates `config/local.lua` if it does not exist.

## Configure the central server
Edit the local configuration:

~~~lua
edit config/local.lua
~~~

Use:

~~~lua
return {
  role = "server",
  bank_name = "NOVA Bank",
  server_id = 0,
  protocol = "nova_bank_v1",
  auto_update = true
}
~~~

Start once manually:

~~~lua
nova server
~~~

Write down the Server computer ID shown on screen. Stop the program with Ctrl+T only when you need to return to the computer shell.

## Configure each client
On each ATM, banker, or shop computer, edit `config/local.lua`. Example ATM:

~~~lua
return {
  role = "atm",
  bank_name = "NOVA Bank",
  server_id = 246,
  protocol = "nova_bank_v1",
  auto_update = true
}
~~~

Replace `246` with the actual server computer ID. Use role `banker` or `shop` on those computers.

## Automatic updates and startup
After installation, the computer's `startup.lua` runs automatically when the computer starts or Minecraft reloads the computer. It:
1. Checks GitHub for the latest installer.
2. Downloads the current project files.
3. Keeps the local `config/local.lua` unchanged.
4. Starts the role configured in `config/local.lua`.

Every computer updates independently when it starts. Keep HTTP enabled for automatic updates. If GitHub is unavailable, the updater reports the problem and the computer continues with its installed files.

To update a running computer immediately, enter:

~~~lua
nova update
~~~

The update replaces program files on disk. Restart the computer or restart the relevant NOVA program to run the new code.

## Important
This clean-start release is only the installation and network foundation. It does not yet create accounts, hold balances, process payments, issue floppy cards, or provide cryptographic security. Do not use it to manage valuable items or currency.
