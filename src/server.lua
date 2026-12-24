local common=dofile("lib/common.lua")
local ok,config=pcall(common.loadConfig); if not ok then printError(config); return end
if config.role~="server" then printError("This computer is not assigned the server role."); return end
if not pcall(common.openModem) then printError("No modem found. Attach a modem."); return end
local DATA_DIR,DB_PATH,BACKUP_PATH,TEMP_PATH="data","data/bank.db","data/bank.db.bak","data/bank.db.tmp"
local BACKUP_DIR="data/backups"
local PROTOCOL=config.protocol or common.PROTOCOL
local settingsOk,settings=pcall(dofile,"settings.lua"); if not settingsOk or type(settings)~="table" then printError("Cannot load central device settings."); return end
if fs.exists("settings.local.lua") then
 local localOk,localSettings=pcall(dofile,"settings.local.lua")
 if not localOk or type(localSettings)~="table" then printError("Local settings are invalid."); return end
 if type(localSettings.limits)=="table" then settings.limits=localSettings.limits end
 if type(localSettings.computers)=="table" then
  for id,overrides in pairs(localSettings.computers) do
   if type(overrides)=="table" then settings.computers=settings.computers or {}; settings.computers[tostring(id)]=settings.computers[tostring(id)] or {}; for key,value in pairs(overrides) do settings.computers[tostring(id)][key]=value end end
  end
 end
end
if not fs.exists(DATA_DIR) then fs.makeDir(DATA_DIR) end
if not fs.exists(BACKUP_DIR) then fs.makeDir(BACKUP_DIR) end
local function newDatabase() return {schema=1,next_account=100001,next_transaction=1,next_card=1,accounts={},transactions={},cards={}} end
local vaultOk,vault=pcall(dofile,"/lib/vault.lua")
if not vaultOk then printError("Database encryption module unavailable: "..tostring(vault)); return end
local function readDatabase(path)
 if not fs.exists(path) then return nil end
 local h=fs.open(path,"r"); if not h then return nil end
 local raw=h.readAll(); h.close()
 local plain,why=vault.decrypt(raw)
 if not plain and why=="legacy" then plain=raw end
 if not plain then printError("Database decryption failed for "..path..": "..tostring(why)); return nil end
 local good,data=pcall(textutils.unserialize,plain)
 if good and type(data)=="table" and data.schema==1 and type(data.accounts)=="table" and type(data.transactions)=="table" then
  data.cards=type(data.cards)=="table" and data.cards or {}; data.next_card=tonumber(data.next_card) or 1
  return data
 end
 return nil
end
local db=readDatabase(DB_PATH)
if not db then if fs.exists(DB_PATH) then db=readDatabase(BACKUP_PATH); if not db then printError("Database and backup are invalid. Server stopped to protect data."); return end; print("WARNING: Restored database from backup.") else db=newDatabase() end end
local function saveDatabase()
 local encryptedOk,encrypted=pcall(vault.encrypt,textutils.serialize(db))
 if not encryptedOk then return false,"Database encryption failed: "..tostring(encrypted) end
 local h=fs.open(TEMP_PATH,"w"); if not h then return false,"Cannot write temporary database." end
 local good,err=pcall(h.write,encrypted); h.close(); if not good then return false,tostring(err) end
 if fs.exists(BACKUP_PATH) then fs.delete(BACKUP_PATH) end
 if fs.exists(DB_PATH) then local moved,e=pcall(fs.move,DB_PATH,BACKUP_PATH); if not moved then return false,tostring(e) end end
 local moved,e=pcall(fs.move,TEMP_PATH,DB_PATH)
 if not moved then if fs.exists(BACKUP_PATH) and not fs.exists(DB_PATH) then pcall(fs.move,BACKUP_PATH,DB_PATH) end; return false,tostring(e) end
 return true
end
local primaryIsLegacy=false
if fs.exists(DB_PATH) then
 local h=fs.open(DB_PATH,"r"); local raw=h.readAll(); h.close()
 local decoded,why=vault.decrypt(raw)
 primaryIsLegacy=(not decoded and why=="legacy")
