local common = dofile("lib/common.lua")
local ok, config = pcall(common.loadConfig)
if not ok then printError(config); return end
if config.role ~= "server" then printError("This computer is not assigned the server role."); return end
local modemOk = pcall(common.openModem)
if not modemOk then printError("No modem found. Attach a modem."); return end
local DATA_DIR, DB_PATH, BACKUP_PATH, TEMP_PATH = "data", "data/bank.db", "data/bank.db.bak", "data/bank.db.tmp"
local PROTOCOL = config.protocol or common.PROTOCOL
local settingsOk, settings = pcall(dofile, "settings.lua")
if not settingsOk or type(settings) ~= "table" then printError("Cannot load central device settings."); return end
if not fs.exists(DATA_DIR) then fs.makeDir(DATA_DIR) end
local function newDatabase() return {schema=1,next_account=100001,next_transaction=1,accounts={},transactions={}} end
local function readDatabase(path)
 if not fs.exists(path) then return nil end
 local h=fs.open(path,"r"); if not h then return nil end
 local raw=h.readAll(); h.close()
 local good,data=pcall(textutils.unserialize,raw)
 if good and type(data)=="table" and data.schema==1 and type(data.accounts)=="table" and type(data.transactions)=="table" then return data end
 return nil
end
local db=readDatabase(DB_PATH)
if not db then
 if fs.exists(DB_PATH) then db=readDatabase(BACKUP_PATH); if not db then printError("Database and backup are invalid. Server stopped to protect data."); return end; print("WARNING: Restored database from backup.")
 else db=newDatabase() end
end
local function saveDatabase()
 local h=fs.open(TEMP_PATH,"w"); if not h then return false,"Cannot write temporary database." end
 local okWrite,err=pcall(h.write,textutils.serialize(db)); h.close()
 if not okWrite then return false,tostring(err) end
 if fs.exists(BACKUP_PATH) then fs.delete(BACKUP_PATH) end
 if fs.exists(DB_PATH) then local moved,moveErr=pcall(fs.move,DB_PATH,BACKUP_PATH); if not moved then return false,tostring(moveErr) end end
 local moved,moveErr=pcall(fs.move,TEMP_PATH,DB_PATH)
 if not moved then if fs.exists(BACKUP_PATH) and not fs.exists(DB_PATH) then pcall(fs.move,BACKUP_PATH,DB_PATH) end; return false,tostring(moveErr) end
 return true
end
local function getRole(sender)
 local device=settings.computers and settings.computers[tostring(sender)]
 return type(device)=="table" and device.role or nil
end
local function reply(sender,request,payload)
 payload.request_id=request.request_id
 rednet.send(sender,payload,PROTOCOL)
