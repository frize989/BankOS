local common=dofile("lib/common.lua")
local ok,config=pcall(common.loadConfig); if not ok then printError(config); return end
if not pcall(common.openModem) then printError("No modem found. Attach a modem."); return end
local role=({...})[1] or config.role; if role~=config.role then printError("Role mismatch. Assigned role: "..tostring(config.role)); return end
local serverId=tonumber(config.server_id) or 0; if serverId<=0 then printError("Central server ID is missing."); return end
local protocol=config.protocol or common.PROTOCOL
local secureOk,secure=pcall(function() return dofile("/lib/secure.lua").new(os.getComputerID()) end)
if not secureOk then printError("Secure transport initialization failed: "..tostring(secure)); return end
local counter=0
local bankerSession=nil
local function ask(m)
 if role=="banker" and m.type~="PING" and m.type~="BANKER_PIN_STATUS" and m.type~="BANKER_PIN_SETUP" and m.type~="BANKER_LOGIN" then m.session=bankerSession end
 counter=counter+1; m.request_id=tostring(os.getComputerID()).."-"..tostring(os.epoch("utc")).."-"..counter
 local ok,packet=pcall(secure.seal,serverId,m); if not ok then printError("Secure request failed: "..tostring(packet)); return nil end
 rednet.send(serverId,packet,protocol)
 local timer=os.startTimer(20)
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
 local h=fs.open(path,"w"); if not h then printError("Cannot write to the floppy disk. The server card remains pending."); return end
 h.write("NOVA_BANK_CARD_V1\n"..r.card_id.."\n"); h.close()
 local activated=ask({type="CARD_ACTIVATE",card_id=r.card_id})
 if not activated then fs.delete(path); printError("Card activation failed. The floppy file was removed; contact the banker before retrying."); return end
 disk.setLabel(side,"NOVA-"..r.card_id)
 print("NOVA Bank card issued."); print("Card ID: "..r.card_id); print("Linked NOVA ID: "..r.account)
 print("Keep your six-digit PIN secret. The card alone cannot authorize account access.")
end
local function pinInput() write("6-digit customer PIN: "); return read("*") end
local function cardIdInput()
 local side,mount=getDrive(); if not side or not disk.isPresent(side) or not disk.hasData(side) then printError("Insert bank card floppy."); return nil end
 local h=fs.open(mount.."/nova_card.txt","r"); if not h then printError("Invalid bank card."); return nil end
 local magic=h.readLine(); local id=h.readLine(); h.close(); if magic~="NOVA_BANK_CARD_V1" then printError("Invalid bank card."); return nil end; return id
end
local function customerAction(kind)
 local card = cardIdInput()
 if not card then return end
 local pin = pinInput()

 if kind == "CUSTOMER_BALANCE" then
  local result = ask({type=kind, card_id=card, pin=pin})
  if result then
   print("Balance: " .. result.balance .. " marks")
  end
 elseif kind == "CUSTOMER_HISTORY" then
  local result = ask({type=kind, card_id=card, pin=pin})
  if result then
   for _, transaction in ipairs(result.items) do
    print(transaction.id .. " | " .. transaction.kind .. " | " .. transaction.amount)
   end
  end
 elseif kind == "TRANSFER" then
  write("Destination NOVA ID: ")
  local target = read()
  write("Amount: ")
  local amount = tonumber(read())
  if amount then
   local result = ask({type=kind, card_id=card, pin=pin, target=target, amount=amount})
   if result then
    print("Transfer complete: " .. result.transaction)
   end
  else
   printError("Invalid amount.")
  end
 elseif kind == "CUSTOMER_SET_PIN" then
  write("New 6-digit PIN: ")
  local newPin = read("*")
  write("Confirm new PIN: ")
  local confirm = read("*")
  if newPin ~= confirm then
   printError("PIN confirmation does not match.")
   return
  end
  local result = ask({type=kind, card_id=card, pin=pin, new_pin=newPin})
  if result then
   print("Customer PIN updated.")
  end
 end
end

local function bankerLogin()
 local status=ask({type="BANKER_PIN_STATUS"})
 if not status then return false end
 if not status.configured then
  print("Create a new private banker PIN.")
  write("New banker PIN (6 digits): "); local p=read("*")
  write("Confirm banker PIN: "); local p2=read("*")
  if p~=p2 then printError("PIN confirmation does not match."); return false end
  if not ask({type="BANKER_PIN_SETUP",pin=p}) then return false end
  print("Banker PIN configured.")
 end
 for attempt=1,3 do
  write("Banker access PIN: "); local pin=read("*")
  local result=ask({type="BANKER_LOGIN",pin=pin})
  if result then bankerSession=result.session; print("Banker authenticated. Session expires in 10 minutes."); return true end
 end
 return false
