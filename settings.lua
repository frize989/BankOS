return {
  bank_name = "NOVA Bank",
  protocol = "nova_bank_v1",
  computers = {
    ["251"] = { role = "server", server_id = 251 },
    ["250"] = { role = "banker", server_id = 251 },
    ["252"] = { role = "shop", server_id = 251 },
    ["253"] = { role = "atm", server_id = 251 }
  }
}
