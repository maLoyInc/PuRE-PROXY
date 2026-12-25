-- PuRE-PROXY / Premium Core
-- Logic kalkulator, command dan state Visual Clothes. UI terpisah di ui.lua.

local Proxy = { Version = "0.5.1" }

local MAX_AMOUNT = 1000000000000
local WL_PER_DL = 100
local WL_PER_BGL = 10000

local function trim(value)
    return (tostring(value):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function finite(value)
    if type(value) ~= "number" and type(value) ~= "string" then return nil end
    local n = tonumber(value)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return nil end
    return n
end

local function amount(value)
    local n = finite(value)
    if n == nil or n < 0 or n > MAX_AMOUNT or n ~= math.floor(n) then
        return nil
    end
    return n
end

-- Saldo: terima jumlah WL, DL, BGL secara manual.
-- Hasil: wl, dl, bgl, total (dalam satuan WL).
function Proxy.balance(wl, dl, bgl)
    wl, dl, bgl = amount(wl), amount(dl), amount(bgl)
    if wl == nil or dl == nil or bgl == nil then
        return nil, "Jumlah lock harus bilangan bulat nonnegatif"
    end
    local total = wl + dl * WL_PER_DL + bgl * WL_PER_BGL
    if total > MAX_AMOUNT then return nil, "Total saldo terlalu besar" end
    return { wl = wl, dl = dl, bgl = bgl, total = total }
end

function Proxy.formatBalance(wl, dl, bgl)
    local saldo, err = Proxy.balance(wl, dl, bgl)
    if not saldo then return nil, err end
    return ("BGL %d | DL %d | WL %d\nTotal %d WL"):format(
        saldo.bgl, saldo.dl, saldo.wl, saldo.total
    )
end

-- Parsing persentase manual, termasuk format Indonesia (10,5%).
function Proxy.parseTax(value)
    if type(value) ~= "number" and type(value) ~= "string" then
        return nil, "Tax harus angka 0-100"
    end
    local raw = trim(value):gsub("%%%s*$", ""):gsub(",", ".")
    local n = finite(trim(raw))
    if n == nil or n < 0 or n > 100 then
        return nil, "Tax harus angka 0-100"
    end
    return n
end

-- Kalkulator pembagian pot/tax. Tidak mengirim atau memindahkan barang.
-- Formula pembulatan mengikuti script lama; paid bersifat opsional.
function Proxy.payout(pot, tax, paid)
    pot = amount(pot)
    if paid == nil then paid = 0 end
    paid = amount(paid)
    if pot == nil or paid == nil then
        return nil, "Pot dan paid harus bilangan bulat nonnegatif"
    end
    local rate, err = Proxy.parseTax(tax)
    if rate == nil then return nil, err end
    local pay = math.floor(pot * (100 - rate) / 100 + 1e-9)
    return { pot = pot, tax = rate, pay = pay, cut = pot - pay,
        paid = paid, due = math.max(0, pay - paid) }
end

-- Kalkulasi REME berdasarkan angka input manual.
-- Aturan asli: 0,19,28 -> 0; 29 -> 1; lainnya reduksi digit.
function Proxy.reme(value)
    local n = finite(value)
    if n == nil or math.abs(n) > MAX_AMOUNT then
        return nil, "Masukkan angka yang valid"
    end
    n = math.abs(math.floor(n))
    if n == 0 or n == 19 or n == 28 then return 0 end
    if n == 29 then return 1 end
    while n > 9 do
        local sum = 0
        while n > 0 do
            sum = sum + n % 10
            n = math.floor(n / 10)
        end
        n = sum
    end
    return n
end

-- Parser input lokal untuk UI. Hanya perintah kalkulator;
-- tidak mengeksekusi perintah atau mengambil alih chat game.
local COMMANDS = { balance = true, reme = true, tax = true, pot = true }

function Proxy.parseCommand(value)
    if type(value) ~= "string" then return nil, "Masukkan teks perintah" end
    local name, args = trim(value):match("^/([%a]+)%s+(.*)$")
    if not name then name = trim(value):match("^/([%a]+)$") end
    if not name then return nil, "Format perintah tidak valid" end
    name = name:lower()
    if not COMMANDS[name] then return nil, "Perintah tidak tersedia" end
    return { name = name, args = trim(args or "") }
end

-- Jalankan perhitungan berdasarkan teks dalam panel Perintah.
-- Tidak menerima/mengirim chat atau melakukan aksi game.
local function groupNumber(n)
    local digits = ("%.0f"):format(n)
    local grouped = digits:reverse():gsub("(%d%d%d)", "%1."):reverse()
    return (grouped:gsub("^%.", ""))
end

local function payoutText(value)
    return ("Dibayar: %s WL\nTax: %s WL\nSisa pembayaran: %s WL"):format(
        groupNumber(value.pay), groupNumber(value.cut), groupNumber(value.due)
    )
end

function Proxy.runCommand(value)
    local cmd, err = Proxy.parseCommand(value)
    if not cmd then return nil, err end
    local args = {}
    for word in cmd.args:gmatch("%S+") do args[#args + 1] = word end

    if cmd.name == "balance" then
        if #args ~= 3 then return nil, "Format: /balance <WL> <DL> <BGL>" end
        return Proxy.formatBalance(args[1], args[2], args[3])
    elseif cmd.name == "reme" then
        if #args ~= 1 then return nil, "Format: /reme <angka>" end
        local n, message = Proxy.reme(args[1])
        if n == nil then return nil, message end
        return "REME: " .. tostring(n)
    elseif cmd.name == "tax" then
        if #args ~= 1 then return nil, "Format: /tax <persen>" end
        local n, message = Proxy.parseTax(args[1])
        if n == nil then return nil, message end
        return "Tax valid: " .. tostring(n) .. "%"
    elseif cmd.name == "pot" then
        if #args < 2 or #args > 3 then
            return nil, "Format: /pot <pot WL> <tax %> [paid WL]"
        end
        local result, message = Proxy.payout(args[1], args[2], args[3])
        if not result then return nil, message end
        return payoutText(result)
    end
    return nil, "Perintah tidak tersedia"
end

-- Visual Clothes: klasifikasi data katalog yang diberikan oleh pemilik game.
-- State pilihan hanya untuk sesi ini, tidak menambah item pada inventory.
local SLOT = {
    hat="hat",helmet="hat",head="hat",cap="hat",hair="hair",
    face="face",mask="face",glasses="face",eyes="face",
    neck="neck",necklace="neck",shirt="shirt",top="shirt",torso="shirt",body="shirt",
    pants="pants",legs="pants",bottom="pants",shoes="shoes",feet="shoes",boots="shoes",
    back="back",wings="back",cape="back",hand="hand",hands="hand",held="hand",
    aura="aura",ances="ances",skin="skin",chest="chest",
}
local SLOT_FIELDS = {"slot","part","equipSlot","wearSlot","clothSlot","clothType","wearAt","bodyPart","equipType","category","type","kind","wear","equip","clothes","cloth","clothing","wearable"}
local RARITY_FIELDS = {"rarity","rare","tier","grade","quality","class"}
local LIMITED_FIELDS = {"limited","event","seasonal","exclusive","special","promo","stock","supply","maxSupply","edition","serial","untradeable"}
local RARE_WORDS = {"rare","epic","legend","mythic","unique","ultra","secret","divine","exotic","super"}
local LIMITED_WORDS = {"limited","event","exclusive","seasonal","special","anniversary","promo","collab"}
local function has(v, words)
    if type(v) ~= "string" then return false end
    for _, word in ipairs(words) do if v:lower():find(word, 1, true) then return true end end
    return false
end
local function slotOf(item)
    for _, field in ipairs(SLOT_FIELDS) do
        local v = item[field]
        if type(v) == "table" then v = v.slot or v.part or v.type end
        if type(v) == "string" and SLOT[v:lower()] then return SLOT[v:lower()] end
    end
end

local catalog, byId, worn, adapter = {}, {}, {}, {}
function Proxy.setCatalog(items, threshold)
    if type(items) ~= "table" then return nil, "Katalog harus berupa tabel" end
    local nextCatalog, nextById, nums = {}, {}, {}
    for id, item in pairs(items) do
        if type(item) == "table" and type(item.name) == "string" then
            local itemId, slot = tonumber(item.id or id), slotOf(item)
            if itemId and itemId > 0 and itemId % 1 == 0 and slot and not nextById[itemId] then
                local rarity
                for _, field in ipairs(RARITY_FIELDS) do
                    if item[field] ~= nil and item[field] ~= false then rarity = item[field]; break end
                end
                local limited = has(rarity, LIMITED_WORDS) or has(item.name, {"limited"})
                    or has(item.desc, {"limited","exclusive","seasonal","anniversary","event item","no longer","only available"})
                for _, field in ipairs(LIMITED_FIELDS) do
                    local v = item[field]
                    limited = limited or v == true or (type(v) == "number" and v > 0) or has(v, LIMITED_WORDS)
                end
                local rec = {id=itemId,name=item.name,slot=slot,limited=limited==true,rarity=rarity,rare=rarity==true or has(rarity, RARE_WORDS)}
                nextCatalog[#nextCatalog+1]=rec; nextById[itemId]=rec
                if type(rarity)=="number" and rarity<999 then nums[#nums+1]=rarity end
            end
        end
    end
    table.sort(nums)
    local manual = tonumber(threshold)
    local cutoff = manual and manual > 0 and manual or (#nums>0 and nums[#nums]>nums[1] and nums[math.max(1,math.ceil(#nums*.75))] or math.huge)
    for _, rec in ipairs(nextCatalog) do
        local rv=rec.rarity
        if type(rv)=="number" and rv<999 then
            rec.rare=rec.rare or (manual and manual>0 and rv>=cutoff or rv>cutoff)
        end
    end
    table.sort(nextCatalog,function(a,b) return a.name:lower()==b.name:lower() and a.id<b.id or a.name:lower()<b.name:lower() end)
    catalog,byId=nextCatalog,nextById
    worn={}
    return #catalog
end
local function copy(t) local o={} for k,v in pairs(t) do o[k]=v end return o end
function Proxy.listClothes(filter, search)
    local result={}
    filter=(filter or "all"):lower();search=(search or ""):lower()
    for _, item in ipairs(catalog) do
        local match=filter=="all" or filter=="limited" and item.limited or filter=="rare" and item.rare or filter=="limited + rare" and (item.limited or item.rare)
        if match and (search=="" or item.name:lower():find(search,1,true) or tostring(item.id)==search) then result[#result+1]=copy(item) end
    end
    return result
end
function Proxy.getSet() return copy(worn) end
function Proxy.hasPreview() return type(adapter.previewClothes)=="function" end
local function changeSet(nextSet)
    if type(adapter.previewClothes)=="function" then
        local ok, result, err=pcall(adapter.previewClothes,copy(nextSet))
        if not ok then return nil,tostring(result) end
        if result==false then return nil,err or "Preview gagal" end
    end
    worn=nextSet
    return copy(worn)
end
function Proxy.wear(id)
    local item=byId[tonumber(id)]
    if not item then return nil,"ID clothes tidak ditemukan di katalog" end
    local nextSet=copy(worn);nextSet[item.slot]=item.id
    return changeSet(nextSet)
end
function Proxy.takeOff(idOrSlot)
    local item=byId[tonumber(idOrSlot)]
    local slot=item and item.slot or SLOT[tostring(idOrSlot):lower()]
    if not slot then return nil,"Slot atau ID tidak valid" end
    local nextSet=copy(worn);nextSet[slot]=nil
    return changeSet(nextSet)
end
function Proxy.resetSet() return changeSet({}) end
function Proxy.configure(options)
    if type(options)~="table" then return nil,"Konfigurasi harus tabel" end
    adapter=options
    if options.catalog then return Proxy.setCatalog(options.catalog,options.threshold) end
    return true
end

-- Runtime features. Only consume data/events exposed by a game-authorized integration.
-- No polling, heap scanning, replacement of game listeners, or inventory mutation.
local runtime = {
    gems = {enabled=false, range=8, chat=false, total=0},
    spin = {enabled=false, range=8, reme=false, last=nil},
    wrench = {mode=nil},
    host = {tax=0, pot=0, paid=0, positions={}},
}
local runtimeConnections = {}
local playerGuiRef
local present
local function toggle(value, current)
    value=trim(value or ""):lower()
    if value=="" then return not current end
    if value=="on" then return true end
    if value=="off" then return false end
    return nil,"Gunakan on atau off"
end
local function rangeValue(value)
    local n=tonumber(trim(value or ""))
    if not n or n<0 or n>100 or n~=math.floor(n) then return nil,"Jarak harus bilangan bulat 0–100" end
    return n
end
local function inRange(range, distance)
    return range==0 or (type(distance)=="number" and distance>=0 and distance<=range)
end
local function call(name,...)
    local fn=adapter[name]
    if type(fn)~="function" then return nil,"Integrasi "..name.." belum terhubung" end
    local ok,value,message=pcall(fn,...)
    if not ok then return nil,tostring(value) end
    return value,message
end
function Proxy.liveBalance()
    local data,err=call("getBalance")
    if type(data)~="table" then return nil,err or "Data saldo belum tersedia" end
    return Proxy.balance(data.wl,data.dl,data.bgl)
end
function Proxy.recordGem(amountValue,distance)
    local n=amount(amountValue)
    if not n or n==0 or not inRange(runtime.gems.range,distance) then return nil end
    runtime.gems.total=runtime.gems.total+n
    local message=("+%d gems | Sesi: %d"):format(n,runtime.gems.total)
    if runtime.gems.enabled and present then present(message) end
    if runtime.gems.chat and type(adapter.sendGemMessage)=="function" then
        -- The game's chat implementation owns permissions, rate limits and sending.
        call("sendGemMessage",n,runtime.gems.total)
    end
    return message
end
function Proxy.recordSpin(value,distance)
    local n=finite(value)
    if not n or n~=math.floor(n) or n<0 or n>MAX_AMOUNT or not inRange(runtime.spin.range,distance) then return nil end
    local text=("Spin: %d"):format(n)
    if runtime.spin.reme then text=text.." | REME: "..Proxy.reme(n) end
    runtime.spin.last=text
    if runtime.spin.enabled and present then present(text) end
    return text
end
function Proxy.wrenchSelected(target)
    local mode=runtime.wrench.mode
    if not mode then return nil,"Mode Wrench mati" end
    if target==nil then return nil,"Pilih pemain terlebih dahulu" end
    -- The game server must authorize target/action and enforce role permissions.
    return call("wrenchAction",mode,target)
end
function Proxy.hostStatus()
    local h=runtime.host
    local positions={}
    for k,v in pairs(h.positions) do positions[k]=v end
    return {tax=h.tax,pot=h.pot,paid=h.paid,positions=positions}
end
function Proxy.setHostPot(value)
    local n=amount(value)
    if not n then return nil,"Pot harus bilangan bulat nonnegatif" end
    runtime.host.pot=n;runtime.host.paid=0
    return Proxy.hostStatus()
end
function Proxy.setHostTax(value)
    local rate,err=Proxy.parseTax(value)
    if not rate then return nil,err end
    runtime.host.tax=rate
    return rate
end
function Proxy.setHostPosition(slot)
    if slot~="1" and slot~="2" and slot~="save" then return nil,"Pos harus 1, 2 atau save" end
    local position,err=call("getPosition")
    if position==nil then return nil,err or "Posisi belum tersedia" end
    runtime.host.positions[slot]=position
    return true
end
function Proxy.hostPlan(slot)
    if slot~="1" and slot~="2" then return nil,"Pilih Pos 1 atau Pos 2" end
    local h=runtime.host
    local result,err=Proxy.payout(h.pot,h.tax,h.paid)
    if not result then return nil,err end
    return {slot=slot,pot=result.pot,tax=result.tax,cut=result.cut,pay=result.pay,due=result.due}
end
function Proxy.runtimeStatus()
    return {gems=copy(runtime.gems),spin=copy(runtime.spin),wrench=copy(runtime.wrench),host=Proxy.hostStatus()}
end
local function disconnectRuntime()
    for _,c in ipairs(runtimeConnections) do pcall(function() c:Disconnect() end) end
    runtimeConnections={}
end
local function bindRuntime()
    disconnectRuntime()
    local eventHandlers={gemEvent=Proxy.recordGem,spinEvent=Proxy.recordSpin,wrenchEvent=Proxy.wrenchSelected}
    for eventKey,callback in pairs(eventHandlers) do
        if adapter[eventKey] then
            local ok,connection=pcall(function() return adapter[eventKey]:Connect(callback) end)
            if ok and connection then runtimeConnections[#runtimeConnections+1]=connection end
        end
    end
end
local HELP = {
    {"proxy","/proxy","Info Proxy"},
    {"balance","/balance [WL DL BGL]","Saldo dari API inventori atau input manual"},
    {"gems","/gems [on|off]","Notifikasi perolehan gems"},
    {"gemsrange","/gemsrange <jarak>","Jarak notifikasi gems, 0 = tanpa batas"},
    {"cgems","/cgems [on|off]","Chat notifikasi gems (butuh integrasi chat resmi)"},
    {"wp","/wp [on|off]","Wrench Pull (butuh API berizin)"},
    {"wk","/wk [on|off]","Wrench Kick (butuh API berizin)"},
    {"wb","/wb [on|off]","Wrench Ban (butuh API berizin)"},
    {"spin","/spin [on|off]","Tampilkan hasil spin yang teramati"},
    {"spinrange","/spinrange <jarak>","Jarak tampilan spin"},
    {"reme","/reme [angka|on|off]","Kalkulasi REME atau toggle overlay"},
    {"set","/set","Visual Clothes"},
    {"tax","/tax <persen>","Atur tax Host"},
    {"pot","/pot [nilai|reset]","Status/atur pot Host"},
    {"pos","/pos 1|2|save","Simpan posisi Host (butuh API posisi)"},
    {"possave","/possave","Simpan posisi tax (butuh API posisi)"},
    {"win","/win 1|2","Hitung pembagian Host untuk posisi pemenang"},
}
local known={}
for _,row in ipairs(HELP) do known[row[1]]=true end
local function handler(name)
    return known[name] and type(adapter.handlers)=="table" and type(adapter.handlers[name])=="function" and adapter.handlers[name] or nil
end
function Proxy.help()
    local rows={}
    for _,row in ipairs(HELP) do
        local name=row[1]
        local linked=true
        if name=="gems" or name=="gemsrange" then linked=adapter.gemEvent~=nil
        elseif name=="cgems" then linked=adapter.gemEvent~=nil and type(adapter.sendGemMessage)=="function"
        elseif name=="wp" or name=="wk" or name=="wb" then linked=adapter.wrenchEvent~=nil and type(adapter.wrenchAction)=="function"
        elseif name=="spin" or name=="spinrange" then linked=adapter.spinEvent~=nil
        elseif name=="pos" or name=="possave" then linked=type(adapter.getPosition)=="function" end
        linked=linked or handler(name)~=nil
        rows[#rows+1]={name=name,syntax=row[2],description=row[3],available=linked}
    end
    return rows
end
local function runtimeCommand(name,rest)
    if name=="balance" and rest=="" then
        local data,err=Proxy.liveBalance()
        if not data then return nil,err end
        return Proxy.formatBalance(data.wl,data.dl,data.bgl)
    elseif name=="gems" or name=="cgems" or name=="spin" then
        local state=name=="spin" and runtime.spin or runtime.gems
        local key=name=="cgems" and "chat" or "enabled"
        local value,err=toggle(rest,state[key])
        if value==nil then return nil,err end
        if name=="cgems" and value and type(adapter.sendGemMessage)~="function" then return nil,"Integrasi chat gem belum terhubung" end
        state[key]=value
        return name..": "..(value and "ON" or "OFF")
    elseif name=="gemsrange" or name=="spinrange" then
        local state=name=="gemsrange" and runtime.gems or runtime.spin
        local value,err=rangeValue(rest)
        if value==nil then return nil,err end
        state.range=value;return name..": "..value
    elseif name=="wp" or name=="wk" or name=="wb" then
        local mode=({wp="pull",wk="kick",wb="ban"})[name]
        local value,err=toggle(rest,runtime.wrench.mode==mode)
        if value==nil then return nil,err end
        runtime.wrench.mode=value and mode or nil
        return "Wrench: "..(runtime.wrench.mode or "OFF")
    elseif name=="reme" and (rest=="" or rest=="on" or rest=="off") then
        local value,err=toggle(rest,runtime.spin.reme)
        if value==nil then return nil,err end
        runtime.spin.reme=value;return "REME overlay: "..(value and "ON" or "OFF")
    elseif name=="tax" then
        local rate,err=Proxy.setHostTax(rest)
        if not rate then return nil,err end
        return "Tax: "..tostring(rate).."%"
    elseif name=="pot" then
        if rest=="reset" then Proxy.setHostPot(0)
        elseif rest~="" then
            if rest:find("%s") then return Proxy.runCommand("/pot "..rest) end
            local ok,err=Proxy.setHostPot(rest);if not ok then return nil,err end
        end
        local h=runtime.host
        return ("Pot: %d WL | Tax: %s%% | Paid: %d WL"):format(h.pot,h.tax,h.paid)
    elseif name=="pos" or name=="possave" then
        local slot=name=="possave" and "save" or rest
        local ok,err=Proxy.setHostPosition(slot)
        if not ok then return nil,err end
        return "Pos "..slot.." tersimpan"
    elseif name=="win" then
        local plan,err=Proxy.hostPlan(rest)
        if not plan then return nil,err end
        return ("Pos %s | Payout: %d WL | Tax: %d WL (perhitungan)"):format(plan.slot,plan.due,plan.cut)
    end
    return Proxy.runCommand("/"..name.." "..rest)
end

local controller, ui, commandObjects = nil, nil, {}
local BASE = "https://raw.githubusercontent.com/maLoyInc/PuRE-PROXY/main/"
local chatConnections = {}
local chatInputConnections = {}
local chatEpoch=0
local function disconnectList(items)
    for _, connection in ipairs(items) do pcall(function() connection:Disconnect() end) end
end
local function disconnectChat()
    chatEpoch=chatEpoch+1
    disconnectList(chatConnections)
    disconnectList(chatInputConnections)
    chatConnections,chatInputConnections={},{}
end
local function getUI()
    if ui then return ui end
    if script and script.Parent then
        local module = script.Parent:FindFirstChild("ui")
        if module and module:IsA("ModuleScript") then ui=require(module); return ui end
    end
    if game and type(loadstring)=="function" then
        local ok,body=pcall(function() return game:HttpGet(BASE.."ui.lua") end)
        if not ok then error("Gagal unduh ui.lua: "..tostring(body)) end
        if type(body)~="string" or body:match("^%s*404") or body:match("^%s*<") then
            error("ui.lua tidak tersedia dari raw GitHub. Periksa visibility repo dan branch main.")
        end
        local compile,err=loadstring(body)
        assert(compile,"ui.lua gagal dikompilasi: "..tostring(err))
        local candidate=compile()
        assert(type(candidate)=="table" and type(candidate.mount)=="function" and type(candidate.notify)=="function","ui.lua bukan modul PuRE-PROXY")
        ui=candidate;return ui
    end
    error("ModuleScript ui.lua belum dipasang")
end
function Proxy.mount(playerGui, tab)
    controller = getUI().mount(playerGui,Proxy,tab)
    return controller
end
function Proxy.handleCommand(text, playerGui)
    if type(text)~="string" then return nil,"Perintah tidak valid" end
    local name,rest=trim(text):match("^/([%a]+)%s*(.-)$")
    if not name then return nil,"Format perintah tidak valid" end
    name=name:lower()
    if name=="proxy" or name=="set" then
        if not playerGui then return nil,"PlayerGui belum siap" end
        Proxy.mount(playerGui,name=="set" and "set" or "info")
        return true
    end
    local fn=handler(name)
    if fn then return fn(rest) end
    if not known[name] then return nil,"Perintah tidak tersedia" end
    for _,row in ipairs(Proxy.help()) do
        if row.name==name and not row.available then return nil,"Integrasi game untuk /"..name.." belum terhubung" end
    end
    if name=="reme" and (rest=="" or rest=="on" or rest=="off") and not adapter.spinEvent then
        return nil,"Integrasi hasil spin belum terhubung"
    end
    return runtimeCommand(name,rest)
end
function Proxy.cleanup()
    disconnectChat()
    disconnectRuntime()
    present=nil
    playerGuiRef=nil
    for _, instance in ipairs(commandObjects) do pcall(function() instance:Destroy() end) end
    commandObjects={}
    if controller then controller:Destroy();controller=nil end
    Proxy.resetSet()
end
function Proxy.start(player, chatService)
    if not player then return nil,"LocalPlayer belum siap" end
    disconnectChat()
    local epoch=chatEpoch
    local playerGui=player:WaitForChild("PlayerGui")
    playerGuiRef=playerGui
    present=function(message)
        local ok,UI=pcall(getUI)
        if ok then UI.notify(playerGuiRef,message)
        else warn("[PuRE-PROXY] "..tostring(UI)) end
    end
    bindRuntime()
    chatService=chatService or game:GetService("TextChatService")
    for _, old in ipairs(chatService:GetChildren()) do
        if old:IsA("TextChatCommand") and old.Name:sub(1,10)=="PuREProxy_" then old:Destroy() end
    end
    commandObjects={}
    local enabled={}
    for _,row in ipairs(Proxy.help()) do if row.available then enabled[row.name]=true end end
    local lastText,lastTime=nil,-math.huge
    local function accepted(text)
        if type(text)~="string" then return false end
        local name=trim(text):match("^/([%a]+)")
        return name~=nil and enabled[name:lower()]==true
    end
    local function dispatch(text)
        if epoch~=chatEpoch then return end
        if not accepted(text) then return end
        text=trim(text)
        local now=os.clock()
        if lastText==text and now-lastTime<0.35 then return end
        lastText,lastTime=text,now
        local ok,result,err=pcall(Proxy.handleCommand,text,playerGui)
        if not ok then err=tostring(result);result=nil end
        if result~=true then present(result or err or "Perintah selesai") end
    end
    for _, row in ipairs(Proxy.help()) do
        if row.available then
            local command=Instance.new("TextChatCommand")
            command.Name="PuREProxy_"..row.name
            command.PrimaryAlias="/"..row.name
            command.Triggered:Connect(function(origin,text)
                if origin and origin.UserId~=player.UserId then return end
                dispatch(text)
            end)
            command.Parent=chatService
            commandObjects[#commandObjects+1]=command
        end
    end
    -- Growblox-style custom chat: observe only the local player's own text box.
    -- Do not clear the field, disable game connections, or suppress game messages.
    local input
    local function findInput()
        local node=playerGui
        for _,name in ipairs({"ChatGui","HUD","ConsoleClip","Bar","Field","Input"}) do
            node=node and node:FindFirstChild(name)
        end
        if node and node:IsA("TextBox") then return node end
    end
    local function connectInput()
        if epoch~=chatEpoch then return end
        local nextInput=findInput()
        if input==nextInput then return end
        disconnectList(chatInputConnections);chatInputConnections={}
        input=nextInput
        if not input then return end
        local box=input
        local draft
        chatInputConnections[#chatInputConnections+1]=box.Focused:Connect(function() draft=nil end)
        chatInputConnections[#chatInputConnections+1]=box:GetPropertyChangedSignal("Text"):Connect(function()
            if box:IsFocused() then draft=accepted(box.Text) and box.Text or nil end
        end)
        chatInputConnections[#chatInputConnections+1]=box.FocusLost:Connect(function(enter)
            if enter then dispatch(accepted(box.Text) and box.Text or draft) end
            draft=nil
        end)
    end
    connectInput()
    if playerGui.DescendantAdded and playerGui.DescendantRemoving then
        chatConnections[#chatConnections+1]=playerGui.DescendantAdded:Connect(function(node)
            if node.Name=="Input" or node.Name=="ChatGui" then task.defer(connectInput) end
        end)
        chatConnections[#chatConnections+1]=playerGui.DescendantRemoving:Connect(function(node)
            if node==input then task.defer(connectInput) end
        end)
    end
    return true
end

-- LocalScript atau loadstring: pasang listener saja. Tidak membuka UI saat mulai.
-- ModuleScript: panggil Proxy.start() sendiri.
if game and (not script or not script:IsA("ModuleScript")) then
    local players=game:GetService("Players")
    local player=players.LocalPlayer
    if player then Proxy.start(player) end
end
return Proxy


