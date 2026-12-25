-- SBX_OK
-- Premium Proxy standalone: 18 chat commands, Host and Visual Clothes.
-- Source feature bodies retained; only shared game discovery, movement, inventory,
-- chat, configuration and UI dependencies are included.

local G = (getgenv and getgenv()) or _G
for _, key in ipairs({ "__SlowBox", "__GTFarm" }) do -- __GTFarm = nama versi lama
    if G[key] and G[key].Cleanup then pcall(G[key].Cleanup) end
    G[key] = nil
end
local Session = {}
Session.Build = "2026-12-25-premium-proxy-core-only-3"
G.__SlowBox = Session
local function alive()
    return G.__SlowBox == Session
end
-- Siap hubungkan = Arrived true (sudah di dalam world), atau ScreenGui "Loading" sudah hilang / tersembunyi.
do
    local seen, since = false, os.clock()
    function Session.loadingDone()
        local lp = game:GetService("Players").LocalPlayer
        if not lp or not game:IsLoaded() then return false end
        if lp:GetAttribute("Arrived") == true then return true end
        local pg = lp:FindFirstChildOfClass("PlayerGui")
        if not pg then return false end
        local gui = pg:FindFirstChild("Loading")
        if not gui then return seen or os.clock() - since >= 1 end
        seen = true
        if not gui.Enabled then return true end
        local back = gui:FindFirstChild("Back")
        if not back or not back.Visible then return true end
        return back:IsA("CanvasGroup") and back.GroupTransparency >= 0.95
    end
end
-- Alias executor tetap lokal agar lingkungan game tidak ikut berubah.
local getgc = getgc or get_gc_objects
local getmodules = getmodules or get_modules
local gethui = gethui or get_hidden_gui
local getconnections = getconnections or get_connections
local getloadedmodules = getloadedmodules or get_loaded_modules
-- Snapshot heap dipakai bersama: getgc() satu panggilan tidak bisa di-yield (frame beku),
-- jadi dipanggil sesedikit mungkin. Cache 45 dtk; dibuang saat pindah world (invalidateHeap).

-- ===== filtergc native: berurutan tanpa jeda (1 freeze, bukan 5-6 patah) + hasil modul di-cache =====
-- Tabel modul game (ItemDB, Inventory, Net, WorldMenu) sama di semua world, jadi hasilnya
-- dipakai ulang sepanjang sesi (dihapus hanya saat tombol Hubungkan ditekan manual). Tabel world tidak
-- di-cache karena objek world berganti tiap masuk world.
Session.FilterCache = {}
Session.NativeSpecs = {
    World = { "fg", "bg", "w", "h" },
    ItemDB = { 2, 4 }, Inventory = { "new", "add", "remove", "count", "used", "room", "select" },
    Net = { "call", "on", "worldTag", "CALLS" },
    WorldMenu = { "isDown", "KEYS" },
}
function Session.nativeFilter(name)
    local api = filtergc or filter_gc
    if type(api) ~= "function" then return false, "executor tidak punya filtergc" end
    local cacheable = name ~= "World"
    local hit = cacheable and Session.FilterCache[name]
    if hit then return hit.ok, hit.values end
    local ok, values = pcall(api, "table", { Keys = Session.NativeSpecs[name] }, false)
    if cacheable then Session.FilterCache[name] = { ok = ok, values = values } end
    return ok, values
end
function Session.nativeBurst()
    for _, name in ipairs({ "World", "ItemDB", "Inventory", "Net", "WorldMenu" }) do
        if not alive() then return end
        Session.nativeFilter(name)
    end
end

-- Jendela scan: getgc untuk pemanggil latar belakang HANYA boleh di sekitar masuk game / masuk world /
-- tombol Hubungkan (freeze di saat itu wajar). Di luar jendela = tidak ada getgc sama sekali.
Session.Heap = { objects = nil, reason = nil, readable = nil, at = -math.huge, cost = 0, nextAllowed = 0, window = os.clock() + 90 }
function Session.openHeapWindow(sec)
    local H = Session.Heap
    H.window = math.max(H.window, os.clock() + (sec or 60))
    H.nextAllowed = 0
end
function Session.invalidateHeap()
    local H = Session.Heap
    H.objects, H.reason, H.readable, H.at = nil, nil, nil, -math.huge
    Session.openHeapWindow(60)
end
function Session.runtimeObjects(background, cachedOnly)
    local H = Session.Heap
    local now = os.clock()
    if H.objects and now - H.at < 45 then return H.objects, H.reason, H.readable end
    if cachedOnly then return nil, "tidak ada snapshot heap (ditunda saat aktivitas jalan)" end
    if type(getgc) ~= "function" then return nil, "Executor tidak punya getgc()" end
    -- Pemanggil latar belakang tidak boleh memicu scan baru selama cooldown (cegah FPS drop berulang).
    if background and now > H.window then return nil, "scan heap ditunda (sudah di dalam world)" end
    if background and now < H.nextAllowed then return nil, "scan heap ditunda (cooldown)" end
    local function read(includeTables)
        local ok, objects
        if includeTables then ok, objects = pcall(getgc, true) else ok, objects = pcall(getgc) end
        if not ok then return nil, tostring(objects) end
        if type(objects) ~= "table" then return nil, "hasil bukan tabel" end
        for _, value in pairs(objects) do
            if type(value) == "table" or type(value) == "function" then return objects, nil, true end
        end
        return objects
    end
    local objects, reason, readable = read(true)
    if not readable then
        local fallback, fallbackReason, fallbackReadable = read(false)
        objects, reason, readable = fallbackReadable and fallback or objects or fallback, fallbackReason or reason, fallbackReadable == true
    else
        reason = nil
    end
    H.cost = os.clock() - now
    H.nextAllowed = os.clock() + math.max(30, H.cost * 100)
    if objects then
        H.objects, H.reason, H.readable, H.at = objects, reason, readable, os.clock()
        local stamp = H.at
        task.delay(46, function() if H.at == stamp then H.objects = nil end end) -- lepas memori snapshot
    end
    return objects, reason, readable
end
function Session.connectionFunction(connection)
    if type(connection) == "function" then return connection end
    local ok, fn = pcall(function() return connection.Function end)
    if ok and type(fn) == "function" then return fn end
    ok, fn = pcall(function() return connection.Callback end)
    if ok and type(fn) == "function" then return fn end
    if type(getconnectionfunction) == "function" then
        ok, fn = pcall(getconnectionfunction, connection)
        if ok and type(fn) == "function" then return fn end
    end
end
function Session.scanStep(budget, visited)
    if visited % 64 ~= 0 or os.clock() < budget.next then return end
    task.wait()
    budget.next = os.clock() + (budget.slice or 0.0015)
end
Session.InitStep = "layanan game"

print("[SlowBox] Memuat build " .. Session.Build)

do
    local getId = getthreadidentity or get_thread_identity or getidentity or (syn and syn.get_thread_identity)
    if type(getId) == "function" then pcall(function() Session.Ident = getId() end) end
    Session.Exec = coroutine.create(function(job)
        while true do
            local ok, err = pcall(job)
            job = coroutine.yield(ok, err)
        end
    end)
end

---------------------------------------------------------------------
-- SERVICES & MODULE GAME
---------------------------------------------------------------------
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer
local PlayerGui
local Shared, WorldRemotes, SetTileRemote
local ItemDB, InventoryModule, NetOk, Net
local GameGui, MenuModOk, MenuModule
do
    local deadline = os.clock() + 15
    while not LocalPlayer and os.clock() < deadline do
        task.wait(0.1)
        LocalPlayer = Players.LocalPlayer
    end
    assert(LocalPlayer, "[SlowBox] LocalPlayer belum tersedia. Masuk ke game lalu execute ulang.")

    local function requiredChild(parent, name)
        Session.InitStep = parent:GetFullName() .. "/" .. name
        local child = parent:FindFirstChild(name) or parent:WaitForChild(name, 15)
        assert(child, "[SlowBox] Tidak menemukan " .. Session.InitStep .. " setelah 15 detik.")
        return child
    end
    PlayerGui = requiredChild(LocalPlayer, "PlayerGui")
    Shared = ReplicatedStorage:FindFirstChild("Shared") or ReplicatedStorage
    GameGui = PlayerGui:FindFirstChild("GameGui")
    Session.Modules = {}
    local indexed, seen, loaded = {}, {}, {}
    local function isModule(object)
        local ok, yes = pcall(function() return object:IsA("ModuleScript") end)
        return ok and yes
    end
    local function add(object)
        if isModule(object) and not seen[object] then
            seen[object] = true
            indexed[#indexed + 1] = object
        end
    end
    local function refreshIndex()
        indexed, seen, loaded = {}, {}, {}
        for _, root in ipairs({ ReplicatedStorage, PlayerGui, LocalPlayer:FindFirstChild("PlayerScripts") or false }) do
            if root then
                local ok, descendants = pcall(root.GetDescendants, root)
                if ok and type(descendants) == "table" then for _, object in pairs(descendants) do add(object) end end
            end
        end
        local used = {}
        for _, api in ipairs({ getloadedmodules or false, getmodules or false }) do
            if type(api) == "function" and not used[api] then
                used[api] = true
                local ok, objects = pcall(api)
                if ok and type(objects) == "table" then
                    for key, value in pairs(objects) do
                        local object = isModule(value) and value or key
                        add(object)
                        if api == getloadedmodules and isModule(object) then loaded[object] = true end
                    end
                end
            end
        end
    end
    local function findModule(parent, name)
        if parent then
            local direct = parent:FindFirstChild(name)
            if isModule(direct) then return direct end
            local found
            for _, child in ipairs(parent:GetDescendants()) do
                if child.Name == name and isModule(child) then
                    if found then return nil, "lebih dari satu modul bernama " .. name .. " di " .. parent:GetFullName() end
                    found = child
                end
            end
            if found then return found end
        end
        local found
        for _, object in ipairs(indexed) do
            if object.Name == name then
                if found then return nil, "lebih dari satu modul bernama " .. name .. " dalam daftar client" end
                found = object
            end
        end
        return found
    end
    refreshIndex()
    local moduleDeadline = os.clock() + 15
    local structuralNames = { "ItemDB", "Inventory", "Net", "WorldMenu" }
    local runtimeMatches, exportMatches, triedModules = {}, {}, {}
    local lastGC, runtimeComplete, exportsComplete = -math.huge, false, false
    local function functions(value, names)
        for _, name in ipairs(names) do if type(rawget(value, name)) ~= "function" then return false end end
        return true
    end
    local function isItemDatabase(value)
        local checked, entries, named, metadata, seeds, solids = 0, 0, 0, 0, 0, 0
        for id, item in pairs(value) do
            checked += 1
            if type(id) == "number" and id >= 0 and id % 1 == 0 then
                entries += 1
                if type(item) == "table" and type(rawget(item, "name")) == "string" and rawget(item, "name") ~= "" then
                    named += 1
                    if type(rawget(item, "hits")) == "number" or type(rawget(item, "solid")) == "boolean" or rawget(item, "kind") == "seed" then metadata += 1 end
                    if rawget(item, "kind") == "seed" then seeds += 1 end
                    if rawget(item, "solid") == true then solids += 1 end
                end
            end
            if checked >= 160 or entries >= 64 then break end
        end
        return entries >= 12 and named / entries >= 0.85 and metadata >= 8 and (seeds > 0 or solids >= 4)
    end
    function Session.isMovementMenu(value)
        if type(value) ~= "table" or type(rawget(value, "isDown")) ~= "function" then return false end
        local keys = rawget(value, "KEYS") or rawget(value, "keys")
        if type(keys) == "table" and next(keys) ~= nil then return true end
        return (type(rawget(value, "mount")) == "function" and type(rawget(value, "SKINS")) == "table"
                and type(rawget(value, "DEFAULT_SKIN")) == "number")
            or (rawget(value, "KEYS") == keys and type(keys) == "table")
    end
    local function matches(name, value)
        if type(value) ~= "table" then return false end
        if name == "ItemDB" then return isItemDatabase(value) end
        if name == "Inventory" then
            return rawget(value, "capacity") == nil and functions(value, { "new", "add", "remove", "count", "used", "room", "select" })
        end
        if name == "Net" then
            if not (functions(value, { "call", "on", "worldTag" }) and type(rawget(value, "CALLS")) == "table") then
                return false
            end
            -- Game lama: EVENTS + punch. Game baru: tiap paket (tile, act, ...) punya send sendiri.
            for _, key in ipairs({ "tile", "act", "punch" }) do
                local packet = rawget(value, key)
                if type(packet) == "table" and type(rawget(packet, "send")) == "function" then return true end
            end
            return false
        end
        if name == "WorldMenu" then return Session.isMovementMenu(value) end
        return false
    end
    local function rememberMatch(target, name, value, object)
        local previous = target[name]
        if not previous then
            target[name] = { Value = value, Object = object, Candidates = { { Value = value, Object = object } } }
        elseif not rawequal(previous.Value, value) then
            previous.Ambiguous = true
            for _, candidate in ipairs(previous.Candidates) do if rawequal(candidate.Value, value) then return end end
            if #previous.Candidates < 16 then previous.Candidates[#previous.Candidates + 1] = { Value = value, Object = object }
            else previous.Truncated = true end
        end
    end
    local function definitionEquals(a, b, visited, work, depth)
        if rawequal(a, b) then return true end
        if type(a) ~= "table" or type(b) ~= "table" or depth > 12 then return false end
        local paired = visited[a]
        if paired and paired[b] then return true end
        if not paired then paired = {}; visited[a] = paired end
        paired[b] = true
        for key, value in pairs(a) do
            work[1] += 1
            if work[1] > 200000 or not definitionEquals(value, rawget(b, key), visited, work, depth + 1) then return false end
        end
        for key in pairs(b) do if rawget(a, key) == nil then return false end end
        return true
    end
    local function containsDatabase(a, b, deadline)
        local visited, work, checked = {}, { 0 }, 0
        for id, definition in pairs(b) do
            if type(id) == "number" and id >= 0 and id % 1 == 0 then
                if not definitionEquals(rawget(a, id), definition, visited, work, 0) then return false end
                checked += 1
                if checked % 512 == 0 then
                    if not alive() or os.clock() >= deadline then return false end
                    task.wait()
                end
            end
        end
        return true
    end
    local function resolveDatabase(match, deadline)
        if match.Truncated then return nil end
        -- Pilih hanya jika semua definisi kandidat lain tercakup dan identik.
        -- Salinan tabel dan daftar subset yang koheren tidak dianggap konflik ID.
        for _, candidate in ipairs(match.Candidates) do
            local coherent = true
            for _, other in ipairs(match.Candidates) do
                if not containsDatabase(candidate.Value, other.Value, deadline or moduleDeadline) then coherent = false break end
            end
            if coherent then return candidate end
        end
    end
    local function readUpvalues(fn)
        for _, api in ipairs({ (debug and debug.getupvalues) or false, getupvalues or false }) do
            if type(api) == "function" then
                local ok, values = pcall(api, fn)
                if ok and type(values) == "table" and next(values) then return values end
            end
        end
        for _, api in ipairs({ (debug and debug.getupvalue) or false, getupvalue or false }) do
            if type(api) == "function" then
                local values = {}
                for index = 1, 80 do
                    local ok, first, second = pcall(api, fn, index)
                    if not ok then break end
                    if second ~= nil then values[index] = second else values[index] = first end
                end
                if next(values) then return values end
            end
        end
        return {}
    end
    local function actionFunction(fn)
        if fn == actionFunction then return false end
        for _, api in ipairs({ (debug and debug.getconstants) or false, getconstants or false }) do
            if type(api) == "function" then
                local ok, values = pcall(api, fn)
                if ok and type(values) == "table" then
                    local tile, placed, flips, vending, crack, crackData = false, false, false, false, false, false
                    for _, value in pairs(values) do
                        if value == "crackFree" or value == "TREE_HITS" then crackData = true end
                        if value == "tile" or value == "SetTile" then tile = true
                        elseif value == "placedAt" then placed = true
                        elseif value == "flips" then flips = true
                        elseif value == "newCrack" or value == "HarvestProvider" then crack = true
                        elseif type(value) == "string" and value:lower():find("empty", 1, true) and value:lower():find("vending", 1, true) then vending = true end
                    end
                    if (tile and placed and flips) or (vending and crack) or (crack and crackData) then return true end
                end
            end
        end
        return false
    end
    local bindingAt, boundDatabase = -math.huge, nil
    local databaseFields = { "ItemDB", "itemDB", "Items", "items", "ItemsById", "ById", "byId" }
    local function recordItemDatabase(results, value, object)
        if isItemDatabase(value) then
            rememberMatch(results, "ItemDB", value, object)
            return
        end
        for _, key in ipairs(databaseFields) do
            local nested = rawget(value, key)
            if type(nested) == "table" and isItemDatabase(nested) then
                rememberMatch(results, "ItemDB", nested, object)
            end
        end
    end
    local actionFields = { "World", "world", "currentWorld", "controller", "data", "shared",
        "tileChanged", "atTile", "backpackNow", "getItem", "itemDef" }
    local function inspectAction(results, node, depth, visited)
        if depth > 5 or (visited[node] and visited[node] <= depth) then return end
        visited[node] = depth
        local members = type(node) == "function" and readUpvalues(node) or nil
        if members then
            for _, value in pairs(members) do
                if type(value) == "table" or type(value) == "function" then
                    inspectAction(results, value, depth + 1, visited)
                end
            end
        else
            pcall(recordItemDatabase, results, node)
            for _, key in ipairs(actionFields) do
                local value = rawget(node, key)
                if type(value) == "table" or type(value) == "function" then
                    inspectAction(results, value, depth + 1, visited)
                end
            end
        end
    end
    function Session.itemsFromReferences()
        if Session.ItemDBSource then return true end
        local refs = Session.References
        if not refs then return false end
        local results, visited = {}, {}
        for _, root in pairs({ refs.Punch, refs.SetTile, refs.World }) do
            inspectAction(results, root, 0, visited)
        end
        local found = results.ItemDB
        if not found then return false end
        if found.Ambiguous then
            found = resolveDatabase(found, os.clock() + 1)
            if not found then return false end
        end
        if not alive() then return false end
        Session.ItemDBSource = found.Value
        Session.Modules.ItemDB = "runtime:ItemDB"
        print("[SlowBox] ItemDB dikenali dari referensi game aktif.")
        return true
    end
    local function databaseFromActions()
        if boundDatabase or os.clock() - bindingAt < 2 then return boundDatabase end
        bindingAt = os.clock()
        if type(getconnections) ~= "function" then return nil end
        local queue, seen, results = {}, {}, {}
        local function push(value)
            if (type(value) == "function" or type(value) == "table") and not seen[value] then
                seen[value] = true
                queue[#queue + 1] = value
            end
        end
        for _, entry in ipairs({ { RunService, { "RenderStepped", "Heartbeat", "PreRender", "Stepped" } },
            { UserInputService, { "InputBegan", "InputEnded", "TouchTap" } } }) do
            for _, name in ipairs(entry[2]) do
                local ok, signal = pcall(function() return entry[1][name] end)
                if ok and signal then
                    local got, connections = pcall(getconnections, signal)
                    if got and type(connections) == "table" then
                        for _, connection in pairs(connections) do
                            local read, fn = pcall(Session.connectionFunction, connection)
                            if read then push(fn) end
                        end
                    end
                end
            end
        end
        local index = 1
        while index <= #queue and index <= 900 and alive() and os.clock() < moduleDeadline do
            local value = queue[index]
            index += 1
            if type(value) == "function" then
                if actionFunction(value) then inspectAction(results, value, 0, {}) end
                for _, upvalue in pairs(readUpvalues(value)) do push(upvalue) end
            elseif not isItemDatabase(value) then
                for _, member in pairs(value) do if type(member) == "function" then push(member) end end
            end
            if index % 100 == 0 then task.wait() end
        end
        local found = results.ItemDB
        if found then
            local resolved = not found.Ambiguous and found or resolveDatabase(found)
            if resolved then
                boundDatabase = resolved.Value
            end
        end
        return boundDatabase
    end
    -- Prefilter murah (rawget saja): tanpa ini tiap tabel di heap memanggil 6x pcall(matches) dan
    -- pemindaian getgc di HP tidak selesai dalam batas waktu, sehingga semua modul "tidak ditemukan".
    local quickKeys = {
        ItemDB = function(v) return rawget(v, 2) ~= nil and rawget(v, 4) ~= nil end,
        Inventory = function(v) return type(rawget(v, "new")) == "function" and type(rawget(v, "select")) == "function" end,
        Net = function(v) return type(rawget(v, "CALLS")) == "table" end,
        WorldMenu = function(v) return type(rawget(v, "isDown")) == "function" end,
    }
    local function inspectValue(target, value, object)
        if type(value) ~= "table" then return end
        for _, name in ipairs(structuralNames) do
            local quick = quickKeys[name]
            if not object and quick then
                local okQ, passQ = pcall(quick, value)
                if not (okQ and passQ) then continue end
            end
            if object and name == "ItemDB" then
                pcall(recordItemDatabase, target, value, object)
            else
                local ok, yes = pcall(matches, name, value)
                if ok and yes then rememberMatch(target, name, value, object) end
            end
        end
    end
    local filteredMatches, filteredTried = {}, false
    local function scanFiltered()
        -- Tiap filtergc memindai seluruh heap (0,5-1,5 dtk di HP) dan satu pencarian memanggilnya 5-6x.
        -- Pemulihan otomatis (QuietModules) hanya boleh di sekitar masuk game / masuk world.
        if Session.QuietModules and os.clock() > Session.Heap.window then filteredTried = true return end
        if filteredTried then return end
        filteredTried = true
        if type(filtergc or filter_gc) ~= "function" then return end
        -- Filter native Arceus menghindari menyalin seluruh heap ke tabel Lua.
        -- Hasil tetap divalidasi dan konflik database tetap diperiksa.
        -- Semua panggilan native dijalankan berurutan tanpa yield (satu freeze), baru divalidasi.
        local collected = {}
        for _, name in ipairs(structuralNames) do
            if not alive() or os.clock() >= moduleDeadline then break end
            local ok, values = Session.nativeFilter(name)
            collected[#collected + 1] = { name, ok, values }
        end
        for _, c in ipairs(collected) do
            local name, ok, values = c[1], c[2], c[3]
            if ok and type(values) == "table" then
                for _, value in pairs(values) do
                    local valid, yes = pcall(matches, name, value)
                    if valid and yes then rememberMatch(filteredMatches, name, value) end
                end
            end
            task.wait()
        end
    end
    local function scanRuntime(retry)
        if runtimeComplete and not retry then return end
        if os.clock() - lastGC < 10 or type(getgc) ~= "function" then return end
        lastGC = os.clock()
        local objects, _, readable = Session.runtimeObjects(Session.QuietModules == true)
        if not objects then return end
        runtimeMatches = {}
        runtimeComplete = true
        if not readable then return end
        local visited, actionCandidates = 0, {}
        local budget = { next = os.clock() + 0.004, slice = 0.004 }
        for _, value in pairs(objects) do
            if not alive() or os.clock() >= moduleDeadline then runtimeComplete = false break end
            if type(value) == "table" then
                inspectValue(runtimeMatches, value)
            elseif type(value) == "function" and #actionCandidates < 2000 then
                actionCandidates[#actionCandidates + 1] = value
            end
            visited += 1
            Session.scanStep(budget, visited)
        end
        -- Sebagian executor mengembalikan fungsi saja walaupun getgc(true) diterima.
        if not runtimeMatches.ItemDB and not boundDatabase then
            local results, seenActions = {}, {}
            for index, fn in ipairs(actionCandidates) do
                if not alive() or os.clock() >= moduleDeadline then break end
                if actionFunction(fn) then inspectAction(results, fn, 0, seenActions) end
                Session.scanStep(budget, index)
            end
            local match = results.ItemDB
            local validated = match and (not match.Ambiguous and match or resolveDatabase(match))
            if validated then
                boundDatabase = validated.Value
            end
        end
        lastGC = os.clock()
    end
    local function clientModule(object)
        -- Jangan membaca export module CoreGui/engine atau menjalankan modul yang belum dimuat.
        local parent = object
        for _ = 1, 40 do
            if parent == ReplicatedStorage or parent == PlayerGui then return true end
            if not parent then break end
            parent = parent.Parent
        end
        return false
    end
    local function readExport(object, untilTime)
        local done, ok, value = false, false, nil
        local worker = task.spawn(function()
            ok, value = pcall(require, object)
            done = true
        end)
        while alive() and not done and os.clock() < untilTime do task.wait(0.05) end
        if done then
            return ok, value
        end
        if task.cancel and worker then pcall(task.cancel, worker) end
        return false, "batas waktu membaca export"
    end
    local function scanLoaded()
        exportsComplete = true
        for object in pairs(loaded) do
            if not alive() or os.clock() >= moduleDeadline then exportsComplete = false break end
            if not triedModules[object] and clientModule(object) then
                triedModules[object] = true
                Session.InitStep = "membaca export client " .. object:GetFullName()
                local ok, value = readExport(object, math.min(moduleDeadline, os.clock() + 1))
                if ok then
                    inspectValue(exportMatches, value, object)
                else
                end
                task.wait()
            end
        end
    end
    local function structuralModule(name, retry)
        if not table.find(structuralNames, name) then return nil end
        scanFiltered()
        local filtered = filteredMatches[name]
        if filtered then
            if not filtered.Ambiguous then return filtered.Value end
            if name == "ItemDB" then
                local resolved = resolveDatabase(filtered)
                if resolved then return resolved.Value end
                local bound = databaseFromActions()
                if bound then return bound end
            end
        end
        if name == "ItemDB" then
            local active = databaseFromActions()
            if active then return active end
        end
        scanRuntime(retry)
        local found = runtimeMatches[name]
        if runtimeComplete and found and not found.Ambiguous then return found.Value, found.Object end
        if runtimeComplete and found and name == "ItemDB" then
            local resolved = resolveDatabase(found)
            if resolved then
                return resolved.Value, resolved.Object
            end
        end
        if name == "ItemDB" then
            local value = databaseFromActions()
            if value then return value end
        end
        scanLoaded()
        found = exportMatches[name]
        if exportsComplete and found then
            if found.Ambiguous and name == "ItemDB" then
                local resolved = resolveDatabase(found)
                if resolved then return resolved.Value, resolved.Object end
            end
            if found.Ambiguous then return nil, nil, "beberapa export cocok dengan bentuk " .. name end
            return found.Value, found.Object
        end
        if runtimeMatches[name] and runtimeMatches[name].Ambiguous then return nil, nil, "beberapa tabel runtime cocok dengan bentuk " .. name end
    end
    local function loadModule(parent, name, required)
        Session.InitStep = "mencari modul " .. name
        local object, reason = findModule(parent, name)
        local value, shapedObject
        if not object and not reason then value, shapedObject, reason = structuralModule(name) end
        while not object and not reason and required and alive() and os.clock() < moduleDeadline do
            if value then break end
            -- Satu batas waktu bersama; tidak menunggu folder Shared yang bisa sudah dipindah.
            if parent then parent:WaitForChild(name, math.min(1, moduleDeadline - os.clock()))
            else task.wait(0.25) end
            task.wait(0.1) -- child bernama sama bisa berupa Folder; jangan melakukan busy loop
            refreshIndex()
            object, reason = findModule(parent, name)
            if not object and not reason then value, shapedObject, reason = structuralModule(name, true) end
        end
        if value then
            Session.Modules[name] = shapedObject and shapedObject:GetFullName() or "runtime:" .. name
            print("[SlowBox] " .. name .. " dikenali dari data: " .. Session.Modules[name])
            return true, value, shapedObject
        end
        if object then
            Session.InitStep = "memuat " .. object:GetFullName()
            local ok, result = readExport(object, os.clock() + 4)
            if ok and type(result) == "table"
                and (name ~= "WorldMenu" or type(rawget(result, "isDown")) == "function") then
                Session.Modules[name] = object:GetFullName()
                return true, result, object
            end
            reason = ok and "export modul tidak cocok" or tostring(result)
            local recovered, recoveredObject = structuralModule(name, true)
            if recovered then
                Session.Modules[name] = recoveredObject and recoveredObject:GetFullName() or "runtime:" .. name
                return true, recovered, recoveredObject
            end
        end
        local message = "[SlowBox] Modul " .. name .. ": " .. (reason or (required and "tidak ditemukan setelah pencarian 30 detik" or "tidak ditemukan"))
        if Session.QuietModules then return false, nil end -- pencarian ulang otomatis: tanpa spam peringatan
        if required then
            error(message, 0)
        end
        warn(message .. " (opsional, lanjut memuat menu)")
        return false, nil
    end
    function Session.findModule(name, parent)
        refreshIndex()
        return findModule(parent or Shared, name)
    end
    WorldRemotes = ReplicatedStorage:FindFirstChild("WorldRemotes")
    SetTileRemote = WorldRemotes and WorldRemotes:FindFirstChild("SetTile")
    local _, itemDB, itemModule = loadModule(Shared, "ItemDB", false)
    ItemDB = itemDB
    if itemDB then moduleDeadline = os.clock() + 8 end
    -- Modul yang terpisah folder tetap bisa dicari melalui indeks client.
    Shared = (itemModule and itemModule.Parent) or Shared
    local _, inventory = loadModule(Shared, "Inventory", false)
    InventoryModule = inventory
    NetOk, Net = loadModule(Shared, "Net", false)
    local menuObject
    MenuModOk, MenuModule, menuObject = loadModule(GameGui, "WorldMenu", false)
    if not GameGui and menuObject then GameGui = menuObject.Parent end
    function Session.resolveMovement()
        if Session.MovementScan or Session.ItemScan or not alive() then return nil end
        if os.clock() - (Session.MovementScanAt or -math.huge) < 3 then return nil end
        Session.MovementScanAt, Session.MovementScan = os.clock(), true
        local ok, value = pcall(function()
            GameGui = PlayerGui:FindFirstChild("GameGui") or GameGui
            refreshIndex()
            moduleDeadline = os.clock() + 3
            triedModules, exportMatches = {}, {}
            local object = findModule(GameGui, "WorldMenu")
            if object then
                local read, result = readExport(object, math.min(moduleDeadline, os.clock() + 1))
                if read and type(result) == "table" and type(rawget(result, "isDown")) == "function" then return result end
                triedModules[object] = true
            end
            scanLoaded()
            local match = exportMatches.WorldMenu
            if match and exportsComplete and not match.Ambiguous then return match.Value end
        end)
        Session.MovementScan = false
        if ok then return value end
        warn("[SlowBox] Pencarian kontrol gerak: " .. tostring(value))
    end
    function Session.resolveItems(quick)
        if Session.ItemDBSource then return true end
        if Session.ItemScan or Session.MovementScan then return false end
        Session.ItemScan = true
        lastGC = -math.huge
        bindingAt, boundDatabase = -math.huge, nil
        runtimeComplete, exportsComplete, filteredTried = false, false, false
        runtimeMatches, exportMatches, triedModules, filteredMatches = {}, {}, {}, {}
        local ok, reason = pcall(function()
            local found = Session.itemsFromReferences()
            moduleDeadline = os.clock() + (quick and 4 or 12)
            GameGui = PlayerGui:FindFirstChild("GameGui") or GameGui
            refreshIndex()
            local value, object
            if not found then
                local _
                _, value, object = loadModule(Shared, "ItemDB", not quick)
            end
            Shared = (object and object.Parent) or Shared
            Session.ItemDBSource = value or Session.ItemDBSource
            if not InventoryModule then
                local _, inventory = loadModule(Shared, "Inventory", false)
                InventoryModule = inventory
            end
            if not NetOk then NetOk, Net = loadModule(Shared, "Net", false) end
            if not MenuModOk then MenuModOk, MenuModule = loadModule(GameGui, "WorldMenu", false) end

        end)
        Session.ItemScan = false
        if not ok then warn("[SlowBox] Pencarian ItemDB: " .. tostring(reason)) end
        return Session.ItemDBSource ~= nil
    end
    -- Pencarian ulang modul opsional. Saat execute, pemindaian hanya diberi waktu 5 detik sehingga
    -- sering gagal semua; di sini diberi waktu lebih lama dan dipanggil otomatis di latar belakang.
    function Session.resolveOptional()
        if Session.ItemScan or Session.MovementScan or not alive() then return false end
        Session.ItemScan = true
        lastGC = -math.huge
        runtimeComplete, exportsComplete, filteredTried = false, false, false
        runtimeMatches, exportMatches, triedModules, filteredMatches = {}, {}, {}, {}
        Session.QuietModules = true
        local ok, reason = pcall(function()
            moduleDeadline = os.clock() + 20
            GameGui = PlayerGui:FindFirstChild("GameGui") or GameGui
            refreshIndex()
            if not InventoryModule then
                local _, inventory = loadModule(Shared, "Inventory", false)
                InventoryModule = inventory
            end
            if not NetOk then NetOk, Net = loadModule(Shared, "Net", false) end
            if not MenuModOk then MenuModOk, MenuModule = loadModule(GameGui, "WorldMenu", false) end

        end)
        Session.QuietModules = false
        Session.ItemScan = false
        if not ok then warn("[SlowBox] Pencarian modul ulang: " .. tostring(reason)) end
        return InventoryModule ~= nil and NetOk == true and MenuModOk == true
    end
    function Session.optionalMissing()
        local miss = {}
        if not InventoryModule then miss[#miss + 1] = "Inventory" end
        if not NetOk then miss[#miss + 1] = "Net" end
        if not MenuModOk then miss[#miss + 1] = "WorldMenu" end
        return miss
    end
    Session.InitStep = "modul game siap"
end

-- Metadata item bersifat tetap selama satu sesi. Salin hanya ID yang dipakai;
-- membaca tabel lintas VM untuk setiap tile jauh lebih mahal daripada cache lokal.
do
    local source = ItemDB
    Session.ItemDBSource = source
    ItemDB = setmetatable({}, { __index = function(cache, id)
        local database = Session.ItemDBSource
        local item = database and database[id]
        if type(item) ~= "table" then return item end
        local copy = {}
        for key, value in pairs(item) do copy[key] = value end
        rawset(cache, id, copy)
        return copy
    end })
end

Session.InitStep = "WindUI"
local WindUI = (function()
---------------------------------------------------------------------
-- SYSHUB UI : pengganti WindUI dengan tampilan header + tab atas +
-- accordion + checkbox + status bar. API yang dipakai script sama.
---------------------------------------------------------------------
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local LP = Players.LocalPlayer

local Lib = { ScreenGui = nil, NotificationGui = nil }

-- Ubah teks/link ini sesuai kebutuhan
local CFG = {
    Title = "SLOWBOX",
    Subtitle = "GROWBLOX PROXY",
    Discord = "https://discord.gg/xRA4xwVdw2",
}
Lib.Config = CFG

local C = {
    -- palet gaya Discord (dari cit.lua)
    Main = Color3.fromRGB(32, 34, 37), Sidebar = Color3.fromRGB(47, 49, 54), ChannelBg = Color3.fromRGB(54, 57, 63),
    ChannelHover = Color3.fromRGB(52, 55, 60), ChannelActive = Color3.fromRGB(57, 60, 67),
    ChannelIdle = Color3.fromRGB(114, 118, 125),
    Frame1 = Color3.fromRGB(32, 34, 37), Frame2 = Color3.fromRGB(47, 49, 54),
    FrameEdge = Color3.fromRGB(18, 19, 21),
    Tab = Color3.fromRGB(114, 137, 228), TabHi = Color3.fromRGB(103, 123, 196), TabLine = Color3.fromRGB(88, 104, 176),
    TabOn = Color3.fromRGB(67, 181, 129), TabOnHi = Color3.fromRGB(80, 196, 143), TabOnLine = Color3.fromRGB(45, 130, 92),
    PanelLine = Color3.fromRGB(66, 69, 74), Panel = Color3.fromRGB(41, 43, 47),
    Header = Color3.fromRGB(41, 43, 47), SubHeader = Color3.fromRGB(37, 40, 43), SubBody = Color3.fromRGB(41, 43, 47),
    Body = Color3.fromRGB(47, 49, 54),
    Bar = Color3.fromRGB(41, 43, 47), BarLine = Color3.fromRGB(32, 34, 37),
    Discord = Color3.fromRGB(114, 137, 228), DiscordLine = Color3.fromRGB(88, 104, 176),
    ChipBg = Color3.fromRGB(32, 34, 37), ChipTxt = Color3.fromRGB(220, 221, 222),
    Close = Color3.fromRGB(240, 71, 71), CloseLine = Color3.fromRGB(190, 50, 50),
    CmdBg = Color3.fromRGB(32, 34, 37), CmdLine = Color3.fromRGB(114, 137, 228), CmdTxt = Color3.fromRGB(255, 255, 255),
    DescBg = Color3.fromRGB(41, 43, 47), DescTxt = Color3.fromRGB(220, 221, 222),
    Cream = Color3.fromRGB(255, 255, 255), Muted = Color3.fromRGB(171, 172, 176), White = Color3.fromRGB(255, 255, 255),
    Cyan = Color3.fromRGB(108, 236, 228), Blue = Color3.fromRGB(52, 172, 228), Gold = Color3.fromRGB(252, 236, 76),
    Outline = Color3.fromRGB(18, 19, 21),
    Off = Color3.fromRGB(114, 118, 125), On = Color3.fromRGB(67, 181, 129),
    CheckOn = Color3.fromRGB(67, 181, 129), CheckOnLine = Color3.fromRGB(67, 181, 129), CheckOff = Color3.fromRGB(114, 118, 125),
    Scroll = Color3.fromRGB(18, 19, 21),
    WL_ = Color3.fromRGB(240, 196, 40), DL_ = Color3.fromRGB(110, 170, 255), BGL_ = Color3.fromRGB(60, 220, 230),
}

local F_TITLE = Enum.Font.GothamBold
local F_BOLD = Enum.Font.GothamSemibold
local F_MED = Enum.Font.Gotham

local W, H = 760, 450

local TOPS = { { "PROXY", "📡" } }

---------------------------------------------------------------------
-- Helper pembuat objek
---------------------------------------------------------------------
local function new(class, props, parent)
    local o = Instance.new(class)
    if props then
        for k, v in pairs(props) do o[k] = v end
    end
    if parent then o.Parent = parent end
    return o
end

local function corner(o, r)
    return new("UICorner", { CornerRadius = UDim.new(0, r) }, o)
end

local function stroke(o, color, th, tr)
    return new("UIStroke", {
        Color = color, Thickness = th or 1, Transparency = tr or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, o)
end

local function textStroke(o, color, th, tr)
    return new("UIStroke", {
        Color = color or C.Outline, Thickness = th or 1.5, Transparency = tr or 0.2,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
    }, o)
end

local function pad(o, l, t, r, b)
    return new("UIPadding", {
        PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t or l),
        PaddingRight = UDim.new(0, r or l), PaddingBottom = UDim.new(0, b or t or l),
    }, o)
end

local function vlist(o, gap)
    return new("UIListLayout", {
        Padding = UDim.new(0, gap or 0), SortOrder = Enum.SortOrder.LayoutOrder,
        FillDirection = Enum.FillDirection.Vertical,
    }, o)
end

local function hlist(o, gap)
    return new("UIListLayout", {
        Padding = UDim.new(0, gap or 0), SortOrder = Enum.SortOrder.LayoutOrder,
        FillDirection = Enum.FillDirection.Horizontal,
    }, o)
end

local function mkText(parent, text, size, color, font, order, minH)
    return new("TextLabel", {
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Text = tostring(text or ""), TextSize = size, TextColor3 = color, Font = font,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = minH and Enum.TextYAlignment.Center or Enum.TextYAlignment.Top,
        TextWrapped = true, Size = UDim2.new(1, 0, 0, minH or 0),
        AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order or 0,
    }, parent)
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, err = pcall(fn, ...)
    if not ok then warn("[SlowBox] UI callback error: " .. tostring(err)) end
end

local function parentGui(gui)
    if syn and syn.protect_gui then pcall(syn.protect_gui, gui) end
    local ok = false
    if type(gethui) == "function" then
        ok = pcall(function() gui.Parent = gethui() end)
    end
    if not ok or not gui.Parent then
        ok = pcall(function() gui.Parent = game:GetService("CoreGui") end)
    end
    if not ok or not gui.Parent then gui.Parent = LP:WaitForChild("PlayerGui") end
end

local function newGui(name, order)
    local g = Instance.new("ScreenGui")
    g.Name = name
    g.ResetOnSpawn = false
    g.IgnoreGuiInset = true
    g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    g.DisplayOrder = order or 998
    parentGui(g)
    return g
end

local function copyList(t)
    local out = {}
    if type(t) == "table" then
        for i, v in ipairs(t) do out[i] = v end
    end
    return out
end

local function commaNumber(n)
    n = tonumber(n)
    if not n then return "-" end
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if out:sub(1, 1) == "," then out = out:sub(2) end
    return out
end

---------------------------------------------------------------------
-- Accordion (header "v Judul   [OFF]" + isi)
---------------------------------------------------------------------
local function buildAccordion(parent, title, nested, opened, order)
    local acc = { Open = opened == true, Title = title }
    local frame = new("Frame", {
        BackgroundColor3 = nested and C.SubBody or C.Body, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order or 0,
    }, parent)
    corner(frame, 8)
    vlist(frame, 0)

    local header = new("TextButton", {
        Text = "", AutoButtonColor = false, BorderSizePixel = 0,
        BackgroundColor3 = nested and C.SubHeader or C.Header,
        Size = UDim2.new(1, 0, 0, nested and 28 or 32), LayoutOrder = 1,
    }, frame)
    corner(header, 8)

    local titleLabel = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_BOLD, TextSize = nested and 14 or 15,
        TextColor3 = C.White, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -90, 1, 0),
        TextTruncate = Enum.TextTruncate.AtEnd, Text = "",
    }, header)

    local tag = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_BOLD, TextSize = 14, Text = "",
        TextColor3 = C.Off, TextXAlignment = Enum.TextXAlignment.Right,
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.fromOffset(70, nested and 28 or 32),
    }, header)

    local body = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Visible = acc.Open,
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2,
    }, frame)
    pad(body, 10, 8, 10, 10)
    vlist(body, 8)

    local function paintTitle()
        titleLabel.Text = (acc.Open and "v  " or ">  ") .. tostring(acc.Title or "")
    end
    paintTitle()

    function acc.SetOpen(open)
        acc.Open = open and true or false
        body.Visible = acc.Open
        paintTitle()
        if acc.OnToggle then acc.OnToggle(acc.Open) end
    end
    function acc.SetTitle(t)
        acc.Title = t
        paintTitle()
    end
    function acc.SetTag(text, color)
        tag.Text = text or ""
        tag.TextColor3 = color or C.Off
    end
    header.MouseButton1Click:Connect(function() acc.SetOpen(not acc.Open) end)

    acc.Frame, acc.Header, acc.Body = frame, header, body
    return acc
end

---------------------------------------------------------------------
-- Group: isi elemen (dipakai Tab dan Section)
---------------------------------------------------------------------
local Group = {}
Group.__index = Group

function Group:_next()
    self._n = (self._n or 0) + 1
    return self._n
end

function Group:_row()
    local row = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        LayoutOrder = self:_next(),
    }, self.Body)
    vlist(row, 4)
    return row
end

local function updateTag(tab)
    if not tab or not tab._acc then return end
    if #tab._toggles == 0 then
        tab._acc.SetTag("", C.Off)
        return
    end
    for _, t in ipairs(tab._toggles) do
        if t.Value then
            tab._acc.SetTag("[ON]", C.On)
            return
        end
    end
    tab._acc.SetTag("[OFF]", C.Off)
end

-- ===== Toggle (checkbox) =====
function Group:Toggle(cfg)
    cfg = cfg or {}
    local el = { Type = "Toggle", Value = (cfg.Value == true) or (cfg.Default == true), Locked = false }
    local callback = cfg.Callback
    local owner = self.Tab
    local row = self:_row()
    local btn = new("TextButton", {
        Text = "", AutoButtonColor = false, BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    }, row)
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 10),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, btn)

    local holder = new("Frame", {
        Size = UDim2.fromOffset(42, 28), BackgroundTransparency = 1, BorderSizePixel = 0, LayoutOrder = 1,
    }, btn)
    local box = new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(40, 22), BackgroundColor3 = C.CheckOff, BorderSizePixel = 0,
    }, holder)
    corner(box, 11)
    local boxStroke = { Color = C.PanelLine } -- (tidak dipakai: gaya saklar)
    local knob = new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0), Size = UDim2.fromOffset(16, 16),
        BackgroundColor3 = C.White, BorderSizePixel = 0,
    }, box)
    corner(knob, 8)

    local tf = new("Frame", {
        BackgroundTransparency = 1, Size = UDim2.new(1, -52, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2,
    }, btn)
    vlist(tf, 2)
    el._title = mkText(tf, cfg.Title, 16, C.Cream, F_BOLD, 1, 28)
    el._title.TextStrokeColor3 = C.Outline
    el._title.TextStrokeTransparency = 1
    el._desc = mkText(tf, cfg.Desc, 12, C.Muted, F_MED, 2)
    el._desc.Visible = el._desc.Text ~= ""

    local function paint()
        box.BackgroundColor3 = el.Value and C.CheckOn or C.CheckOff
        knob.Position = el.Value and UDim2.new(1, -19, 0.5, 0) or UDim2.new(0, 3, 0.5, 0)
        btn.BackgroundTransparency = 1
        el._title.TextTransparency = el.Locked and 0.5 or 0
    end
    paint()

    function el:Set(v, fire)
        self.Value = v and true or false
        paint()
        updateTag(owner)
        if fire ~= false then safeCall(callback, self.Value) end
    end
    function el:SetDesc(t)
        t = tostring(t or "")
        if self._desc.Text ~= t then self._desc.Text = t end
        self._desc.Visible = t ~= ""
    end
    function el:SetTitle(t)
        t = tostring(t or "")
        if self._title.Text ~= t then self._title.Text = t end
    end
    function el:Lock() self.Locked = true paint() end
    function el:Unlock() self.Locked = false paint() end
    function el:Destroy()
        if owner then
            for i, t in ipairs(owner._toggles) do
                if t == self then table.remove(owner._toggles, i) break end
            end
            updateTag(owner)
        end
        row:Destroy()
    end
    el.Frame = row

    btn.MouseButton1Click:Connect(function()
        if el.Locked then return end
        el:Set(not el.Value)
    end)

    if owner then
        owner._toggles[#owner._toggles + 1] = el
        updateTag(owner)
    end
    return el
end

-- ===== Button (pil biru muda) =====
function Group:Button(cfg)
    cfg = cfg or {}
    local el = { Type = "Button", Locked = false }
    local callback = cfg.Callback
    local row = self:_row()
    local btn = new("TextButton", {
        Text = tostring(cfg.Title or ""), Font = F_TITLE, TextSize = 15, TextColor3 = C.White,
        BackgroundColor3 = C.Tab, AutoButtonColor = false, BorderSizePixel = 0,
        Size = UDim2.new(0, 0, 0, 32), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 1, TextWrapped = false,
        TextStrokeColor3 = C.Outline, TextStrokeTransparency = 1,
    }, row)
    corner(btn, 6)
    stroke(btn, C.TabLine, 1.5)
    pad(btn, 14, 0, 14, 0)
    el._desc = mkText(row, cfg.Desc, 12, C.Muted, F_MED, 2)
    el._desc.Visible = el._desc.Text ~= ""

    local baseColor, hoverColor = C.Tab, C.TabHi
    btn.MouseEnter:Connect(function() btn.BackgroundColor3 = hoverColor end)
    btn.MouseLeave:Connect(function() btn.BackgroundColor3 = baseColor end)
    btn.MouseButton1Click:Connect(function()
        if el.Locked then return end
        safeCall(callback)
    end)

    -- warna tombol (nil = warna biasa); hover ikut warna ini
    function el:SetColor(color)
        baseColor = color or C.Tab
        hoverColor = color and color:Lerp(Color3.new(1, 1, 1), 0.15) or C.TabHi
        btn.BackgroundColor3 = baseColor
    end
    if cfg.Color then el:SetColor(cfg.Color) end

    function el:SetTitle(t) btn.Text = tostring(t or "") end
    function el:SetDesc(t)
        t = tostring(t or "")
        el._desc.Text = t
        el._desc.Visible = t ~= ""
    end
    function el:Lock() self.Locked = true btn.TextTransparency = 0.5 end
    function el:Unlock() self.Locked = false btn.TextTransparency = 0 end
    function el:Destroy() row:Destroy() end
    el.Frame = row
    return el
end

-- ===== Paragraph (judul + teks status) =====
function Group:Paragraph(cfg)
    cfg = cfg or {}
    local el = { Type = "Paragraph" }
    local row = self:_row()
    el._title = mkText(row, cfg.Title, 14, C.White, F_BOLD, 1)
    el._title.Visible = el._title.Text ~= ""
    el._desc = mkText(row, cfg.Desc, 13, C.Cream, F_MED, 2)
    el._desc.Visible = el._desc.Text ~= ""

    function el:SetDesc(t)
        t = tostring(t or "")
        if self._desc.Text ~= t then self._desc.Text = t end
        self._desc.Visible = t ~= ""
    end
    function el:SetTitle(t)
        t = tostring(t or "")
        if self._title.Text ~= t then self._title.Text = t end
        self._title.Visible = t ~= ""
    end
    function el:Destroy() row:Destroy() end
    el.Frame = row
    return el
end

-- ===== Dropdown (field emas + daftar di bawahnya) =====
function Group:Dropdown(cfg)
    cfg = cfg or {}
    local el = { Type = "Dropdown", Multi = cfg.Multi == true, Values = copyList(cfg.Values), Open = false }
    el.AllowNone = cfg.AllowNone == true
    local callback = cfg.Callback
    local picked = {} -- daftar terpilih (berurutan)
    local row = self:_row()
    mkText(row, cfg.Title, 15, C.Cream, F_BOLD, 1)
    el._desc = mkText(row, cfg.Desc, 12, C.Muted, F_MED, 2)
    el._desc.Visible = el._desc.Text ~= ""
    el._title = row:FindFirstChildWhichIsA("TextLabel")

    local field = new("TextButton", {
        Text = "", AutoButtonColor = false, BorderSizePixel = 0, BackgroundColor3 = C.CmdBg,
        Size = UDim2.new(1, 0, 0, 32), LayoutOrder = 3,
    }, row)
    corner(field, 6)
    stroke(field, C.CmdLine, 1.5)
    local fieldText = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_BOLD, TextSize = 13, TextColor3 = C.CmdTxt,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -34, 1, 0), Text = "",
    }, field)
    local arrow = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_BOLD, TextSize = 12, TextColor3 = C.CmdTxt, Text = "v",
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 0), Size = UDim2.fromOffset(16, 32),
    }, field)

    local listFrame = new("ScrollingFrame", {
        BackgroundColor3 = C.CmdBg, BorderSizePixel = 0, Visible = false, LayoutOrder = 4,
        Size = UDim2.new(1, 0, 0, 0), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 4, ScrollBarImageColor3 = C.Scroll, ScrollingDirection = Enum.ScrollingDirection.Y,
    }, row)
    corner(listFrame, 6)
    stroke(listFrame, C.CmdLine, 1)
    pad(listFrame, 4, 4, 4, 4)
    vlist(listFrame, 2)

    local function isPicked(v)
        for _, p in ipairs(picked) do if p == v then return true end end
        return false
    end
    local function hasValue(v)
        for _, x in ipairs(el.Values) do if x == v then return true end end
        return false
    end
    local function currentValue()
        if el.Multi then return copyList(picked) end
        return picked[1]
    end
    local function paintField()
        local text
        if #picked == 0 then
            text = "(pilih...)"
        elseif el.Multi and #picked > 2 then
            text = tostring(#picked) .. " dipilih"
        else
            text = table.concat(picked, ", ")
        end
        fieldText.Text = text
        arrow.Text = el.Open and "^" or "v"
    end
    local function fire()
        safeCall(callback, currentValue())
    end

    local rebuild
    local function setOpen(open)
        el.Open = open and true or false
        listFrame.Visible = el.Open
        paintField()
    end

    rebuild = function()
        for _, ch in ipairs(listFrame:GetChildren()) do
            if ch:IsA("TextButton") then ch:Destroy() end
        end
        local count = #el.Values
        for i, v in ipairs(el.Values) do
            local on = isPicked(v)
            local opt = new("TextButton", {
                Text = "", AutoButtonColor = false, BorderSizePixel = 0, LayoutOrder = i,
                BackgroundColor3 = on and C.TabOn or C.CmdBg, BackgroundTransparency = on and 0.35 or 1,
                Size = UDim2.new(1, 0, 0, 28),
            }, listFrame)
            corner(opt, 5)
            new("TextLabel", {
                BackgroundTransparency = 1, Font = F_MED, TextSize = 13, Text = tostring(v),
                TextColor3 = on and C.White or C.Cream, TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 1, 0),
            }, opt)
            opt.MouseButton1Click:Connect(function()
                if el.Multi then
                    if isPicked(v) then
                        if #picked <= 1 and not el.AllowNone then return end
                        for j, p in ipairs(picked) do
                            if p == v then table.remove(picked, j) break end
                        end
                    else
                        picked[#picked + 1] = v
                    end
                    rebuild()
                    paintField()
                    fire()
                else
                    picked = { v }
                    rebuild()
                    setOpen(false)
                    fire()
                end
            end)
        end
        listFrame.Size = UDim2.new(1, 0, 0, math.min(count * 30 + 8, 176))
    end

    local function setPicked(v)
        picked = {}
        if type(v) == "table" then
            for _, x in ipairs(v) do
                if hasValue(x) and not isPicked(x) then picked[#picked + 1] = x end
                if not el.Multi and #picked >= 1 then break end
            end
        elseif v ~= nil and hasValue(v) then
            picked = { v }
        end
    end

    function el:Select(v)
        setPicked(v)
        rebuild()
        paintField()
        fire()
    end
    function el:Refresh(values)
        el.Values = copyList(values)
        local keep = {}
        for _, p in ipairs(picked) do
            if hasValue(p) then keep[#keep + 1] = p end
        end
        picked = keep
        rebuild()
        paintField()
    end
    function el:SetDesc(t)
        t = tostring(t or "")
        el._desc.Text = t
        el._desc.Visible = t ~= ""
    end
    function el:SetTitle(t)
        if el._title then el._title.Text = tostring(t or "") end
    end
    function el:Destroy() row:Destroy() end
    function el:Lock() end
    function el:Unlock() end
    el.Frame = row

    field.MouseButton1Click:Connect(function() setOpen(not el.Open) end)

    setPicked(cfg.Value)
    el.Value = nil
    rebuild()
    paintField()
    setmetatable(el, { __index = function(t, k)
        if k == "Value" then return currentValue() end
        return nil
    end })
    return el
end

-- ===== Input (kotak teks) =====
function Group:Input(cfg)
    cfg = cfg or {}
    local el = { Type = "Input", Value = tostring(cfg.Value or "") }
    local callback = cfg.Callback
    local row = self:_row()
    mkText(row, cfg.Title, 15, C.Cream, F_BOLD, 1)
    el._desc = mkText(row, cfg.Desc, 12, C.Muted, F_MED, 2)
    el._desc.Visible = el._desc.Text ~= ""
    el._title = row:FindFirstChildWhichIsA("TextLabel")

    local box = new("TextBox", {
        Text = el.Value, PlaceholderText = tostring(cfg.Placeholder or ""), ClearTextOnFocus = false,
        Font = F_BOLD, TextSize = 14, TextColor3 = C.Cream, PlaceholderColor3 = Color3.fromRGB(120, 150, 160),
        BackgroundColor3 = C.CmdBg, BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, 0, 0, 32), LayoutOrder = 3,
    }, row)
    corner(box, 6)
    stroke(box, C.PanelLine, 1.5)
    pad(box, 10, 0, 10, 0)

    local committed = el.Value
    box.FocusLost:Connect(function(enter)
        local text = box.Text
        if enter or text ~= committed then
            committed = text
            el.Value = text
            safeCall(callback, text)
        end
    end)

    function el:Set(v, fire)
        v = tostring(v == nil and "" or v)
        box.Text = v
        committed = v
        self.Value = v
        if fire ~= false then safeCall(callback, v) end
    end
    function el:SetDesc(t)
        t = tostring(t or "")
        el._desc.Text = t
        el._desc.Visible = t ~= ""
    end
    function el:SetTitle(t)
        if el._title then el._title.Text = tostring(t or "") end
    end
    function el:Destroy() row:Destroy() end
    function el:Lock() end
    function el:Unlock() end
    el.Frame = row
    return el
end

-- ===== Slider =====
function Group:Slider(cfg)
    cfg = cfg or {}
    local v = type(cfg.Value) == "table" and cfg.Value or {}
    local min, max = v.Min or 0, v.Max or 100
    local step = cfg.Step or 1
    local el = { Type = "Slider", Value = v.Default or min }
    local callback = cfg.Callback
    local win = self.Window
    local row = self:_row()

    local top = new("Frame", {
        BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 1,
    }, row)
    local title = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_BOLD, TextSize = 15, TextColor3 = C.Cream, Text = tostring(cfg.Title or ""),
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.new(1, -60, 1, 0),
    }, top)
    local valueLabel = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_BOLD, TextSize = 15, TextColor3 = C.Cyan, Text = "",
        TextXAlignment = Enum.TextXAlignment.Right, AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0), Size = UDim2.fromOffset(56, 22),
    }, top)
    el._desc = mkText(row, cfg.Desc, 12, C.Muted, F_MED, 2)
    el._desc.Visible = el._desc.Text ~= ""

    local hit = new("TextButton", {
        Text = "", AutoButtonColor = false, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = 3,
    }, row)
    local track = new("Frame", {
        AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(1, 0, 0, 10),
        BackgroundColor3 = C.CmdBg, BorderSizePixel = 0,
    }, hit)
    corner(track, 5)
    stroke(track, C.PanelLine, 1)
    local fill = new("Frame", {
        Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = C.TabOn, BorderSizePixel = 0,
    }, track)
    corner(fill, 5)
    local knob = new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(18, 18),
        BackgroundColor3 = C.White, BorderSizePixel = 0,
    }, track)
    corner(knob, 9)
    stroke(knob, C.TabOnLine, 2)

    local function paint()
        local a = (max > min) and math.clamp((el.Value - min) / (max - min), 0, 1) or 0
        fill.Size = UDim2.new(a, 0, 1, 0)
        knob.Position = UDim2.new(a, 0, 0.5, 0)
        valueLabel.Text = tostring(el.Value)
    end
    local function setValue(x, fire)
        x = math.clamp(x, min, max)
        if step and step > 0 then x = min + math.floor((x - min) / step + 0.5) * step end
        x = math.clamp(x, min, max)
        local changed = x ~= el.Value
        el.Value = x
        paint()
        if changed and fire ~= false then safeCall(callback, x) end
    end
    paint()

    local dragging = false
    local function fromPointer(px)
        local w = track.AbsoluteSize.X
        if w <= 0 then return end
        local a = math.clamp((px - track.AbsolutePosition.X) / w, 0, 1)
        setValue(min + a * (max - min))
    end
    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            if win and win._setScroll then win._setScroll(false) end
            fromPointer(input.Position.X)
        end
    end)
    local c1 = UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            fromPointer(input.Position.X)
        end
    end)
    local c2 = UserInputService.InputEnded:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
            if win and win._setScroll then win._setScroll(true) end
        end
    end)
    if win and win._conns then
        win._conns[#win._conns + 1] = c1
        win._conns[#win._conns + 1] = c2
    end

    function el:Set(x, fire) setValue(tonumber(x) or min, fire) end
    function el:SetDesc(t)
        t = tostring(t or "")
        el._desc.Text = t
        el._desc.Visible = t ~= ""
    end
    function el:SetTitle(t) title.Text = tostring(t or "") end
    function el:Destroy() row:Destroy() end
    function el:Lock() end
    function el:Unlock() end
    el.Frame = row
    return el
end

function Group:Divider()
    local row = self:_row()
    new("Frame", { Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = C.PanelLine, BackgroundTransparency = 0.6, BorderSizePixel = 0 }, row)
    return { Frame = row, Destroy = function() row:Destroy() end }
end

function Group:Space()
    local row = self:_row()
    new("Frame", { Size = UDim2.new(1, 0, 0, 6), BackgroundTransparency = 1, BorderSizePixel = 0 }, row)
    return { Frame = row, Destroy = function() row:Destroy() end }
end

-- ===== Command row (kotak emas + deskripsi) seperti tab PROXY =====
function Group:Command(cfg)
    cfg = cfg or {}
    local row = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = self:_next(),
    }, self.Body)
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8),
        SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Center,
    }, row)
    local cmd = new("TextLabel", {
        BackgroundColor3 = C.CmdBg, BorderSizePixel = 0, Font = F_BOLD, TextSize = 14, TextColor3 = C.CmdTxt,
        Text = tostring(cfg.Cmd or cfg.Title or ""), TextWrapped = true, Size = UDim2.new(0, 150, 0, 38), LayoutOrder = 1,
    }, row)
    corner(cmd, 6)
    stroke(cmd, C.CmdLine, 1.5)
    local desc = new("TextLabel", {
        BackgroundColor3 = C.DescBg, BackgroundTransparency = 0.25, BorderSizePixel = 0, Font = F_MED, TextSize = 13,
        TextColor3 = C.DescTxt, Text = tostring(cfg.Desc or ""), TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -158, 0, 38), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2,
    }, row)
    corner(desc, 6)
    pad(desc, 10, 6, 10, 6)
    return { Frame = row, Destroy = function() row:Destroy() end }
end

-- ===== Section (accordion bersarang di dalam tab) =====
function Group:Section(cfg)
    cfg = cfg or {}
    local acc = buildAccordion(self.Body, cfg.Title or "", true, cfg.Opened == true, self:_next())
    local sec = setmetatable({ Window = self.Window, Tab = self.Tab, Body = acc.Body, _acc = acc, Title = cfg.Title }, Group)
    function sec:Destroy() acc.Frame:Destroy() end
    return sec
end

---------------------------------------------------------------------
-- Toast notifikasi & popup
---------------------------------------------------------------------
local toastGui, toastHolder
local function ensureToasts()
    if toastGui and toastGui.Parent then return end
    toastGui = newGui("SlowBoxToasts", 1001)
    Lib.NotificationGui = toastGui
    toastHolder = new("Frame", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(290, 0),
        AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
    }, toastGui)
    new("UIListLayout", {
        Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
    }, toastHolder)
end

local toastSeq = 0
function Lib:Notify(cfg)
    cfg = cfg or {}
    ensureToasts()
    toastSeq = toastSeq + 1
    local toast = new("Frame", {
        BackgroundColor3 = C.Panel, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = toastSeq,
    }, toastHolder)
    corner(toast, 8)
    stroke(toast, C.PanelLine, 2)
    pad(toast, 10, 8, 10, 8)
    vlist(toast, 2)
    mkText(toast, cfg.Title, 14, C.White, F_BOLD, 1)
    local content = mkText(toast, cfg.Content, 12, C.Cream, F_MED, 2)
    content.Visible = content.Text ~= ""
    local kids = {}
    for _, ch in ipairs(toastHolder:GetChildren()) do
        if ch:IsA("Frame") then kids[#kids + 1] = ch end
    end
    if #kids > 5 then
        table.sort(kids, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
        kids[1]:Destroy()
    end
    task.delay(tonumber(cfg.Duration) or 3, function()
        if toast and toast.Parent then toast:Destroy() end
    end)
end

function Lib:Popup(cfg)
    cfg = cfg or {}
    local gui = newGui("SlowBoxPopup", 1002)
    local dim = new("TextButton", {
        Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45,
        BorderSizePixel = 0, Size = UDim2.fromScale(1, 1),
    }, gui)
    local panel = new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(340, 0),
        AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = C.Frame2, BorderSizePixel = 0,
    }, dim)
    corner(panel, 12)
    stroke(panel, C.PanelLine, 2)
    pad(panel, 16, 14, 16, 16)
    vlist(panel, 10)
    local t = mkText(panel, cfg.Title, 22, C.White, F_TITLE, 1)
    t.TextStrokeColor3 = C.Outline
    t.TextStrokeTransparency = 0.4
    local body = mkText(panel, cfg.Content, 14, C.Cream, F_MED, 2)
    body.Visible = body.Text ~= ""
    local btnRow = new("Frame", {
        BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 3,
    }, panel)
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder,
    }, btnRow)
    for i, b in ipairs(cfg.Buttons or {}) do
        local primary = b.Variant == "Primary"
        local btn = new("TextButton", {
            Text = tostring(b.Title or ""), Font = F_TITLE, TextSize = 16, TextColor3 = C.White, AutoButtonColor = false,
            BackgroundColor3 = primary and C.TabOn or C.Tab, BorderSizePixel = 0, LayoutOrder = i,
            Size = UDim2.new(0, 0, 0, 34), AutomaticSize = Enum.AutomaticSize.X,
            TextStrokeColor3 = C.Outline, TextStrokeTransparency = 1,
        }, btnRow)
        corner(btn, 6)
        stroke(btn, primary and C.TabOnLine or C.TabLine, 1.5)
        pad(btn, 16, 0, 16, 0)
        btn.MouseButton1Click:Connect(function()
            safeCall(b.Callback)
            if gui.Parent then gui:Destroy() end
        end)
    end
    return gui
end

---------------------------------------------------------------------
-- Window
---------------------------------------------------------------------
function Lib:CreateWindow(cfg)
    cfg = cfg or {}
    local Window = { Closed = false, Tops = {}, TabList = {}, ActiveTop = "PROXY", _conns = {} }
    local conns = Window._conns

    local gui = newGui("SlowBoxMenu", 998)
    Lib.ScreenGui = nil -- menu sendiri tidak ditandai sebagai ScreenGui WindUI
    Window.Gui = gui

    local RAIL_W, SIDE_W, HEAD_H, BAR_H = 68, 186, 46, 52

    local root = new("Frame", {
        Name = "Root", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(W, H), BackgroundColor3 = C.ChannelBg, BorderSizePixel = 0, ClipsDescendants = true,
    }, gui)
    corner(root, 8)
    local uiScale = new("UIScale", { Scale = 1 }, root)
    Window.UIElements = { Main = root }
    Window.Root = root

    -- ===== Rail kiri (kategori seperti "server" Discord) =====
    local rail = new("Frame", {
        Name = "Rail", BackgroundColor3 = C.Main, BorderSizePixel = 0, Size = UDim2.new(0, RAIL_W, 1, -BAR_H),
    }, root)
    local logo = new("Frame", {
        Position = UDim2.fromOffset(12, 8), Size = UDim2.fromOffset(44, 44), BorderSizePixel = 0, BackgroundColor3 = C.Tab,
    }, rail)
    corner(logo, 14)
    local iconStr = type(cfg.Icon) == "string" and cfg.Icon or ""
    if iconStr:find("rbxasset", 1, true) or iconStr:find("^https?://") then
        new("ImageLabel", {
            BackgroundTransparency = 1, Image = iconStr, Position = UDim2.fromOffset(5, 5), Size = UDim2.new(1, -10, 1, -10),
            ScaleType = Enum.ScaleType.Fit,
        }, logo)
    else
        new("TextLabel", {
            BackgroundTransparency = 1, Font = F_TITLE, Text = "S", TextSize = 24, TextColor3 = C.White, Size = UDim2.fromScale(1, 1),
        }, logo)
    end
    local railList = new("ScrollingFrame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, 62), Size = UDim2.new(1, 0, 1, -62),
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 0,
        ScrollingDirection = Enum.ScrollingDirection.Y,
    }, rail)
    pad(railList, 0, 2, 0, 8)
    vlist(railList, 4)

    -- ===== Sidebar (daftar channel = tab) =====
    local side = new("Frame", {
        Name = "Sidebar", BackgroundColor3 = C.Sidebar, BorderSizePixel = 0,
        Position = UDim2.fromOffset(RAIL_W, 0), Size = UDim2.new(0, SIDE_W, 1, -BAR_H),
    }, root)
    local sideHead = new("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, HEAD_H) }, side)
    local title = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_TITLE, Text = CFG.Title, TextSize = 17, TextColor3 = C.White,
        TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(14, 6), Size = UDim2.new(1, -20, 0, 20),
    }, sideHead)
    new("TextLabel", {
        BackgroundTransparency = 1, Font = F_MED, Text = CFG.Subtitle, TextSize = 11, TextColor3 = C.Muted,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(14, 26), Size = UDim2.new(1, -20, 0, 14),
    }, sideHead)
    new("Frame", { BackgroundColor3 = C.Main, BorderSizePixel = 0, Position = UDim2.new(0, 0, 1, -1), Size = UDim2.new(1, 0, 0, 1) }, sideHead)
    local sideBody = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, HEAD_H), Size = UDim2.new(1, 0, 1, -HEAD_H),
    }, side)

    -- ===== Konten =====
    local content = new("Frame", {
        Name = "Content", BackgroundColor3 = C.ChannelBg, BorderSizePixel = 0,
        Position = UDim2.fromOffset(RAIL_W + SIDE_W, 0), Size = UDim2.new(1, -(RAIL_W + SIDE_W), 1, -BAR_H),
    }, root)
    local topBar = new("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, HEAD_H) }, content)
    local tabTitle = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_TITLE, Text = "", TextSize = 16, TextColor3 = C.White,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(14, 0), Size = UDim2.new(1, -250, 1, 0),
    }, topBar)
    new("Frame", { BackgroundColor3 = C.Main, BorderSizePixel = 0, Position = UDim2.new(0, 0, 1, -1), Size = UDim2.new(1, 0, 0, 1) }, topBar)
    local pages = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.fromOffset(0, HEAD_H), Size = UDim2.new(1, 0, 1, -HEAD_H),
    }, content)

    local function barButton(text, w, bg, onClick)
        local b = new("TextButton", {
            Text = text, Font = F_TITLE, TextSize = 13, TextColor3 = C.White, AutoButtonColor = false,
            BackgroundColor3 = bg, BorderSizePixel = 0, Size = UDim2.fromOffset(w, 28), AnchorPoint = Vector2.new(1, 0.5),
        }, topBar)
        corner(b, 6)
        b.MouseButton1Click:Connect(onClick)
        return b
    end
    local closeBtn = barButton("X", 30, C.Close, function() Window:Close() end)
    closeBtn.Position = UDim2.new(1, -10, 0.5, 0)
    local chip = barButton("Auto (100%)", 96, C.ChipBg, function() end)
    chip.Position = UDim2.new(1, -46, 0.5, 0)
    chip.TextColor3 = C.ChipTxt
    chip.Font = F_BOLD
    chip.TextSize = 12
    local function copyLink(name, url)
        if url == nil or url == "" then
            Lib:Notify({ Title = name, Content = "Link belum diatur (lihat CFG di bagian atas pustaka UI)", Duration = 3 })
            return
        end
        if type(setclipboard) == "function" and pcall(setclipboard, url) then
            Lib:Notify({ Title = name, Content = "Link disalin: " .. url, Duration = 3 })
        else
            Lib:Notify({ Title = name, Content = url, Duration = 6 })
        end
    end
    local discordBtn = barButton("Discord", 70, C.Discord, function() copyLink("Discord", CFG.Discord) end)
    discordBtn.Position = UDim2.new(1, -148, 0.5, 0)

    -- ===== Skala (Auto / 70 / 85 / 100 / 115 / 130) =====
    local SCALES = { "auto", 0.7, 0.85, 1, 1.15, 1.3 }
    local scaleIdx = 1
    local function applyScale()
        local vp = gui.AbsoluteSize
        local auto = 1
        if vp.X > 0 and vp.Y > 0 then
            auto = math.clamp(math.min((vp.X - 16) / W, (vp.Y - 16) / H, 1), 0.45, 1)
        end
        local s = SCALES[scaleIdx]
        local value = (s == "auto") and auto or s
        uiScale.Scale = value
        local pct = math.floor(value * 100 + 0.5)
        chip.Text = (s == "auto") and ("Auto (" .. pct .. "%)") or (pct .. "%")
    end
    chip.MouseButton1Click:Connect(function()
        scaleIdx = scaleIdx % #SCALES + 1
        applyScale()
    end)
    conns[#conns + 1] = gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyScale)
    task.defer(applyScale)
    function Window:SetScale(v)
        for i, s in ipairs(SCALES) do
            if s == v then scaleIdx = i end
        end
        applyScale()
    end

    -- ===== Geser jendela lewat header =====
    local dragging, dragStart, startPos
    local function bindDrag(handle)
        handle.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging, dragStart, startPos = true, input.Position, root.Position
            end
        end)
    end
    bindDrag(topBar)
    bindDrag(sideHead)
    conns[#conns + 1] = UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local vp = gui.AbsoluteSize
        if vp.X <= 0 or vp.Y <= 0 then return end
        local d = input.Position - dragStart
        root.Position = UDim2.fromScale(
            math.clamp(startPos.X.Scale + d.X / vp.X, 0.05, 0.95),
            math.clamp(startPos.Y.Scale + d.Y / vp.Y, 0.05, 0.95))
    end)
    conns[#conns + 1] = UserInputService.InputEnded:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            dragging = false
        end
    end)

    -- ===== Pemilihan kategori & tab =====
    local function refreshSelected()
        local shown = root.Visible and not Window.Closed
        local cur
        for _, tab in ipairs(Window.TabList) do
            tab.Selected = (shown and Window.ActiveTop == tab.Top and tab.Open) and true or false
            if tab.Selected and not cur then cur = tab end
        end
        Window.CurrentTab = cur
    end
    Window._refresh = refreshSelected

    local function paintTop(top, on)
        top.Btn.BackgroundColor3 = on and C.Tab or C.ChannelBg
        top.BtnCorner.CornerRadius = UDim.new(0, on and 14 or 22)
        top.Pill.Size = UDim2.fromOffset(4, on and 28 or 0)
        top.Label.TextColor3 = on and C.White or C.Muted
    end

    local function paintChannel(tab, on)
        tab.Chip.BackgroundColor3 = on and C.ChannelActive or C.Sidebar
        tab.ChipTitle.TextColor3 = on and C.White or C.ChannelIdle
        tab.ChipHash.TextColor3 = on and C.White or C.ChannelIdle
    end

    local function showTitle()
        local top = Window.Tops[Window.ActiveTop]
        local cur = top and top.Current
        tabTitle.Text = cur and ("#  " .. tostring(cur.Title or "")) or ""
    end

    local function selectTab(tab, byUser)
        local top = Window.Tops[tab.Top]
        if not top then return end
        if byUser then top.Picked = true end
        if top.Current and top.Current ~= tab then
            top.Current.Page.Visible = false
            top.Current.Open = false
            paintChannel(top.Current, false)
        end
        top.Current = tab
        tab.Open = true
        tab.Page.Visible = (Window.ActiveTop == tab.Top)
        paintChannel(tab, true)
        showTitle()
        refreshSelected()
    end

    local function selectTop(key)
        Window.ActiveTop = key
        for k, top in pairs(Window.Tops) do
            local on = (k == key)
            top.List.Visible = on
            paintTop(top, on)
            if top.Current then top.Current.Page.Visible = on end
        end
        showTitle()
        refreshSelected()
    end

    for i, def in ipairs(TOPS) do
        local key = def[1]
        local holder = new("Frame", {
            BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 60), LayoutOrder = i,
        }, railList)
        local pill = new("Frame", {
            BackgroundColor3 = C.White, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.fromOffset(0, 23), Size = UDim2.fromOffset(4, 0),
        }, holder)
        corner(pill, 2)
        local btn = new("TextButton", {
            Name = key, Text = def[2], Font = F_BOLD, TextSize = 20, TextColor3 = C.White, AutoButtonColor = false,
            BackgroundColor3 = C.ChannelBg, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0),
            Position = UDim2.new(0.5, 0, 0, 1), Size = UDim2.fromOffset(44, 44),
        }, holder)
        local btnCorner = corner(btn, 22)
        local lbl = new("TextLabel", {
            BackgroundTransparency = 1, Font = F_MED, Text = key, TextSize = 9, TextColor3 = C.Muted,
            TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(0, 46), Size = UDim2.new(1, 0, 0, 12),
        }, holder)

        local list = new("ScrollingFrame", {
            Name = "List_" .. key, BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false,
            Size = UDim2.fromScale(1, 1), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ScrollBarThickness = 3, ScrollBarImageColor3 = C.Scroll, ScrollingDirection = Enum.ScrollingDirection.Y,
        }, sideBody)
        pad(list, 8, 6, 8, 8)
        vlist(list, 2)
        new("TextLabel", {
            BackgroundTransparency = 1, Font = F_BOLD, Text = key, TextSize = 12, TextColor3 = C.Muted,
            TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 24), LayoutOrder = -1000,
        }, list)

        local top = { Key = key, Btn = btn, BtnCorner = btnCorner, Pill = pill, Label = lbl, List = list }
        top.Group = setmetatable({ Window = Window, Body = list }, Group) -- hanya untuk penghitung urutan (_next)
        Window.Tops[key] = top
        paintTop(top, false)

        btn.MouseEnter:Connect(function()
            if Window.ActiveTop ~= key then btn.BackgroundColor3 = C.ChannelActive end
        end)
        btn.MouseLeave:Connect(function()
            if Window.ActiveTop ~= key then btn.BackgroundColor3 = C.ChannelBg end
        end)
        btn.MouseButton1Click:Connect(function() selectTop(key) end)
    end

    function Window._setScroll(on)
        local top = Window.Tops[Window.ActiveTop]
        if top and top.Current then top.Current.Page.ScrollingEnabled = on end
    end

    -- ===== Bar status bawah =====
    local bar = new("Frame", {
        BackgroundColor3 = C.Bar, BorderSizePixel = 0, Position = UDim2.new(0, 0, 1, -BAR_H), Size = UDim2.new(1, 0, 0, BAR_H),
    }, root)
    new("Frame", { BackgroundColor3 = C.Main, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1) }, bar)

    local posLabel = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_BOLD, TextSize = 15, TextColor3 = C.Cyan, Text = "Pos: (-, -)",
        TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(14, 5), Size = UDim2.fromOffset(230, 20),
    }, bar)
    local statusLabel = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_BOLD, TextSize = 14, TextColor3 = C.Cream, Text = "Status: Idle",
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.fromOffset(14, 27), Size = UDim2.fromOffset(270, 20),
    }, bar)
    local sessionLabel = new("TextLabel", {
        BackgroundTransparency = 1, Font = F_BOLD, TextSize = 14, TextColor3 = C.Muted, Text = "Sesi: -",
        TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(300, 0), Size = UDim2.fromOffset(110, 52),
    }, bar)

    local counters = new("Frame", {
        BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X,
    }, bar)
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
    }, counters)
    Window._icons = {}
    local function counter(order, kind, color, textColor)
        local f = new("Frame", {
            BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = order,
        }, counters)
        new("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder,
            VerticalAlignment = Enum.VerticalAlignment.Center,
        }, f)
        local holder = new("Frame", {
            BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromOffset(22, 22), LayoutOrder = 1,
        }, f)
        local shapes = new("Frame", {
            BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1),
        }, holder)
        if kind == "gem" then
            local d = new("Frame", {
                AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(14, 14),
                Rotation = 45, BackgroundColor3 = color, BorderSizePixel = 0,
            }, shapes)
            corner(d, 2)
            stroke(d, Color3.fromRGB(255, 255, 255), 1.5, 0.35)
            local inner = new("Frame", {
                AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(6, 6),
                BackgroundColor3 = Color3.fromRGB(255, 255, 255), BackgroundTransparency = 0.45, BorderSizePixel = 0,
            }, d)
            corner(inner, 1)
        else
            local shackle = new("Frame", {
                Position = UDim2.fromOffset(6, 1), Size = UDim2.fromOffset(10, 12), BackgroundTransparency = 1, BorderSizePixel = 0,
            }, shapes)
            corner(shackle, 5)
            stroke(shackle, Color3.fromRGB(230, 236, 242), 2.5)
            local body = new("Frame", {
                Position = UDim2.fromOffset(3, 9), Size = UDim2.fromOffset(16, 12), BackgroundColor3 = color,
                BorderSizePixel = 0, ZIndex = 2,
            }, shapes)
            corner(body, 3)
            stroke(body, Color3.fromRGB(12, 28, 36), 1.5, 0.2)
            new("Frame", {
                AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(3, 5),
                BackgroundColor3 = Color3.fromRGB(12, 28, 36), BorderSizePixel = 0, ZIndex = 3,
            }, body)
        end
        local img = new("ImageLabel", {
            BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Visible = false,
            ScaleType = Enum.ScaleType.Fit,
        }, holder)
        Window._icons[kind == "gem" and (color == C.Gold and "gems" or "bgl") or (color == C.WL_ and "wl" or "dl")] = { Shapes = shapes, Img = img }
        return new("TextLabel", {
            BackgroundTransparency = 1, Font = F_BOLD, TextSize = 14, TextColor3 = textColor, Text = "0",
            Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = 2,
        }, f)
    end
    local gemsLabel = counter(1, "gem", C.Gold, C.Gold)
    local wlLabel = counter(2, "lock", C.WL_, Color3.fromRGB(240, 196, 40))
    local dlLabel = counter(3, "lock", C.DL_, Color3.fromRGB(150, 200, 255))
    local bglLabel = counter(4, "gem", C.BGL_, C.Cyan)

    -- pasang gambar asli item (kalau game menyediakan); kosong/gagal = ikon gambar bawaan
    function Window:SetIcon(key, image)
        local ic = Window._icons[key]
        if not ic or image == nil or image == "" then return false end
        if type(image) == "number" then image = "rbxassetid://" .. tostring(image) end
        if type(image) ~= "string" then return false end
        local ok = pcall(function() ic.Img.Image = image end)
        if not ok then return false end
        ic.Img.Visible = true
        ic.Shapes.Visible = false
        return true
    end

    function Window:SetStatus(t)
        if type(t) ~= "table" then return end
        if t.Pos ~= nil then
            local p = tostring(t.Pos)
            if posLabel.Text ~= p then posLabel.Text = p end
        end
        if t.Status ~= nil then
            local s = "Status: " .. tostring(t.Status)
            if statusLabel.Text ~= s then statusLabel.Text = s end
        end
        if t.Session ~= nil then sessionLabel.Text = "Sesi: " .. tostring(t.Session) end
        if t.Gems ~= nil then gemsLabel.Text = commaNumber(t.Gems) end
        if t.WL ~= nil then wlLabel.Text = commaNumber(t.WL) end
        if t.DL ~= nil then dlLabel.Text = commaNumber(t.DL) end
        if t.BGL ~= nil then bglLabel.Text = commaNumber(t.BGL) end
    end

    -- ===== API jendela =====
    function Window:Page(key)
        local top = self.Tops[string.upper(tostring(key or ""))]
        return top and top.Current or nil
    end

    function Window:Tab(tcfg)
        tcfg = tcfg or {}
        local top = self.Tops[string.upper(tostring(tcfg.Top or TOPS[1][1]))] or self.Tops[TOPS[1][1]]
        local nextOrder = top.Group:_next()
        local order = tcfg.Order or nextOrder
        local name = tostring(tcfg.Title or "Tab")

        local chip = new("TextButton", {
            Name = name .. "Channel", Text = "", AutoButtonColor = false, BackgroundColor3 = C.Sidebar, BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order,
        }, top.List)
        corner(chip, 6)
        new("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7) }, chip)
        local chipHash = new("TextLabel", {
            BackgroundTransparency = 1, Font = F_MED, Text = "#", TextSize = 18, TextColor3 = C.ChannelIdle,
            Position = UDim2.fromOffset(8, -2), Size = UDim2.fromOffset(18, 20),
        }, chip)
        local chipTitle = new("TextLabel", {
            BackgroundTransparency = 1, Font = F_MED, Text = name, TextSize = 14, TextColor3 = C.ChannelIdle,
            TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
            Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -36, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        }, chip)

        local page = new("ScrollingFrame", {
            Name = "Page_" .. name, BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false,
            Size = UDim2.fromScale(1, 1), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ScrollBarThickness = 6, ScrollBarImageColor3 = C.Scroll, ScrollingDirection = Enum.ScrollingDirection.Y,
            ElasticBehavior = Enum.ElasticBehavior.Never,
        }, pages)
        pad(page, 12, 10, 14, 12)
        vlist(page, 8)

        local tab = setmetatable({
            Title = name, Window = self, Top = top.Key, Body = page, Page = page, Open = false, Order = order,
            Selected = false, _toggles = {}, Chip = chip, ChipTitle = chipTitle, ChipHash = chipHash,
        }, Group)
        tab.Tab = tab
        function tab:SetOpen(v)
            if v then selectTab(tab, false) end -- Discord: satu channel aktif; "tutup" tidak perlu
        end
        function tab:Destroy()
            for i, t in ipairs(Window.TabList) do
                if t == tab then table.remove(Window.TabList, i) break end
            end
            if top.Current == tab then top.Current = nil end
            chip:Destroy()
            page:Destroy()
            refreshSelected()
        end
        chip.MouseEnter:Connect(function()
            if not tab.Open then chip.BackgroundColor3 = C.ChannelHover end
        end)
        chip.MouseLeave:Connect(function()
            if not tab.Open then chip.BackgroundColor3 = C.Sidebar end
        end)
        chip.MouseButton1Click:Connect(function() selectTab(tab, true) end)

        self.TabList[#self.TabList + 1] = tab
        -- channel pertama (urutan terkecil) otomatis terbuka, kecuali pengguna sudah memilih sendiri
        if not top.Current or (not top.Picked and order < (top.Current.Order or math.huge)) then
            selectTab(tab, false)
        end
        refreshSelected()
        return tab
    end

    -- kompatibilitas: Window:Section(...):Tab(...) memakai kategori atas yang sama dengan judul grup
    function Window:Section(scfg)
        local proxy = {}
        function proxy:Tab(tcfg)
            return Window:Tab(tcfg)
        end
        return proxy
    end

    function Window:Open()
        self.Closed = false
        root.Visible = true
        refreshSelected()
    end
    function Window:Close()
        self.Closed = true
        root.Visible = false
        refreshSelected()
    end
    function Window:Toggle()
        if self.Closed then self:Open() else self:Close() end
    end
    function Window:EditOpenButton() end
    function Window:SetTitle(t) title.Text = tostring(t or "") end
    function Window:Destroy()
        for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
        if gui and gui.Parent then gui:Destroy() end
    end

    if cfg.ToggleKey then
        conns[#conns + 1] = UserInputService.InputBegan:Connect(function(input, processed)
            if processed or UserInputService:GetFocusedTextBox() then return end
            if input.KeyCode == cfg.ToggleKey then Window:Toggle() end
        end)
    end

    selectTop("PROXY")
    return Window
end

return Lib
end)()
Session.InitStep = "config dan referensi game"


local AutoInput = { active = false, left = false, right = false, jump = false, down = false }
local AutoDrop = { Zones = {} } -- protect recently dropped prizes, not an automatic drop feature
local Auto = {}
local Guard = {}
local Stats = {}

local Refs = {
    World = nil,      -- data world (fg, bg, ukuran)
    Inv = nil,        -- inventori
    SetTile = nil,    -- fungsi place game
    State = nil,      -- posisi karakter
    Punch = nil,      -- fungsi pukul game
    Menu = nil,       -- menu game (keluar / masuk world)
    Gems = nil,       -- update angka gems
    Hud = nil,        -- jangkauan pukul & place
    Others = nil,     -- daftar pemain lain di world
}
Session.References = Refs

-- Daftar drop di world (diambil dari game)
local Drops = { list = nil, update = nil }
-- Animasi aksi: fungsi gambar tangan game + nomor upvalue "aksi terakhir" (diisi saat hubungkan)
local Anim = { fn = nil, idx = nil, set = nil, tbl = nil }
local DropFailUntil = {}   -- drop yang ditolak, dicoba lagi nanti

local UI = { Tabs = {}, DropdownTabs = {}, PendingDropdowns = {} }
function UI.tabVisible(title)
    if not UI.Window then return true end
    if UI.Window.Closed then return false end
    local tab = title and UI.Tabs[title]
    return not title or (tab and tab.Selected == true) or false
end

-- Jalankan fn dengan izin penuh. Hasil: ok, err (seperti pcall)
function UI.ident()
    local getId = getthreadidentity or get_thread_identity or getidentity or (syn and syn.get_thread_identity)
    if type(getId) ~= "function" then return nil end
    local ok, v = pcall(getId)
    return ok and v or nil
end
function UI.exec(fn)
    local setId = setthreadidentity or set_thread_identity or setidentity or (syn and syn.set_thread_identity)
    local function elevate()
        if Session.Ident and type(setId) == "function" then pcall(setId, Session.Ident) end
    end
    local err1 = nil
    local co = Session.Exec
    if co and coroutine.status(co) == "suspended" then
        local okR, ok, err = coroutine.resume(co, function()
            elevate()
            fn()
        end)
        if okR and ok ~= false then return true end
        err1 = okR and err or ok
    end
    -- cadangan: jalankan di thread ini (setelah identitasnya dikembalikan)
    elevate()
    local ok2, err2 = pcall(fn)
    if ok2 then return true end
    return false, tostring(err2 or err1)
end
UI.Jobs = {}
function UI.later(key, fn, delay)
    UI.Jobs[key] = { fn = fn, at = os.clock() + (delay or 0) }
end
-- Jalankan pekerjaan UI yang sudah waktunya (dipanggil oleh thread INIT, lihat bagian INIT)
function UI.runJobs()
    local now = os.clock()
    local due = {}
    for key, job in pairs(UI.Jobs) do
        if now >= job.at then due[#due + 1] = key end
    end
    for _, key in ipairs(due) do
        local job = UI.Jobs[key]
        if job and now >= job.at then
            UI.Jobs[key] = nil
            local ok, err = pcall(job.fn)
            if not ok then warn("[SlowBox] UI job " .. tostring(key) .. ": " .. tostring(err)) end
        end
    end
end
local Connections = {}

function Guard.worldName()
    local n = Refs.World and rawget(Refs.World, "name")
    return type(n) == "string" and n or ""
end

---------------------------------------------------------------------
-- BAHASA (Indonesia / English)
---------------------------------------------------------------------
-- Cara kerja:
--   - Semua teks script ditulis dalam Bahasa Indonesia.
--   - Kalau English dipilih, I18N.T(teks) menerjemahkan:
--       1. teks utuh (judul & deskripsi menu) dari daftar EN
--       2. teks yang berubah-ubah (status, notifikasi) per frasa dari daftar PH
--   - Menu WindUI dibungkus (I18N.wrap) supaya judul, deskripsi & isi status ikut diterjemahkan.
local I18N = { Lang = "id", Saved = "id", Ask = false, Chosen = false }

do (function() -- fungsi sendiri: variabel di dalam tidak ikut batas 200 local

I18N.EN = {
    ["Tas"] = "Bag",
    ["Koneksi"] = "Connection",
    ["Kontrol"] = "Controls",
    ["Pesan"] = "Messages",
    ["Bahasa / Language"] = "Language / Bahasa",
    ["Drop Barang"] = "Drop Items",
    ["Double Click Drop"] = "Double Click Drop",
    ["Jumlah per double click"] = "Amount per double click",
    ["Fast Trash (ketuk 2x item di inventori = buang)"] = "Fast Trash (tap an inventory item twice = trash)",
    ["Fast Trash"] = "Fast Trash",
    ["Nyala: ketuk item yang sama 2x cepat di inventori = langsung dibuang (recycle), tanpa konfirmasi per item. Saat dinyalakan akan diminta konfirmasi dulu. Tool & lock tidak ikut dibuang. Perintah chat: /ft. Matikan lagi kalau sudah selesai"] = "On: tapping the same inventory item twice quickly trashes it (recycle), no per-item confirmation. You will be asked to confirm when turning it on. Tools & locks are never trashed. Chat command: /ft. Turn it off when done",
    ["Nyala: ketuk 2x item di inventori = langsung dibuang (recycle)"] = "On: double-tap an inventory item = instant trash (recycle)",
    ["Aktifkan Fast Trash?"] = "Enable Fast Trash?",
    ["Ketuk 2x item yang sama di inventori = item langsung DIBUANG (recycle) dan tidak bisa dikembalikan. Tool & lock tidak ikut dibuang.\n\nYakin mau mengaktifkan?"] = "Tapping the same inventory item twice = the item is TRASHED (recycled) immediately and cannot be recovered. Tools & locks are never trashed.\n\nAre you sure you want to enable it?",
    ["Batal"] = "Cancel",
    ["Ya, aktifkan"] = "Yes, enable",
    ["Konfirmasi gagal tampil, Fast Trash tidak dinyalakan"] = "Confirmation failed to show, Fast Trash was not enabled",
    ["200 = buang semua isi slot (maks 200 per buang)"] = "200 = trash the whole slot (max 200 per trash)",
    ["belum diatur"] = "not set",
    ["Kiri"] = "Left",
    ["Animasi aksi"] = "Action animation",
    ["Mati"] = "Off",
    ["Daftar"] = "List",
    ["Bangun Lahan"] = "Build Land",
    ["Cara kerja"] = "How it works",
    ["Hubungkan ke game"] = "Connect to game",
    ["Pakai setelah pindah world"] = "Use after changing worlds",
    ["Unload script"] = "Unload script",
    ["Matikan semua fitur & hapus menu. Execute lagi untuk memakai kembali"] = "Turn off all features & remove the menu. Execute again to reuse",
    ["Script di-unload"] = "Script unloaded",
    ["Semua"] = "All",
    ["Execute ulang untuk ganti bahasa / Re-execute to apply"] = "Re-execute to apply the new language",
}

-- Frasa status & notifikasi PROXY
I18N.PH = {
    { "tumpukan", "piles" },
    { "Tekan 'Hubungkan ke game'", "Press 'Connect to game'" },
    { "Hubungkan ke game", "Connect to game" },
    { "dimulai", "started" },
    { "kali", "times" },
    { "tidak ada", "none" },
    { "Masuk world", "Entered world" },
    { "Masuk ke", "Entering" },
    { "Masih ada", "Still here:" },
    { "Jalan ke", "Walking to" },
    { "Lompati lubang ke", "Jumping gap to" },
    { "Lompat ke", "Jumping to" },
    { "Turun ke", "Dropping down to" },
    { "Pukul", "Hit" },
    { "Pasang", "Place" },
    { "Pukul", "Punch" },
    { "tidak terbaca", "not readable" },
    { "tas", "bag" },
    { "Animasi", "Animation" },
    { "otomatis", "automatic" },
    { "Ambil", "Take" },
    { "ambil drop", "to pick drops" },
    { "kosong", "empty" },
    { "diambil", "taken" },
    { "baris y", "row y" },
    { "Naik tangga ke", "Climbing stairs to" },
    { "selesai", "done" },
    { "tidak bisa drop di posisi ini", "can't drop at this position" },
    { "Bangun Lahan", "Build Land" },
    { "Lahan", "Land" },
    { "setelah", "after" },
    { "percobaan", "attempt" },
    { "Coba lagi", "Retrying in" },
    { "dicoba lagi", "retrying" },
    { "berhasil", "succeeded" },
    { "Config dihapus. Execute ulang untuk default", "Config deleted. Re-execute for defaults" },
    { "Config dimuat", "Config loaded" },
    { "Belum ada config", "No config yet" },
    { "Tersimpan", "Saved" },
    { "Executor tidak bisa simpan file", "Executor can't save files" },
    { "Executor tidak bisa hapus file", "Executor can't delete files" },
    { "Gagal simpan file", "Failed to save file" },
    { "Gagal hapus file", "Failed to delete file" },
    { "Antrian", "Queue" },
    { "Gagal", "Failed" },
    { "terbaca", "readable" },
    { "TIDAK", "NO" },
    { "cadangan", "fallback" },
    { "Inventori", "Inventory" },
    { "Posisi", "Position" },
    { "Aksi", "Action" },
    { "Pemain", "Players" },
    { "belum diatur", "not set" },
    { "ditolak", "rejected" },
    { "Bentuk", "Shape" },
    { "baris", "rows" },
    { "jarak", "spacing" },
    { "tangga", "stairs" },
    { "punya", "have" },
    { "butuh", "need" },
    { "kurang", "short" },
    { "cukup", "enough" },
    { "Hasil", "Result" },
    { "tanam", "plant" },
    { "di-drop", "dropped" },
    { "world ini", "this world" },
    { "pintu", "door" },
    { "detik", "seconds" },
    { "tumpukan", "piles" },
    { "siap", "ready" },
    { "berikut", "next" },
    { "Kosong", "Empty" },
    { "item lain", "more items" },
    { "belum ketemu", "not found" },
    { "tidak ketemu", "not found" },
    { "ketemu", "found" },
    { "tekan", "press" },
    { "baris atas", "top row" },
    { "masuk ke", "entering" },
    { "dalam", "in" },
    { "Executor tidak punya", "Executor has no" },
    { "Sisa", "Remaining" },
    { "Gagal membaca pengaturan", "Failed to read settings" },
    { "fungsi drop game tidak ketemu", "game drop function not found" },
    { "tunggu", "wait" },
    { "aman", "safe" },
    { "Dipakai", "Used by" },
    { "Ambil drop", "Picking up drop" },
    { "saat", "at" },
    { "Mati", "Off" },
    { "mati", "off" },
    { "habis", "used up" },
    { "dan", "and" },
    { "atau", "or" },
    { "dari", "from" },
    { "untuk", "for" },
    { "sudah", "already" },
    { "belum", "not yet" },
    { "lagi", "again" },
    { "di", "at" },
    { "ke", "to" },
}

-- Pola tambahan (format waktu "1j 2m 3d" -> "1h 2m 3s", "/jam" -> "/hour")
I18N.RAW = {
    { "(%d+)j (%d+)m (%d+)d", "%1h %2m %3s" },
    { "(%d+)m (%d+)d", "%1m %2s" },
    { "(%d+)j (%d+)m", "%1h %2m" },
    { "/jam", "/hour" },
    { "(%d+) dtk", "%1 s" },
}

function I18N.prep()
    local list = {}
    for _, p in ipairs(I18N.PH) do
        if p[1] ~= p[2] then
            local pat = p[1]:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
            if p[1]:match("^%w") then pat = "%f[%w]" .. pat end
            if p[1]:match("%w$") then pat = pat .. "%f[%W]" end
            list[#list + 1] = { pat, (p[2]:gsub("%%", "%%%%")), #p[1] }
        end
    end
    table.sort(list, function(a, b) return a[3] > b[3] end)
    I18N.list = list
end

-- Terjemahkan teks (kalau bahasa = English)
function I18N.T(s)
    if I18N.Lang ~= "en" or type(s) ~= "string" or s == "" then return s end
    local e = I18N.EN[s]
    if e then return e end
    if not I18N.list then I18N.prep() end
    for _, r in ipairs(I18N.list) do s = s:gsub(r[1], r[2]) end
    for _, r in ipairs(I18N.RAW) do s = s:gsub(r[1], r[2]) end
    return s
end

-- Teks pilihan dropdown: hanya terjemahan utuh (nama item game tidak diubah)
function I18N.V(s)
    if I18N.Lang ~= "en" or type(s) ~= "string" then return s end
    return I18N.EN[s] or s
end

-- Bungkus objek WindUI: judul, deskripsi, pilihan dropdown & isi status ikut diterjemahkan
I18N.Backs = setmetatable({}, { __mode = "k" })

local function mapList(list, back)
    local out = {}
    for i, val in ipairs(list) do
        local tr = I18N.V(val)
        out[i] = tr
        if type(tr) == "string" then back[tr] = val end
    end
    return out
end

function I18N.wrap(obj)
    if I18N.Lang ~= "en" or type(obj) ~= "table" then return obj end
    return setmetatable({}, {
        __index = function(_, k)
            local v = obj[k]
            if type(v) ~= "function" then return v end
            return function(_, cfg, ...)
                local back
                if k == "Dropdown" and type(cfg) == "table" then
                    back = {}
                    if type(cfg.Values) == "table" then cfg.Values = mapList(cfg.Values, back) end
                    if type(cfg.Value) == "string" then
                        cfg.Value = I18N.V(cfg.Value)
                    elseif type(cfg.Value) == "table" then
                        cfg.Value = mapList(cfg.Value, back)
                    end
                    local cb = cfg.Callback
                    if cb then
                        -- tampil dalam English, callback tetap terima teks asli
                        cfg.Callback = function(opt, ...)
                            if type(opt) == "string" then
                                opt = back[opt] or opt
                            elseif type(opt) == "table" then
                                local o2 = {}
                                for i, x in ipairs(opt) do o2[i] = back[x] or x end
                                opt = o2
                            end
                            return cb(opt, ...)
                        end
                    end
                elseif (k == "Refresh" or k == "Select") and I18N.Backs[obj] then
                    local b = I18N.Backs[obj]
                    if type(cfg) == "table" then
                        cfg = mapList(cfg, b)
                    elseif type(cfg) == "string" then
                        cfg = I18N.V(cfg)
                    end
                end
                if type(cfg) == "table" and k ~= "Refresh" and k ~= "Select" and cfg[1] == nil then
                    for _, f in ipairs({ "Title", "Desc", "Placeholder", "Content" }) do
                        if type(cfg[f]) == "string" then cfg[f] = I18N.T(cfg[f]) end
                    end
                elseif type(cfg) == "string" and (k == "SetDesc" or k == "SetTitle") then
                    cfg = I18N.T(cfg)
                end
                local r = v(obj, cfg, ...)
                if back and type(r) == "table" then I18N.Backs[r] = back end
                if type(r) == "table" and r ~= obj then return I18N.wrap(r) end
                return r
            end
        end,
    })
end
end)() end

local function notify(title, content, dur)
    task.defer(function()
        pcall(function()
            WindUI:Notify({ Title = I18N.T(title), Content = I18N.T(content), Duration = dur or 3, Icon = "info" })
        end)
    end)
end

---------------------------------------------------------------------
-- CONFIG: simpan & muat pengaturan otomatis
---------------------------------------------------------------------
-- Cara kerja:
--   1. Saat execute, file config dibaca lalu nilainya dipasang ke pengaturan
--      SEBELUM UI dibuat, jadi tombol & slider langsung tampil sesuai config.
--   2. Tiap 3 detik pengaturan sekarang dibandingkan dengan yang terakhir disimpan.
--      Ada yang berubah -> langsung disimpan (auto save).
--   3. File per akun: workspace/PremiumProxy/config_<UserId>.json
--   Status proses berjalan tidak disimpan.
local Config = {
    AutoSave = true,
    Paused = false,      -- true setelah reset (supaya file tidak dibuat lagi)
    Folder = "PremiumProxy",
    Data = {},           -- isi file saat execute
    Scope = {
        Host = true, Perintah = true, VisualClothes = true, Bahasa = true,
        Tas = { FastTrashOn = true, FastTrashAmount = true },
    },
    List = {},           -- tabel pengaturan yang disimpan
    LastJson = nil,
    Status = "-",
}

do (function() -- fungsi sendiri: variabel di dalam tidak ikut batas 200 local
    local HttpService = game:GetService("HttpService")
    local canFile = type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"
    Config.CanFile = canFile
    Config.Path = Config.Folder .. "/config_" .. tostring(LocalPlayer.UserId) .. ".json"

    local function read()
        if not canFile then return nil end
        local okE, exists = pcall(isfile, Config.Path)
        if not okE or not exists then return nil end
        local okR, raw = pcall(readfile, Config.Path)
        if not okR or type(raw) ~= "string" then return nil end
        local okD, data = pcall(HttpService.JSONDecode, HttpService, raw)
        if okD and type(data) == "table" then return data end
        return nil
    end

    local loaded = read()
    Config.Found = loaded ~= nil
    Config.Data = loaded or {}
    for name, value in pairs(Config.Data) do
        local scope = Config.Scope[name]
        if type(scope) == "table" and type(value) == "table" then
            for key in pairs(value) do
                if not scope[key] then value[key] = nil end
            end
        elseif not scope and name ~= "AutoSave" and name ~= "Version" then
            Config.Data[name] = nil
        end
    end
    if Config.Data.AutoSave == false then Config.AutoSave = false end
    Config.Status = Config.Found and "Config dimuat" or (canFile and "Belum ada config" or "Executor tidak bisa simpan file")

    -- Daftarkan tabel pengaturan. Nilai dari file langsung dipasang
    -- (kecuali key di 'later', dipasang sendiri setelah terhubung ke game).
    function Config.add(name, tbl, keys, later)
        local scope = Config.Scope[name]
        if not scope then return end
        if type(scope) == "table" then
            local filtered = {}
            for _, key in ipairs(keys) do
                if scope[key] then filtered[#filtered + 1] = key end
            end
            keys = filtered
        end
        table.insert(Config.List, { name = name, tbl = tbl, keys = keys })
        local saved = Config.Data[name]
        if type(saved) ~= "table" then return end
        for _, k in ipairs(keys) do
            local v, cur = saved[k], tbl[k]
            if v ~= nil and not (later and later[k]) and (cur == nil or type(v) == type(cur)) then
                tbl[k] = v
            end
        end
    end

    function Config.saved(name, key)
        local t = Config.Data[name]
        return type(t) == "table" and t[key] or nil
    end

    local function collect()
        local out = { AutoSave = Config.AutoSave, Version = 2 }
        for _, e in ipairs(Config.List) do
            local t = {}
            for _, k in ipairs(e.keys) do t[k] = e.tbl[k] end
            out[e.name] = t
        end
        return out
    end

    local function copy(value, seen)
        if type(value) ~= "table" then return value end
        seen = seen or {}
        if seen[value] then return seen[value] end
        local result = {}
        seen[value] = result
        for key, entry in pairs(value) do result[key] = copy(entry, seen) end
        return result
    end
    local function equal(value, saved, seen)
        if rawequal(value, saved) then return true end
        if type(value) ~= "table" or type(saved) ~= "table" then return false end
        seen = seen or {}
        if seen[value] == saved then return true end
        seen[value] = saved
        for key, entry in pairs(value) do if not equal(entry, saved[key], seen) then return false end end
        for key in pairs(saved) do if value[key] == nil then return false end end
        return true
    end

    function Config.save(force)
        if not canFile then
            Config.Status = "Executor tidak bisa simpan file"
            return false
        end
        if Config.Paused and not force then return false end
        local current = collect()
        -- Bandingkan snapshot sebelum encode: config yang diam tidak membuat JSON
        -- baru tiap tiga detik. Salinan dalam juga mendeteksi edit grid di tempat.
        if not force and equal(current, Config.LastSnapshot) then return true end
        local okJ, json = pcall(HttpService.JSONEncode, HttpService, current)
        if not okJ then
            Config.Status = "Gagal membaca pengaturan"
            return false
        end
        if not force and json == Config.LastJson then
            Config.LastSnapshot = copy(current)
            return true
        end
        if type(isfolder) == "function" and type(makefolder) == "function" then
            local okF, has = pcall(isfolder, Config.Folder)
            if okF and not has then pcall(makefolder, Config.Folder) end
        end
        local ok = pcall(writefile, Config.Path, json)
        if ok then
            Config.LastJson = json
            Config.LastSnapshot = copy(current)
            Config.Paused = false
            Config.Status = "Tersimpan " .. os.date("%H:%M:%S")
        else
            Config.Status = "Gagal simpan file"
        end
        return ok
    end

    -- Hapus file config (execute ulang = kembali ke default)
    function Config.reset()
        if I18N.forget then I18N.forget() end
        Config.Paused = true
        Config.LastJson = nil
        Config.LastSnapshot = nil
        if canFile and type(delfile) == "function" then
            local ok = pcall(delfile, Config.Path)
            Config.Status = ok and "Config dihapus. Execute ulang untuk default" or "Gagal hapus file"
            return ok
        end
        Config.Status = "Executor tidak bisa hapus file"
        return false
    end

    function Config.start()
        -- Gunakan isi file sebagai snapshot, bukan menganggap default baru sudah tersimpan.
        if Config.Found then Config.LastSnapshot = copy(Config.Data) end
        task.spawn(function()
            while alive() do
                task.wait(3)
                if Config.AutoSave and alive() then Config.save(false) end
            end
        end)
    end
end)() end

Config.add("Bahasa", I18N, { "Saved", "Ask", "Chosen" })
do
    local teleport = game:GetService("TeleportService")
    local key = "SlowBox.language.v1"
    local function valid(lang) return lang == "id" or lang == "en" end
    local saved = Config.Data.Bahasa
    if type(saved) == "table" and valid(saved.Saved) and saved.Chosen == nil then
        -- Config lama memakai Ask=true sebagai default, bukan pilihan khusus pengguna.
        I18N.Chosen, I18N.Ask = true, false
    end
    local ok, preference = pcall(teleport.GetTeleportSetting, teleport, key)
    if ok and type(preference) == "table" and preference.User == LocalPlayer.UserId
        and preference.Chosen == true and valid(preference.Saved) then
        I18N.Saved, I18N.Chosen, I18N.Ask = preference.Saved, true, preference.Ask == true
    end
    I18N.Lang = valid(I18N.Saved) and I18N.Saved or "id"
    function I18N.remember()
        pcall(teleport.SetTeleportSetting, teleport, key, {
            User = LocalPlayer.UserId, Saved = I18N.Saved, Ask = I18N.Ask, Chosen = I18N.Chosen,
        })
        if Session.Ready then Config.save(true) else I18N.SavePending = true end
    end
    function I18N.forget()
        pcall(teleport.SetTeleportSetting, teleport, key, false)
    end
end

local function getconsts(fn)
    -- Beberapa executor memasang API debug yang ada tetapi hanya mengembalikan tabel kosong.
    local previous
    for _, api in ipairs({ (debug and debug.getconstants) or false, getconstants or false }) do
        if type(api) == "function" and api ~= previous then
            previous = api
            local ok, values = pcall(api, fn)
            if ok and type(values) == "table" and next(values) ~= nil then return values end
        end
    end
    return {}
end

local function getUpvalues(fn)
    for _, api in ipairs({ (debug and debug.getupvalues) or false, getupvalues or false }) do
        if type(api) == "function" then
            local ok, values = pcall(api, fn)
            if ok and type(values) == "table" and next(values) ~= nil then return values end
        end
    end
    for _, api in ipairs({ (debug and debug.getupvalue) or false, getupvalue or false }) do
        if type(api) == "function" then
            local out = {}
            for i = 1, 80 do
                local ok, first, second = pcall(api, fn, i)
                if not ok then break end
                -- Executor umumnya mengembalikan nilai; API Lua juga bisa mengembalikan nama, nilai.
                local value = first
                if second ~= nil then value = second end
                if value ~= nil then out[i] = value end
            end
            if next(out) ~= nil then return out end
        end
    end
    return {}
end

-- Sesudah update, require executor dapat menghasilkan tabel kelas yang berbeda
-- dari metatable instance inventori aktif. Validasi API dan bentuk slot-nya.
local function isInventory(value)
    if type(value) ~= "table" or type(rawget(value, "slots")) ~= "table"
        or type(rawget(value, "capacity")) ~= "number" then return false end
    if type(value.count) ~= "function" or type(value.remove) ~= "function"
        or type(value.add) ~= "function" or type(value.used) ~= "function"
        or type(value.select) ~= "function" or type(value.room) ~= "function" then return false end
    for _, slot in pairs(rawget(value, "slots")) do
        if type(slot) ~= "table" or type(slot.id) ~= "number" or type(slot.n) ~= "number" then return false end
    end
    return true
end

-- Jumlah parameter fungsi (nil kalau executor tidak bisa membacanya).
-- Fungsi pembungkus / chunk utama (0 parameter, tanpa upvalue) memuat konstanta "tile", "placedAt",
-- "newCrack", dst., tetapi bukan fungsi pukul/pasang yang bisa dipanggil langsung:
-- memanggilnya tidak error dan tidak melakukan apa-apa (pukulan "berhasil" tapi blok tidak pecah).
function Anim.fnArity(fn)
    if debug and type(debug.info) == "function" then
        local ok, n = pcall(debug.info, fn, "a")
        if ok and type(n) == "number" then return n end
    end
    if debug and type(debug.getinfo) == "function" then
        local ok, info = pcall(debug.getinfo, fn, "u")
        if ok and type(info) == "table" and type(info.nparams) == "number" then return info.nparams end
    end
    return nil
end

function Anim.callableWith(fn, minParams)
    local n = Anim.fnArity(fn)
    return n == nil or n >= minParams
end

-- Fungsi place game: memakai "placedAt" + "tile"/"SetTile" (dan "flips").
-- Kirimnya "tile" (game baru, ByteNet) atau "SetTile" (game lama).
local function isSetTileFn(fn)
    if not getconsts then return false end
    local ok, consts = pcall(getconsts, fn)
    if not ok or type(consts) ~= "table" then return false end
    local hasSend, hasPlaced, hasFlips = false, false, false
    for _, c in pairs(consts) do
        if type(c) == "string" then
            local l = c:lower()
            if l == "tile" or l == "settile" then hasSend = true
            elseif l == "placedat" then hasPlaced = true
            elseif l == "flips" then hasFlips = true end
        end
    end
    -- build baru bisa menghapus konstanta "flips"; kalau begitu andalkan jumlah parameter (layer, x, y, id, ...)
    return hasSend and hasPlaced and (hasFlips or (Anim.fnArity(fn) or 0) >= 4)
end

-- Fungsi pukul game: teks "Empty the Vending Machine first!" + "newCrack"
-- (game lama: "HarvestProvider")
local function isPunchFn(fn)
    if not getconsts then return false end
    local ok, consts = pcall(getconsts, fn)
    if not ok or type(consts) ~= "table" then return false end
    local hasVend, hasMark = false, false
    for _, c in pairs(consts) do
        if type(c) == "string" then
            local l = c:lower()
            -- game lama: satu teks "Empty the Vending Machine first!"; build baru: teksnya dipecah ("Empty the " .. nama .. " first!")
            if (l:find("empty", 1, true) and l:find("vending", 1, true)) or l:find("empty the", 1, true) then hasVend = true end
            -- penanda lama (newCrack/HarvestProvider) + penanda build baru (punchLocked/builderOk)
            if l == "newcrack" or l == "harvestprovider" or l == "punchlocked" or l == "builderok" then hasMark = true end
        end
    end
    if hasVend and hasMark then return true end
    -- Build terbaru: fungsi pukul game (x, y, mute) tidak lagi memuat teks Vending (pengecekan Vending pindah
    -- ke handler input). Cirinya: "newCrack" + data kerusakan blok (crackFree, TREE_HITS, staffHits, MATERIAL_SFX, damage, hits).
    local hasCrack, extra, seen = false, 0, {}
    for _, c in pairs(consts) do
        if type(c) == "string" then
            local l = c:lower()
            if l == "newcrack" then hasCrack = true
            elseif (l == "crackfree" or l == "tree_hits" or l == "staffhits" or l == "material_sfx"
                or l == "damage" or l == "hits") and not seen[l] then
                seen[l] = true
                extra += 1
            end
        end
    end
    return hasCrack and extra >= 2 and (Anim.fnArity(fn) or 2) >= 2
end

-- Fungsi game yang menggambar tangan karakter saat memukul / memasang
function Anim.isArmFn(fn)
    if not getconsts then return false end
    local ok, consts = pcall(getconsts, fn)
    if not ok or type(consts) ~= "table" then return false end
    local a, b, c = false, false, false
    for _, k in pairs(consts) do
        if k == "forearm" then a = true
        elseif k == "heldReach" then b = true
        elseif k == "punchReach" then c = true end
    end
    return a and b and c
end

-- Cari nomor upvalue "aksi terakhir" (tabel {t, x, y, facing} atau nil) di fungsi tangan.
-- Upvalue ini dipakai bersama oleh kode input & gambar karakter game, jadi cukup diganti sekali.
function Anim.bind(fn)
    local gu = (debug and debug.getupvalue) or getupvalue
    local su = (debug and debug.setupvalue) or setupvalue
    if not (gu and su) then return false end
    local vals, last = {}, 0
    for i = 1, 16 do
        local ok, v = pcall(gu, fn, i)
        if not ok then break end
        vals[i] = v
        if v ~= nil then last = i end
    end
    for i = 1, last - 1 do
        local v = vals[i]
        if v == nil or (type(v) == "table" and rawget(v, "t") ~= nil and rawget(v, "facing") ~= nil) then
            Anim.fn, Anim.idx, Anim.set = fn, i, su
            return true
        end
    end
    return false
end

local function isStateHolder(v)
    local fn = rawget(v, "state")
    if type(fn) ~= "function" then return false end
    local ok, s = pcall(fn)
    return ok and type(s) == "table" and type(s.x) == "number" and type(s.y) == "number"
        and s.facing ~= nil and s.vx ~= nil
end

-- Pastikan fungsi milik game, bukan milik script ini
local function isGameFn(fn)
    if fn == isSetTileFn or fn == isPunchFn then return false end
    local sources = {}
    if debug and type(debug.info) == "function" then
        local ok, src = pcall(debug.info, fn, "s")
        if ok and type(src) == "string" then sources[#sources + 1] = src end
    end
    if debug and type(debug.getinfo) == "function" then
        local ok, info = pcall(debug.getinfo, fn, "S")
        if ok and type(info) == "table" then
            if type(info.source) == "string" then sources[#sources + 1] = info.source end
            if type(info.short_src) == "string" then sources[#sources + 1] = info.short_src end
        end
    end
    for _, src in ipairs(sources) do
        if src:find("GameGui", 1, true) or src:find("PlayerScripts", 1, true)
            or src:find("ReplicatedStorage", 1, true) then return true end
    end
    if isexecutorclosure then
        local ok, res = pcall(isexecutorclosure, fn)
        if ok and res then return false end
    end
    for _, src in ipairs(sources) do
        if src:find("SlowBox-main", 1, true) or src == "executor" or src == "[C]" or src == "=[C]" then return false end
    end
    return true
end

function Anim.isWorld(v)
    local w, h = rawget(v, "w"), rawget(v, "h")
    if type(w) ~= "number" or w <= 0 or type(h) ~= "number" or h <= 0
        or type(rawget(v, "fg")) ~= "table" or type(rawget(v, "bg")) ~= "table" then return false end
    return rawget(v, "spawn") ~= nil or (
        type(rawget(v, "name")) == "string"
        and type(rawget(v, "atTile")) == "function"
        and (type(rawget(v, "dropList")) == "function" or type(rawget(v, "enter")) == "function")
    )
end

function Anim.consider(v)
    local tv = type(v)
    if tv == "table" then
        if not Refs.MovementMenu and rawget(v, "isDown") and Session.isMovementMenu(v) then Refs.MovementMenu = v end
        if not Refs.World then
            local ok, isWorld = pcall(Anim.isWorld, v)
            if ok and isWorld then Refs.World = v end
        end
        if not Refs.Inv then
            local ok, isInv = pcall(function()
                return isInventory(v)
            end)
            if ok and isInv then Refs.Inv = v end
        end
        if not Refs.State then
            local ok, isHolder = pcall(isStateHolder, v)
            if ok and isHolder then Refs.State = rawget(v, "state") end
        end
        if not Refs.Menu then
            local ok, isMenu = pcall(function()
                if type(rawget(v, "ui")) ~= "table" then return false end
                -- game baru: menu berisi openPicker + enter (openBackpack sudah pindah ke tabel lain)
                return type(rawget(v, "openBackpack")) == "function"
                    or (type(rawget(v, "openPicker")) == "function" and type(rawget(v, "enter")) == "function")
            end)
            if ok and isMenu then Refs.Menu = v end
        end
        if not Refs.Gems then
            local ok, isG = pcall(function() return type(rawget(v, "addGems")) == "function" end)
            if ok and isG then Refs.Gems = v end
        end
        if not Refs.Hud then
            local ok, isH = pcall(function()
                return type(rawget(v, "punchRange")) == "function" and type(rawget(v, "handPower")) == "function"
            end)
            if ok and isH then Refs.Hud = v end
        end
        if not Refs.Others then
            -- data pemain lain: punya list(), where(), playerAt()
            local ok, isO = pcall(function()
                return type(rawget(v, "list")) == "function" and type(rawget(v, "where")) == "function"
                    and type(rawget(v, "playerAt")) == "function"
            end)
            if ok and isO then Refs.Others = v end
        end
    elseif tv == "function" and (not Refs.SetTile or not Refs.Punch) and isGameFn(v) then
        -- Satu fungsi game bisa memenuhi dua pola sekaligus (tile+placedAt+flips dan
        -- empty/vending+newCrack). Jangan pakai elseif: Punch tetap harus terisi.
        local tileMatch = not Refs.SetTile and isSetTileFn(v)
        local punchMatch = not Refs.Punch and isPunchFn(v)
        local tileOk = tileMatch and Anim.callableWith(v, 3)
        local punchOk = punchMatch and Anim.callableWith(v, 2)
        if tileOk then Refs.SetTile = v end
        if punchOk then Refs.Punch = v end
        if (tileMatch and not tileOk) or (punchMatch and not punchOk) then
            -- Konstanta cocok tapi fungsinya pembungkus (0 parameter): jangan dipakai, cari fungsi aslinya di dalamnya.
            Refs.Wrapper = Refs.Wrapper or v
            Anim.openProtos(v, 0)
        end
    end
end

Anim.protoSeen = setmetatable({}, { __mode = "k" })
-- Buka fungsi bersarang (closure hidup) milik fungsi pembungkus dan cocokkan lagi.
function Anim.openProtos(fn, depth)
    if depth > 2 or Anim.protoSeen[fn] then return end
    Anim.protoSeen[fn] = true
    local api = (debug and debug.getprotos) or getprotos
    if type(api) ~= "function" then return end
    -- true = hanya closure yang sedang hidup (punya upvalue); tanpa itu hasilnya tidak bisa dipanggil
    local ok, protos = pcall(api, fn, true)
    if not ok or type(protos) ~= "table" then return end
    for _, proto in pairs(protos) do
        if type(proto) == "function" then
            Anim.consider(proto)
            if Refs.SetTile and Refs.Punch then return end
            Anim.openProtos(proto, depth + 1)
        end
    end
end

-- World dan inventori kadang hanya bisa dicapai dari closure game, termasuk
-- pada executor yang mengembalikan fungsi saja dari getgc.
function Anim.walkRefs(roots, limit)
    local queue, seen = {}, {}
    local function push(value)
        local kind = type(value)
        if #queue < limit and (kind == "function" or kind == "table") and not seen[value] then
            seen[value] = true
            queue[#queue + 1] = value
        end
    end
    for _, root in ipairs(roots) do push(root) end
    local fields = { "World", "world", "currentWorld", "activeWorld", "inventory", "inv", "controller", "state",
        "WorldMenu", "worldMenu", "menu", "input" }
    local budget = { next = os.clock() + 0.0015 }
    local index = 1
    while index <= #queue and alive() do
        local value = queue[index]
        Anim.consider(value)
        if Refs.Inv and Refs.World and Refs.Punch and Refs.SetTile and Refs.State and Refs.Menu
            and (Refs.MovementMenu or Session.MovementMenu) then break end
        if type(value) == "function" then
            if isGameFn(value) then
                for _, upvalue in pairs(getUpvalues(value)) do push(upvalue) end
            end
        elseif value ~= ItemDB and value ~= Session.ItemDBSource and value ~= InventoryModule then
            for _, key in ipairs(fields) do push(rawget(value, key)) end
            local checked = 0
            for _, member in pairs(value) do
                if type(member) == "function" then push(member) end
                checked += 1
                if checked >= 256 or #queue >= limit then break end
            end
        end
        Session.scanStep(budget, index)
        index += 1
    end
    return math.min(index, #queue)
end

local function findRefs()
    -- Reconnect sudah mengosongkan referensi lama. Pertahankan hasil koneksi input aktif.
    Refs.ScanCount, Refs.ScanError = 0, nil
    Refs.RuntimeReadable = nil
    local filter = filtergc or filter_gc
    if not Refs.World and type(filter) == "function" then
        local ok, worlds = Session.nativeFilter("World")
        if ok and type(worlds) == "table" then
            for _, world in pairs(worlds) do
                if type(world) == "table" then Anim.consider(world) end
                if Refs.World then break end
            end
        end
    end
    if Refs.World and Refs.Inv and Refs.SetTile and Refs.State and Refs.Punch
        and Refs.Menu and Refs.Gems and Refs.Hud and Refs.Others
        and (Refs.MovementMenu or Session.MovementMenu) then return true end
    local objects, reason, readable = Session.runtimeObjects()
    Refs.RuntimeReadable = readable == true
    if not objects then
        Refs.ScanError = reason
        return Refs.World ~= nil, Refs.ScanError
    end
    if not readable then
        Refs.ScanError = "getgc tidak mengembalikan tabel atau fungsi"
        return Refs.World ~= nil, Refs.ScanError
    end
    -- Hasil getgc executor dapat berlubang atau memakai key non-urutan.
    -- ipairs berhenti di lubang pertama dan melewatkan objek yang masih valid.
    local roots = {}
    local budget = { next = os.clock() + 0.0015 }
    for _, v in pairs(objects) do
        if not alive() then return false end
        Refs.ScanCount += 1
        Anim.consider(v)
        if Refs.World and Refs.Inv and Refs.SetTile and Refs.State and Refs.Punch
            and Refs.Menu and Refs.Gems and Refs.Hud and Refs.Others
            and (Refs.MovementMenu or Session.MovementMenu) then break end
        if (not Refs.World or not Refs.Inv or not (Refs.MovementMenu or Session.MovementMenu))
            and type(v) == "function" and #roots < 1100 and isGameFn(v) then
            roots[#roots + 1] = v
        end
        Session.scanStep(budget, Refs.ScanCount)
    end
    -- Cadangan pukul: handler input game (PUNCH_EVERY + nextAction) menyimpan fungsi pukul sebagai upvalue.
    if not Refs.Punch then
        local step = { next = os.clock() + 0.0015 }
        local n = 0
        for _, v in pairs(objects) do
            if not alive() then return false end
            n += 1
            if type(v) == "function" and isGameFn(v) then
                local hasEvery, hasNext = false, false
                for _, c in pairs(getconsts(v)) do
                    if c == "PUNCH_EVERY" then hasEvery = true elseif c == "nextAction" then hasNext = true end
                end
                if hasEvery and hasNext then
                    for _, u in pairs(getUpvalues(v)) do
                        if type(u) == "function" and isPunchFn(u) and Anim.callableWith(u, 2) then
                            Refs.Punch = u
                            break
                        end
                    end
                end
            end
            if Refs.Punch then break end
            Session.scanStep(step, n)
        end
    end
    if not Refs.World or not Refs.Inv or not (Refs.MovementMenu or Session.MovementMenu) then
        local actions = {}
        if Refs.Punch then actions[#actions + 1] = Refs.Punch end
        if Refs.SetTile then actions[#actions + 1] = Refs.SetTile end
        Anim.walkRefs(actions, 300)
        if not Refs.World or not Refs.Inv or not (Refs.MovementMenu or Session.MovementMenu) then
            Anim.walkRefs(roots, 2400)
        end
    end
    return Refs.World ~= nil
end

local function refsText()
    return "ItemDB: " .. (Session.ItemDBSource and "OK" or "TIDAK")
        .. " | World: " .. (Refs.World and "OK" or "TIDAK")
        .. " | " .. I18N.T("Kontrol gerak") .. ": " .. (Session.MovementReady and "OK" or "TIDAK")
        .. " | Inventori: " .. (Refs.Inv and "OK" or "TIDAK")
        .. " | setTile: " .. (Refs.SetTile and "OK" or "cadangan")
        .. " | Posisi: " .. (Refs.State and "OK" or "cadangan")
        .. " | Pukul: " .. (Refs.Punch and "OK" or (Refs.Wrapper and "TIDAK (hanya pembungkus)" or "TIDAK"))
        .. " | Drop: " .. (Drops.list and "OK" or "TIDAK")
        .. " | Pemain: " .. (Refs.Others and "OK" or "TIDAK")
        .. " | Animasi: " .. (Anim.fn and "OK" or "TIDAK")
end

---------------------------------------------------------------------
-- ITEM & INVENTORI
---------------------------------------------------------------------
local function itemName(id)
    local it = ItemDB[id]
    return (it and it.name) or ("Item #" .. tostring(id))
end

local function invCount(id)
    local inv = Refs.Inv or Session.InvKeep -- InvKeep: referensi lama selama pencarian ulang (jangan terbaca 0)
    if not inv then return 0 end
    local ok, n = pcall(function() return inv:count(id) end)
    return ok and n or 0
end



Session.InvFixAt = -math.huge
function Session.rebindInv(why, force)
    if not force and os.clock() - Session.InvFixAt < 5 then return false end
    Session.InvFixAt = os.clock()
    local old = Refs.Inv
    Session.InvKeep, Refs.Inv = old, nil
    pcall(Anim.quickRefs)
    if not Refs.Inv then Refs.Inv = old end
    Session.InvKeep = nil
    return Refs.Inv ~= old
end

local function tileAt(layer, x, y)
    local w = Refs.World
    if not w or x < 0 or y < 0 or x >= w.w or y >= w.h then return nil end
    local grid = w[layer]
    local row = grid and grid[y]
    return row and (row[x] or 0) or nil
end

local function getView()
    local gg = PlayerGui:FindFirstChild("GameGui")
    local cam = gg and gg:FindFirstChild("World") and gg.World:FindFirstChild("Camera")
    local tiles = cam and cam:FindFirstChild("Tiles")
    local pv = cam and cam:FindFirstChild("PlayerView")
    if not (tiles and pv) then return nil end
    local sample = tiles:FindFirstChildWhichIsA("ImageLabel")
    if not sample or sample.AbsoluteSize.X <= 0 then return nil end
    return { tiles = tiles, pv = pv, ts = sample.AbsoluteSize.X }
end

local function getPlayerTile()
    if Refs.State then
        local ok, s = pcall(Refs.State)
        if ok and type(s) == "table" and type(s.x) == "number" then
            if s.active == false then return nil end
            return math.floor(s.x), math.floor(s.y - 0.475)
        end
    end
    local v = getView()
    if not v then return nil end
    local center = v.pv.AbsolutePosition + v.pv.AbsoluteSize / 2
    local rel = center - v.tiles.AbsolutePosition
    return math.floor(rel.X / v.ts), math.floor(rel.Y / v.ts)
end

local TakeDropRemote = WorldRemotes and WorldRemotes:FindFirstChild("TakeDrop") -- game lama saja

-- Fungsi tangan game dipanggil dari fungsi gambar yang terhubung ke RenderStepped:
-- cukup periksa upvalue fungsi-fungsi itu (jauh lebih ringan dari scan getgc).
-- Game versi baru: aimArm tidak punya upvalue "aksi terakhir". Tabel game (punya world, trees,
-- aimArm, action, ...) dipegang fungsi World (treeLook dst.). Aksi tangan = field action di tabel itu:
-- { t = os.clock(), x, y, facing, kind = "punch" | "build" }.
function Anim.findGameTbl()
    local w = Refs.World
    if not w or not getUpvalues then return false end
    local gt = Refs.GameTbl
    if not (gt and rawequal(rawget(gt, "world"), w)) then
        gt = nil
        for _, name in ipairs({ "treeLook", "tileChanged", "punchFire", "punchEvent", "remoteHit", "useItem", "heldPoint", "treeFruit" }) do
            local f = rawget(w, name)
            if type(f) == "function" then
                for _, u in pairs(getUpvalues(f)) do
                    if type(u) == "table" and u ~= w and rawequal(rawget(u, "world"), w)
                        and (type(rawget(u, "aimArm")) == "function" or type(rawget(u, "trees")) == "table") then
                        gt = u
                        break
                    end
                end
            end
            if gt then break end
        end
        Refs.GameTbl = gt
    end
    if not gt then return false end
    local arm = rawget(gt, "aimArm")
    if type(arm) == "function" then
        Refs.Arm, Anim.fn, Anim.tbl = arm, arm, gt
        return true
    end
    return false
end

function Anim.findFast()
    if Anim.fn then return true end
    local okG, foundG = pcall(Anim.findGameTbl)
    if okG and foundG then return true end
    if not getconnections then return false end
    for _, name in ipairs({ "RenderStepped", "Heartbeat", "PreRender", "Stepped" }) do
        local okS, sig = pcall(function() return RunService[name] end)
        if okS and sig then
            local ok, conns = pcall(getconnections, sig)
            if ok and type(conns) == "table" then
                for _, c in pairs(conns) do
                    local okf, fn = pcall(Session.connectionFunction, c)
                    if okf and type(fn) == "function" then
                        for _, u in pairs(getUpvalues(fn)) do
                            if type(u) == "function" and Anim.isArmFn(u) then
                                Refs.Arm = u
                                return Anim.bind(u)
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

-- Prioritaskan closure dari koneksi aktif agar world lama di heap tidak terpilih.
function Anim.quickRefs()
    if type(getconnections) ~= "function" then return false end
    local roots = {}
    local function readSignal(signal)
        local ok, connections = pcall(getconnections, signal)
        if ok and type(connections) == "table" then
            for _, connection in pairs(connections) do
                local read, fn = pcall(Session.connectionFunction, connection)
                if read and type(fn) == "function" and isGameFn(fn) then roots[#roots + 1] = fn end
            end
        end
    end
    for _, entry in ipairs({
        { RunService, { "RenderStepped", "Heartbeat", "PreRender", "Stepped" } },
        { UserInputService, { "InputBegan", "InputEnded", "TouchTap" } },
    }) do
        for _, name in ipairs(entry[2]) do
            local okS, sig = pcall(function() return entry[1][name] end)
            if okS and sig then readSignal(sig) end
        end
    end
    Refs.ConnectionCount = Anim.walkRefs(roots, 900)
    if not Refs.World or not (Refs.MovementMenu or Session.MovementMenu) then
        table.clear(roots)
        -- game baru: folder remote diberi nama acak, jadi semua folder di ReplicatedStorage diperiksa
        local folders = { ReplicatedStorage }
        for _, child in ipairs(ReplicatedStorage:GetChildren()) do
            if child:IsA("Folder") and child.Name ~= "AdminRemotes" then folders[#folders + 1] = child end
        end
        for _, folder in ipairs(folders) do
            if folder then
                for _, remote in ipairs(folder:GetChildren()) do
                    if remote:IsA("RemoteEvent") or remote:IsA("UnreliableRemoteEvent") then
                        readSignal(remote.OnClientEvent)
                    end
                end
            end
        end
        Refs.ConnectionCount += Anim.walkRefs(roots, 900)
    end
    return Refs.Inv ~= nil
end

-- Cek apakah tabel ini daftar drop game
local function isDropList(t)
    if type(t) ~= "table" or t == Refs.World then return false end
    local first = rawget(t, 1)
    if first == nil then return next(t) == nil end
    return type(first) == "table" and rawget(first, "uid") ~= nil and rawget(first, "frame") ~= nil
end

-- deep = true: boleh pakai getgc (berat, bisa bikin lag / crash di HP) -> hanya dari tombol "Hubungkan ke game"
local function findDropRefs(deep)
    -- 0) fungsi game World.dropList(): daftar drop yang sama untuk semua world (paling ringan)
    local w0 = Refs.World
    local dl = w0 and rawget(w0, "dropList")
    if type(dl) == "function" then
        local okl, l = pcall(dl)
        if okl and isDropList(l) then
            if Drops.list ~= l then Drops.update = nil end
            Drops.list = l
            -- v5.9.0: fungsi update (kurangi / hapus drop) juga wajib dicari. Dulu langsung
            -- return di sini, jadi Drops.update kosong -> drop hasil mode Remote tidak dihapus.
            if not Drops.update then Drops.findUpdate() end
            return true
        end
    end
    if Drops.list and not deep then return true end -- yang lama masih dipakai
    Drops.list, Drops.update = nil, nil
    -- 1) dari fungsi World.dropTaken (isinya: daftar drop + fungsi update)
    local wd = Refs.World and rawget(Refs.World, "dropTaken")
    if type(wd) == "function" then
        for _, u in pairs(getUpvalues(wd)) do
            if not Drops.list and isDropList(u) then
                Drops.list = u
            elseif not Drops.update and type(u) == "function" then
                Drops.update = u
            end
        end
    end
    -- 2) dari handler DropTaken game
    local ev = WorldRemotes and WorldRemotes:FindFirstChild("DropTaken")
    if not Drops.list and ev and getconnections then
        local ok, conns = pcall(getconnections, ev.OnClientEvent)
        if ok and type(conns) == "table" then
            for _, c in pairs(conns) do
                local okf, fn = pcall(Session.connectionFunction, c)
                if okf and type(fn) == "function" then
                    for _, u in pairs(getUpvalues(fn)) do
                        if not Drops.list and isDropList(u) then
                            Drops.list = u
                        elseif not Drops.update and type(u) == "function" then
                            Drops.update = u
                        end
                    end
                end
                if Drops.list then break end
            end
        end
    end
    -- 3) cadangan: cari lewat getgc (hanya kalau diminta: berat)
    if not Drops.list and deep and type(getgc) == "function" then
        local ok, objects = pcall(Session.runtimeObjects)
        for _, v in pairs(ok and type(objects) == "table" and objects or {}) do
            if type(v) == "table" then
                local e = rawget(v, 1)
                if type(e) == "table" and rawget(e, "uid") ~= nil and rawget(e, "frame") ~= nil
                    and rawget(e, "born") ~= nil then
                    Drops.list = v
                    break
                end
            end
        end
    end
    return Drops.list ~= nil
end

-- Cari fungsi game yang mengurangi / menghapus drop (dipakai World.dropTaken).
-- Ciri: upvalue World.dropTaken, dan fungsi itu sendiri memegang daftar drop yang sama.
function Drops.findUpdate()
    local w, list = Refs.World, Drops.list
    local wd = w and rawget(w, "dropTaken")
    if type(wd) ~= "function" or not list then return false end
    for _, u in pairs(getUpvalues(wd)) do
        if type(u) == "function" then
            for _, uu in pairs(getUpvalues(u)) do
                if rawequal(uu, list) then
                    Drops.update = u
                    return true
                end
            end
        end
    end
    return false
end

-- Terapkan hasil ambil drop ke tampilan, sama seperti game:
--   sisa > 0 -> angka drop dikurangi; sisa 0 -> keluar dari daftar + frame dihapus.
-- Tanpa ini, loop gambar game menampilkan drop lagi (flown di-reset saat badan tidak menyentuh).
function Drops.applyTaken(d, left)
    local list = Drops.list
    if not list or not table.find(list, d) then return end
    if not Drops.update then Drops.findUpdate() end
    if Drops.update then
        local ok = pcall(Drops.update, d, left)
        if ok then
            if left > 0 then
                d.flown = nil
                if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = not d.culled end) end
            end
            return
        end
    end
    -- cadangan manual (fungsi game tidak ketemu)
    d.n = left
    if left > 0 then
        pcall(function()
            if d.setGem then d.setGem(left) elseif d.count then d.count:set(left > 1 and tostring(left) or "") end
        end)
        d.flown = nil
        if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = not d.culled end) end
    else
        local i = table.find(list, d)
        if i then table.remove(list, i) end
        if typeof(d.frame) == "Instance" then pcall(function() d.frame:Destroy() end) end
    end
end

function AutoDrop.isProtected(d)
    local world = Refs.World
    if not world then return false end
    local key = d.uid or d
    for _, zone in ipairs(AutoDrop.Zones) do
        if zone.lazy and zone.before and AutoDrop.track and zone.world == world.name and zone.id == d.id then
            pcall(AutoDrop.track, zone, os.clock() - (zone.at or 0) > 6)
        end
        if zone.world == world.name and zone.grid == world.fg and zone.id == d.id and zone.piles[key] then
            return true
        end
    end
    return false
end


local function takeDrop(d)
    if AutoDrop.isProtected(d) then return false end
    local worldTake = Refs.World and rawget(Refs.World, "takeDrop")
    if type(worldTake) ~= "function" and not TakeDropRemote then return false end
    if d.taking or d.pending or d.display or (d.n or 0) <= 0 then return false end
    -- drop yang kamu buang sendiri belum boleh dipungut lagi (aturan game), kecuali gems
    if d.armed == false and d.id ~= 112 then return false end
    local now = os.clock()
    if DropFailUntil[d.uid] and now < DropFailUntil[d.uid] then return false end

    local amount = d.n
    if d.id ~= 112 and Refs.Inv then -- 112 = gems, tidak makan slot
        local okr, room = pcall(Refs.Inv.room, Refs.Inv, d.id)
        if okr and type(room) == "number" then amount = math.min(amount, room) end
    end
    if amount <= 0 then -- inventori penuh: coba lagi 1 detik lagi
        DropFailUntil[d.uid] = now + 1
        return false
    end

    d.taking = true -- cegah diambil dobel
    -- langsung hilang dari layar selama menunggu jawaban server.
    -- Tidak pakai d.flown: loop gambar game me-reset flown + memunculkan drop lagi
    -- tiap frame kalau badan tidak menyentuhnya (mode Remote = ambil dari jauh).
    if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = false end) end
    local ok, taken
    if type(worldTake) == "function" then
        ok, taken = pcall(worldTake, d.uid, amount) -- cara game baru
    else
        ok, taken = pcall(TakeDropRemote.InvokeServer, TakeDropRemote, d.uid, amount)
    end
    d.taking = false

    if not (ok and type(taken) == "number" and taken > 0) then
        d.refused = os.clock() -- tanda ditolak, sama seperti game
        d.failN = (d.failN or 0) + 1
        DropFailUntil[d.uid] = os.clock() + math.min(0.15, 0.03 + 0.02 * d.failN) -- 0.05, 0.07, 0.09.. detik (maks 0.15 dtk)
        d.flown = nil
        if typeof(d.frame) == "Instance" then pcall(function() d.frame.Visible = not d.culled end) end
        return false
    end
    DropFailUntil[d.uid] = nil

    if d.id == 112 then
        if Refs.Gems then pcall(Refs.Gems.addGems, taken) end
    elseif Refs.Inv then
        pcall(function() Refs.Inv:add(d.id, taken) end)
    end
    Drops.applyTaken(d, math.max(0, (d.n or 0) - taken)) -- kurangi / hapus drop seperti game
    return true
end
Drops.takeDrop = takeDrop

local function waitNearDrops(maxSec)
    local list = Drops.list
    if not list then return end
    task.wait(0.15) -- drop baru muncul sedikit terlambat
    local t0 = os.clock()
    while os.clock() - t0 < maxSec and alive() do
        local ok, s = false, nil
        if Refs.State then ok, s = pcall(Refs.State) end
        if not (ok and type(s) == "table" and type(s.x) == "number") then return end
        local cx, cy = s.x, s.y - 0.475
        local busy = false
        for _, d in ipairs(list) do
            -- sama dengan aturan game: < 0.6 tile mendatar & setinggi badan (kaki s.y, kepala s.y - 0.95)
            if type(d) == "table" and type(d.x) == "number" and (d.n or 0) > 0
                and math.abs(d.x - s.x) < 0.6 and d.y + 0.3 > s.y - 0.95 and d.y - 0.3 < s.y then
                local room = true
                if d.id ~= 112 and Refs.Inv then -- inventori penuh: tidak akan terpungut
                    local okr, r = pcall(function() return Refs.Inv:room(d.id) end)
                    if okr and type(r) == "number" and r <= 0 then room = false end
                end
                if room then
                    busy = true
                    break
                end
            end
        end
        if not busy then return end
        task.wait(0.05)
    end
end


local OrigIsDown = nil
local function isDownWrapper(saved, key, ...)
    if AutoInput.active then
        if key == "keyLeft" then return AutoInput.left end
        if key == "keyRight" then return AutoInput.right end
        if key == "keyJump" then return AutoInput.jump end
        if key == "keyDown" then return AutoInput.down end
    end
    return OrigIsDown(saved, key, ...)
end

function Session.tryMovementMenu(menu)
    if type(menu) ~= "table" then return false end
    local original = rawget(menu, "isDown")
    if original == isDownWrapper then return Session.MovementMenu == menu and OrigIsDown ~= nil end
    if type(original) ~= "function" then return false end
    local ok, reason = pcall(rawset, menu, "isDown", isDownWrapper)
    if not ok then
        warn("[SlowBox] Kontrol gerak tidak bisa dihubungkan: " .. tostring(reason))
        return false
    end
    local previous = Session.MovementMenu
    if previous and previous ~= menu and rawget(previous, "isDown") == isDownWrapper then
        pcall(rawset, previous, "isDown", OrigIsDown)
    end
    Session.MovementMenu, OrigIsDown = menu, original
    Session.MovementReady = true
    MenuModule, MenuModOk = menu, true
    return true
end

function Session.bindMovement(retry, deep)
    if Session.tryMovementMenu(Refs.MovementMenu) then return true end
    if Session.tryMovementMenu(Session.MovementMenu or MenuModule) then return true end
    if not retry then return false end
    pcall(Anim.quickRefs)
    if Session.tryMovementMenu(Refs.MovementMenu) then return true end
    if Session.tryMovementMenu(Session.resolveMovement()) then return true end
    if deep then
        pcall(findRefs)
        if Session.tryMovementMenu(Refs.MovementMenu) then return true end
    end
    return false
end
Session.bindMovement()

function Session.scheduleMovementRetry()
    if OrigIsDown or Session.MovementRetry then return end
    Session.MovementRetry = true
    task.spawn(function()
        for _, delay in ipairs({ 1, 2, 4 }) do
            task.wait(delay)
            if not alive() or OrigIsDown then break end
            if not Session.Connecting then Session.bindMovement(true) end
            if OrigIsDown then
                break
            end
        end
        Session.MovementRetry = false
    end)
end

do (function()
local floor, abs = math.floor, math.abs
local Move = {}
local BadEdge = {}
local Reach = nil
local function autoOn()
    if not alive() then return false end
    if Move.HomingLive and not Move.HomingLive() then return false end
    if Move.FetchLive and not Move.FetchLive() then return false end
    return Move.Homing or Move.Fetching or AutoInput.active
end
local function setMoveStatus(text) Move.Status = text end

local function hudRange(name, def)
    local f = Refs.Hud and Refs.Hud[name]
    if type(f) == "function" then
        local ok, r = pcall(f)
        if ok and type(r) == "number" and r > 0 then return r end
    end
    return def
end

local function punchReach() return hudRange("punchRange", 2.5) end
local function buildReach() return hudRange("buildRange", 2.5) end

local function playerState()
    if not Refs.State then return nil end
    local ok, s = pcall(Refs.State)
    if ok and type(s) == "table" and type(s.x) == "number" and type(s.y) == "number" and s.active ~= false then
        return s
    end
    return nil
end

local function fgIdAt(x, y)
    local w = Refs.World
    local row = w and w.fg[y]
    return (row and row[x]) or 0
end

local function fgItemAt(x, y)
    local id = fgIdAt(x, y)
    if id ~= 0 then return ItemDB[id] end
    return nil
end

-- Tile padat? (sama dengan cek tabrakan game)
local function solidAt(x, y)
    local w = Refs.World
    if not w then return true end
    if x < 0 or x >= w.w or y >= w.h then return true end
    if y < 0 then return false end
    local it = fgItemAt(x, y)
    if not it then return false end
    if it.combiner then
        local ok, shut = pcall(w.combinerShut, x, y)
        return (not ok) or (shut and true or false)
    end
    if it.vip then -- pintu VIP: padat kalau kamu tidak punya akses
        local ok, may = pcall(w.vipMay, x, y)
        return not (ok and may)
    end
    if it.entrance then
        local sw = w.switches and w.switches[y * w.w + x]
        if it.gate then
            return not (sw and sw.off == true)
        end
        if sw and sw.public then return false end
        local ok, may = pcall(function() return w.areas.mayBuild(w.lock, x, y) end)
        return not (ok and may)
    end
    return it.solid and true or false
end

-- Tile berbahaya (lava, duri, laser)
Auto.HazardCache = setmetatable({}, { __mode = "k" })
function Auto.isHazardItem(it)
    if type(it) ~= "table" then return false end
    local v = Auto.HazardCache[it]
    if v == nil then
        local n = type(it.name) == "string" and it.name:lower() or ""
        -- block batu / bata bermotif merah (lava rock, magma rock, dll) hanya hiasan, bisa dipijak: bukan lava
        local rockLike = it.solid and (n:find("rock", 1, true) or n:find("stone", 1, true) or n:find("brick", 1, true)
            or n:find("basalt", 1, true) or n:find("magma", 1, true) or n:find("obsidian", 1, true)
            or n:find("cobble", 1, true) or n:find("wall", 1, true) or n:find("block", 1, true)) and true or false
        if rockLike and not it.laser then
            v = false
        else
            v = (it.deadly or it.hurts or it.laser) and true or false
            if not v and n ~= "" then
                -- item bernama lava tapi flag-nya tidak terisi tetap dianggap berbahaya
                if (n == "lava" or n:find("^lava ") or n:find(" lava$")) and not n:find("lamp", 1, true) then v = true end
            end
        end
        Auto.HazardCache[it] = v
    end
    return v
end

local function hazardAt(x, y)
    return Auto.isHazardItem(fgItemAt(x, y))
end

local function platformAt(x, y)
    local it = fgItemAt(x, y)
    return it ~= nil and it.platform and true or false
end

local function openAt(x, y)
    return not solidAt(x, y) and not hazardAt(x, y)
end

-- Ada pijakan aman di bawah tile ini?
local function realSupport(x, y)
    return not hazardAt(x, y + 1) and (solidAt(x, y + 1) or platformAt(x, y + 1))
end

function Move.los(nx, ny, tx, ty)
    if ty - ny >= 2 then
        for y = ny + 1, ty - 1 do
            if solidAt(tx, y) then return false end
        end
    elseif ny - ty >= 2 then
        for y = ty + 1, ny - 1 do
            if solidAt(tx, y) then return false end
        end
    end
    return true
end

-- Tile masuk jangkauan? (bentuk kotak di sekitar badan)
local function stateReaches(s, tx, ty, R)
    return abs(tx + 0.5 - s.x) <= R and abs(ty + 0.5 - (s.y - 0.475)) <= R
end


local function startNode(s)
    local ny = floor(s.y - 0.475)
    local nx = floor(s.x)
    if realSupport(nx, ny) then return nx, ny end
    local a, b = floor(s.x - 0.3), floor(s.x + 0.3 - 0.0001)
    for _, c in ipairs({ a, b }) do
        if c ~= nx and realSupport(c, ny) then return c, ny end
    end
    return nx, ny
end

-- ---------- Antrian prioritas untuk A* ----------
local function heapPush(hf, hi, n, f, i)
    n += 1
    local k = n
    while k > 1 do
        local p = k // 2
        if hf[p] <= f then break end
        hf[k], hi[k] = hf[p], hi[p]
        k = p
    end
    hf[k], hi[k] = f, i
    return n
end

local function heapPop(hf, hi, n)
    local top = hi[1]
    local lf, li = hf[n], hi[n]
    hf[n], hi[n] = nil, nil
    n -= 1
    if n > 0 then
        local k = 1
        while true do
            local c = k * 2
            if c > n then break end
            if c < n and hf[c + 1] < hf[c] then c += 1 end
            if lf <= hf[c] then break end
            hf[k], hi[k] = hf[c], hi[c]
            k = c
        end
        hf[k], hi[k] = lf, li
    end
    return top, n
end

-- ---------- A* ----------
-- Cari jalan termurah ke tempat yang bisa memukul salah satu target.
-- Langkah yang bisa dipakai:
--   walk   : geser 1 tile (+ taruh block kalau perlu)
--   fall   : jalan ke pinggir lalu jatuh
--   jump   : lompat naik 1-3 tile
--   gap    : lompati lubang 1-2 tile
--   stair  : tangga lahan: lompat naik 2 lewat lubang ke lorong setinggi 1 tile
--   pillar : lompat lalu taruh block di bawah kaki (naik 1)
local MAX_EXPAND = 8000

local function reachOffsets(R)
    return floor(R), math.ceil(-R + 0.025), floor(R + 0.025)
end

function Auto.astarCore(sx, sy, goals, _gx, _gy, R, route)
    local w = Refs.World
    if not w then return nil, false, {} end
    local W, H = w.w, w.h
    local edgeFailures = goals.badEdges or (route and route.badEdges) or BadEdge
    local canContinue = goals.live or (route and route.live) or autoOn
    local grid, worldName = w.fg, w.name
    local WH = W * H
    local dxm, dyLo, dyHi = reachOffsets(R)
    local oC, sC = {}, {}

    local function open(x, y)
        if x < 0 or x >= W or y >= H then return false end
        if y < 0 then return true end
        local i = y * W + x
        local v = oC[i]
        if v == nil then
            v = openAt(x, y)
            oC[i] = v
        end
        return v
    end

    -- Batas pijakan di bagian atas dunia.
    -- kalau baris di bawahnya padat. Dulu y<0 dianggap tidak ada pijakan sehingga baris itu "tidak terjangkau".
    local minSupY = 0
    local function sup(x, y)
        if x < 0 or x >= W or y < minSupY or y >= H then return false end
        local i = y * W + x
        local v = sC[i]
        if v == nil then
            v = realSupport(x, y)
            sC[i] = v
        end
        return v
    end

    local minX, maxX, minY, maxY = W, -1, H, -1
    for index, wanted in pairs(goals) do
        if type(index) == "number" and wanted then
            local x, y = index % W, index // W
            minX, maxX = math.min(minX, x - dxm), math.max(maxX, x + dxm)
            minY, maxY = math.min(minY, y - dyHi), math.max(maxY, y - dyLo)
        end
    end
    if maxX < minX then return nil, false, {} end
    local function h(x, y)
        local dx = math.max(minX - x, x - maxX, 0)
        local dy = math.max(0.5 * (minY - y), 1.5 * (y - maxY), 0)
        -- Satu lompatan / jatuhan bisa menempuh kedua sumbu sekaligus.
        return math.max(dx, dy)
    end

    local function isGoal(nx, ny)
        if route and not route.point(nx, ny) then return 0 end
        -- Batas ketinggian tujuan opsional.
        if goals.maxY and ny > goals.maxY then return 0 end
        local count = 0
        for ty = ny + dyLo, ny + dyHi do
            if ty >= 0 and ty < H then
                local base = ty * W
                for tx = nx - dxm, nx + dxm do
                    -- jangan berdiri tepat di atas target (noSelf: juga jangan di dalam tile target)
                    if tx >= 0 and tx < W and goals[base + tx] and not (tx == nx and ty == ny + 1)
                        and not (goals.noSelf and tx == nx and ty == ny)
                        and not (goals.startState and nx == sx and ny == sy and not stateReaches(goals.startState, tx, ty, R))
                        and not (goals.los and ty - ny >= 2 and not open(tx, ny + 1))
                        and not (goals.los and ny - ty >= 2 and not open(tx, ny - 1)) then
                        if not goals.preferBatch then return 1 end
                        count += 1
                    end
                end
            end
        end
        return count
    end

    local ex, ey, ek, ec, eb = {}, {}, {}, {}, {}
    local n, fromX, fromY = 0, sx, sy
    local function add(x, y, kind, cost, build)
        if route and not route.edge(fromX, fromY, x, y, kind) then return end
        if y < 0 then cost += 6 end -- berdiri di atas dunia: jalan terakhir, dipakai kalau baris atas tidak terjangkau dari bawah
        n += 1
        ex[n], ey[n], ek[n], ec[n], eb[n] = x, y, kind, cost, build
    end

    local function expand(x, y)
        n = 0
        fromX, fromY = x, y
        -- Platform bisa dilewati dari bawah. Tangga di ujung lahan sering
        -- memerlukan lompat lurus pada kolom yang sama sebelum berbelok.
        -- NAIK lewat platform: cukup tekan ATAS (lompat lurus di kolom yang sama, tembus dari bawah) -> biaya murah
        -- supaya selalu dipilih dibanding lompat samping / tangga. Turun TIDAK diubah (lewat ujung baris, lihat bawah).
        for dy = 1, 3 do
            if not open(x, y - dy) then break end
            if sup(x, y - dy) and open(x, y - dy - 1) then
                local viaPlat = platformAt(x, y - dy + 1)
                add(x, y - dy, "jump", viaPlat and (1 + 0.5 * dy) or (2 + 1.5 * dy), false)
            end
        end
        -- Platform = lantai biasa seperti dirt. Turun TIDAK menahan tombol bawah: karakter jalan ke kiri / kanan
        -- sampai ujung platform lalu jatuh (jalur "fall" di bawah).
        for s = -1, 1, 2 do
            local ax = x + s
            if open(ax, y) then
                if sup(ax, y) then
                    add(ax, y, "walk", 1, false)
                else
                    -- jatuh sampai ketemu pijakan
                    local fy = y + 1
                    while fy < H and fy - y <= 40 and open(ax, fy) and not sup(ax, fy) do
                        fy += 1
                    end
                    if fy < H and open(ax, fy) and sup(ax, fy) then
                        add(ax, fy, "fall", 1.5 + 0.5 * (fy - y), false)
                    end
                    -- turun ke platform di bawah lewat ujung baris (Plat / Kosong / Plat): lompat keluar ujung lalu
                    -- balik arah di udara, mendarat di platform bawah pada kolom yang sama (platform bisa ditembus dari samping)
                    if platformAt(x, y + 1) and open(ax, y - 1) and open(ax, y + 1) then
                        for ty = y + 2, y + 8 do
                            if not (open(x, ty) and open(ax, ty)) then break end
                            if sup(x, ty) then
                                add(x, ty, "hop", 3 + 0.5 * (ty - y), false)
                                break
                            end
                        end
                    end
                    -- lompati lubang 1-2 tile
                    if open(x, y - 1) and open(x, y - 2) then
                        for dist = 2, 3 do
                            local mx = x + (dist - 1) * s
                            if not (open(mx, y) and open(mx, y - 1) and open(mx, y - 2)) then break end
                            if dist == 3 and sup(mx, y) then break end
                            local bx = x + dist * s
                            if open(bx, y - 1) and open(bx, y - 2) then
                                for k = 0, 2 do
                                    if not open(bx, y + k) then break end
                                    if sup(bx, y + k) then
                                        add(bx, y + k, "gap", dist + 1 + 0.5 * k, false)
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
            end
            -- lompat naik (atas kepala harus kosong)
            for dy = 1, 3 do
                if not open(x, y - dy) then break end
                if open(x, y - dy - 1) and open(ax, y - dy) and sup(ax, y - dy) and open(ax, y - dy - 1) then
                    add(ax, y - dy, "jump", 2 + 1.5 * dy, false)
                end
            end
            -- tangga lahan: naik 1-2 tile ke lorong setinggi 1 tile (atapnya pas di atas kepala,
            -- jadi lompat biasa tidak muat). Rapat ke dinding, lompat, geser masuk di puncak.
            for dy = 1, 3 do
                -- dy = 3: lorong paling atas (setinggi 1 tile, beratap block) dari lorong di bawahnya
                if open(x, y - 1) and (dy < 2 or open(x, y - 2)) and (dy < 3 or open(x, y - 3))
                    and open(ax, y - dy) and sup(ax, y - dy)
                    and not (open(x, y - dy - 1) and open(ax, y - dy - 1)) then
                    add(ax, y - dy, "stair", 3 + 1.5 * dy, false)
                end
            end
        end
        return n
    end

    local startI = sy * W + sx
    local g, came, kind, buildOf, closed = { [startI] = 0 }, {}, {}, {}, {}
    local function makePath(cur)
        local path, i = {}, cur
        while i ~= startI do
            local p = came[i]
            path[#path + 1] = { fx = p % W, fy = p // W, x = i % W, y = i // W,
                kind = kind[i], build = buildOf[i], key = p * WH + i }
            i = p
        end
        for left = 1, #path // 2 do
            local right = #path - left + 1
            path[left], path[right] = path[right], path[left]
        end
        return path
    end
    local hf, hi, hn = {}, {}, 0
    hn = heapPush(hf, hi, hn, h(sx, sy), startI)
    local expanded = 0
    local now = os.clock()
    local nextSlice, popped = now + 0.0015, 0
    local bestGoal, bestCount, bestCost, costLimit = nil, 0, math.huge, nil

    while hn > 0 do
        if costLimit and hf[1] > costLimit then break end
        popped += 1
        -- Biaya satu titik berbeda-beda (collision, lock, dan lompatan).
        -- Batasi waktu CPU, bukan menunggu 400 titik selesai sekaligus.
        if popped % 8 == 0 and os.clock() >= nextSlice then
            task.wait()
            if not canContinue() or Refs.World ~= w or w.fg ~= grid or w.name ~= worldName then return nil, false, closed end
            nextSlice = os.clock() + 0.0015
        end
        local cur
        cur, hn = heapPop(hf, hi, hn)
        if not closed[cur] and (not costLimit or g[cur] <= costLimit) then
            closed[cur] = true
            local cx, cy = cur % W, cur // W
            local count = isGoal(cx, cy)
            if count > 0 then
                if not goals.preferBatch or count >= (goals.targetCount or 1) then return makePath(cur), false, closed end
                if count > bestCount or (count == bestCount and g[cur] < bestCost) then
                    bestGoal, bestCount, bestCost = cur, count, g[cur]
                end
                costLimit = costLimit or (g[cur] + (goals.batchExtra or 2))
            end
            expanded += 1
            if expanded > MAX_EXPAND then return bestGoal and makePath(bestGoal) or nil, false, closed end
            local gc = g[cur]
            local cnt = expand(cx, cy)
            for k = 1, cnt do
                local ni = ey[k] * W + ex[k]
                if not closed[ni] then
                    local bad = edgeFailures[cur * WH + ni]
                    if not (bad and bad > now) then
                        local ng = gc + ec[k]
                        local old = g[ni]
                        if (not costLimit or ng <= costLimit) and (old == nil or ng < old) then
                            g[ni], came[ni], kind[ni], buildOf[ni] = ng, cur, ek[k], eb[k]
                            hn = heapPush(hf, hi, hn, ng + h(ex[k], ey[k]), ni)
                        end
                    end
                end
            end
        end
    end
    if bestGoal then return makePath(bestGoal), false, closed end
    return nil, true, closed -- tidak ada jalan sama sekali
end

-- Jalur gerak aman

local function astar(sx, sy, goals, gx, gy, R, _, route)
    return Auto.astarCore(sx, sy, goals, gx, gy, R, route)
end
local function releaseInput()
    AutoInput.left, AutoInput.right, AutoInput.jump, AutoInput.down = false, false, false, false
    AutoInput.collectOwner = nil
end

local function frame()
    task.wait()
    local route = Move.HomingRoute
    if route and ((route.needsRefresh and route.needsRefresh()) or not route.safe(playerState())) then
        releaseInput()
        route.invalidated = true
        return false -- walkTo menghitung ulang jalur dari posisi terakhir
    end
    return autoOn()
end
Auto.FrameDt = 1 / 60
pcall(function()
    table.insert(Connections, RunService.Heartbeat:Connect(function(dt)
        if type(dt) == "number" and dt > 0 and dt < 2 then Auto.FrameDt = Auto.FrameDt * 0.85 + dt * 0.15 end
    end))
end)
function Auto.slowK() return math.clamp(Auto.FrameDt * 60, 1, 9) end

-- Jalan ke targetX, lepas tombol saat sudah cukup dekat untuk berhenti
local function steerX(s, targetX, tol)
    local dx = targetX - s.x
    local vx = s.vx or 0
    local decel = s.grounded and 48 or 17
    local dir = 0
    if abs(dx) > tol then
        dir = dx > 0 and 1 or -1
        -- frame lambat: badan sempat bergerak lebih jauh sebelum tombol dilepas, rem lebih awal (0 kalau FPS >= 50)
        local lag = abs(vx) * math.max(0, (Auto.FrameDt or 0) - 1 / 50)
        if vx * dir > 0 and (vx * vx) / (2 * decel) + lag >= abs(dx) - tol * 0.5 then
            dir = 0
        end
    end
    AutoInput.left = dir < 0
    AutoInput.right = dir > 0
end

-- Jalan sampai berdiri di tengah tile tujuan
local function execWalk(tx, ty, tolerance)
    tolerance = tolerance or 0.2
    local cx = tx + 0.5
    local s0 = playerState()
    if not s0 then return false end
    local limit = (1.5 + abs(cx - s0.x) * 0.35) * Auto.slowK()
    local t0 = os.clock()
    while frame() do
        local s = playerState()
        if not s or s.dead then return false end
        local nx, ny = floor(s.x), floor(s.y - 0.475)
        if s.grounded and ny ~= ty then return false end
        steerX(s, cx, math.min(0.1, tolerance * 0.5))
        if nx == tx and abs(s.x - cx) <= tolerance and s.grounded and abs(s.vx or 0) < 2 then
            AutoInput.left, AutoInput.right = false, false
            return true
        end
        if os.clock() - t0 > limit then return false end
    end
    return false
end

-- Jalan ke pinggir lalu jatuh ke tile tujuan
local function execFall(e)
    local cx = e.x + 0.5
    local limit = (1.5 + 0.3 * (e.y - e.fy)) * Auto.slowK()
    local t0 = os.clock()
    while frame() do
        local s = playerState()
        if not s or s.dead then return false end
        steerX(s, cx, 0.1)
        if s.grounded then
            local nx, ny = floor(s.x), floor(s.y - 0.475)
            if ny == e.y then
                if nx == e.x and abs(s.x - cx) <= 0.25 then return true end
            elseif ny ~= e.fy then
                return false
            end
        end
        if os.clock() - t0 > limit then return false end
    end
    return false
end

-- Turun ke platform di bawah lewat ujung baris (zigzag: Plat / Kosong / Plat). Tanpa tombol bawah:
-- lompat keluar ke arah ujung, tahan di luar ujung sampai kaki turun di bawah permukaan platform,
-- lalu LANGSUNG tekan arah sebaliknya supaya mendarat di platform bawah.
-- Pojok kanan: lompat kanan lalu kiri. Pojok kiri: lompat kiri lalu kanan.
function Move.execHop(e)
    local s0 = playerState()
    if not s0 or s0.dead then return false end
    local pref = ((s0.facing or 1) < 0) and -1 or 1
    local dir
    for _, sd in ipairs({ pref, -pref }) do
        local ax = e.fx + sd
        if openAt(ax, e.fy) and not realSupport(ax, e.fy) and openAt(ax, e.fy - 1) then dir = sd break end
    end
    if not dir then return false end
    if not execWalk(e.fx, e.fy) then return false end
    local top = e.fy + 1                                      -- permukaan platform tempat berdiri
    local edgeX = (dir > 0) and (e.fx + 1) or e.fx
    local clearX = edgeX + dir * 0.45                         -- badan sepenuhnya di luar ujung platform
    local cx = e.x + 0.5                                      -- tengah tile tujuan (di platform bawah)
    -- 1) merapat ke ujung supaya lompatan cukup keluar
    local t0 = os.clock()
    local nearX = e.fx + 0.5 + dir * 0.3
    while frame() do
        local s = playerState()
        if not s or s.dead then return false end
        steerX(s, nearX, 0.05)
        if abs(s.x - nearX) <= 0.08 and abs(s.vx or 0) < 1.5 then break end
        if os.clock() - t0 > 0.8 * Auto.slowK() then break end
    end
    releaseInput()
    if not frame() then return false end
    -- 2) lompat keluar, 3) tahan di luar ujung, 4) kaki di bawah platform -> tekan arah sebaliknya
    AutoInput.jump = true
    t0 = os.clock()
    local airborne, back = false, false
    local limit = (2.6 + 0.3 * (e.y - e.fy)) * Auto.slowK()
    while frame() do
        local s = playerState()
        if not s or s.dead then return false end
        if not s.grounded then airborne = true end
        if AutoInput.jump and airborne and (s.vy or 0) >= 0 then AutoInput.jump = false end
        if airborne and s.y >= top + 0.3 then back = true end
        if back then
            steerX(s, cx, 0.1)
        elseif (s.x - clearX) * dir < 0 then
            AutoInput.left, AutoInput.right = dir < 0, dir > 0
        else
            steerX(s, clearX, 0.05)
        end
        if airborne and s.grounded then
            local nx, ny = floor(s.x), floor(s.y - 0.475)
            if ny == e.y then
                if nx == e.x and abs(s.x - cx) <= 0.25 then
                    releaseInput()
                    return true
                end
                releaseInput()
                return execWalk(e.x, e.y)
            end
            return false -- mendarat di platform yang sama / tempat lain
        end
        if not airborne and os.clock() - t0 > 0.35 * Auto.slowK() then return false end
        if os.clock() - t0 > limit then return false end
    end
    return false
end

-- Anti macet di platform: pemulihan jalur gerak
--   wd       = tabel penyimpan milik pemanggil (satu per fitur)
--   progress = angka kemajuan fitur (naik tiap ada kerja)
--   idle     = true kalau fitur memang sedang menunggu (tidak dianggap macet)
--   onReset  = fungsi opsional untuk mengosongkan daftar lewati milik fitur
-- Tidak pindah tile & tanpa kemajuan > sec dtk (default 8): reset jalur, lalu turun menembus platform
-- (tahan tombol bawah) atau geser / lompat sedikit. Return true kalau barusan melakukan pemulihan.
function Auto.platformWatchdog(wd, progress, idle, label, onReset, sec)
    local s = playerState()
    local px = s and (floor(s.x) .. "," .. floor(s.y - 0.475)) or "-"
    if idle or not s or s.dead or wd.prog ~= progress or wd.pos ~= px then
        wd.prog, wd.pos, wd.at, wd.tries = progress, px, os.clock(), 0
        return false
    end
    local kf = 1
    if not s.grounded or os.clock() - (wd.at or 0) <= (sec or 8) * kf then return false end
    wd.tries = (wd.tries or 0) + 1
    wd.at = os.clock()
    local fx, fy = floor(s.x), floor(s.y - 0.475)
    local onPlat = false -- platform = lantai biasa seperti dirt, tidak diperlakukan khusus
    print(("[SlowBox] %s macet di (%d,%d) platform=%s, reset jalur #%d"):format(tostring(label or "Auto"), fx, fy, tostring(onPlat), wd.tries))
    table.clear(BadEdge)
    Reach = nil
    if onReset then pcall(onReset) end
    local wasActive = AutoInput.active
    AutoInput.active = true
    releaseInput()
    AutoInput.active = true
    -- Tombol bawah tidak pernah ditekan. Macet (di platform atau tidak): jalan ke kiri / kanan (di platform lebih lama
    -- supaya sampai ujung dan jatuh), arah berganti tiap percobaan; lompat dari percobaan ke-2.
    local right = (s.facing or 1) < 0
    if wd.tries % 2 == 0 then right = not right end
    AutoInput.right, AutoInput.left = right, not right
    if wd.tries >= 2 and not onPlat then AutoInput.jump = true end
    task.wait(onPlat and 0.7 or 0.25)
    AutoInput.right, AutoInput.left, AutoInput.jump, AutoInput.down = false, false, false, false
    AutoInput.active = wasActive
    return true
end

-- Lompat naik ke tile sebelah
local function execJumpOnce(e, hold)
    if not execWalk(e.fx, e.fy) then return false end
    local dbl = 0 -- hold: 0 = belum, 1 = lepas sebentar di puncak, 2 = sudah tekan lagi (lompat dua kali)
    local dy = e.fy - e.y
    local top = e.y + 1                               -- tinggi kaki di tujuan
    local releaseY = top - ((dy == 1) and 0 or 0.4)   -- lepas lompat di sini (kepala tidak kebentur)
    -- naik lurus lewat platform: tahan ATAS sampai kaki jelas di atas permukaan platform (tembus dari bawah)
    local viaPlat = (e.x == e.fx) and platformAt(e.x, e.y + 1)
    if viaPlat then releaseY = top - 0.5 end
    local cx = e.x + 0.5
    releaseInput()
    if not frame() then return false end              -- lepas 1 frame supaya lompat terbaca
    AutoInput.jump = true
    local t0 = os.clock()
    local airborne = false
    while frame() do
        local s = playerState()
        if not s or s.dead then return false end
        if not s.grounded then airborne = true end
        if hold then
            -- Lompatan ditahan untuk jalur yang membutuhkan kontrol ulang.
            if airborne and dbl == 0 and (s.vy or 0) >= 0 then
                AutoInput.jump, dbl = false, 1
            elseif dbl == 1 then
                AutoInput.jump, dbl = true, 2
            elseif dbl == 2 and (s.vy or 0) >= 0 and s.y <= top then
                AutoInput.jump = false
            end
        elseif AutoInput.jump and (s.y <= releaseY or (airborne and (s.vy or 0) >= 0)) then
            AutoInput.jump = false
        end
        if s.y <= top + 0.25 then
            steerX(s, cx, 0.1)
        else
            steerX(s, e.fx + 0.5, 0.15)
        end
        if airborne and s.grounded then
            local nx, ny = floor(s.x), floor(s.y - 0.475)
            if ny == e.y then
                if nx == e.x and abs(s.x - cx) <= 0.25 then
                    AutoInput.jump = false
                    return true
                end
            else
                return false
            end
        end
        if not airborne and os.clock() - t0 > 0.35 * Auto.slowK() then return false end
        if os.clock() - t0 > 1.8 * Auto.slowK() then return false end
    end
    return false
end

-- Lompatan normal untuk jalur Host.
local function execJump(e)
    if execJumpOnce(e, false) then return true end
    return false
end

-- Lompati lubang: ancang-ancang, lompat di ujung, rem di udara
local function execGap(e)
    if not execWalk(e.fx, e.fy) then return false end
    local s0 = playerState()
    if not s0 then return false end
    local dir = (e.x > e.fx) and 1 or -1
    local takeoff = e.fx + 0.5 + dir * 0.6
    local startY = s0.y
    local cx = e.x + 0.5
    releaseInput()
    local t0 = os.clock()
    local jumped, airborne, jumpAt = false, false, 0
    while frame() do
        local s = playerState()
        if not s or s.dead then return false end
        if not jumped then
            AutoInput.left, AutoInput.right = dir < 0, dir > 0
            if (s.x - takeoff) * dir >= 0 or not s.grounded then
                jumped, jumpAt = true, os.clock()
                AutoInput.jump = s.grounded
            end
        else
            if not s.grounded then airborne = true end
            if AutoInput.jump and (s.y <= startY - 1 or (airborne and (s.vy or 0) >= 0)) then
                AutoInput.jump = false
            end
            steerX(s, cx, 0.1)
            if airborne and s.grounded then
                local nx, ny = floor(s.x), floor(s.y - 0.475)
                if ny == e.y then
                    if nx == e.x and abs(s.x - cx) <= 0.25 then return true end
                else
                    return false
                end
            end
            if not airborne and os.clock() - jumpAt > 0.35 * Auto.slowK() then return false end
        end
        if os.clock() - t0 > 2.2 * Auto.slowK() then return false end
    end
    return false
end

-- Tangga lahan: naik 1-2 tile ke lorong setinggi 1 tile (lewat lubang tangga / keluar dari lubang).
-- Cara main manual: berdiri rapat ke sisi tujuan, lompat, tekan arah tujuan SETELAH badan naik
-- (kalau ditekan terlalu cepat badan masuk ke bawah block tujuan -> kepala kebentur -> jatuh),
-- saat kepala menempel atap lorong kaki sudah di atas block tujuan -> geser masuk. 3 cara dicoba.
function Move.execStair(e)
    if not execWalk(e.fx, e.fy) then return false end
    local dir = (e.x > e.fx) and 1 or -1
    local top = e.y + 1 -- tinggi kaki di tujuan (atas block pijakan)
    local hug = e.fx + 0.5 + dir * 0.17
    for try = 1, 3 do
        -- rapat ke dinding sisi tujuan
        local t0 = os.clock()
        while frame() do
            local s = playerState()
            if not s or s.dead then return false end
            steerX(s, hug, 0.03)
            if abs(s.x - hug) <= 0.06 and abs(s.vx or 0) < 1 then break end
            if os.clock() - t0 > 0.8 * Auto.slowK() then break end
        end
        releaseInput()
        if not frame() then return false end
        local s0 = playerState()
        if not s0 then return false end
        local y0 = s0.y
        AutoInput.jump = true
        t0 = os.clock()
        local airborne, landed = false, nil
        while frame() do
            local s = playerState()
            if not s or s.dead then return false end
            if not s.grounded then airborne = true end
            if AutoInput.jump and (s.y <= top - 0.1 or (airborne and (s.vy or 0) >= 0)) then
                AutoInput.jump = false -- sudah setinggi tujuan / kena atap
            end
            -- Saat lompat di bawah atap lorong, kepala menempel di atap +-0.18 dtk dan kaki sudah di atas block
            -- tujuan: tekan arah di saat itu -> badan langsung masuk lorong (tidak perlu diangkat game).
            -- Tombol arah JANGAN ditekan di lantai: badan masuk ke bawah block tujuan -> kepala kebentur -> jatuh.
            -- coba 1: saat kaki sudah setinggi atas block tujuan (menempel atap)
            -- coba 2: setelah naik 0.15 tile (menempel sisi block, game mengangkat badan s/d 0.3 tile)
            -- coba 3: saat kaki 0.25 tile di bawah atas block
            local press = (try == 1 and s.y <= top + 0.02) or (try == 2 and s.y <= y0 - 0.15) or (try == 3 and s.y <= top + 0.25)
            if airborne and press then
                AutoInput.right, AutoInput.left = dir > 0, dir < 0
            else
                steerX(s, hug, 0.03)
            end
            if airborne and s.grounded then
                landed = floor(s.y - 0.475)
                break
            end
            if not airborne and os.clock() - t0 > 0.35 * Auto.slowK() then break end
            if os.clock() - t0 > 1.8 * Auto.slowK() then break end
        end
        releaseInput()
        if landed == e.y then
            return execWalk(e.x, e.y) -- sudah di lorong atas: ke tengah tile tujuan
        end
        if landed ~= nil and landed ~= e.fy then return false end -- jatuh ke tempat lain
        if not execWalk(e.fx, e.fy) then return false end
    end
    return false
end
local function followPath(path, badEdges)
    local i = 1
    while i <= #path do
        if not autoOn() then return false end
        local e = path[i]
        local last, ok = i, false
        if e.kind == "walk" then
            -- langkah searah digabung jadi satu gerakan
            local dir = e.x - e.fx
            while path[last + 1] and path[last + 1].kind == "walk" and (path[last + 1].x - path[last + 1].fx) == dir do
                last += 1
            end
            setMoveStatus(("Jalan ke (%d,%d)"):format(path[last].x, path[last].y))
            ok = execWalk(path[last].x, path[last].y)
        elseif e.kind == "fall" then
            setMoveStatus(("Turun ke (%d,%d)"):format(e.x, e.y))
            ok = execFall(e)
        elseif e.kind == "hop" then
            setMoveStatus(("Turun lewat ujung platform ke (%d,%d)"):format(e.x, e.y))
            ok = Move.execHop(e)
        elseif e.kind == "jump" then
            setMoveStatus(("Lompat ke (%d,%d)"):format(e.x, e.y))
            ok = execJump(e)
        elseif e.kind == "gap" then
            setMoveStatus(("Lompati lubang ke (%d,%d)"):format(e.x, e.y))
            ok = execGap(e)
        elseif e.kind == "stair" then
            setMoveStatus(("Naik tangga ke (%d,%d)"):format(e.x, e.y))
            ok = Move.execStair(e)
        end
        releaseInput()
        if not ok then
            if badEdges and Move.HomingRoute and Move.HomingRoute.invalidated then return false end
            -- hindari jalur ini sementara (tangga cuma sebentar, supaya tidak memutar jauh ke tangga lain)
            local failures = badEdges or BadEdge
            if last > i then
                local state = playerState()
                if state then
                    local x, y = startNode(state)
                    for j = i, last do
                        if path[j].fx == x and path[j].fy == y then e = path[j] break end
                    end
                end
            end
            failures[e.key] = os.clock() + (badEdges and 2 or ((e.kind == "stair") and 5 or 20))
            return false
        end
        i = last + 1
    end
    return true
end

function Move.visitDrop(d)
    local w = Refs.World
    local s = playerState()
    if not w or not s then return false, "nopath" end
    local W = w.w
    local tx, ty = floor(d.x), floor(d.y)
    if solidAt(tx, ty) then return false, "nopath" end -- terkubur di dalam block: tidak bisa disentuh
    local sx, sy = startNode(s)
    local goal = { [ty * W + tx] = true }
    local path = astar(sx, sy, goal, tx, ty, 0.5, false)
    if not path and ty + 1 < w.h then
        path = astar(sx, sy, { [(ty + 1) * W + tx] = true }, tx, ty + 1, 0.5, false)
    end
    if not path then path = astar(sx, sy, goal, tx, ty, 1.2, false) end
    if not path then return false, "nopath" end
    if #path > 0 then
        local ok = followPath(path)
        releaseInput()
        if not ok then return false, "nopath" end
    end
    local ping = 0.1
    pcall(function() ping = LocalPlayer:GetNetworkPing() end)
    waitNearDrops(math.clamp(0.6 + 3 * ping, 1, 2.5))
    local function left() return (d.n or 0) > 0 and table.find(Drops.list or {}, d) ~= nil end
    -- drop di atas kepala: sejajarkan badan (selisih < 0.6 tile baru terpungut), lalu lompat. Sampai 3 kali.
    for _ = 1, 3 do
        local cur = playerState()
        if not (left() and cur and cur.grounded and abs(d.x - cur.x) <= 1.2
            and d.y < cur.y - 0.9 and d.y > cur.y - 3.4) then break end
        AutoInput.active = true
        local ry = floor(cur.y - 0.475)
        if abs(d.x - cur.x) > 0.25 and realSupport(floor(d.x), ry) and openAt(floor(d.x), ry) then
            local tn = os.clock()
            while left() and os.clock() - tn < 0.35 do
                local c = playerState()
                if not c or not c.grounded then break end
                local dx = d.x - c.x
                if abs(dx) < 0.25 then break end
                AutoInput.left, AutoInput.right = dx < 0, dx > 0
                task.wait()
            end
            AutoInput.left, AutoInput.right = false, false
        end
        AutoInput.jump = true
        task.wait(0.25)
        AutoInput.jump = false
        local t0 = os.clock()
        repeat
            task.wait(0.05)
            local c = playerState()
        until not c or c.grounded or os.clock() - t0 > 1.5
        waitNearDrops(0.5)
    end
    if left() then return false, "left" end
    return true
end

-- Susuri 1 baris (tile badan ry) dari kolom xa ke xb tanpa berhenti di tiap drop:
-- drop di jalan terambil sambil lewat, sama seperti main manual.
function Move.walkRow(ry, xa, xb)
    local w = Refs.World
    local s = playerState()
    if not w or not s or s.dead then return false end
    local sx, sy = startNode(s)
    local base = ry * w.w
    local path = astar(sx, sy, { [base + xa] = true, [base + xb] = true }, xa, ry, 0.5, false)
    if not path then return false end
    local first = path[#path] and path[#path].x or sx
    local last = first == xa and xb or xa
    local ok = (#path == 0 or followPath(path)) and (last == first or execWalk(last, ry))
    releaseInput()
    return ok
end

-- Ambil drop yang belum terambil, PER BARIS (seperti main manual):
--   pilih drop terdekat (baris sendiri didahulukan), lalu susuri baris itu dari ujung terdekat
--   ke ujung lainnya tanpa berhenti. Yang masih tertinggal (mis. di lubang tangga) baru didatangi
--   satu-satu, dan yang tetap tidak terambil tidak dicoba lagi sebentar.
-- filter(d) = true: drop ini boleh diambil (nil = semua). maxSec = batas waktu (20 dtk).
Move.FetchFail = {}
function Auto.canTouch(d, now)
    if type(d) ~= "table" or d.taking or (d.n or 0) <= 0 or type(d.x) ~= "number" then return false end
    if AutoDrop.isProtected(d) then return false end
    local fail = DropFailUntil[d.uid]
    return not (fail and now < fail)
end

local function fetchDrops(live, maxDist, filter, maxSec)
    local list = Drops.list
    local w = Refs.World
    if not list or not w then return 0 end
    Move.Fetching, Move.FetchLive = true, live
    maxDist = maxDist or 8
    local got, t0 = 0, os.clock()
    local function want(d, now)
        if not (Auto.canTouch(d, now) and d.id and type(d.y) == "number") then return false end
        if Move.FetchFail[d.uid] and now < Move.FetchFail[d.uid] then return false end
        if solidAt(floor(d.x), floor(d.y)) then -- terkubur di dalam block: tidak bisa disentuh
            Move.FetchFail[d.uid] = now + 300
            return false
        end
        if filter and not filter(d) then return false end
        if d.id ~= 112 and Refs.Inv then -- inventori penuh: tidak usah diambil
            local okr, r = pcall(function() return Refs.Inv:room(d.id) end)
            if okr and type(r) == "number" and r <= 0 then return false end
        end
        return true
    end
    while live() and alive() and os.clock() - t0 < (maxSec or 20) do
        local s = playerState()
        if not s or s.dead then break end
        if not s.grounded then
            task.wait(0.05)
            continue
        end
        local cx, cy = s.x, s.y - 0.475
        local now = os.clock()
        local best, bd = nil, nil
        for _, d in ipairs(list) do
            if want(d, now) then
                local dx, dy = d.x - cx, d.y - cy
                if abs(dx) <= maxDist and abs(dy) <= maxDist and (abs(dx) >= 0.6 or abs(dy) >= 0.75) then
                    local dd = dx * dx + 9 * dy * dy -- baris sendiri didahulukan
                    if not bd or dd < bd then best, bd = d, dd end
                end
            end
        end
        if not best then break end
        local ry = floor(best.y)
        if best.x < 0 or ry < 0 or best.x >= w.w or ry >= w.h then
            Move.FetchFail[best.uid] = now + 30
        else
            -- Sapu satu bentang yang bisa dilalui sambil jalan. Lubang/tangga memisahkan bentang.
            local left, right = floor(best.x), floor(best.x)
            local grounded = realSupport(left, ry) and openAt(left, ry)
            if grounded then
                while left > 0 and left >= cx - maxDist and openAt(left - 1, ry) and realSupport(left - 1, ry) do left -= 1 end
                while right < w.w - 1 and right <= cx + maxDist and openAt(right + 1, ry) and realSupport(right + 1, ry) do right += 1 end
            end
            local inRow, lo, hi = {}, best.x, best.x
            for _, d in ipairs(list) do
                if type(d) == "table" and type(d.x) == "number" and type(d.y) == "number"
                    and floor(d.y) == ry and d.x >= left and d.x < right + 1
                    and abs(d.x - cx) <= maxDist and want(d, now) then
                    inRow[#inRow + 1] = d
                    if d.x < lo then lo = d.x end
                    if d.x > hi then hi = d.x end
                end
            end
            local xa, xb = floor(lo), floor(hi)
            setMoveStatus(("Ambil drop baris y %d (x %d-%d)"):format(ry, xa, xb))
            local ok = grounded and Move.walkRow(ry, xa, xb)
            -- pungutan dikirim ke server: tunggu balasannya (ping) sebelum menilai drop tertinggal
            local ping = 0.1
            pcall(function() ping = LocalPlayer:GetNetworkPing() end)
            local tw = os.clock()
            repeat
                task.wait(0.05)
                local busy = false
                for _, d in ipairs(inRow) do
                    if d.taking then
                        busy = true
                        break
                    end
                end
            until not busy or os.clock() - tw > math.clamp(0.3 + 3 * ping, 0.5, 2.5)
            got += 1
            Move.FetchTry = Move.FetchTry or {}
            for _, d in ipairs(inRow) do
                if (ok or d == best) and table.find(list, d) and want(d, os.clock()) then
                    local okv, why = Move.visitDrop(d)
                    if not okv then
                        local tries = (Move.FetchTry[d.uid] or 0) + 1
                        Move.FetchTry[d.uid] = tries
                        if why == "left" and tries < 4 then
                            Move.FetchFail[d.uid] = os.clock() + 1.5 -- sudah didatangi (balasan server telat / sisa sebagian): coba lagi sebentar lagi
                        else
                            Move.FetchFail[d.uid] = os.clock() + 30 -- tidak ada jalan / tetap tidak terambil
                        end
                    else
                        Move.FetchTry[d.uid] = nil
                    end
                end
            end
        end
    end
    releaseInput()
    Move.Fetching, Move.FetchLive = false, nil
    return got
end

function Move.fetchDrops(...)
    local ok, result = pcall(fetchDrops, ...)
    Move.Fetching, Move.FetchLive = false, nil
    releaseInput()
    if not ok then error(result, 0) end
    return result
end

local function autoBegin()
    AutoInput.active = true
    releaseInput()
    Reach = nil
end
local function autoEnd()
    if Move.Homing or Move.Fetching then return end
    AutoInput.active = false
    releaseInput()
end
local function walkTo(tx, ty, maxSec, live, makeRoute, quick)
    local w = Refs.World
    if not w or not OrigIsDown then return false end
    if tx < 0 or ty < 0 or tx >= w.w or ty >= w.h then return false end
    local grid = w.fg
    Move.Homing = true
    Move.HomingLive = live
    autoBegin()
    local badEdges = {}
    local goal = { [ty * w.w + tx] = true, badEdges = badEdges, live = live }
    local t0, ok = os.clock(), false
    local misses, followFails = 0, 0
    local platWD = {}
    while alive() and Move.Homing and (not live or live()) and Refs.World == w and w.fg == grid
        and os.clock() - t0 < (maxSec or 30) do
        local s = playerState()
        if not s or s.dead or not s.grounded then
            task.wait(quick and 0.1 or 0.25)
            continue
        end
        -- macet di platform saat jalan (tidak pindah tile > 8 dtk): turun menembus platform / geser
        Auto.platformWatchdog(platWD, 0, false, "Jalan", function() table.clear(badEdges) end)
        local sx, sy = startNode(s)
        -- Tanpa rute dari pemanggil: tetap hindari item yang baru kita drop (semua fitur / tab),
        -- supaya jalan menuju / dari titik drop tidak menyentuh item itu lagi (terambil ulang).
        local mk = makeRoute or Auto.dropRoute
        local route = mk and mk()
        if route then
            route.badEdges, route.live = badEdges, live
            Move.HomingRoute = route
        end
        if sx == tx and sy == ty and s.grounded then
            if not route then
                ok = true
                break
            end
            if floor(s.x) == tx and route.safe(s, true) then
                if abs(s.vx or 0) < 2 then ok = true break end
                releaseInput()
                task.wait(quick and 0.03 or 0.12)
                continue
            end
            -- startNode bisa memilih pijakan di samping posisi badan.
            if route.point(tx, ty) and execWalk(tx, ty) then ok = true break end
        end
        local path
        if not route or route.point(tx, ty) then
            path = astar(sx, sy, goal, tx, ty, 0.5, false, route)
        end
        if not path or (route and #path == 0) then
            if not route and not next(badEdges) then break end
            misses += 1
            if misses >= 3 then break end
            -- Coba lagi setelah posisi / daftar drop berubah, tanpa riwayat gagal sebelumnya.
            table.clear(badEdges)
        elseif #path > 0 then
            misses = 0
            if followPath(path, badEdges) then
                followFails = 0
            else
                followFails += 1
            end
        end
        releaseInput()
        task.wait(misses > 0 and (quick and 0.05 or 0.25) or (quick and 0.01 or 0.12))
    end
    Move.Homing, Move.HomingLive, Move.HomingRoute = false, nil, nil
    autoEnd()
    return ok
end

local function dropItems(id, n, live, allowFlip)
    local hud = Refs.Hud
    local f = hud and rawget(hud, "onDrop")
    if type(f) ~= "function" then return 0, "fungsi drop game tidak ketemu" end
    local left, flipped = n, false
    local ping = 0.1
    pcall(function() ping = LocalPlayer:GetNetworkPing() end)
    local waitLimit = math.clamp(0.85 + 2.5 * ping, 0.9, 2.5)
    local pre -- tumpukan drop sebelum item ini dijatuhkan (dipakai untuk menandai pile baru)
    while left > 0 and live() do
        local before = invCount(id)
        local amount = math.min(left, 200, before)
        if amount <= 0 then return n - left, "item sudah habis" end
        if not pre and AutoDrop.amounts then
            pcall(findDropRefs)
            local okp, snap = pcall(AutoDrop.amounts, id)
            pre = okp and snap or {}
        end
        local ok, err = pcall(f, id, amount)
        if not ok then return n - left, tostring(err) end
        task.wait(0.35) -- game menolak drop yang terlalu cepat (0.3 dtk)
        local got = before - invCount(id)
        local deadline = os.clock() + waitLimit
        while got <= 0 and live() and os.clock() < deadline do
            task.wait(0.1)
            got = before - invCount(id)
        end
        if got > 0 then
            left -= got
            -- catat letak item: item jatuh 1 tile di depan karakter (dipakai Auto.leaveDrop)
            local st = playerState()
            if st then
                local face = (st.facing or 1) < 0 and -1 or 1
                Auto.LastDrop = {
                    world = Guard.worldName(), id = id, face = face, at = os.clock(),
                    sx = st.x, sy = st.y - 0.475, x = st.x + face, y = st.y - 0.475,
                    tileX = floor(st.x), tileY = floor(st.y - 0.475),
                    before = pre, amount = n - left,
                }
                -- semua item yang di-drop berturut-turut (seed + block, dll) dilindungi, bukan hanya yang terakhir
                local keep = {}
                for _, rec in ipairs(Auto.DropBatch or {}) do
                    if os.clock() - rec.at <= 25 then keep[#keep + 1] = rec end
                end
                keep[#keep + 1] = Auto.LastDrop
                Auto.DropBatch = keep
            end
        elseif not flipped and allowFlip ~= false then
            -- di depan tembok / tidak boleh drop: hadap ke arah lain lalu coba lagi
            flipped = true
            local st = playerState()
            local right = st and (st.facing or 1) < 0
            AutoInput.active = true
            AutoInput.right, AutoInput.left = right, not right
            task.wait(0.06)
            AutoInput.right, AutoInput.left = false, false
            task.wait(0.3)
        else
            return n - left, "tidak bisa drop di posisi ini"
        end
    end
    return n - left, nil
end

-- Rute bawaan semua perjalanan: menghindari tumpukan item yang kita drop sendiri (AutoDrop.route).
-- nil kalau tidak ada tumpukan terlindungi di world ini (tidak ada biaya tambahan saat jalan biasa).
function Auto.dropRoute()
    if not AutoDrop.route or #AutoDrop.Zones == 0 then return nil end
    local w = Refs.World
    if not w then return nil end
    local name, any = Guard.worldName(), false
    for _, z in ipairs(AutoDrop.Zones) do
        if z.world == name and z.grid == w.fg then
            any = true
            break
        end
    end
    if not any then return nil end
    local ok, route = pcall(AutoDrop.route)
    return ok and route or nil
end

-- Setelah drop: JANGAN jalan ke arah item yang baru dijatuhkan (nanti terpungut lagi).
-- Tandai tumpukan sebagai terlindungi, lalu melangkah 1-4 tile ke arah BERLAWANAN dengan arah drop,
-- dengan jalur yang menghindari item (AutoDrop.route). Dipakai semua fitur yang drop barang.
function Auto.leaveDrop(live, maxSec, forward)
    local d = Auto.LastDrop
    local batch = Auto.DropBatch
    Auto.LastDrop, Auto.DropBatch = nil, nil
    live = live or function() return true end
    if not d or os.clock() - d.at > 25 then return false end
    local w = Refs.World
    if not w or Guard.worldName() ~= d.world or not live() then return false end
    -- lindungi tumpukan baru dari auto collect / take (isProtected + route)
    -- (semua item dari drop berturut-turut, supaya tidak ada yang terambil ulang)
    if AutoDrop.protect and w.fg then
        for _, rec in ipairs(batch or { d }) do
            if rec.before ~= nil and rec.world == d.world and os.clock() - rec.at <= 25 then
                pcall(function()
                    local zone = AutoDrop.protect(rec.id, rec.tileX + 0.5, rec.tileY + 0.5, rec.world, w.fg,
                        rec.x, rec.y, rec.before, rec.amount)
                    if zone then zone.lazy = true end
                end)
            end
        end
    end
    local s = playerState()
    if not s or s.dead or not s.grounded then return false end
    local sx, sy = startNode(s)
    -- forward = true: lanjut jalan SEARAH arah drop (tembus tumpukan baru, belum "armed" jadi tidak terpungut),
    -- tanpa lompat dan tanpa mundur. Default (fitur lain): menjauh berlawanan arah drop.
    local away = forward and d.face or -d.face
    local target
    for _, k in ipairs({ 3, 2, 4, 1 }) do
        local tx = sx + away * k
        if tx >= 0 and tx < w.w then
            local clear = true
            for c = sx, tx, away do
                if not openAt(c, sy) or not realSupport(c, sy) then clear = false break end
            end
            if clear then target = tx break end
        end
    end
    if not target then return false end -- buntu: diam saja (forward: tidak lompat & tidak mundur)
    local function makeRoute()
        if forward then return nil end -- tanpa rute hindar: rute hindar itulah yang membuat karakter lompat / memutar
        return AutoDrop.route and AutoDrop.route({ x = d.x, y = d.y }) or nil
    end
    local okw, reached = pcall(walkTo, target, sy, maxSec or 4, live, makeRoute, true)
    return okw and reached == true
end

do
    local function dropAmounts(id)
        local amounts = {}
        for _, drop in pairs(Drops.list or {}) do
            if type(drop) == "table" and drop.id == id and type(drop.n) == "number" then
                amounts[drop.uid or drop] = drop.n
            end
        end
        return amounts
    end

    -- Catat ID tumpukan baru atau tumpukan yang bertambah saat drop berlangsung.
    local function trackDrop(zone, final)
        local changes, observed = {}, 0
        for _, drop in pairs(Drops.list or {}) do
            if type(drop) == "table" and drop.id == zone.id and type(drop.n) == "number"
                and type(drop.x) == "number" and type(drop.y) == "number"
                and abs(drop.x - zone.x) <= 2.5 and abs(drop.y - zone.y) <= 2.5 then
                local key = drop.uid or drop
                local added = drop.n - (zone.before[key] or 0)
                if added > 0 then
                    if added >= zone.amount then
                        zone.piles[key] = true
                        zone.before = nil
                        return
                    end
                    changes[#changes + 1] = { key = key, amount = added }
                    observed += added
                end
            end
        end
        if observed >= zone.amount or final then
            table.sort(changes, function(a, b) return a.amount > b.amount end)
            local remaining = zone.amount
            for _, change in ipairs(changes) do
                zone.piles[change.key] = true
                remaining -= change.amount
                if remaining <= 0 then break end
            end
            zone.before = nil
        else
            local pending = {}
            for _, change in ipairs(changes) do pending[change.key] = true end
            return pending
        end
    end

    local function protectDrop(id, x, y, world, grid, dropX, dropY, before, amount)
        for _, zone in ipairs(AutoDrop.Zones) do
            if zone.id == id and zone.world == world and zone.grid == grid and zone.x == x and zone.y == y then
                zone.dropX, zone.dropY, zone.at = dropX, dropY, os.clock()
                zone.before, zone.amount, zone.lazy = before, amount, nil
                trackDrop(zone)
                return zone
            end
        end
        local zone = { id = id, x = x, y = y, world = world, grid = grid, dropX = dropX, dropY = dropY,
            at = os.clock(), piles = {}, before = before, amount = amount }
        AutoDrop.Zones[#AutoDrop.Zones + 1] = zone
        trackDrop(zone)
        return zone
    end

    AutoDrop.amounts, AutoDrop.protect, AutoDrop.track = dropAmounts, protectDrop, trackDrop

    local function pileKey(drop, zone, pending)
        if type(drop) ~= "table" or drop.id ~= zone.id or (drop.n or 0) <= 0
            or type(drop.x) ~= "number" or type(drop.y) ~= "number" then return nil end
        local key = drop.uid or drop
        if zone.piles[key] or (pending and pending[key]) then return key end
        return nil
    end

    -- Hindari koordinat item asli, dengan cadangan arah drop selama replikasi.
    function AutoDrop.route(predicted)
        local obstacles, watch, current = {}, {}, playerState()
        local watchUntil = 0
        if predicted then obstacles[1] = predicted end
        for _, zone in ipairs(AutoDrop.Zones) do
            if zone.world == Guard.worldName() and Refs.World and zone.grid == Refs.World.fg then
                local pending = zone.before and trackDrop(zone)
                local expires = (zone.at or 0) + 3
                local known = os.clock() < expires and {} or nil
                if known then
                    watch[zone] = known
                    watchUntil = math.max(watchUntil, expires)
                end
                local found = false
                for _, drop in pairs(Drops.list or {}) do
                    local key = pileKey(drop, zone, pending)
                    if key then
                        local point = { x = drop.x, y = drop.y }
                        obstacles[#obstacles + 1] = point
                        if known then known[key] = point end
                        found = true
                    end
                end
                if not found and (zone.before or os.clock() - (zone.at or 0) < 5) then
                    obstacles[#obstacles + 1] = { x = zone.dropX or zone.x, y = zone.dropY or zone.y }
                end
            end
        end
        local radius = 0.68 -- jarak sentuh game ~0.6 tile; margin aman tanpa menutup tile di sebelahnya
        local function inside(x, y, item) return abs(x - item.x) < radius and abs(y - item.y) < radius end
        for _, item in ipairs(obstacles) do
            item.escaping = current and inside(current.x, current.y - 0.475, item) or false
            item.startDistance = current and abs(current.x - item.x) or 0
        end
        local route = {}
        local startX, startY, startBodyX, startBodyY
        if current then
            startX, startY = startNode(current)
            startBodyX, startBodyY = current.x, current.y - 0.475
        end
        if next(watch) then
            local checkAt = os.clock() + 0.15
            function route.needsRefresh()
                local now = os.clock()
                if now < checkAt or now >= watchUntil then return false end
                checkAt = now + 0.15
                for zone, known in pairs(watch) do
                    local pending = zone.before and trackDrop(zone)
                    for _, drop in pairs(Drops.list or {}) do
                        local key = pileKey(drop, zone, pending)
                        if key then
                            local old = known[key]
                            if not old or abs(old.x - drop.x) > 0.12 or abs(old.y - drop.y) > 0.12 then
                                return true
                            end
                        end
                    end
                end
                return false
            end
        end
        function route.point(x, y)
            for _, item in ipairs(obstacles) do if inside(x + 0.5, y + 0.5, item) then return false end end
            return true
        end
        function route.edge(fx, fy, tx, ty, kind)
            local x0, y0, x1, y1 = fx + 0.5, fy + 0.5, tx + 0.5, ty + 0.5
            if fx == startX and fy == startY then x0, y0 = startBodyX, startBodyY end
            for _, item in ipairs(obstacles) do
                if inside(x0, y0, item) then
                    -- Keluar dari radius drop hanya dengan berjalan menjauh.
                    if kind ~= "walk" or fy ~= ty or (x0 - item.x) * (x1 - item.x) < 0
                        or abs(x1 - item.x) <= abs(x0 - item.x) then return false end
                else
                    local top = math.min(y0, y1)
                    if kind == "jump" or kind == "gap" or kind == "stair" then top -= 3 end
                    if math.max(x0, x1) > item.x - radius and math.min(x0, x1) < item.x + radius
                        and math.max(y0, y1) > item.y - radius and top < item.y + radius then return false end
                end
            end
            return true
        end
        function route.safe(s, arriving)
            if not s then return false end
            for _, item in ipairs(obstacles) do
                if inside(s.x, s.y - 0.475, item) then
                    if arriving or not item.escaping or abs(s.x - item.x) < item.startDistance - 0.02 then return false end
                else item.escaping = false end
            end
            return true
        end
        return route
    end

end

Auto.walkTo = walkTo
Auto.stopWalk = function()
    Move.Homing, Move.HomingLive, Move.HomingRoute = false, nil, nil
    Move.Fetching, Move.FetchLive = false, nil
end
Auto.here = function()
    local s = playerState()
    if s then return startNode(s) end
    return nil
end
Auto.releaseInput = releaseInput
Auto.dropItems = dropItems
Auto.playerState = playerState
Auto.openAt = openAt
Auto.autoEnd = autoEnd
Auto.autoBegin = autoBegin
Auto.Move = Move
Auto.resetReach = function() Reach = nil end
end)() end

local TextChatService = game:GetService("TextChatService")

local function worldChannel()
    local folder = TextChatService:FindFirstChild("WorldChannels")
    if not folder then return nil end
    local name = Refs.World and Refs.World.name
    if type(name) == "string" and name ~= "" then
        local ch = folder:FindFirstChild(name)
        if ch then return ch end
    end
    -- cadangan: cari channel yang ada kita
    for _, ch in ipairs(folder:GetChildren()) do
        if ch:IsA("TextChannel") then
            for _, src in ipairs(ch:GetChildren()) do
                if src:IsA("TextSource") and src.UserId == LocalPlayer.UserId then return ch end
            end
        end
    end
    return nil
end


local guiParent
if type(gethui) == "function" then
    local ok, parent = pcall(gethui)
    if ok and typeof(parent) == "Instance" then guiParent = parent end
end
guiParent = guiParent or game:GetService("CoreGui")

local function newScreenGui(name)
    local sg = Instance.new("ScreenGui")
    sg.Name = name
    sg.ResetOnSpawn = false
    sg.IgnoreGuiInset = true
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.DisplayOrder = 999
    sg.Enabled = false
    if syn and syn.protect_gui then pcall(syn.protect_gui, sg) end
    local ok = pcall(function() sg.Parent = guiParent end)
    if not ok then sg.Parent = PlayerGui end
    return sg
end
UI.newScreenGui = newScreenGui -- dipakai Mini Map


-- UI WINDUI
---------------------------------------------------------------------
-- Pilih bahasa saat execute (sebelum menu dibuat, karena teks menu dipasang sekali)
do (function()
    if I18N.TeleportResume or (I18N.Chosen and not I18N.Ask) then
        I18N.remember()
        return
    end
    local chosen, late = false, false
    local function pick(lang)
        I18N.Saved, I18N.Chosen = lang, true
        I18N.remember()
        if late then
            notify("Bahasa / Language", "Execute ulang untuk ganti bahasa / Re-execute to apply", 5)
            return
        end
        I18N.Lang, I18N.Saved, chosen = lang, lang, true
    end
    local ok = pcall(function()
        WindUI:Popup({
            Title = "SlowBox",
            Icon = "languages",
            Content = "Pilih bahasa menu\nChoose menu language",
            Buttons = {
                { Title = "Indonesia", Variant = I18N.Lang == "id" and "Primary" or "Secondary",
                    Callback = function() pick("id") end },
                { Title = "English", Variant = I18N.Lang == "en" and "Primary" or "Secondary",
                    Callback = function() pick("en") end },
            },
        })
    end)
    if not ok then return end
    local t0 = os.clock()
    while not chosen and os.clock() - t0 < 30 and alive() do task.wait(0.1) end
    late = not chosen -- tidak dipilih dalam 30 detik: pakai bahasa terakhir
    if chosen then I18N.remember() end
end)() end

-- ASET VISUAL SLOWBOX: logo (ikon) + wallpaper menu. Disimpan sebagai base64, ditulis ke folder
-- config lalu dimuat lewat getcustomasset. Tanpa writefile/getcustomasset, menu tetap jalan
-- (ikon "box", tanpa wallpaper). Disimpan di Session supaya tidak menambah variabel local.
do
    local function b64decode(data)
        for _, fn in ipairs({
            crypt and crypt.base64decode, crypt and crypt.base64 and crypt.base64.decode,
            base64decode, base64_decode, base64 and base64.decode,
        }) do
            if type(fn) == "function" then
                local ok, res = pcall(fn, data)
                if ok and type(res) == "string" and (res:sub(2, 4) == "PNG" or res:sub(1, 3) == "\255\216\255") then
                    return res
                end
            end
        end
        local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        local map = {}
        for i = 1, 64 do map[chars:byte(i)] = i - 1 end
        local out, n, bits, nbits = {}, 0, 0, 0
        for i = 1, #data do
            local v = map[data:byte(i)]
            if v then
                bits, nbits = bits * 64 + v, nbits + 6
                if nbits >= 8 then
                    nbits = nbits - 8
                    local byte = math.floor(bits / 2 ^ nbits)
                    bits = bits - byte * 2 ^ nbits
                    n = n + 1
                    out[n] = string.char(byte)
                end
            end
        end
        return table.concat(out)
    end
    local function loadAsset(name, data)
        local ok, asset = pcall(function()
            if type(writefile) ~= "function" or type(getcustomasset) ~= "function" then return nil end
            local path = "SlowBox/" .. name
            if type(isfolder) == "function" and type(makefolder) == "function" and not isfolder("SlowBox") then
                pcall(makefolder, "SlowBox")
            end
            if not (type(isfile) == "function" and isfile(path)) then writefile(path, b64decode(data)) end
            return getcustomasset(path)
        end)
        if ok and type(asset) == "string" and asset ~= "" then return asset end
    end
    Session.Logo = loadAsset("logo_v1.png", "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")
    Session.LoadAsset = loadAsset
    Session.Wallpaper = loadAsset("wallpaper_v2.jpg", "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YzJwYS5oYXNoLmRhdGFkaGFzaFggIqXANwB+/bjt9tGxwzO3QBne+7KsoSVGSKPiPOp8Ratpc2lnbmF0dXJleBlzZWxmI2p1bWJmPWMycGEuc2lnbmF0dXJlY2FsZ2ZzaGEyNTYAAAKBanVtYgAAAClqdW1kYzJhcwARABCAAACqADibcQNjMnBhLmFzc2VydGlvbnMAAAAAtGp1bWIAAABAanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5oYXNoLmRhdGEAAAAAGGMyc2h18vzSUHdzo5wMy+NibSliAAAAbGNib3KkamV4Y2x1c2lvbnOBomVzdGFydBRmbGVuZ3RoGRe+Y2FsZ2ZzaGEyNTZkaGFzaFggaLZMJBZv57NV4/yxBNjjer5QU+n2382zTNGoqZI/G9tjcGFkTgAAAAAAAAAAAAAAAAAAAAABnGp1bWIAAABBanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5hY3Rpb25zLnYyAAAAABhjMnNoyv0WVeLgqQ1xcOAhDRthFAAAAVNjYm9yoWdhY3Rpb25zgqNmYWN0aW9ubGMycGEuY3JlYXRlZGtkZXNjcmlwdGlvbnggQ3JlYXRlZCBieSBHb29nbGUgR2VuZXJhdGl2ZSBBSS5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWGjZmFjdGlvbmtjMnBhLmVkaXRlZGtkZXNjcmlwdGlvbngoQXBwbGllZCBpbXBlcmNlcHRpYmxlIFN5bnRoSUQgd2F0ZXJtYXJrLnFkaWdpdGFsU291cmNlVHlwZXhGaHR0cDovL2N2LmlwdGMub3JnL25ld3Njb2Rlcy9kaWdpdGFsc291cmNldHlwZS90cmFpbmVkQWxnb3JpdGhtaWNNZWRpYQAAHoFqdW1iAAAAR2p1bWRjMm1hABEAEIAAAKoAOJtxA3VybjpjMnBhOjZmYTM4ZTc2LTE3YWUtYzkxOC1hNzBlLTRmYzRlMTFhNWIzMAAAABMDanVtYgAAAChqdW1kYzJjcwARABCAAACqADibcQNjMnBhLnNpZ25hdHVyZQAAABLTY2JvctKEWQYqogEmGCGCWQM+MIIDOjCCAsCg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cRNjMnBhLmhhc2guZGF0YQAAAAAYYzJzaAEEAy67w0ArX+aXq7FTwPMAAABsY2JvcqRqZXhjbHVzaW9uc4GiZXN0YXJ0FGZsZW5ndGgZNj9jYWxnZnNoYTI1NmRoYXNoWCCXR6LaTe9nBYZA2pVjbgqjdnvrFfK+BvmvZOm8urUwCmNwYWROAAAAAAAAAAAAAAAAAAAAAAIQanVtYgAAAEFqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmFjdGlvbnMudjIAAAAAGGMyc2iPJFR19tAKpA5jE7FyK64vAAABx2Nib3KhZ2FjdGlvbnOCpGZhY3Rpb25sYzJwYS5jcmVhdGVka2Rlc2NyaXB0aW9ueCBDcmVhdGVkIGJ5IEdvb2dsZSBHZW5lcmF0aXZlIEFJLnFkaWdpdGFsU291cmNlVHlwZXhGaHR0cDovL2N2LmlwdGMub3JnL25ld3Njb2Rlcy9kaWdpdGFsc291cmNldHlwZS90cmFpbmVkQWxnb3JpdGhtaWNNZWRpYWpwYXJhbWV0ZXJzoWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIJSmBbKubIlUTNLO1UEwpT4FtENnxnZpSIL+9NnSmmQCo2ZhY3Rpb25rYzJwYS5lZGl0ZWRrZGVzY3JpcHRpb254KEFwcGxpZWQgaW1wZXJjZXB0aWJsZSBTeW50aElEIHdhdGVybWFyay5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWEAAAYmanVtYgAAAERqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmluZ3JlZGllbnQudjMAAAAAGGMyc2j5cyG7kV9H7Dv40ye07GhDAAAF2mNib3KmaWRjOmZvcm1hdGppbWFnZS9qcGVnbHJlbGF0aW9uc2hpcGdpbnB1dFRvcXZhbGlkYXRpb25SZXN1bHRzoW5hY3RpdmVNYW5pZmVzdKNnZmFpbHVyZYBnc3VjY2Vzc4miZGNvZGVzdGltZVN0YW1wLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDdmNzlkZWEtYzBhYS1lOWViLTQ4ZjItNDA1YWMzZWIyYmY3L2MycGEuc2lnbmF0dXJlomRjb2RlcXRpbWVTdGFtcC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0N2Y3OWRlYS1jMGFhLWU5ZWItNDhmMi00MDVhYzNlYjJiZjcvYzJwYS5zaWduYXR1cmWiZGNvZGV4IXNpZ25pbmdDcmVkZW50aWFsLm9jc3Aubm90UmV2b2tlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDdmNzlkZWEtYzBhYS1lOWViLTQ4ZjItNDA1YWMzZWIyYmY3L2MycGEuc2lnbmF0dXJlomRjb2RleBlzaWduaW5nQ3JlZGVudGlhbC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0N2Y3OWRlYS1jMGFhLWU5ZWItNDhmMi00MDVhYzNlYjJiZjcvYzJwYS5zaWduYXR1cmWiZGNvZGV4HWNsYWltU2lnbmF0dXJlLmluc2lkZVZhbGlkaXR5Y3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0N2Y3OWRlYS1jMGFhLWU5ZWItNDhmMi00MDVhYzNlYjJiZjcvYzJwYS5zaWduYXR1cmWiZGNvZGV4GGNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDdmNzlkZWEtYzBhYS1lOWViLTQ4ZjItNDA1YWMzZWIyYmY3L2MycGEuc2lnbmF0dXJlomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhec2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0N2Y3OWRlYS1jMGFhLWU5ZWItNDhmMi00MDVhYzNlYjJiZjcvYzJwYS5hc3NlcnRpb25zL2MycGEuYWN0aW9ucy52MqJkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDdmNzlkZWEtYzBhYS1lOWViLTQ4ZjItNDA1YWMzZWIyYmY3L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YaJkY29kZXgYYXNzZXJ0aW9uLmRhdGFIYXNoLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0N2Y3OWRlYS1jMGFhLWU5ZWItNDhmMi00MDVhYzNlYjJiZjcvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhbWluZm9ybWF0aW9uYWyAbmFjdGl2ZU1hbmlmZXN0omN1cmx4PnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDdmNzlkZWEtYzBhYS1lOWViLTQ4ZjItNDA1YWMzZWIyYmY3ZGhhc2hYIAPMLzvasXd2dnwI6d9lETfB4OSpfrq9cVGStzD0N8h6bmNsYWltU2lnbmF0dXJlomN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDdmNzlkZWEtYzBhYS1lOWViLTQ4ZjItNDA1YWMzZWIyYmY3L2MycGEuc2lnbmF0dXJlZGhhc2hYIK8PxZCxKeihocxxpmH1BEp0XAq8dONtZVFwq+7Gjgs0a2Rlc2NyaXB0aW9ucklucHV0IGluZ3JlZGllbnQgMAAAIFtqdW1iAAAAR2p1bWRjMm1hABEAEIAAAKoAOJtxA3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNQAAABMDanVtYgAAAChqdW1kYzJjcwARABCAAACqADibcQNjMnBhLnNpZ25hdHVyZQAAABLTY2JvctKEWQYqogEmGCGCWQM+MIIDOjCCAsCgAwIBAgIUAMiIjl9vIzBAUGKTa93SW5SwhqowCgYIKoZIzj0EAwMwUTELMAkGA1UEBhMCVVMxEzARBgNVBAoMCkdvb2dsZSBMTEMxLTArBgNVBAMMJEdvb2dsZSBDMlBBIE1lZGlhIFNlcnZpY2VzIDFQIElDQSBHMzAeFw0yNjA5MDExNDMzMjBaFw0yNzA4MjcxNDMzMTlaMGsxCzAJBgNVBAYTAlVTMRMwEQYDVQQKEwpHb29nbGUgTExDMRwwGgYDVQQLExNHb29nbGUgU3lzdGVtIDYwMDMyMSkwJwYDVQQDEyBHb29nbGUgTWVkaWEgUHJvY2Vzc2luZyBTZXJ2aWNlczBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABAW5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FGp1bWIAAAAnanVtZGMyY2wAEQAQgAAAqgA4m3EDYzJwYS5jbGFpbS52MgAAAAHlY2JvcqVqaW5zdGFuY2VJRHgkNTk1YWIwOWMtOTcxYy0zMjQxLTAxZjAtNDUwNTQ1OWFkOWNmdGNsYWltX2dlbmVyYXRvcl9pbmZvomRuYW1leCJHb29nbGUgQzJQQSBDb3JlIEdlbmVyYXRvciBMaWJyYXJ5Z3ZlcnNpb251MTAxNTIxODkxMToxMDE1MjE4OTExcmNyZWF0ZWRfYXNzZXJ0aW9uc4OiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIBB++pjPq9J6n78B69DnAT5a4P24eBC9e6BCjCRlf8k9omN1cmx4KnNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuYWN0aW9ucy52MmRoYXNoWCB86NWVHHPW1vKJHFlchUQWuNHs4sZuZ37bgvAu31h8nKJjdXJseClzZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YWRoYXNoWCCJzHMzwN9IXL++h6Tbk0Dr/2/FVByOPjAWZZ+iqIhx0mlzaWduYXR1cmV4GXNlbGYjanVtYmY9YzJwYS5zaWduYXR1cmVjYWxnZnNoYTI1NgAACvVqdW1iAAAAKWp1bWRjMmFzABEAEIAAAKoAOJtxA2MycGEuYXNzZXJ0aW9ucwAAAAC0anVtYgAAAEBqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmhhc2guZGF0YQAAAAAYYzJzaIA+FFUPJ0997PjML9Cr/hQAAABsY2JvcqRqZXhjbHVzaW9uc4GiZXN0YXJ0FGZsZW5ndGgZVppjYWxnZnNoYTI1NmRoYXNoWCBF23dqTqan297oDq8j9HPSyK2bc6NvD8oS3jNLrRtn1GNwYWROAAAAAAAAAAAAAAAAAAAAAAIQanVtYgAAAEFqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmFjdGlvbnMudjIAAAAAGGMyc2go+uimdNHLWk5DQDT63BDGAAABx2Nib3KhZ2FjdGlvbnOCpGZhY3Rpb25sYzJwYS5jcmVhdGVka2Rlc2NyaXB0aW9ueCBDcmVhdGVkIGJ5IEdvb2dsZSBHZW5lcmF0aXZlIEFJLnFkaWdpdGFsU291cmNlVHlwZXhGaHR0cDovL2N2LmlwdGMub3JnL25ld3Njb2Rlcy9kaWdpdGFsc291cmNldHlwZS90cmFpbmVkQWxnb3JpdGhtaWNNZWRpYWpwYXJhbWV0ZXJzoWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIBB++pjPq9J6n78B69DnAT5a4P24eBC9e6BCjCRlf8k9o2ZhY3Rpb25rYzJwYS5lZGl0ZWRrZGVzY3JpcHRpb254KEFwcGxpZWQgaW1wZXJjZXB0aWJsZSBTeW50aElEIHdhdGVybWFyay5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWEAAAgAanVtYgAAAERqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmluZ3JlZGllbnQudjMAAAAAGGMyc2iQUxiajygMKEHH9pwSnzcJAAAHtGNib3KmaWRjOmZvcm1hdGppbWFnZS9qcGVnbHJlbGF0aW9uc2hpcGdpbnB1dFRvcXZhbGlkYXRpb25SZXN1bHRzom5hY3RpdmVNYW5pZmVzdKNnZmFpbHVyZYBnc3VjY2Vzc4uiZGNvZGVzdGltZVN0YW1wLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NmZhMzhlNzYtMTdhZS1jOTE4LWE3MGUtNGZjNGUxMWE1YjMwL2MycGEuc2lnbmF0dXJlomRjb2RlcXRpbWVTdGFtcC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo2ZmEzOGU3Ni0xN2FlLWM5MTgtYTcwZS00ZmM0ZTExYTViMzAvYzJwYS5zaWduYXR1cmWiZGNvZGV4IXNpZ25pbmdDcmVkZW50aWFsLm9jc3Aubm90UmV2b2tlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NmZhMzhlNzYtMTdhZS1jOTE4LWE3MGUtNGZjNGUxMWE1YjMwL2MycGEuc2lnbmF0dXJlomRjb2RleBlzaWduaW5nQ3JlZGVudGlhbC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo2ZmEzOGU3Ni0xN2FlLWM5MTgtYTcwZS00ZmM0ZTExYTViMzAvYzJwYS5zaWduYXR1cmWiZGNvZGV4HWNsYWltU2lnbmF0dXJlLmluc2lkZVZhbGlkaXR5Y3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo2ZmEzOGU3Ni0xN2FlLWM5MTgtYTcwZS00ZmM0ZTExYTViMzAvYzJwYS5zaWduYXR1cmWiZGNvZGV4GGNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NmZhMzhlNzYtMTdhZS1jOTE4LWE3MGUtNGZjNGUxMWE1YjMwL2MycGEuc2lnbmF0dXJlomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo2ZmEzOGU3Ni0xN2FlLWM5MTgtYTcwZS00ZmM0ZTExYTViMzAvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NmZhMzhlNzYtMTdhZS1jOTE4LWE3MGUtNGZjNGUxMWE1YjMwL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjKiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseF1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjZmYTM4ZTc2LTE3YWUtYzkxOC1hNzBlLTRmYzRlMTFhNWIzMC9jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGGiZGNvZGV4I2luZ3JlZGllbnQuY2xhaW1TaWduYXR1cmUudmFsaWRhdGVkY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo2ZmEzOGU3Ni0xN2FlLWM5MTgtYTcwZS00ZmM0ZTExYTViMzAvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgYYXNzZXJ0aW9uLmRhdGFIYXNoLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo2ZmEzOGU3Ni0xN2FlLWM5MTgtYTcwZS00ZmM0ZTExYTViMzAvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhbWluZm9ybWF0aW9uYWyAcGluZ3JlZGllbnREZWx0YXOBonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjZmYTM4ZTc2LTE3YWUtYzkxOC1hNzBlLTRmYzRlMTFhNWIzMC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAbmFjdGl2ZU1hbmlmZXN0omN1cmx4PnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NmZhMzhlNzYtMTdhZS1jOTE4LWE3MGUtNGZjNGUxMWE1YjMwZGhhc2hYIGObJx7edvKP1m2ENs1gNb/2kjXNXi5tqdg1bEUcSuEPbmNsYWltU2lnbmF0dXJlomN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NmZhMzhlNzYtMTdhZS1jOTE4LWE3MGUtNGZjNGUxMWE1YjMwL2MycGEuc2lnbmF0dXJlZGhhc2hYIFlSzdf5ZKYw5YLowb+gNJDC/C+weQefLsH8Ir3GNK6Pa2Rlc2NyaXB0aW9ucklucHV0IGluZ3JlZGllbnQgMAAAIL5qdW1iAAAAR2p1bWRjMm1hABEAEIAAAKoAOJtxA3VybjpjMnBhOjc2ODhhNzZiLTUxYTEtZWQ4ZS04NjUzLTQzOWYxZDVjOTIyZQAAABMAanVtYgAAAChqdW1kYzJjcwARABCAAACqADibcQNjMnBhLnNpZ25hdHVyZQAAABLQY2JvctKEWQYqogEmGCGCWQM+MIIDOjCCAr+gAwIBAgITFY3IcrpnFQgnInA1yvtRsBovLDAKBggqhkjOPQQDAzBRMQswCQYDVQQGEwJVUzETMBEGA1UECgwKR29vZ2xlIExMQzEtMCsGA1UEAwwkR29vZ2xlIEMyUEEgTWVkaWEgU2Vydmlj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K42LBRDbU6bE0PU6awj4R14U58rZWhKgK1YvQGNwYWRYRQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAGRwYWQyQQD2WECek1bOrsHVKxxr+qgQWrxhSDNODCtPaRGn/6ZfB6leHEXKXyhzk445xavfbkK0OsM2e9QaIx6I/D/WaWgC98BPAAACFGp1bWIAAAAnanVtZGMyY2wAEQAQgAAAqgA4m3EDYzJwYS5jbGFpbS52MgAAAAHlY2JvcqVqaW5zdGFuY2VJRHgkNmNjMDgxY2YtZjE1Yy00YmMzLTU2NTktNGVjOWU4OWU0ZTlkdGNsYWltX2dlbmVyYXRvcl9pbmZvomRuYW1leCJHb29nbGUgQzJQQSBDb3JlIEdlbmVyYXRvciBMaWJyYXJ5Z3ZlcnNpb251MTAxNDg2ODI2NDoxMDE0ODY4MjY0cmNyZWF0ZWRfYXNzZXJ0aW9uc4OiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIMTgg8dW9jI7X5GjqyyQGg3NvY9oCAnCH5b/G7/7EiEMomN1cmx4KnNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuYWN0aW9ucy52MmRoYXNoWCAmSkzPGCpYFls+M7M58nwaP95lZwD6cvRwz6lcKRyZ5KJjdXJseClzZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YWRoYXNoWCAzk938DcM+ouowFmPvgOaSYliYUAp+V6kEwOee8g2ceWlzaWduYXR1cmV4GXNlbGYjanVtYmY9YzJwYS5zaWduYXR1cmVjYWxnZnNoYTI1NgAAC1tqdW1iAAAAKWp1bWRjMmFzABEAEIAAAKoAOJtxA2MycGEuYXNzZXJ0aW9ucwAAAAC0anVtYgAAAEBqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmhhc2guZGF0YQAAAAAYYzJzaCgq//X09QlV34MT2HVLCF8AAABsY2JvcqRqZXhjbHVzaW9uc4GiZXN0YXJ0GRKEZmxlbmd0aBl3WGNhbGdmc2hhMjU2ZGhhc2hYILPfGMmq7g44LFP5ixiIn6mS3XmtrK23Hj4CKTfod++vY3BhZEwAAAAAAAAAAAAAAAAAAAHmanVtYgAAAEFqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmFjdGlvbnMudjIAAAAAGGMyc2gq/arnYZjCSNPLepgUkLSrAAABnWNib3KhZ2FjdGlvbnOCo2ZhY3Rpb25rYzJwYS5vcGVuZWRrZGVzY3JpcHRpb25wT3BlbmVkIGJ5IEdvb2dsZWpwYXJhbWV0ZXJzoWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIMTgg8dW9jI7X5GjqyyQGg3NvY9oCAnCH5b/G7/7EiEMo2ZhY3Rpb25vYzJwYS50cmFuc2NvZGVkcWRpZ2l0YWxTb3VyY2VUeXBleEZodHRwOi8vY3YuaXB0Yy5vcmcvbmV3c2NvZGVzL2RpZ2l0YWxzb3VyY2V0eXBlL2FsZ29yaXRobWljYWxseUVuaGFuY2VkanBhcmFtZXRlcnOha2luZ3JlZGllbnRzgaJjdXJseC1zZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNkaGFzaFggxOCDx1b2MjtfkaOrLJAaDc29j2gICcIflv8bv/sSIQwAAAiQanVtYgAAAERqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmluZ3JlZGllbnQudjMAAAAAGGMyc2heB7vlL87Qbd94W2PhD1xQAAAIRGNib3KlaWRjOmZvcm1hdGppbWFnZS9qcGVnbHJlbGF0aW9uc2hpcGhwYXJlbnRPZnF2YWxpZGF0aW9uUmVzdWx0c6JuYWN0aXZlTWFuaWZlc3SjZ2ZhaWx1cmWAZ3N1Y2Nlc3OLomRjb2Rlc3RpbWVTdGFtcC52YWxpZGF0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLnNpZ25hdHVyZaJkY29kZXF0aW1lU3RhbXAudHJ1c3RlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZTczZDhhZmQtOGY3MC1lOGFlLTRhMGItNDkyNWFjMTNmM2U1L2MycGEuc2lnbmF0dXJlomRjb2RleCFzaWduaW5nQ3JlZGVudGlhbC5vY3NwLm5vdFJldm9rZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLnNpZ25hdHVyZaJkY29kZXgZc2lnbmluZ0NyZWRlbnRpYWwudHJ1c3RlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZTczZDhhZmQtOGY3MC1lOGFlLTRhMGItNDkyNWFjMTNmM2U1L2MycGEuc2lnbmF0dXJlomRjb2RleB1jbGFpbVNpZ25hdHVyZS5pbnNpZGVWYWxpZGl0eWN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZTczZDhhZmQtOGY3MC1lOGFlLTRhMGItNDkyNWFjMTNmM2U1L2MycGEuc2lnbmF0dXJlomRjb2RleBhjbGFpbVNpZ25hdHVyZS52YWxpZGF0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLnNpZ25hdHVyZaJkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZTczZDhhZmQtOGY3MC1lOGFlLTRhMGItNDkyNWFjMTNmM2U1L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjOiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseF5zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLmFzc2VydGlvbnMvYzJwYS5hY3Rpb25zLnYyomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplNzNkOGFmZC04ZjcwLWU4YWUtNGEwYi00OTI1YWMxM2YzZTUvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhomRjb2RleCNpbmdyZWRpZW50LmNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZTczZDhhZmQtOGY3MC1lOGFlLTRhMGItNDkyNWFjMTNmM2U1L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjOiZGNvZGV4GGFzc2VydGlvbi5kYXRhSGFzaC5tYXRjaGN1cmx4XXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZTczZDhhZmQtOGY3MC1lOGFlLTRhMGItNDkyNWFjMTNmM2U1L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YW1pbmZvcm1hdGlvbmFsgHBpbmdyZWRpZW50RGVsdGFzgqJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplNzNkOGFmZC04ZjcwLWU4YWUtNGEwYi00OTI1YWMxM2YzZTUvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo2ZmEzOGU3Ni0xN2FlLWM5MTgtYTcwZS00ZmM0ZTExYTViMzAvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgG5hY3RpdmVNYW5pZmVzdKJjdXJseD5zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNWRoYXNoWCAbz+fSe4T8cIco/1nAJVqKYImHs4Ia9ZHmXsyafCfbr25jbGFpbVNpZ25hdHVyZaJjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLnNpZ25hdHVyZWRoYXNoWCCqP4w3fYBMfzwAE204A7p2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c2guZGF0YWRoYXNoWCB3Cdb8IqvBkJMJTyGJJm6S/YrFVPGejUlqSrVsjdQSr2lzaWduYXR1cmV4GXNlbGYjanVtYmY9YzJwYS5zaWduYXR1cmVjYWxnZnNoYTI1NgAADFFqdW1iAAAAKWp1bWRjMmFzABEAEIAAAKoAOJtxA2MycGEuYXNzZXJ0aW9ucwAAAAC0anVtYgAAAEBqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmhhc2guZGF0YQAAAAAYYzJzaK9Aa/g7JQsxn1q5rEwiPHEAAABsY2JvcqRqZXhjbHVzaW9uc4GiZXN0YXJ0FGZsZW5ndGgZmQ9jYWxnZnNoYTI1NmRoYXNoWCBNxotMqjhCOMkMnxmzmj0ozLCXvjgdOFM92Yvvsq0RZ2NwYWROAAAAAAAAAAAAAAAAAAAAAAIQanVtYgAAAEFqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmFjdGlvbnMudjIAAAAAGGMyc2jOFgHDetjpWI7HkaJM/sykAAABx2Nib3KhZ2FjdGlvbnOCpGZhY3Rpb25sYzJwYS5jcmVhdGVka2Rlc2NyaXB0aW9ueCBDcmVhdGVkIGJ5IEdvb2dsZSBHZW5lcmF0aXZlIEFJLnFkaWdpdGFsU291cmNlVHlwZXhGaHR0cDovL2N2LmlwdGMub3JnL25ld3Njb2Rlcy9kaWdpdGFsc291cmNldHlwZS90cmFpbmVkQWxnb3JpdGhtaWNNZWRpYWpwYXJhbWV0ZXJzoWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYICq6zGfCuDFfzyaq2Y1u/E0UomAaILiQlVAgHJOLEf7eo2ZhY3Rpb25rYzJwYS5lZGl0ZWRrZGVzY3JpcHRpb254KEFwcGxpZWQgaW1wZXJjZXB0aWJsZSBTeW50aElEIHdhdGVybWFyay5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWEAAAlcanVtYgAAAERqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmluZ3JlZGllbnQudjMAAAAAGGMyc2hUUl5jIy3cRO8yvuQQM/6JAAAJEGNib3KmaWRjOmZvcm1hdGppbWFnZS9qcGVnbHJlbGF0aW9uc2hpcGdpbnB1dFRvcXZhbGlkYXRpb25SZXN1bHRzom5hY3RpdmVNYW5pZmVzdKNnZmFpbHVyZYBnc3VjY2Vzc4uiZGNvZGVzdGltZVN0YW1wLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzY4OGE3NmItNTFhMS1lZDhlLTg2NTMtNDM5ZjFkNWM5MjJlL2MycGEuc2lnbmF0dXJlomRjb2RlcXRpbWVTdGFtcC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3Njg4YTc2Yi01MWExLWVkOGUtODY1My00MzlmMWQ1YzkyMmUvYzJwYS5zaWduYXR1cmWiZGNvZGV4IXNpZ25pbmdDcmVkZW50aWFsLm9jc3Aubm90UmV2b2tlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzY4OGE3NmItNTFhMS1lZDhlLTg2NTMtNDM5ZjFkNWM5MjJlL2MycGEuc2lnbmF0dXJlomRjb2RleBlzaWduaW5nQ3JlZGVudGlhbC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3Njg4YTc2Yi01MWExLWVkOGUtODY1My00MzlmMWQ1YzkyMmUvYzJwYS5zaWduYXR1cmWiZGNvZGV4HWNsYWltU2lnbmF0dXJlLmluc2lkZVZhbGlkaXR5Y3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3Njg4YTc2Yi01MWExLWVkOGUtODY1My00MzlmMWQ1YzkyMmUvYzJwYS5zaWduYXR1cmWiZGNvZGV4GGNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzY4OGE3NmItNTFhMS1lZDhlLTg2NTMtNDM5ZjFkNWM5MjJlL2MycGEuc2lnbmF0dXJlomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3Njg4YTc2Yi01MWExLWVkOGUtODY1My00MzlmMWQ1YzkyMmUvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzY4OGE3NmItNTFhMS1lZDhlLTg2NTMtNDM5ZjFkNWM5MjJlL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjKiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseF1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjc2ODhhNzZiLTUxYTEtZWQ4ZS04NjUzLTQzOWYxZDVjOTIyZS9jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGGiZGNvZGV4I2luZ3JlZGllbnQuY2xhaW1TaWduYXR1cmUudmFsaWRhdGVkY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3Njg4YTc2Yi01MWExLWVkOGUtODY1My00MzlmMWQ1YzkyMmUvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgYYXNzZXJ0aW9uLmRhdGFIYXNoLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3Njg4YTc2Yi01MWExLWVkOGUtODY1My00MzlmMWQ1YzkyMmUvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhbWluZm9ybWF0aW9uYWyAcGluZ3JlZGllbnREZWx0YXODonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjc2ODhhNzZiLTUxYTEtZWQ4ZS04NjUzLTQzOWYxZDVjOTIyZS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjZmYTM4ZTc2LTE3YWUtYzkxOC1hNzBlLTRmYzRlMTFhNWIzMC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAbmFjdGl2ZU1hbmlmZXN0omN1cmx4PnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzY4OGE3NmItNTFhMS1lZDhlLTg2NTMtNDM5ZjFkNWM5MjJlZGhhc2hYIISJ1o948tR7t9GJvEDrQ71WuE450LEbD4VaUa4KcBCFbmNsYWltU2lnbmF0dXJlomN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzY4OGE3NmItNTFhMS1lZDhlLTg2NTMtNDM5ZjFkNWM5MjJlL2MycGEuc2lnbmF0dXJlZGhhc2hYIC5RTStwn66ljdAhfnJeGvgwGKPpuCxKk4Sk443BX1dJa2Rlc2NyaXB0aW9ucklucHV0IGluZ3JlZGllbnQgMAAAImVqdW1iAAAAR2p1bWRjMm1hABEAEIAAAKoAOJtxA3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MAAAABMDanVtYgAAAChqdW1kYzJjcwARABCAAACqADibcQNjMnBhLnNpZ25hdHVyZQAAABLTY2JvctKEWQYqogEmGCGCWQM+MIIDOjCCAsCgAwIBAgIUAMiIjl9vIzBAUGKTa93SW5SwhqowCgYIKoZIzj0EAwMwUTELMAkGA1UEBhMCVVMxEzARBgNVBAoMCkdvb2dsZSBMTEMxLTArBgNVBAMMJEdvb2dsZSBDMlBBIE1lZGlhIFNlcnZpY2VzIDFQIElDQSBHMzAeFw0yNjA5MDExNDMzMjBaFw0yNzA4MjcxNDMzMTlaMGsxCzAJBgNVBAYTAlVTMRMwEQYDVQQKEwpHb29nbGUgTExDMRwwGgYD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AAAAAAAAAAAAAAAAAAAAAAAAAGRwYWQyQQD2WEDoIHGkvMcE3Fq5TXKRCDLzwiv9SFZ+S0CKVkvVdTm30p1CnF7lsERv/JfE7+89wggaCuPgs0sB3KUForvB8DkHAAACFGp1bWIAAAAnanVtZGMyY2wAEQAQgAAAqgA4m3EDYzJwYS5jbGFpbS52MgAAAAHlY2JvcqVqaW5zdGFuY2VJRHgkMTc2Zjk4YzYtY2RkZC00MTcxLTc1M2UtNDk3ODVjYjEwNTkxdGNsYWltX2dlbmVyYXRvcl9pbmZvomRuYW1leCJHb29nbGUgQzJQQSBDb3JlIEdlbmVyYXRvciBMaWJyYXJ5Z3ZlcnNpb251MTAxNTIxODkxMToxMDE1MjE4OTExcmNyZWF0ZWRfYXNzZXJ0aW9uc4OiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIB3Sm6VzZvrTBH1ufsJaC2UC3IKL3zdDUiK8GacPeQ9AomN1cmx4KnNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuYWN0aW9ucy52MmRoYXNoWCAGpCnP7yFczTTFsJds5TV1xFE4Hsxa6JdzhDXxc/TODKJjdXJseClzZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YWRoYXNoWCD4jAAEANBxX6wZ0yiE2LhMdi+UCockDnGNJWR2Ks484mlzaWduYXR1cmV4GXNlbGYjanVtYmY9YzJwYS5zaWduYXR1cmVjYWxnZnNoYTI1NgAADP9qdW1iAAAAKWp1bWRjMmFzABEAEIAAAKoAOJtxA2MycGEuYXNzZXJ0aW9ucwAAAAC0anVtYgAAAEBqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmhhc2guZGF0YQAAAAAYYzJzaENdv0t9m1biBNXQoo326e0AAABsY2JvcqRqZXhjbHVzaW9uc4GiZXN0YXJ0FGZsZW5ndGgZu3RjYWxnZnNoYTI1NmRoYXNoWCCxTlZtqVpUsJJMtNidyZUDBnFoNFS8IWhmboKFrzsthmNwYWROAAAAAAAAAAAAAAAAAAAAAAIQanVtYgAAAEFqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmFjdGlvbnMudjIAAAAAGGMyc2iBndg0sJQ7HmBHvcoKJqyNAAABx2Nib3KhZ2FjdGlvbnOCpGZhY3Rpb25sYzJwYS5jcmVhdGVka2Rlc2NyaXB0aW9ueCBDcmVhdGVkIGJ5IEdvb2dsZSBHZW5lcmF0aXZlIEFJLnFkaWdpdGFsU291cmNlVHlwZXhGaHR0cDovL2N2LmlwdGMub3JnL25ld3Njb2Rlcy9kaWdpdGFsc291cmNldHlwZS90cmFpbmVkQWxnb3JpdGhtaWNNZWRpYWpwYXJhbWV0ZXJzoWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIB3Sm6VzZvrTBH1ufsJaC2UC3IKL3zdDUiK8GacPeQ9Ao2ZhY3Rpb25rYzJwYS5lZGl0ZWRrZGVzY3JpcHRpb254KEFwcGxpZWQgaW1wZXJjZXB0aWJsZSBTeW50aElEIHdhdGVybWFyay5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWEAAAoKanVtYgAAAERqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmluZ3JlZGllbnQudjMAAAAAGGMyc2ie9QyHJc44xn0EB0Fh+9VZAAAJvmNib3KmaWRjOmZvcm1hdGppbWFnZS9qcGVnbHJlbGF0aW9uc2hpcGdpbnB1dFRvcXZhbGlkYXRpb25SZXN1bHRzom5hY3RpdmVNYW5pZmVzdKNnZmFpbHVyZYBnc3VjY2Vzc4uiZGNvZGVzdGltZVN0YW1wLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzNhZDg2MjAtZWQ2My1hNDEyLTQwOWYtNGQzM2RjNTRmNzEzL2MycGEuc2lnbmF0dXJlomRjb2RlcXRpbWVTdGFtcC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3M2FkODYyMC1lZDYzLWE0MTItNDA5Zi00ZDMzZGM1NGY3MTMvYzJwYS5zaWduYXR1cmWiZGNvZGV4IXNpZ25pbmdDcmVkZW50aWFsLm9jc3Aubm90UmV2b2tlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzNhZDg2MjAtZWQ2My1hNDEyLTQwOWYtNGQzM2RjNTRmNzEzL2MycGEuc2lnbmF0dXJlomRjb2RleBlzaWduaW5nQ3JlZGVudGlhbC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3M2FkODYyMC1lZDYzLWE0MTItNDA5Zi00ZDMzZGM1NGY3MTMvYzJwYS5zaWduYXR1cmWiZGNvZGV4HWNsYWltU2lnbmF0dXJlLmluc2lkZVZhbGlkaXR5Y3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3M2FkODYyMC1lZDYzLWE0MTItNDA5Zi00ZDMzZGM1NGY3MTMvYzJwYS5zaWduYXR1cmWiZGNvZGV4GGNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzNhZDg2MjAtZWQ2My1hNDEyLTQwOWYtNGQzM2RjNTRmNzEzL2MycGEuc2lnbmF0dXJlomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3M2FkODYyMC1lZDYzLWE0MTItNDA5Zi00ZDMzZGM1NGY3MTMvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzNhZDg2MjAtZWQ2My1hNDEyLTQwOWYtNGQzM2RjNTRmNzEzL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjKiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseF1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjczYWQ4NjIwLWVkNjMtYTQxMi00MDlmLTRkMzNkYzU0ZjcxMy9jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGGiZGNvZGV4I2luZ3JlZGllbnQuY2xhaW1TaWduYXR1cmUudmFsaWRhdGVkY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3M2FkODYyMC1lZDYzLWE0MTItNDA5Zi00ZDMzZGM1NGY3MTMvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgYYXNzZXJ0aW9uLmRhdGFIYXNoLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3M2FkODYyMC1lZDYzLWE0MTItNDA5Zi00ZDMzZGM1NGY3MTMvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhbWluZm9ybWF0aW9uYWyAcGluZ3JlZGllbnREZWx0YXOEonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjczYWQ4NjIwLWVkNjMtYTQxMi00MDlmLTRkMzNkYzU0ZjcxMy9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjc2ODhhNzZiLTUxYTEtZWQ4ZS04NjUzLTQzOWYxZDVjOTIyZS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjZmYTM4ZTc2LTE3YWUtYzkxOC1hNzBlLTRmYzRlMTFhNWIzMC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdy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bGFpbV9nZW5lcmF0b3JfaW5mb6JkbmFtZXgiR29vZ2xlIEMyUEEgQ29yZSBHZW5lcmF0b3IgTGlicmFyeWd2ZXJzaW9udTEwMTQ4NjgyNjQ6MTAxNDg2ODI2NHJjcmVhdGVkX2Fzc2VydGlvbnODomN1cmx4LXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M2RoYXNoWCBk1qG+ccU1XjCO8prPHrTVgg3Nz2C3kckq0H1tUr3z+6JjdXJseCpzZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjJkaGFzaFggCL1ueIYYoQ2brZMpZ+H/aT242wguXPWk/tQa0vF3sf2iY3VybHgpc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGFkaGFzaFggnebzCrSfnUGcj/ZuSO1+CANfnVB61+PpDFejL7/EdB9pc2lnbmF0dXJleBlzZWxmI2p1bWJmPWMycGEuc2lnbmF0dXJlY2FsZ2ZzaGEyNTYAAA1lanVtYgAAAClqdW1kYzJhcwARABCAAACqADibcQNjMnBhLmFzc2VydGlvbnMAAAAAtGp1bWIAAABAanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5oYXNoLmRhdGEAAAAAGGMyc2gT1ktepzQDr2gdFyaTwigyAAAAbGNib3KkamV4Y2x1c2lvbnOBomVzdGFydBkWVGZsZW5ndGgZ3jpjYWxnZnNoYTI1NmRoYXNoWCBvntk48QvkAXGeGn4NpKk3a59EZX19nN5OU7ctwp8IK2NwYWRMAAAAAAAAAAAAAAAAAAAB5mp1bWIAAABBanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5hY3Rpb25zLnYyAAAAABhjMnNoa8cGHmxJFOOZxSJFL9pUaQAAAZ1jYm9yoWdhY3Rpb25zgqNmYWN0aW9ua2MycGEub3BlbmVka2Rlc2NyaXB0aW9ucE9wZW5lZCBieSBHb29nbGVqcGFyYW1ldGVyc6FraW5ncmVkaWVudHOBomN1cmx4LXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M2RoYXNoWCBk1qG+ccU1XjCO8prPHrTVgg3Nz2C3kckq0H1tUr3z+6NmYWN0aW9ub2MycGEudHJhbnNjb2RlZHFkaWdpdGFsU291cmNlVHlwZXhGaHR0cDovL2N2LmlwdGMub3JnL25ld3Njb2Rlcy9kaWdpdGFsc291cmNldHlwZS9hbGdvcml0aG1pY2FsbHlFbmhhbmNlZGpwYXJhbWV0ZXJzoWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIGTWob5xxTVeMI7yms8etNWCDc3PYLeRySrQfW1SvfP7AAAKmmp1bWIAAABEanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5pbmdyZWRpZW50LnYzAAAAABhjMnNoaDNK4vIo/g9ml7+k/XprFAAACk5jYm9ypWlkYzpmb3JtYXRqaW1hZ2UvanBlZ2xyZWxhdGlvbnNoaXBocGFyZW50T2ZxdmFsaWRhdGlvblJlc3VsdHOibmFjdGl2ZU1hbmlmZXN0o2dmYWlsdXJlgGdzdWNjZXNzi6JkY29kZXN0aW1lU3RhbXAudmFsaWRhdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplZjMxYjhmMi1kMGZhLWY2MTgtOGRiZS00NjFlNmRiMjMxNzAvYzJwYS5zaWduYXR1cmWiZGNvZGVxdGltZVN0YW1wLnRydXN0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MC9jMnBhLnNpZ25hdHVyZaJkY29kZXghc2lnbmluZ0NyZWRlbnRpYWwub2NzcC5ub3RSZXZva2VkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplZjMxYjhmMi1kMGZhLWY2MTgtOGRiZS00NjFlNmRiMjMxNzAvYzJwYS5zaWduYXR1cmWiZGNvZGV4GXNpZ25pbmdDcmVkZW50aWFsLnRydXN0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MC9jMnBhLnNpZ25hdHVyZaJkY29kZXgdY2xhaW1TaWduYXR1cmUuaW5zaWRlVmFsaWRpdHljdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MC9jMnBhLnNpZ25hdHVyZaJkY29kZXgYY2xhaW1TaWduYXR1cmUudmFsaWRhdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplZjMxYjhmMi1kMGZhLWY2MTgtOGRiZS00NjFlNmRiMjMxNzAvYzJwYS5zaWduYXR1cmWiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhec2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplZjMxYjhmMi1kMGZhLWY2MTgtOGRiZS00NjFlNmRiMjMxNzAvYzJwYS5hc3NlcnRpb25zL2MycGEuYWN0aW9ucy52MqJkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZWYzMWI4ZjItZDBmYS1mNjE4LThkYmUtNDYxZTZkYjIzMTcwL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YaJkY29kZXgjaW5ncmVkaWVudC5jbGFpbVNpZ25hdHVyZS52YWxpZGF0ZWRjdXJseGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzomRjb2RleBhhc3NlcnRpb24uZGF0YUhhc2gubWF0Y2hjdXJseF1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MC9jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGFtaW5mb3JtYXRpb25hbIBwaW5ncmVkaWVudERlbHRhc4WidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZWYzMWI4ZjItZDBmYS1mNjE4LThkYmUtNDYxZTZkYjIzMTcwL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbICidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzNhZDg2MjAtZWQ2My1hNDEyLTQwOWYtNGQzM2RjNTRmNzEzL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbICidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzY4OGE3NmItNTFhMS1lZDhlLTg2NTMtNDM5ZjFkNWM5MjJlL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbICidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZTczZDhhZmQtOGY3MC1lOGFlLTRhMGItNDkyNWFjMTNmM2U1L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbICidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NmZhMzhlNzYtMTdhZS1jOTE4LWE3MGUtNGZjNGUxMWE1YjMwL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbIBuYWN0aXZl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cmVhdGVkX2Fzc2VydGlvbnODomN1cmx4LXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M2RoYXNoWCC9IZJUM+z5BNFYGjlOW/PCldz+MhtLInUp/XW8OlziDaJjdXJseCpzZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjJkaGFzaFgg6dR209xqgrFmPS0F1ADqnHZ+skIRAuMoGbjwp/o05jyiY3VybHgpc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGFkaGFzaFggVv4vKKQgcT7qNueTJtmnEml2XrLHJjo4IuYdMHkRHGhpc2lnbmF0dXJleBlzZWxmI2p1bWJmPWMycGEuc2lnbmF0dXJlY2FsZ2ZzaGEyNTYAAA5banVtYgAAAClqdW1kYzJhcwARABCAAACqADibcQNjMnBhLmFzc2VydGlvbnMAAAAAtGp1bWIAAABAanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5oYXNoLmRhdGEAAAAAGGMyc2jUqO6DAzbg3vabiTUCsNiKAAAAbGNib3KkamV4Y2x1c2lvbnOBomVzdGFydBRmbGVuZ3RoGgABAg9jYWxnZnNoYTI1NmRoYXNoWCB7sIW0FKzJtoGRRNf+sA0+CEDrI1P4k2L7tLfpnNXIgWNwYWRMAAAAAAAAAAAAAAAAAAACEGp1bWIAAABBanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5hY3Rpb25zLnYyAAAAABhjMnNoSfgz9thckC1nsI+tYYN21QAAAcdjYm9yoWdhY3Rpb25zgqRmYWN0aW9ubGMycGEuY3JlYXRlZGtkZXNjcmlwdGlvbnggQ3JlYXRlZCBieSBHb29nbGUgR2VuZXJhdGl2ZSBBSS5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWFqcGFyYW1ldGVyc6FraW5ncmVkaWVudHOBomN1cmx4LXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M2RoYXNoWCC9IZJUM+z5BNFYGjlOW/PCldz+MhtLInUp/XW8OlziDaNmYWN0aW9ua2MycGEuZWRpdGVka2Rlc2NyaXB0aW9ueChBcHBsaWVkIGltcGVyY2VwdGlibGUgU3ludGhJRCB3YXRlcm1hcmsucWRpZ2l0YWxTb3VyY2VUeXBleEZodHRwOi8vY3YuaXB0Yy5vcmcvbmV3c2NvZGVzL2RpZ2l0YWxzb3VyY2V0eXBlL3RyYWluZWRBbGdvcml0aG1pY01lZGlhAAALZmp1bWIAAABEanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5pbmdyZWRpZW50LnYzAAAAABhjMnNoOOv2EQ/joZgWDVBiate0jwAACxpjYm9ypmlkYzpmb3JtYXRqaW1hZ2UvanBlZ2xyZWxhdGlvbnNoaXBnaW5wdXRUb3F2YWxpZGF0aW9uUmVzdWx0c6JuYWN0aXZlTWFuaWZlc3SjZ2ZhaWx1cmWAZ3N1Y2Nlc3OLomRjb2Rlc3RpbWVTdGFtcC52YWxpZGF0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjVjMTA4YTQ2LWM2M2ItOWQyNy05MDI1LTRlNGFhMjgzYTI4Yy9jMnBhLnNpZ25hdHVyZaJkY29kZXF0aW1lU3RhbXAudHJ1c3RlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWMxMDhhNDYtYzYzYi05ZDI3LTkwMjUtNGU0YWEyODNhMjhjL2MycGEuc2lnbmF0dXJlomRjb2RleCFzaWduaW5nQ3JlZGVudGlhbC5vY3NwLm5vdFJldm9rZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjVjMTA4YTQ2LWM2M2ItOWQyNy05MDI1LTRlNGFhMjgzYTI4Yy9jMnBhLnNpZ25hdHVyZaJkY29kZXgZc2lnbmluZ0NyZWRlbnRpYWwudHJ1c3RlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWMxMDhhNDYtYzYzYi05ZDI3LTkwMjUtNGU0YWEyODNhMjhjL2MycGEuc2lnbmF0dXJlomRjb2RleB1jbGFpbVNpZ25hdHVyZS5pbnNpZGVWYWxpZGl0eWN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWMxMDhhNDYtYzYzYi05ZDI3LTkwMjUtNGU0YWEyODNhMjhjL2MycGEuc2lnbmF0dXJlomRjb2RleBhjbGFpbVNpZ25hdHVyZS52YWxpZGF0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjVjMTA4YTQ2LWM2M2ItOWQyNy05MDI1LTRlNGFhMjgzYTI4Yy9jMnBhLnNpZ25hdHVyZaJkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWMxMDhhNDYtYzYzYi05ZDI3LTkwMjUtNGU0YWEyODNhMjhjL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjOiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseF5zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjVjMTA4YTQ2LWM2M2ItOWQyNy05MDI1LTRlNGFhMjgzYTI4Yy9jMnBhLmFzc2VydGlvbnMvYzJwYS5hY3Rpb25zLnYyomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo1YzEwOGE0Ni1jNjNiLTlkMjctOTAyNS00ZTRhYTI4M2EyOGMvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhomRjb2RleCNpbmdyZWRpZW50LmNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWMxMDhhNDYtYzYzYi05ZDI3LTkwMjUtNGU0YWEyODNhMjhjL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjOiZGNvZGV4GGFzc2VydGlvbi5kYXRhSGFzaC5tYXRjaGN1cmx4XXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWMxMDhhNDYtYzYzYi05ZDI3LTkwMjUtNGU0YWEyODNhMjhjL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YW1pbmZvcm1hdGlvbmFsgHBpbmdyZWRpZW50RGVsdGFzhqJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo1YzEwOGE0Ni1jNjNiLTlkMjctOTAyNS00ZTRhYTI4M2EyOGMvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplZjMxYjhmMi1kMGZhLWY2MTgtOGRiZS00NjFlNmRiMjMxNzAvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGH/6/foSlAAAQAAAAIAAfXGanVtYnOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjczYWQ4NjIwLWVkNjMtYTQxMi00MDlmLTRkMzNkYzU0ZjcxMy9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjc2ODhhNzZiLTUxYTEtZWQ4ZS04NjUzLTQzOWYxZDVjOTIyZS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjZmYTM4ZTc2LTE3YWUtYzkxOC1hNzBlLTRmYzRlMTFhNWIzMC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAbmFjdGl2ZU1hbmlmZXN0omN1cmx4PnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWMxMDhhNDYtYzYzYi05ZDI3LTkwMjUtNGU0YWEyODNhMjhjZGhhc2hYII2ufzjbzh1Rk/RtpwS/yfVsOWH+Ha+R6IPprsHD35EdbmNsYWltU2lnbmF0dXJlomN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWMxMDhhNDYtYzYzYi05ZDI3LTkwMjUtNGU0YWEyODNhMjhjL2MycGEuc2lnbmF0dXJlZGhhc2hYIPIBxyd/XFToG2yrV2zJwKiTrLgcdfAGpr1Wa5CMuRtQa2Rlc2NyaXB0aW9ucklucHV0IGluZ3JlZGllbnQgMAAAJG9qdW1iAAAAR2p1bWRjMm1hABEAEIAAAKoAOJtxA3VybjpjMnBhOjBmOTJiN2FiLTQ2MWUtMTRhYS03NDAzLTQ3YzgyNDZkZDcxMgAAABMDanVtYgAAAChqdW1kYzJjcwARABCAAACqADibcQNjMnBhLnNpZ25hdHVyZQAAABLTY2JvctKEWQYqogEmGCGCWQM+MIIDOjCCAsCgAwIBAgIUAMiIjl9vIzBAUGKTa93SW5SwhqowCgYIKoZIzj0EAwMwUTELMAkGA1UEBhMCVVMxEzARBgNVBAoMCkdvb2dsZSBMTEMxLTArBgNVBAMMJEdvb2dsZSBDMlBBIE1lZGlhIFNlcnZpY2VzIDFQIElDQSBHMzAeFw0yNjA5MDExNDMzMjBaFw0yNzA4MjcxNDMzMTlaMGsxCzAJBgNVBAYTAlVTMRMwEQYDVQQKEwpHb29nbGUgTExDMRwwGgYDVQQLExNHb29nbGUgU3lzdGVtIDYwMDMyMSkwJwYDVQQDEyBHb29nbGUgTWVkaWEgUHJvY2Vzc2luZyBTZXJ2aWNlczBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABAW5wZ1APJmYoSuSOFsJLaSDDTk+417Aub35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qgA4m3EDYzJwYS5jbGFpbS52MgAAAAHlY2JvcqVqaW5zdGFuY2VJRHgkOWE5YTkyNTMtMDM1YS00ZGQ4LWM0NDctNDM5YjYyNjIxZjg4dGNsYWltX2dlbmVyYXRvcl9pbmZvomRuYW1leCJHb29nbGUgQzJQQSBDb3JlIEdlbmVyYXRvciBMaWJyYXJ5Z3ZlcnNpb251MTAxNTIxODkxMToxMDE1MjE4OTExcmNyZWF0ZWRfYXNzZXJ0aW9uc4OiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIP09/h+f027PiW5bXfuOwBTElvpH0NrajpyExFU4z3HromN1cmx4KnNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuYWN0aW9ucy52MmRoYXNoWCAtMX6NfBVCWu1tVATbwNH3EZtHPNzdTUkn4dUFQh3cJaJjdXJseClzZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YWRoYXNoWCCADHU7hu/uCAG6nl7hC1VctBSXtY1jOfYMPEzM1RNbT2lzaWduYXR1cmV4GXNlbGYjanVtYmY9YzJwYS5zaWduYXR1cmVjYWxnZnNoYTI1NgAADwlqdW1iAAAAKWp1bWRjMmFzABEAEIAAAKoAOJtxA2MycGEuYXNzZXJ0aW9ucwAAAAC0anVtYgAAAEBqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmhhc2guZGF0YQAAAAAYYzJzaNNuiric9BCXSh52/BehNCoAAABsY2JvcqRqZXhjbHVzaW9uc4GiZXN0YXJ0FGZsZW5ndGgaAAEmfmNhbGdmc2hhMjU2ZGhhc2hYIK9Ry/8e/8h3Q41ZaBJovKu4uPa9TJ08crMaHce3paw7Y3BhZEwAAAAAAAAAAAAAAAAAAAIQanVtYgAAAEFqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmFjdGlvbnMudjIAAAAAGGMyc2gMSi9wVuZt2x70ZIb9LMnXAAABx2Nib3KhZ2FjdGlvbnOCpGZhY3Rpb25sYzJwYS5jcmVhdGVka2Rlc2NyaXB0aW9ueCBDcmVhdGVkIGJ5IEdvb2dsZSBHZW5lcmF0aXZlIEFJLnFkaWdpdGFsU291cmNlVHlwZXhGaHR0cDovL2N2LmlwdGMub3JnL25ld3Njb2Rlcy9kaWdpdGFsc291cmNldHlwZS90cmFpbmVkQWxnb3JpdGhtaWNNZWRpYWpwYXJhbWV0ZXJzoWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIP09/h+f027PiW5bXfuOwBTElvpH0NrajpyExFU4z3Hro2ZhY3Rpb25rYzJwYS5lZGl0ZWRrZGVzY3JpcHRpb254KEFwcGxpZWQgaW1wZXJjZXB0aWJsZSBTeW50aElEIHdhdGVybWFyay5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWEAAAwUanVtYgAAAERqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmluZ3JlZGllbnQudjMAAAAAGGMyc2jcOAZ6rREcvhrqYHyowYvVAAALyGNib3KmaWRjOmZvcm1hdGppbWFnZS9qcGVnbHJlbGF0aW9uc2hpcGdpbnB1dFRvcXZhbGlkYXRpb25SZXN1bHRzom5hY3RpdmVNYW5pZmVzdKNnZmFpbHVyZYBnc3VjY2Vzc4uiZGNvZGVzdGltZVN0YW1wLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDExNjg2MTgtYWFkNi0zM2JiLWIwNDEtNGQzMWMwZjdlNzE2L2MycGEuc2lnbmF0dXJlomRjb2RlcXRpbWVTdGFtcC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5zaWduYXR1cmWiZGNvZGV4IXNpZ25pbmdDcmVkZW50aWFsLm9jc3Aubm90UmV2b2tlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDExNjg2MTgtYWFkNi0zM2JiLWIwNDEtNGQzMWMwZjdlNzE2L2MycGEuc2lnbmF0dXJlomRjb2RleBlzaWduaW5nQ3JlZGVudGlhbC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5zaWduYXR1cmWiZGNvZGV4HWNsYWltU2lnbmF0dXJlLmluc2lkZVZhbGlkaXR5Y3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5zaWduYXR1cmWiZGNvZGV4GGNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDExNjg2MTgtYWFkNi0zM2JiLWIwNDEtNGQzMWMwZjdlNzE2L2MycGEuc2lnbmF0dXJlomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDExNjg2MTgtYWFkNi0zM2JiLWIwNDEtNGQzMWMwZjdlNzE2L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjKiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseF1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGGiZGNvZGV4I2luZ3JlZGllbnQuY2xhaW1TaWduYXR1cmUudmFsaWRhdGVkY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgYYXNzZXJ0aW9uLmRhdGFIYXNoLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhbWluZm9ybWF0aW9uYWyAcGluZ3JlZGllbnREZWx0YXOHonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjVjMTA4YTQ2LWM2M2ItOWQyNy05MDI1LTRlNGFhMjgzYTI4Yy9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjczYWQ4NjIwLWVkNjMtYTQxMi00MDlmLTRkMzNkYzU0ZjcxMy9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjc2ODhhNzZiLTUxYTEtZWQ4ZS04NjUzLTQzOWYxZDVjOTIyZS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjZmYTM4ZTc2LTE3YWUtYzkxOC1hNzBlLTRmYzRlMTFhNWIzMC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAbmFjdGl2ZU1hbmlmZXN0omN1cmx4PnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDExNjg2MTgtYWFkNi0zM2JiLWIwNDEtNGQzMWMwZjdlNzE2ZGhhc2hYIA2uex3PB/sq4D7LyhgH/n56b3m9dmlrgXRKQgqmxCp8bmNsYWltU2lnbmF0dXJlomN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDExNjg2MTgtYWFkNi0zM2JiLWIwNDEtNGQzMWMwZjdlNzE2L2MycGEuc2lnbmF0dXJlZGhhc2hYIM6XaOGrhRTVQWMoKmOIA9tOPmwdv0sICwu4RVoj1k+Ta2Rlc2NyaXB0aW9ucklucHV0IGluZ3JlZGllbnQgMAAAJR1qdW1iAAAAR2p1bWRjMm1hABEAEIAAAKoAOJtxA3VybjpjMnBhOjNiM2VhMDhlLTYwMDctYTg4Ni1lMTI1LTQ2ZjdiNjQ3ZjUzZgAAABMDanVtYgAAAChqdW1kYzJjcwARABCAAACqADibcQNjMnBhLnNpZ25hdHVyZQAAABLTY2JvctKEWQYqogEmGCGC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cgARABCAAACqADibcRNjMnBhLmhhc2guZGF0YQAAAAAYYzJzaGNq9jVR0Rw3gtaG8QUHCfsAAABsY2JvcqRqZXhjbHVzaW9uc4GiZXN0YXJ0FGZsZW5ndGgaAAFLm2NhbGdmc2hhMjU2ZGhhc2hYIHMTrPKnmSvVhTbNLH0JUQM028v+/qK29WPsMtyMMmsWY3BhZEwAAAAAAAAAAAAAAAAAAAIQanVtYgAAAEFqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmFjdGlvbnMudjIAAAAAGGMyc2gTav+24X4oU2xYRhJrXD+WAAABx2Nib3KhZ2FjdGlvbnOCpGZhY3Rpb25sYzJwYS5jcmVhdGVka2Rlc2NyaXB0aW9ueCBDcmVhdGVkIGJ5IEdvb2dsZSBHZW5lcmF0aXZlIEFJLnFkaWdpdGFsU291cmNlVHlwZXhGaHR0cDovL2N2LmlwdGMub3JnL25ld3Njb2Rlcy9kaWdpdGFsc291cmNldHlwZS90cmFpbmVkQWxnb3JpdGhtaWNNZWRpYWpwYXJhbWV0ZXJzoWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIE5FD76c9jYu+90JlQMaGgayYe6/8lsdp3o/DuTfhw0ko2ZhY3Rpb25rYzJwYS5lZGl0ZWRrZGVzY3JpcHRpb254KEFwcGxpZWQgaW1wZXJjZXB0aWJsZSBTeW50aElEIHdhdGVybWFyay5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWEAAAzCanVtYgAAAERqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmluZ3JlZGllbnQudjMAAAAAGGMyc2i3nNlB+ks53VYxdx9TCAXVAAAMdmNib3KmaWRjOmZvcm1hdGppbWFnZS9qcGVnbHJlbGF0aW9uc2hpcGdpbnB1dFRvcXZhbGlkYXRpb25SZXN1bHRzom5hY3RpdmVNYW5pZmVzdKNnZmFpbHVyZYBnc3VjY2Vzc4uiZGNvZGVzdGltZVN0YW1wLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6MGY5MmI3YWItNDYxZS0xNGFhLTc0MDMtNDdjODI0NmRkNzEyL2MycGEuc2lnbmF0dXJlomRjb2RlcXRpbWVTdGFtcC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTowZjkyYjdhYi00NjFlLTE0YWEtNzQwMy00N2M4MjQ2ZGQ3MTIvYzJwYS5zaWduYXR1cmWiZGNvZGV4IXNpZ25pbmdDcmVkZW50aWFsLm9jc3Aubm90UmV2b2tlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6MGY5MmI3YWItNDYxZS0xNGFhLTc0MDMtNDdjODI0NmRkNzEyL2MycGEuc2lnbmF0dXJlomRjb2RleBlzaWduaW5nQ3JlZGVudGlhbC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTowZjkyYjdhYi00NjFlLTE0YWEtNzQwMy00N2M4MjQ2ZGQ3MTIvYzJwYS5zaWduYXR1cmWiZGNvZGV4HWNsYWltU2lnbmF0dXJlLmluc2lkZVZhbGlkaXR5Y3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTowZjkyYjdhYi00NjFlLTE0YWEtNzQwMy00N2M4MjQ2ZGQ3MTIvYzJwYS5zaWduYXR1cmWiZGNvZGV4GGNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6MGY5MmI3YWItNDYxZS0xNGFhLTc0MDMtNDdjODI0NmRkNzEyL2MycGEuc2lnbmF0dXJlomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTowZjkyYjdhYi00NjFlLTE0YWEtNzQwMy00N2M4MjQ2ZGQ3MTIvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6MGY5MmI3YWItNDYxZS0xNGFhLTc0MDMtNDdjODI0NmRkNzEyL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjKiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseF1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjBmOTJiN2FiLTQ2MWUtMTRhYS03NDAzLTQ3YzgyNDZkZDcxMi9jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGGiZGNvZGV4I2luZ3JlZGllbnQuY2xhaW1TaWduYXR1cmUudmFsaWRhdGVkY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTowZjkyYjdhYi00NjFlLTE0YWEtNzQwMy00N2M4MjQ2ZGQ3MTIvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgYYXNzZXJ0aW9uLmRhdGFIYXNoLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTowZjkyYjdhYi00NjFlLTE0YWEtNzQwMy00N2M4MjQ2ZGQ3MTIvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhbWluZm9ybWF0aW9uYWyAcGluZ3JlZGllbnREZWx0YXOIonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjBmOTJiN2FiLTQ2MWUtMTRhYS03NDAzLTQ3YzgyNDZkZDcxMi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjVjMTA4YTQ2LWM2M2ItOWQyNy05MDI1LTRlNGFhMjgzYTI4Yy9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjczYWQ4NjIwLWVkNjMtYTQxMi00MDlmLTRkMzNkYzU0ZjcxMy9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjc2ODhhNzZiLTUxYTEtZWQ4ZS04NjUzLTQzOWYxZDVjOTIyZS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjZmYTM4ZTc2LTE3YWUtYzkxOC1hNzBlLTRmYzRlMTFhNWIzMC9jMnBhLmFzc2VydGlvbnMvYzJwYS5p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YzM5NGFjdGNsYWltX2dlbmVyYXRvcl9pbmZvomRuYW1leCJHb29nbGUgQzJQQSBDb3JlIEdlbmVyYXRvciBMaWJyYXJ5Z3ZlcnNpb251MTAxNTIxODkxMToxMDE1MjE4OTExcmNyZWF0ZWRfYXNzZXJ0aW9uc4OiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIAQPBbchkvTcS8OkCexpn4+7qcI5dr5ot3J9hSKqZJg6omN1cmx4KnNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuYWN0aW9ucy52MmRoYXNoWCDNhSLnIA4nt/SR6zoEBa3dIyrAnxm6D9XB95yf5OOd3aJjdXJseClzZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YWRoYXNoWCDfIsvwKt0d3exkO+haSX0cSeYZagGcAzBzyOcGbdesG2lzaWduYXR1cmV4GXNlbGYjanVtYmY9YzJwYS5zaWduYXR1cmVjYWxnZnNoYTI1NgAAEGVqdW1iAAAAKWp1bWRjMmFzABEAEIAAAKoAOJtxA2MycGEuYXNzZXJ0aW9ucwAAAAC0anVtYgAAAEBqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmhhc2guZGF0YQAAAAAYYzJzaItEvFphuIM+vFHlG9G4v4gAAABsY2JvcqRqZXhjbHVzaW9uc4GiZXN0YXJ0FGZsZW5ndGgaAAFxZmNhbGdmc2hhMjU2ZGhhc2hYIDfKyCf8emuIfT6mYN0UL0yV+kR5mjV0RA5oLEWNHhxPY3BhZEwAAAAAAAAAAAAAAAAAAAIQanVtYgAAAEFqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmFjdGlvbnMudjIAAAAAGGMyc2iQm9aulookwe4pwDXdmyIEAAABx2Nib3KhZ2FjdGlvbnOCpGZhY3Rpb25sYzJwYS5jcmVhdGVka2Rlc2NyaXB0aW9ueCBDcmVhdGVkIGJ5IEdvb2dsZSBHZW5lcmF0aXZlIEFJLnFkaWdpdGFsU291cmNlVHlwZXhGaHR0cDovL2N2LmlwdGMub3JnL25ld3Njb2Rlcy9kaWdpdGFsc291cmNldHlwZS90cmFpbmVkQWxnb3JpdGhtaWNNZWRpYWpwYXJhbWV0ZXJzoWtpbmdyZWRpZW50c4GiY3VybHgtc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzZGhhc2hYIAQPBbchkvTcS8OkCexpn4+7qcI5dr5ot3J9hSKqZJg6o2ZhY3Rpb25rYzJwYS5lZGl0ZWRrZGVzY3JpcHRpb254KEFwcGxpZWQgaW1wZXJjZXB0aWJsZSBTeW50aElEIHdhdGVybWFyay5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWEAAA1wanVtYgAAAERqdW1kY2JvcgARABCAAACqADibcRNjMnBhLmluZ3JlZGllbnQudjMAAAAAGGMyc2hjgT3Ze5KAXkfZfZ9R1MM4AAANJGNib3KmaWRjOmZvcm1hdGppbWFnZS9qcGVnbHJlbGF0aW9uc2hpcGdpbnB1dFRvcXZhbGlkYXRpb25SZXN1bHRzom5hY3RpdmVNYW5pZmVzdKNnZmFpbHVyZYBnc3VjY2Vzc4uiZGNvZGVzdGltZVN0YW1wLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6M2IzZWEwOGUtNjAwNy1hODg2LWUxMjUtNDZmN2I2NDdmNTNmL2MycGEuc2lnbmF0dXJlomRjb2RlcXRpbWVTdGFtcC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTozYjNlYTA4ZS02MDA3LWE4ODYtZTEyNS00NmY3YjY0N2Y1M2YvYzJwYS5zaWduYXR1cmWiZGNvZGV4IXNpZ25pbmdDcmVkZW50aWFsLm9jc3Aubm90UmV2b2tlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6M2IzZWEwOGUtNjAwNy1hODg2LWUxMjUtNDZmN2I2NDdmNTNmL2MycGEuc2lnbmF0dXJlomRjb2RleBlzaWduaW5nQ3JlZGVudGlhbC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTozYjNlYTA4ZS02MDA3LWE4ODYtZTEyNS00NmY3YjY0N2Y1M2YvYzJwYS5zaWduYXR1cmWiZGNvZGV4HWNsYWltU2lnbmF0dXJlLmluc2lkZVZhbGlkaXR5Y3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTozYjNlYTA4ZS02MDA3LWE4ODYtZTEyNS00NmY3YjY0N2Y1M2YvYzJwYS5zaWduYXR1cmWiZGNvZGV4GGNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6M2IzZWEwOGUtNjAwNy1hODg2LWUxMjUtNDZmN2I2NDdmNTNmL2MycGEuc2lnbmF0dXJlomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTozYjNlYTA4ZS02MDA3LWE4ODYtZTEyNS00NmY3YjY0N2Y1M2YvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6M2IzZWEwOGUtNjAwNy1hODg2LWUxMjUtNDZmN2I2NDdmNTNmL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjKiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseF1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjNiM2VhMDhlLTYwMDctYTg4Ni1lMTI1LTQ2ZjdiNjQ3ZjUzZi9jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGGiZGNvZGV4I2luZ3JlZGllbnQuY2xhaW1TaWduYXR1cmUudmFsaWRhdGVkY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTozYjNlYTA4ZS02MDA3LWE4ODYtZTEyNS00NmY3YjY0N2Y1M2YvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgYYXNzZXJ0aW9uLmRhdGFIYXNoLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTozYjNlYTA4ZS02MDA3LWE4ODYtZTEyNS00NmY3YjY0N2Y1M2YvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhbWluZm9ybWF0aW9uYWyAcGluZ3JlZGllbnREZWx0YXOJonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjNiM2VhMDhlLTYwMDctYTg4Ni1lMTI1LTQ2ZjdiNjQ3ZjUzZi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjBmOTJiN2FiLTQ2MWUtMTRhYS03NDAzLTQ3YzgyNDZkZDcxMi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjVjMTA4YTQ2LWM2M2ItOWQyNy05MDI1LTRlNGFhMjgzYTI4Yy9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjczYWQ4NjIwLWVkNjMtYTQxMi00MDlmLTRkMzNkYzU0ZjcxMy9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjc2ODhhNzZiLTUxYTEtZWQ4ZS04NjUzLTQzOWYxZDVjOTIyZS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjZmYTM4ZTc2LTE3YWUtYzkxOC1hNzBlLTRmYzRlMTFhNWIzMC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAbmFjdGl2ZU1hbmlmZXN0omN1cmx4PnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6M2IzZWEwOGUtNjAwNy1hODg2LWUxMjUtNDZmN2I2NDdmNTNmZGhhc2hYIJa/a8a8Q5m+EoDMWyDZFYHowN9bKloC+hFJkZh2lr0IbmNsYWltU2lnbmF0dXJlomN1cmx4TXNlbGYjanVtYmY9L2MycGEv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YmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M19fMWRoYXNoWCCvWL0uvdi3D9a6Vp5nRyqIV3avpVUEokA13EsvrQ3qnaJjdXJseCpzZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjJkaGFzaFggj31lgFOOw9cGzE3Chs1KsNr0X3Q6UF1Ojxl6pLAO7gSiY3VybHgpc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGFkaGFzaFggoeZ6SLlbRuQTZOw0t1uWnfW+ThmmI1iaavGeowkd3DNpc2lnbmF0dXJleBlzZWxmI2p1bWJmPWMycGEuc2lnbmF0dXJlY2FsZ2ZzaGEyNTYAAB2IanVtYgAAAClqdW1kYzJhcwARABCAAACqADibcQNjMnBhLmFzc2VydGlvbnMAAAAAtGp1bWIAAABAanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5oYXNoLmRhdGEAAAAAGGMyc2gXLn4bUiilxEy5oaU1xz5eAAAAbGNib3KkamV4Y2x1c2lvbnOBomVzdGFydBRmbGVuZ3RoGgABpLJjYWxnZnNoYTI1NmRoYXNoWCATeaCrL6dz+SnoGW5QXcZgjutgPpHFOECXHjKl8pdB+2NwYWRMAAAAAAAAAAAAAAAAAAACbmp1bWIAAABBanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5hY3Rpb25zLnYyAAAAABhjMnNov2qvlrMx1F0QXDCoar+KZAAAAiVjYm9yoWdhY3Rpb25zgqRmYWN0aW9ubGMycGEuY3JlYXRlZGtkZXNjcmlwdGlvbnggQ3JlYXRlZCBieSBHb29nbGUgR2VuZXJhdGl2ZSBBSS5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWFqcGFyYW1ldGVyc6FraW5ncmVkaWVudHOComN1cmx4LXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M2RoYXNoWCC50QjdbiSmIOHMt4M+wj4oqo1Cn/R1Orh38gc4NMq+VqJjdXJseDBzZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNfXzFkaGFzaFggr1i9Lr3Ytw/WulaeZ0cqiFd2r6VVBKJANdxLL60N6p2jZmFjdGlvbmtjMnBhLmVkaXRlZGtkZXNjcmlwdGlvbngoQXBwbGllZCBpbXBlcmNlcHRpYmxlIFN5bnRoSUQgd2F0ZXJtYXJrLnFkaWdpdGFsU291cmNlVHlwZXhGaHR0cDovL2N2LmlwdGMub3JnL25ld3Njb2Rlcy9kaWdpdGFsc291cmNldHlwZS90cmFpbmVkQWxnb3JpdGhtaWNNZWRpYQAADBdqdW1iAAAAR2p1bWRjYm9yABEAEIAAAKoAOJtxE2MycGEuaW5ncmVkaWVudC52M19fMQAAAAAYYzJzaFBOz6Wk7bxfF9Pm17bUOO0AAAvIY2JvcqZpZGM6Zm9ybWF0amltYWdlL2pwZWdscmVsYXRpb25zaGlwZ2lucHV0VG9xdmFsaWRhdGlvblJlc3VsdHOibmFjdGl2ZU1hbmlmZXN0o2dmYWlsdXJlgGdzdWNjZXNzi6JkY29kZXN0aW1lU3RhbXAudmFsaWRhdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5zaWduYXR1cmWiZGNvZGVxdGltZVN0YW1wLnRydXN0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLnNpZ25hdHVyZaJkY29kZXghc2lnbmluZ0NyZWRlbnRpYWwub2NzcC5ub3RSZXZva2VkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5zaWduYXR1cmWiZGNvZGV4GXNpZ25pbmdDcmVkZW50aWFsLnRydXN0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLnNpZ25hdHVyZaJkY29kZXgdY2xhaW1TaWduYXR1cmUuaW5zaWRlVmFsaWRpdHljdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLnNpZ25hdHVyZaJkY29kZXgYY2xhaW1TaWduYXR1cmUudmFsaWRhdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5zaWduYXR1cmWiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhec2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5hc3NlcnRpb25zL2MycGEuYWN0aW9ucy52MqJkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDExNjg2MTgtYWFkNi0zM2JiLWIwNDEtNGQzMWMwZjdlNzE2L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YaJkY29kZXgjaW5ncmVkaWVudC5jbGFpbVNpZ25hdHVyZS52YWxpZGF0ZWRjdXJseGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzomRjb2RleBhhc3NlcnRpb24uZGF0YUhhc2gubWF0Y2hjdXJseF1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGFtaW5mb3JtYXRpb25hbIBwaW5ncmVkaWVudERlbHRhc4eidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NDExNjg2MTgtYWFkNi0zM2JiLWIwNDEtNGQzMWMwZjdlNzE2L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbICidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWMxMDhhNDYtYzYzYi05ZDI3LTkwMjUtNGU0YWEyODNhMjhjL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbICidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZWYzMWI4ZjItZDBmYS1mNjE4LThkYmUtNDYxZTZkYjIzMTcwL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbICidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzNhZDg2MjAtZWQ2My1hNDEyLTQwOWYtNGQzM2RjNTRmNzEzL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbICidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NzY4OGE3NmItNTFhMS1lZDhlLTg2NTMtNDM5ZjFkNWM5MjJlL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbICidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6ZTczZDhhZmQtOGY3MC1lOGFlLTRhMGItNDkyNWFjMTNmM2U1L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbICidmluZ3JlZGllbnRBc3NlcnRpb25VUkl4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NmZhMzhlNzYtMTdhZS1jOTE4LWE3MGUtNGZjNGUxMWE1YjMwL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNwdmFsaWRhdGlvbkRlbHRhc6NnZmFpbHVyZYBnc3VjY2Vzc4BtaW5mb3JtYXRpb25hbIBuYWN0aXZlTWFuaWZlc3SiY3VybHg+c2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTZkaGFzaFggDa57Hc8H+yrgPsvKGAf+fnpveb12aWuBdEpCCqbEKnxuY2xhaW1TaWduYXR1cmWiY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5zaWduYXR1cmVkaGFzaFggzpdo4auFFNVBYygqY4gD204+bB2/SwgLC7hFWiPWT5NrZGVzY3JpcHRpb25ySW5wdXQgaW5ncmVkaWVudCAxAAAOHmp1bWIAAABEanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5pbmdyZWRpZW50LnYzAAAAABhjMnNouq2P/hnYtPTP14gEjaRNkQAADdJjYm9ypmlkYzpmb3JtYXRqaW1hZ2UvanBlZ2xyZWxhdGlvbnNoaXBnaW5wdXRUb3F2YWxpZGF0aW9uUmVzdWx0c6JuYWN0aXZlTWFuaWZlc3SjZ2ZhaWx1cmWAZ3N1Y2Nlc3OLomRjb2Rlc3RpbWVTdGFtcC52YWxpZGF0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjE1ZjliZTgxLWU0YTItY2IyZi0yMGZjLTQwYzFkMjZlNWQxOS9jMnBhLnNpZ25hdHVyZaJkY29kZXF0aW1lU3RhbXAudHJ1c3RlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6MTVmOWJlODEtZTRhMi1jYjJmLTIwZmMtNDBjMWQyNmU1ZDE5L2MycGEuc2lnbmF0dXJlomRjb2RleCFzaWduaW5nQ3JlZGVudGlhbC5vY3NwLm5vdFJldm9rZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjE1ZjliZTgxLWU0YTItY2IyZi0yMGZjLTQwYzFkMjZlNWQxOS9jMnBhLnNpZ25hdHVyZaJkY29kZXgZc2lnbmluZ0NyZWRlbnRpYWwudHJ1c3RlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6MTVmOWJlODEtZTRhMi1jYjJmLTIwZmMtNDBjMWQyNmU1ZDE5L2MycGEuc2lnbmF0dXJlomRjb2RleB1jbGFpbVNpZ25hdHVyZS5pbnNpZGVWYWxpZGl0eWN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6MTVmOWJlODEtZTRhMi1jYjJmLTIwZmMtNDBjMWQyNmU1ZDE5L2MycGEuc2lnbmF0dXJlomRjb2RleBhjbGFpbVNpZ25hdHVyZS52YWxpZGF0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjE1ZjliZTgxLWU0YTItY2IyZi0yMGZjLTQwYzFkMjZlNWQxOS9jMnBhLnNpZ25hdHVyZaJkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6MTVmOWJlODEtZTRhMi1jYjJmLTIwZmMtNDBjMWQyNmU1ZDE5L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjOiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseF5zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjE1ZjliZTgxLWU0YTItY2IyZi0yMGZjLTQwYzFkMjZlNWQxOS9jMnBhLmFzc2VydGlvbnMvYzJwYS5hY3Rpb25zLnYyomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYToxNWY5YmU4MS1lNGEyLWNiMmYtMjBmYy00MGMxZDI2ZTVkMTkvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhomRjb2RleCNpbmdyZWRpZW50LmNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6MTVmOWJlODEtZTRhMi1jYjJmLTIwZmMtNDBjMWQyNmU1ZDE5L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjOiZGNvZGV4GGFzc2VydGlvbi5kYXRhSGFzaC5tYXRjaGN1cmx4XXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6MTVmOWJlODEtZTRhMi1jYjJmLTIwZmMtNDBjMWQyNmU1ZDE5L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YW1pbmZvcm1hdGlvbmFsgHBpbmdyZWRpZW50RGVsdGFziqJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYToxNWY5YmU4MS1lNGEyLWNiMmYtMjBmYy00MGMxZDI2ZTVkMTkvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTozYjNlYTA4ZS02MDA3LWE4ODYtZTEyNS00NmY3YjY0N2Y1M2YvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTowZjkyYjdhYi00NjFlLTE0YWEtNzQwMy00N2M4MjQ2ZGQ3MTIvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo1YzEwOGE0Ni1jNjNiLTlkMjctOTAyNS00ZTRhYTI4M2EyOGMvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplZjMxYjhmMi1kMGZhLWY2MTgtOGRiZS00NjFlNmRiMjMxNzAvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3M2FkODYyMC1lZDYzLWE0MTItNDA5Zi00ZDMzZGM1NGY3MTMvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3Njg4YTc2Yi01MWExLWVkOGUtODY1My00MzlmMWQ1YzkyMmUvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplNzNkOGFmZC04ZjcwLWU4YWUtNGEwYi00OTI1YWMxM2YzZTUvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo2ZmEzOGU3Ni0xN2FlLWM5MTgtYTcwZS00ZmM0ZTExYTViMzAvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgG5hY3RpdmVNYW5pZmVzdKJjdXJseD5zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjE1ZjliZTgxLWU0YTItY2IyZi0yMGZjLTQwYzFkMjZlNWQxOWRoYXNoWCBi2pTifNXVGAwe2ta5N2OBNtajcGPWJ/tFRpQQokvoUW5jbGFpbVNpZ25hdHVyZaJjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjE1ZjliZTgxLWU0YTItY2IyZi0yMGZjLTQwYzFkMjZlNWQxOS9jMnBhLnNpZ25hdHVyZWRoYXNoWCAPNvf3MHIfwnCDyHxaIOet+Y895Dkdf8L2usZA05iZE2tkZXNjcmlwdGlvbnJJbnB1dCBpbmdyZWRpZW50IDAAACj4anVtYgAAAEdqdW1kYzJtYQARABCAAACqADibcQN1cm46YzJwYTo1YWY1ODJlNC05NTNjLTcyODItYjFlZi00ZjY5YWZmZjcwNzcAAAATA2p1bWIAAAAoanVtZGMyY3MAEQAQgAAAqgA4m3EDYzJwYS5zaWduYXR1cmUAAAAS02Nib3LShFkGKqIBJhghglkDPjCCAzowggLAoAMCAQICFADIiI5fbyMwQFBik2vd0luUsIaqMAoGCCqGSM49BAMDMFExCzAJBgNVBAYTAlVTMRMwEQYDVQQKDApHb29nbGUgTExDMS0wKwYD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XjdgMutwAjEApcK2pMDSWyX2L5egHjZ4XEszW56cAdQGvV2Qx//2yexr9eias+8kgo2Yn8dUK5BzQGNwYWRYRgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABkcGFkMkEA9lhAf1dciruhGGbNYjCed8OL4KT8GBzCn32gOnEmR53XgoG9Yqr4v+n0JxXbd5IZIz+P/bWSy6S3poYwhot2RYE3aAAAAhRqdW1iAAAAJ2p1bWRjMmNsABEAEIAAAKoAOJtxA2MycGEuY2xhaW0udjIAAAAB5WNib3Klamluc3RhbmNlSUR4JGE3YjhiZmY4LTc3OWYtMzM1My0xNjc2LTRkNTcyZjBmNGIzYnRjbGFpbV9nZW5lcmF0b3JfaW5mb6JkbmFtZXgiR29vZ2xlIEMyUEEgQ29yZSBHZW5lcmF0b3IgTGlicmFyeWd2ZXJzaW9udTEwMTUyMTg5MTE6MTAxNTIxODkxMXJjcmVhdGVkX2Fzc2VydGlvbnODomN1cmx4LXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M2RoYXNoWCDEV4cpZDtdK+RO5xl879joD70tAukraXWlYW6DUG1kj6JjdXJseCpzZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjJkaGFzaFggK7nOwE3XDEvibAS7VVRWWj2R5sLYKlmucIXBIi52I6iiY3VybHgpc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGFkaGFzaFgg+d8G6cXxgi8Khto2/MJqJe835AqhGY6gakwtdiHTxXtpc2lnbmF0dXJleBlzZWxmI2p1bWJmPWMycGEuc2lnbmF0dXJlY2FsZ2ZzaGEyNTYAABOSanVtYgAAAClqdW1kYzJhcwARABCAAACqADibcQNjMnBhLmFzc2VydGlvbnMAAAAAtGp1bWIAAABAanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5oYXNoLmRhdGEAAAAAGGMyc2hLOmlDE7gWYP0zmXFHiA2+AAAAbGNib3KkamV4Y2x1c2lvbnOBomVzdGFydBRmbGVuZ3RoGgABzapjYWxnZnNoYTI1NmRoYXNoWCArr6E5M0Z2i1hSTmo9kZsVh34dSc/dlPnXJt5NQukA+WNwYWRMAAAAAAAAAAAAAAAAAAACEGp1bWIAAABBanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5hY3Rpb25zLnYyAAAAABhjMnNoTZOQlxeHDPzSzQ0Ut8zlBQAAAcdjYm9yoWdhY3Rpb25zgqRmYWN0aW9ubGMycGEuY3JlYXRlZGtkZXNjcmlwdGlvbnggQ3JlYXRlZCBieSBHb29nbGUgR2VuZXJhdGl2ZSBBSS5xZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvdHJhaW5lZEFsZ29yaXRobWljTWVkaWFqcGFyYW1ldGVyc6FraW5ncmVkaWVudHOBomN1cmx4LXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M2RoYXNoWCDEV4cpZDtdK+RO5xl879joD70tAukraXWlYW6DUG1kj6NmYWN0aW9ua2MycGEuZWRpdGVka2Rlc2NyaXB0aW9ueChBcHBsaWVkIGltcGVyY2VwdGlibGUgU3ludGhJRCB3YXRlcm1hcmsucWRpZ2l0YWxTb3VyY2VUeXBleEZodHRwOi8vY3YuaXB0Yy5vcmcvbmV3c2NvZGVzL2RpZ2l0YWxzb3VyY2V0eXBlL3RyYWluZWRBbGdvcml0aG1pY01lZGlhAAAQnWp1bWIAAABEanVtZGNib3IAEQAQgAAAqgA4m3ETYzJwYS5pbmdyZWRpZW50LnYzAAAAABhjMnNoZwNNvdRIz8U9XHVqqwaB4QAAEFFjYm9ypmlkYzpmb3JtYXRqaW1hZ2UvanBlZ2xyZWxhdGlvbnNoaXBnaW5wdXRUb3F2YWxpZGF0aW9uUmVzdWx0c6JuYWN0aXZlTWFuaWZlc3SjZ2ZhaWx1cmWAZ3N1Y2Nlc3ONomRjb2Rlc3RpbWVTdGFtcC52YWxpZGF0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmM4MGVhMzk2LTU5YWMtZTQzMC04NTBjLTQ4ZjRhMDM0NzQ1Yi9jMnBhLnNpZ25hdHVyZaJkY29kZXF0aW1lU3RhbXAudHJ1c3RlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6YzgwZWEzOTYtNTlhYy1lNDMwLTg1MGMtNDhmNGEwMzQ3NDViL2MycGEuc2lnbmF0dXJlomRjb2RleCFzaWduaW5nQ3JlZGVudGlhbC5vY3NwLm5vdFJldm9rZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmM4MGVhMzk2LTU5YWMtZTQzMC04NTBjLTQ4ZjRhMDM0NzQ1Yi9jMnBhLnNpZ25hdHVyZaJkY29kZXgZc2lnbmluZ0NyZWRlbnRpYWwudHJ1c3RlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6YzgwZWEzOTYtNTlhYy1lNDMwLTg1MGMtNDhmNGEwMzQ3NDViL2MycGEuc2lnbmF0dXJlomRjb2RleB1jbGFpbVNpZ25hdHVyZS5pbnNpZGVWYWxpZGl0eWN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6YzgwZWEzOTYtNTlhYy1lNDMwLTg1MGMtNDhmNGEwMzQ3NDViL2MycGEuc2lnbmF0dXJlomRjb2RleBhjbGFpbVNpZ25hdHVyZS52YWxpZGF0ZWRjdXJseE1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmM4MGVhMzk2LTU5YWMtZTQzMC04NTBjLTQ4ZjRhMDM0NzQ1Yi9jMnBhLnNpZ25hdHVyZaJkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4YXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6YzgwZWEzOTYtNTlhYy1lNDMwLTg1MGMtNDhmNGEwMzQ3NDViL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjOiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseGRzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmM4MGVhMzk2LTU5YWMtZTQzMC04NTBjLTQ4ZjRhMDM0NzQ1Yi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzX18xomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhec2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTpjODBlYTM5Ni01OWFjLWU0MzAtODUwYy00OGY0YTAzNDc0NWIvYzJwYS5hc3NlcnRpb25zL2MycGEuYWN0aW9ucy52MqJkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6YzgwZWEzOTYtNTlhYy1lNDMwLTg1MGMtNDhmNGEwMzQ3NDViL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YaJkY29kZXgjaW5ncmVkaWVudC5jbGFpbVNpZ25hdHVyZS52YWxpZGF0ZWRjdXJseGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmM4MGVhMzk2LTU5YWMtZTQzMC04NTBjLTQ4ZjRhMDM0NzQ1Yi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzomRjb2RleCNpbmdyZWRpZW50LmNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4ZHNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6YzgwZWEzOTYtNTlhYy1lNDMwLTg1MGMtNDhmNGEwMzQ3NDViL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNfXzGiZGNvZGV4GGFzc2VydGlvbi5kYXRhSGFzaC5tYXRjaGN1cmx4XXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6YzgwZWEzOTYtNTlhYy1lNDMwLTg1MGMtNDhmNGEwMzQ3NDViL2MycGEuYXNzZXJ0aW9ucy9jMnBhLmhhc2guZGF0YW1pbmZvcm1hdGlvbmFsgHBpbmdyZWRpZW50RGVsdGFzjKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTpjODBlYTM5Ni01OWFjLWU0MzAtODUwYy00OGY0YTAzNDc0NWIvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYToxNWY5YmU4MS1lNGEyLWNiMmYtMjBmYy00MGMxZDI2ZTVkMTkvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTozYjNlYTA4ZS02MDA3LWE4ODYtZTEyNS00NmY3YjY0N2Y1M2YvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhkc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTpjODBlYTM5Ni01OWFjLWU0MzAtODUwYy00OGY0YTAzNDc0NWIvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M19fMXB2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTowZjkyYjdhYi00NjFlLTE0YWEtNzQwMy00N2M4MjQ2ZGQ3MTIvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo0MTE2ODYxOC1hYWQ2LTMzYmItYjA0MS00ZDMxYzBmN2U3MTYvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo1YzEwOGE0Ni1jNjNiLTlkMjctOTAyNS00ZTRhYTI4M2EyOGMvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplZjMxYjhmMi1kMGZhLWY2MTgtOGRiZS00NjFlNmRiMjMxNzAvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3M2FkODYyMC1lZDYzLWE0MTItNDA5Zi00ZDMzZGM1NGY3MTMvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo3Njg4YTc2Yi01MWExLWVkOGUtODY1My00MzlmMWQ1YzkyMmUvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTplNzNkOGFmZC04ZjcwLWU4YWUtNGEwYi00OTI1YWMxM2YzZTUvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M3B2YWxpZGF0aW9uRGVsdGFzo2dmYWlsdXJlgGdzdWNjZXNzgG1pbmZvcm1hdGlvbmFsgKJ2aW5ncmVkaWVudEFzc2VydGlvblVSSXhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo2ZmEzOGU3Ni0xN2FlLWM5MTgtYTcwZS00ZmM0ZTExYTViMzAvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVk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Y2xhaW1fZ2VuZXJhdG9yX2luZm+iZG5hbWV4Ikdvb2dsZSBDMlBBIENvcmUgR2VuZXJhdG9yIExpYnJhcnlndmVyc2lvbnUxMDE0ODY4MjY0OjEwMTQ4NjgyNjRyY3JlYXRlZF9hc3NlcnRpb25zg6JjdXJseC1zZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNkaGFzaFggm52GducRm0o7LQN3PBZuL1a0OxGHE5NmdZXbaB1O9jWiY3VybHgqc2VsZiNqdW1iZj1jMnBhLmFzc2VydGlvbnMvYzJwYS5hY3Rpb25zLnYyZGhhc2hYIHO5vJaVNAcBa/pJ/rcKiScGM7DoqJkpt3r2vPMICMVJomN1cmx4KXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhZGhhc2hYICfr9EebP/KTMmZxfHq2pTUME5XDNCxQt8i0RweODVfPaXNpZ25hdHVyZXgZc2VsZiNqdW1iZj1jMnBhLnNpZ25hdHVyZWNhbGdmc2hhMjU2AAAS2Gp1bWIAAAApanVtZGMyYXMAEQAQgAAAqgA4m3EDYzJwYS5hc3NlcnRpb25zAAAAALRqdW1iAAAAQGp1bWRjYm9yABEAEIAAAKoAOJtxE2MycGEuaGFzaC5kYXRhAAAAABhjMnNoaOZ1bx+B+dNeKThyIdfdmgAAAGxjYm9ypGpleGNsdXNpb25zgaJlc3RhcnQZA8RmbGVuZ3RoGgAB9eZjYWxnZnNoYTI1NmRoYXNoWCC12UzlrId7P7dWC3vM/g8gYeVV+/gjkdZaibVdRtBxQGNwYWRKAAAAAAAAAAAAAAAAAeZqdW1iAAAAQWp1bWRjYm9yABEAEIAAAKoAOJtxE2MycGEuYWN0aW9ucy52MgAAAAAYYzJzaBrgcV3PKfztGqOm9yy6gvYAAAGdY2JvcqFnYWN0aW9uc4KjZmFjdGlvbmtjMnBhLm9wZW5lZGtkZXNjcmlwdGlvbnBPcGVuZWQgYnkgR29vZ2xlanBhcmFtZXRlcnOha2luZ3JlZGllbnRzgaJjdXJseC1zZWxmI2p1bWJmPWMycGEuYXNzZXJ0aW9ucy9jMnBhLmluZ3JlZGllbnQudjNkaGFzaFggm52GducRm0o7LQN3PBZuL1a0OxGHE5NmdZXbaB1O9jWjZmFjdGlvbm9jMnBhLnRyYW5zY29kZWRxZGlnaXRhbFNvdXJjZVR5cGV4Rmh0dHA6Ly9jdi5pcHRjLm9yZy9uZXdzY29kZXMvZGlnaXRhbHNvdXJjZXR5cGUvYWxnb3JpdGhtaWNhbGx5RW5oYW5jZWRqcGFyYW1ldGVyc6FraW5ncmVkaWVudHOBomN1cmx4LXNlbGYjanVtYmY9YzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M2RoYXNoWCCbnYZ25xGbSjstA3c8Fm4vVrQ7EYcTk2Z1ldtoHU72NQAAEA1qdW1iAAAARGp1bWRjYm9yABEAEIAAAKoAOJtxE2MycGEuaW5ncmVkaWVudC52MwAAAAAYYzJzaGoWXMq6DkF7RwPfg+r8RyYAAA/BY2JvcqVpZGM6Zm9ybWF0amltYWdlL2pwZWdscmVsYXRpb25zaGlwaHBhcmVudE9mcXZhbGlkYXRpb25SZXN1bHRzom5hY3RpdmVNYW5pZmVzdKNnZmFpbHVyZYBnc3VjY2Vzc4uiZGNvZGVzdGltZVN0YW1wLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWFmNTgyZTQtOTUzYy03MjgyLWIxZWYtNGY2OWFmZmY3MDc3L2MycGEuc2lnbmF0dXJlomRjb2RlcXRpbWVTdGFtcC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo1YWY1ODJlNC05NTNjLTcyODItYjFlZi00ZjY5YWZmZjcwNzcvYzJwYS5zaWduYXR1cmWiZGNvZGV4IXNpZ25pbmdDcmVkZW50aWFsLm9jc3Aubm90UmV2b2tlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWFmNTgyZTQtOTUzYy03MjgyLWIxZWYtNGY2OWFmZmY3MDc3L2MycGEuc2lnbmF0dXJlomRjb2RleBlzaWduaW5nQ3JlZGVudGlhbC50cnVzdGVkY3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo1YWY1ODJlNC05NTNjLTcyODItYjFlZi00ZjY5YWZmZjcwNzcvYzJwYS5zaWduYXR1cmWiZGNvZGV4HWNsYWltU2lnbmF0dXJlLmluc2lkZVZhbGlkaXR5Y3VybHhNc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo1YWY1ODJlNC05NTNjLTcyODItYjFlZi00ZjY5YWZmZjcwNzcvYzJwYS5zaWduYXR1cmWiZGNvZGV4GGNsYWltU2lnbmF0dXJlLnZhbGlkYXRlZGN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWFmNTgyZTQtOTUzYy03MjgyLWIxZWYtNGY2OWFmZmY3MDc3L2MycGEuc2lnbmF0dXJlomRjb2RleBlhc3NlcnRpb24uaGFzaGVkVVJJLm1hdGNoY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo1YWY1ODJlNC05NTNjLTcyODItYjFlZi00ZjY5YWZmZjcwNzcvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgZYXNzZXJ0aW9uLmhhc2hlZFVSSS5tYXRjaGN1cmx4XnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWFmNTgyZTQtOTUzYy03MjgyLWIxZWYtNGY2OWFmZmY3MDc3L2MycGEuYXNzZXJ0aW9ucy9jMnBhLmFjdGlvbnMudjKiZGNvZGV4GWFzc2VydGlvbi5oYXNoZWRVUkkubWF0Y2hjdXJseF1zZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjVhZjU4MmU0LTk1M2MtNzI4Mi1iMWVmLTRmNjlhZmZmNzA3Ny9jMnBhLmFzc2VydGlvbnMvYzJwYS5oYXNoLmRhdGGiZGNvZGV4I2luZ3JlZGllbnQuY2xhaW1TaWduYXR1cmUudmFsaWRhdGVkY3VybHhhc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo1YWY1ODJlNC05NTNjLTcyODItYjFlZi00ZjY5YWZmZjcwNzcvYzJwYS5hc3NlcnRpb25zL2MycGEuaW5ncmVkaWVudC52M6JkY29kZXgYYXNzZXJ0aW9uLmRhdGFIYXNoLm1hdGNoY3VybHhdc2VsZiNqdW1iZj0vYzJwYS91cm46YzJwYTo1YWY1ODJlNC05NTNjLTcyODItYjFlZi00ZjY5YWZmZjcwNzcvYzJwYS5hc3NlcnRpb25zL2MycGEuaGFzaC5kYXRhbWluZm9ybWF0aW9uYWyAcGluZ3JlZGllbnREZWx0YXONonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjVhZjU4MmU0LTk1M2MtNzI4Mi1iMWVmLTRmNjlhZmZmNzA3Ny9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmM4MGVhMzk2LTU5YWMtZTQzMC04NTBjLTQ4ZjRhMDM0NzQ1Yi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjE1ZjliZTgxLWU0YTItY2IyZi0yMGZjLTQwYzFkMjZlNWQxOS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjNiM2VhMDhlLTYwMDctYTg4Ni1lMTI1LTQ2ZjdiNjQ3ZjUzZi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGRzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmM4MGVhMzk2LTU5YWMtZTQzMC04NTBjLTQ4ZjRhMDM0NzQ1Yi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzX18xcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjBmOTJiN2FiLTQ2MWUtMTRhYS03NDAzLTQ3YzgyNDZkZDcxMi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjQxMTY4NjE4LWFhZDYtMzNiYi1iMDQxLTRkMzFjMGY3ZTcxNi9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjVjMTA4YTQ2LWM2M2ItOWQyNy05MDI1LTRlNGFhMjgzYTI4Yy9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmVmMzFiOGYyLWQwZmEtZjYxOC04ZGJlLTQ2MWU2ZGIyMzE3MC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjczYWQ4NjIwLWVkNjMtYTQxMi00MDlmLTRkMzNkYzU0ZjcxMy9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjc2ODhhNzZiLTUxYTEtZWQ4ZS04NjUzLTQzOWYxZDVjOTIyZS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOmU3M2Q4YWZkLThmNzAtZThhZS00YTBiLTQ5MjVhYzEzZjNlNS9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAonZpbmdyZWRpZW50QXNzZXJ0aW9uVVJJeGFzZWxmI2p1bWJmPS9jMnBhL3VybjpjMnBhOjZmYTM4ZTc2LTE3YWUtYzkxOC1hNzBlLTRmYzRlMTFhNWIzMC9jMnBhLmFzc2VydGlvbnMvYzJwYS5pbmdyZWRpZW50LnYzcHZhbGlkYXRpb25EZWx0YXOjZ2ZhaWx1cmWAZ3N1Y2Nlc3OAbWluZm9ybWF0aW9uYWyAbmFjdGl2ZU1hbmlmZXN0omN1cmx4PnNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWFmNTgyZTQtOTUzYy03MjgyLWIxZWYtNGY2OWFmZmY3MDc3ZGhhc2hYIHpaamWX/NiiB0l6Gt0SECscZ3TMDMY8tw6oTavJlzp5bmNsYWltU2lnbmF0dXJlomN1cmx4TXNlbGYjanVtYmY9L2MycGEvdXJuOmMycGE6NWFmNTgyZTQtOTUzYy03MjgyLWIxZWYtNGY2OWFmZmY3MDc3L2MycGEuc2lnbmF0dXJlZGhhc2hYIDmwLPe9xtC8mKkVz2+LDSr5+lkDdWYZBtI+oqzp40XN/9sAhAADAgIICAgIBwcIBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcKBwcHCAkJCQcHDQ0KCA0HCAkIAQMEBAYFBgoGBggNDQcNDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ3/wAARCAVgAwADASIAAhEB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")
end

Session.InitStep = "membuat menu WindUI"
local Window = I18N.wrap(WindUI:CreateWindow({
    Title = "SlowBox • Premium Proxy",
    Icon = Session.Logo or "box",
    Background = Session.Wallpaper,
    BackgroundImageTransparency = 0.55,
    Author = "SlowBox",
    Folder = "SlowBox",
    Size = UDim2.fromOffset(640, 380),
    Theme = "Dark",
    Transparent = true,
    SideBarWidth = 150,
    ToggleKey = Enum.KeyCode.Insert,  -- PC: tekan Insert untuk buka/tutup menu
}))
UI.Window = Window
-- Tombol minimize muncul di mobile DAN PC (OnlyMobile=false), bisa digeser.
-- Cadangan PC: kalau tombol susah dicari, tekan Insert.
pcall(function()
    Window:EditOpenButton({
        Title = "SlowBox",
        Icon = Session.Logo or "box",
        Draggable = true,
        OnlyMobile = false,
    })
end)

-- TEMA NEON: semua teks menu (WindUI, panel Grid, FlyPad, notifikasi) jadi oranye neon + glow.
-- Teks putih/abu-abu diganti oranye (judul lebih terang, deskripsi lebih redup); teks yang sudah
-- berwarna (merah/hijau status) tetap warnanya, hanya diberi glow. Objek baru ikut otomatis.
do
    local Neon = { Color = Color3.fromRGB(255, 150, 30), Hot = Color3.fromRGB(255, 200, 100) }
    Session.Neon = Neon
    local hooked = {}
    local function style(o)
        if o:GetAttribute("SBNeon") then return end
        o:SetAttribute("SBNeon", true)
        local glow = Neon.Color
        local _, sat, val = o.TextColor3:ToHSV()
        if sat < 0.25 then
            o.TextColor3 = (val > 0.75 and o.TextTransparency < 0.3) and Neon.Hot or Neon.Color
        else
            glow = o.TextColor3
        end
        if o:IsA("TextBox") then o.PlaceholderColor3 = Color3.fromRGB(170, 105, 30) end
        local st = Instance.new("UIStroke")
        st.Name = "SBNeonGlow"
        st.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
        st.Color = glow
        st.Thickness = 0.8
        st.Transparency = 0.6
        st.Parent = o
    end
    local function consider(o)
        if o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox") then pcall(style, o) end
    end
    local function addRoot(root)
        if not root or hooked[root] then return end
        hooked[root] = true
        Connections[#Connections + 1] = root.DescendantAdded:Connect(function(o) task.defer(consider, o) end)
        task.spawn(function()
            for i, o in ipairs(root:GetDescendants()) do
                if not alive() then return end
                consider(o)
                if i % 150 == 0 then task.wait() end
            end
        end)
    end
    task.spawn(function()
        -- ScreenGui WindUI bisa baru ada sesaat setelah CreateWindow; notifikasi ikut di sana.
        for _ = 1, 20 do
            if not alive() then return end
            task.wait(0.5)
        end
    end)
end

-- TOMBOL BUKA BULAT: menggantikan tombol pil bawaan WindUI. Bisa digeser; ketuk = buka/tutup menu.
-- Kalau gambar gagal dimuat, tombol bawaan WindUI tetap dipakai.
do
    local ok, err = pcall(function()
        local img = Session.LoadAsset and Session.LoadAsset("openbtn_v1.png", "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")
        if not img then return end
        local SIZE, PAD = 64, 24
        local ORANGE = Color3.fromRGB(255, 150, 30)
        local gui = newScreenGui("SlowBoxOpen")
        gui.Enabled = true
        UI.OpenGui = gui
        local holder = Instance.new("Frame")
        holder.Name = "Holder"
        holder.BackgroundTransparency = 1
        holder.Size = UDim2.fromOffset(SIZE + PAD, SIZE + PAD)
        holder.AnchorPoint = Vector2.new(0.5, 0.5)
        holder.Position = UDim2.new(0.5, 0, 0, 56)
        holder.Parent = gui
        for _, g in ipairs({ { PAD, 0.86 }, { PAD / 2, 0.72 } }) do
            local f = Instance.new("Frame")
            f.Name = "Glow"
            f.AnchorPoint = Vector2.new(0.5, 0.5)
            f.Position = UDim2.fromScale(0.5, 0.5)
            f.Size = UDim2.fromOffset(SIZE + g[1], SIZE + g[1])
            f.BackgroundColor3 = ORANGE
            f.BackgroundTransparency = g[2]
            f.BorderSizePixel = 0
            f.Parent = holder
            local c = Instance.new("UICorner")
            c.CornerRadius = UDim.new(1, 0)
            c.Parent = f
        end
        local btn = Instance.new("ImageButton")
        btn.Name = "Open"
        btn.AutoButtonColor = false
        btn.BackgroundTransparency = 1
        btn.BorderSizePixel = 0
        btn.AnchorPoint = Vector2.new(0.5, 0.5)
        btn.Position = UDim2.fromScale(0.5, 0.5)
        btn.Size = UDim2.fromOffset(SIZE, SIZE)
        btn.Image = img
        btn.Parent = holder
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(1, 0)
        corner.Parent = btn
        local stroke = Instance.new("UIStroke")
        stroke.Color = ORANGE
        stroke.Thickness = 2
        stroke.Transparency = 0.1
        stroke.Parent = btn

        local function toggle()
            local worked = pcall(function()
                if Window.Closed then Window:Open() else Window:Close() end
            end)
            if not worked then pcall(function() Window:Toggle() end) end
        end

        local dragging, moved, startInput, startPos
        Connections[#Connections + 1] = btn.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging, moved = true, false
                startInput, startPos = input.Position, holder.Position
            end
        end)
        Connections[#Connections + 1] = UserInputService.InputChanged:Connect(function(input)
            if not dragging then return end
            if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
            local d = input.Position - startInput
            if not moved and d.Magnitude < 8 then return end
            moved = true
            local cam = workspace.CurrentCamera
            local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
            local x = math.clamp(startPos.X.Offset + d.X + startPos.X.Scale * vp.X, 0, vp.X)
            local y = math.clamp(startPos.Y.Offset + d.Y + startPos.Y.Scale * vp.Y, 0, vp.Y)
            holder.Position = UDim2.fromOffset(x, y)
        end)
        Connections[#Connections + 1] = UserInputService.InputEnded:Connect(function(input)
            if not dragging then return end
            if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
            dragging = false
            if not moved then toggle() end
        end)
        -- sembunyikan tombol pil bawaan WindUI, hanya jika tombol bulat sudah jadi
        pcall(function() Window:EditOpenButton({ Enabled = false }) end)
    end)
    if not ok then warn("[SlowBox] Tombol bulat gagal: " .. tostring(err)) end
end

-- Kalau 1 elemen error, tab lain tetap dibuat
local function safe(fn)
    local ok, err = pcall(fn)
    if not ok then warn("[SlowBox] UI error: " .. tostring(err)) end
end



UI.TabTop = { ["Perintah Chat"]="PROXY", ["Host"]="PROXY", ["Visual Clothes"]="PROXY" }
UI.TabMeta = {}

local function makeTab(title, icon, group)
    local meta = UI.TabMeta[title] or {}
    local cfg = { Title = title, Icon = icon, Top = UI.TabTop[title] or "PROXY", Order = meta.Order, Opened = meta.Opened }
    local ok, tab = pcall(function() return Window:Tab(cfg) end)
    if not ok or not tab then tab = Window:Tab({ Title = title }) end
    UI.Tabs[title] = tab
    return tab
end

-- Kotak di dalam tab yang bisa dibuka / ditutup (supaya tab tidak terlihat penuh).
-- WindUI lama tanpa fitur ini: cuma judul, elemen tetap di tab.
local function box(tab, title, opened)
    local ok, sec = pcall(function()
        return tab:Section({ Title = title, Box = true, BoxBorder = true, Opened = opened == true })
    end)
    if ok and type(sec) == "table" and type(sec.Toggle) == "function" then return sec end
    pcall(function() tab:Section({ Title = title }) end)
    return tab
end

-- Angka diketik (bukan slider): ketik angka lalu Enter / tutup keyboard -> disimpan
local function addNumber(tab, o)
    local ctl
    local busy = false
    local step = tonumber(o.Step) or 1
    local function fmt(n)
        if n == math.floor(n) then return tostring(math.floor(n)) end
        return tostring(n)
    end
    local last = tonumber(o.Default) or o.Min
    last = math.clamp(last, o.Min, o.Max)
    safe(function()
        ctl = tab:Input({
            Title = o.Title,
            Desc = (o.Desc and (o.Desc .. " ") or "") .. "(" .. fmt(o.Min) .. "-" .. fmt(o.Max) .. ")",
            Value = fmt(last),
            Placeholder = fmt(last),
            Callback = function(text)
                if busy then return end
                local v = tonumber((tostring(text or ""):gsub(",", ".")))
                if not v then v = last end
                v = math.clamp(v, o.Min, o.Max)
                if step > 0 then
                    v = o.Min + math.floor((v - o.Min) / step + 0.5) * step
                    v = math.clamp(v, o.Min, o.Max)
                end
                last = v
                busy = true
                if ctl then pcall(function() ctl:Set(fmt(v), false) end) end
                busy = false
                local ok, err = pcall(o.Callback, v)
                if not ok then warn("[SlowBox] UI error: " .. tostring(err)) end
            end,
        })
    end)
    return ctl
end

do (function()
    local function gemsNow()
        local g = Refs.Gems
        local f = g and rawget(g, "addGems")
        if type(f) ~= "function" then return nil end
        for _, v in pairs(getUpvalues(f)) do
            if type(v) == "number" then return v end
        end
        return nil
    end
    Stats.gemsNow = gemsNow


end)() end

-- ===== DROP CEPAT: /balance, /dd <nilai WL>, /dd all, /dd all lock, /drop all (dari slowboxne1w, tanpa UI) =====
-- Perintah chat dicegat dari kotak chat game. "/drop all" dan "/dropall" sama saja.
do (function()
    local LOCKS = { { id = 7188, wl = 10000, name = "Blue Gem Lock" }, { id = 1796, wl = 100, name = "Diamond Lock" }, { id = 242, wl = 1, name = "World Lock" } }
    local LOCK_IDS = { [242] = true, [1796] = true, [7188] = true }
    local DC = { Busy = false, Stop = false, Confirm = 0, Split = false }

    -- Fungsi ini ada di dalam wrapper "gerak otomatis" (bukan global), jadi diambil lewat tabel Auto.
    local function dropItems(...) return Auto.dropItems(...) end
    local function playerState() return Auto.playerState() end
    local function openAt(x, y) return Auto.openAt(x, y) end
    local function autoEnd() return Auto.autoEnd() end
    local function releaseInput() return Auto.releaseInput() end

    local function say(msg, dur) notify("SlowBox Proxy", msg, dur or 4) end
    local function live() return alive() and not DC.Stop end
    local function inWorld() return Guard.worldName() ~= "" end

    local function balance()
        local wl, dl, bgl = invCount(242), invCount(1796), invCount(7188)
        return wl, dl, bgl, wl + dl * 100 + bgl * 10000
    end

    local function showBalance()
        local wl, dl, bgl, total = balance()
        say(("BGL %d | DL %d | WL %d\nTotal %d WL"):format(bgl, dl, wl, total))
    end

    -- Coba pecah 1 lock besar jadi 100 lock kecil. BELUM DIUJI di game: hasilnya dicek dari jumlah inventori.
    local function trySplit(from, to)
        if invCount(from) < 1 then return false end
        local w = Refs.World
        local f = w and rawget(w, "call")
        if type(f) ~= "function" then return false end
        local before = invCount(to)
        pcall(f, "ConvertLock", from, to)
        pcall(function() local v = Session.VisualClothes if v and v.reapply then v.reapply() end end)
        local deadline = os.clock() + 1.5
        while os.clock() < deadline and invCount(to) < before + 100 do task.wait(0.1) end
        return invCount(to) >= before + 100
    end

    local function plan(target)
        local rem, out = target, {}
        for _, L in ipairs(LOCKS) do
            local n = math.min(invCount(L.id), rem // L.wl)
            if n > 0 then out[#out + 1] = { id = L.id, n = n, name = L.name }; rem -= n * L.wl end
        end
        return out, rem
    end

    -- ----- persiapan posisi: item jatuh di tile DEPAN karakter, jadi tile itu harus kosong -----
    local function faceOf(s) return (s and (s.facing or 1) < 0) and -1 or 1 end

    local function frontOpen(s, dir)
        local w = Refs.World
        if not w or not s then return true end -- tidak bisa dicek: anggap kosong
        local x, y = math.floor(s.x), math.floor(s.y - 0.475)
        local fx = x + dir
        local ok, open = pcall(function() return fx >= 0 and fx < w.w and openAt(fx, y) end)
        return ok and open == true
    end

    local function turnTo(dir)
        local s0 = playerState()
        if not s0 then return false end
        local x0 = math.floor(s0.x)
        AutoInput.active = true
        for _ = 1, 4 do
            local s = playerState()
            if not s or faceOf(s) == dir then break end
            AutoInput.left, AutoInput.right = dir < 0, dir > 0
            local untilAt = os.clock() + 0.35
            while live() and os.clock() < untilAt do
                task.wait()
                local st = playerState()
                if not st or faceOf(st) == dir or math.floor(st.x) ~= x0 then break end
            end
            AutoInput.left, AutoInput.right = false, false
            task.wait(0.08)
        end
        local s = playerState()
        return s ~= nil and faceOf(s) == dir
    end

    local function prepare()
        local hud = Refs.Hud
        if not hud or type(rawget(hud, "onDrop")) ~= "function" then
            return false, "fungsi drop game belum ketemu (tekan 'Hubungkan ke game')"
        end
        local s = playerState()
        if not s then return false, "posisi karakter belum terbaca" end
        if s.dead then return false, "karakter sedang mati" end
        local dir = faceOf(s)
        if frontOpen(s, dir) then return true end
        if frontOpen(s, -dir) then
            pcall(Session.bindMovement, true)
            turnTo(-dir)
            local s2 = playerState()
            if s2 and frontOpen(s2, faceOf(s2)) then return true end
        end
        return false, "tile di depan karakter terhalang di kedua sisi, pindah ke tempat yang lapang"
    end

    local function guard()
        if DC.Busy then say("Masih ada drop yang jalan (hentikan: tombol Stop drop atau /dd stop)") return false end
        if not inWorld() then say("Masuk world dulu") return false end
        return true
    end

    -- Fist & Wrench tidak boleh ikut di-drop
    local function keepItem(id)
        local nm = tostring(itemName(id) or ""):lower()
        return nm == "fist" or nm == "wrench"
    end

    -- id item yang sedang dipakai (dibaca dari data tersimpan game)
    local function wornIds()
        local ids = {}
        pcall(function()
            local w = Refs.GameTbl.savedInv.worn
            if type(w) == "table" then
                for _, v in pairs(w) do
                    local id = type(v) == "table" and v.id or v
                    if type(id) == "number" and id > 0 then ids[id] = true end
                end
            end
        end)
        return ids
    end

    -- Lepas semua pakaian / alat yang sedang dipakai (kecuali Fist & Wrench) lewat fungsi game
    local function unwearAll()
        local hud = Refs.Hud
        local f = hud and rawget(hud, "onWear")
        if type(f) ~= "function" then return end
        for id in pairs(wornIds()) do
            if not live() then break end
            if not keepItem(id) then
                pcall(f, id)
                task.wait(0.35)
            end
        end
    end

    -- Tile di depan karakter bisa penuh (game menolak drop lagi): pindah ke tile kosong baru lalu lanjut,
    -- jadi /dd all tidak berhenti di batas satu tile. Selalu menjauh dari drop sebelumnya dan menghadap
    -- balik ke arah asal, supaya karakter tidak menginjak (memungut kembali) item yang sudah di-drop.
    local function relocate(rs)
        local walks = 0
        for d = 2, 14 do
            if not live() or walks >= 5 then return false end
            local s = playerState()
            if not s then return false end
            local cx, cy = math.floor(s.x), math.floor(s.y - 0.475)
            local m = rs.dir
            if not m then m = -faceOf(s); rs.dir = m end
            local tx = cx + m * d
            if openAt(tx, cy) and not openAt(tx, cy + 1) and openAt(tx - m, cy) then
                walks += 1
                local okW, reached = pcall(Auto.walkTo, tx, cy, 20, live)
                if okW and reached then
                    pcall(Session.bindMovement, true)
                    turnTo(-m)
                    local s2 = playerState()
                    if s2 and frontOpen(s2, faceOf(s2)) then return true end
                    if prepare() then return true end
                end
            end
        end
        return false
    end

    -- Semua jalan di-pcall: error di tengah jalan tidak boleh membuat DC.Busy macet di true.
    local function runDrop(items, label, continueOnError, quiet, stay)
        DC.Busy, DC.Stop = true, false
        local total, failed, streak, full, okKinds = 0, {}, 0, false, 0
        local rstate = {}
        local okRun, errRun = pcall(function()
            local ready, why = prepare()
            if not ready then
                failed[#failed + 1] = why
                if why:find("terhalang", 1, true) then full = true end
                return
            end
            if continueOnError then
                for _, it in ipairs(items) do
                    if it.wear then pcall(unwearAll) break end
                end
            end
            for _, it in ipairs(items) do
                if not live() then break end
                local startCount = invCount(it.id)
                -- Balasan server bisa telat (ping tinggi): inventori lokal baru berkurang beberapa detik kemudian.
                -- Sebelum menganggap drop gagal lalu mengulang / pindah tile, tunggu dulu dan cek tas:
                -- kalau item sudah berkurang, drop-nya SUDAH terjadi dan tidak boleh di-drop lagi.
                local function settled(base)
                    local ping = 0.1
                    pcall(function() ping = LocalPlayer:GetNetworkPing() end)
                    local limit = math.clamp(1 + 4 * ping, 1, 3.5)
                    local t0, d = os.clock(), startCount - invCount(it.id)
                    while d <= base and live() and os.clock() - t0 < limit do
                        task.wait(0.1)
                        d = startCount - invCount(it.id)
                    end
                    return d
                end
                local got, err = dropItems(it.id, it.n, live, false)
                if err and got == 0 then
                    local d = settled(0)
                    if d > 0 then
                        got = d
                        if got >= it.n then err = nil end
                    end
                end
                -- coba lagi: game kadang menolak drop beruntun, dan drop item yang terpasang bisa melepasnya dulu
                for _ = 1, (it.wear and 3 or 1) do
                    if err and continueOnError and got == 0 and live() and err:find("tidak bisa drop", 1, true) then
                        task.wait(0.7)
                        got, err = dropItems(it.id, it.n, live, false)
                    else
                        break
                    end
                end
                -- tile penuh / drop ditolak di sini: pindah ke tile baru dan lanjut sampai item habis (tanpa batas)
                local reloc = 0
                while err and continueOnError and not it.wear and live() and err:find("tidak bisa drop", 1, true) and reloc < 500 do
                    reloc += 1
                    local left = it.n - got
                    if left <= 0 then err = nil break end
                    if not relocate(rstate) then break end
                    local g2, e2 = dropItems(it.id, left, live, false)
                    if e2 and g2 == 0 then
                        local d = settled(got)
                        if d > got then
                            g2 = d - got
                            if d >= it.n then e2 = nil end
                        end
                    end
                    got += g2
                    err = e2
                    if g2 == 0 then break end -- tile baru pun gagal: masalah di item ini, bukan tempat penuh
                end
                total += got
                if got > 0 then okKinds += 1 end
                if err then
                    local posErr = err:find("tidak bisa drop", 1, true) ~= nil and not it.wear
                    if posErr then full = true end
                    failed[#failed + 1] = ("%s: %s"):format(itemName(it.id), it.wear and "sedang dipakai? lepas dulu" or err)
                    if not continueOnError then break end
                    streak = (got == 0 and posErr) and streak + 1 or 0
                    if streak >= 3 then break end
                else
                    streak = 0
                end
                task.wait(0.1)
            end
            if total > 0 and live() and not stay then pcall(Auto.leaveDrop, live, 4) end
        end)
        DC.Busy = false
        pcall(releaseInput)
        pcall(autoEnd)
        if not okRun then
            failed[#failed + 1] = "error: " .. tostring(errRun)
        end
        -- drop all: satu item yang tidak bisa di-drop (sementara yang lain berhasil) bukan berarti tempat penuh
        if full and continueOnError and total > 0 and streak < 3 then full = false end
        if full then
            say("Tempat sudah penuh, tidak bisa drop di sini" .. (okKinds > 0 and ("\n%d dari %d jenis item ter-drop"):format(okKinds, #items) or ""), 6)
        elseif #failed > 0 then
            say(("%s: %d dari %d jenis ter-drop.\nGagal: %s"):format(label, okKinds, #items, table.concat(failed, "; ", 1, math.min(#failed, 4))), 9)
        elseif not quiet then
            say(("%s selesai: %d item"):format(label, total))
        end
    end

    local dropAllList -- dideklarasikan di sini supaya cmdDD bisa memakainya (didefinisikan di bawah)

    -- ===== /dd <nilai WL>: cara hitung, pecah (convert) dan drop dari ui_slowbox =====
    local function ddPlan(target)
        local rem, out = target, {}
        for _, L in ipairs(LOCKS) do
            local n = math.min(invCount(L.id), rem // L.wl)
            if n > 0 then
                out[#out + 1] = { id = L.id, n = n, name = L.name }
                rem -= n * L.wl
            end
        end
        return out, rem
    end

    -- Hancurkan 1 lock besar jadi 100 lock kecil (World.call("ConvertLock", dari, ke)); hasilnya dicek dari inventori
    local function ddSplit(from, to)
        if invCount(from) < 1 then return false end
        local w = Refs.World
        local f = w and rawget(w, "call")
        if type(f) ~= "function" then return false end
        local before = invCount(to)
        pcall(f, "ConvertLock", from, to)
        pcall(function() local v = Session.VisualClothes if v and v.reapply then v.reapply() end end)
        local deadline = os.clock() + 1.5
        while os.clock() < deadline and invCount(to) < before + 100 do task.wait(0.1) end
        return invCount(to) >= before + 100
    end

    local function ddRun(list, label)
        local f = Refs.Hud and rawget(Refs.Hud, "onDrop")
        if type(f) ~= "function" then say("Fungsi drop game belum ketemu") return end
        DC.Busy, DC.Stop = true, false
        task.spawn(function()
            local total, okKinds, failed = 0, 0, {}
            local okRun, errRun = pcall(function()
                for _, it in ipairs(list) do
                    local got, left, fails = 0, it.n, 0
                    while left > 0 and alive() and not DC.Stop do
                        local before = invCount(it.id)
                        local amount = math.min(200, left, before)
                        if amount <= 0 then break end
                        local okc = pcall(f, it.id, amount)
                        local t0, took = os.clock(), 0
                        while okc and alive() and took <= 0 and os.clock() - t0 < 1.2 do
                            task.wait(0.1)
                            took = before - invCount(it.id)
                        end
                        if took > 0 then
                            got += took; left -= took; fails = 0
                        else
                            fails += 1
                            if fails >= 3 then break end
                            task.wait(0.5)
                        end
                    end
                    total += got
                    if got > 0 then okKinds += 1 end
                    if left > 0 and not DC.Stop then
                        failed[#failed + 1] = tostring(it.name or itemName(it.id)) .. ": tile depan terhalang / ditolak"
                        if #failed >= 3 and okKinds == 0 then break end
                    end
                    if DC.Stop then break end
                    task.wait(0.1)
                end
            end)
            DC.Busy = false
            if not okRun then say("Error: " .. tostring(errRun), 8) return end
            if #failed > 0 then
                say(("%s: %d dari %d jenis ter-drop (%d item).\nGagal: %s\nPindah ke tile kosong lalu ulangi."):format(
                    label, okKinds, #list, total, table.concat(failed, "; ", 1, math.min(#failed, 3))), 9)
            elseif DC.Stop then
                say(("Drop dihentikan: %d item ter-drop"):format(total))
            else
                say(("%s selesai: %d item"):format(label, total))
            end
        end)
    end

    local function cmdDD(text)
        local arg = tostring(text or ""):lower()
        local tokens = {}
        for t in arg:gmatch("%a+") do tokens[t] = true end
        if tokens.stop then DC.Stop = true say("Drop dihentikan") return end
        if tokens.all then
            -- /dd all = semua barang termasuk lock; /dd all lock = hanya lock
            local onlyLocks = (tokens.lock or tokens.locks or tokens.kunci) and true or false
            if not guard() then return end
            local list, kinds = dropAllList(true, onlyLocks, not onlyLocks)
            if kinds == 0 then say(onlyLocks and "Tidak ada lock untuk di-drop" or "Tidak ada item untuk di-drop") return end
            runDrop(list, onlyLocks and "/dd all lock" or "/dd all", true, true, true)
            return
        end
        local target = tonumber(arg:match("(%d+)"))
        if not target or target <= 0 then say("Pakai: /dd <nilai WL>, /dd all, atau /dd all lock") return end
        if not guard() then return end
        local items, rem = ddPlan(target)
        -- Lock kurang / tidak pas -> hancurkan lock yang lebih besar otomatis (1 BGL = 100 DL, 1 DL = 100 WL).
        -- Lock yang sudah dipakai di rencana drop tidak ikut dihancurkan (hanya sisa/spare-nya).
        if rem > 0 then
            for _ = 1, 12 do
                if rem <= 0 or not alive() then break end
                local used = {}
                for _, it in ipairs(items) do used[it.id] = it.n end
                local function spare(id) return invCount(id) - (used[id] or 0) end
                local okS = false
                if rem >= 100 then
                    -- DL kurang -> BGL jadi 100 DL
                    if spare(7188) >= 1 then okS = ddSplit(7188, 1796) end
                else
                    -- WL kurang -> DL jadi 100 WL (kalau tidak ada DL: BGL jadi DL dulu)
                    if spare(1796) < 1 and spare(7188) >= 1 then ddSplit(7188, 1796) end
                    if spare(1796) >= 1 then okS = ddSplit(1796, 242) end
                end
                if not okS then break end
                items, rem = ddPlan(target)
            end
        end
        if rem > 0 then
            local wl, dl, bgl = balance()
            say(("Lock kurang: sisa %d WL tidak bisa dipenuhi (DL/BGL sudah dicoba dihancurkan, atau slot tas penuh).\nPunya BGL %d | DL %d | WL %d"):format(
                rem, bgl, dl, wl), 6)
            return
        end
        ddRun(items, "/dd " .. target)
    end

    function dropAllList(withLocks, onlyLocks, includeWear)
        local list, kinds, byId = {}, 0, {}
        if not Refs.Inv then return list, 0 end
        local okS, slots = pcall(function() return Refs.Inv.slots end)
        if not okS or type(slots) ~= "table" then return list, 0 end
        for _, slot in ipairs(slots) do
            local id = type(slot) == "table" and slot.id or nil
            local n = type(slot) == "table" and (slot.n or 0) or 0
            local it = id and ItemDB[id]
            -- item yang tidak ada di ItemDB tetap ikut (jangan sampai daftar kosong karena DB belum lengkap)
            local isLock = LOCK_IDS[id] or (it and it.lock) and true or false
            local wearable = it and (it.kind == "tool" or it.kind == "cloth" or it.kind == "clothes")
            if id and n > 0 and not keepItem(id) and (includeWear or not wearable) and (withLocks or onlyLocks or not isLock) and (not onlyLocks or isLock) then
                if byId[id] then
                    byId[id].n += n
                else
                    byId[id] = { id = id, n = n, wear = wearable and true or false }
                    list[#list + 1] = byId[id]
                    kinds += 1
                end
            end
        end
        -- pakaian/alat dicoba paling akhir supaya kalau ditolak (sedang dipakai) tidak mengganggu item lain
        local front, back = {}, {}
        for _, it in ipairs(list) do table.insert(it.wear and back or front, it) end
        for _, it in ipairs(back) do front[#front + 1] = it end
        return front, kinds
    end

    -- /drop all           -> langsung drop semua (tanpa lock)
    -- /drop all lock      -> lock ikut di-drop
    -- /drop all stop      -> hentikan
    local function cmdDropAll(text)
        local tokens = {}
        for t in tostring(text or ""):lower():gmatch("%a+") do tokens[t] = true end
        if tokens.stop then DC.Stop = true say("Drop dihentikan") return end
        local withLocks = (tokens.lock or tokens.locks or tokens.kunci) and true or false
        if not guard() then return end
        local list, kinds = dropAllList(withLocks)
        if kinds == 0 then say("Tidak ada item untuk di-drop" .. (withLocks and "" or " (lock tidak ikut, pakai /drop all lock)")) return end
        say(("Drop semua dimulai: %d jenis item (lock %s)"):format(kinds, withLocks and "IKUT" or "tidak ikut"))
        task.spawn(runDrop, list, "/drop all", true)
    end

    -- ===== HOST: /tax, /pos 1|2, /win 1|2, /pot =====
    -- Urutan: /tax <persen> -> /pos 1 & /pos 2 -> saat ada yang menang: /win 1 atau /win 2
    --         = otomatis take semua WL/DL/BGL di dekat (lantai + display box, dicatat sebagai pot),
    --         jalan ke titik /pos, drop pot dikurangi tax, lalu balik ke tempat semula.
    -- Kalau WL di tas kurang saat drop: DL dipecah jadi WL otomatis (BGL jadi DL dulu kalau DL juga kurang).
    local HOST = { Tax = nil, Range = 8, Pos1 = nil, Pos2 = nil, PosSave = nil, Pot = 0, Paid = 0, TaxPaid = 0, Last = nil, SaveLast = nil }
    Config.add("Host", HOST, { "Tax", "Range", "Pos1", "Pos2", "PosSave" })
    do
        local WL, DL, BGL = 242, 1796, 7188

        local function hsay(msg, dur) notify("Host", msg, dur or 5) end

        local function totalWL()
            local _, _, _, total = balance()
            return total
        end

        local function fmtPos(p)
            if not p then return "belum diset" end
            return ("(%d,%d) di %s, hadap %s"):format(p.x, p.y, tostring(p.world),
                (p.face or 0) < 0 and "kiri" or ((p.face or 0) > 0 and "kanan" or "bebas"))
        end

        -- pot dikurangi tax (dibulatkan ke bawah). due = yang masih harus di-drop (kalau sebelumnya baru sebagian).
        local function payout()
            if HOST.Tax == nil then return nil end
            local pay = math.floor(HOST.Pot * (100 - HOST.Tax) / 100 + 1e-9)
            return pay, HOST.Pot - pay, math.max(0, pay - HOST.Paid)
        end

        local function refresh()
            local ui = UI.HostStatus
            if not ui then return end
            local pay, cut = payout()
            local lines = {
                "Tax: " .. (HOST.Tax and (HOST.Tax .. "%") or "belum diatur (/tax <persen>)"),
                ("Pot: %d WL"):format(HOST.Pot),
                pay and ("Dibayar: %d WL (tax %d WL)"):format(pay, cut) or "Dibayar: -",
                "Pos 1: " .. fmtPos(HOST.Pos1),
                "Pos 2: " .. fmtPos(HOST.Pos2),
                "Pos Save (tax): " .. fmtPos(HOST.PosSave),
            }
            pcall(function() ui:SetDesc(table.concat(lines, "\n")) end)
        end
        HOST.refresh = refresh

        local function worldCall(...)
            local w = Refs.World
            local f = w and rawget(w, "call")
            if type(f) ~= "function" then return false end
            return (pcall(f, ...))
        end

        local function roomFor(id)
            local ok, r = pcall(function() return Refs.Inv:room(id) end)
            if ok and type(r) == "number" then return r end
            return 1000
        end

        -- Convert lock: meniru tombol convert game (sama seperti Bag.convertLock): inventori lokal diubah
        -- DULU, baru World.call("ConvertLock"). Kalau panggilan gagal, inventori lokal dikembalikan.
        local function convertRaw(from, to, nFrom, nTo)
            if invCount(from) < nFrom then return false end
            local inv = Refs.Inv
            if not inv then return false end
            local before = invCount(to)
            local okL = pcall(function()
                inv:remove(from, nFrom)
                inv:add(to, nTo)
            end)
            if not okL then return false end
            if not worldCall("ConvertLock", from, to) then
                pcall(function()
                    inv:remove(to, nTo)
                    inv:add(from, nFrom)
                end)
                return false
            end
            pcall(function() local v = Session.VisualClothes if v and v.reapply then v.reapply() end end)
            task.wait(0.15)
            return invCount(to) >= before + nTo
        end

        -- 1 lock besar -> 100 lock kecil
        local function split(from, to)
            if roomFor(to) < 100 then return false end
            return convertRaw(from, to, 1, 100)
        end

        DC.split = split -- dipakai /dd (didefinisikan lebih awal di luar blok ini)

        -- 100 lock kecil -> 1 lock besar: 100 WL = 1 DL, 100 DL = 1 BGL
        local function merge(from, to)
            if invCount(from) < 100 then return false end
            if roomFor(to) < 1 then return false end
            return convertRaw(from, to, 100, 1)
        end

        -- Kosongkan tempat di tas untuk `need` buah item `id` (dipanggil sebelum ambil WL/DL).
        -- WL penuh -> jadikan DL; DL penuh -> jadikan BGL.
        local function makeRoom(id, need)
            need = need or 1
            local n = 0
            while live() and roomFor(id) < need do
                local ok = false
                if id == WL then ok = merge(WL, DL)
                elseif id == DL then ok = merge(DL, BGL) end
                if not ok then break end
                n += 1
            end
            return n
        end

        -- Convert otomatis selama take: setiap WL >= 100 jadi DL, DL >= 100 jadi BGL
        -- (supaya tas tidak penuh: "You don't have room in your backpack!")
        local function autoMerge()
            local n = 0
            while live() and invCount(WL) >= 100 do
                if not merge(WL, DL) then break end
                n += 1
            end
            while live() and invCount(DL) >= 100 do
                if not merge(DL, BGL) then break end
                n += 1
            end
            return n
        end
        HOST.autoMerge = autoMerge

        -- pastikan WL cukup untuk `need`; kurang -> pecah DL (BGL jadi DL dulu kalau DL juga habis)
        local function splitFor(need)
            local short = need - invCount(WL)
            while short > 0 and live() do
                if roomFor(WL) < 100 then break end -- slot WL penuh: drop dulu, lanjut di putaran berikut
                if invCount(DL) < 1 then
                    if roomFor(DL) < 100 or not split(BGL, DL) then break end
                end
                if not split(DL, WL) then break end
                short -= 100
            end
        end

        -- Sebelum drop: lock di tas yang melebihi kebutuhan /win dipadatkan otomatis.
        -- WL cuma dipadatkan dari kelebihan di atas `need`; DL cuma dipadatkan kalau WL sudah cukup
        -- (kalau tidak, DL masih diperlukan untuk dipecah jadi WL).
        local function mergeSpare(need)
            local n = 0
            while live() and invCount(WL) - need >= 100 do
                if not merge(WL, DL) then break end
                n += 1
            end
            if invCount(WL) >= need then
                while live() and invCount(DL) >= 100 do
                    if not merge(DL, BGL) then break end
                    n += 1
                end
            end
            return n
        end

        function HOST.cmdTax(text)
            local raw = tostring(text or ""):gsub("[%%%s]", ""):gsub(",", ".")
            if raw == "" then
                hsay(HOST.Tax and ("Tax sekarang %s%%. Ubah: /tax <persen>"):format(HOST.Tax)
                    or "Tax belum diatur. Pakai: /tax <persen>, contoh /tax 10")
                refresh()
                return
            end
            local v = tonumber(raw)
            if not v or v < 0 or v > 100 then
                hsay("Pakai: /tax <persen 0-100>, contoh /tax 10")
                return
            end
            HOST.Tax = v
            if UI.HostTaxInput then pcall(function() UI.HostTaxInput:Set(tostring(v), false) end) end
            local pay, cut = payout()
            hsay(("Tax %s%%\nPot %d WL -> Drop %d WL (tax %d WL)"):format(v, HOST.Pot, pay, cut))
            refresh()
        end

        function HOST.cmdPos(text)
            local raw = tostring(text or ""):lower()
            local key
            if raw:find("save", 1, true) or raw:match("^%s*s%s*$") or raw:match("^%s*3") then
                key = "PosSave"
            else
                local n = tonumber(raw:match("%d+"))
                if n == 1 or n == 2 then key = "Pos" .. n end
            end
            if not key then
                hsay("Pakai: /pos 1, /pos 2, atau /pos save (berdiri di titik drop, lalu ketik)")
                return
            end
            if not inWorld() then hsay("Masuk world dulu") return end
            -- cara ui_slowbox: data game dicari dulu (sampai 20 dtk, scan berat dibatasi tiap 8 dtk) sebelum posisi dibaca
            if not playerState() then
                local t0, nextTry = os.clock(), 0
                while alive() and not playerState() and os.clock() - t0 < 20 do
                    if os.clock() >= nextTry then
                        nextTry = os.clock() + 8
                        pcall(findRefs)
                    end
                    task.wait(0.5)
                end
            end
            local x, y = Auto.here()
            if not x then
                local s0 = playerState()
                if s0 then x, y = math.floor(s0.x), math.floor(s0.y - 0.475) end
            end
            if not x then hsay("Posisi karakter belum terbaca. Masuk world lalu coba lagi (atau tekan 'Hubungkan ke game')", 6) return end
            local st = playerState()
            local p = { world = Guard.worldName(), x = x, y = y, face = st and ((st.facing or 1) < 0 and -1 or 1) or 0 }
            HOST[key] = p
            hsay(((key == "PosSave") and "Pos Save (tax) diset: %s" or ("Pos " .. key:sub(4) .. " diset: %s")):format(fmtPos(p)))
            refresh()
        end

        function HOST.cmdPot(text)
            if tostring(text or ""):lower():find("reset", 1, true) then
                HOST.Pot, HOST.Paid, HOST.TaxPaid = 0, 0, 0
                hsay("Pot di-reset ke 0")
                refresh()
                return
            end
            local pay, cut = payout()
            hsay(("Pot %d WL | %s"):format(HOST.Pot,
                pay and ("tax %s%% (%d WL) | Drop %d WL"):format(HOST.Tax, cut, pay) or "tax belum diatur (/tax <persen>)"), 6)
            refresh()
        end

        -- Ambil WL/DL/BGL dari Display Box lewat fungsi game World.displayTake(x, y, ...).
        -- Argumen ke-3 belum pasti (3 parameter), jadi dicoba beberapa bentuk dan diverifikasi
        -- dari isi box + saldo. Bentuk yang berhasil diingat untuk pengambilan berikutnya.
        function HOST.takeDisplays(range, liveFn)
            local info = { found = 0, taken = 0, fail = {} }
            local w = Refs.World
            local isWanted = { [WL] = true, [DL] = true, [BGL] = true }
            local take = type(w) == "table" and rawget(w, "displayTake") or nil
            local dsp = type(w) == "table" and rawget(w, "displays") or nil
            if type(take) ~= "function" or type(dsp) ~= "table" or type(dsp.get) ~= "function" then
                info.fail[#info.fail + 1] = "fungsi display game tidak ditemukan"
                return info
            end
            local s = playerState()
            if not s then return info end
            local cx, cy = s.x, s.y - 0.475
            local tiles, seen = {}, {}
            for _, d in ipairs(Drops.list or {}) do
                if type(d) == "table" and type(d.display) == "table" and isWanted[d.id]
                    and type(d.x) == "number" and type(d.y) == "number"
                    and math.abs(d.x - cx) <= range and math.abs(d.y - cy) <= range then
                    local tx, ty = d.display.x, d.display.y
                    if type(tx) == "number" and type(ty) == "number" and not seen[ty * 100000 + tx] then
                        seen[ty * 100000 + tx] = true
                        tiles[#tiles + 1] = { x = tx, y = ty }
                    end
                end
            end
            local function listAt(x, y)
                local ok, list = pcall(dsp.get, x, y)
                return ok and type(list) == "table" and list or {}
            end
            local function firstWanted(x, y)
                for i, e in ipairs(listAt(x, y)) do
                    if type(e) == "table" and isWanted[e[1]] and (e[2] or 0) > 0 then return i, e end
                end
            end
            local function totalCount(x, y)
                local n = 0
                for _, e in ipairs(listAt(x, y)) do
                    if type(e) == "table" then n += (e[2] or 0) end
                end
                return n
            end
            local variants = {
                function(x, y, i, e) return take(x, y, i) end,
                function(x, y, i, e) return take(x, y) end,
                function(x, y, i, e) return take(x, y, e[1]) end,
            }
            local order = { 1, 2, 3 }
            if HOST.DisplayVariant then
                order = { HOST.DisplayVariant }
                for k = 1, 3 do if k ~= HOST.DisplayVariant then order[#order + 1] = k end end
            end
            for _, t in ipairs(tiles) do
                if liveFn and not liveFn() then break end
                if firstWanted(t.x, t.y) then
                    info.found += 1
                    -- berdiri di box (game: "stand at it") sebelum mengambil
                    pcall(Auto.walkTo, t.x, t.y, 30, liveFn)
                    task.wait(0.1)
                    for _ = 1, 8 do
                        local i, e = firstWanted(t.x, t.y)
                        if not i then break end
                        local beforeN, beforeW = totalCount(t.x, t.y), totalWL()
                        local worked = false
                        pcall(makeRoom, e[1], math.min(e[2] or 1, 200))
                        for _, k in ipairs(order) do
                            pcall(variants[k], t.x, t.y, i, e)
                            local t0 = os.clock()
                            repeat
                                task.wait(0.04)
                                if totalCount(t.x, t.y) < beforeN or totalWL() ~= beforeW then worked = true end
                            until worked or os.clock() - t0 > 1.5
                            if worked then
                                HOST.DisplayVariant = k
                                break
                            end
                        end
                        if not worked then
                            info.fail[#info.fail + 1] = ("Display (%d,%d): game tidak merespons"):format(t.x, t.y)
                            break
                        end
                        info.taken += 1
                    end
                end
            end
            return info
        end

        -- /win: ambil isi Display Box di sekitar Pos 1 & Pos 2 SAMBIL DIAM (tanpa jalan, tanpa scan lantai).
        -- Langsung kirim displayTake dari tempat berdiri. Hanya kalau server menolak (terlalu jauh) baru jalan ke box 1x.
        function HOST.takePosBoxes(liveFn)
            local info = { found = 0, taken = 0, fail = {}, walked = false, value = 0 } -- value = nilai WL yang benar-benar keluar dari box
            local w = Refs.World
            local take = type(w) == "table" and rawget(w, "displayTake") or nil
            local dsp = type(w) == "table" and rawget(w, "displays") or nil
            if type(take) ~= "function" or type(dsp) ~= "table" or type(dsp.get) ~= "function" then
                info.fail[#info.fail + 1] = "fungsi display game tidak ditemukan"
                return info
            end
            local isWanted = { [WL] = true, [DL] = true, [BGL] = true }
            local function listAt(x, y)
                local ok, list = pcall(dsp.get, x, y)
                return ok and type(list) == "table" and list or {}
            end
            local function firstWanted(x, y)
                for i, e in ipairs(listAt(x, y)) do
                    if type(e) == "table" and isWanted[e[1]] and (e[2] or 0) > 0 then return i, e end
                end
            end
            local LV = { [WL] = 1, [DL] = 100, [BGL] = 10000 }
            local function boxValue(x, y) -- nilai WL/DL/BGL di box (dalam WL)
                local v = 0
                for _, e in ipairs(listAt(x, y)) do
                    if type(e) == "table" and LV[e[1]] then v += (e[2] or 0) * LV[e[1]] end
                end
                return v
            end
            local function totalCount(x, y)
                local n = 0
                for _, e in ipairs(listAt(x, y)) do
                    if type(e) == "table" then n += (e[2] or 0) end
                end
                return n
            end
            local worldName = Guard.worldName()
            local R = HOST.BoxRadius or 3
            local tiles, seen = {}, {}
            for _, key in ipairs({ "Pos1", "Pos2" }) do
                local p = HOST[key]
                if p and p.world == worldName and type(p.x) == "number" and type(p.y) == "number" then
                    for dy = -R, R do
                        for dx = -R, R do
                            local x, y = math.floor(p.x) + dx, math.floor(p.y) + dy
                            local k = y * 100000 + x
                            if x >= 0 and y >= 0 and not seen[k] and firstWanted(x, y) then
                                seen[k] = true
                                tiles[#tiles + 1] = { x = x, y = y }
                            end
                        end
                    end
                end
            end
            local variants = {
                function(x, y, i, e) return take(x, y, i) end,
                function(x, y, i, e) return take(x, y) end,
                function(x, y, i, e) return take(x, y, e[1]) end,
            }
            local order = { 1, 2, 3 }
            if HOST.DisplayVariant then
                order = { HOST.DisplayVariant }
                for k = 1, 3 do if k ~= HOST.DisplayVariant then order[#order + 1] = k end end
            end
            for _, t in ipairs(tiles) do
                if liveFn and not liveFn() then break end
                info.found += 1
                local walked = false
                for _ = 1, 14 do
                    if liveFn and not liveFn() then break end
                    local i, e = firstWanted(t.x, t.y)
                    if not i then break end
                    local beforeN, beforeW, beforeV = totalCount(t.x, t.y), totalWL(), boxValue(t.x, t.y)
                    pcall(makeRoom, e[1], math.min(e[2] or 1, 200))
                    local worked = false
                    for _, k in ipairs(order) do
                        pcall(variants[k], t.x, t.y, i, e)
                        local t0 = os.clock()
                        repeat
                            task.wait(0.02)
                            if totalCount(t.x, t.y) < beforeN or totalWL() ~= beforeW then worked = true end
                        until worked or os.clock() - t0 > 0.6
                        if worked then
                            HOST.DisplayVariant = k
                            break
                        end
                    end
                    if worked then
                        info.taken += 1
                        info.value += math.max(0, beforeV - boxValue(t.x, t.y))
                    elseif not walked then
                        -- cadangan: server menolak dari jauh -> datangi box sekali, lalu coba lagi
                        walked, info.walked = true, true
                        pcall(Auto.walkTo, t.x, t.y, 30, liveFn)
                    else
                        info.fail[#info.fail + 1] = ("Display (%d,%d): game tidak merespons"):format(t.x, t.y)
                        break
                    end
                end
            end
            return info
        end

        -- titik drop hadiah/tax terakhir: WL di sini bukan untuk di-take lagi
        local function nearPrize(d, world)
            for _, L in ipairs({ HOST.Last, HOST.SaveLast }) do
                if L and L.world == world and math.abs(d.x - L.x) <= 2.5 and math.abs(d.y - L.y) <= 2.5 then
                    return true
                end
            end
            return false
        end

        function HOST.cmdTake(text, inWin)
            if not guard() then return 0 end
            local range = tonumber(tostring(text or ""):match("%d+%.?%d*")) or HOST.Range or 8
            range = math.clamp(range, 1, 40)
            local before = totalWL()
            local world = Guard.worldName()
            -- Pindai WL di sekitar + alasan kalau dilewati (dipakai untuk pesan hasil)
            local function scan()
                local st = { seen = 0, unarmed = 0, prize = 0, protected = 0, display = 0, ready = {} }
                local okS = pcall(function()
                    local s = playerState()
                    if not s then return end
                    local cx, cy = s.x, s.y - 0.475
                    for _, d in ipairs(Drops.list or {}) do
                        if type(d) == "table" and d.id == WL and type(d.x) == "number" and type(d.y) == "number"
                            and (d.n or 0) > 0 and math.abs(d.x - cx) <= range and math.abs(d.y - cy) <= range then
                            st.seen += 1
                            if d.display then
                                st.display += 1 -- isi display box: bukan drop, tidak bisa diambil
                            elseif d.armed == false then
                                st.unarmed += 1
                            elseif nearPrize(d, world) then
                                st.prize += 1
                            elseif AutoDrop.isProtected(d) then
                                st.protected += 1
                            else
                                st.ready[#st.ready + 1] = d
                            end
                        end
                    end
                end)
                return st, okS
            end
            local st0 = scan()
            local st1, dinfo = st0, nil
            DC.Busy, DC.Stop = true, false
            local Mv = Auto.Move
            HOST.Dbg = {}
            Mv.FetchFail = {} -- cache gagal lama (30-300 dtk) dibersihkan supaya WL dicoba lagi
            -- penukar otomatis: jalan di latar belakang selama take (WL>=100 -> DL, DL>=100 -> BGL)
            local merging = true
            task.spawn(function()
                while merging and alive() do
                    pcall(autoMerge)
                    task.wait(0.1)
                end
            end)
            local okRun, errRun = pcall(function()
                Auto.autoBegin()
                -- WL yang kamu buang sendiri baru bisa dipungut setelah badan menjauh (armed): geser dulu
                if st0.unarmed > 0 and #st0.ready == 0 then
                    local ox, oy = Auto.here()
                    for _, dx in ipairs(ox and oy and { 3, -3, 4, -4 } or {}) do
                        if not live() then break end
                        local okW, reached = pcall(Auto.walkTo, ox + dx, oy, 8, live)
                        if okW and reached then break end
                    end
                    task.wait(0.5)
                end
                -- WL yang tadi di-drop sebagai hadiah (di sekitar titik drop terakhir) tidak ikut diambil lagi
                Mv.fetchDrops(live, range, function(d)
                    if d.id ~= WL then return false end
                    if nearPrize(d, world) then return false end
                    return true
                end, 30)
                -- Yang masih tertinggal (mis. terhalang gate/pintu, tidak ada jalan): coba ambil langsung ke server.
                -- Server yang menentukan boleh/tidaknya (jarak), kalau ditolak tidak apa-apa.
                st1 = scan()
                local tried = 0
                for _, d in ipairs(st1.ready) do
                    if not live() or tried >= 12 then break end
                    if table.find(Drops.list or {}, d) then
                        tried += 1
                        -- 1) datangi langsung (abaikan filter & cache gagal), 2) ambil lewat server
                        local okV, vOk, vWhy = pcall(Mv.visitDrop, d)
                        local stillThere = table.find(Drops.list or {}, d) ~= nil and (d.n or 0) > 0
                        local tOk = false
                        if stillThere then
                            local okT, r = pcall(Drops.takeDrop, d)
                            tOk = okT and r and true or false
                        end
                    end
                end
                -- WL/DL/BGL di display box diambil lewat fungsi display game
                local okD, dres = pcall(HOST.takeDisplays, range, live)
                if okD then dinfo = dres end
                -- tunggu saldo berhenti berubah (balasan server)
                local t0, stableAt, v = os.clock(), os.clock(), totalWL()
                while alive() and os.clock() - t0 < 3 and os.clock() - stableAt < 0.4 do
                    task.wait(0.05)
                    local now = totalWL()
                    if now ~= v then v, stableAt = now, os.clock() end
                end
            end)
            merging = false
            pcall(autoMerge) -- sisa terakhir
            DC.Busy = false
            pcall(releaseInput)
            pcall(autoEnd)
            if not okRun then hsay("Take error: " .. tostring(errRun), 8) end
            local gained = math.max(0, totalWL() - before)
            HOST.Pot += gained
            local pay, cut = payout()
            local info = pay and ("tax %s%% (%d WL) -> Drop %d WL"):format(HOST.Tax, cut, pay) or "tax belum diatur (/tax <persen>)"
            if gained > 0 then
                -- dalam /win ringkasan ditampilkan di akhir, jadi tidak perlu notifikasi ganda
                if not inWin then hsay(("Take +%d WL\nPot %d WL | %s"):format(gained, HOST.Pot, info), 8) end
            else
                local why = ""
                hsay(("Tidak ada WL baru dalam jarak %s tile%s\nPot %d WL | %s"):format(range, why, HOST.Pot, info), 8)
            end
            refresh()
            return gained
        end

        -- Drop `amount` WL (nilai) di posisi yang sedang ditempati. Urutan: WL (dipecah dari DL kalau kurang);
        -- kalau pecah DL gagal, pakai DL/BGL utuh sesuai nilai. Mengembalikan jumlah WL yang ter-drop + alasan gagal.
        -- cara drop dari ui_slowbox: daftar { id, n } dijatuhkan ke tile depan karakter (Hud.onDrop), berurutan, tunggu inventori berkurang
        local DROP_LV = { [242] = 1, [1796] = 100, [7188] = 10000 }
        local function runDrop(list) -- mengembalikan nilai WL yang BENAR-BENAR keluar dari tas (dihitung dari tiap item yang berkurang)
            local dropped = 0
            local f = Refs.Hud and rawget(Refs.Hud, "onDrop")
            if type(f) ~= "function" then return 0 end
            for _, it in ipairs(list) do
                local left, fails = it.n, 0
                while left > 0 and live() do
                    local before = invCount(it.id)
                    local amount = math.min(200, left, before)
                    if amount <= 0 then break end
                    local okc = pcall(f, it.id, amount)
                    local t0, took = os.clock(), 0
                    while okc and alive() and took <= 0 and os.clock() - t0 < 1.2 do
                        task.wait(0.1)
                        took = before - invCount(it.id)
                    end
                    if took > 0 then
                        left -= took
                        dropped += took * (DROP_LV[it.id] or 0)
                        fails = 0
                    else
                        fails += 1
                        if fails >= 3 then break end
                        task.wait(0.5)
                    end
                end
                if not live() then break end
            end
            return dropped
        end

        local function dropValue(amount, label)
            local remaining, failMsg = amount, nil
            for _ = 1, 40 do
                if remaining <= 0 or not live() then break end
                splitFor(remaining)
                local list = {}
                local need = remaining
                if invCount(WL) >= need then
                    list[1] = { id = WL, n = need }
                else
                    local bgl = math.min(need // 10000, invCount(BGL))
                    if bgl > 0 then list[#list + 1] = { id = BGL, n = bgl } need -= bgl * 10000 end
                    local dl = math.min(need // 100, invCount(DL))
                    if dl > 0 then list[#list + 1] = { id = DL, n = dl } need -= dl * 100 end
                    local wl = math.min(need, invCount(WL))
                    if wl > 0 then list[#list + 1] = { id = WL, n = wl } end
                end
                if #list == 0 then failMsg = "lock habis / gagal memecah" break end
                local got = runDrop(list) or 0 -- hanya yang benar-benar dijatuhkan (bukan selisih saldo tas)
                DC.Busy = true
                got = math.min(got, remaining)
                if got <= 0 then failMsg = "drop ditolak" break end
                remaining -= got
            end
            return amount - math.max(remaining, 0), failMsg
        end

        -- rute kosong = A* biasa (jalur terpendek), bukan rute yang memutar menghindari item yang baru di-drop
        local function directRoute() return nil end

        local function winRun(text)
            local n = tonumber(tostring(text or ""):match("%d+"))
            if n ~= 1 and n ~= 2 then hsay("Pakai: /win 1 atau /win 2") return end
            if not guard() then return end
            local pos = HOST["Pos" .. n]
            if not pos then hsay(("Pos %d belum diset (berdiri di titiknya, ketik /pos %d)"):format(n, n)) return end
            if pos.world ~= Guard.worldName() then
                hsay(("Pos %d ada di world %s, kamu di %s"):format(n, tostring(pos.world), Guard.worldName()), 6)
                return
            end
            if HOST.Tax == nil then hsay("Tax belum diatur. Pakai: /tax <persen>") return end
            local save = HOST.PosSave
            if save and save.world ~= Guard.worldName() then
                hsay(("Pos Save ada di world %s, kamu di %s (tax tidak akan di-drop)"):format(tostring(save.world), Guard.worldName()), 6)
                save = nil
            end

            -- tempat berdiri sekarang: ke sini host kembali setelah drop
            local sx, sy = Auto.here()

            -- 1) take WL/DL/BGL dari Display Box di Pos 1 & Pos 2: INSTAN, badan diam di tempat (masuk ke pot).
            --    Kalau tidak ada box berisi di sekitar Pos 1/2 -> cara lama (take lantai + box dalam radius).
            do
                local before = totalWL()
                DC.Busy, DC.Stop = true, false
                local okB, binfo = pcall(HOST.takePosBoxes, live)
                DC.Busy = false
                if okB and binfo and binfo.found > 0 then
                    local t0, stableAt, v = os.clock(), os.clock(), totalWL()
                    while alive() and os.clock() - t0 < 1.2 and os.clock() - stableAt < 0.15 do
                        task.wait(0.03)
                        local now = totalWL()
                        if now ~= v then v, stableAt = now, os.clock() end
                    end
                    pcall(autoMerge)
                    -- pot HANYA dari yang terambil: nilai yang keluar dari box, dibatasi selisih tas (tidak mungkin lebih dari yang masuk tas)
                    local inBag = math.max(0, totalWL() - before)
                    local taken = (binfo.value or 0) > 0 and math.min(binfo.value, inBag) or inBag
                    HOST.Pot += taken
                    if #binfo.fail > 0 then hsay(table.concat(binfo.fail, "; ", 1, math.min(#binfo.fail, 3)), 6) end
                    refresh()
                else
                    HOST.cmdTake("", true)
                end
            end
            if HOST.Pot <= 0 then hsay("Pot kosong: tidak ada WL yang terambil, tidak ada yang di-drop", 6) return end

            -- tunggu sebentar sampai hitungan pot, tax, dan saldo tas pas; begitu pas langsung lanjut ke Pos (maks 3 dtk)
            local pay, cut, due, taxDue
            do
                local tEnd = os.clock() + 3
                while true do
                    pay, cut, due = payout()
                    taxDue = save and math.max(0, cut - HOST.TaxPaid) or 0
                    local _, _, _, tot = balance()
                    if tot >= due + taxDue or not alive() or os.clock() >= tEnd then break end
                    task.wait(0.05)
                end
            end
            if pay <= 0 and taxDue <= 0 then
                hsay(("Pot %d WL habis kena tax %s%%, tidak ada yang di-drop"):format(HOST.Pot, HOST.Tax), 6)
                return
            end
            if due <= 0 and taxDue <= 0 then hsay("Semua WL pot ini sudah ter-drop. /pot reset untuk mulai pot baru") return end
            local _, _, _, total = balance()
            if total < due + taxDue then
                hsay(("Saldo kurang: butuh %d WL, punya %d WL"):format(due + taxDue, total), 6)
                return
            end

            -- otomatis convert lock sebelum drop (100 WL -> 1 DL, 100 DL -> 1 BGL)
            pcall(mergeSpare, due + taxDue)

            local pot = HOST.Pot
            local remaining, taxRemaining, failMsg = due, taxDue, nil
            DC.Busy, DC.Stop = true, false
            local ox, oy = sx, sy
            local okRun, errRun = pcall(function()
                if not ox then ox, oy = Auto.here() end
                Auto.autoBegin()

                -- 2) bayar pemenang di Pos n
                if remaining > 0 then
                    -- rute langsung & tercepat: tanpa rute hindar-drop (yang bikin memutar), jeda antar langkah dipersingkat
                    local okW, reached = pcall(Auto.walkTo, pos.x, pos.y, 60, live, directRoute, true)
                    if not (okW and reached) then failMsg = "tidak bisa jalan ke Pos " .. n return end
                    pcall(Session.bindMovement, true)
                    if (pos.face or 0) ~= 0 then turnTo(pos.face) end
                    local s = playerState()
                    HOST.Last = { world = pos.world, x = s and s.x or pos.x, y = s and (s.y - 0.475) or pos.y }
                    local got, why = dropValue(remaining, "/win " .. n)
                    remaining -= got
                    HOST.Paid += got
                    if why and remaining > 0 then failMsg = why .. " di Pos " .. n return end
                end

                -- 3) drop tax di Pos Save
                if taxRemaining > 0 and live() then
                    Auto.autoBegin()
                    local okW, reached = pcall(Auto.walkTo, save.x, save.y, 60, live, directRoute, true)
                    if not (okW and reached) then failMsg = "tidak bisa jalan ke Pos Save" return end
                    pcall(Session.bindMovement, true)
                    if (save.face or 0) ~= 0 then turnTo(save.face) end
                    local s = playerState()
                    HOST.SaveLast = { world = save.world, x = s and s.x or save.x, y = s and (s.y - 0.475) or save.y }
                    local got, why = dropValue(taxRemaining, "/tax save")
                    taxRemaining -= got
                    HOST.TaxPaid += got
                    if why and taxRemaining > 0 then failMsg = why .. " di Pos Save" end
                end
            end)
            -- kembali ke tempat semula (tempat kamu berdiri saat /win)
            pcall(function()
                if ox and live() then
                    Auto.autoBegin()
                    pcall(Auto.walkTo, ox, oy, 60, live)
                end
            end)
            DC.Busy = false
            pcall(releaseInput)
            pcall(autoEnd)
            if not okRun then failMsg = failMsg or tostring(errRun) end

            if remaining <= 0 and taxRemaining <= 0 then
                HOST.Pot, HOST.Paid, HOST.TaxPaid = 0, 0, 0
                local taxTxt = save and ("tax %s%% (%d WL) di-drop ke Pos Save"):format(HOST.Tax, taxDue)
                    or ("tax %s%% (%d WL) ditahan, Pos Save belum diset (/pos save)"):format(HOST.Tax, cut)
                hsay(("Win %d selesai: %d WL Di Drop Di Pos %d\nPot %d WL | %s"):format(n, pay, n, pot, taxTxt), 8)
            else
                hsay(("Win %d belum selesai%s\nSisa winner %d WL, sisa tax %d WL. Ketik /win %d lagi untuk lanjut"):format(
                    n, failMsg and (" (" .. failMsg .. ")") or "", remaining, taxRemaining, n), 9)
            end
            refresh()
        end

        -- Kunci: perintah /win yang masuk dobel (ketik 2x, chat terbaca 2 jalur, atau diulang saat take belum selesai)
        -- diabaikan, supaya pot yang sama tidak di-drop dua kali.
        function HOST.cmdWin(text)
            if HOST.WinBusy then hsay("/win masih jalan, perintah dobel diabaikan", 4) return end
            if os.clock() - (HOST.WinEnd or -10) < 2 then hsay("/win baru selesai, perintah dobel diabaikan", 4) return end
            HOST.WinBusy = true
            local okW, errW = pcall(winRun, text)
            HOST.WinBusy = false
            HOST.WinEnd = os.clock()
            if not okW then hsay("Win error: " .. tostring(errW), 8) end
        end
    end

    -- ===== WRENCH CEPAT: /wp (pull), /wk (kick), /wb (ban) =====
    -- Perintah ini HANYA MENGAKTIFKAN mode (seperti /dd). Setelah aktif, klik pemain dengan Wrench:
    -- jendela menu game tidak dibuka, aksi langsung dikirim ke server lewat Net.call("WorldCommand", ...)
    -- (panggilan yang sama dengan menu Wrench asli). Ulangi perintah yang sama atau "/wp off" untuk mematikan.
    local WR = { Mode = nil, Hooked = {}, Last = 0, Log = {} }
    local WR_KIND = { wp = "pull", wk = "kick", wb = "ban" }
    local WR_LABEL = { pull = "PULL", kick = "KICK", ban = "BAN" }
    local wsInstall, wrOnNetCall -- diisi di bawah
    local WR_SIGNALS = { "MouseButton1Click", "MouseButton1Down", "MouseButton1Up", "TouchTap", "Activated" }

    local function wrSay(msg, dur) notify("Wrench Cepat", msg, dur or 4) end
    local function wrLog(msg)
        WR.Log[#WR.Log + 1] = ("%.1f %s"):format(os.clock() % 10000, msg)
        if #WR.Log > 40 then table.remove(WR.Log, 1) end
        print("[SlowBox] wrench: " .. msg)
    end
    local function wrClean(s) return (tostring(s or ""):gsub("`.", "")) end

    -- Daftar pemain lain di world: { id, name }
    local function wrPlayers()
        local out, seenId = {}, {}
        local o = Refs.Others
        if o and type(rawget(o, "list")) == "function" then
            local ok, list = pcall(o.list)
            if ok and type(list) == "table" then
                for _, e in ipairs(list) do
                    local uid = type(e) == "table" and tonumber(e[1] or e.userId)
                    if uid and uid ~= LocalPlayer.UserId and not seenId[uid] then
                        seenId[uid] = true
                        out[#out + 1] = { id = uid, name = wrClean(e[2] or e.name or uid) }
                    end
                end
            end
        end
        for _, pl in ipairs(Players:GetPlayers()) do
            if pl ~= LocalPlayer and not seenId[pl.UserId] then
                seenId[pl.UserId] = true
                out[#out + 1] = { id = pl.UserId, name = pl.Name }
            end
        end
        return out
    end

    local function wrMatch(v, players)
        local tv = type(v)
        if tv == "number" then
            for _, p in ipairs(players) do if p.id == v then return p end end
        elseif tv == "string" and v ~= "" then
            local l = wrClean(v):lower()
            for _, p in ipairs(players) do
                if p.name:lower() == l or tostring(p.id) == l then return p end
            end
        end
        return nil
    end

    -- Cari target dari tombol Wrench: nama/atribut GUI dulu, lalu isi (upvalue) fungsi klik asli game.
    local function wrTarget(btn, fns)
        local players = wrPlayers()
        local inst = btn
        for _ = 1, 4 do
            if not inst then break end
            local p = wrMatch(inst.Name, players)
            if p then return p end
            local okA, attrs = pcall(function() return inst:GetAttributes() end)
            if okA and type(attrs) == "table" then
                for _, v in pairs(attrs) do
                    p = wrMatch(v, players)
                    if p then return p end
                end
            end
            for _, ch in ipairs(inst:GetChildren()) do
                if ch:IsA("ValueBase") then
                    p = wrMatch(ch.Value, players)
                    if p then return p end
                end
            end
            inst = inst.Parent
        end
        local function scanTable(t, depth)
            if type(t) ~= "table" or depth > 2 then return nil end
            local c = 0
            for k, v in pairs(t) do
                c += 1
                if c > 40 then break end
                local p = wrMatch(v, players)
                if p then return p end
                if type(v) == "table" then
                    p = scanTable(v, depth + 1)
                    if p then return p end
                end
            end
            return nil
        end
        for _, f in ipairs(fns or {}) do
            for _, u in pairs(getUpvalues(f)) do
                local p = wrMatch(u, players) or scanTable(u, 1)
                if p then return p end
            end
        end
        return nil
    end

    -- Kirim aksi ke server, persis seperti menu Wrench game:
    --   Net.call("WorldCommand", "pull" | "kick" | "wban", "#<UserId>")
    local WR_CMD = { pull = "pull", kick = "kick", ban = "wban" }
    local function wrPerform(kind, target)
        local label = WR_LABEL[kind]
        if not (NetOk and type(Net) == "table" and type(Net.call) == "function") then
            wrSay("Net.call tidak ketemu, tekan 'Hubungkan ke game' dulu", 6)
            return false
        end
        local arg = "#" .. tostring(target.id)
        local ok, res = pcall(Net.call, "WorldCommand", WR_CMD[kind], arg)
        wrLog(("WorldCommand %s %s -> ok=%s res=%s"):format(WR_CMD[kind], arg, tostring(ok), tostring(res)))
        if not ok then
            wrSay((label .. " %s gagal: %s"):format(target.name, tostring(res)), 6)
            return false
        end
        -- server membalas nil kalau berhasil; balasan berisi teks = pesan error / penolakan
        local msg
        if type(res) == "table" and type(res.lines) == "table" then
            local parts = {}
            for _, l in ipairs(res.lines) do parts[#parts + 1] = wrClean(l) end
            msg = table.concat(parts, " ")
        elseif type(res) == "string" and res ~= "" then
            msg = wrClean(res)
        end
        if msg and msg ~= "" then
            wrSay((label .. " %s: %s"):format(target.name, msg), 6)
            return false
        end
        wrSay((label .. " %s terkirim"):format(target.name))
        return true
    end

    local function wrAct(rec)
        if os.clock() - WR.Last < 0.6 then return end
        WR.Last = os.clock()
        local kind = WR.Mode
        if not kind then return end
        local target = wrTarget(rec.btn, rec.fns)
        if not target then
            wrSay("Target tidak terbaca (atau kamu klik dirimu sendiri).", 6)
            return
        end
        wrPerform(kind, target)
    end

    local function wrSetEnabled(rec, on)
        for _, c in ipairs(rec.orig) do
            pcall(function() if on then c:Enable() else c:Disable() end end)
        end
    end

    local function wrHook(btn)
        if WR.Hooked[btn] or type(getconnections) ~= "function" then return end
        local rec = { btn = btn, orig = {}, fns = {} }
        for _, sig in ipairs(WR_SIGNALS) do
            local okS, signal = pcall(function() return btn[sig] end)
            if okS and signal then
                local okC, list = pcall(getconnections, signal)
                if okC and type(list) == "table" then
                    for _, c in ipairs(list) do
                        rec.orig[#rec.orig + 1] = c
                        local f = Session.connectionFunction(c)
                        if f then rec.fns[#rec.fns + 1] = f end
                    end
                end
            end
        end
        WR.Hooked[btn] = rec
        rec.mine = {}
        for _, sig in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down", "TouchTap" }) do
            local okC, conn = pcall(function()
                return btn[sig]:Connect(function()
                    wrLog("klik tombol Wrench via " .. sig)
                    if alive() and WR.Mode then task.spawn(wrAct, rec) end
                end)
            end)
            if okC and conn then rec.mine[#rec.mine + 1] = conn end
        end
        if WR.Mode then wrSetEnabled(rec, false) end
    end

    local function wrScan()
        local gg = PlayerGui:FindFirstChild("GameGui")
        if not gg then return end
        -- GameGui baru (dibuat ulang game): pasang pendeteksi tombol Wrench baru, lalu scan penuh sekali
        if WR.ScanGG ~= gg then
            WR.ScanGG = gg
            WR.Dirty = true
            if WR.AddConn then pcall(function() WR.AddConn:Disconnect() end) end
            WR.AddConn = nil
            local okA, conn = pcall(function()
                return gg.DescendantAdded:Connect(function(o)
                    if o.Name == "Wrench" then WR.Dirty = true end
                end)
            end)
            if okA and conn then
                WR.AddConn = conn
                Connections[#Connections + 1] = conn
            end
        end
        -- scan penuh hanya kalau ada tombol Wrench baru / GameGui baru / cadangan tiap 15 dtk
        local nowS = os.clock()
        if WR.Dirty or not WR.AddConn or nowS - (WR.FullAt or 0) > 15 then
            WR.Dirty = false
            WR.FullAt = nowS
            for _, d in ipairs(gg:GetDescendants()) do
                if d.Name == "Wrench" and d:IsA("GuiButton") then wrHook(d) end
            end
        end
        for btn, rec in pairs(WR.Hooked) do
            if not btn.Parent then
                for _, c in ipairs(rec.mine) do pcall(function() c:Disconnect() end) end
                WR.Hooked[btn] = nil
            end
        end
    end

    -- ===== Cegat klik pemain di world: Others.playerAt (game memakainya saat Wrench mengklik pemain) =====
    -- Saat mode aktif, Wrench dipegang, dan playerAt menemukan pemain lain: aksi dikirim langsung,
    -- hasil playerAt diganti nil supaya menu game tidak terbuka.

    local function wrFromValue(v, players, depth)
        depth = depth or 0
        local p = wrMatch(v, players)
        if p then return p end
        if type(v) == "table" and depth < 2 then
            for _, k in ipairs({ "userId", "UserId", "id", "Id", "uid", "name", "Name", "player", "Player" }) do
                local okF, fv = pcall(function() return v[k] end)
                if okF and fv ~= nil then
                    p = wrFromValue(fv, players, depth + 1)
                    if p then return p end
                end
            end
            local c = 0
            for _, fv in pairs(v) do
                c += 1
                if c > 20 then break end
                if type(fv) ~= "table" then
                    p = wrMatch(fv, players)
                    if p then return p end
                end
            end
        elseif typeof(v) == "Instance" then
            local pl = Players:GetPlayerFromCharacter(v)
            if pl then return wrMatch(pl.UserId, players) end
        end
        return nil
    end

    local function wrHoldingWrench()
        local id
        if Refs.Inv then pcall(function() id = tonumber(Refs.Inv.selected) end) end
        if not id then return nil end
        return tostring(itemName(id) or ""):lower() == "wrench"
    end

    -- ===== Pemicu: menu Wrench game terbuka (Net.call "SetBusy", 2) -> tekan otomatis tombol Pull/Kick/Ban milik game =====
    -- Game sendiri yang mengirim WorldCommand dengan target yang benar, jadi skrip tidak perlu tahu siapa yang diklik.
    local function wrVisible(d)
        local inst = d
        while inst and inst ~= PlayerGui do
            if inst:IsA("GuiObject") and not inst.Visible then return false end
            if inst:IsA("ScreenGui") and not inst.Enabled then return false end
            inst = inst.Parent
        end
        return inst == PlayerGui
    end

    -- Menu Wrench game terbuka -> cari SIAPA targetnya (UserId pemain lain tersimpan di kode tombol menu / state Menu game),
    -- lalu kirim WorldCommand sendiri. Tidak ada tombol yang ditekan, jadi tidak mungkin salah menekan tombol lain.
    local function wrFnValues(btn)
        local out, seenSet, visited = {}, {}, {}
        local function addVal(v)
            local tv = type(v)
            if (tv == "string" and #v <= 40) or tv == "number" then
                if not seenSet[v] then
                    seenSet[v] = true
                    out[#out + 1] = v
                end
            end
        end
        local function collect(f, depth)
            if type(f) ~= "function" or visited[f] or depth > 4 then return end
            visited[f] = true
            for _, u in pairs(getUpvalues(f)) do
                if type(u) == "function" then
                    collect(u, depth + 1)
                else
                    addVal(u)
                    if type(u) == "table" then
                        local n = 0
                        for _, v in pairs(u) do
                            n += 1
                            if n > 30 then break end
                            if type(v) == "function" then collect(v, depth + 1) else addVal(v) end
                        end
                    end
                end
            end
        end
        if type(getconnections) ~= "function" then return out end
        for _, sig in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up", "TouchTap" }) do
            local okS, signal = pcall(function() return btn[sig] end)
            if okS and signal then
                local okC, list = pcall(getconnections, signal)
                if okC and type(list) == "table" then
                    for _, c in ipairs(list) do collect(Session.connectionFunction(c), 0) end
                end
            end
        end
        return out
    end

    local function wrCheckValue(v, players)
        local p = wrMatch(v, players)
        if p then return p end
        if type(v) == "string" then
            local n = v:match("^#(%d+)$")
            if n then return wrMatch(tonumber(n), players) end
        end
        return nil
    end

    -- Cari data pemain di tabel state game (kedalaman & jumlah dibatasi)
    local function wrScanState(root, players)
        local budget, visited = 400, {}
        local function walk(t, depth, path)
            if type(t) ~= "table" or visited[t] or depth > 3 or budget <= 0 then return nil end
            visited[t] = true
            for k, v in pairs(t) do
                budget -= 1
                if budget <= 0 then return nil end
                local tv = type(v)
                if tv == "number" or tv == "string" then
                    local p = wrCheckValue(v, players)
                    if p then return p, path .. "." .. tostring(k) end
                elseif tv == "table" then
                    local p, where = walk(v, depth + 1, path .. "." .. tostring(k))
                    if p then return p, where end
                end
            end
            return nil
        end
        return walk(root, 0, "Menu")
    end

    local function wrFindTarget()
        local players = wrPlayers()
        if #players == 0 then return nil, nil, { "tidak ada pemain lain" } end
        local info = {}
        for _, d in ipairs(PlayerGui:GetDescendants()) do
            if d:IsA("TextButton") and wrVisible(d) then
                local vals = wrFnValues(d)
                for _, v in ipairs(vals) do
                    local p = wrCheckValue(v, players)
                    if p then return p, "tombol " .. d:GetFullName() end
                end
                info[#info + 1] = ("%s(%d nilai)"):format(d.Name, #vals)
            end
        end
        if Refs.Menu then
            local p, where = wrScanState(Refs.Menu, players)
            if p then return p, where end
        end
        return nil, nil, info
    end

    local function wrPress(btn)
        local fired = 0
        if type(getconnections) == "function" then
            for _, sig in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up" }) do
                local okS, signal = pcall(function() return btn[sig] end)
                if okS and signal then
                    local okC, list = pcall(getconnections, signal)
                    if okC and type(list) == "table" then
                        for _, c in ipairs(list) do
                            if pcall(function() c:Fire() end) then fired += 1 end
                        end
                    end
                end
            end
        end
        return fired
    end

    -- Tutup menu Wrench game: tekan tombol "x" yang terlihat (kalau ada), lalu bebaskan status busy
    local function wrCloseMenu()
        -- tombol x yang dipakai sebelumnya: kalau masih ada & terlihat, langsung dipakai (tanpa scan PlayerGui)
        local cx = WR.XBtn
        if cx and cx.Parent and wrVisible(cx) then
            local n = wrPress(cx)
            wrLog(("menu ditutup lewat tombol x (koneksi=%d) %s"):format(n, cx:GetFullName()))
            return true
        end
        WR.XBtn = nil
        for _, d in ipairs(PlayerGui:GetDescendants()) do
            if d:IsA("GuiButton") and tostring(d.Name):lower() == "x" and wrVisible(d) then
                WR.XBtn = d
                local n = wrPress(d)
                wrLog(("menu ditutup lewat tombol x (koneksi=%d) %s"):format(n, d:GetFullName()))
                return true
            end
        end
        pcall(Net.call, "SetBusy", 0)
        wrLog("tombol x tidak ketemu, SetBusy 0 dikirim")
        return false
    end

    local wrAutoBusy = false
    local function wrAutoPress()
        if wrAutoBusy then return end
        wrAutoBusy = true
        local kind = WR.Mode
        local label = kind and WR_LABEL[kind]
        local target, src, info
        local t0 = os.clock()
        while kind and WR.Mode == kind and os.clock() - t0 < 1.6 do
            target, src, info = wrFindTarget()
            if target then break end
            task.wait(0.4)
        end
        if target then
            wrLog(("target %s #%d dari %s"):format(target.name, target.id, tostring(src)))
            wrPerform(kind, target)
            task.wait(0.1)
            wrCloseMenu()
        else
            wrLog("target tidak ketemu. TextButton terlihat: " .. (#(info or {}) > 0 and table.concat(info, " | ") or "(tidak ada)"))
            wrSay("Menu Wrench terbuka tapi target tidak terbaca.", 6)
        end
        wrAutoBusy = false
    end

    function wrOnNetCall(name, a1)
        local menuOpen = name == "SetBusy" and a1 == 2
        if menuOpen and WR.Mode and wrHoldingWrench() == true then
            wrLog("menu Wrench terdeteksi terbuka (SetBusy 2)")
            task.spawn(wrAutoPress)
        end
    end

    local function wrSetMode(kind)
        WR.Mode = kind
        for _, rec in pairs(WR.Hooked) do wrSetEnabled(rec, kind == nil) end
        if kind then
            wrSay((WR_LABEL[kind] .. " AKTIF: klik pemain dengan Wrench.\nMatikan: ulangi /%s atau /%s off")
                :format(kind == "pull" and "wp" or kind == "kick" and "wk" or "wb", kind == "pull" and "wp" or kind == "kick" and "wk" or "wb"), 6)
        else
            wrSay("Wrench cepat MATI")
        end
    end

    local function cmdWrench(alias)
        return function(text)
            local kind = WR_KIND[alias]
            local arg = tostring(text or ""):lower()
            if arg:find("off") or arg:find("stop") or arg:find("mati") then
                wrSetMode(nil)
            elseif WR.Mode == kind then
                wrSetMode(nil)
            else
                if not inWorld() then wrSay("Masuk world dulu") return end
                wrScan()
                if not wsInstall() then wrSay("Net.call tidak ketemu, tekan 'Hubungkan ke game' dulu", 6) return end
                wrSetMode(kind)
            end
        end
    end

    -- Hook Net.call: meneruskan panggilan ke Wrench cepat.
    local WS = { Installed = false }

    function wsInstall()
        if WS.Installed then return true end
        if not (NetOk and type(Net) == "table" and type(Net.call) == "function") then return false end
        local orig = Net.call
        local function wrapper(...)
            if WR.Mode and wrOnNetCall then pcall(wrOnNetCall, ...) end
            return orig(...)
        end
        local done = false
        if type(hookfunction) == "function" then
            -- closure Lua biasa (bukan newcclosure) supaya aman untuk yield; juga menangkap referensi yang sudah di-cache game
            local ok, old = pcall(hookfunction, orig, wrapper)
            if ok and type(old) == "function" then orig = old done = true end
        end
        if not done then
            local ok = pcall(function() Net.call = wrapper end)
            if not ok then return false end
        end
        WS.Installed = true
        return true
    end

    task.spawn(function()
        while alive() do
            if WR.Mode then pcall(wrScan) end
            task.wait(1.5)
        end
        if WR.AddConn then pcall(function() WR.AddConn:Disconnect() end) WR.AddConn = nil end
        for btn, rec in pairs(WR.Hooked) do
            for _, c in ipairs(rec.mine) do pcall(function() c:Disconnect() end) end
            wrSetEnabled(rec, true)
        end
    end)

    -- ===== NOTIF GEMS: /gems (nyala/mati) =====
    -- Saat block mengeluarkan gems (drop gems muncul di world), muncul teks "+N gems" tepat di titik drop itu,
    -- di atas karakter lalu naik dan memudar. Jumlah dibaca dari perubahan angka gems di HUD game.
    local GN = { On = false, Last = nil, Ref = nil, Gui = nil, List = {}, Looping = false }

    local function gnFmt(n)
        local str = tostring(math.floor(n))
        local out = str:reverse():gsub("(%d%d%d)", "%1,"):reverse()
        return (out:gsub("^,", ""))
    end

    local function gnGui()
        if GN.Gui and GN.Gui.Parent then return GN.Gui end
        local ok, g = pcall(function()
            local sg = UI.newScreenGui("SlowBoxGemNotif")
            sg.DisplayOrder = 1000
            sg.Enabled = true
            return sg
        end)
        if ok and g then GN.Gui = g end
        return GN.Gui
    end

    -- Posisi layar tepat di atas kepala karakter: koordinat dunia (Refs.State) dipetakan lewat
    -- area kamera game (Refs.World.view), cara yang sama dengan konversi klik->tile (termasuk Zoom Out).
    -- Kalau tidak tersedia, pakai posisi PlayerView / tengah layar.
    local GN_XSHIFT = 1.0 -- makin besar = notif makin ke kiri (negatif = ke kanan), satuan tile
    local GN_YUP = 2.8 -- tinggi notif di atas kaki karakter, satuan tile (makin besar = makin ke atas)
    local function gnAnchor()
        local okA, cx, cy = pcall(function()
            local s = Auto.playerState()
            local w = Refs.World
            local vw = type(w) == "table" and rawget(w, "view")
            local gg = PlayerGui and PlayerGui:FindFirstChild("GameGui")
            local size = gg and gg:IsA("ScreenGui") and gg.AbsoluteSize
            if s and type(vw) == "table" and size and size.X > 0 and size.Y > 0
                and type(vw[1]) == "number" and type(vw[2]) == "number"
                and type(vw[3]) == "number" and type(vw[4]) == "number" and vw[3] > 0 and vw[4] > 0 then
                local vx, vy, vwid, vhgt = vw[1], vw[2], vw[3], vw[4]
                local sx = (s.x - vx) / vwid * size.X
                local sy = (s.y - GN_YUP - vy) / vhgt * size.Y -- sedikit di atas kepala
                if gg.IgnoreGuiInset == false then sy = sy + game:GetService("GuiService"):GetGuiInset().Y end
                -- Pusatkan: kalau sprite karakter (PlayerView) hanya bergeser sedikit dari titik hitungan,
                -- pakai pusat sprite itu supaya notif tepat di tengah. Selisih besar (kamera mentok di
                -- tepi world) diabaikan.
                local v = getView()
                if v and v.pv.AbsoluteSize.X > 0 then
                    local pc = v.pv.AbsolutePosition + v.pv.AbsoluteSize / 2
                    local sxBody = sx
                    if math.abs(pc.X - sxBody) <= v.ts * 0.75 then sx = pc.X end
                end
                sx = sx - (size.X / vwid) * GN_XSHIFT -- geser ke kiri (satuan tile)
                return sx, sy
            end
        end)
        if okA and cx then return cx, cy end
        local okV, v = pcall(getView)
        if okV and v then
            local c = v.pv.AbsolutePosition + v.pv.AbsoluteSize / 2
            return c.X, c.Y - v.ts * 1.1
        end
        local cam = workspace.CurrentCamera
        local vs = cam and cam.ViewportSize or Vector2.new(800, 600)
        return vs.X / 2, vs.Y / 2 - 60
    end

    -- Satu tumpukan gems = satu notif (jumlah total). Gems yang masuk dalam waktu sangat singkat
    -- (GN_MERGE detik) dianggap tumpukan yang sama. Tumpukan berikutnya = notif BARU, ditumpuk ke atas
    -- notif sebelumnya. Tiap notif tampil GN_HOLD detik sejak gems terakhirnya, lalu memudar di tempat.
    local GN_HOLD, GN_FADE, GN_MERGE, GN_MAX = 4, 0.6, 0.2, 5
    local function gnNew()
        local box = Instance.new("Frame")
        box.AnchorPoint = Vector2.new(0.5, 1)
        box.BackgroundColor3 = Color3.fromRGB(8, 26, 12)
        box.BackgroundTransparency = 0.15
        box.BorderSizePixel = 0
        box.Parent = GN.Gui
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 7)
        corner.Parent = box
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(70, 220, 100)
        stroke.Thickness = 1.5
        stroke.Parent = box
        local lbl = Instance.new("TextLabel")
        lbl.BackgroundTransparency = 1
        lbl.Size = UDim2.fromScale(1, 1)
        lbl.Font = Enum.Font.GothamBlack
        lbl.TextSize = 16
        lbl.TextColor3 = Color3.fromRGB(90, 255, 120)
        lbl.TextStrokeColor3 = Color3.new(0, 0, 0)
        lbl.Parent = box
        return { box = box, lbl = lbl, stroke = stroke, total = 0, lastAt = os.clock(), shown = nil }
    end

    local function gnKill(r) pcall(function() r.box:Destroy() end) end

    -- Posisi layar sebuah titik dunia (koordinat tile), memakai pemetaan kamera yang sama dengan gnAnchor.
    -- Mengembalikan sx, sy, dan apakah titik itu ada di dalam layar. nil kalau kamera belum siap.
    local function gnPosAt(wx, wy, up)
        local okA, sx, sy, inside = pcall(function()
            local w = Refs.World
            local vw = type(w) == "table" and rawget(w, "view")
            local gg = PlayerGui and PlayerGui:FindFirstChild("GameGui")
            local size = gg and gg:IsA("ScreenGui") and gg.AbsoluteSize
            if type(vw) ~= "table" or not size or size.X <= 0 or size.Y <= 0 then return nil end
            if type(vw[1]) ~= "number" or type(vw[2]) ~= "number" or type(vw[3]) ~= "number"
                or type(vw[4]) ~= "number" or vw[3] <= 0 or vw[4] <= 0 then return nil end
            local vx, vy, vwid, vhgt = vw[1], vw[2], vw[3], vw[4]
            local px = (wx - vx) / vwid * size.X
            local py = (wy - up - vy) / vhgt * size.Y
            if gg.IgnoreGuiInset == false then py = py + game:GetService("GuiService"):GetGuiInset().Y end
            local ins = px >= 0 and px <= size.X and py >= 0 and py <= size.Y
            px = math.clamp(px, 40, size.X - 40) -- di luar layar: tempel ke tepi supaya tetap kelihatan
            py = math.clamp(py, 40, size.Y - 40)
            return px, py, ins
        end)
        if okA and sx then return sx, sy, inside end
        return nil
    end

    -- Dua titik dianggap satu notif hanya kalau berada di tile yang sama
    local function gnSameTile(ax, ay, bx, by)
        return math.floor(ax) == math.floor(bx) and math.floor(ay) == math.floor(by)
    end

    -- Jarak (tile) dari karakter: notif hanya untuk gems di dalam kotak sekitar karakter ini.
    -- Bisa diubah dengan perintah /gemsrange <angka>.
    local GN_RANGE_DEFAULT = 8
    local function gnInRange(d)
        local rng = GN.Range or GN_RANGE_DEFAULT
        local ok, s = pcall(Auto.playerState)
        if not ok or type(s) ~= "table" or type(s.x) ~= "number" or type(s.y) ~= "number" then return true end
        return math.abs(d.x - s.x) <= rng and math.abs(d.y - s.y) <= rng
    end

    local GN_YUP_DROP = 0.6 -- tinggi notif di atas titik drop, satuan tile
    local GN_STACK = 26 -- jarak vertikal antar notif yang bertumpuk di satu titik (piksel)

    local function gnLoop()
        if GN.Looping then return end
        GN.Looping = true
        task.spawn(function()
            local okL, errL = pcall(function()
            while alive() and GN.On and #GN.List > 0 do
                local fx, fy = nil, nil -- cadangan: posisi karakter, dipakai kalau kamera drop belum siap
                local fb = 0 -- jumlah notif yang memakai cadangan (disebar supaya tidak menumpuk)
                local now = os.clock()
                for i = #GN.List, 1, -1 do
                    local r = GN.List[i]
                    if not r.pending and now - r.lastAt >= GN_HOLD + GN_FADE or not r.box.Parent then
                        gnKill(r)
                        table.remove(GN.List, i)
                    end
                end
                for _, r in ipairs(GN.List) do
                    if r.pending and now >= r.settleAt then -- semua tumpukan sudah muncul: tampilkan total
                        r.pending = false
                        r.lastAt = now
                    end
                    if r.shown ~= r.total then
                        r.shown = r.total
                        local text = "+" .. gnFmt(r.total) .. " gems"
                        r.lbl.Text = text
                        r.box.Size = UDim2.fromOffset(math.max(74, #text * 9 + 18), 22)
                    end
                    local sx, sy, inside = gnPosAt(r.wx, r.wy, GN_YUP_DROP)
                    if not sx then
                        if not fx then fx, fy = gnAnchor() end
                        fb = fb + 1
                        sx = (fx or r.sx or 0) + ((fb - 1) % 3 - 1) * 110
                        sy = (fy or r.sy or 0) - math.floor((fb - 1) / 3) * GN_STACK
                        inside = true
                    end
                    r.sx, r.sy, r.inside = sx, sy, inside
                end
                for i, r in ipairs(GN.List) do
                    -- notif di titik yang berdekatan ditumpuk; yang lebih baru tampil di bawah
                    local level = 0
                    for j = i + 1, #GN.List do
                        local o = GN.List[j]
                        if gnSameTile(o.wx, o.wy, r.wx, r.wy) then level += 1 end
                    end
                    local idle = now - r.lastAt
                    local fade = idle > GN_HOLD and (idle - GN_HOLD) / GN_FADE or 0
                    r.box.Position = UDim2.fromOffset(r.sx, r.sy - level * GN_STACK)
                    r.box.Visible = not r.pending
                    r.box.BackgroundTransparency = 0.15 + 0.85 * fade
                    r.stroke.Transparency = fade
                    r.lbl.TextTransparency = fade
                    r.lbl.TextStrokeTransparency = 0.5 + 0.5 * fade
                end
                RunService.RenderStepped:Wait() -- sinkron dengan gambar
            end
            end)
            if not okL then
                warn("[SlowBox] notif gems error: " .. tostring(errL))
                GN.Looping = false
                task.wait(0.5)
                if GN.On and #GN.List > 0 then gnLoop() end
                return
            end
            for _, r in ipairs(GN.List) do gnKill(r) end
            GN.List, GN.Looping = {}, false
        end)
    end

    -- Satu notif = satu tile yang mengeluarkan gems. Total notif adalah jumlah SEMUA tumpukan gems
    -- di tile itu (dihitung dari isi drop yang sebenarnya, bukan dari saat tumpukan pertama muncul).
    -- Total hanya naik selama notif hidup, jadi angka tidak turun saat gems diambil.
    local function gnNearAlive(wx, wy)
        for _, r in ipairs(GN.List or {}) do
            if gnSameTile(r.wx, r.wy, wx, wy) then return r end
        end
        return nil
    end

    -- Notif baru di (wx, wy). Totalnya diisi oleh gnScan.
    local function gnShowAt(wx, wy, n)
        if not gnGui() then return nil end
        GN.List = GN.List or {}
        local r = gnNew()
        r.total, r.lastAt, r.wx, r.wy = n or 0, os.clock(), wx, wy
        GN.List[#GN.List + 1] = r
        if #GN.List > GN_MAX then gnKill(table.remove(GN.List, 1)) end
        gnLoop()
        return r
    end

    -- Baca daftar drop di world:
    -- 1) drop gems yang baru muncul dan belum ada notif di dekatnya -> bikin notif baru di titik itu.
    -- 2) tiap notif hidup dicocokkan dengan semua tumpukan di tile yang sama; totalnya = jumlah tumpukan tertinggi yang pernah terlihat.
    -- Drop yang sudah ada saat notif dinyalakan / pindah world hanya dicatat, tidak dinotif.
    local gnScanNext = 0
    local gnRefreshNext = 0
    local function gnScan()
        GN.Seen = GN.Seen or {}
        local w = Refs.World
        if w ~= GN.World then
            GN.World, GN.Seen, GN.Baseline = w, {}, true
        end
        -- daftar drop disegarkan tiap 0.2 detik supaya drop baru (termasuk dari block kedua) selalu terbaca
        local nowR = os.clock()
        if nowR >= gnRefreshNext then
            gnRefreshNext = nowR + 0.2
            pcall(findDropRefs)
        end
        local list = Drops.list
        if type(list) ~= "table" then
            local now = os.clock()
            if now >= gnScanNext then -- daftar drop belum ketemu (Auto Collect mati): cari ulang tiap 2 detik
                gnScanNext = now + 2
                pcall(findDropRefs)
            end
            return
        end

        local gems = {}
        for _, d in ipairs(list) do
            if type(d) == "table" and d.id == 112 and type(d.n) == "number"
                and type(d.x) == "number" and type(d.y) == "number" then
                gems[#gems + 1] = d
            end
        end

        local seen = {}
        local now = os.clock()
        for _, d in ipairs(gems) do
            -- Drop bisa muncul dengan jumlah 0 dulu lalu terisi. Karena itu drop dinotif begitu jumlahnya > 0,
            -- dan dinotif lagi kalau tumpukannya bertambah tapi tidak ada notif hidup di tile itu.
            local prev = GN.Seen[d]
            local ann = prev and prev.ann or false
            local pn = prev and prev.n or 0
            local near = gnInRange(d)
            if GN.Baseline or not near then
                ann = true -- drop yang sudah ada saat notif dinyalakan / pindah world, atau di luar jarak: tidak dinotif
            end
            if not GN.Baseline and near and d.n > 0 and (not ann or d.n > pn) then
                if not gnNearAlive(d.x, d.y) then gnShowAt(d.x, d.y, d.n) end
                ann = true
            end
            seen[d] = { ann = ann, n = d.n }
        end
        GN.Seen = seen
        GN.Baseline = false

        for _, r in ipairs(GN.List or {}) do
            local sum = 0
            for _, d in ipairs(gems) do
                if gnInRange(d) and gnSameTile(d.x, d.y, r.wx, r.wy) then
                    sum = sum + d.n
                end
            end
            if sum > r.total then
                r.total = sum
                r.lastAt = now
            end
        end
    end

    local function cmdGems(text)
        local arg = tostring(text or ""):lower()
        if arg:find("off") or arg:find("mati") then GN.On = false
        elseif arg:find("on") or arg:find("nyala") then GN.On = true
        else GN.On = not GN.On end
        GN.Last, GN.Ref = nil, nil -- baseline dibaca ulang supaya tidak ada notif palsu
        GN.Seen, GN.Baseline = {}, true -- drop yang sudah ada di world tidak ikut dinotif
        say(GN.On and "Notif gems NYALA: jumlah gems yang muncul dari block tampil di titik drop-nya"
            or "Notif gems MATI")
    end

    local function cmdGemsRange(text)
        local n = tonumber(tostring(text or ""):match("%d+"))
        if n and n >= 1 then
            GN.Range = math.floor(n)
            say("Notif gems: jarak " .. GN.Range .. " tile dari karakter")
        else
            say("Notif gems: jarak sekarang " .. (GN.Range or GN_RANGE_DEFAULT) .. " tile. Contoh: /gemsrange 12")
        end
    end

    -- ===== CHAT GEMS: /cgems (nyala/mati) =====
    -- Tiap tumpukan gems yang diambil dikirim ke chat world sebagai satu pesan berisi jumlah total
    -- (angka saja, mis. "8"). Tumpukan berbeda = pesan berbeda. Pesan diberi jeda CG_GAP detik supaya tidak
    -- kena batas kecepatan chat.
    local CG = { On = false, Pile = nil, Queue = {}, LastSend = 0 }
    local CG_GAP = 1.5 -- jarak minimal antar pesan: tumpukan pertama langsung terkirim, tumpukan berikutnya menunggu sampai N detik sejak pesan sebelumnya
    local CG_MERGE = 0.15 -- tumpukan dianggap selesai setelah N detik tanpa gems baru (kecil = pesan pertama cepat)

    local function cgGain(n)
        local now = os.clock()
        local p = CG.Pile
        if p and now - p.lastAt < CG_MERGE then
            p.total += n -- masih tumpukan yang sama
            p.lastAt = now
        else
            if p then CG.Queue[#CG.Queue + 1] = p.total end
            CG.Pile = { total = n, lastAt = now }
        end
    end

    local function cgTick() -- tumpukan dianggap selesai kalau sudah GN_MERGE detik tanpa gems baru
        local p = CG.Pile
        if p and os.clock() - p.lastAt >= CG_MERGE then
            CG.Queue[#CG.Queue + 1] = p.total
            CG.Pile = nil
        end
    end

    local function cmdCGems(text)
        local arg = tostring(text or ""):lower()
        if arg:find("off") or arg:find("mati") then CG.On = false
        elseif arg:find("on") or arg:find("nyala") then CG.On = true
        else CG.On = not CG.On end
        GN.Last, GN.Ref = nil, nil
        CG.Pile, CG.Queue = nil, {}
        say(CG.On and "Chat gems NYALA: jumlah gems tiap tumpukan dikirim ke chat world (angka saja)"
            or "Chat gems MATI")
    end

    task.spawn(function() -- pengirim chat berurutan
        while alive() do
            local total = (CG.On and os.clock() - CG.LastSend >= CG_GAP) and table.remove(CG.Queue, 1) or nil
            if total then
                local ch = worldChannel()
                if ch then
                    pcall(ch.SendAsync, ch, gnFmt(total))
                end
                CG.LastSend = os.clock()
                task.wait(0.1)
            else
                task.wait(CG.On and 0.1 or 0.5)
            end
        end
    end)

    task.spawn(function()
        while alive() do
            if GN.On or CG.On then
                pcall(function()
                    local cur = Stats.gemsNow and Stats.gemsNow() or nil
                    if Refs.Gems ~= GN.Ref or cur == nil then
                        GN.Ref, GN.Last = Refs.Gems, cur -- ganti world / HUD baru: catat ulang
                        return
                    end
                    if GN.Last and cur > GN.Last and CG.On then
                        cgGain(cur - GN.Last)
                    end
                    GN.Last = cur
                end)
                if CG.On then pcall(cgTick) end
            end
            if GN.On then pcall(gnScan) end
            task.wait((GN.On or CG.On) and 0.1 or 0.5) -- GN/CG mati: cek jarang
        end
        if GN.Gui then pcall(function() GN.Gui:Destroy() end) end
    end)

    local SP, cmdSpin, cmdSpinRange, cmdReme
    do
    -- ===== /spin /reme: "[REAL]" dan "REME n" ditambahkan langsung ke TEKS hasil roulette (seperti "Dr." di /doctor) =====
    -- Semua teks game (chat, bubble di atas world, dll) lewat satu fungsi BitmapText.set(self, teks).
    -- Kalimat hasil roulette berbentuk:  [`2Nama`` spun the wheel and got `b`*9`*``!]
    -- (kode warna = ` + 1 karakter, `` = reset). Fungsi itu dibungkus: kalimat roulette ditulis ulang SEBELUM digambar:
    --     [REAL] [Nama spun the wheel and got 9!] REME 9
    -- Tidak ada overlay / geser glyph / Net / event. Hanya mengubah tampilan di layarmu sendiri.
    -- /spin = nyala/mati | /reme = REME nyala/mati | /spinrange <n> = jarak
    SP = { On = false, Reme = false, Range = nil, Fns = nil, Cls = nil, Busy = false, Ready = false }
    local SPG = (getgenv and getgenv()) or _G
    if type(SPG.SB_SPIN) ~= "table" then SPG.SB_SPIN = { hooked = {} } end
    if type(SPG.SB_SPIN.hooked) ~= "table" then SPG.SB_SPIN.hooked = {} end
    local SP_RANGE_DEFAULT = 8
    -- REME: 0, 19, 28 = 0; 29 = 1. Selain itu jumlah digit angkanya (15 -> 1+5 = 6; 38 -> 11 -> 1+1 = 2)
    local function spRemeOf(v)
        v = tonumber(v)
        if not v then return nil end
        v = math.abs(math.floor(v))
        if v == 0 or v == 19 or v == 28 then return 0 end
        if v == 29 then return 1 end
        while v > 9 do
            local sum = 0
            for d in tostring(v):gmatch("%d") do sum += tonumber(d) end
            v = sum
        end
        return v
    end
    -- Kode warna teks game (1 karakter). Dicari otomatis dari tabel COLORS game (warna terdekat dengan warna
    -- di bawah); kalau tabel tidak terbaca, dipakai kode cadangan di SP.Code.
    SP.Code = { real = "2", label = "3", zero = "2", odd = "9", even = "4" }
    local SP_WANT = {
        real = { 60, 255, 30 },   -- REAL hijau nyala
        label = { 150, 228, 255 }, -- tulisan REME biru muda
        zero = { 60, 255, 30 },   -- REME 0 hijau
        odd = { 235, 240, 130 },  -- REME ganjil kuning
        even = { 225, 50, 50 },   -- REME genap merah
    }
    local spRgb
    function spRgb(v)
        local t = typeof(v)
        if t == "Color3" then return v.R * 255, v.G * 255, v.B * 255 end
        if t == "number" then return math.floor(v / 65536) % 256, math.floor(v / 256) % 256, v % 256 end
        if t == "string" then
            local h = v:match("^#?(%x%x%x%x%x%x)$")
            if h then return tonumber(h:sub(1, 2), 16), tonumber(h:sub(3, 4), 16), tonumber(h:sub(5, 6), 16) end
            return nil
        end
        if t == "table" then
            local r, g, b = v.r or v.R or v[1], v.g or v.G or v[2], v.b or v.B or v[3]
            if type(r) == "number" and type(g) == "number" and type(b) == "number" then
                if r <= 1 and g <= 1 and b <= 1 then return r * 255, g * 255, b * 255 end
                return r, g, b
            end
            local c = v.color or v.Color or v.c
            if c ~= nil and c ~= v then return spRgb(c) end
        end
        return nil
    end
    local function spPickColors()
        local cols = SP.Cls and rawget(SP.Cls, "COLORS")
        if type(cols) ~= "table" then return end
        local cand = {}
        for k, v in pairs(cols) do
            if type(k) == "string" and #k == 1 and k ~= "*" and k ~= "`" then
                local okC, r, g, b = pcall(spRgb, v)
                if okC and r then cand[#cand + 1] = { k = k, r = r, g = g, b = b } end
            end
        end
        if #cand == 0 then return end
        for name, want in pairs(SP_WANT) do
            local best, bd = nil, 1e9
            for _, c in ipairs(cand) do
                local d = (c.r - want[1]) ^ 2 + (c.g - want[2]) ^ 2 + (c.b - want[3]) ^ 2
                if d < bd then best, bd = c.k, d end
            end
            if best and bd < 90 * 90 * 3 then SP.Code[name] = best end
        end
    end
    local function spRangeNow()
        if SP.Range == nil then return SP_RANGE_DEFAULT end
        return SP.Range
    end
    local function spRangeText()
        local r = spRangeNow()
        return r > 0 and (r .. " tile") or "tanpa batas"
    end
    local function spStrip(str) return (tostring(str or ""):gsub("`.", "")) end
    -- Jarak (tile) dari karakter: hanya pemutar di dalam kotak sekitar karakter ini yang diberi REAL. Pemutar yang tidak
    -- bisa dikenali / dicari posisinya tetap diberi REAL. 0 = tanpa batas. Diubah dengan /spinrange <angka>.
    local function spInRange(who)
        local rng = spRangeNow()
        if rng <= 0 then return true end
        local ok, res = pcall(function()
            local o = Refs.Others
            if not (o and type(rawget(o, "list")) == "function") then return true end
            local okL, l = pcall(o.list)
            if not (okL and type(l) == "table") then return true end
            -- format daftar pemain slowbox9: e[1] = userId, e[2] = nama, e.x / e.y = posisi
            local function core(s)
                s = spStrip(s):lower()
                s = s:gsub("^%s*%S-}", ""):gsub("^%s*dr%.%s*", ""):gsub("%s+of%s+legend%s*$", "")
                return (s:gsub("^%s+", ""):gsub("%s+$", ""))
            end
            local lw = core(who)
            local ent, uid
            for _, e in ipairs(l) do
                if type(e) == "table" then
                    local id = tonumber(e[1] or e.userId)
                    local nm = e[2] or e.name
                    if type(nm) ~= "string" and id then
                        local pl = game:GetService("Players"):GetPlayerByUserId(id)
                        nm = pl and pl.Name
                    end
                    if type(nm) == "string" and core(nm) == lw then ent, uid = e, id break end
                end
            end
            if not ent or uid == LocalPlayer.UserId then return true end -- diri sendiri / tidak dikenali
            local px, py = tonumber(ent.x), tonumber(ent.y)
            if not (px and py) and uid and type(rawget(o, "where")) == "function" then
                local okW, p1, p2 = pcall(o.where, uid)
                if okW then
                    if type(p1) == "table" then
                        px, py = tonumber(p1.x or p1[1]), tonumber(p1.y or p1[2])
                    else
                        px, py = tonumber(p1), tonumber(p2)
                    end
                end
            end
            local st = Auto.playerState()
            if not (px and py and st) then return true end
            return math.abs(px - st.x) <= rng and math.abs(py - st.y) <= rng
        end)
        if not ok then return true end
        return res ~= false
    end
    local function spRewrite(text)
        if not alive() then return nil end
        if not SP.On then return nil end
        local pre = "[`" .. SP.Code.real .. "REAL``] "
        local changed = false
        local out = text:gsub("%[([^\n]-) spun the wheel and got ([^\n]-)!%]", function(namePart, resPart)
            local num = tonumber(spStrip(resPart):match("%d+"))
            if not num or num == 65535 then return nil end -- 65535 = tanda mulai putar, bukan hasil
            -- baris yang sudah bertanda dilewati; baris baru di bubble yang sama tetap ditandai
            if namePart:find("REAL``] [", 1, true) then return nil end
            local tag = spInRange(spStrip(namePart))
            if not tag then return nil end
            local suffix = ""
            if SP.Reme then
                local r = spRemeOf(num)
                if r then
                    local dc = (r == 0 and SP.Code.zero) or ((r % 2 == 1) and SP.Code.odd or SP.Code.even)
                    suffix = " `" .. SP.Code.label .. "REME`` `" .. dc .. tostring(r) .. "``"
                end
            end
            changed = true
            return pre .. "[" .. namePart .. " spun the wheel and got " .. resPart .. "!]" .. suffix
        end)
        if not changed then return nil end
        return out
    end
    -- Cari fungsi BitmapText.set dan tabel kelas BitmapText (berisi COLORS) di memori game.
    local function spCollectByName()
        local fns, cls = {}, nil
        if type(getgc) ~= "function" then return fns, cls end
        local ok, objs = pcall(getgc, true)
        if not (ok and type(objs) == "table") then return fns, cls end
        for i, o in ipairs(objs) do
            if i % 4000 == 0 then task.wait() end
            local t = type(o)
            if t == "function" then
                local okN, nm = pcall(debug.info, o, "n")
                if okN and nm == "set" then
                    local okS, src = pcall(debug.info, o, "s")
                    if okS and type(src) == "string" and src:find("BitmapText", 1, true) then fns[#fns + 1] = o end
                end
            elseif t == "table" and not cls then
                if type(rawget(o, "COLORS")) == "table" and type(rawget(o, "new")) == "function"
                    and type(rawget(o, "_layout")) == "function" then cls = o end
            end
        end
        if cls and type(rawget(cls, "set")) == "function" then
            local dup = false
            for _, f in ipairs(fns) do if f == rawget(cls, "set") then dup = true end end
            if not dup then fns[#fns + 1] = rawget(cls, "set") end
        end
        return fns, cls
    end
    -- Cara utama (sama seperti yang dipakai /name): cari satu objek teks BitmapText di memori (tabel berisi frame, glyphs,
    -- text, contentWidth), lalu ambil fungsi set dari metatable-nya. Tidak bergantung pada nama fungsi, jadi tetap ketemu
    -- walau fungsi itu sudah pernah dibungkus hook.
    local function spIsObj(t)
        return type(t) == "table" and typeof(rawget(t, "frame")) == "Instance" and type(rawget(t, "glyphs")) == "table"
            and type(rawget(t, "text")) == "string" and rawget(t, "contentWidth") ~= nil
    end
    local function spSetOf(t)
        local f, cls
        pcall(function()
            local mt = (getrawmetatable and getrawmetatable(t)) or getmetatable(t)
            local idx = type(mt) == "table" and mt.__index or nil
            if type(idx) == "table" then
                cls = idx
                f = rawget(idx, "set")
            elseif type(idx) == "function" then
                f = idx(t, "set")
            end
        end)
        if type(f) ~= "function" then f = rawget(t, "set") end
        return (type(f) == "function") and f or nil, cls
    end
    local function spCollect()
        local obj
        if type(filtergc) == "function" then
            local ok, res = pcall(filtergc, "table", { Keys = { "frame", "glyphs", "contentWidth", "text" } }, false)
            if ok and type(res) == "table" then
                for _, t in pairs(res) do
                    if spIsObj(t) then obj = t break end
                end
            end
        end
        if not obj and type(getgc) == "function" then
            local ok, res = pcall(getgc, true)
            if ok and type(res) == "table" then
                local n = 0
                for _, t in pairs(res) do
                    n += 1
                    if n % 4000 == 0 then task.wait() end
                    if spIsObj(t) then obj = t break end
                end
            end
        end
        local fns, cls = {}, nil
        if obj then
            local f, c = spSetOf(obj)
            if f then fns[1] = f end
            cls = c
        end
        if #fns == 0 then return spCollectByName() end -- cadangan: cari fungsi bernama "set" milik modul BitmapText
        return fns, cls
    end
    -- Bungkus fungsi set (sekali per game; pemuatan ulang script hanya mengganti fungsi penulis ulang).
    local function spInstall()
        local st = SPG.SB_SPIN
        st.rewrite = spRewrite
        local n = 0
        for _, f in ipairs(SP.Fns) do
            if not st.hooked[f] then
                local orig
                local ok = pcall(function()
                    local w = function(self, text, ...)
                        if type(text) == "string" and text:find("spun the wheel and got", 1, true) then
                            local rw = SPG.SB_SPIN.rewrite
                            if rw then
                                local okR, new = pcall(rw, text)
                                if okR and type(new) == "string" then text = new end
                            end
                        end
                        return orig(self, text, ...)
                    end
                    orig = hookfunction(f, newcclosure and newcclosure(w) or w)
                end)
                if ok and orig then
                    st.hooked[f] = true
                    n += 1
                end
            end
        end
        return n
    end
    local function spEnsure()
        if SP.Ready then
            SPG.SB_SPIN.rewrite = spRewrite -- pastikan penulis ulang milik sesi ini yang aktif
            return true
        end
        while SP.Busy do task.wait(0.2) end -- pencarian lain sedang jalan: tunggu diam-diam
        if SP.Ready then return true end
        if type(hookfunction) ~= "function" then say("Spin REAL: executor tidak punya hookfunction", 6) return false end
        local st = SPG.SB_SPIN
        SP.Busy = true
        -- Fungsi yang SUDAH dibungkus (script dimuat ulang / hook sebelumnya) tidak bisa dikenali lagi lewat nama,
        -- tapi objeknya tersimpan sebagai kunci st.hooked. Pakai itu, jangan mencari ulang.
        local fns, cls = {}, st.cls
        for f in pairs(st.hooked) do fns[#fns + 1] = f end
        if #fns == 0 then
            local okC, f2, c2 = pcall(spCollect)
            if okC then fns, cls = f2, c2 end
        elseif not cls then
            local okC, _, c2 = pcall(spCollect) -- hanya untuk tabel warna
            if okC then cls = c2 end
        end
        SP.Busy = false
        if #fns == 0 then
            say("Spin REAL: fungsi teks game (BitmapText.set) tidak ketemu. Kalau terus begini: rejoin game lalu jalankan script sekali saja", 8)
            return false
        end
        SP.Fns, SP.Cls = fns, cls
        st.cls = cls or st.cls
        pcall(spPickColors)
        pcall(spInstall)
        local total = 0
        for _, f in ipairs(fns) do if st.hooked[f] then total += 1 end end
        if total == 0 then
            say("Spin REAL: gagal memasang hook pada teks game", 6)
            return false
        end
        SP.Ready = true
        st.rewrite = spRewrite
        return true
    end
    function cmdSpinRange(text)
        local str = tostring(text or ""):lower()
        local n = tonumber(str:match("%d+"))
        if n and n >= 1 then
            SP.Range = math.floor(n)
            say("Spin REAL: hanya hasil roulette dalam jarak " .. SP.Range .. " tile dari karakter yang diberi REAL", 4)
        elseif n == 0 or str:find("off") or str:find("mati") or str:find("semua") or str:find("all") then
            SP.Range = 0
            say("Spin REAL: jarak tanpa batas (semua hasil roulette asli diberi REAL)", 4)
        else
            say("Spin REAL: jarak sekarang " .. spRangeText() .. ". Contoh: /spinrange 12 (0 = tanpa batas)", 6)
        end
    end
    function cmdReme(_)
        SP.Reme = not (SP.Reme and SP.On) -- REME tersimpan tapi /spin mati: /reme menyalakan, bukan mematikan
        if SP.Reme then
            if not SP.On then cmdSpin("") end -- REME ikut tanda REAL: nyalakan /spin kalau belum
            if not SP.On then SP.Reme = false return end
            say("Reme Online", 4)
        else
            say("REME : MATI", 3)
        end
    end
    function cmdSpin(text)
        local arg = tostring(text or ""):lower()
        local rangeArg = arg:match("^%s*range%s*(.-)%s*$")
        if rangeArg then cmdSpinRange(rangeArg) return end
        if SP.On then
            SP.On = false
            say("Spin REAL: MATI", 3)
            return
        end
        if not spEnsure() then return end
        SP.On = true
        say("Spin Online", 4)
    end
    task.spawn(function()
        while alive() do task.wait(1) end
        SP.On = false
        if SPG.SB_SPIN and SPG.SB_SPIN.rewrite == spRewrite then SPG.SB_SPIN.rewrite = nil end
    end)
    end

    -- Perintah chat
    for _, old in ipairs(TextChatService:GetChildren()) do
        if old:IsA("TextChatCommand") and old.Name:sub(1, 8) == "SlowBox_" then old:Destroy() end
    end
    local cmds = {}
    local function addCmd(alias, fn)
        pcall(function()
            local c = Instance.new("TextChatCommand")
            c.Name = "SlowBox_" .. alias
            c.PrimaryAlias = "/" .. alias
            c.Parent = TextChatService
            c.Triggered:Connect(function(_, text)
                local rest = tostring(text or ""):gsub("^%s*/%a+%s*", "")
                task.spawn(fn, rest)
            end)
            cmds[#cmds + 1] = c
        end)
    end
    addCmd("balance", showBalance)
    addCmd("gems", cmdGems)
    addCmd("gemsrange", cmdGemsRange)
    addCmd("cgems", cmdCGems)
    addCmd("dd", cmdDD)
    addCmd("dropall", cmdDropAll)
    addCmd("wp", cmdWrench("wp"))
    addCmd("wk", cmdWrench("wk"))
    addCmd("wb", cmdWrench("wb"))
    addCmd("spin", cmdSpin)
    addCmd("spinrange", cmdSpinRange)
    addCmd("reme", cmdReme)
    addCmd("tax", HOST.cmdTax)
    addCmd("pos", HOST.cmdPos)
    addCmd("possave", function() HOST.cmdPos("save") end)
    addCmd("win", HOST.cmdWin)
    addCmd("pot", HOST.cmdPot)
    addCmd("ft", function(t)
        local FT = Session.FastTrash
        if FT then FT.cmd(t) else say("Fast Trash belum siap", 4) end
    end)

    -- ===== AUTO CONFIG perintah chat: /gems /gemsrange /cgems /spin /spinrange /reme /wp /wk /wb =====
    -- Nilai dicatat di tabel CMD (ikut disimpan Config) dan dipulihkan saat script dimuat.
    -- Spin & Wrench baru dipulihkan setelah masuk world; sebelum itu isi file TIDAK ditimpa.
    ;(function()
        local CMD = { Gems = false, GemsRange = 0, CGems = false, Spin = false, SpinRange = -1, Reme = false, Wrench = "" }
        Config.add("Perintah", CMD, { "Gems", "GemsRange", "CGems", "Spin", "SpinRange", "Reme", "Wrench" })
        if CMD.Wrench ~= "wp" and CMD.Wrench ~= "wk" and CMD.Wrench ~= "wb" then CMD.Wrench = "" end

        -- yang tidak butuh world: langsung dipasang
        if CMD.GemsRange >= 1 then GN.Range = math.floor(CMD.GemsRange) end
        if CMD.SpinRange >= 0 then SP.Range = math.floor(CMD.SpinRange) end
        if CMD.Reme then SP.Reme = true end
        if CMD.Gems then
            GN.On = true
            GN.Last, GN.Ref = nil, nil
            GN.Seen, GN.Baseline = {}, true
        end
        if CMD.CGems then
            CG.On = true
            GN.Last, GN.Ref = nil, nil
            CG.Pile, CG.Queue = nil, {}
        end

        local spReady, wrReady = false, false
        local function inW()
            local ok, r = pcall(inWorld)
            return ok and r == true
        end

        task.spawn(function() -- catat keadaan sekarang ke CMD (Config menyimpannya otomatis)
            while alive() do
                CMD.Gems = GN.On == true
                CMD.GemsRange = GN.Range or 0
                CMD.CGems = CG.On == true
                CMD.SpinRange = SP.Range or -1
                CMD.Reme = SP.Reme == true
                if SP.On then spReady = true end
                if spReady then CMD.Spin = SP.On == true end
                if wrReady then
                    CMD.Wrench = WR.Mode == "pull" and "wp" or WR.Mode == "kick" and "wk" or WR.Mode == "ban" and "wb" or ""
                end
                task.wait(1)
            end
        end)

        task.spawn(function() -- /spin: nyalakan lagi setelah masuk world
            if not CMD.Spin then spReady = true return end
            while alive() and not inW() do task.wait(1) end
            if not alive() then return end
            for _ = 1, 10 do
                task.wait(3)
                if not alive() then return end
                if not SP.On then pcall(cmdSpin, "") end
                if SP.On then spReady = true return end
            end
            -- gagal terus: spReady tetap false supaya setelan tersimpan tidak tertimpa "mati"
        end)

        task.spawn(function() -- /wp /wk /wb: nyalakan lagi setelah masuk world
            local wantWr = CMD.Wrench
            if wantWr == "" then wrReady = true return end
            local tries = 0
            while alive() and not wrReady do
                if WR.Mode then
                    wrReady = true -- sudah dinyalakan sendiri oleh pemain
                elseif tries < 5 and inW() then
                    tries += 1
                    pcall(cmdWrench(wantWr), "")
                    if WR.Mode then wrReady = true end
                end
                if not wrReady then task.wait(3) end
            end
        end)
    end)()

    -- Cegat pesan chat sebelum game memproses ("unknown command"): hook TextChannel:SendAsync.
    -- Pesan dari script sendiri lolos lewat checkcaller().
    -- Error di dalam perintah ditampilkan sebagai notifikasi (bukan diam-diam hilang di thread).
    local function guarded(fn)
        return function(...)
            local ok, e = pcall(fn, ...)
            if not ok then say("Error: " .. tostring(e), 8) end
        end
    end
    local handlers = { balance = guarded(showBalance), gems = guarded(cmdGems), gemsrange = guarded(cmdGemsRange), cgems = guarded(cmdCGems), dd = guarded(cmdDD), dropall = guarded(cmdDropAll),
        wp = guarded(cmdWrench("wp")), wk = guarded(cmdWrench("wk")), wb = guarded(cmdWrench("wb")),
        spin = guarded(cmdSpin), spinrange = guarded(cmdSpinRange), reme = guarded(cmdReme),
        tax = guarded(HOST.cmdTax), pos = guarded(HOST.cmdPos),
        possave = guarded(function() HOST.cmdPos("save") end),
        win = guarded(HOST.cmdWin), pot = guarded(HOST.cmdPot),
        ft = guarded(function(t)
            local FT = Session.FastTrash
            if FT then FT.cmd(t) else say("Fast Trash belum siap", 4) end
        end) }
    -- "/drop all" (pakai spasi) dianggap sama dengan "/dropall"; dipakai oleh semua jalur cegat chat.
    local function parseCommand(text)
        local name, rest = tostring(text or ""):match("^%s*/(%a+)%s*(.-)%s*$")
        if not name then return nil end
        name = name:lower()
        if name == "drop" then
            local sub, tail = rest:match("^(%a+)%s*(.-)$")
            if sub and sub:lower() == "all" then name, rest = "dropall", tail end
        end
        local fn = handlers[name]
        if not fn then return nil end
        return fn, rest
    end
    local seen = 0
    -- Arceus X: hook namecall & getconnections-nya tidak stabil, bisa mematikan handler chat bawaan game
    -- (chat tidak terkirim). Di sana hook invasif dilewati; perintah tetap jalan lewat jalur kotak chat di bawah.
    local isArceus = false
    pcall(function()
        local n = type(identifyexecutor) == "function" and identifyexecutor() or ""
        isArceus = tostring(n):lower():find("arceus", 1, true) ~= nil
    end)
    if isArceus then
        print("[SlowBox] Arceus X terdeteksi: hook chat invasif dilewati")
    elseif type(hookmetamethod) == "function" and type(getnamecallmethod) == "function" then
        local wrap = (type(newcclosure) == "function") and newcclosure or function(fn) return fn end
        local old
        local okHook = pcall(function()
            old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
                if alive() and getnamecallmethod() == "SendAsync"
                    and not (type(checkcaller) == "function" and checkcaller()) then
                    local msg = ...
                    if type(msg) == "string" then
                        if seen < 5 then seen += 1 print("[SlowBox] chat terdeteksi: " .. msg) end
                        local fn, rest = parseCommand(msg)
                        if fn then
                            task.spawn(fn, rest)
                            return nil
                        end
                    end
                end
                return old(self, ...)
            end))
        end)
        if not okHook then warn("[SlowBox] hook chat gagal; perintah tetap tersedia melalui TextChatCommand") end
    else
        warn("[SlowBox] executor tanpa hookmetamethod; perintah tetap tersedia melalui TextChatCommand")
    end

    -- Chat game ini custom (ChatGui.HUD.ConsoleClip.Bar.Field.Input), jadi SendAsync tidak dipakai.
    -- Cegat dari kotak inputnya: saat Enter ditekan, kalau teksnya perintah kita, jalankan lalu kosongkan teks
    -- supaya game tidak membalas "Unknown command".
    local function chatInput()
        local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        local n = pg
        for _, name in ipairs({ "ChatGui", "HUD", "ConsoleClip", "Bar", "Field", "Input" }) do
            n = n and n:FindFirstChild(name)
        end
        return n
    end
    local lastHandled = 0
    local function tryHandle(box)
        local fn, rest = parseCommand(box.Text)
        if not fn then return false end
        if os.clock() - lastHandled > 0.4 then
            lastHandled = os.clock()
            pcall(function() box.Text = "" end)
            task.spawn(fn, rest)
        end
        return true
    end
    local inputConns, boxConn, boxRef = {}, nil, nil
    inputConns[#inputConns + 1] = UserInputService.InputBegan:Connect(function(input)
        if not alive() then return end
        if input.KeyCode ~= Enum.KeyCode.Return and input.KeyCode ~= Enum.KeyCode.KeypadEnter then return end
        local box = chatInput()
        if box and box:IsFocused() then tryHandle(box) end
    end)
    task.spawn(function() -- sambungkan FocusLost ke kotak yang sekarang (GUI bisa dibuat ulang)
        while alive() do
            local box = chatInput()
            if box and box ~= boxRef then
                if boxConn then boxConn:Disconnect() end
                boxRef = box
                boxConn = box.FocusLost:Connect(function(enter)
                    if alive() and enter then tryHandle(box) end
                end)
                print("[SlowBox] kotak chat game terhubung: " .. box:GetFullName())
            end
            task.wait(2)
        end
        for _, c in ipairs(inputConns) do pcall(function() c:Disconnect() end) end
        if boxConn then pcall(function() boxConn:Disconnect() end) end
    end)
    task.spawn(function()
        while alive() do task.wait(1) end
        for _, c in ipairs(cmds) do pcall(function() c:Destroy() end) end
    end)

    -- Cegat kotak chat game (PlayerGui.ChatGui...Input): koneksi FocusLost milik game dibungkus,
    -- jadi /balance /dd /dropall diproses duluan dan tidak sampai ke "Unknown command".
    if G.__SlowBoxChatCleanup then pcall(G.__SlowBoxChatCleanup) end
    local chatHooked = {}
    local function restoreChat()
        for _, rec in pairs(chatHooked) do
            if not rec.restored then
                rec.restored = true
                pcall(function() rec.mine:Disconnect() end)
                for _, c in ipairs(rec.orig) do pcall(function() c:Enable() end) end
            end
        end
    end
    G.__SlowBoxChatCleanup = restoreChat

    local function parseCmd(text)
        return parseCommand(text)
    end
    local function findChatInput()
        local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        local gui = pg and pg:FindFirstChild("ChatGui")
        local inp = gui and gui:FindFirstChild("Input", true)
        return (inp and inp:IsA("TextBox")) and inp or nil
    end
    local function hookChatInput(inp)
        if type(getconnections) ~= "function" then return false end
        local okC, list = pcall(getconnections, inp.FocusLost)
        if not okC or type(list) ~= "table" then return false end
        local rec, calls = { orig = {} }, {}
        for _, c in ipairs(list) do
            local okF, f = pcall(function() return c.Function end)
            if okF and type(f) == "function" then
                pcall(function() c:Disable() end)
                rec.orig[#rec.orig + 1] = c
                calls[#calls + 1] = f
            end
        end
        if #calls == 0 then return false end
        rec.mine = inp.FocusLost:Connect(function(enter, who)
            local fn, rest = parseCmd(inp.Text)
            if enter and fn then
                inp.Text = ""
                task.spawn(fn, rest)
                return
            end
            for _, f in ipairs(calls) do task.spawn(pcall, f, enter, who) end
        end)
        chatHooked[inp] = rec
        return true
    end
    task.spawn(function()
        local warned = false
        while alive() do
            local inp = (not isArceus) and findChatInput() or nil
            if inp and not chatHooked[inp] then
                if hookChatInput(inp) then
                    print("[SlowBox] kotak chat game di-hook")
                elseif not warned then
                    warned = true
                    warn("[SlowBox] kotak chat ditemukan tapi koneksi FocusLost tidak bisa dibaca; perintah tetap tersedia melalui TextChatCommand")
                end
            end
            task.wait(2)
        end
        restoreChat()
    end)

    -- Daftar perintah di kategori PROXY (kotak emas + deskripsi)
    safe(function()
        UI.TabTop["Perintah Chat"] = "PROXY"
        local ctab = makeTab("Perintah Chat", "terminal", "fitur")
        local rows = {
            { "/balance", "Cek saldo BGL, DL, WL dan totalnya." },
            { "/gems", "Nyala/mati notif jumlah gems yang muncul dari block yang di break" },
            { "/gemsrange", "Jarak (tile) dari karakter untuk notif gems. Contoh: /gemsrange 12" },
            { "/cgems", "Nyala/mati chat otomatis jumlah gems" },
            { "/dd <nilai>", "Drop lock sesuai nilai." },
            { "/dd all", "Drop semua barang, termasuk lock." },
            { "/dd all lock", "Drop hanya lock." },
            { "/dd stop", "Hentikan drop yang sedang jalan." },
            { "/drop all", "Drop semua tanpa lock." },
            { "/ft", "Nyala/mati Fast Trash: ketuk 2x item yang sama di inventori = langsung dibuang (recycle). Tool & lock tidak ikut dibuang." },
            { "/wp", "Aktifkan Pull: klik pemain dengan Wrench." },
            { "/wk", "Aktifkan Kick: klik pemain dengan Wrench." },
            { "/wb", "Aktifkan Ban: klik pemain dengan Wrench." },
            { "/wp off", "Matikan mode Wrench cepat." },
            { "/spin", "Nyala/mati tanda [REAL] di teks hasil roulette (hanya tampilan di layarmu)." },
            { "/reme", "Nyala/mati REME di hasil roulette: jumlah digit angka sampai 1 digit. Contoh: keluar 15 -> REME 6." },
            { "/spinrange", "Jarak (tile) dari karakter agar hasil roulette diberi REAL (default 8, 0 = tanpa batas). Contoh: /spinrange 12 atau /spin range 12" },
            { "/tax <persen>", "Host: atur persen tax yang ditahan dari pot. Contoh: /tax 10" },
            { "/pos 1", "Host: tandai titik drop untuk /win 1 (berdiri di titiknya lalu ketik)." },
            { "/pos 2", "Host: tandai titik drop untuk /win 2." },
            { "/pos save", "Host: tandai Pos Save. Setelah /win, tax otomatis di-drop di titik ini (alias: /possave)." },
            { "/win 1", "Host: pemenang Pos 1. Otomatis Drop WL Di Pos 1" },
            { "/win 2", "Host: pemenang Pos 2. Otomatis Drop WL Di Pos 2" },
            { "/pot", "Host: lihat pot, tax, dan jumlah yang Di Drop. /pot reset untuk mengosongkan pot." },
        }
        for _, r in ipairs(rows) do
            safe(function() ctab:Command({ Cmd = r[1], Desc = r[2] }) end)
        end
    end)

    -- Tab Host: ringkasan pot/tax/pos + tombol (perintah chat tetap cara utama)
    safe(function()
        UI.TabTop["Host"] = "PROXY"
        local htab = makeTab("Host", "crown", "fitur")
        UI.HostStatus = htab:Paragraph({ Title = "Status Host", Desc = "-" })
        UI.HostTaxInput = htab:Input({
            Title = "Tax (%)",
            Desc = "Persen yang ditahan dari pot (sama dengan /tax <persen>)",
            Value = HOST.Tax and tostring(HOST.Tax) or "",
            Placeholder = "10",
            Callback = function(t) task.spawn(HOST.cmdTax, tostring(t or "")) end,
        })
        htab:Input({
            Title = "Jarak take (tile)",
            Desc = "Seberapa jauh /win mencari WL untuk di-take dari posisimu (1-40)",
            Value = tostring(HOST.Range or 8),
            Placeholder = "8",
            Callback = function(t)
                local v = tonumber(tostring(t or ""))
                if v then HOST.Range = math.clamp(math.floor(v), 1, 40) end
            end,
        })
        local function btn(title, desc, fn)
            htab:Button({
                Title = title,
                Desc = desc,
                Callback = function()
                    task.spawn(function()
                        local ok, e = pcall(fn)
                        if not ok then say("Error: " .. tostring(e), 8) end
                    end)
                end,
            })
        end
        btn("Set Pos 1", "Berdiri di titik drop 1, lalu tekan (/pos 1)", function() HOST.cmdPos("1") end)
        btn("Set Pos 2", "Berdiri di titik drop 2, lalu tekan (/pos 2)", function() HOST.cmdPos("2") end)
        btn("Set Pos Save", "Berdiri di titik simpan tax, lalu tekan (/pos save)", function() HOST.cmdPos("save") end)
        btn("Win 1", "Take semua WL di dekatmu, lalu drop di Pos 1 setelah tax (/win 1)", function() HOST.cmdWin("1") end)
        btn("Win 2", "Take semua WL di dekatmu, lalu drop di Pos 2 setelah tax (/win 2)", function() HOST.cmdWin("2") end)
        btn("Reset pot", "Kosongkan pot (/pot reset)", function() HOST.cmdPot("reset") end)
        HOST.refresh()
    end)
end)() end


local Bag = { Recycled = 0, Status = "-", InstantSkip = false,
    FastTrashOn = false, FastTrashAsk = false, FastTrashAmount = 200 }
do (function()
    local LOCK_IDS = { [242] = true, [1796] = true, [7188] = true }
    local function worldCall(...)
        local w = Refs.World
        local f = w and rawget(w, "call")
        if type(f) ~= "function" then return false end
        return pcall(f, ...)
    end

    local function trashable(id)
        local it = ItemDB[id]
        return it ~= nil and it.kind ~= "tool" and not LOCK_IDS[id]
    end

    function Bag.recycle(id, n)
        if not Refs.Inv or n <= 0 or not trashable(id) then return false end
        n = math.min(n, invCount(id))
        if n <= 0 then return false end
        pcall(function() Refs.Inv:remove(id, n) end)
        local ok = worldCall("Recycle", id, n)
        if ok then
            Bag.Recycled += n
            Bag.Status = ("Recycle %s x%d"):format(itemName(id), n)
        end
        return ok
    end

end)() end
Config.add("Tas", Bag, { "FastTrashOn", "FastTrashAmount" })

do (function()
    local lastInput = 0
    local function mark(i)
        local t = i.UserInputType
        if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then lastInput = os.clock() end
    end
    table.insert(Connections, UserInputService.InputBegan:Connect(mark))
    table.insert(Connections, UserInputService.InputEnded:Connect(mark))

    local busy, lastAt = false, 0

    local function keepItem(id)
        local nm = tostring(itemName(id) or ""):lower()
        return nm == "fist" or nm == "wrench"
    end

    -- Fast Trash: sama seperti tombol recycle di inventori game (hapus dari inventori + World "Recycle"),
    -- tanpa dialog konfirmasi. Tool & lock otomatis ditolak oleh Bag.recycle.
    local function doTrash(id, perTap, title)
        title = title or "Fast Trash"
        local before = invCount(id)
        local amount = math.min(math.floor(tonumber(perTap or Bag.FastTrashAmount) or 200), 200, before)
        if amount <= 0 then return end
        local name = itemName(id)
        if Bag.recycle(id, amount) then
            notify(title, ("Buang %s x%d"):format(tostring(name), amount), 2)
        else
            notify(title, ("%s tidak bisa dibuang (tool / lock)"):format(tostring(name)), 3)
        end
    end

    -- salah satu mode ketuk-inventori nyala (Instant Drop / Double Click Drop / Fast Trash)
    function Bag.tapOn() return Bag.FastTrashOn end

    -- dipanggil setiap ada pemilihan item di inventori (prev = item yang dipilih sebelumnya)
    local tapId, tapAt, wrapAt = nil, 0, 0
    local function onSelect(inv, prev)
        if not Bag.tapOn() or Bag.InstantSkip or busy or not alive() then return end
        if inv ~= Refs.Inv then return end
        if type(checkcaller) == "function" and checkcaller() then return end -- pilihan dari script sendiri
        local now = os.clock()
        if now - lastInput > 0.8 then return end -- bukan ketukan pemain (pilihan otomatis game)
        -- stack sebelumnya habis -> game pindah pilihan sendiri, bukan ketukan pemain
        if prev and prev ~= 0 and invCount(prev) <= 0 then return end
        local id
        pcall(function() id = tonumber(inv.selected) end)
        if not id or id <= 0 or invCount(id) <= 0 or keepItem(id) then return end
        local prevId, gap = tapId, now - tapAt
        tapId, tapAt = id, now
        if prevId ~= id or gap > 0.8 then return end
        tapId = nil
        local perTap, title = Bag.FastTrashAmount, "Fast Trash"
        lastAt, busy = now, true
        task.spawn(function()
            local ok, e = pcall(doTrash, id, perTap, title)
            if not ok then warn("[SlowBox] " .. title .. " error: " .. tostring(e)) end
            busy = false
        end)
    end

    -- bungkus fungsi select milik inventori game (kelas + instance), bisa dikembalikan lagi
    local patched = {}
    local function patchTable(t)
        if type(t) ~= "table" or patched[t] then return end
        local orig = rawget(t, "select")
        if type(orig) ~= "function" then return end
        local function wrapper(self, ...)
            local prev
            pcall(function() prev = tonumber(self.selected) end)
            local rets = table.pack(orig(self, ...))
            if Bag.tapOn() then wrapAt = os.clock() pcall(onSelect, self, prev) end
            return table.unpack(rets, 1, rets.n)
        end
        pcall(rawset, t, "select", wrapper)
        if rawget(t, "select") == wrapper then patched[t] = { orig = orig, wrapper = wrapper } end
    end

    local function apply()
        patchTable(InventoryModule)
        local inv = Refs.Inv
        if inv then
            patchTable(inv)
            local okm, mt = pcall(getmetatable, inv)
            if okm and type(mt) == "table" then patchTable(rawget(mt, "__index")) end
        end
    end

    local function restore()
        for t, p in pairs(patched) do
            if rawget(t, "select") == p.wrapper then pcall(rawset, t, "select", p.orig) end
            patched[t] = nil
        end
    end

    -- cadangan: kalau game menyimpan referensi select sendiri, perubahan Inv.selected tetap terbaca
    local lastSel, primed = nil, false
    table.insert(Connections, RunService.Heartbeat:Connect(function()
        if not Bag.tapOn() then primed = false return end
        local inv = Refs.Inv
        if not inv then return end
        local cur
        pcall(function() cur = tonumber(inv.selected) end)
        if not primed then lastSel, primed = cur, true return end
        if cur ~= lastSel then
            local prev = lastSel
            lastSel = cur
            if os.clock() - wrapAt > 0.15 then pcall(onSelect, inv, prev) end -- sudah dihitung lewat select
        end
    end))

    -- Refs.Inv berganti setelah pindah world: pasang ulang selama fitur nyala
    task.spawn(function()
        while alive() do
            if Bag.tapOn() then pcall(apply) else pcall(restore) end
            task.wait(1.5)
        end
    end)

    Session.FastTrashHook = { apply = apply, restore = restore }

    -- Fast Trash berdiri sendiri: kalau dinyalakan, Instant Drop & Double Click Drop dimatikan (dan sebaliknya),
    -- supaya satu ketukan tidak dobel fungsi. fromUI = dipanggil dari toggle di tab Tas (toggle tidak perlu di-Set lagi).
    local function setFastTrash(on, fromUI, confirmed)
        on = on == true
        -- Menyalakan Fast Trash (buang tidak bisa dibatalkan) wajib lewat konfirmasi, supaya tidak
        -- aktif karena salah klik. Toggle dikembalikan ke mati dulu (tanpa memicu callback); baru
        -- nyala sungguhan kalau pemain menekan "Ya, aktifkan".
        if on and not Bag.FastTrashOn and not confirmed then
            if UI.FastTrashToggle then pcall(function() UI.FastTrashToggle:Set(false, false) end) end
            if Bag.FastTrashAsk then return end
            Bag.FastTrashAsk = true
            local okPop = pcall(function()
                WindUI:Popup({
                    Title = "Aktifkan Fast Trash?",
                    Content = "Ketuk 2x item yang sama di inventori = item langsung DIBUANG (recycle) dan tidak bisa dikembalikan. Tool & lock tidak ikut dibuang.\n\nYakin mau mengaktifkan?",
                    Buttons = {
                        { Title = "Batal", Variant = "Secondary", Callback = function() Bag.FastTrashAsk = false end },
                        { Title = "Ya, aktifkan", Variant = "Primary", Callback = function()
                            Bag.FastTrashAsk = false
                            setFastTrash(true, false, true)
                        end },
                    },
                })
            end)
            if not okPop then
                Bag.FastTrashAsk = false
                notify("Fast Trash", "Konfirmasi gagal tampil, Fast Trash tidak dinyalakan", 4)
            end
            return
        end
        if on == Bag.FastTrashOn then return end
        Bag.FastTrashOn = on
        tapId = nil
        pcall(Bag.tapOn() and apply or restore)
        if not fromUI and UI.FastTrashToggle then pcall(function() UI.FastTrashToggle:Set(on) end) end
        notify("Fast Trash", on and "Nyala: ketuk 2x item di inventori = langsung dibuang (recycle)" or "Mati", 3)
    end
    Session.FastTrash = {
        set = setFastTrash,
        isOn = function() return Bag.FastTrashOn end,
        -- perintah chat /ft : nyala/mati saja (tanpa argumen)
        cmd = function()
            setFastTrash(not Bag.FastTrashOn, false)
        end,
    }
end)() end


-- ===== KONTROL FAST TRASH (PROXY) =====
do (function()
    local bFt = box(UI.Tabs["Perintah Chat"], "Fast Trash (ketuk 2x item di inventori = buang)", false)

    safe(function()
        UI.FastTrashToggle = bFt:Toggle({
            Title = "Fast Trash",
            Desc = "Nyala: ketuk item yang sama 2x cepat di inventori = langsung dibuang (recycle), tanpa konfirmasi per item. Saat dinyalakan akan diminta konfirmasi dulu. Tool & lock tidak ikut dibuang. Perintah chat: /ft. Matikan lagi kalau sudah selesai",
            Value = Bag.FastTrashOn,
            Callback = function(on)
                local FT = Session.FastTrash
                if FT then pcall(FT.set, on == true, true) else Bag.FastTrashOn = on == true end
            end,
        })
    end)

    addNumber(bFt, {
        Title = "Jumlah per double click",
        Desc = "200 = buang semua isi slot (maks 200 per buang)",
        Min = 1, Max = 200, Step = 1, Default = Bag.FastTrashAmount,
        Callback = function(v) Bag.FastTrashAmount = math.floor(v) end,
    })

end)() end


-- VISUAL CLOTHES (kategori PROXY): pasang clothes limited / rare hanya sebagai tampilan
---------------------------------------------------------------------
-- Cara kerja:
--   1. Scan ItemDB: item yang punya slot pakaian (hat / face / shirt / pants / shoes / back / hand ...) = clothes.
--   2. Limited = ada flag limited / event / exclusive / stock, atau rarity bertuliskan limited / event.
--      Rare = rarity bertuliskan rare / epic / legend / mythic ..., atau angka rarity >= batas
--      (batas otomatis = 25% rarity tertinggi; bisa diatur manual).
--   3. Pasang: cari tabel tampilan karakter di data game (tabel yang punya >= 2 key slot), lalu isi slot-nya
--      dengan ID pilihan. Hanya data lokal di client yang diubah, tidak ada paket yang dikirim ke server.
do (function() -- fungsi sendiri: variabel di dalam tidak ikut batas 200 local
    local VC = { On = false, IncludeSaved = false, Filter = "Semua clothes", Items = {}, Search = "", Threshold = 0, Msg = "Belum dipasang", Shown = 0 }
    -- "On" dan "Items" sengaja TIDAK disimpan: visual clothes hanya berlaku di sesi ini, jadi setelah relog / execute ulang
    -- tidak ada clothes yang terpasang sendiri (dulu tersimpan di config lalu terpasang otomatis tanpa ditekan apa pun)
    Config.add("VisualClothes", VC, { "Filter", "Threshold" })
    Session.VisualClothes = VC

    local SLOT_ALIASES = {
        hat = "hat", helmet = "hat", head = "hat", cap = "hat",
        hair = "hair",
        face = "face", mask = "face", glasses = "face", eyes = "face",
        neck = "neck", necklace = "neck",
        shirt = "shirt", top = "shirt", torso = "shirt", body = "shirt",
        pants = "pants", legs = "pants", bottom = "pants",
        shoes = "shoes", feet = "shoes", boots = "shoes",
        back = "back", wings = "back", cape = "back",
        hand = "hand", hands = "hand", held = "hand",
        aura = "aura", ances = "ances", skin = "skin", chest = "chest",
    }
    local GENERIC = {
        cloth = true, clothes = true, clothing = true, outfit = true, wear = true, wearable = true,
        equip = true, equipment = true, equippable = true, accessory = true, cosmetic = true,
    }
    local SLOT_FIELDS = {
        "slot", "part", "equipSlot", "wearSlot", "clothSlot", "clothType", "wearAt", "bodyPart", "equipType",
        "category", "type", "kind", "wear", "equip", "clothes", "cloth", "clothing", "wearable",
    }
    local FLAG_FIELDS = { "cloth", "clothes", "clothing", "wear", "wearable", "equippable", "isClothing", "isCloth" }
    local RARITY_FIELDS = { "rarity", "rare", "tier", "grade", "quality", "class" }
    local LIMITED_FIELDS = { "limited", "event", "seasonal", "exclusive", "special", "promo", "stock", "supply", "maxSupply", "edition", "serial", "untradeable" }
    local RARE_WORDS = { "rare", "epic", "legend", "mythic", "unique", "ultra", "secret", "divine", "exotic", "super" }
    local DESC_WORDS = { "limited", "exclusive", "seasonal", "anniversary", "event item", "no longer", "only available" }
    local LIMITED_WORDS = { "limited", "event", "exclusive", "seasonal", "special", "anniversary", "promo", "collab" }

    local DB = { List = {}, ById = {}, Cloth = 0, Limited = 0, Rare = 0, Thr = "-", Samples = {}, Dist = "-" }
    local visible = {}            -- label dropdown -> id (yang sedang tampil)
    local statusEl, ddEl          -- elemen UI
    local Targets, TargetsAt = nil, 0
    local Orig = setmetatable({}, { __mode = "k" }) -- [tabel][key] = { v = nilai asli, ref = tabel isi bila slot berbentuk { id = ... } }
    local InvAdded = {}           -- salinan clothes yang kita taruh di inventory: { slots, index, entry, orig, id }

    -- Tabel kandidat dianggap milik karakter kita kalau minimal 2 slotnya berisi ID yang sama dengan
    -- savedInv.worn (clothes asli yang sedang dipakai), atau tabel itu sudah pernah kita tulis.
    local function sigOf(t) -- tanda tangan isi slot: "hat12|shirt7|..."
        local parts = {}
        for k, v in pairs(t) do
            if type(k) == "string" and type(v) == "number" and SLOT_ALIASES[k:lower()] then parts[#parts + 1] = k:lower() .. v end
        end
        table.sort(parts)
        return table.concat(parts, "|")
    end
    local function sameOwner(t, worn)
        if Orig[t] then return true end
        -- tanpa data clothes asli kita, tabel pemain lain tidak bisa dibedakan: jangan tebak
        if type(worn) ~= "table" then return false end
        if VC.FSig and VC.FSig[sigOf(t)] then return false end -- isinya sama persis dengan pemain lain
        local origW = Orig[worn] -- ID asli sebelum kita timpa; tabel baru bikinan game masih berisi ID asli
        local match, total = 0, 0
        for k, v in pairs(worn) do
            if type(k) == "string" and type(v) == "number" then
                total += 1
                local o = origW and origW[k] and origW[k].v
                local tv = rawget(t, k)
                if tv == v or (o ~= nil and tv == o) then match += 1 end
            end
        end
        return total >= 1 and match >= math.min(total, math.max(2, total - 1))
    end

    -- Tabel milik pemain LAIN: jangan dibaca / ditulis, kalau tidak mereka ikut tampil memakai clothes pilihan kita
    local Foreign = setmetatable({}, { __mode = "k" })
    local FOREIGN_ID_KEYS = { userid = true, uid = true, ownerid = true, playerid = true, owner = true, player = true }
    local FOREIGN_NAME_KEYS = { username = true, displayname = true, playername = true }
    local function isForeignRaw(t)
        if Foreign[t] then return true end
        local c = 0
        for k, v in pairs(t) do
            c += 1
            if c > 60 then break end
            local ks = type(k) == "string" and k:lower() or nil
            if typeof(v) == "Instance" then
                local okP, isP = pcall(function() return v:IsA("Player") end)
                if okP and isP and v ~= LocalPlayer then return true end
                local okM, owner = pcall(function() return game:GetService("Players"):GetPlayerFromCharacter(v) end)
                if okM and owner and owner ~= LocalPlayer then return true end
            elseif ks and type(v) == "number" and FOREIGN_ID_KEYS[ks] and v > 1000 and v ~= LocalPlayer.UserId then
                return true
            elseif ks and type(v) == "string" and FOREIGN_NAME_KEYS[ks] and v ~= "" and v ~= LocalPlayer.Name and v ~= LocalPlayer.DisplayName then
                return true
            end
        end
        return false
    end
    -- hasil "bukan milik pemain lain" disimpan 5 detik supaya tidak dihitung ulang terus (ini penyebab lag)
    local Clean = setmetatable({}, { __mode = "k" })
    local function isForeign(t)
        if Foreign[t] then return true end
        local at = Clean[t]
        if at and os.clock() - at < 5 then return false end
        if isForeignRaw(t) then
            Foreign[t] = true
            return true
        end
        Clean[t] = os.clock()
        return false
    end

    ---------------------------------------------------------------
    -- Pembaca data item
    ---------------------------------------------------------------
    local function lowerStr(v)
        return type(v) == "string" and v:lower() or nil
    end

    local function textHas(v, words)
        local s = lowerStr(v)
        if not s then return false end
        for _, w in ipairs(words) do
            if s:find(w, 1, true) then return true end
        end
        return false
    end

    local function short(v)
        local t = type(v)
        if t == "string" then return ('"%s"'):format(v:sub(1, 24)) end
        if t == "number" or t == "boolean" then return tostring(v) end
        if t == "table" then
            local c = 0
            for _ in pairs(v) do
                c += 1
                if c > 99 then break end
            end
            return "table(" .. (c > 99 and "99+" or tostring(c)) .. ")"
        end
        return t
    end

    local function fieldsOf(t, max)
        local names, c = {}, 0
        for k, v in pairs(t) do
            c += 1
            if c > 60 then break end
            names[#names + 1] = tostring(k) .. "=" .. short(v)
        end
        table.sort(names)
        if #names > max then
            local cut = {}
            for i = 1, max do cut[i] = names[i] end
            names = cut
        end
        return table.concat(names, ", ")
    end

    -- Item ini clothes? Slot-nya apa?
    local function readItem(it)
        local slot, cloth
        for _, f in ipairs(SLOT_FIELDS) do
            local v = it[f]
            local s = lowerStr(v)
            if s then
                if SLOT_ALIASES[s] then
                    slot = slot or SLOT_ALIASES[s]
                    cloth = true
                elseif GENERIC[s] then
                    cloth = true
                end
            elseif type(v) == "table" then -- contoh: wear = { slot = "hat" }
                for _, g in ipairs({ "slot", "part", "type" }) do
                    local s2 = lowerStr(v[g])
                    if s2 and SLOT_ALIASES[s2] then
                        slot = slot or SLOT_ALIASES[s2]
                        cloth = true
                    end
                end
            end
        end
        if not cloth then
            for _, f in ipairs(FLAG_FIELDS) do
                if it[f] == true then cloth = true break end
            end
        end
        return cloth, slot
    end

    local function rarityValue(it)
        for _, f in ipairs(RARITY_FIELDS) do
            local v = it[f]
            if v ~= nil and v ~= false then return v end
        end
        return nil
    end

    local function isLimited(it)
        for _, f in ipairs(LIMITED_FIELDS) do
            local v = it[f]
            if v == true or (type(v) == "number" and v > 0) or textHas(v, LIMITED_WORDS) then return true end
        end
        if textHas(rarityValue(it), LIMITED_WORDS) or textHas(it.desc, DESC_WORDS) then return true end
        return textHas(it.name, { "limited" })
    end

    local function classify(id, it)
        if type(it.name) ~= "string" or it.name == "" then return nil end
        local cloth, slot = readItem(it)
        if not cloth then return nil end
        local rv = rarityValue(it)
        return {
            id = id, name = it.name, slot = slot, limited = isLimited(it), rv = rv,
            rareText = (rv == true) or textHas(rv, RARE_WORDS), sample = fieldsOf(it, 26),
        }
    end

    local function infoOf(id)
        local e = DB.ById[id]
        if e then return e end
        local src = Session.ItemDBSource
        local it = type(src) == "table" and src[id] or nil
        if type(it) ~= "table" then return nil end
        local ok, cloth, slot = pcall(readItem, it)
        if ok and cloth then return { id = id, name = tostring(it.name or id), slot = slot } end
        return nil
    end

    ---------------------------------------------------------------
    -- Scan ItemDB
    ---------------------------------------------------------------
    local function scan()
        local src = Session.ItemDBSource
        if type(src) ~= "table" then
            VC.Msg = "ItemDB belum terbaca. Tekan 'Hubungkan ke game' dulu, lalu Scan lagi."
            return
        end
        local list, byId, nums, samples, n = {}, {}, {}, {}, 0
        local unranked = 0
        for id, it in pairs(src) do
            n += 1
            if n % 300 == 0 then task.wait() end
            if type(id) == "number" and type(it) == "table" then
                local ok, rec = pcall(classify, id, it)
                if ok and rec then
                    list[#list + 1] = rec
                    byId[id] = rec
                    if type(rec.rv) == "number" then
                        if rec.rv < 999 then nums[#nums + 1] = rec.rv else unranked += 1 end
                    end
                    if #samples < 4 then samples[#samples + 1] = rec.sample end
                end
            end
        end
        local thr, strict = math.huge, true
        local dist = "-"
        if #nums > 0 then
            table.sort(nums)
            local function q(p) return nums[math.max(1, math.ceil(#nums * p))] end
            local freq, arr = {}, {}
            for _, v in ipairs(nums) do freq[v] = (freq[v] or 0) + 1 end
            for v, c in pairs(freq) do arr[#arr + 1] = { v, c } end
            table.sort(arr, function(a, b) return a[2] > b[2] end)
            local common = {}
            for i = 1, math.min(6, #arr) do common[i] = arr[i][1] .. "x" .. arr[i][2] end
            dist = ("min %s p50 %s p75 %s p90 %s max %s | tersering: %s"):format(
                tostring(nums[1]), tostring(q(0.5)), tostring(q(0.75)), tostring(q(0.9)), tostring(nums[#nums]), table.concat(common, " "))
            if nums[#nums] > nums[1] then thr = q(0.75) end
        end
        dist = dist .. " | tanpa rarity (999): " .. unranked
        if (tonumber(VC.Threshold) or 0) > 0 then thr, strict = tonumber(VC.Threshold), false end
        local limited, rare = 0, 0
        for _, rec in ipairs(list) do
            local numRare = type(rec.rv) == "number" and rec.rv < 999 and ((strict and rec.rv > thr) or (not strict and rec.rv >= thr))
            rec.rare = rec.rareText or numRare
            if rec.limited then limited += 1 end
            if rec.rare then rare += 1 end
        end
        table.sort(list, function(a, b)
            local x, y = a.name:lower(), b.name:lower()
            if x == y then return a.id < b.id end
            return x < y
        end)
        DB = { List = list, ById = byId, Cloth = #list, Limited = limited, Rare = rare, Thr = (strict and "> " or ">= ") .. tostring(thr), Samples = samples, Dist = dist }
        if #list == 0 then
            VC.Msg = "Tidak ada item clothes terdeteksi di ItemDB."
        else
            VC.Msg = "Scan selesai"
        end
    end

    ---------------------------------------------------------------
    -- Daftar pilihan (dropdown)
    ---------------------------------------------------------------
    local function pass(e)
        local f = VC.Filter
        if f == "Semua clothes" then return true end
        if f == "Limited" then return e.limited == true end
        if f == "Rare" then return e.rare == true end
        return e.limited == true or e.rare == true
    end

    local function labelOf(e)
        local tag = (e.limited and e.rare) and " (L,R)" or e.limited and " (L)" or e.rare and " (R)" or ""
        return ("%s [%d] (%s)%s"):format(e.name, e.id, tostring(e.slot or "?"), tag)
    end

    local function updateStatus(shown)
        if shown then VC.Shown = shown end
        if not statusEl then return end
        pcall(function()
            local worn = {}
            for _, id in ipairs(VC.Items) do
                local e = infoOf(id)
                worn[#worn + 1] = e and ((e.slot or "?") .. " = " .. e.name) or tostring(id)
            end
            statusEl:SetDesc(("(Daftar: %d tampil dari %d clothes)"):format(VC.Shown or 0, DB.Cloth))
        end)
    end

    local function refreshList()
        local q = (VC.Search or ""):lower()
        local labels, picked, sel, vis, total = {}, {}, {}, {}, 0
        if VC.Sel then sel[VC.Sel] = true end
        for _, e in ipairs(DB.List) do
            if pass(e) and (q == "" or e.name:lower():find(q, 1, true)) then
                total += 1
                if #labels < 300 then
                    local l = labelOf(e)
                    labels[#labels + 1] = l
                    vis[l] = e.id
                    if sel[e.id] then picked[#picked + 1] = l end
                end
            end
        end
        visible = vis
        if ddEl then
            pcall(function()
                ddEl:Refresh(labels)
                if picked[1] and not pcall(ddEl.Select, ddEl, picked[1]) then pcall(ddEl.Select, ddEl, picked) end
            end)
        end
        if total > #labels then
            VC.Msg = ("Menampilkan %d dari %d. Pakai kotak Cari supaya lebih sempit."):format(#labels, total)
        end
        updateStatus(#labels)
    end

    local scanning = false
    local function runScan()
        if scanning then return end
        scanning = true
        task.spawn(function()
            local ok, err = pcall(scan)
            scanning = false
            if not ok then VC.Msg = "Scan gagal: " .. tostring(err) end
            refreshList()
        end)
    end

    ---------------------------------------------------------------
    -- Cari tabel tampilan karakter di data game
    ---------------------------------------------------------------
    local GCFound, GCAt = {}, -math.huge
    -- Tabel tampilan = tabel dengan key slot (hat, shirt, feet ...). Tanda paling kuat: nilai key itu
    -- adalah ID clothes yang slotnya cocok (karakter sedang memakai clothes). Konstanta game tidak ikut.
    local function inspect(t, path, minSig)
        local n, sig, c, keys = 0, 0, 0, {}
        for k, v in pairs(t) do
            c += 1
            if c > 150 then break end
            if type(k) == "string" then
                local canon = SLOT_ALIASES[k:lower()]
                if canon and (type(v) == "number" or type(v) == "table" or v == false) then
                    n += 1
                    keys[#keys + 1] = k
                    if type(v) == "number" then
                        local e = DB.ById[v]
                        if e and e.slot == canon then sig += 1 end
                    end
                end
            end
        end
        if sig >= minSig and (sig >= 1 or n >= 2) then
            return { t = t, path = path, n = n, sig = sig, keys = keys }
        end
        return nil
    end

    local function markForeign()
        if os.clock() - (VC.ForeignAt or 0) < 3 then return end
        VC.ForeignAt = os.clock()
        local okK = {}
        pcall(function()
            for _, pl in ipairs(game:GetService("Players"):GetPlayers()) do
                if pl ~= LocalPlayer then
                    okK[pl.Name:lower()] = true
                    okK[pl.DisplayName:lower()] = true
                    okK[tostring(pl.UserId)] = true
                end
            end
        end)
        VC.OtherKeys = okK
        VC.FSig = VC.FSig or {}
        local o = Refs.Others
        if not (o and type(rawget(o, "list")) == "function") then return end
        local ok, list = pcall(o.list)
        if not ok or type(list) ~= "table" then return end
        local mine = {}
        local function collect(t, set, depth)
            if type(t) ~= "table" or set[t] or depth > 4 then return end
            set[t] = true
            local c = 0
            for k, v in pairs(t) do
                c += 1
                if c > 80 then break end
                if type(v) == "table" then collect(v, set, depth + 1) end
            end
        end
        for _, e in ipairs(list) do
            if type(e) == "table" and tonumber(e[1] or e.userId) == LocalPlayer.UserId then collect(e, mine, 0) end
        end
        for _, e in ipairs(list) do
            if type(e) == "table" and tonumber(e[1] or e.userId) ~= LocalPlayer.UserId then
                local theirs = {}
                collect(e, theirs, 0)
                for t in pairs(theirs) do
                    if not mine[t] then
                        Foreign[t] = true
                        local sg = sigOf(t)
                        if sg ~= "" then VC.FSig[sg] = true end
                    end
                end
            end
        end
    end

    local function findTargets(deep)
        local found, seen, count = {}, {}, 0
        pcall(markForeign)
        local function walk(t, path, depth)
            if type(t) ~= "table" or seen[t] or Foreign[t] or depth > 3 or count > 600 then return end
            seen[t] = true
            count += 1
            local okI, r = pcall(inspect, t, path, 0)
            if okI and r and not isForeign(t) then found[#found + 1] = r end
            local c = 0
            for k, v in pairs(t) do
                c += 1
                if c > 80 then break end
                -- key huruf besar semua (KEYS, SKINS, CALLS ...) = konstanta game, jangan disentuh
                if type(v) == "table" and type(k) == "string" and not (#k > 1 and k == k:upper()) and not (VC.OtherKeys and VC.OtherKeys[k:lower()]) then
                    walk(v, path .. "." .. k, depth + 1)
                end
            end
        end
        local o = Refs.Others
        if o and type(rawget(o, "list")) == "function" then
            local ok, list = pcall(o.list)
            if ok and type(list) == "table" then
                for _, e in ipairs(list) do
                    if type(e) == "table" and tonumber(e[1] or e.userId) == LocalPlayer.UserId then
                        walk(e, "Others.me", 1)
                    end
                end
            end
        end
        local roots = {
            { Refs.State, "State" }, { Refs.World, "World" }, { Refs.Inv, "Inv" },
            { Refs.Menu, "Menu" }, { Refs.Hud, "Hud" }, { Refs.MovementMenu, "MovementMenu" }, { Refs.GameTbl, "GameTbl" },
        }
        for _, r in ipairs(roots) do walk(r[1], r[2], 0) end

        -- Data tersimpan (savedInv.worn) = acuan clothes asli. Tabel ini BUKAN yang dipakai untuk menggambar
        -- karakter, jadi jangan ditulis kecuali VC.IncludeSaved dinyalakan.
        local worn
        for _, f in ipairs(found) do
            if tostring(f.path):lower():find("savedinv", 1, true) then
                f.saved = true
                worn = worn or f.t
            end
        end
        if not worn then
            pcall(function()
                local w = Refs.GameTbl.savedInv.worn
                if type(w) == "table" then worn = w end
            end)
        end

        -- pemindaian GC (berat): SELALU jalan, karena tabel render karakter tidak terjangkau dari Refs.
        -- Hanya tabel yang slotnya cocok dengan clothes DAN berisi ID yang sama dengan worn kita.
        if type(getgc) == "function" and deep then
            GCAt = os.clock()
            local fresh = {}
            local ok, gc = pcall(Session.runtimeObjects)
            if ok and type(gc) == "table" then
                local n = 0
                for _, v in ipairs(gc) do
                    n += 1
                    if n % 4000 == 0 then task.wait() end
                    if type(v) == "table" and not seen[v] and not Foreign[v] then
                        local okI, r = pcall(inspect, v, "gc", 1)
                        if okI and r and sameOwner(v, worn) and not isForeign(v) then
                            r.gc = true
                            fresh[#fresh + 1] = r
                            if #fresh >= 60 then break end
                        end
                    end
                end
            end
            table.sort(fresh, function(a, b) return (a.sig or 0) > (b.sig or 0) end)
            while #fresh > 6 do fresh[#fresh] = nil end -- tabel karakter kita hanya segelintir; lebih dari itu = tebakan salah
            GCFound = fresh
        end
        for _, g in ipairs(GCFound) do
            if not seen[g.t] then found[#found + 1] = g end
        end
        -- WHITELIST: hanya tabel yang terbukti milik karakter kita yang boleh ditulis. Tabel pemain lain
        -- (mis. dari World) tidak pernah ditandai mine, jadi orang lain tidak ikut memakai clothes pilihan kita.
        for _, f in ipairs(found) do
            if f.gc then
                f.mine = true -- sudah lolos sameOwner di pemindaian GC
            else
                local pth = tostring(f.path or "")
                local trusted = f.saved or pth:find("^Others%.me") or pth:find("^State")
                -- Hud / Menu / Inv bisa menyimpan tabel tampilan pemain lain: wajib terbukti milik kita (sameOwner)
                f.mine = (trusted and true or false) or Orig[f.t] ~= nil or sameOwner(f.t, worn)
            end
            if Foreign[f.t] then f.mine = false end
        end
        return found
    end

    -- Cari tabel karakter lewat clothes yang SEDANG DIPAKAI: tabel kecil yang menyimpan ID item itu
    local Learned = {}
    ---------------------------------------------------------------
    -- Pasang / lepas
    ---------------------------------------------------------------
    local changed = false
    local function put(t, k, id, create)
        local cur = t[k]
        local rec = Orig[t] and Orig[t][k]
        if type(cur) == "table" then
            if cur.id == nil then return false end
            if cur.id == id then return true end
            Orig[t] = Orig[t] or {}
            if VC.OwnCopy and VC.OwnCopy[cur] then
                -- salinan milik kita sendiri: aman diubah di tempat
                cur.id = id
            else
                -- JANGAN ubah cur.id di tempat: tabel slot bisa dipakai bersama pemain lain (cache game),
                -- itulah yang membuat semua orang ikut memakai clothes kita. Ganti dengan salinan khusus karakter kita.
                local copy = {}
                for kk, vv in pairs(cur) do copy[kk] = vv end
                pcall(function()
                    local mt = getmetatable(cur)
                    if mt then setmetatable(copy, mt) end
                end)
                copy.id = id
                VC.OwnCopy = VC.OwnCopy or setmetatable({}, { __mode = "k" })
                VC.OwnCopy[copy] = true
                if not rec then Orig[t][k] = { tbl = cur, v = cur.id } end
                t[k] = copy
            end
            changed = true
            return true
        elseif type(cur) == "number" or cur == false then
            if cur == id then return true end
            Orig[t] = Orig[t] or {}
            if not rec then Orig[t][k] = { v = cur } end
            t[k] = id
            changed = true
            return true
        elseif cur == nil and create then
            -- slot kosong tidak punya key di tabel worn: buat key baru (dihapus lagi saat dilepas)
            Orig[t] = Orig[t] or {}
            if not rec then Orig[t][k] = { v = nil } end
            t[k] = id
            changed = true
            return true
        end
        return false
    end

    ---------------------------------------------------------------
    -- Inventory: salin clothes ke slot kosong (data lokal di client)
    ---------------------------------------------------------------
    local ID_KEYS = { "id", "item", "itemId", "itemID", 1 }
    local CNT_KEYS = { "count", "amount", "qty", "n", "num", 2 }

    local function slotIdOf(e)
        if type(e) == "number" then return e end
        if type(e) ~= "table" then return nil end
        local v = e.id or e.item or e.itemId or e.itemID or e[1]
        if type(v) == "table" then v = v.id end
        return v
    end
    local function slotEmpty(e)
        if e == nil or e == false or e == 0 then return true end
        local v = slotIdOf(e)
        return v == nil or v == false or v == 0
    end

    local function cloneSlot(sample, id)
        if type(sample) ~= "table" then return id end
        local new = {}
        for k, v in pairs(sample) do new[k] = v end
        local idKey, cntKey
        for _, k in ipairs(ID_KEYS) do
            if idKey == nil and type(new[k]) == "number" then idKey = k end
        end
        for _, k in ipairs(CNT_KEYS) do
            if cntKey == nil and k ~= idKey and type(new[k]) == "number" then cntKey = k end
        end
        if idKey == nil then new.id = id else new[idKey] = id end
        if cntKey ~= nil then new[cntKey] = 1 elseif idKey == nil then new.count = 1 end
        return new
    end

    -- Beri tahu UI inventory bahwa isinya berubah (pakai sinyal Inv.changed milik game)
    local function fireInvChanged()
        local ch = Refs.Inv and Refs.Inv.changed
        if ch == nil then return false end
        local ty = typeof(ch)
        if ty == "Instance" then
            return (pcall(function() ch:Fire() end))
        elseif ty == "RBXScriptSignal" then
            if type(firesignal) == "function" and pcall(firesignal, ch) then return true end
            if type(getconnections) == "function" then
                local okC, conns = pcall(getconnections, ch)
                if okC and type(conns) == "table" then
                    for _, c in ipairs(conns) do pcall(function() c:Fire() end) end
                    return true
                end
            end
        elseif type(ch) == "table" then
            for _, name in ipairs({ "Fire", "fire", "Invoke" }) do
                if type(ch[name]) == "function" and pcall(ch[name], ch) then return true end
            end
        end
        return false
    end

    -- return: true/nil, pesan
    local function copyToInventory(id)
        local e = infoOf(id)
        if not e then return nil, "Pilih clothes dulu di Tabel Clothes" end
        local inv = Refs.Inv
        if type(inv) ~= "table" or type(inv.slots) ~= "table" then
            return nil, "Inventory belum terbaca. Masuk ke world dulu."
        end
        for _, c in ipairs(InvAdded) do
            if c.id == id then return nil, e.name .. " sudah ada salinannya di inventory" end
        end
        local slots = inv.slots
        local cap = tonumber(inv.capacity) or 54
        local sample, free
        for i = 1, cap do
            local cur = slots[i]
            if slotEmpty(cur) then
                free = free or i
            elseif sample == nil and type(cur) == "table" then
                sample = cur
            end
        end
        if not free then return nil, "Inventory penuh (" .. cap .. " slot)" end
        local entry = sample and cloneSlot(sample, id) or { id = id, count = 1 }
        local orig = slots[free]
        slots[free] = entry
        InvAdded[#InvAdded + 1] = { slots = slots, index = free, entry = entry, orig = orig, id = id }
        local fired = fireInvChanged()
        return true, ("%s disalin ke slot %d%s"):format(e.name, free, fired and "" or " (UI belum di-refresh, buka/tutup inventory)")
    end

    local function removeCopies()
        local n = 0
        for _, c in ipairs(InvAdded) do
            pcall(function()
                local at = c.index
                if c.slots[at] ~= c.entry then
                    at = nil
                    for i, v in pairs(c.slots) do
                        if v == c.entry then at = i break end
                    end
                end
                if at then
                    c.slots[at] = c.orig
                    n += 1
                end
            end)
        end
        InvAdded = {}
        if n > 0 then fireInvChanged() end
        return n
    end
    VC.removeCopies = removeCopies

    local function restore()
        for t, keys in pairs(Orig) do
            for k, rec in pairs(keys) do
                pcall(function()
                    if rec.tbl then t[k] = rec.tbl elseif rec.ref then rec.ref.id = rec.v else t[k] = rec.v end
                end)
            end
        end
        Orig = setmetatable({}, { __mode = "k" })
    end
    VC.restore = restore

    -- return: jumlah slot terisi (nil kalau gagal), pesan
    local function applyOnce(force)
        if #VC.Items == 0 then return nil, "Belum ada clothes dipilih" end
        local now = os.clock()
        if force or not Targets or now - TargetsAt > 0.2 then
            Targets, TargetsAt = findTargets(force), now
        end
        if #Targets == 0 and #Learned == 0 then
            return nil, "Tabel tampilan karakter belum ketemu. Masuk world dan pakai 1 clothes biasa di karakter dulu (jadi penanda), lalu tekan Terapkan sekarang."
        end
        local chosen, unknown = {}, 0
        for _, id in ipairs(VC.Items) do
            local e = infoOf(id)
            if e and e.slot then chosen[e.slot] = id else unknown += 1 end
        end
        local slots, tables, wroteAt = {}, 0, {}
        for _, tg in ipairs(Targets) do
            if Foreign[tg.t] or isForeign(tg.t) then
                Foreign[tg.t] = true
                local rec = Orig[tg.t]
                if rec then
                    for k, r in pairs(rec) do
                        pcall(function() if r.tbl then tg.t[k] = r.tbl elseif r.ref then r.ref.id = r.v else tg.t[k] = r.v end end)
                    end
                    Orig[tg.t] = nil
                end
                continue
            end
            if not tg.mine then continue end -- bukan tabel karakter kita (bisa milik pemain lain): jangan disentuh
            local hit = false
            if tg.saved and not VC.IncludeSaved then continue end -- data tersimpan/sinkron ke server: jangan pernah ditulis
            for _, k in ipairs(tg.keys) do
                local canon = SLOT_ALIASES[k:lower()]
                local id = canon and chosen[canon]
                if id then
                    local ok, wrote = pcall(put, tg.t, k, id)
                    if ok and wrote then
                        slots[canon] = true
                        hit = true
                    end
                end
            end
            if tg.n >= 5 and not (tg.saved and not VC.IncludeSaved) then
                local have = {}
                for _, k in ipairs(tg.keys) do
                    local c = SLOT_ALIASES[k:lower()]
                    if c then have[c] = true end
                end
                for canon, id in pairs(chosen) do
                    if not have[canon] then
                        local key = (canon == "shoes") and "feet" or canon
                        local ok2, wrote = pcall(put, tg.t, key, id, true)
                        if ok2 and wrote then
                            slots[canon] = true
                            hit = true
                        end
                    end
                end
            end
            if hit then
                tables += 1
                local pk = tg.gc and "gc" or tostring(tg.path or "?"):gsub("%.[%w_]+$", "")
                wroteAt[pk] = (wroteAt[pk] or 0) + 1
            end
        end
        for _, Ln in ipairs(Learned) do
            if Foreign[Ln.t] or isForeign(Ln.t) then continue end
            local hit = false
            local id = chosen[Ln.slot]
            if id and pcall(put, Ln.t, Ln.key, id) then slots[Ln.slot] = true hit = true end
            for k in pairs(Ln.t) do
                local canon = type(k) == "string" and SLOT_ALIASES[k:lower()]
                local cid = canon and chosen[canon]
                if cid and pcall(put, Ln.t, k, cid) then slots[canon] = true hit = true end
            end
            if hit then tables += 1 end
        end
        local n = 0
        for _ in pairs(slots) do n += 1 end
        local msg = ("Slot terisi: %d di %d tabel (1 slot = 1 item, yang terakhir dipilih dipakai)"):format(n, tables)
        changed = false
        if tables == 0 then
            msg = "Tabel render karakter belum ketemu (hanya data tersimpan yang terbaca). Tekan Terapkan sekarang lagi."
        end
        if unknown > 0 then msg = msg .. (" | %d item slotnya tidak dikenal"):format(unknown) end
        do
            local parts = {}
            for pk, c in pairs(wroteAt) do parts[#parts + 1] = pk .. "x" .. c end
            table.sort(parts)
            if #parts > 0 then msg = msg .. " | tulis: " .. table.concat(parts, ", ") end
        end
        return n, msg
    end

    -- Dipanggil setelah Convert Lock (WL<->DL<->BGL): game membuat ulang tabel tampilan karakter dari data
    -- tersimpan (clothes asli), jadi clothes visual hilang sampai pemindai latar menemukan tabel baru.
    -- Cari ulang tabel & pasang lagi segera: sekali cepat (tanpa pemindaian GC), sekali lagi setelah game selesai
    -- membangun ulang (dengan pemindaian GC). Dibatasi supaya convert beruntun tidak membuat lag.
    function VC.reapply()
        if not VC.On or #VC.Items == 0 then return end
        if VC.ReapplyBusy then VC.ReapplyAgain = true return end
        VC.ReapplyBusy = true
        task.spawn(function()
            repeat
                VC.ReapplyAgain = false
                for i, d in ipairs({ 0.05, 0.5, 1.5 }) do
                    task.wait(d)
                    if not (alive() and VC.On) then break end
                    Targets = nil
                    pcall(applyOnce, i > 1)
                end
            until not VC.ReapplyAgain or not (alive() and VC.On)
            VC.ReapplyBusy = false
        end)
    end

    -- Pemindai latar: game membuat ulang tabel tampilan terus-menerus, jadi cari tabel baru tiap 2 detik
    -- tanpa menahan loop pemasangan.
    local scanOn = false
    local function startScanner()
        if scanOn then return end
        scanOn = true
        task.spawn(function()
            while alive() and VC.On do
                pcall(findTargets, true)
                -- game membuat ulang tabel tampilan saat break terus-menerus: cari lebih sering supaya tidak sempat hilang
                task.wait(1.5)
            end
            scanOn = false
        end)
    end

    local loopOn = false
    local function startLoop()
        startScanner()
        if loopOn then return end
        loopOn = true
        task.spawn(function()
            local lastStatus = 0
            while alive() and VC.On do
                local ok, n, msg = pcall(applyOnce)
                VC.Msg = ok and (msg or "-") or ("Error: " .. tostring(n))
                if os.clock() - lastStatus > 1 then
                    lastStatus = os.clock()
                    updateStatus()
                end
                task.wait(0.1)
            end
            loopOn = false
        end)
    end

    ---------------------------------------------------------------
    -- UI
    ---------------------------------------------------------------
    ---------------------------------------------------------------
    -- Aksi tombol
    ---------------------------------------------------------------
    local function setMsg(m)
        VC.Msg = m
        updateStatus()
    end

    local function selectedOrMsg()
        local id = VC.Sel
        local e = id and infoOf(id)
        if not e then
            setMsg("Pilih clothes dulu di Tabel Clothes")
            return nil
        end
        return id, e
    end

    -- Saat game "memakai" salinan clothes dari inventory, game ikut mengirim perintah pakai ke server,
    -- dan itulah yang membuat pemain lain melihat clothes kita. Selama jendela pendek itu, semua kiriman
    -- dari thread kita (dan kiriman bernama wear/equip/cloth...) dibuang, jadi efeknya hanya di layar kita.
    local Mute = { On = false, Thread = nil, Hooked = false, Dropped = 0, Log = {}, Passed = {} }
    local MUTE_PAT = { "wear", "equip", "cloth", "outfit", "dress", "worn", "appearance", "select" }
    local function muteMatch(v)
        if type(v) ~= "string" then return false end
        local l = v:lower()
        for _, pat in ipairs(MUTE_PAT) do
            if l:find(pat, 1, true) then return true end
        end
        return false
    end
    local function installMute()
        if Mute.Hooked then return true end
        if not (NetOk and type(Net) == "table" and type(Net.call) == "function") then return false end
        local orig = Net.call
        local function wrapper(name, a1, ...)
            if Mute.On and alive() then
                local same = Mute.Thread ~= nil and coroutine.running() == Mute.Thread
                if same or muteMatch(name) or muteMatch(a1) then
                    Mute.Dropped += 1
                    if #Mute.Log < 6 then Mute.Log[#Mute.Log + 1] = tostring(name) .. (type(a1) == "string" and ("/" .. a1) or "") end
                    return nil
                end
                if #Mute.Passed < 6 then Mute.Passed[#Mute.Passed + 1] = tostring(name) end
            end
            return orig(name, a1, ...)
        end
        local done = false
        if type(hookfunction) == "function" then
            local ok, old = pcall(hookfunction, orig, wrapper)
            if ok and type(old) == "function" then orig = old done = true end
        end
        if not done then
            if not pcall(function() Net.call = wrapper end) then return false end
        end
        Mute.Hooked = true
        return true
    end

    local function actWear()
        local id, e = selectedOrMsg()
        if not id then return end
        if not e.slot then return setMsg("Slot clothes ini tidak dikenal, tidak bisa dipakai") end
        local keep = {}
        for _, x in ipairs(VC.Items) do
            local ex = infoOf(x)
            if not (ex and ex.slot == e.slot) then keep[#keep + 1] = x end -- 1 slot = 1 item
        end
        keep[#keep + 1] = id
        VC.Items = keep
        VC.On = true
        startLoop()
        local okA, n, msg = pcall(applyOnce, true)
        local text = okA and (msg or "-") or ("Error: " .. tostring(n))
        -- salin ke inventory lalu minta game memakainya sendiri: HANYA kalau kiriman ke server bisa diblok,
        -- kalau tidak, pemain lain ikut melihat clothes kita.
        if not installMute() then
            text = text .. " | pakai lewat inventory DIMATIKAN (Net.call tidak bisa di-hook, nanti pemain lain ikut lihat)"
            return setMsg(text)
        end
        pcall(copyToInventory, id)
        local idx
        for _, c in ipairs(InvAdded) do if c.id == id then idx = c.index end end
        local inv = Refs.Inv
        if idx and inv then
            local prev = inv.selected
            Mute.Thread, Mute.Dropped, Mute.Log, Mute.Passed = coroutine.running(), 0, {}, {}
            Mute.On = true
            Bag.InstantSkip = true
            for _, arg in ipairs({ idx, id }) do pcall(function() inv:select(arg) end) end
            Bag.InstantSkip = false
            pcall(function() inv.selected = prev end)
            pcall(fireInvChanged)
            task.wait(0.5) -- tahan blokir sebentar: game bisa mengirim dari thread lain
            Mute.On = false
            text = text .. (" | salinan di slot %d | kiriman ke server diblok: %d%s%s"):format(
                idx, Mute.Dropped,
                #Mute.Log > 0 and (" (" .. table.concat(Mute.Log, ", ") .. ")") or "",
                #Mute.Passed > 0 and (" | lolos: " .. table.concat(Mute.Passed, ", ")) or "")
            text = text .. " | JANGAN tekan Use di inventory (itu terkirim ke server)"
        end
        setMsg(text)
    end

    local function actTakeOff()
        local id, e = selectedOrMsg()
        if not id then return end
        local keep, removed = {}, false
        for _, x in ipairs(VC.Items) do
            local ex = infoOf(x)
            if x == id or (ex and e.slot and ex.slot == e.slot) then removed = true else keep[#keep + 1] = x end
        end
        if not removed then return setMsg(e.name .. " sedang tidak dipakai") end
        VC.Items = keep
        restore() -- kembalikan semua; sisa clothes dipasang ulang oleh loop
        if #keep == 0 then VC.On = false end
        setMsg(e.name .. " dilepas")
    end

    local function actReset()
        VC.On = false
        VC.Items = {}
        restore()
        local n = removeCopies()
        setMsg(("Reset selesai: semua clothes dilepas, %d salinan inventory dihapus"):format(n))
    end

    ---------------------------------------------------------------
    -- UI
    ---------------------------------------------------------------
    local ok, err = pcall(function()
        local tab = makeTab("Visual Clothes", "shirt", "fitur")
        safe(function()
            statusEl = tab:Paragraph({
                Title = "Visual Clothes",
                Desc = "Pilih clothes di Tabel Clothes, lalu pakai tombol di bawah.",
            })
        end)
        local pick = box(tab, "Tabel Clothes", true)
        local act = box(tab, "Aksi", true)

        safe(function()
            pick:Dropdown({
                Title = "Jenis clothes",
                Values = { "Semua clothes", "Limited + Rare", "Limited", "Rare" },
                Value = VC.Filter,
                Callback = function(v)
                    if type(v) == "string" then
                        VC.Filter = v
                        refreshList()
                    end
                end,
            })
        end)
        safe(function()
            pick:Input({
                Title = "Cari nama",
                Desc = "Ketik sebagian nama (mis. rayman), lalu Enter.",
                Value = "",
                Placeholder = "nama clothes",
                Callback = function(text)
                    VC.Search = tostring(text or "")
                    refreshList()
                end,
            })
        end)
        safe(function()
            ddEl = pick:Dropdown({
                Title = "Clothes",
                Desc = "Format: nama [id] (slot). Pilih satu.",
                Values = {},
                AllowNone = true,
                Callback = function(v)
                    if type(v) == "table" then v = v.Title or v.Name or v[1] end
                    local id = type(v) == "string" and visible[v] or nil
                    if id then
                        VC.Sel = id
                        updateStatus()
                    end
                end,
            })
        end)

        safe(function()
            act:Button({
                Title = "Pakai clothes",
                Desc = "Tampil di karakter (otomatis disalin ke inventory). 1 slot = 1 item, bisa pakai banyak slot sekaligus.",
                Callback = function() task.spawn(actWear) end,
            })
        end)
        safe(function()
            act:Button({
                Title = "Lepas clothes",
                Desc = "Lepas clothes terpilih (dan item lain di slot yang sama).",
                Callback = function() task.spawn(actTakeOff) end,
            })
        end)
        safe(function()
            act:Button({
                Title = "Reset clothes",
                Desc = "Lepas semua clothes dan hapus semua salinan di inventory.",
                Callback = function() task.spawn(actReset) end,
            })
        end)

        updateStatus()
        if VC.On then startLoop() end
    end)
    if not ok then warn("[SlowBox] Tab Visual Clothes gagal dibuat: " .. tostring(err)) end

    -- scan otomatis begitu ItemDB siap
    task.spawn(function()
        local t0 = os.clock()
        while alive() and type(Session.ItemDBSource) ~= "table" and os.clock() - t0 < 90 do task.wait(1) end
        if alive() and type(Session.ItemDBSource) == "table" then runScan() end
    end)
end)() end


function Session.refreshGameRefs(show)
    Auto.stopWalk()
    Auto.releaseInput()
    AutoInput.active = false
    Auto.resetReach()
    Refs.World, Refs.Inv, Refs.MovementMenu = nil, nil, nil
    Refs.SetTile, Refs.State, Refs.Punch, Refs.Menu = nil, nil, nil, nil
    Refs.Gems, Refs.Hud, Refs.Others, Refs.Arm, Refs.GameTbl = nil, nil, nil, nil, nil
    Refs.Wrapper = nil
    Anim.protoSeen = setmetatable({}, { __mode = "k" })
    Session.invalidateHeap()
    if show then table.clear(Session.FilterCache) end
    pcall(Session.nativeBurst)
    pcall(Anim.quickRefs)
    if not Refs.World and type(getconnections) == "function" then
        for _ = 1, 20 do
            task.wait(0.1)
            if not alive() then return false end
            pcall(Anim.quickRefs)
            if Refs.World then break end
        end
    end
    findRefs()
    local itemsReady = Session.resolveItems()
    if not alive() then return false end
    Session.bindMovement(true)
    findDropRefs(true)
    table.clear(DropFailUntil)
    pcall(Anim.findFast)
    if show then notify(show, refsText(), 5) end
    return Refs.World ~= nil and itemsReady
end
local function reconnect(show)
    if Session.Connecting then return end
    Session.ArrivedHandled = LocalPlayer:GetAttribute("Arrived") == true
    Session.Connecting = true
    local ok, err = pcall(Session.refreshGameRefs, show)
    Session.Connecting = false
    if not ok then warn("[PremiumProxy] Koneksi: " .. tostring(err)) end
    Session.scheduleMovementRetry()
    return ok
end
task.spawn(function()
    while alive() do
        pcall(UI.runJobs)
        task.wait(0.1)
    end
end)
task.spawn(function()
    local readyDeadline = os.clock() + 30
    while alive() and not Session.loadingDone() and os.clock() < readyDeadline do task.wait() end
    if not alive() then return end
    Session.FirstConnect = true
    reconnect("Premium Proxy")
    Session.FirstConnect, Session.FirstDone = false, true
    Config.start()
    if I18N.SavePending then I18N.SavePending = nil; Config.save(true) end
    local lastW, lastFg, lastName, nextTry, nextProbe, nextFull = Refs.World, nil, nil, 0, 0, 0
    while alive() do
        pcall(function()
            if Session.Connecting then return end
            local now = os.clock()
            local w = Refs.World
            local arrived = LocalPlayer:GetAttribute("Arrived") == true
            if not arrived then Session.ArrivedHandled = false end
            if arrived and not Session.ArrivedHandled then
                reconnect(nil)
                w = Refs.World
            elseif not w or type(rawget(w,"fg")) ~= "table" or type(rawget(w,"w")) ~= "number" then
                if now >= nextProbe then
                    nextProbe = now + 0.5
                    Refs.World = nil
                    pcall(Anim.quickRefs)
                    if Refs.World then reconnect(nil) end
                end
                w = Refs.World
            end
            if not w then return end
            local fg, name = rawget(w,"fg"), rawget(w,"name")
            if lastW and (lastW ~= w or lastFg ~= fg or lastName ~= name) then
                Session.invalidateHeap()
                pcall(Session.rebindInv, "world berubah", true)
                pcall(findDropRefs, false)
                for i = #AutoDrop.Zones, 1, -1 do
                    local z = AutoDrop.Zones[i]
                    if z.grid ~= fg or z.world ~= name then table.remove(AutoDrop.Zones, i) end
                end
            end
            lastW, lastFg, lastName = w, fg, name
            if now >= nextTry then
                nextTry = now + 3
                if not Session.ItemDBSource then pcall(Session.itemsFromReferences) end
                if not Refs.Inv then pcall(Anim.quickRefs) end
                if not Session.MovementReady then pcall(Session.bindMovement, true) end
                if not Drops.list then pcall(findDropRefs, false) end
            end
            if now >= nextFull then
                nextFull = now + 21
                if not Session.ItemDBSource or #Session.optionalMissing() > 0 then
                    task.spawn(function()
                        if not alive() or Session.Connecting then return end
                        if not Session.ItemDBSource then pcall(Session.resolveItems, true) end
                        if #Session.optionalMissing() > 0 then pcall(Session.resolveOptional) end
                    end)
                end
            end
        end)
        task.wait(0.2)
    end
end)

Session.Cleanup = function()
    if Config.AutoSave then pcall(Config.save, false) end
    Bag.FastTrashOn = false
    if Session.FastTrashHook then pcall(Session.FastTrashHook.restore) end
    if Session.VisualClothes and Session.VisualClothes.restore then pcall(Session.VisualClothes.restore) end
    Auto.stopWalk()
    AutoInput.active = false
    Auto.releaseInput()
    for _, c in ipairs(Connections) do pcall(function() c:Disconnect() end) end
    local menu = Session.MovementMenu
    if menu and OrigIsDown and rawget(menu, "isDown") == isDownWrapper then
        pcall(rawset, menu, "isDown", OrigIsDown)
    end
    pcall(function() UI.OpenGui:Destroy() end)
    pcall(function() Window:Destroy() end)
end

---------------------------------------------------------------------
-- UNLOAD SCRIPT (kontrol koneksi PROXY)
-- Menjalankan Cleanup, lalu melepas Session dari getgenv() sehingga semua loop
-- (alive() = false) berhenti sendiri. Script bisa dieksekusi lagi tanpa sisa.
---------------------------------------------------------------------
Session.Unloaded = false
Session.Unload = function()
    if Session.Unloaded then return end
    Session.Unloaded = true
    pcall(Session.Cleanup)
    -- lepas hook chat (/command) yang tidak ditangani Cleanup
    if G.__SlowBoxChatCleanup then pcall(G.__SlowBoxChatCleanup) end
    G.__SlowBoxChatCleanup = nil
    Session.Ready = false
    -- alive() jadi false -> semua task.spawn / while alive() berhenti
    for _, key in ipairs({ "__SlowBox", "__GTFarm" }) do
        if G[key] == Session then G[key] = nil end
    end
    pcall(function() print("[SlowBox] Script di-unload") end)
end

-- Bar status bawah (Pos / Status / Sesi / Gems / lock) gaya SysHub
do
    task.spawn(function()
        local t0 = os.clock()
        -- ikon gems / WL / DL / BGL (gambar tertanam); kalau executor tidak mendukung, ikon gambar bawaan dipakai
        pcall(function()
            local load = Session.LoadAsset
            if type(load) ~= "function" then return end
            local data = {
                gems = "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",
                wl = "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",
                dl = "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAAbuUlEQVR42r2bW8xk2XXXf2vtfc6pqu/SX093T8/0eDwZmxknjkPkEMvkAtjwAEKREJFsxAsSvCDxwkMkHm3PE0JCiAgkHnjgAQmkiYSQwhOK1OOAFMVJ5MnFdpg7M8xM37u/W1Wdc/Zei4e9T1X1ZWI7QtTo09dfTdU5Z6+9Lv/1X/8t/JDXq696+PrXxf70xgc/82Hy/37f0Va9neVRnz88ejMEveVuHg3Q4BkQBMxdVBy8VeSS4zfdZe7KEpDp+uKYmX0shiHggKhcaDUcDp5uujGK6BXcu6Ailj1Hlec8EBIOlm46ZHG7erR3NFuerf7Npy9c+Pff+9739Atf+MLww9YXf9gH/t7XJQuw3zR7HzFc/d/rkbYXutxz+crezx11HaTMKCCyXZl4+e3uDDkTQsDdQacP1U86BKlfBkzKd9buiAgCiJWLZcrvVcrlBuKoLgAYhgFCi/vqb4rIv+NHfMkn7rx7+LpI/sPbH/6d9WzvGzdPl6sPlue/OEjDs7OGJg/y4uElmyMcqDKqoiIu7uWh63XMTMAREZ/erv/GcQTB8bLzSH0XRAR8+665iRejuLuIqCMKZoao0Gc8q0pI/saiDa+Ow+ruf/hXv/5vX3nlFftzGeC6e/yqSPqtd975p7euXPrXHz04JaeRg+z8wrPPMGMsN3fj+f0DurqbgqB158oDT0vauAR19dT1Tpu/eSQRKdeW6XPTB6YvCdOqRjfcnbOcudGvaZoZl+d7HN+7e7pY988899xzy2KxySd/xBC4Anr9+vU4iIz9WbKUNak2reSBlI0sjhGIHri/TGS1ur31IR3UN2vcPP70ctkuBwRFcHLxCVHcdndn+pTX7wlgiDjihuaMiHC5m7NKY76fBhfR969duza6ewTyj50DviAyAHz7/fd6jaYMppYzZhmtxhQcPHCand6L27pLMcLkvsLuSjd5YdpV2b65+WPj/ZPFpOyyuKBsc41JQN3wZCxC4IV2zu3scmo5RPMsIuOPnQTdXUXEXv/oo19lsfiVD9bnXzw/P6dNhItdw2FUXCC7Ehx6Ne4tBywogiAuj8WYAlYT3LQgIZfPVk+YQsF3jOVes8mOscS9eIpHkimL1rkQW5IbZ/1IxjkQQaPO3j++/2vq4/7o57/+4sUXHzwpFB4zwGv1eT9erX5lefHwH777oCdn5wCXzx9d4YIrSzLuQieRkZHvnp6wQhF3VASnesKUEGUbEtQITpox8RILQECY1ruxQY0TNdukx6xOwFEiPiZePlpw6egiQ0p8vD5hETu9Ejv6hb5M0/7LZD3zof2PwAMejshPMMBrrwHQh6D3ztYp05iotDn1YIYD0Zykwi1fMxg8HwM9guGb8oc4riWhka0kx41/K07Ap/ioJe+TXk6uLuKIO50bp27cCQ2DtNzLGcU50KYsz41k5rfPTrJYGq/l+Y+fAzBrFY2thZQdMtX1cULdmd+/eROS8bUXXuCpGMmPFBWr6w02/e11Z3eggO+E+iMJ8tFaNZLxDG3T8vv3b3Pz9j0+zPDxyQOudi1fuHIZ9ylfOGoexcX7+bH8yAb4yle+wivA6H7TdVun1MvOSyiGmGXjhdmcPvd0kmkwVHg84+GI1nCYCoR8ciH2JxVnj4AQgKzQeuZyEF5qldMAN0ZlrYpRSodKfeZH/f3H8QDLvtrdHXVQEyRkhmi4wy9fvUYTnFkeMFF82mV/1ATTRWpVoMS+T3DIa6b0HRS5Y0fbhIegAp4zn9k/5DNHl/mdW7f5qD8taNIrtJJA8Fzu8clQ54eEgEvY7GC9SFapGdxJwQk+MsuCEHBKAlTkE+GVWgkLn7K6bEul+iMY4QnXmPKEqBAs0ViqOBIaKyAsEVhlYyUZl6kqzf48BvAsOO5WPUBJWpFartiiLsBqeTL3Rx7cH/Z1LQ/p7o8tzOQJuaB+TqfP+za3lDyhtWqUe5sKw+jcXK0YxEgh0CaD9Sd7gU7/+Ka7untYvflmeNU9tG048FrWpAIV2UBZR8yJDlEUFQVVRBWR+qOKSEQlIhrL35N/a9nF6WeCVVKiBK2holJhda0m2x9FtYTcZKRUS6jh9KIkYjGQCyKi7q6AvuoenugBr4jYK9SmC/jNN94SrYt1FUyMjCHutAZSUY251abGimvL1oedkpEn9zYp4SRmu+3SJuJkgx8mT3mSH9V7uaNqKCVBqwuNCSaOSyTU6wYXfL06k6Mj29xs1wATOnrr+PilvcPF88dnZzLrdPWDj44v+zBiNfByENYI5xpQE4IUZNHIhOUDONhOGle0Lqa2Q7KDcvyR8HDdwOFHk+huK6QU/G8IgchQgUe2wJqAhYxgaG26NAQ53zv8pXfOzt7xtm1Zr7vPHBx8RyrUj9967bUApO/fuvkvkCt/9/7pA4SWMbQcr9do1CAGFiI/uH2bKI56g5sR1QkilA0Ntefzspi6u1p7fZ+6wOovCiVhVou4b22yce9N21OTce2QvH5PSSwlEbrIbXq+c/smalbyiUwR5/Ggnf0XzwmLxn5Q3nz//S8D33n11VdDvHZwINevX48fI3t3zpIdD56z9XGeA1ER8oBYwBGWOIqUB3EjI2Sxkh9snKIY2/S4ApuHhmC+cW9kit9QFr8F+2A1UXrxLZdUYt8ngzkmgiBECbQCg2ROTQgmNUEW/CgIJ2e9iwRJTcz7MuoL0syuu8c3+AOJ//jnf34E+I233+4aiTrXxgcf5GoHP3F4iZwGCNWVqwuLC64VbXnZoTQ1PuKbpFaCIOMBECVkBbfiNVoqjLCDH+p/UwWwSpWYWO2hQi2dtvUhLzxRnvKL67b9FkENGgly4/yMd1ejaNeJhLMHXxVJAPGPb3/4z3y+p390+/7lZD3RXPbcuNxEnu06kioipRnpgiCeUZdaY3eRs1bMUFkehR5D6DjFWGcvGVe0ZPVpwTuox4FBS9nbJ9CooCQamrIgm2iw0g6VUAi4Oa6TkUpolUZTMXNyBDflzriSw9BxZXH49//kwckvyLD+jvzXP/3B8vzy1fn9syVjNmI2vvjMFQ7UkVSjVo3OnEv7c+Y7adkfrfPitXdXkgu3lucMseOd4we8fXqCxnkpowJa3AIX26Q49wKwmnHki1evcFEDT4lyaRbJ2AZHF+C1k1RrdZqSqyKlEXNhjfPh8hTCDLWGUQa+f3xMe3jEwUcf/fN4FsLxjdNlE1JWgiputJ4JYpgG1DPqRsiZ1uc0MsWYPdL3T327Y+LkLPSuDCL0BkvXCmgcTLcQxLUar/b6GcJYsnqvkWxGMggCoe66TxnOAc0bEiVYgc3FOMVHWlPmDimnemvhTmLg5Fw/F+LFiHlQkVigean5085mGZm7cGl/D80jwohRgIn6hACn/RvBFPHIybDmZjJev30XDvb5H3/yPX7rj79P183JnlHXyhtsPUh8A4UI45p/8Ct/i4vzOVeC83k94po2tK2QcFwTXr8/4RGvuWiiGApfKUSHp+f7nJtzL42ICLPkAZUQRS2ycUU2vxVFrWxOQnEPBe1bZkSQXLt02YJJm7K+BO4b3LTE+2cD0HOzH3lgLZ03WNaN0SZs716vJRBzQpdrPjhbcTI647zhWlYOpYAv81JEbSqHUjllh7mEwhECqgEhIEDUyHLVQzI8FpSZRRjENHoobitGsYWXTKwGDZHk8OFyTXQn+hSzvqG4NphGBKMnSOatswd87/iM/3z9NY7Tmv0rl7n2Uz/D0jNNLZOmE9MlmChmmTnCeOcWyyHz3779bdbLgS999kXaX/gy/V7Lpfkc98nkXstoxkksQqCdLSo+CAWEqeLuBN+y0e5U7wG3LNErnJVNL6q1pcwoiotgCqMLqXK37DY9nkFK+WkMoiQywqlEjgmcegBmzJqA2cBoRjToshczimMaGV1JUegFhqgEyQyqHAfhXJ1RBNcyXEkTLnSvAEs2KHLbUOmGYZVKtVP7igmnBKVgnU0cy7Y/zxo2DE4wNtYWKW6ovtO7ihDyyMWuY69pefv0FA2Ry596gbkb2jTQD/Q3PiSd3uOXv/yX+exzLzAMPSpgTcPvvXuDd84fEC9f4MpizurGDeT8AbEmtKCFhB3MagktKXEvthzGGcGHmgBC9arKM7gjopvOz2srKSJkjUQ3R8K2R2cDRR7vxb1m8d2eX11wM7JnJAgxBio1ROw6cmhwT+y5cXpyRv/gmLmNXG6dtZXGRmcNkZ5hWCKLGbo3J4cS5xu+0LfMsSCoO5IGQmxYxBbxwFD3I6sjlom1Mrn5Q9OFCXMYELWyPV4bGa2cfWFseYisnMZVpY4LSRIKXJy1uEPrI55qf44xuoNE+uO7DMf3+Otf+iIzBr587TlenM/ou6a0NBFOnn2aK89c5uMHp7x9916tjI5ILGHpVncYMkYblQttR4yOMRKkVKbzNHCcBhpVnm73CvyWJ9FshayPf+aArPbfPEJQTKymexmNXdA5TYj0eUUWL2gPYSx8BaFfk+7c5Weee56DObw0m/PsbE4vhpoQg3P3YMFho9iw5p1bJeGycz/HySHjKYFlutBw1M5xN8wzSSCp0ufM+Zhomkh2L12hhCdSNADRfgTi8GGjFDjq2bjUdsxRFCM5PBjWJG3oC+NRpjguBIlYFPr1GgIsZy2DZZIX6Gwo63HAk8OYC5FRQY3VvCTiYCNHoWXRzenISKXp0cB6TBz3K5IEQmgIFZZbYVZqc/U4Q/hnUWJbxmXjQjWWshPGxGE7o4tC0jIn7FOgD5FhMwUqNNiohgWlm3fst8pMGmYSCFIIVFXhYDZnFRU9Psey4ZV7VKuQWxzPiUVsOGoilre0e+kYIudpgBjIKNEclYBOMBnBRR/3gCcNjL1mG5lqrU+GcBqDC7GBKKiMjBY4HjJJEoNEXEpTFBxCBg2FLl8Dv/X6d2ls5PTzn+P4ylXSmHGDZh749g/e5K179znuGtp2xrmWyXIUJYtzoJGnu5aIk3NCDCRAP2ZO08gyOLSx0GJWaTsvzZZQUKHt6BCeYADfAITN4h/JB7ihltlvOwSndVi5ctwvGRuBoDQIIZcYjnjN1g4W+MO332U4vc8L166yf+Ep+mFEzOi047sffMDvvfEWT73wGS48/yLZKsla+4MDCVzpFgy5rzXfQSOrNPIg9WSJhBrrUmuZUFp2QTeY/TEPEJVPlAyU+3gtJZlWjSgJ8hpVZUAYyHhURAKYl1orhknGtUDcvlG8bZgRaPecdQrcH1PBAShdn6FtObxwmXZxhKI0pgw1+qJBEie7VfzhJIzBMufBS/WSsBkwl7pvD6U9/wRBRCzARx6StBSv9+2sTwV146nZnIV3BC+J6+7ylCWCaUswBXNyA1mNpDCEhkET7cUj9g73OX33A5rQ8dp3Xue3/+C7BVBRxBCLq1e5+vLLrLRlnYdSBk3pBVKolVus1OqgnCfj9mqFSYNKA6YbCr90zbIjwJiUKIb6J4WATFObhEhGKuZXgZAyYiOdL5h5pAd6FXoCSQIucZNh3SEKNOPAwdBjmnE6LLQF9WlmLYJYqNm5oDtvWpp5R0pCKwOQy1Q497RDIuSMuLImoNKyUlhrIkpTgO9GU+Qb2gzfLd/+sDZpEwJmaPCHQl2k0MkDCRHlynyvTGKAtWfuLpcMMTBqA7XPnwiKMGaen12gaffhJWGY7/G9j+/zR7dusf/cC5BGhuhEutpEJfZwxthg2bG7J9y/83/41b/6ixy08BfawFefvcYVWeNmnI3G8fqMMQRU4iZTWfVzrXnALVUafmLqt4NZq2+qQUSNOoXYcDzZHfMy8Gxw5sEJ4gySWQksXcjmEHYqBdty1TXO0x74VOf4wvi4zTQkuvmcNs85DolRYjG2DXRJiGq0OrD2nnE847MHHU/NlBeawE8sOvoxc+bGisyIYR4KHVZ3e5JdmRuNG+0midUmaDcD7EzvIlLb2to45CpvmTWRC80MJREkMQC3zs/otSVrKGjPBamsqABJSqkJZhykxF977hp7IXDJI89dvIDHhiYIr735Lu+c9nSx5fTDjzi5e4e//Uu/xE9+9kXsMyOx/zx/4+oVLs1bOk+klLi7zvTWk1R3hqy7cjvHxWhD4OlmTrSEim3KemGyddPFeuUPoxCKKElKrVQv46ToziKCJSOhZGkYvGH0ypxtXG/bPEkdmUmlp5/uWg5Cw7V4zMdjTw4droEYlVxHZTYmPC1ZaOIgKGOX2c9rrnYNz3YzxrRiJU5CGCXsiBEfQXXuhJyYkdnrmprTplygG0Q5dc5a28OI61bOIhMtLWAJtUjKwr3lmiQjplJLjD80qAw19agDyVi0kVnX8OBkxXEz0rVzXn6m4/v3zhl9Z0giThAQImLQj0s+pYmf/dSzzBUGG+lT5v44MIhCKPC6TNe3ecvc6aJwKSzoyGTNZZS/wxEUc1WYvVMXdVfDV6a7XgRMIiSJJO1YOaxEsaoDmoRLJjulM+c6IEnMFeaNMuKcZWchkWdmDZ0kRHwzzwuVBzRTYjdnb9bxqXaPzx1eoQ1KFmMtsMpGruh+8mF3yGbkbEhOaBqZd5HYhM3gunSvsmmmyr7LRm6DBaI8AQgjyujOvVVPRsmxKenCfYsPdwZ2LuCauKANi7YhpZHjlBmDVJACpFSHIgGxCF4QXRgdaxpef+993rl1iztXjtCQearrOAgNa5QcIh50c3+f9AQOnSqzoMwpIbDJ/L4phg/pDacJ8yTOiOzCxKJ/AGDtznoYyKp4aGuN2ZbTKWkWgyXMR/bajv0w48bZivOUsRhREVJl9R1FPVRZpNVddGKMvPHW29y7dw/50s/zzNPP8LmnZniMJDNEeQiaW22SmjGxN59zOGtpLKFeJDTFQyJ4rgvezRVWFillWBx98qfdYYeAq+ISdpiiJzWMTkPiMEakaVn1Aw/USapYW69mmVmAJrQV21vtO2r1VWcclnzpL36e5y89zcFex3lIvHe+5MPzMy40kU/vH2ye0SnNTlTlqa6jU6GxDFZ6mVWfOBszM8kcdS0iuzN2f2Q4rSUEJoWGAioFb4uX6Yv4oxhadlSiGc3G4d6MKMqN9cBp9g3N5DaSGLkgMxYhQACXMlrLlWxVEWTMvPTsNX7u8y9xdn5GTpm765FhXPPp/RlBL+Bj3ux/kxOL2HGwt0AtFTarLITRlOPUMwTnQOdAquS41wlmqJy2VyRYO8BdWYpNff8jQuYagQVbZ2fRtDSNc9YPSG18ogpiTpOdLkYUYREEPNVGRjeDTFzI7kjb8v33PuDOyQk5ZaLBT332J+japvDQXkUR5syi0GpkIVQDG4HAaDDkgTWOREFrYyZsJ8pMjVKFjapGtAnFbZJGrDT3jrR1Q4M5WEaToWbsLTqCBI6Pzxk042EaTDiNGRebllYaTIRVHiAXMbSFcvGgSgoBn895/Z33yG9m8JEwrnn++Wu0sxlZwcRQEiLGXjvnqJ2hlispIqQQWSbneD0yxsINBg/04jTmJT9sVAVSJhOaKw7AcbON/kKore2Ocsd3iJLGncuLOQF4sFyxVkhtwLQpBhsGLjQNh02LTro9F5yAaNyIgVWKFmf/uWdLYlKl00B/5y7nN9+nEcHcwATNcNTOWASho1DwmCOh4XTVc2JrskZSjHUq7JwGWJ+tmKfMMwctKoXmxw2TKre12g1OYfCQln+r69weYMiG5Mw8RARltLFGVSw6gTovmAF7OtHRpQ4WRZcVMOKFdR6B0MwR0UKboeSmI/l28lyYpcR+aDkUJdV5oNXR3CjC2susqsB+2YgthkJzkwjlPI4UHZNtMAjEwppo7Z8nJrYiiSp1EReiOQezGWYtt/olQsOoARcvcWyJg7ZhJnP2yKil2goL58PAvdSX0wBTf66KhAC5ZhYXTAUk00jVFrswQ7g6m9N4JlXNhwXhNI2cn/ckj0U1Nk2Ya0vrFS1aUI77kT5JWW0dnhjKMKQbcZci0mlYSeHjqIIEp0hi9toOs8CN055RMxYKvGySE5JzOAvstREzwxixEBAahn5klcG1xYhYPyDLhDTCaBkJSsZIoox9z2q1ZpSiTG0c9tsWH/qCUsXJKqw8cJLH2hg9PsyR2uCNAvdtBKnhYdOkSOhicyWKSxY8O6iYl3m7CaMYWQc6VxaxJcjIyfqsAIxQJG3BoEE4aCMxOC0ZUkYUBoST84RroLcMoSUaLDXx2SsXubifCUFxL/ofTFCF8bBlfekCi6YBL+U5Z6vSWmedEivPrNyxsJ39PZHa1+n/hTIOs1RmBCKGQxLtY8h+dHBhFk5OjrdChdAQxEne06Bcni+wnPjo7IS1jqjGyrgWbd6FdkYn4D4Wb1FHrWPVr1lKQmWA2CF5wHzN544WxKeasiM+9SETn/cUoi9i/ZpxWCOxxUPVD2rL+XrkeByQpkWq+z+uVtnVHEwzXyXS0Cu0bWxmixm2PF3HZ2az38ySL3zUha9+PNKIKG8c3+XZELm6t0/vA3dXp4hBDrHI4Sr+V3dGd+4vz3c0pyWOk4wMgTKq9oaZCZ8+OuAKRjQlelGUZh832mDzLdiVbobTclECd5ZnpSKIMrhCbNgIxoytJrGmsA1BUwekjRr31mtunfWue41clfQ/j/JwdmF/8YNN6PzGe++9/lHc/9nleGbDuNaXun3+0uXLDNbjdYTlGlGvguid4xduY5nGbqRCVQsopVpEL1nbWy1gyHx7AoTaIWopl2qOq5LdcCJmglne6IzFFdFSQt2tJr9HtOm+HfGKO50qb5094Hfvn9tTs6g/PZz/3Fde/unvAsRvXr8eX3ntNVtbvhelyZFoogfae+Dd9ZpchYfBnOBD1eTv4GPxbROyESoVDZD7UBDXpANay3b2MD1rHYBMB+FsIlfNd2b7cXuwqB692fSl6hvGxyd2a+fsUsxOVOFOdm/jzALGsYbF1159NfyTr31NIoB/61v+n958o9+73IXhzoOgrtwbMnfvLsukx72CFd+ZENfxQz0I4Sgi0/E3q7R6lc5UsQUWtjFfDakbpO5beeem87RHlKc7db4abKNJ1W1DN/mnyZYhDtLIfjuLOovk1VJ+4+tfz19zD/Gnb992QD7dtL+b+7PF5Vl4/t3V+MKKDmqzEjYy1p2hSZ2zTUIJ1yJYLJWzMDdhEoTRlGwsbGjrQGA7f6qKk9qAaVWFbpsWf2yo4TsnGTajS3nkVJR4JbxEL47jvac1vRNdu6OwfwbwtScdS/hfy5O/8vtny9++uxI0PH5YgY0SSx+aM3kVUz7hxFPFV7LVEk4sykOHK+p7VeHlCKoPK8rZaBfkiWdt5DEjlSm2tYGjkzu/849e/slfFBGS2eYI72Ywcv369fjaa6/Z7fOTW4v1+H1PueBOn3buYevL5kTg9Mo/wjFl3Tmm8KQjvQUqa5A5Ip6zr8s0Wh6Z7+9c65GDcD7lAABNCOR9nX9q1sZjA/nmN74hIht15idsmrs+6Yzd/8fXrN67/390vWsrCHN4/1sgv3Z6egng8PDw9v8FSmxMeSiPDLcAAAAASUVORK5CYII=",
                bgl = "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",
            }
            for key, b64 in pairs(data) do
                local asset = load("icon_" .. key .. "_v1.png", b64)
                if asset then Window:SetIcon(key, asset) end
            end
        end)
        while alive() do
            pcall(function()
                if Window.Closed then return end
                local px, py = getPlayerTile()
                local sec = math.floor(os.clock() - t0)
                local gems = Stats.gemsNow and Stats.gemsNow() or nil
                Window:SetStatus({
                    Pos = px and string.format("Pos: (%d, %d)", px, py) or "Pos: (-, -)",
                    Status = Auto.Move.Status or "Idle",
                    Session = string.format("%02d:%02d:%02d", sec // 3600, sec % 3600 // 60, sec % 60),
                    Gems = gems,
                    WL = invCount(242),
                    DL = invCount(1796),
                    BGL = invCount(7188),
                })
            end)
            task.wait(0.5)
        end
    end)
end



-- Tutup semua tab (di semua kategori) setiap baru masuk world
task.spawn(function()
    local last
    task.wait(3) -- tunggu semua tab selesai dibuat
    while alive() do
        local name = ""
        pcall(function()
            if type(Guard.worldName) == "function" then name = tostring(Guard.worldName() or "") end
        end)
        if name ~= "" and name ~= last then
            for _, tab in pairs(UI.Tabs) do
                pcall(function() tab:SetOpen(false) end)
            end
            pcall(function()
                for _, tab in ipairs(Window.TabList) do tab:SetOpen(false) end
            end)
            -- masuk game / world / rejoin / reconnect: menu ditutup, buka lewat tombol
            pcall(function() if not Window.Closed then Window:Close() end end)
        end
        last = name
        task.wait(1)
    end
end)

pcall(function() if not Window.Closed then Window:Close() end end) -- menu tertutup saat script baru jalan
-- Kontrol koneksi dan unload milik core, dengan UI yang sama.
safe(function()
    local proxyTab = UI.Tabs["Perintah Chat"]
    local ctl = box(proxyTab, "Koneksi", false)
    ctl:Button({
        Title = "Hubungkan ke game",
        Desc = "Pakai setelah pindah world",
        Callback = function()
            UI.later("reconnect", function() reconnect("Koneksi") end)
        end,
    })
    ctl:Button({
        Title = "Unload script",
        Desc = "Matikan semua fitur & hapus menu. Execute lagi untuk memakai kembali",
        Callback = function()
            pcall(notify, "SlowBox", "Script di-unload", 2)
            task.spawn(function()
                task.wait(0.2)
                if Session.Unload then Session.Unload() end
            end)
        end,
    })
end)
Session.InitStep = "siap"
Session.Ready = true
print("[SlowBox] Menu siap (build " .. Session.Build .. ")")
