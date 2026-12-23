local common=dofile("lib/common.lua")
local ok,config=pcall(common.loadConfig)
if not ok then printError(config); return end
local modemOk=pcall(common.openModem)
if not modemOk then printError("No modem found. Attach a modem."); return end
local role=({...})[1] or config.role
if role~=config.role then printError("Role mismatch. Assigned role: "..tostring(config.role)); return end
local serverId=tonumber(config.server_id) or 0
if serverId<=0 then printError("Central server ID is missing from settings.lua."); return end
local protocol=config.protocol or common.PROTOCOL
local counter=0
local function ask(message)
 counter=counter+1; message.request_id=tostring(os.getComputerID()).."-"..tostring(os.epoch("utc")).."-"..counter
 rednet.send(serverId,message,protocol)
 local timer=os.startTimer(6)
 while true do
  local event,a,b=os.pullEvent()
  if event=="rednet_message" and a==serverId and type(b)=="table" and b.request_id==message.request_id then
   if not b.ok then printError(b.error or "Request failed."); return nil end
   return b
  elseif event=="timer" and a==timer then printError("The central server did not respond."); return nil end
 end
end
local function accountInput() write("NOVA ID: "); return read() end
local function amountInput() write("Amount in marks: "); return tonumber(read()) end
local function showBalance()
 local r=ask({type="BALANCE",account=accountInput()})
 if r then print("NOVA ID: "..r.account); print("Customer: "..r.owner); print("Balance: "..r.balance.." marks"); print("Status: "..r.status) end
end
local function showHistory()
 local r=ask({type="HISTORY",account=accountInput()})
 if r then print("Recent transactions:"); if #r.items==0 then print("No transactions found.") end; for _,tx in ipairs(r.items) do print(tx.id.." | "..tx.kind.." | "..tx.amount.." marks") end end
end
local function bankerMenu()
 while true do
  print(""); print("NOVA BANKER WORKSTATION"); print("1. Open customer account"); print("2. Credit marks"); print("3. Debit marks"); print("4. Check account balance"); print("5. View transaction history"); print("0. Exit")
  write("> "); local c=read()
  if c=="1" then write("Customer name: "); local r=ask({type="CREATE_ACCOUNT",owner=read()}); if r then print("Account created."); print("NOVA ID: "..r.account); print("Customer: "..r.owner); print("Opening balance: 0 marks") end
  elseif c=="2" or c=="3" then local id=accountInput(); local amount=amountInput(); if amount then local r=ask({type=c=="2" and "CREDIT" or "DEBIT",account=id,amount=amount}); if r then print("New balance: "..r.balance.." marks"); print("Transaction: "..r.transaction) end else printError("Invalid amount.") end
  elseif c=="4" then showBalance()
  elseif c=="5" then showHistory()
  elseif c=="0" then return
  else print("Unknown option.") end
 end
end
local function atmMenu()
 while true do
  print(""); print("NOVA ATM"); print("1. Check balance"); print("2. View transaction history"); print("0. Exit")
  write("> "); local c=read()
  if c=="1" then showBalance() elseif c=="2" then showHistory() elseif c=="0" then return else print("Unknown option.") end
 end
end
local function shopMenu()
 print("NOVA PAY SHOP TERMINAL")
 print("Payments are disabled until customer PIN authentication is implemented.")
 print("0. Exit"); read()
end
print("NOVA BANK / "..string.upper(role))
print("Computer ID: "..os.getComputerID())
print("Central server ID: "..serverId)
local ping=ask({type="PING"})
if not ping then return end
print("Connected to "..tostring(ping.bank).." | Server "..tostring(ping.server_id))
if role=="banker" then bankerMenu() elseif role=="atm" then atmMenu() elseif role=="shop" then shopMenu() else printError("Unsupported terminal role.") end