end
local function bankerMenu()
 while true do
  print(""); print("NOVA BANKER WORKSTATION"); print("1. Open customer account"); print("2. Credit marks"); print("3. Debit marks"); print("4. Check account balance"); print("5. View transaction history"); print("6. Issue bank card"); print("7. Set / reset customer PIN"); print("8. Block account"); print("9. Unblock account"); print("10. Close account"); print("11. Block card"); print("12. Unblock card"); print("13. Banker audit log"); print("14. Refund shop payment"); print("0. Exit"); write("> "); local c=read()
  if c=="1" then write("Customer name: "); local owner=read(); local pin=pinInput(); local r=ask({type="CREATE_ACCOUNT",owner=owner,pin=pin}); if r then print("Account created. NOVA ID: "..r.account); print("Customer: "..r.owner) end
  elseif c=="2" or c=="3" then local id=accountInput(); write("Amount in marks: "); local amount=tonumber(read()); if amount then local r=ask({type=c=="2" and "CREDIT" or "DEBIT",account=id,amount=amount}); if r then print("New balance: "..r.balance.." marks"); print("Transaction: "..r.transaction) end else printError("Invalid amount.") end
  elseif c=="4" then balance() elseif c=="5" then history() elseif c=="6" then issueCard() elseif c=="7" then local id=accountInput(); local pin=pinInput(); local r=ask({type="SET_PIN",account=id,pin=pin}); if r then print("PIN updated.") end
  elseif c=="8" or c=="9" or c=="10" then local id=accountInput(); local action=c=="8" and "ACCOUNT_BLOCK" or (c=="9" and "ACCOUNT_UNBLOCK" or "ACCOUNT_CLOSE"); local r=ask({type=action,account=id}); if r then print("Account status: "..r.status) end
  elseif c=="11" or c=="12" then write("Card ID: "); local cardId=read(); local r=ask({type=c=="11" and "CARD_BLOCK" or "CARD_UNBLOCK",card_id=cardId}); if r then print("Card status: "..r.status) end
  elseif c=="13" then local r=ask({type="AUDIT_LOG"}); if r then for _,t in ipairs(r.items) do print(t.id.." | "..t.kind.." | "..t.account.." | "..t.amount.." | "..tostring(t.actor or "system")) end end
  elseif c=="14" then write("Original payment transaction ID: "); local tx=read(); local r=ask({type="REFUND_PAYMENT",transaction=tx}); if r then print("Refund completed: "..r.transaction) end
  elseif c=="0" then return else print("Unknown option.") end
 end
end
local function atmMenu()
 while true do
  print(""); print("NOVA ATM"); print("1. Balance"); print("2. History"); print("3. Transfer"); print("4. Change PIN"); print("0. Exit"); write("> "); local c=read()
  if c=="0" then return elseif c=="1" then customerAction("CUSTOMER_BALANCE") elseif c=="2" then customerAction("CUSTOMER_HISTORY") elseif c=="3" then customerAction("TRANSFER") elseif c=="4" then customerAction("CUSTOMER_SET_PIN") else print("Unknown option.") end
 end
end
local function shopMenu()
 print("NOVA PAY / MERCHANT TERMINAL")
 while true do
  print(""); print("1. New customer payment"); print("0. Exit"); write("> "); local c=read()
  if c=="0" then return elseif c=="1" then
   local card=cardIdInput()
   if card then
    write("Item / order description: "); local description=read()
    write("Amount in marks: "); local amount=tonumber(read())
    if not amount or amount<1 or amount%1~=0 then printError("Enter a positive whole-number amount.")
    else
     print(""); print("PAYMENT REVIEW"); print("Item: "..description); print("Amount: "..amount.." marks")
     write("Customer PIN: "); local pin=read("*")
     write("Confirm payment? (yes/no): "); local confirm=read()
     if confirm=="yes" then
      local result=ask({type="PAY",card_id=card,pin=pin,amount=amount,description=description})
      if result then
       if not fs.exists("receipts") then fs.makeDir("receipts") end
       local receiptPath="receipts/"..result.transaction..".txt"; local receipt=fs.open(receiptPath,"w")
       if receipt then receipt.write("NOVA BANK PAYMENT RECEIPT\\nTransaction: "..result.transaction.."\\nItem: "..description.."\\nAmount: "..amount.." marks\\nRemaining balance: "..result.balance.." marks\\n"); receipt.close() end
       print("PAYMENT APPROVED"); print("Receipt: "..result.transaction); print("Saved: "..receiptPath); print("Remaining balance: "..result.balance.." marks")
      end
     else print("Payment cancelled.") end
    end
   end
  else print("Unknown option.") end
 end
end
print("NOVA BANK / "..string.upper(role)); print("Computer ID: "..os.getComputerID()); print("Central server ID: "..serverId)
local ping=ask({type="PING"}); if not ping then return end
print("Connected to "..tostring(ping.bank).." | Server "..tostring(ping.server_id))
if role=="banker" then if bankerLogin() then bankerMenu() end elseif role=="atm" then atmMenu() elseif role=="shop" then shopMenu() else printError("Unsupported terminal role.") end
