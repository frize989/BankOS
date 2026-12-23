local common=dofile("lib/common.lua")
local ok,config=pcall(common.loadConfig); if not ok then printError(config); return end
if not pcall(common.openModem) then printError("No modem found. Attach a modem."); return end
local role=({...})[1] or config.role; if role~=config.role then printError("Role mismatch. Assigned role: "..tostring(config.role)); return end
local serverId=tonumber(config.server_id) or 0; if serverId<=0 then printError("Central server ID is missing."); return end
local protocol=config.protocol or common.PROTOCOL
local secureOk,secure=pcall(function() return dofile("/lib/secure.lua").new(os.getComputerID()) end)
if not secureOk then printError("Secure transport initialization failed: "..tostring(secure)); return end
local counter=0
local function ask(m)
 counter=counter+1; m.request_id=tostring(os.getComputerID()).."-"..tostring(os.epoch("utc")).."-"..counter
 local ok,packet=pcall(secure.seal,serverId,m); if not ok then printError("Secure request failed: "..tostring(packet)); return nil end
 rednet.send(serverId,packet,protocol)
 local timer=os.startTimer(6)
 while true do local e,a,b=os.pullEvent()
  if e=="rednet_message" and a==serverId then
   local response,why=secure.open(serverId,b)
   if response and response.request_id==m.request_id then if not response.ok then printError(response.error or "Request failed."); return nil end; return response end
   if why then print("Rejected server packet: "..tostring(why)) end
  elseif e=="timer" and a==timer then printError("The central server did not respond."); return nil end
 end
end
local function getDrive()
 for _,side in ipairs(peripheral.getNames()) do if peripheral.getType(side)=="drive" then local mount=disk.getMountPath(side); if mount then return side,mount end end end
 return nil
end
local function accountInput() write("NOVA ID: "); return read() end
local function balance()
 local r=ask({type="BALANCE",account=accountInput()}); if r then print("NOVA ID: "..r.account); print("Customer: "..r.owner); print("Balance: "..r.balance.." marks"); print("Status: "..r.status) end
end
local function history()
 local r=ask({type="HISTORY",account=accountInput()}); if r then print("Recent transactions:"); if #r.items==0 then print("No transactions found.") end; for _,t in ipairs(r.items) do print(t.id.." | "..t.kind.." | "..t.amount.." marks") end end
end
local function issueCard()
 local id=accountInput(); local side,mount=getDrive()
 if not side then printError("No disk drive found. Attach a CC:Tweaked disk drive."); return end
 if not disk.isPresent(side) then printError("Insert a blank floppy disk into the disk drive."); return end
 if not disk.hasData(side) then printError("The inserted disk has no writable data mount. Use a standard CC:Tweaked floppy disk."); return end
 local r=ask({type="ISSUE_CARD",account=id}); if not r then return end
 local path=mount.."/nova_card.txt"
 if fs.exists(path) then printError("This disk already contains a NOVA card file. Use a blank disk."); return end
 local h=fs.open(path,"w"); if not h then printError("Cannot write to the floppy disk."); return end
 h.write("NOVA_BANK_CARD_V1\n"..r.card_id.."\n"); h.close()
 disk.setLabel(side,"NOVA-"..r.card_id)
 print("NOVA Bank card issued."); print("Card ID: "..r.card_id); print("Linked NOVA ID: "..r.account)
 print("IMPORTANT: This card is not PIN protected yet. Do not use it for account access.")
end
local function readCard()
 local side,mount=getDrive(); if not side then printError("No disk drive found. Attach a CC:Tweaked disk drive."); return end
 if not disk.isPresent(side) or not disk.hasData(side) then printError("Insert a NOVA bank card floppy."); return end
 local path=mount.."/nova_card.txt"; if not fs.exists(path) then printError("This disk is not a NOVA bank card."); return end
 local h=fs.open(path,"r"); local first=h.readLine(); local cardId=h.readLine(); h.close()
 if first~="NOVA_BANK_CARD_V1" or not cardId then printError("Invalid NOVA card file."); return end
 local r=ask({type="CARD_CHECK",card_id=cardId})
 if r then print("Card recognized: "..r.card_id); print("Linked NOVA ID: "..r.account); print("Encrypted PIN authentication is not enabled yet."); print("Account access remains blocked for safety.") end
