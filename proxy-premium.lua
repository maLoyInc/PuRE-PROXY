-- PuRE-PROXY / Premium Core
-- Core dan UI kalkulator lokal. Tempel sebagai LocalScript di StarterPlayerScripts,
-- atau require sebagai ModuleScript dan panggil Proxy.mount(playerGui).
-- Semua angka berasal dari input pemanggil; modul ini tidak mengakses game,
-- inventori, jaringan, executor, atau melakukan aksi pada pemain/barang.
-- Kompatibel dengan Lua dan Luau.

local Proxy = { Version = "0.2.0" }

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

-- ==============================================================
-- PREMIUM UI: Roblox Studio / PlayerGui resmi, tanpa executor.
-- UI hanya memberi input manual ke fungsi kalkulator di atas.
-- ==============================================================

function Proxy.mount(playerGui)
    assert(typeof(playerGui) == "Instance" and playerGui:IsA("PlayerGui"),
        "Proxy.mount membutuhkan PlayerGui milik pemain lokal")

    local existing = playerGui:FindFirstChild("PuREProxyPremium")
    if existing and existing:IsA("ScreenGui") then existing:Destroy() end

    local C = {
        window = Color3.fromRGB(15, 16, 20),
        panel = Color3.fromRGB(23, 25, 30),
        field = Color3.fromRGB(30, 32, 39),
        border = Color3.fromRGB(48, 51, 59),
        accent = Color3.fromRGB(225, 183, 107),
        accentDark = Color3.fromRGB(55, 44, 29),
        text = Color3.fromRGB(245, 243, 239),
        muted = Color3.fromRGB(165, 169, 180),
        error = Color3.fromRGB(255, 148, 132),
        ink = Color3.fromRGB(29, 24, 16),
    }

    local function new(className, parent, properties)
        local object = Instance.new(className)
        for key, value in pairs(properties or {}) do object[key] = value end
        object.Parent = parent
        return object
    end

    local function round(parent, radius)
        return new("UICorner", parent, { CornerRadius = UDim.new(0, radius or 10) })
    end

    local function outline(parent, color)
        return new("UIStroke", parent, {
            Thickness = 1, Color = color or C.border,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        })
    end

    local function padding(parent, x, y)
        return new("UIPadding", parent, {
            PaddingLeft = UDim.new(0, x), PaddingRight = UDim.new(0, x),
            PaddingTop = UDim.new(0, y), PaddingBottom = UDim.new(0, y),
        })
    end

    local function list(parent, gap)
        return new("UIListLayout", parent, {
            FillDirection = Enum.FillDirection.Vertical,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, gap or 10),
        })
    end

    local function label(parent, props)
        local defaults = {
            BackgroundTransparency = 1, Font = Enum.Font.Gotham,
            TextColor3 = C.text, TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            BorderSizePixel = 0,
        }
        for key, value in pairs(props or {}) do defaults[key] = value end
        return new("TextLabel", parent, defaults)
    end

    local function button(parent, props)
        local defaults = {
            AutoButtonColor = true, BorderSizePixel = 0,
            BackgroundColor3 = C.panel, TextColor3 = C.text,
            Font = Enum.Font.GothamBold, TextSize = 14,
        }
        for key, value in pairs(props or {}) do defaults[key] = value end
        local b = new("TextButton", parent, defaults)
        round(b, 9)
        return b
    end

    local gui = new("ScreenGui", playerGui, {
        Name = "PuREProxyPremium", ResetOnSpawn = false,
        IgnoreGuiInset = false, DisplayOrder = 20,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    })

    local shell = new("Frame", gui, {
        Name = "Dashboard", AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(0.94, 0, 0.88, 0),
        BackgroundColor3 = C.window, BorderSizePixel = 0,
        ClipsDescendants = true,
    })
    new("UISizeConstraint", shell, { MaxSize = Vector2.new(720, 620) })
    round(shell, 16)
    outline(shell)

    local logo = new("Frame", shell, {
        Position = UDim2.fromOffset(16, 16), Size = UDim2.fromOffset(40, 40),
        BackgroundColor3 = C.accentDark, BorderSizePixel = 0,
    })
    round(logo, 11)
    label(logo, {
        Size = UDim2.fromScale(1, 1), Text = "P", TextSize = 24,
        Font = Enum.Font.GothamBold, TextColor3 = C.accent,
        TextXAlignment = Enum.TextXAlignment.Center,
    })
    label(shell, {
        Position = UDim2.fromOffset(67, 15), Size = UDim2.new(1, -124, 0, 23),
        Text = "PuRE PROXY", TextSize = 19, Font = Enum.Font.GothamBold,
    })
    label(shell, {
        Position = UDim2.fromOffset(67, 39), Size = UDim2.new(1, -124, 0, 16),
        Text = "Premium  /  Kalkulator lokal", TextColor3 = C.muted, TextSize = 11,
        TextTruncate = Enum.TextTruncate.AtEnd,
    })

    local minimize = button(shell, {
        Name = "Minimize", Text = "-", TextSize = 22,
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -16, 0, 16), Size = UDim2.fromOffset(40, 40),
    })
    outline(minimize)
    local reopen = button(gui, {
        Name = "OpenDashboard", Text = "PuRE  •  Buka",
        Visible = false, Size = UDim2.fromOffset(138, 42),
        Position = UDim2.fromOffset(12, 55),
        BackgroundColor3 = C.accent, TextColor3 = C.ink,
    })
    minimize.Activated:Connect(function()
        shell.Visible, reopen.Visible = false, true
    end)
    reopen.Activated:Connect(function()
        shell.Visible, reopen.Visible = true, false
    end)

    local tabStrip = new("Frame", shell, {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(16, 72),
        Size = UDim2.new(1, -32, 0, 39),
    })
    new("UIGridLayout", tabStrip, {
        CellSize = UDim2.new(0.25, -5, 1, 0),
        CellPadding = UDim2.fromOffset(6, 0),
        SortOrder = Enum.SortOrder.LayoutOrder,
        FillDirectionMaxCells = 4,
    })

    local body = new("Frame", shell, {
        Name = "Content", BackgroundTransparency = 1,
        Position = UDim2.fromOffset(16, 124),
        Size = UDim2.new(1, -32, 1, -140),
    })

    local tabs, pages = {}, {}

    local function makePage(key, title, description, order)
        local tab = button(tabStrip, {
            Name = key .. "Tab", Text = title, LayoutOrder = order,
            TextSize = 12,
        })
        local page = new("ScrollingFrame", body, {
            Name = key .. "Page", Visible = false,
            BackgroundTransparency = 1, BorderSizePixel = 0,
            Size = UDim2.fromScale(1, 1),
            CanvasSize = UDim2.fromOffset(0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ScrollingDirection = Enum.ScrollingDirection.Y,
            ScrollBarThickness = 4, ScrollBarImageColor3 = C.accent,
            ElasticBehavior = Enum.ElasticBehavior.WhenScrollable,
        })
        padding(page, 4, 2)
        list(page, 10)
        label(page, {
            Text = title, TextSize = 23, Font = Enum.Font.GothamBold,
            Size = UDim2.new(1, -8, 0, 29), LayoutOrder = 1,
        })
        label(page, {
            Text = description, TextSize = 13, TextColor3 = C.muted,
            TextWrapped = true, Size = UDim2.new(1, -8, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = 2,
        })
        tabs[key], pages[key] = tab, page
        return page
    end

    local function field(parent, key, title, placeholder, value, order)
        local wrap = new("Frame", parent, {
            Name = key .. "Field", Size = UDim2.new(1, -8, 0, 67),
            BackgroundTransparency = 1, LayoutOrder = order,
        })
        label(wrap, {
            Text = title, TextSize = 12, TextColor3 = C.muted,
            Size = UDim2.new(1, 0, 0, 19),
        })
        local box = new("TextBox", wrap, {
            Name = key, Text = value or "", PlaceholderText = placeholder,
            Position = UDim2.fromOffset(0, 23), Size = UDim2.new(1, 0, 0, 42),
            BackgroundColor3 = C.field, TextColor3 = C.text,
            PlaceholderColor3 = C.muted, BorderSizePixel = 0,
            Font = Enum.Font.Gotham, TextSize = 15,
            TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false,
            MultiLine = false,
        })
        padding(box, 13, 0)
        round(box, 8)
        local stroke = outline(box)
        box.Focused:Connect(function() stroke.Color = C.accent end)
        box.FocusLost:Connect(function() stroke.Color = C.border end)
        return box
    end

    local function action(parent, title, order, callback)
        local b = button(parent, {
            Name = "Calculate", Size = UDim2.new(1, -8, 0, 43),
            BackgroundColor3 = C.accent, TextColor3 = C.ink,
            Text = title, LayoutOrder = order,
        })
        b.Activated:Connect(callback)
        return b
    end

    local function result(parent, order)
        local card = new("Frame", parent, {
            Name = "Result", Size = UDim2.new(1, -8, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order,
            BackgroundColor3 = C.panel, BorderSizePixel = 0,
        })
        round(card, 11)
        outline(card)
        padding(card, 14, 13)
        list(card, 7)
        label(card, {
            Text = "HASIL", TextColor3 = C.muted, TextSize = 11,
            Font = Enum.Font.GothamBold, LayoutOrder = 1,
            Size = UDim2.new(1, 0, 0, 16),
        })
        local display = label(card, {
            Name = "ResultText", Text = "Belum ada perhitungan.",
            TextColor3 = C.muted, TextWrapped = true, TextSize = 17,
            Font = Enum.Font.GothamBold, LayoutOrder = 2,
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        })
        return function(value, err)
            display.Text = value or err or "Input tidak valid."
            display.TextColor3 = value and C.accent or C.error
        end
    end

    local balancePage = makePage("Balance", "Balance", "Masukkan jumlah lock secara manual.", 1)
    local wl = field(balancePage, "WL", "World Lock (WL)", "0", "0", 3)
    local dl = field(balancePage, "DL", "Diamond Lock (DL)", "0", "0", 4)
    local bgl = field(balancePage, "BGL", "Blue Gem Lock (BGL)", "0", "0", 5)
    local updateBalance = result(balancePage, 7)
    action(balancePage, "Hitung saldo", 6, function()
        local value, err = Proxy.balance(wl.Text, dl.Text, bgl.Text)
        if not value then updateBalance(nil, err); return end
        updateBalance(("Total: %s WL\nBGL %s  |  DL %s  |  WL %s"):format(
            groupNumber(value.total), groupNumber(value.bgl),
            groupNumber(value.dl), groupNumber(value.wl)
        ))
    end)

    local remePage = makePage("Reme", "REME", "Hitung nilai REME dari angka yang kamu masukkan.", 2)
    local remeInput = field(remePage, "Number", "Angka", "Contoh: 38", "", 3)
    local updateReme = result(remePage, 5)
    action(remePage, "Hitung REME", 4, function()
        local n, err = Proxy.reme(remeInput.Text)
        updateReme(n ~= nil and ("REME: " .. tostring(n)) or nil, err)
    end)

    local potPage = makePage("Pot", "Pot & Tax", "Perkirakan pembagian pot dan sisa pembayaran dalam WL.", 3)
    local pot = field(potPage, "Pot", "Total pot (WL)", "0", "0", 3)
    local tax = field(potPage, "Tax", "Tax (%)", "Contoh: 10,5", "10", 4)
    local paid = field(potPage, "Paid", "Sudah dibayar (WL)", "0", "0", 5)
    local updatePot = result(potPage, 7)
    action(potPage, "Hitung pembagian", 6, function()
        local value, err = Proxy.payout(pot.Text, tax.Text, paid.Text)
        updatePot(value and payoutText(value) or nil, err)
    end)

    local cmdPage = makePage("Command", "Perintah", "Perintah kalkulator lokal, bukan chat game.", 4)
    local guide = label(cmdPage, {
        Text = "/balance 5 2 1\n/reme 38\n/tax 10,5%\n/pot 101 10 50",
        TextColor3 = C.muted, TextSize = 13, TextWrapped = true,
        Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        LayoutOrder = 3,
    })
    guide.Font = Enum.Font.Code
    local cmdInput = field(cmdPage, "Command", "Perintah", "/reme 38", "", 4)
    local updateCommand = result(cmdPage, 6)
    action(cmdPage, "Jalankan kalkulasi", 5, function()
        updateCommand(Proxy.runCommand(cmdInput.Text))
    end)

    local function selectTab(key)
        for name, tab in pairs(tabs) do
            local active = name == key
            tab.BackgroundColor3 = active and C.accentDark or C.panel
            tab.TextColor3 = active and C.accent or C.muted
            pages[name].Visible = active
        end
    end
    for key, tab in pairs(tabs) do
        local selected = key
        tab.Activated:Connect(function() selectTab(selected) end)
    end
    selectTab("Balance")
    return gui
end

-- LocalScript di StarterPlayerScripts langsung menampilkan dashboard.
-- Jika digunakan sebagai ModuleScript, panggil mount() secara eksplisit.
if script and script:IsA("LocalScript") then
    local player = game:GetService("Players").LocalPlayer
    if player then Proxy.mount(player:WaitForChild("PlayerGui")) end
end

return Proxy
