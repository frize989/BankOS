local common=dofile("lib/common.lua")
local ok,config=pcall(common.loadConfig); if not ok then printError(config); return end
if config.role~="server" then printError("This computer is not assigned the server role."); return end
if not pcall(common.openModem) then printError("No modem found. Attach a modem."); return end
local DATA_DIR,DB_PATH,BACKUP_PATH,TEMP_PATH="data","data/bank.db","data/bank.db.bak","data/bank.db.tmp"
local PROTOCOL=config.protocol or common.PROTOCOL
local settingsOk,settings=pcall(dofile,"settings.lua"); if not settingsOk or type(settings)~="table" then printError("Cannot load central device settings."); return end
if not fs.exists(DATA_DIR) then fs.makeDir(DATA_DIR) end
local function newDatabase() return {schema=1,next_account=100001,next_transaction=1,next_card=1,accounts={},transactions={},cards={}} end
local function readDatabase(path)
 if not fs.exists(path) then return nil end
 local h=fs.open(path,"r"); if not h then return nil end
 local raw=h.readAll(); h.close(); local good,data=pcall(textutils.unserialize,raw)
 if good and type(data)=="table" and data.schema==1 and type(data.accounts)=="table" and type(data.transactions)=="table" then
  data.cards=type(data.cards)=="table" and data.cards or {}; data.next_card=tonumber(data.next_card) or 1
  return data
 end
 return nil
end
local db=readDatabase(DB_PATH)
if not db then if fs.exists(DB_PATH) then db=readDatabase(BACKUP_PATH); if not db then printError("Database and backup are invalid. Server stopped to protect data."); return end; print("WARNING: Restored database from backup.") else db=newDatabase() end end
local function saveDatabase()
 local h=fs.open(TEMP_PATH,"w"); if not h then return false,"Cannot write temporary database." end
 local good,err=pcall(h.write,textutils.serialize(db)); h.close(); if not good then return false,tostring(err) end
 if fs.exists(BACKUP_PATH) then fs.delete(BACKUP_PATH) end
 if fs.exists(DB_PATH) then local moved,e=pcall(fs.move,DB_PATH,BACKUP_PATH); if not moved then return false,tostring(e) end end
 local moved,e=pcall(fs.move,TEMP_PATH,DB_PATH)
 if not moved then if fs.exists(BACKUP_PATH) and not fs.exists(DB_PATH) then pcall(fs.move,BACKUP_PATH,DB_PATH) end; return false,tostring(e) end
 return true