end
if primaryIsLegacy then
 local saved,err=saveDatabase()
 if not saved then printError("Legacy database migration failed: "..tostring(err)); return end
 if fs.exists(BACKUP_PATH) then fs.delete(BACKUP_PATH) end
 local backupOk,backupErr=pcall(fs.copy,DB_PATH,BACKUP_PATH)
 if not backupOk then printError("Encrypted database saved, but encrypted backup creation failed: "..tostring(backupErr)); return end
 print("Database migrated to authenticated encryption.")
end
local function roleOf(id) local d=settings.computers and settings.computers[tostring(id)]; return type(d)=="table" and d.role or nil end
local secureOk,secure=pcall(function() return dofile("/lib/secure.lua").new(os.getComputerID()) end)
if not secureOk then printError("Secure transport initialization failed: "..tostring(secure)); return end
local function reply(sender,m,p) p.request_id=m.request_id; rednet.send(sender,secure.seal(sender,p),PROTOCOL) end
local currentActor=nil
local currentRequestId=nil
local function record(kind,account,amount,note)
 local id="NOVA-"..db.next_transaction; db.next_transaction=db.next_transaction+1
 db.transactions[#db.transactions+1]={id=id,kind=kind,account=account,amount=amount,note=note or "",timestamp=os.epoch("utc"),actor=currentActor,request_id=currentRequestId}; return id
end
local function validName(n) return type(n)=="string" and #n>=1 and #n<=32 and n:match("^[%w _%-]+$")~=nil end
local blake3=dofile("/ccryptolib/blake3.lua")
local kh=fs.open("data/network.key","r"); if not kh then printError("Network key missing."); return end
local PIN_MASTER=kh.readAll(); kh.close()
local function validPin(p) return type(p)=="string" and p:match("^%d%d%d%d%d%d$")~=nil end
local function pinHash(pin,salt)
 local v=blake3.digestKeyed(PIN_MASTER,salt..":"..pin,32)
 for i=1,512 do v=blake3.digestKeyed(PIN_MASTER,v..salt..":"..i,32) end
 return v
end
local function setPin(a,pin)
 if not validPin(pin) then return false,"PIN must be exactly 6 digits." end
 a.pin_salt=blake3.digestKeyed(PIN_MASTER,a.id..":"..os.epoch("utc")..":"..db.next_transaction,16)
 a.pin_hash=pinHash(pin,a.pin_salt); a.pin_failures=0; a.pin_locked_until=0
 return true
end
local function verifyPin(a,pin)
 if not a.pin_hash then return false,"PIN is not set. Contact the banker." end
 local now=os.epoch("utc"); if (a.pin_locked_until or 0)>now then return false,"PIN locked for five minutes." end
 local candidate=validPin(pin) and pinHash(pin,a.pin_salt) or string.rep("\0",32)
 local diff=0; for i=1,32 do if candidate:byte(i)~=a.pin_hash:byte(i) then diff=diff+1 end end
 if diff~=0 then a.pin_failures=(a.pin_failures or 0)+1; if a.pin_failures>=3 then a.pin_failures=0; a.pin_locked_until=now+300000 end; saveDatabase(); return false,"Incorrect PIN." end
 a.pin_failures=0; a.pin_locked_until=0; return true
end
local function cardAccount(sender,m)
 local c=db.cards[tostring(m.card_id or "")]; if not c or c.status~="ACTIVE" then return nil,"Active card required." end
 local a=db.accounts[tostring(c.account)]; if not a or a.status~="ACTIVE" then return nil,"Account unavailable." end
 local good,err=verifyPin(a,m.pin); if not good then return nil,err end
 return a
end

local bankerSessions={}
local bankerSessionCounter=0
local bankerPinPath="data/banker.pin"
local bankerLoginStatePath="data/banker.login"
local function loadBankerLoginState()
 if not fs.exists(bankerLoginStatePath) then return {} end
 local h=fs.open(bankerLoginStatePath,"r"); if not h then return {} end
 local raw=h.readAll(); h.close()
 local ok,data=pcall(textutils.unserialize,raw)
 if not ok or type(data)~="table" then return {} end
 return data
end
local function saveBankerLoginState(state)
 local temp=bankerLoginStatePath..".tmp"
 local h=fs.open(temp,"w"); if not h then return false end
 h.write(textutils.serialize(state)); h.close()
 if fs.exists(bankerLoginStatePath) then fs.delete(bankerLoginStatePath) end
 local ok=pcall(fs.move,temp,bankerLoginStatePath)
 if not ok and fs.exists(temp) then fs.delete(temp) end
 return ok
end
local bankerLoginState=loadBankerLoginState()
local function makeBankerHash(pin,salt)
 local v=blake3.digestKeyed(PIN_MASTER,"NOVA-BANKER|"..salt..":"..pin,32)
 for i=1,512 do v=blake3.digestKeyed(PIN_MASTER,v..salt..":"..i,32) end
 return v
end
local function bankerAuth(sender,m)
 local x=bankerSessions[sender]
 return roleOf(sender)=="banker" and x~=nil and type(m.session)=="string" and x.token==m.session and x.expires>=os.epoch("utc")
end

local function handle(sender,m)
 currentActor=sender
 currentRequestId=type(m)=="table" and m.request_id or nil
 if type(m)~="table" or type(m.type)~="string" then return end
 if type(currentRequestId)=="string" then
  for _,tx in ipairs(db.transactions) do
   if tx.actor==sender and tx.request_id==currentRequestId then
    reply(sender,m,{ok=false,error="This request was already processed. Check the transaction history before retrying."})
    return
   end
  end
 end
 local role=roleOf(sender); if not role then reply(sender,m,{ok=false,error="This computer is not registered in NOVA settings."}); return end

 if m.type=="BANKER_PIN_STATUS" then
  if role~="banker" then reply(sender,m,{ok=false,error="Banker workstation only."}); return end
  reply(sender,m,{ok=true,configured=fs.exists(bankerPinPath)}); return
 end
 if m.type=="BANKER_PIN_SETUP" then
  if role~="banker" or fs.exists(bankerPinPath) then reply(sender,m,{ok=false,error="Banker PIN is already configured or device is not authorized."}); return end
  if not validPin(m.pin) then reply(sender,m,{ok=false,error="Banker PIN must be exactly 6 digits."}); return end
  local salt=blake3.digestKeyed(PIN_MASTER,"banker-salt:"..os.epoch("utc"),16)
  local h=fs.open(bankerPinPath,"w"); if not h then reply(sender,m,{ok=false,error="Cannot save banker PIN."}); return end
  h.write(textutils.serialize({salt=salt,hash=makeBankerHash(m.pin,salt)})); h.close()
  reply(sender,m,{ok=true}); return
 end
 if m.type=="BANKER_LOGIN" then
  if role~="banker" then reply(sender,m,{ok=false,error="Banker workstation only."}); return end
  local loginState=bankerLoginState[tostring(sender)] or {failures=0,locked_until=0}
  local locked=tonumber(loginState.locked_until) or 0
  if locked>os.epoch("utc") then reply(sender,m,{ok=false,error="Banker login locked for five minutes."}); return end
  if locked>0 then loginState.locked_until=0; loginState.failures=0; bankerLoginState[tostring(sender)]=loginState; saveBankerLoginState(bankerLoginState) end
  if not fs.exists(bankerPinPath) then reply(sender,m,{ok=false,error="Set a banker PIN first."}); return end
  local h=fs.open(bankerPinPath,"r"); local raw=h.readAll(); h.close()
  local good,data=pcall(textutils.unserialize,raw)
  if not good or type(data)~="table" or type(data.salt)~="string" or type(data.hash)~="string" then reply(sender,m,{ok=false,error="Banker PIN data is invalid."}); return end
  local candidate=validPin(m.pin) and makeBankerHash(m.pin,data.salt) or string.rep("\0",32)
  local diff=0; for i=1,32 do if candidate:byte(i)~=data.hash:byte(i) then diff=diff+1 end end
  if diff~=0 then
   local n=(bankerSessions["fail_"..sender] or 0)+1; bankerSessions["fail_"..sender]=n
   if n>=3 then bankerSessions["lock_"..sender]=os.epoch("utc")+300000; bankerSessions["fail_"..sender]=0 end
   reply(sender,m,{ok=false,error="Incorrect banker PIN."}); return
  end
  bankerSessions["fail_"..sender]=0; bankerSessionCounter=bankerSessionCounter+1
  local token=blake3.digestKeyed(PIN_MASTER,"banker-session:"..sender..":"..os.epoch("utc")..":"..bankerSessionCounter,32)
  bankerSessions[sender]={token=token,expires=os.epoch("utc")+600000}
  reply(sender,m,{ok=true,session=token}); return
 end

 if m.type=="PING" then reply(sender,m,{ok=true,bank=config.bank_name or "NOVA Bank",server_id=os.getComputerID(),status="ONLINE",version="0.5.0"}); return end
 if m.type=="CREATE_ACCOUNT" then
  if not bankerAuth(sender,m) then reply(sender,m,{ok=false,error="Banker login required."}); return end
  if role~="banker" then reply(sender,m,{ok=false,error="Only the banker workstation can create accounts."}); return end
  if not validName(m.owner) then reply(sender,m,{ok=false,error="Use 1-32 letters, numbers, spaces, underscores, or hyphens."}); return end
  if not validPin(m.pin) then reply(sender,m,{ok=false,error="A 6-digit initial PIN is required."}); return end
  local id=tostring(db.next_account); db.next_account=db.next_account+1; db.accounts[id]={id=id,owner=m.owner,balance=0,status="ACTIVE",created=os.epoch("utc")}; setPin(db.accounts[id],m.pin)
  local tx=record("ACCOUNT_OPENED",id,0,"Account created"); local saved,e=saveDatabase()
  if not saved then db.accounts[id]=nil; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Database save failed: "..e}); return end
  reply(sender,m,{ok=true,account=id,owner=m.owner,balance=0,transaction=tx}); return
 end
 if m.type=="ISSUE_CARD" then
  if not bankerAuth(sender,m) then reply(sender,m,{ok=false,error="Banker login required."}); return end
  if role~="banker" then reply(sender,m,{ok=false,error="Only the banker workstation can issue cards."}); return end
  local id=tostring(m.account or ""); if not db.accounts[id] then reply(sender,m,{ok=false,error="NOVA ID not found."}); return end
  local cardId="NC-"..tostring(os.getComputerID()).."-"..tostring(db.next_card); db.next_card=db.next_card+1
  db.cards[cardId]={id=cardId,account=id,status="PENDING",created=os.epoch("utc")}
  local tx=record("CARD_ISSUED",id,0,cardId); local saved,e=saveDatabase()
  if not saved then db.cards[cardId]=nil; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Database save failed: "..e}); return end
  reply(sender,m,{ok=true,card_id=cardId,account=id}); return
 end
 if m.type=="CARD_ACTIVATE" then
  if not bankerAuth(sender,m) or role~="banker" then reply(sender,m,{ok=false,error="Banker login required."}); return end
  local card=db.cards[tostring(m.card_id or "")]
  if not card or card.status~="PENDING" then reply(sender,m,{ok=false,error="Pending card not found."}); return end
  local linkedAccount=db.accounts[card.account]
  if not linkedAccount or linkedAccount.status~="ACTIVE" then reply(sender,m,{ok=false,error="The linked account is not active."}); return end
  card.status="ACTIVE"
  record("CARD_ACTIVATED",card.account,0,card.id)
  local saved,e=saveDatabase()
  if not saved then card.status="PENDING"; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Could not activate card: "..tostring(e)}); return end
  reply(sender,m,{ok=true}); return
 end
 if m.type=="SET_PIN" then
  if not bankerAuth(sender,m) then reply(sender,m,{ok=false,error="Banker login required."}); return end
  if role~="banker" then reply(sender,m,{ok=false,error="Only banker can reset PINs."}); return end
  local a=db.accounts[tostring(m.account or "")]; if not a then reply(sender,m,{ok=false,error="NOVA ID not found."}); return end
  local oldSalt,oldHash,oldFailures,oldLock=a.pin_salt,a.pin_hash,a.pin_failures,a.pin_locked_until
  local good,err=setPin(a,m.pin); if not good then reply(sender,m,{ok=false,error=err}); return end
  record("PIN_RESET",a.id,0,"Banker PIN reset"); local saved,e=saveDatabase(); if not saved then a.pin_salt,a.pin_hash,a.pin_failures,a.pin_locked_until=oldSalt,oldHash,oldFailures,oldLock; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error=e}); return end
  reply(sender,m,{ok=true}); return
 end
 if m.type=="CARD_BLOCK" or m.type=="CARD_UNBLOCK" then
  if not bankerAuth(sender,m) or role~="banker" then reply(sender,m,{ok=false,error="Banker login required."}); return end
  local card=db.cards[tostring(m.card_id or "")]
  if not card then reply(sender,m,{ok=false,error="Card not found."}); return end
  if card.status=="PENDING" then reply(sender,m,{ok=false,error="Pending cards cannot be managed."}); return end
  if m.type=="CARD_UNBLOCK" then local linked=db.accounts[card.account]; if not linked or linked.status~="ACTIVE" then reply(sender,m,{ok=false,error="Cannot activate a card for an inactive account."}); return end end
  local previous=card.status; card.status=m.type=="CARD_BLOCK" and "BLOCKED" or "ACTIVE"
  record(m.type,card.account,0,card.id)
  local saved,e=saveDatabase()
  if not saved then card.status=previous; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Database save failed: "..tostring(e)}); return end
  reply(sender,m,{ok=true,status=card.status}); return
 end
 if m.type=="ACCOUNT_BLOCK" or m.type=="ACCOUNT_UNBLOCK" or m.type=="ACCOUNT_CLOSE" then
  if not bankerAuth(sender,m) or role~="banker" then reply(sender,m,{ok=false,error="Banker login required."}); return end
  local a=db.accounts[tostring(m.account or "")]
  if not a then reply(sender,m,{ok=false,error="NOVA ID not found."}); return end
  if m.type=="ACCOUNT_CLOSE" and a.balance~=0 then reply(sender,m,{ok=false,error="Account can only be closed with a zero balance."}); return end
  if m.type=="ACCOUNT_CLOSE" then
   for _,card in pairs(db.cards) do if card.account==a.id and card.status~="BLOCKED" then reply(sender,m,{ok=false,error="Block or resolve every card before closing this account."}); return end end
  end
  if m.type=="ACCOUNT_UNBLOCK" and a.status=="CLOSED" then reply(sender,m,{ok=false,error="Closed accounts cannot be reopened."}); return end
  local previous=a.status
  a.status=m.type=="ACCOUNT_BLOCK" and "BLOCKED" or (m.type=="ACCOUNT_UNBLOCK" and "ACTIVE" or "CLOSED")
  record(m.type,a.id,0,"Account status changed by banker")
  local saved,e=saveDatabase()
  if not saved then a.status=previous; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Database save failed: "..tostring(e)}); return end
  reply(sender,m,{ok=true,status=a.status}); return
 end
 if m.type=="CUSTOMER_SET_PIN" then
  if role~="atm" then reply(sender,m,{ok=false,error="ATM only."}); return end
  local a,err=cardAccount(sender,m); if not a then reply(sender,m,{ok=false,error=err}); return end
  if not validPin(m.new_pin) then reply(sender,m,{ok=false,error="New PIN must be exactly 6 digits."}); return end
  local oldSalt,oldHash,oldFailures,oldLock=a.pin_salt,a.pin_hash,a.pin_failures,a.pin_locked_until
  setPin(a,m.new_pin); record("CUSTOMER_PIN_CHANGE",a.id,0,"Customer changed PIN")
  local saved,e=saveDatabase()
  if not saved then a.pin_salt,a.pin_hash,a.pin_failures,a.pin_locked_until=oldSalt,oldHash,oldFailures,oldLock; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error=tostring(e)}); return end
  reply(sender,m,{ok=true}); return
 end
 if m.type=="CARD_CHECK" then reply(sender,m,{ok=false,error="Use a PIN-authenticated customer operation instead."}); return end
 if m.type=="AUDIT_LOG" then
  if not bankerAuth(sender,m) or role~="banker" then reply(sender,m,{ok=false,error="Banker login required."}); return end
  local items={}; for i=math.max(1,#db.transactions-49),#db.transactions do items[#items+1]=db.transactions[i] end
  reply(sender,m,{ok=true,items=items}); return
 end
 if m.type=="REFUND_PAYMENT" then
  if not bankerAuth(sender,m) or role~="banker" then reply(sender,m,{ok=false,error="Banker login required."}); return end
  local original=nil
  for _,tx in ipairs(db.transactions) do if tx.id==tostring(m.transaction or "") and tx.kind=="PAYMENT_OUT" then original=tx; break end end
  if not original then reply(sender,m,{ok=false,error="Original payment not found."}); return end
  for _,tx in ipairs(db.transactions) do if tx.kind=="PAYMENT_REFUND_OUT" and tx.note=="Refund for "..original.id then reply(sender,m,{ok=false,error="This payment has already been refunded."}); return end end
  local customer=db.accounts[original.account]; local merchant=nil
  for _,tx in ipairs(db.transactions) do if tx.kind=="PAYMENT_IN" and tx.reference==original.id then merchant=db.accounts[tx.account]; break end end
  if not customer or not merchant or merchant.balance<original.amount then reply(sender,m,{ok=false,error="Merchant funds are unavailable for this refund."}); return end
  local oldCustomer,oldMerchant=customer.balance,merchant.balance
  merchant.balance=merchant.balance-original.amount; customer.balance=customer.balance+original.amount
  local refundId=record("PAYMENT_REFUND_OUT",merchant.id,original.amount,"Refund for "..original.id)
  record("PAYMENT_REFUND_IN",customer.id,original.amount,"Refund for "..original.id)
  local saved,e=saveDatabase()
  if not saved then merchant.balance=oldMerchant; customer.balance=oldCustomer; db.transactions[#db.transactions]=nil; db.transactions[#db.transactions]=nil; db.next_transaction=db.next_transaction-2; reply(sender,m,{ok=false,error="Refund save failed: "..tostring(e)}); return end
  reply(sender,m,{ok=true,transaction=refundId}); return
 end
 if m.type=="BALANCE" or m.type=="HISTORY" then
  if not bankerAuth(sender,m) then reply(sender,m,{ok=false,error="Banker login required."}); return end
  if role~="banker" then reply(sender,m,{ok=false,error="Only the banker workstation can access this operation."}); return end
  local id=tostring(m.account or ""); local a=db.accounts[id]; if not a then reply(sender,m,{ok=false,error="NOVA ID not found."}); return end
  if m.type=="BALANCE" then reply(sender,m,{ok=true,account=id,owner=a.owner,balance=a.balance,status=a.status})
  else local items={}; for i=math.max(1,#db.transactions-19),#db.transactions do local tx=db.transactions[i]; if tx.account==id then items[#items+1]=tx end end; reply(sender,m,{ok=true,items=items}) end
  return
 end
 if m.type=="CREDIT" or m.type=="DEBIT" then
  if not bankerAuth(sender,m) then reply(sender,m,{ok=false,error="Banker login required."}); return end
  if role~="banker" then reply(sender,m,{ok=false,error="Only the banker workstation can adjust balances."}); return end
  local id=tostring(m.account or ""); local a=db.accounts[id]; local amount=tonumber(m.amount)
  if not a then reply(sender,m,{ok=false,error="NOVA ID not found."}); return end
  if a.status~="ACTIVE" then reply(sender,m,{ok=false,error="Account is not active."}); return end
  if not amount or amount<1 or amount>1000000000 or amount%1~=0 then reply(sender,m,{ok=false,error="Amount must be a whole number."}); return end
  if m.type=="DEBIT" and a.balance<amount then reply(sender,m,{ok=false,error="Insufficient funds."}); return end
  local old=a.balance; if m.type=="CREDIT" then a.balance=a.balance+amount else a.balance=a.balance-amount end
  local tx=record(m.type,id,amount,"Banker adjustment"); local saved,e=saveDatabase()
  if not saved then a.balance=old; table.remove(db.transactions); db.next_transaction=db.next_transaction-1; reply(sender,m,{ok=false,error="Database save failed: "..e}); return end
  reply(sender,m,{ok=true,balance=a.balance,transaction=tx}); return
 end
 if m.type=="CUSTOMER_BALANCE" or m.type=="CUSTOMER_HISTORY" or m.type=="TRANSFER" or m.type=="PAY" then
  local expectedRole=m.type=="PAY" and "shop" or "atm"
  if role~=expectedRole then reply(sender,m,{ok=false,error="This terminal is not authorized."}); return end
  local a,err=cardAccount(sender,m); if not a then reply(sender,m,{ok=false,error=err}); return end
  if m.type=="CUSTOMER_BALANCE" then reply(sender,m,{ok=true,account=a.id,owner=a.owner,balance=a.balance}); return end
  if m.type=="CUSTOMER_HISTORY" then local items={}; for i=math.max(1,#db.transactions-49),#db.transactions do local t=db.transactions[i]; if t.account==a.id then items[#items+1]=t end end; reply(sender,m,{ok=true,items=items}); return end
  local targetId=m.type=="PAY" and tostring((settings.computers[tostring(sender)] or {}).merchant_account or "") or tostring(m.target or "")
  if m.type=="PAY" and (type(m.description)~="string" or #m.description<1 or #m.description>80) then reply(sender,m,{ok=false,error="Payment description must be 1-80 characters."}); return end
  if m.type=="PAY" and (targetId=="" or targetId=="SET_MERCHANT_NOVA_ID") then reply(sender,m,{ok=false,error="Merchant NOVA ID is not configured in settings.local.lua."}); return end
  local target=db.accounts[targetId]; local amount=tonumber(m.amount)
  if not target or target.status~="ACTIVE" or target.id==a.id then reply(sender,m,{ok=false,error="Invalid destination account."}); return end
  local limits=(settings.limits or {})
  local configuredLimit=m.type=="PAY" and tonumber(((settings.computers[tostring(sender)] or {}).payment_limit) or limits.payment) or tonumber(limits.transfer)
  if not amount or amount<1 or amount>1000000000 or amount%1~=0 then reply(sender,m,{ok=false,error="Amount must be a whole number."}); return end
  if configuredLimit and configuredLimit>0 and amount>configuredLimit then reply(sender,m,{ok=false,error="Configured transaction limit exceeded."}); return end
  local dailyLimit=m.type=="PAY" and tonumber(limits.daily_payment) or tonumber(limits.daily_transfer)
  if dailyLimit and dailyLimit>0 then
   local dayStart=math.floor(os.epoch("utc")/86400000)*86400000
   local spent=0
   local expectedKind=m.type=="PAY" and "PAYMENT_OUT" or "TRANSFER_OUT"
   for _,entry in ipairs(db.transactions) do
    if entry.account==a.id and entry.kind==expectedKind and (tonumber(entry.timestamp) or 0)>=dayStart then spent=spent+(tonumber(entry.amount) or 0) end
   end
   if spent+amount>dailyLimit then reply(sender,m,{ok=false,error="Daily transaction limit exceeded. Remaining today: "..math.max(0,dailyLimit-spent).." marks."}); return end
  end
  if a.balance<amount then reply(sender,m,{ok=false,error="Insufficient funds."}); return end
  local oldA,oldB=a.balance,target.balance; a.balance=a.balance-amount; target.balance=target.balance+amount
  local kind=m.type=="PAY" and "PAYMENT" or "TRANSFER"
  local tx=record(kind.."_OUT",a.id,amount,m.type=="PAY" and ("Shop purchase: "..tostring(m.description or "Purchase")) or ("To NOVA ID "..target.id)); record(kind.."_IN",target.id,amount,"From NOVA ID "..a.id); db.transactions[#db.transactions].reference=tx
  local saved,e=saveDatabase(); if not saved then a.balance=oldA; target.balance=oldB; db.transactions[#db.transactions]=nil; db.transactions[#db.transactions]=nil; db.next_transaction=db.next_transaction-2; reply(sender,m,{ok=false,error="Database save failed: "..tostring(e)}); return end
  reply(sender,m,{ok=true,balance=a.balance,transaction=tx}); return
 end
 reply(sender,m,{ok=false,error="Unknown banking request."})
end
print("NOVA BANK CENTRAL SERVER"); print("Server computer ID: "..os.getComputerID()); print("Database: "..DB_PATH)
local n=0; for _ in pairs(db.accounts) do n=n+1 end; print("Accounts loaded: "..n); print("Status: ONLINE"); print("Commands: help, status, accounts, backup, restore <filename>, exit")
local running=true
local function networkLoop()
 while running do
  local received, sender, packet = pcall(rednet.receive, PROTOCOL)
  if received and sender then
   local m,why=secure.open(sender,packet)
   if m then local good,e=pcall(handle,sender,m); if not good then printError("Request error: "..tostring(e)) end
   else print("Rejected packet from "..tostring(sender)..": "..tostring(why)) end
  elseif not received then print("Network listener recovered from an interrupted event.") end
 end
end
local function consoleLoop()
 while running do
  write("NOVA SERVER> ")
  local inputOk,c=pcall(read)
  if not inputOk then print("Console input interrupted; server remains online.")
  elseif c=="help" then print("Commands: help, status, accounts, backup, restore <filename>, exit")
 elseif c=="exit" then
  print("Stopping NOVA server and returning to the shell...")
  running=false
  local h=fs.open("data/server.exit","w")
  if h then h.write("exit"); h.close() end
 elseif c=="status" then print("Status: ONLINE | Computer ID: "..os.getComputerID())
 elseif c=="accounts" then for id,a in pairs(db.accounts) do print(id.." | "..a.owner.." | "..a.balance.." marks | "..a.status) end
 elseif c=="backup" then
  local name="bank-"..tostring(os.epoch("utc"))..".db"; local h=fs.open(BACKUP_DIR.."/"..name,"w")
  if h then h.write(textutils.serialize(db)); h.close(); print("Backup created: "..BACKUP_DIR.."/"..name) else printError("Backup failed.") end
 elseif c and c:match("^restore%s+") then
  local name=c:match("^restore%s+([%w%-%.]+)$")
  if not name or not name:match("^bank%-%d+%.db$") then printError("Use: restore bank-<timestamp>.db")
  else
   local restored=readDatabase(BACKUP_DIR.."/"..name)
   if not restored then printError("Backup is missing or invalid.")
   else
    write("Type RESTORE to replace the live database: "); local confirm=read()
    if confirm=="RESTORE" then local previous=db; db=restored; local saved,e=saveDatabase(); if saved then print("Database restored from "..name) else db=previous; printError("Restore failed: "..tostring(e)) end
    else print("Restore cancelled.") end
   end
  end
 else print("Unknown command. Type help.") end
 end
end
parallel.waitForAny(networkLoop,consoleLoop)
