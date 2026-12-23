# NOVA Bank Installation

## Requirements
- Minecraft 1.21.1 with NeoForge.
- CC:Tweaked installed and working.
- One computer and one modem for each bank terminal.
- A modem connected to the central server computer.
- CC:Tweaked HTTP enabled for downloading the installer.

## Install on every computer
Enter these commands in the computer:

~~~lua
wget https://raw.githubusercontent.com/frize989/BankOS/main/install.lua install.lua
install
~~~

Wait until the installer prints: NOVA Bank installation complete.

## Configure the central server
Open the configuration file:

~~~lua
edit config/local.lua
~~~

Use these settings:

~~~lua
return {
  role = "server",
  bank_name = "NOVA Bank",
  server_id = 0,
  protocol = "nova_bank_v1"
}
~~~

Start the server:

~~~lua
nova server
~~~

Write down the Server computer ID shown on screen. Keep the server running.

## Configure an ATM
Install the files on the ATM computer. Edit config/local.lua:

~~~lua
return {
  role = "atm",
  bank_name = "NOVA Bank",
  server_id = 5,
  protocol = "nova_bank_v1"
}
~~~

Replace 5 with the actual server computer ID. Start the ATM:

~~~lua
nova atm
~~~

Choose 1. Test connection. A successful connection displays the bank name, server ID, and online status.

## Other terminal roles
Use the same client configuration and commands:
- Banker: nova banker
- Shop: nova shop

## Important
This clean-start release is only the installation and network foundation. It does not yet create accounts, hold balances, process payments, issue floppy cards, or provide cryptographic security. Do not use it to manage valuable items or currency. Those features will be added and tested in separate releases.