end
local function roleOf(id) local d=settings.computers and settings.computers[tostring(id)]; return type(d)=="table" and d.role or nil end
local secureOk,secure=pcall(function() return dofile("/lib/secure.lua").new(os.getComputerID()) end)
if not secureOk then printError("Secure transport initialization failed: "..tostring(secure)); return end
local function reply(sender,m,p) p.request_id=m.request_id; rednet.send(sender,secure.seal(sender,p),PROTOCOL) end
local function record(kind,account,amount,note)
 local id="NOVA-"..db.next_transaction; db.next_transaction=db.next_transaction+1
 db.transactions[#db.transactions+1]={id=id,kind=kind,account=account,amount=amount,note=note or "",timestamp=os.epoch("utc")}; return id
end
local function validName(n) return type(n)=="string" and #n>=1 and #n<=32 and n:match("^[%w _%-]+$")~=nil end
local function handle(sender,m)
 if type(m)~="table" or type(m.type)~="string" then return end
 local role=roleOf(sender); if not role then reply(sender,m,{ok=false,error="This computer is not registered in NOVA settings."}); return end
 if m.type=="PING" then reply(sender,m,{ok=true,bank=config.bank_name or "NOVA Bank",server_id=os.getComputerID(),status="ONLINE",version="0.5.0"}); return end
 if m.type=="CREATE_ACCOUNT" then
  if role~="banker" then reply(sender,m,{ok=false,error="Only the banker workstation can create accounts."}); return end
  if not validName(m.owner) then reply(sender,m,{ok=false,error="Use 1-32 letters, numbers, spaces, underscores, or hyphens."}); return end
  local id=tostring(db.next_account); db.next_account=db.next_account+1; db.accounts[id]={id=id,owner=m.owner,balance=0,status="ACTIVE",created=os.epoch("utc")}
  local tx=record("ACCOUNT_OPENED",id,0,"Account created"); local saved,e=saveDatabase()
  if not saved then db.accounts[id]=nil; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Database save failed: "..e}); return end
  reply(sender,m,{ok=true,account=id,owner=m.owner,balance=0,transaction=tx}); return
 end
 if m.type=="ISSUE_CARD" then
  if role~="banker" then reply(sender,m,{ok=false,error="Only the banker workstation can issue cards."}); return end
  local id=tostring(m.account or ""); if not db.accounts[id] then reply(sender,m,{ok=false,error="NOVA ID not found."}); return end
  local cardId="NC-"..tostring(os.getComputerID()).."-"..tostring(db.next_card); db.next_card=db.next_card+1
  db.cards[cardId]={id=cardId,account=id,status="ACTIVE",created=os.epoch("utc")}
  local tx=record("CARD_ISSUED",id,0,cardId); local saved,e=saveDatabase()
  if not saved then db.cards[cardId]=nil; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Database save failed: "..e}); return end
  reply(sender,m,{ok=true,card_id=cardId,account=id}); return
 end
 if m.type=="CARD_CHECK" then
  if role~="atm" then reply(sender,m,{ok=false,error="Only an ATM can check a bank card."}); return end
  local card=db.cards[tostring(m.card_id or "")]; if not card or card.status~="ACTIVE" then reply(sender,m,{ok=false,error="Card is not registered or has been disabled."}); return end
  reply(sender,m,{ok=true,card_id=card.id,account=card.account,pin_required=true,pin_enabled=false,error="PIN authentication is not available in this release. Account access is blocked."}); return
 end
 if m.type=="BALANCE" or m.type=="HISTORY" then
  if role~="banker" then reply(sender,m,{ok=false,error="ATM and shop account access is locked until encrypted PIN authentication is implemented."}); return end
  local id=tostring(m.account or ""); local a=db.accounts[id]; if not a then reply(sender,m,{ok=false,error="NOVA ID not found."}); return end
  if m.type=="BALANCE" then reply(sender,m,{ok=true,account=id,owner=a.owner,balance=a.balance,status=a.status})
  else local items={}; for i=math.max(1,#db.transactions-19),#db.transactions do local tx=db.transactions[i]; if tx.account==id then items[#items+1]=tx end end; reply(sender,m,{ok=true,items=items}) end
  return
 end
 if m.type=="CREDIT" or m.type=="DEBIT" then
  if role~="banker" then reply(sender,m,{ok=false,error="Only the banker workstation can adjust balances."}); return end
  local id=tostring(m.account or ""); local a=db.accounts[id]; local amount=tonumber(m.amount)
  if not a then reply(sender,m,{ok=false,error="NOVA ID not found."}); return end
  if not amount or amount<1 or amount>1000000000 or amount%1~=0 then reply(sender,m,{ok=false,error="Amount must be a whole number."}); return end
  if m.type=="DEBIT" and a.balance<amount then reply(sender,m,{ok=false,error="Insufficient funds."}); return end
  local old=a.balance; if m.type=="CREDIT" then a.balance=a.balance+amount else a.balance=a.balance-amount end
  local tx=record(m.type,id,amount,"Banker adjustment"); local saved,e=saveDatabase()
  if not saved then a.balance=old; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Database save failed: "..e}); return end
  reply(sender,m,{ok=true,balance=a.balance,transaction=tx}); return
 end
 if m.type=="TRANSFER" or m.type=="PAY" then reply(sender,m,{ok=false,error="Transfers and payments are disabled pending tested customer PIN authentication."}); return end
 reply(sender,m,{ok=false,error="Unknown banking request."})
end
print("NOVA BANK CENTRAL SERVER"); print("Server computer ID: "..os.getComputerID()); print("Database: "..DB_PATH)
local n=0; for _ in pairs(db.accounts) do n=n+1 end; print("Accounts loaded: "..n); print("Status: ONLINE"); print("Commands: help, status, accounts, backup, stop")
local running=true
local function networkLoop() while running do local sender,packet=rednet.receive(PROTOCOL); local m,why=secure.open(sender,packet); if m then local good,e=pcall(handle,sender,m); if not good then printError("Request error: "..tostring(e)) end else print("Rejected packet from "..tostring(sender)..": "..tostring(why)) end end end
local function consoleLoop() while running do write("NOVA SERVER> "); local c=read()
 if c=="help" then print("Commands: help, status, accounts, backup, stop")
 elseif c=="status" then print("Status: ONLINE | Computer ID: "..os.getComputerID())
 elseif c=="accounts" then for id,a in pairs(db.accounts) do print(id.." | "..a.owner.." | "..a.balance.." marks | "..a.status) end
 elseif c=="backup" then local h=fs.open(BACKUP_PATH,"w"); if h then h.write(textutils.serialize(db)); h.close(); print("Backup written to "..BACKUP_PATH) else printError("Backup failed.") end
 elseif c=="stop" then running=false; print("Server stopping."); return else print("Unknown command. Type help.") end
 end end
parallel.waitForAny(networkLoop,consoleLoop)