end
local function record(kind,account,amount,note)
 local id="NOVA-"..tostring(db.next_transaction); db.next_transaction=db.next_transaction+1
 db.transactions[#db.transactions+1]={id=id,kind=kind,account=account,amount=amount,note=note or "",timestamp=os.epoch("utc")}
 return id
end
local function validName(name) return type(name)=="string" and #name>=1 and #name<=32 and name:match("^[%w _%-]+$")~=nil end
local function handle(sender,m)
 if type(m)~="table" or type(m.type)~="string" then return end
 local role=getRole(sender)
 if not role then reply(sender,m,{ok=false,error="This computer is not registered in NOVA settings."}); return end
 if m.type=="PING" then reply(sender,m,{ok=true,bank=config.bank_name or "NOVA Bank",server_id=os.getComputerID(),status="ONLINE",version="0.4.0"}); return end
 if m.type=="CREATE_ACCOUNT" then
  if role~="banker" then reply(sender,m,{ok=false,error="Only the banker workstation can create accounts."}); return end
  if not validName(m.owner) then reply(sender,m,{ok=false,error="Use 1-32 letters, numbers, spaces, underscores, or hyphens."}); return end
  local id=tostring(db.next_account); db.next_account=db.next_account+1
  db.accounts[id]={id=id,owner=m.owner,balance=0,status="ACTIVE",created=os.epoch("utc")}
  local tx=record("ACCOUNT_OPENED",id,0,"Account created")
  local saved,err=saveDatabase()
  if not saved then db.accounts[id]=nil; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Database save failed: "..err}); return end
  print("Created NOVA ID "..id.." for "..m.owner)
  reply(sender,m,{ok=true,account=id,owner=m.owner,balance=0,transaction=tx}); return
 end
 if m.type=="BALANCE" or m.type=="HISTORY" then
  if role~="atm" and role~="banker" and role~="shop" then reply(sender,m,{ok=false,error="This terminal role cannot access customer accounts."}); return end
  local id=tostring(m.account or ""); local account=db.accounts[id]
  if not account then reply(sender,m,{ok=false,error="NOVA ID not found."}); return end
  if m.type=="BALANCE" then reply(sender,m,{ok=true,account=id,owner=account.owner,balance=account.balance,status=account.status})
  else
   local items={}
   for i=math.max(1,#db.transactions-19),#db.transactions do local tx=db.transactions[i]; if tx.account==id then items[#items+1]=tx end end
   reply(sender,m,{ok=true,items=items})
  end
  return
 end
 if m.type=="CREDIT" or m.type=="DEBIT" then
  if role~="banker" then reply(sender,m,{ok=false,error="Only the banker workstation can adjust balances."}); return end
  local id=tostring(m.account or ""); local account=db.accounts[id]; local amount=tonumber(m.amount)
  if not account then reply(sender,m,{ok=false,error="NOVA ID not found."}); return end
  if not amount or amount<1 or amount>1000000000 or amount%1~=0 then reply(sender,m,{ok=false,error="Amount must be a whole number between 1 and 1000000000."}); return end
  if m.type=="DEBIT" and account.balance<amount then reply(sender,m,{ok=false,error="Insufficient funds."}); return end
  local previous=account.balance
  if m.type=="CREDIT" then account.balance=account.balance+amount else account.balance=account.balance-amount end
  local tx=record(m.type,id,amount,"Banker adjustment")
  local saved,err=saveDatabase()
  if not saved then account.balance=previous; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Database save failed: "..err}); return end
  print(m.type.." "..amount.." marks for NOVA ID "..id)
  reply(sender,m,{ok=true,balance=account.balance,transaction=tx}); return
 end
 if m.type=="TRANSFER" or m.type=="PAY" then reply(sender,m,{ok=false,error="Transfers and payments are disabled until customer PIN authentication is implemented and tested."}); return end
 reply(sender,m,{ok=false,error="Unknown banking request."})
end
print("NOVA BANK CENTRAL SERVER")
print("Server computer ID: "..os.getComputerID())
print("Database: "..DB_PATH)
local count=0; for _ in pairs(db.accounts) do count=count+1 end
print("Accounts loaded: "..count)
print("Status: ONLINE")
print("Commands: help, status, accounts, backup, stop")
local running=true
local function networkLoop()
 while running do
  local sender,message=rednet.receive(PROTOCOL)
  local good,err=pcall(handle,sender,message)
  if not good then printError("Request error: "..tostring(err)); rednet.send(sender,{ok=false,error="Internal server error."},PROTOCOL) end
 end
end
local function consoleLoop()
 while running do
  write("NOVA SERVER> "); local command=read()
  if command=="help" then print("Commands: help, status, accounts, backup, stop")
  elseif command=="status" then print("Status: ONLINE | Computer ID: "..os.getComputerID())
  elseif command=="accounts" then for id,a in pairs(db.accounts) do print(id.." | "..a.owner.." | "..a.balance.." marks | "..a.status) end
  elseif command=="backup" then local h=fs.open(BACKUP_PATH,"w"); if h then h.write(textutils.serialize(db)); h.close(); print("Backup written to "..BACKUP_PATH) else printError("Backup failed.") end
  elseif command=="stop" then running=false; print("Server stopping."); return
  else print("Unknown command. Type help.") end
 end
end
parallel.waitForAny(networkLoop,consoleLoop)