end
local function pinInput() write("6-digit customer PIN: "); return read("*") end
local function cardIdInput()
 local side,mount=getDrive(); if not side or not disk.isPresent(side) or not disk.hasData(side) then printError("Insert bank card floppy."); return nil end
 local h=fs.open(mount.."/nova_card.txt","r"); if not h then printError("Invalid bank card."); return nil end
 local magic=h.readLine(); local id=h.readLine(); h.close(); if magic~="NOVA_BANK_CARD_V1" then printError("Invalid bank card."); return nil end; return id
end
local function customerAction(kind)
 local card=cardIdInput(); if not card then return end; local pin=pinInput()
 if kind=="CUSTOMER_BALANCE" then local r=ask({type=kind,card_id=card,pin=pin}); if r then print("Balance: "..r.balance.." marks") end
 elseif kind=="CUSTOMER_HISTORY" then local r=ask({type=kind,card_id=card,pin=pin}); if r then for _,t in ipairs(r.items) do print(t.id.." | "..t.kind.." | "..t.amount) end end
 elseif kind=="TRANSFER" then write("Destination NOVA ID: "); local target=read(); write("Amount: "); local amount=tonumber(read()); if amount then local r=ask({type=kind,card_id=card,pin=pin,target=target,amount=amount}); if r then print("Transfer complete: "..r.transaction) end end end
end
local function bankerMenu()
 while true do
  print(""); print("NOVA BANKER WORKSTATION"); print("1. Open customer account"); print("2. Credit marks"); print("3. Debit marks"); print("4. Check account balance"); print("5. View transaction history"); print("6. Issue bank card"); print("7. Set / reset customer PIN"); print("0. Exit"); write("> "); local c=read()
  if c=="1" then write("Customer name: "); local owner=read(); local pin=pinInput(); local r=ask({type="CREATE_ACCOUNT",owner=owner,pin=pin}); if r then print("Account created. NOVA ID: "..r.account); print("Customer: "..r.owner) end
  elseif c=="2" or c=="3" then local id=accountInput(); write("Amount in marks: "); local amount=tonumber(read()); if amount then local r=ask({type=c=="2" and "CREDIT" or "DEBIT",account=id,amount=amount}); if r then print("New balance: "..r.balance.." marks"); print("Transaction: "..r.transaction) end else printError("Invalid amount.") end
  elseif c=="4" then balance() elseif c=="5" then history() elseif c=="6" then issueCard() elseif c=="7" then local id=accountInput(); local pin=pinInput(); local r=ask({type="SET_PIN",account=id,pin=pin}); if r then print("PIN updated.") end elseif c=="0" then return else print("Unknown option.") end
 end
end
local function atmMenu()
 while true do
  print(""); print("NOVA ATM"); print("1. Balance"); print("2. History"); print("3. Transfer"); print("0. Exit"); write("> "); local c=read()
  if c=="0" then return elseif c=="1" then customerAction("CUSTOMER_BALANCE") elseif c=="2" then customerAction("CUSTOMER_HISTORY") elseif c=="3" then customerAction("TRANSFER") else print("Unknown option.") end
 end
end
local function shopMenu()
 print("NOVA PAY SHOP TERMINAL")
 while true do
  print("1. Charge customer"); print("0. Exit"); write("> "); local c=read()
  if c=="0" then return elseif c=="1" then
   write("Customer card ID: "); local card=read(); local pin=pinInput()
   write("Merchant NOVA ID: "); local merchant=read(); write("Amount: "); local amount=tonumber(read())
   if amount then local r=ask({type="PAY",card_id=card,pin=pin,merchant=merchant,amount=amount}); if r then print("Payment accepted: "..r.transaction) end else printError("Invalid amount.") end
  else print("Unknown option.") end
 end
end
print("NOVA BANK / "..string.upper(role)); print("Computer ID: "..os.getComputerID()); print("Central server ID: "..serverId)
local ping=ask({type="PING"}); if not ping then return end
print("Connected to "..tostring(ping.bank).." | Server "..tostring(ping.server_id))
if role=="banker" then bankerMenu() elseif role=="atm" then atmMenu() elseif role=="shop" then shopMenu() else printError("Unsupported terminal role.") end
