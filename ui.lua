-- PuRE-PROXY UI (loaded only when a command needs it).
local UI = {}
local function groupNumber(n)
    local digits = ("%.0f"):format(n)
    local grouped = digits:reverse():gsub("(%d%d%d)", "%1."):reverse()
    return (grouped:gsub("^%.", ""))
end
local function payoutText(value)
    return ("Dibayar: %s WL\nTax: %s WL\nSisa pembayaran: %s WL"):format(
        groupNumber(value.pay),groupNumber(value.cut),groupNumber(value.due))
end
function UI.mount(playerGui, Proxy, initialTab)
    assert(typeof(playerGui) == "Instance" and playerGui:IsA("PlayerGui"),
        "Proxy.mount membutuhkan PlayerGui milik pemain lokal")

    local existing = playerGui:FindFirstChild("PuREProxyPremium")
    if existing and existing:IsA("ScreenGui") then existing:Destroy() end

    local C = {
        window = Color3.fromRGB(32, 34, 37),
        sidebar = Color3.fromRGB(43, 45, 50),
        channel = Color3.fromRGB(52, 55, 61),
        panel = Color3.fromRGB(41, 43, 47),
        field = Color3.fromRGB(32, 34, 37),
        border = Color3.fromRGB(66, 69, 74),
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

    -- Referensi layout SlowBox: rail kategori, sidebar channel,
    -- header konten dan status bar. Versi kecil berubah menjadi nav horizontal.
    local shell = new("Frame", gui, {
        Name = "Dashboard", AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(0.95, 0, 0.87, 0),
        BackgroundColor3 = C.channel, BorderSizePixel = 0,
        ClipsDescendants = true,
    })
    new("UISizeConstraint", shell, { MaxSize = Vector2.new(760, 560) })
    round(shell, 10)
    outline(shell)

    local rail = new("Frame", shell, {
        Name = "Rail", BackgroundColor3 = C.window, BorderSizePixel = 0,
    })
    local logo = new("Frame", rail, {
        Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(40, 40),
        BackgroundColor3 = C.accent, BorderSizePixel = 0,
    })
    round(logo, 13)
    label(logo, {
        Size = UDim2.fromScale(1, 1), Text = "P", TextSize = 24,
        Font = Enum.Font.GothamBold, TextColor3 = C.ink,
        TextXAlignment = Enum.TextXAlignment.Center,
    })
    local marker = new("Frame", rail, {
        Position = UDim2.fromOffset(0, 75), Size = UDim2.fromOffset(3, 26),
        BackgroundColor3 = C.accent, BorderSizePixel = 0,
    })
    round(marker, 2)
    local selectedCategory = new("Frame", rail, {
        Position = UDim2.fromOffset(10, 68), Size = UDim2.fromOffset(40, 40),
        BackgroundColor3 = C.accentDark, BorderSizePixel = 0,
    })
    round(selectedCategory, 12)
    label(selectedCategory, {
        Size = UDim2.fromScale(1, 1), Text = "P", TextSize = 16,
        Font = Enum.Font.GothamBold, TextColor3 = C.accent,
        TextXAlignment = Enum.TextXAlignment.Center,
    })
    label(rail, {
        Position = UDim2.fromOffset(0, 111), Size = UDim2.new(1, 0, 0, 16),
        Text = "PROXY", TextSize = 9, TextColor3 = C.accent,
        Font = Enum.Font.GothamBold, TextXAlignment = Enum.TextXAlignment.Center,
    })

    local sidebar = new("Frame", shell, {
        Name = "Sidebar", BackgroundColor3 = C.sidebar, BorderSizePixel = 0,
    })
    label(sidebar, {
        Position = UDim2.fromOffset(14, 10), Size = UDim2.new(1, -28, 0, 21),
        Text = "PuRE PROXY", TextSize = 16, Font = Enum.Font.GothamBold,
    })
    label(sidebar, {
        Position = UDim2.fromOffset(14, 33), Size = UDim2.new(1, -28, 0, 16),
        Text = "PREMIUM", TextSize = 10, TextColor3 = C.accent,
        Font = Enum.Font.GothamBold,
    })
    local sectionTitle = label(sidebar, {
        Position = UDim2.fromOffset(14, 69), Size = UDim2.new(1, -28, 0, 18),
        Text = "KALKULATOR", TextSize = 10, TextColor3 = C.muted,
        Font = Enum.Font.GothamBold,
    })
    local tabStrip = new("Frame", sidebar, { BackgroundTransparency = 1 })
    local tabGrid = new("UIGridLayout", tabStrip, {
        SortOrder = Enum.SortOrder.LayoutOrder,
    })

    local channel = new("Frame", shell, {
        Name = "Channel", BackgroundColor3 = C.channel, BorderSizePixel = 0,
    })
    local header = new("Frame", channel, {
        Name = "ChannelHeader", BackgroundColor3 = C.panel,
        BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 48),
    })
    local channelTitle = label(header, {
        Position = UDim2.fromOffset(14, 0), Size = UDim2.new(1, -62, 1, 0),
        Text = "# Balance", TextSize = 16, Font = Enum.Font.GothamBold,
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    local minimize = button(header, {
        Name = "Minimize", Text = "-", TextSize = 21,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(32, 30),
        BackgroundColor3 = C.window,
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

    local body = new("Frame", channel, {
        Name = "Content", BackgroundTransparency = 1,
        Position = UDim2.fromOffset(10, 58),
        Size = UDim2.new(1, -20, 1, -68),
    })
    local footer = new("Frame", shell, {
        Name = "StatusBar", BackgroundColor3 = C.panel, BorderSizePixel = 0,
        Position = UDim2.new(0, 0, 1, -34), Size = UDim2.new(1, 0, 0, 34),
    })
    label(footer, {
        Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -102, 1, 0),
        Text = "Input manual  •  Lokal", TextSize = 11, TextColor3 = C.muted,
    })
    label(footer, {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0),
        Size = UDim2.fromOffset(82, 34), Text = "v" .. Proxy.Version,
        TextSize = 11, TextColor3 = C.accent, TextXAlignment = Enum.TextXAlignment.Right,
    })

    local tabs, pages = {}, {}

    local function makePage(key, title, description, order)
        local tab = button(tabStrip, {
            Name = key .. "Tab", Text = "#  " .. title, LayoutOrder = order,
            TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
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

    local infoPage = makePage("Info", "Proxy", "Daftar perintah dan status integrasi.", 0)
    for i, item in ipairs(Proxy.help()) do
        local commandRow = new("Frame", infoPage, {
            Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundColor3 = C.panel, BorderSizePixel = 0, LayoutOrder = i+2,
        })
        round(commandRow, 8); padding(commandRow, 10, 9); list(commandRow, 4)
        label(commandRow, {
            Text = item.syntax, TextColor3 = C.accent, Font = Enum.Font.Code,
            TextSize = 13, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y,
            Size = UDim2.new(1, 0, 0, 0), LayoutOrder = 1,
        })
        label(commandRow, {
            Text = item.description .. (item.available and "" or " — perlu integrasi game"),
            TextColor3 = C.muted, TextSize = 12, TextWrapped = true,
            AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0), LayoutOrder = 2,
        })
    end
    local setPage = makePage("Set", "Set", "Preview visual dari katalog pakaian resmi game; tidak mengubah inventori.", 5)
    local search = field(setPage, "Search", "Cari nama / ID", "Nama atau ID clothes", "", 3)
    local filter = field(setPage, "Filter", "Filter: all / limited / rare / limited + rare", "all", "all", 4)
    local id = field(setPage, "ClothesId", "ID atau slot untuk lepas", "ID clothes / shirt", "", 6)
    local updateSet = result(setPage, 10)
    local catalogList = new("Frame",setPage,{
        Name="Catalog",BackgroundTransparency=1,Size=UDim2.new(1,-8,0,0),
        AutomaticSize=Enum.AutomaticSize.Y,LayoutOrder=11,
    })
    list(catalogList,6)
    local entries={}
    local function refreshSet()
        for _,child in ipairs(entries) do child:Destroy() end
        entries={}
        local items=Proxy.listClothes(filter.Text,search.Text)
        if #items==0 then
            entries[1]=label(catalogList,{Text="Tidak ada hasil. Hubungkan katalog game atau ubah filter.",TextColor3=C.muted,TextWrapped=true,AutomaticSize=Enum.AutomaticSize.Y,Size=UDim2.new(1,0,0,0)})
        end
        for i,item in ipairs(items) do
            if i>100 then break end
            local row=button(catalogList,{Text=("%s [%d] • %s%s%s"):format(item.name,item.id,item.slot,item.limited and " • L" or "",item.rare and " • R" or ""),Size=UDim2.new(1,0,0,38),LayoutOrder=i,TextSize=12,TextWrapped=true})
            local picked=item.id
            row.Activated:Connect(function() id.Text=tostring(picked) end)
            entries[#entries+1]=row
        end
    end
    local function showSet(value,err)
        if not value then updateSet(nil,err);return end
        local slots={}
        for slot,asset in pairs(value) do slots[#slots+1]=slot..": "..asset end
        table.sort(slots)
        local state = #slots==0 and "Set kosong" or table.concat(slots," | ")
        if not Proxy.hasPreview() then state=state.." (preview game belum terhubung)" end
        updateSet(state)
    end
    action(setPage,"Cari / refresh",5,refreshSet)
    action(setPage,"Pakai clothes",7,function() showSet(Proxy.wear(id.Text)) end)
    action(setPage,"Lepas clothes",8,function() showSet(Proxy.takeOff(id.Text)) end)
    action(setPage,"Reset clothes",9,function() showSet(Proxy.resetSet()) end)
    refreshSet();showSet(Proxy.getSet())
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

    local potPage = makePage("Pot", "Host", "Atur pot dan tax; kalkulasi payout tanpa memindahkan barang.", 3)
    local pot = field(potPage, "Pot", "Total pot (WL)", "0", "0", 3)
    local tax = field(potPage, "Tax", "Tax (%)", "Contoh: 10,5", "10", 4)
    local paid = field(potPage, "Paid", "Sudah dibayar (WL)", "0", "0", 5)
    local updatePot = result(potPage, 7)
    action(potPage, "Hitung pembagian", 6, function()
        local value, err = Proxy.payout(pot.Text, tax.Text, paid.Text)
        updatePot(value and payoutText(value) or nil, err)
    end)

    local hostStatus = result(potPage, 12)
    local function refreshHost()
        local h = Proxy.hostStatus()
        local parts = {("Pot %s WL | Tax %s%%"):format(groupNumber(h.pot), tostring(h.tax))}
        for _, slot in ipairs({"1","2","save"}) do
            parts[#parts+1] = "Pos "..slot..": "..(h.positions[slot]~=nil and "tersimpan" or "—")
        end
        hostStatus(table.concat(parts,"\n"))
    end
    action(potPage,"Simpan pot dan tax Host",8,function()
        local rate,err = Proxy.parseTax(tax.Text)
        if rate==nil then hostStatus(nil,err);return end
        local h,why = Proxy.setHostPot(pot.Text)
        if not h then hostStatus(nil,why);return end
        Proxy.setHostTax(rate);refreshHost()
    end)
    action(potPage,"Pos 1 — simpan",9,function()
        local ok,err=Proxy.setHostPosition("1");if ok then refreshHost() else hostStatus(nil,err) end
    end)
    action(potPage,"Pos 2 — simpan",10,function()
        local ok,err=Proxy.setHostPosition("2");if ok then refreshHost() else hostStatus(nil,err) end
    end)
    action(potPage,"Pos Save — simpan",11,function()
        local ok,err=Proxy.setHostPosition("save");if ok then refreshHost() else hostStatus(nil,err) end
    end)
    refreshHost()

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
            tab.BackgroundColor3 = active and C.accentDark or C.sidebar
            tab.TextColor3 = active and C.accent or C.muted
            pages[name].Visible = active
            if active then channelTitle.Text = tab.Text end
        end
    end
    for key, tab in pairs(tabs) do
        local selected = key
        tab.Activated:Connect(function() selectTab(selected) end)
    end
    local function reflow()
        local compact = shell.AbsoluteSize.X < 550
        rail.Visible = not compact
        sectionTitle.Visible = not compact
        if compact then
            sidebar.Position = UDim2.fromOffset(0, 0)
            sidebar.Size = UDim2.new(1, 0, 0, 142)
            tabStrip.Position = UDim2.fromOffset(10, 59)
            tabStrip.Size = UDim2.new(1, -20, 0, 74)
            tabGrid.CellSize = UDim2.new(1/3, -4, 0, 34)
            tabGrid.CellPadding = UDim2.fromOffset(5, 5)
            tabGrid.FillDirectionMaxCells = 3
            channel.Position = UDim2.fromOffset(0, 142)
            channel.Size = UDim2.new(1, 0, 1, -176)
        else
            rail.Position = UDim2.fromOffset(0, 0)
            rail.Size = UDim2.new(0, 60, 1, -34)
            sidebar.Position = UDim2.fromOffset(60, 0)
            sidebar.Size = UDim2.new(0, 174, 1, -34)
            tabStrip.Position = UDim2.fromOffset(10, 94)
            tabStrip.Size = UDim2.new(1, -20, 1, -104)
            tabGrid.CellSize = UDim2.new(1, 0, 0, 37)
            tabGrid.CellPadding = UDim2.fromOffset(0, 6)
            tabGrid.FillDirectionMaxCells = 1
            channel.Position = UDim2.fromOffset(234, 0)
            channel.Size = UDim2.new(1, -234, 1, -34)
        end
        for _, tab in pairs(tabs) do
            tab.TextXAlignment = compact and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
            tab.TextSize = compact and 10 or 13
            if not compact and not tab:FindFirstChild("ChannelPadding") then
                local inset = padding(tab, 10, 0)
                inset.Name = "ChannelPadding"
            elseif compact then
                local inset = tab:FindFirstChild("ChannelPadding")
                if inset then inset:Destroy() end
            end
        end
    end
    shell:GetPropertyChangedSignal("AbsoluteSize"):Connect(reflow)
    reflow()
    selectTab(initialTab == "set" and "Set" or "Info")
    return gui
end


function UI.notify(playerGui,message)
    local existing=playerGui:FindFirstChild("PuREProxyNotice")
    if existing then existing:Destroy() end
    local gui=Instance.new("ScreenGui");gui.Name="PuREProxyNotice";gui.ResetOnSpawn=false;gui.DisplayOrder=21
    local box=Instance.new("TextLabel")
    box.AnchorPoint=Vector2.new(0.5,1);box.Position=UDim2.new(0.5,0,1,-24)
    box.Size=UDim2.new(0.85,0,0,80);box.BackgroundColor3=Color3.fromRGB(32,34,37)
    box.TextColor3=Color3.fromRGB(245,243,239);box.TextSize=15;box.Font=Enum.Font.Gotham
    box.TextWrapped=true;box.Text=tostring(message);box.Parent=gui
    local limit=Instance.new("UISizeConstraint");limit.MaxSize=Vector2.new(500,80);limit.Parent=box
    local corner=Instance.new("UICorner");corner.CornerRadius=UDim.new(0,10);corner.Parent=box
    gui.Parent=playerGui
    task.delay(5,function() if gui.Parent then gui:Destroy() end end)
end
return UI

