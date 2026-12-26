--!nocheck
--[[
    ============================================================
    🌀 Vacuum Cleaner Simulator: Cyber Cleaning
    UGC Mission Hub  ·  UI: WindUI  ·  Developer: IPUY
    ============================================================
    Fitur:
      • Satu tab per item UGC (saat ini: C0RRUPTED)
      • Checklist misi live (rebirth / locator / core) dari state server
      • Auto Mission: beli locator, rebirth, klaim sesuai kondisi
      • Auto Farm: kumpulkan cube + auto deposit
      • Auto Break: hancurkan Wall/Monolith/Shielded di zona 2-4
      • Anti AFK: input otomatis saat idle (aman untuk PC & mobile)
    Tidak ada fitur "instant selesai" — semua mengikuti state server.
]]

-- ============================================================
-- Kompatibilitas executor (PC & mobile)
-- ============================================================
if type(getgenv) ~= "function" then
    getgenv = function()
        return _G
    end
end
if type(gethui) ~= "function" then
    gethui = function()
        local ok, cg = pcall(function() return game:GetService("CoreGui") end)
        return ok and cg or game:GetService("Players").LocalPlayer:FindFirstChild("PlayerGui")
    end
end

local RS = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local LP = Players.LocalPlayer
local VirtualUser = game:GetService("VirtualUser")

-- ============================================================
-- Reload guard (biar script lama mati saat di-reload)
-- ============================================================
local G = getgenv()
if G.IPUY_HUB_STOP then pcall(G.IPUY_HUB_STOP) end
if G.IPUY_HUB_CONN then pcall(function() G.IPUY_HUB_CONN:Disconnect() end) end
if G.IPUY_HUB_AIM_CONN then pcall(function() G.IPUY_HUB_AIM_CONN:Disconnect() end) end
if G.IPUY_AIM_BIND then pcall(function() game:GetService("RunService"):UnbindFromRenderStep(G.IPUY_AIM_BIND) end) end
pcall(function()
    local cam = workspace.CurrentCamera
    if cam and cam.CameraType == Enum.CameraType.Scriptable then
        cam.CameraType = Enum.CameraType.Custom
    end
end)
local token = { cancelled = false }
G.IPUY_HUB_TOKEN = token
G.IPUY_HUB_STOP = function()
    token.cancelled = true
end
local function alive()
    return not token.cancelled and G.IPUY_HUB_TOKEN == token
end

-- ============================================================
-- Anti-AFK (Roblox disconnect setelah ±20 menit tanpa input)
-- ============================================================
local antiAfkOn = true
local antiAfkConn = nil
local antiAfkPulses = 0
local ANTI_TAG = { "IPUY_ANTI_AFK_v1" }

local function antiAfkPulse()
    if ANTI_TAG[1] ~= "IPUY_ANTI_AFK_v1" then return end
    if not antiAfkOn then return end
    antiAfkPulses = antiAfkPulses + 1
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new())
    end)
end

-- Bersihkan koneksi anti-afk sisa reload sebelumnya (biar tidak menumpuk)
pcall(function()
    for _, c in ipairs(getconnections(LP.Idled)) do
        local fn = c.Function
        if type(fn) == "function" then
            local okU, ups = pcall(debug.getupvalues, fn)
            if okU and type(ups) == "table" then
                for _, v in ipairs(ups) do
                    if type(v) == "table" and rawget(v, 1) == "IPUY_ANTI_AFK_v1" then
                        pcall(function() c:Disconnect() end)
                        break
                    end
                end
            end
        end
    end
end)

local function startAntiAfk()
    if antiAfkConn then return end
    antiAfkConn = LP.Idled:Connect(antiAfkPulse)
    G.IPUY_HUB_CONN = antiAfkConn
end

local function stopAntiAfk()
    if antiAfkConn then
        pcall(function() antiAfkConn:Disconnect() end)
        if G.IPUY_HUB_CONN == antiAfkConn then
            G.IPUY_HUB_CONN = nil
        end
        antiAfkConn = nil
    end
end

startAntiAfk()

-- Bersihkan UI WindUI lama (root + notifications) supaya reload tidak dobel
do
    local ok, hui = pcall(function() return gethui() end)
    if ok and hui then
        for _, d in ipairs(hui:GetChildren()) do
            if tostring(d.Name):sub(1, 6) == "WindUI" then
                pcall(function() d:Destroy() end)
            end
        end
    end
end
G.IPUY_HUB_WINDOW = nil
G.IPUY_WINDUI = nil

-- ============================================================
-- Data game (dibaca dari Balance milik game, fallback konstanta)
-- ============================================================
local UGC_FALLBACK = {
    Key = "ugc1",
    AssetId = 110655063447572,
    Name = "C0RRUPTED",
    LocatorPrice = 40,
    Chance = 0.0005,
    MinZone = 2,
    MaxZone = 4,
}

local Balance = nil
pcall(function()
    local gameFolder = RS:WaitForChild("Game", 10)
    if gameFolder then
        Balance = require(gameFolder:WaitForChild("Balance", 10))
    end
end)

local UGC_LIST = {}
do
    local cfg = Balance and Balance.UGC
    if type(cfg) == "table" and cfg.AssetId then
        UGC_LIST[1] = cfg
    else
        UGC_LIST[1] = UGC_FALLBACK
    end
end

-- ============================================================
-- Net (pakai modul Net milik game supaya sequence valid)
-- ============================================================
local Net = nil
pcall(function()
    local core = RS:WaitForChild("Core", 10)
    if core then
        Net = require(core:WaitForChild("Net", 10))
    end
end)

local function fire(action, value)
    if not Net then return false, "Net tidak tersedia" end
    local payload = { action = action }
    if value ~= nil then payload.value = value end
    local ok, err = pcall(function()
        Net:FireServer("NooAction", payload)
    end)
    return ok, err
end

-- ============================================================
-- Sumber state utama: event NooWorld dari server
-- ============================================================
local SERVER = { state = nil, at = 0 }

pcall(function()
    local events = RS:WaitForChild("AetherNet", 10)
    events = events and events:WaitForChild("Events", 10)
    local ev = events and events:FindFirstChild("NooWorld")
    if not ev then return end
    local conn
    conn = ev.OnClientEvent:Connect(function(a)
        local p = a
        if type(p) == "table" and p.kind == "state" and type(p.state) == "table" then
            SERVER.state = p.state
            SERVER.at = os.clock()
        elseif type(p) == "table" and type(p.ugc) == "table" then
            SERVER.state = p
            SERVER.at = os.clock()
        end
    end)
    G.IPUY_HUB_CONN = conn
end)

-- ============================================================
-- Helper baca state game
-- ============================================================
local function playerGui()
    return LP:FindFirstChild("PlayerGui")
end

-- dipakai juga oleh UI (didefinisikan di bawah, jadi perlu deklarasi awal)
local getHudState, zoneNeed, refreshLiveList

local function getHud()
    local pg = playerGui()
    return pg and pg:FindFirstChild("CyberCleanupHud")
end

local function getContent()
    local hud = getHud()
    if not hud then return nil, nil end
    local sa = hud:FindFirstChild("SafeArea")
    local ov = sa and sa:FindFirstChild("Overlay")
    local card = ov and ov:FindFirstChild("Card")
    return card and card:FindFirstChild("Content"), hud
end

local function findDesc(root, name)
    if not root then return nil end
    for _, d in ipairs(root:GetDescendants()) do
        if d.Name == name then return d end
    end
    return nil
end

local function textOf(inst)
    return inst and inst.Text or ""
end

-- ============================================================
-- Zona yang benar-benar bisa dihisap (MinPull dari Balance)
-- Game menolak cube di zona yang butuh тяга lebih tinggi.
-- ============================================================
local ZONES = nil
local function getZones()
    if ZONES then return ZONES end
    pcall(function()
        local g = RS:FindFirstChild("Game")
        local m = g and g:FindFirstChild("Balance")
        if m then ZONES = require(m).Zones end
    end)
    return ZONES
end

local function getPullPower()
    local hud = getHud()
    local sa = hud and hud:FindFirstChild("SafeArea")
    local hudFrame = sa and sa:FindFirstChild("Hud")
    local tank = hudFrame and hudFrame:FindFirstChild("Tank")
    local cp = tank and tank:FindFirstChild("CurrentPower")
    local lbl = cp and cp:FindFirstChild("Power")
    if lbl and lbl:IsA("TextLabel") then
        local digits = lbl.Text:gsub("[^%d,%.]", ""):gsub(",", ".")
        local n = tonumber(digits)
        if n then return n end
    end
    -- fallback: state HUD game (kalau label belum siap / formatnya berubah)
    local st = getHudState()
    return st and tonumber(st.pull) or nil
end

local function zoneReachable(zoneId)
    local zone = tonumber(zoneId) or 1
    local zones = getZones()
    if not zones then return zone == 1 end
    local z = zones[zone]
    if not z then return true end
    local need = tonumber(z.MinPull) or 0
    if need <= 0 then return true end
    local power = getPullPower()
    if not power then return true end -- тяга belum terbaca: jangan blokir (server tetap yang menilai)
    return power >= need
end

local function highestReachableZone()
    local zones = getZones()
    if not zones then return 1 end
    local power = getPullPower()
    if not power then return 4 end
    local best = 1
    for i, z in ipairs(zones) do
        if power >= (tonumber(z.MinPull) or 0) then best = i end
    end
    return best
end

local function parseNum(str)
    if not str then return 0 end
    str = tostring(str):gsub("%s+", "")
    local mult = 1
    local suffix = str:match("[KkMmBb]$")
    if suffix then
        str = str:sub(1, -2)
        local l = suffix:lower()
        if l == "k" then mult = 1e3
        elseif l == "m" then mult = 1e6
        elseif l == "b" then mult = 1e9 end
    end
    str = str:gsub(",", "."):gsub("[^%d%.%-]", "")
    return (tonumber(str) or 0) * mult
end

local function charParts()
    local c = LP.Character
    local hrp = c and c:FindFirstChild("HumanoidRootPart")
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    return hrp, hum
end

local function zoneOf(hrp)
    if not hrp then return 0 end
    local p = hrp.Position
    local d = math.sqrt(p.X * p.X + p.Z * p.Z)
    if d <= 300 then return 1 end
    if d <= 700 then return 2 end
    if d <= 1200 then return 3 end
    if d <= 1800 then return 4 end
    return 5
end

local function readState()
    local s = { ok = false }
    local content, hud = getContent()

    if content and hud then
    local item = content:FindFirstChild("UgcItem")
    local actionRow = content:FindFirstChild("UgcActionRow")
    local actionBtn = actionRow and actionRow:FindFirstChild("UgcAction")
    local caption = actionBtn and actionBtn:FindFirstChild("Caption")
    local rebirthVal = findDesc(content, "CheckRebirth")
    rebirthVal = rebirthVal and rebirthVal:FindFirstChild("Value")
    local coreVal = findDesc(content, "CheckCore")
    coreVal = coreVal and coreVal:FindFirstChild("Value")

    s.ok = true
    s.name = textOf(item and item:FindFirstChild("Name"))
    s.stockText = textOf(item and item:FindFirstChild("Stock"))
    s.statusText = textOf(item and item:FindFirstChild("Status"))
    s.caption = textOf(caption)
    s.rebirthText = textOf(rebirthVal)
    s.coreText = textOf(coreVal)
    s.rebirths = math.floor(parseNum((s.rebirthText:match("([%d%.]+)"))))
    s.coreDone = parseNum((s.coreText:match("([%d%.]+)"))) >= 1

    local sa = hud:FindFirstChild("SafeArea")
    local hudFrame = sa and sa:FindFirstChild("Hud")
    local worldProgress = hudFrame and hudFrame:FindFirstChild("WorldProgress")
    local tank = hudFrame and hudFrame:FindFirstChild("Tank")
    local beacon = hudFrame and hudFrame:FindFirstChild("BeaconCondition")
    s.percentText = textOf(worldProgress and worldProgress:FindFirstChild("Percent"))
    s.percent = parseNum(s.percentText)
    local unitsText = textOf(tank and tank:FindFirstChild("Units"))
    local cur, cap = unitsText:match("([%d%.]+)%s*/%s*([%d%.]+)")
    s.units = parseNum(cur)
    s.capacity = parseNum(cap)
    s.unitsText = unitsText
    s.remainingText = textOf(beacon and beacon:FindFirstChild("Remaining"))

    local pg = playerGui()
    local wallet = pg and pg:FindFirstChild("NoosphereCurrencyGains")
    local coresRow = findDesc(wallet, "CoresRow")
    local coresLabel = coresRow and coresRow:FindFirstChild("Cores")
    s.cores = math.floor(parseNum(textOf(coresLabel)))

    local hrp = charParts()
    s.zone = zoneOf(hrp)
    s.canRebirth = (s.percent or 0) >= 99.99

    local st, cap2 = s.statusText, s.caption
    s.claimed = st:find("Получено") ~= nil or cap2:find("Получено") ~= nil
    s.soldout = st:find("Тираж закончился") ~= nil or cap2:find("Тираж закончился") ~= nil
    s.closed = st:find("Выдача пока закрыта") ~= nil or cap2:find("Выдача закрыта") ~= nil
    s.available = (not s.closed) and (not s.soldout) and (not s.claimed) and (
        st:find("Предмет бесплатный") ~= nil
        or st:find("Локатор ищет") ~= nil
        or st:find("Ядро UGC найдено") ~= nil
        or cap2:find("Купить Локатор") ~= nil
        or cap2:find("Забрать UGC") ~= nil
        or cap2:find("Ищи Ядро") ~= nil
    )
    s.coreFound = s.coreDone
        or st:find("Ядро UGC найдено") ~= nil
        or cap2:find("Забрать UGC") ~= nil
    s.locator = s.coreFound
        or st:find("Локатор ищет") ~= nil
        or cap2:find("Ищи Ядро") ~= nil
        or cap2:find("Забрать") ~= nil

    s.price = (Balance and Balance.UGC and Balance.UGC.LocatorPrice) or 40
    s.chance = (Balance and Balance.UGC and Balance.UGC.Chance) or 0.0005
    s.ok = true
    end

    -- Overlay state server (paling akurat)
    local st = SERVER.state
    if type(st) == "table" then
        local u = st.ugc
        if type(u) == "table" then
            s.name = u.name or s.name
            s.available = u.available == true
            s.claimed = u.claimed == true
            s.coreFound = u.core == true
            s.locator = u.locator == true
            s.cores = tonumber(u.cores) or s.cores or 0
            s.price = tonumber(u.price) or s.price or 40
            s.remaining = tonumber(u.remaining)
            s.total = tonumber(u.total)
            s.configured = u.configured == true
            s.soldout = (s.remaining ~= nil and s.remaining <= 0)
        end
        s.rebirths = tonumber(st.rebirths) or s.rebirths or 0
        s.percent = tonumber(st.worldPercent) or s.percent or 0
        s.units = tonumber(st.tank) or s.units or 0
        s.capacity = tonumber(st.capacity) or s.capacity or 0
        s.zone = tonumber(st.zone) or s.zone or 0
        s.atBase = st.atBase == true
        s.canDeposit = st.canDeposit == true
        s.cleaned = tonumber(st.cleaned)
        s.totalCubes = tonumber(st.total)
        s.mode = st.mode
        s.suction = st.suction == true
        if s.totalCubes and s.cleaned then
            s.canRebirth = (s.mode == nil or s.mode == "solo")
                and s.totalCubes > 0
                and s.cleaned >= s.totalCubes
        else
            s.canRebirth = (s.percent or 0) >= 99.99
        end
        s.serverState = true
        s.ok = true

        if s.remaining ~= nil then
            s.stockText = ("Sisa: %d / %d"):format(s.remaining, s.total or 0)
        end
        s.percentText = ("%.2f%%"):format(s.percent):gsub("%.", ",")
        s.unitsText = ("%d / %d"):format(math.floor(s.units), math.floor(s.capacity))
        s.closed = (not s.available) and (not s.claimed) and (not s.soldout)
    end

    return s
end

-- ============================================================
-- UI (WindUI)
-- ============================================================
local WindUI
do
    local ok, lib = pcall(function()
        local loaded = loadstring(game:HttpGet("https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"))()
        G.IPUY_WINDUI = loaded
        return loaded
    end)
    if not ok or not lib then
        warn("[IPUY] Gagal memuat WindUI: " .. tostring(lib))
        return
    end
    WindUI = lib
end

pcall(function() WindUI:SetNotificationLower(true) end)

-- Ukuran window menyesuaikan layar (mobile vs PC)
local UIS = game:GetService("UserInputService")
local isTouch = UIS.TouchEnabled and not UIS.KeyboardEnabled
local winSize = isTouch and UDim2.fromOffset(360, 560) or UDim2.fromOffset(680, 500)
local winMin = isTouch and Vector2.new(320, 420) or Vector2.new(600, 420)
local winMax = isTouch and Vector2.new(520, 900) or Vector2.new(1000, 700)

local Window = WindUI:CreateWindow({
    Title = "🌀 Vacuum Cleaner Simulator: Cyber Cleaning",
    Icon = "fan",
    Author = "UGC Mission Hub · by IPUY",
    Folder = "IPUY_UGC_Hub",
    Size = winSize,
    MinSize = winMin,
    MaxSize = winMax,
    Theme = "Dark",
    Acrylic = true,
    Resizable = true,
    ToggleKey = Enum.KeyCode.RightShift,
    User = {
        Enabled = true,
        Anonymous = false,
    },
})
G.IPUY_HUB_WINDOW = Window

local function notify(title, content, icon, duration)
    pcall(function()
        WindUI:Notify({
            Title = title,
            Content = content,
            Icon = icon or "info",
            Duration = duration or 4,
        })
    end)
end

-- helper elemen dengan fallback biar tahan versi WindUI
local function addSection(parent, title, icon)
    local ok, sec = pcall(function()
        return parent:Section({ Title = title, Icon = icon or "list", Opened = true })
    end)
    if ok and sec then
        if sec.Open and sec.Opened == false then
            pcall(function() sec:Open() end)
        end
        return sec
    end
    return parent
end

local function addParagraph(parent, tab, cfg)
    local ok, p = pcall(function() return parent:Paragraph(cfg) end)
    if ok and p then return p end
    local ok2, p2 = pcall(function() return tab:Paragraph(cfg) end)
    return ok2 and p2 or nil
end

local function addButton(parent, tab, cfg)
    local ok, b = pcall(function() return parent:Button(cfg) end)
    if ok and b then return b end
    local ok2, b2 = pcall(function() return tab:Button(cfg) end)
    return ok2 and b2 or nil
end

local function addToggle(parent, tab, cfg)
    local ok, t = pcall(function() return parent:Toggle(cfg) end)
    if ok and t then return t end
    local ok2, t2 = pcall(function() return tab:Toggle(cfg) end)
    return ok2 and t2 or nil
end

-- ============================================================
-- Log tab (global)
-- ============================================================
local LOG_LINES = {}
local logRow

local function log(msg)
    local line = ("[%s] %s"):format(os.date("%H:%M:%S"), msg)
    table.insert(LOG_LINES, 1, line)
    while #LOG_LINES > 10 do
        table.remove(LOG_LINES)
    end
    print("[IPUY] " .. msg)
    if logRow then
        local now = os.clock()
        if not G.IPUY_LOG_AT or now - G.IPUY_LOG_AT > 0.5 then
            G.IPUY_LOG_AT = now
            pcall(function() logRow:SetDesc(table.concat(LOG_LINES, "\n")) end)
        elseif not G.IPUY_LOG_PENDING then
            G.IPUY_LOG_PENDING = true
            task.delay(0.55, function()
                G.IPUY_LOG_PENDING = false
                if logRow then
                    pcall(function() logRow:SetDesc(table.concat(LOG_LINES, "\n")) end)
                end
            end)
        end
    end
end

-- ============================================================
-- State global auto
-- ============================================================
local autoMission = false
local autoFarm = false
local autoBreak = false
local autoProgress = true
local autoAnomaly = true
local farmTeleport = true
local lastAction = {}
local lastNotify = {}
local suctionOn = false
local stopSuction
local farmTarget = nil
local lastDepositAt = 0
local farmProgress = { cleaned = nil, at = 0, tries = 0, skip = {} }

local function throttle(key, sec)
    local now = os.clock()
    if (lastAction[key] or 0) + sec <= now then
        lastAction[key] = now
        return true
    end
    return false
end

local function onceNotify(key, title, content, duration)
    local now = os.clock()
    if not lastNotify[key] or lastNotify[key] + (duration or 6) < now then
        lastNotify[key] = now
        notify(title, content, "info", duration)
    end
end

-- ============================================================
-- Per-UGC tab builder
-- ============================================================
local UI = {}

local progressAutoOff = false

-- Nyalakan/matikan toggle Auto Upgrade dari script (mis. saat bytes tidak cukup)
local function setProgressToggle(v)
    autoProgress = v and true or false
    for _, refs in pairs(UI) do
        if refs and refs.tgProgress then
            pcall(function() refs.tgProgress:Set(autoProgress) end)
            break
        end
    end
    return autoProgress
end

-- Cek apakah ada sesuatu yang bisa dibeli sekarang (upgrade atau model)
local function canAffordProgression(st)
    if not st then return false end
    local bytes = tonumber(st.bytes) or 0
    local stats = st.stats or {}
    for _, key in ipairs({ "power", "range", "tank", "speed" }) do
        local s = stats[key]
        if type(s) == "table" then
            local price = tonumber(s.price) or 0
            if price > 0 and (tonumber(s.level) or 0) < (tonumber(s.maxLevel) or 0) and bytes >= price then
                return true
            end
        end
    end
    local nm = tonumber(st.nextModel)
    local price = tonumber(st.nextModelPrice)
    if nm and price and price > 0 and bytes >= price * 2 then return true end
    return false
end

local function buildUgcTab(u)
    local name = u.Name or "UGC"
    local asset = u.AssetId
    local price = u.LocatorPrice or 40
    local chance = u.Chance or 0.0005

    local Tab = Window:Tab({
        Title = name,
        Icon = "shirt",
    })

    local refs = {}

    addParagraph(Tab, Tab, {
        Title = "🎁 " .. name,
        Desc = ("Limited · gratis · hanya bisa didapat di game ini · asset %d"):format(asset),
        Icon = "gift",
    })

    local secStatus = addSection(Tab, "Status Misi", "activity")
    refs.sale = addParagraph(secStatus, Tab, { Title = "Penjualan", Desc = "memuat…", Icon = "shopping-bag" })
    refs.stock = addParagraph(secStatus, Tab, { Title = "Stok", Desc = "memuat…", Icon = "boxes" })
    refs.rebirth = addParagraph(secStatus, Tab, { Title = "1. Rebirth", Desc = "memuat…", Icon = "rotate-ccw" })
    refs.locator = addParagraph(secStatus, Tab, { Title = "2. Locator", Desc = "memuat…", Icon = "radar" })
    refs.core = addParagraph(secStatus, Tab, { Title = "3. UGC Core", Desc = "memuat…", Icon = "gem" })
    refs.claim = addParagraph(secStatus, Tab, { Title = "4. Klaim", Desc = "memuat…", Icon = "package-check" })

    local secWorld = addSection(Tab, "Dunia & Zona", "map")
    refs.world = addParagraph(secWorld, Tab, { Title = "Progress Dunia", Desc = "memuat…", Icon = "bar-chart-3" })
    refs.zone = addParagraph(secWorld, Tab, { Title = "Zona Kamu", Desc = "memuat…", Icon = "compass" })
    refs.pull = addParagraph(secWorld, Tab, { Title = "Model & Тяга", Desc = "memuat…", Icon = "wind" })
    refs.nextModel = addParagraph(secWorld, Tab, { Title = "Model Berikutnya", Desc = "memuat…", Icon = "rocket" })
    refs.live = addParagraph(secWorld, Tab, { Title = "Cube Tersisa", Desc = "memuat…", Icon = "search" })
    refs.anom = addParagraph(secWorld, Tab, { Title = "Anomali", Desc = "memuat…", Icon = "sparkles" })
    refs.cores = addParagraph(secWorld, Tab, { Title = "Failure Cores", Desc = "memuat…", Icon = "cpu" })

    local secAction = addSection(Tab, "Aksi Cepat", "zap")
    refs.btnClaim = addButton(secAction, Tab, {
        Title = "Klaim UGC",
        Desc = "Aktif hanya jika core sudah ketemu dan penjualan dibuka",
        Icon = "package-check",
        Callback = function()
            local s = readState()
            if s.ok and s.available and s.coreFound and not s.claimed then
                local ok, err = fire("ugcClaim")
                log(ok and "Claim UGC dikirim ke server" or ("Claim gagal: " .. tostring(err)))
            else
                notify("Belum bisa klaim", "Syarat belum lengkap atau penjualan masih ditutup.", "triangle-alert", 4)
            end
        end,
    })
    refs.btnLocator = addButton(secAction, Tab, {
        Title = "Beli Locator · " .. tostring(price) .. " cores",
        Desc = "Hanya aktif kalau cores cukup dan belum punya locator",
        Icon = "radar",
        Callback = function()
            local s = readState()
            if s.ok and not s.locator and s.cores >= price then
                local ok, err = fire("ugcLocator")
                log(ok and "Beli Locator dikirim" or ("Locator gagal: " .. tostring(err)))
            else
                notify("Belum bisa beli", ("Butuh %d cores."):format(price), "cpu", 4)
            end
        end,
    })
    refs.btnRebirth = addButton(secAction, Tab, {
        Title = "Rebirth",
        Desc = "Aktif setelah dunia dibersihkan 100% · reset bytes & upgrade",
        Icon = "rotate-ccw",
        Callback = function()
            local s = readState()
            if s.ok and (s.rebirths or 0) >= 1 then
                notify("Rebirth sudah dilakukan", "Cek kembali status misimu.", "check", 3)
            elseif s.ok and s.canRebirth then
                local ok, err = fire("rebirth")
                log(ok and "Rebirth dikirim ke server" or ("Rebirth gagal: " .. tostring(err)))
            else
                notify("Belum bisa rebirth", "Dunia harus dibersihkan 100% dulu.", "triangle-alert", 4)
            end
        end,
    })
    refs.btnRefresh = addButton(secAction, Tab, {
        Title = "Refresh Status",
        Desc = "Baca ulang state dari HUD game",
        Icon = "refresh-cw",
        Callback = function()
            local s = readState()
            if s.ok then
                log(("Status dibaca: rebirth %d, cores %d, available %s"):format(s.rebirths, s.cores, tostring(s.available)))
            else
                log("HUD game belum siap")
            end
        end,
    })

    local secAuto = addSection(Tab, "Otomatisasi", "bot")
    refs.tgMission = addToggle(secAuto, Tab, {
        Title = "Auto Mission",
        Desc = "Beli locator, rebirth, dan klaim otomatis sesuai kondisi server",
        Icon = "play",
        Value = false,
        Callback = function(v)
            autoMission = v
            log(v and "Auto Mission ON" or "Auto Mission OFF")
        end,
    })
    refs.tgFarm = addToggle(secAuto, Tab, {
        Title = "Auto Farm Cubes (teleport)",
        Desc = "Cari cube terdekat, hisap, lalu deposit otomatis saat baki penuh",
        Icon = "pickaxe",
        Value = false,
        Callback = function(v)
            autoFarm = v
            if not v and not autoBreak then
                stopSuction()
            end
            log(v and "Auto Farm ON" or "Auto Farm OFF")
        end,
    })
    refs.tgBreak = addToggle(secAuto, Tab, {
        Title = "Auto Break Blocks (zona 2–4)",
        Desc = ("Butuh Locator. Kalau tidak ada blok, Auto Farm cube tetap jalan (chance %.2f%%/blok)"):format(chance * 100),
        Icon = "hammer",
        Value = false,
        Callback = function(v)
            autoBreak = v
            if not v and not autoFarm then
                stopSuction()
            end
            log(v and "Auto Break ON" or "Auto Break OFF")
        end,
    })
    refs.tgTeleport = addToggle(secAuto, Tab, {
        Title = "Mode Teleport (cepat)",
        Desc = "Lompat ke cube terdekat tiap tick. Matikan kalau mau gerak halus/jalan biasa (lebih lambat)",
        Icon = "zap",
        Value = farmTeleport,
        Callback = function(v)
            farmTeleport = v
            log(v and "Mode Teleport ON" or "Mode Teleport OFF (halus)")
        end,
    })
    refs.tgCamera = addToggle(secAuto, Tab, {
        Title = "Kamera ikut target (halus)",
        Desc = "Game memakai arah kamera untuk area hisap, jadi kamera diarahkan ke cube perlahan",
        Icon = "video",
        Value = aimCamera,
        Callback = function(v)
            aimCamera = v
            log(v and "Kamera ikut target ON" or "Kamera ikut target OFF")
        end,
    })
    refs.tgAnomaly = addToggle(secAuto, Tab, {
        Title = "Auto Anomaly (cores)",
        Desc = "Saat anomali muncul: berhenti farm, kejar anomali, kuras HP-nya, ambil failure cores",
        Icon = "sparkles",
        Value = autoAnomaly,
        Callback = function(v)
            autoAnomaly = v
            log(v and "Auto Anomaly ON" or "Auto Anomaly OFF")
        end,
    })
    refs.tgProgress = addToggle(secAuto, Tab, {
        Title = "Auto Upgrade & Beli Model",
        Desc = "Beli upgrade/model kalau bytes cukup. Kalau tidak cukup, toggle ini mati sendiri",
        Icon = "trending-up",
        Value = autoProgress,
        Callback = function(v)
            autoProgress = v
            progressAutoOff = false
            log(v and "Auto Upgrade ON" or "Auto Upgrade OFF")
        end,
    })
    refs.tgAfk = addToggle(secAuto, Tab, {
        Title = "Anti AFK",
        Desc = "Kirim input otomatis saat Roblox mendeteksi idle, biar tidak disconnect",
        Icon = "coffee",
        Value = antiAfkOn,
        Callback = function(v)
            antiAfkOn = v
            if v then
                startAntiAfk()
                log("Anti AFK ON")
            else
                stopAntiAfk()
                log("Anti AFK OFF")
            end
        end,
    })

    refs.log = addParagraph(Tab, Tab, {
        Title = "Langkah berikutnya",
        Desc = "Script siap · by IPUY",
        Icon = "arrow-right",
    })

    UI[name] = refs
    return refs
end

for _, u in ipairs(UGC_LIST) do
    buildUgcTab(u)
end

pcall(function() Window:SelectTab(1) end)

-- Tab tentang
do
    local about = Window:Tab({ Title = "Tentang", Icon = "info" })
    addParagraph(about, about, {
        Title = "🌀 Vacuum Cleaner Simulator: Cyber Cleaning",
        Desc = "UGC Mission Hub — dibuat oleh IPUY",
        Icon = "user",
    })
    addParagraph(about, about, {
        Title = "Cara kerja",
        Desc = "Script hanya membaca state game (HUD + remote resmi) dan mengirim aksi yang sama seperti tombol in-game. Tidak ada bypass endpoint, tidak ada item yang dikarang.",
        Icon = "shield-check",
    })
    addParagraph(about, about, {
        Title = "Urutan misi",
        Desc = "1) Clear dunia 100% + rebirth  →  2) Beli Locator (40 failure cores)  →  3) Hancurkan Wall/Monolith/Shielded di zona 2–4 (0,05% per blok)  →  4) Klaim UGC saat penjualan dibuka.",
        Icon = "list-checks",
    })
    addParagraph(about, about, {
        Title = "Catatan",
        Desc = "Kalau penjualan masih ditutup (Выдача закрыта), klaim tidak akan bisa. Script akan menandai dan menunggu.",
        Icon = "triangle-alert",
    })
    logRow = addParagraph(about, about, {
        Title = "Log",
        Desc = "Belum ada aktivitas.",
        Icon = "scroll-text",
    })
end

-- ============================================================
-- Update UI
-- ============================================================
local function setDesc(row, txt)
    if row then pcall(function() row:SetDesc(txt) end) end
end

local function setTitle(row, txt)
    if row then pcall(function() row:SetTitle(txt) end) end
end

local function lock(btn, locked)
    if not btn then return end
    if locked then
        pcall(function() btn:Lock() end)
    else
        pcall(function() btn:Unlock() end)
    end
end

local function updateUI(s, refs)
    local saleTxt
    if s.configured == false then saleTxt = "⏳ Item belum dikonfigurasi developer"
    elseif s.claimed then saleTxt = "✅ Sudah kamu miliki"
    elseif s.soldout then saleTxt = "❌ Stok habis (тираж закончился)"
    elseif s.available and s.coreFound then saleTxt = "✅ DIBUKA · core sudah ada, siap klaim"
    elseif s.available then saleTxt = "✅ DIBUKA · lanjutkan syarat misi"
    else saleTxt = "⛔ Ditutup developer · Выдача пока закрыта" end
    setDesc(refs.sale, saleTxt)
    setDesc(refs.stock, (s.stockText ~= "" and s.stockText) or "—")

    local rebirthTxt
    if (s.rebirths or 0) >= 1 then
        rebirthTxt = "1 / 1 · selesai"
    elseif s.canRebirth then
        rebirthTxt = "0 / 1 · siap rebirth"
    elseif s.totalCubes then
        rebirthTxt = ("0 / 1 · dunia %d / %d cube (%.2f%%)"):format(
            s.cleaned or 0, s.totalCubes, s.percent or 0
        )
    else
        rebirthTxt = "0 / 1 · bersihkan dunia 100%"
    end
    setDesc(refs.rebirth, rebirthTxt)
    setDesc(refs.locator, (s.locator and "✅ sudah dimiliki · locator aktif" or ("belum · harga %d failure cores (punya %d)"):format(s.price, s.cores or 0)))
    setDesc(refs.core, ("%d / 1 · cari di zona %d–%d (%s%%/blok)"):format(
        s.coreFound and 1 or 0,
        (Balance and Balance.UGC and Balance.UGC.MinZone) or 2,
        (Balance and Balance.UGC and Balance.UGC.MaxZone) or 4,
        (tostring(((Balance and Balance.UGC and Balance.UGC.Chance or 0.0005) * 100)):gsub("%.", ","))
    ))
    local claimTxt
    if s.claimed then claimTxt = "✅ Получено — item sudah di akunmu"
    elseif s.coreFound and s.available then claimTxt = "siap diklaim sekarang"
    elseif s.coreFound then claimTxt = "core ada · tunggu penjualan dibuka"
    elseif s.locator then claimTxt = "locator aktif · hancurkan blok zona 2–4"
    else claimTxt = "belum ada core · beli locator dulu" end
    setDesc(refs.claim, claimTxt)

    local worldTxt = (s.percentText ~= "" and s.percentText) or "?"
    if s.totalCubes then
        worldTxt = worldTxt .. (" · %d / %d cube"):format(s.cleaned or 0, s.totalCubes)
    elseif s.remainingText ~= "" then
        worldTxt = worldTxt .. " · " .. s.remainingText
    end
    setDesc(refs.world, worldTxt)
    local pull = getPullPower()
    local maxZ = highestReachableZone()
    setDesc(refs.zone, ("zona %d · тяга %s · hisap zona 1–%d"):format(
        s.zone,
        pull and ("%.0f"):format(pull) or "?",
        maxZ
    ))
    local hs = getHudState()
    if hs then
        local zonesList = getZones() or {}
        local zoneCount = #zonesList
        local pullTxt = ("%s · тяга %.0f"):format(tostring(hs.modelName or "?"), tonumber(hs.pull) or 0)
        if maxZ >= zoneCount then
            setDesc(refs.pull, pullTxt .. " · semua zona terbuka")
        else
            setDesc(refs.pull, pullTxt .. (" · zona %d butuh %d"):format(maxZ + 1, zoneNeed(maxZ + 1)))
        end
        local nm = tonumber(hs.nextModel)
        local np = tonumber(hs.nextModelPrice)
        if nm and np then
            setDesc(refs.nextModel, ("%s · %s B%s"):format(
                tostring(hs.nextModelName or ("Model " .. nm)),
                tostring(np),
                (tonumber(hs.bytes) or 0) >= np * 2 and " · siap dibeli" or " · kumpulkan bytes dulu"
            ))
        else
            setDesc(refs.nextModel, "semua model sudah dimiliki")
        end
    else
        setDesc(refs.pull, "model & тяга dibaca dari HUD game")
        setDesc(refs.nextModel, "menunggu HUD game…")
    end
    setDesc(refs.cores, ("%d / %d"):format(s.cores or 0, s.price or 40))
    local liveList = refreshLiveList(false)
    if liveList then
        local n = #liveList
        local zc = {}
        for _, c in ipairs(liveList) do
            local z = c.zone or 0
            zc[z] = (zc[z] or 0) + 1
        end
        local parts = {}
        for z = 1, 4 do
            if (zc[z] or 0) > 0 then table.insert(parts, ("z%d:%d"):format(z, zc[z])) end
        end
        setDesc(refs.live, ("%d cube · %s"):format(n, #parts > 0 and table.concat(parts, " ") or "-"))
    else
        setDesc(refs.live, "menunggu data dunia…")
    end

    if hs then
        local an = hs.anomaly
        if hs.anomalyActive and type(an) == "table" then
            local g = an.guards and #an.guards or 0
            setDesc(refs.anom, ("AKTIF · %.0f stud · HP %d%% · guard %d"):format(
                tonumber(hs.anomalyDistance) or 0,
                math.floor((tonumber(an.fraction) or 0) * 100),
                g
            ))
        else
            setDesc(refs.anom, "tidak aktif · muncul ±15 menit sekali (5–20 cores)")
        end
    else
        setDesc(refs.anom, "menunggu HUD game…")
    end

    lock(refs.btnClaim, not (s.available and s.coreFound and not s.claimed and not s.soldout))
    lock(refs.btnLocator, not ((not s.locator) and (s.cores or 0) >= (s.price or 40)))
    lock(refs.btnRebirth, not (s.canRebirth and (s.rebirths or 0) < 1))

    local nextTxt
    if s.claimed then nextTxt = "Semua misi selesai — item sudah dimiliki."
    elseif s.soldout then nextTxt = "Stok habis."
    elseif s.coreFound and s.available then nextTxt = "Klaim UGC sekarang."
    elseif s.coreFound then nextTxt = "Core sudah ada — tunggu penjualan dibuka."
    elseif (not s.locator) and (s.cores or 0) >= (s.price or 40) then nextTxt = "Beli Locator sekarang."
    elseif not s.locator then nextTxt = ("Kumpulkan %d failure cores untuk Locator (punya %d)."):format(s.price or 40, s.cores or 0)
    elseif not s.canRebirth then nextTxt = ("Selesaikan dunia 100%% lalu rebirth (%s)."):format((s.percentText ~= "" and s.percentText) or "?")
    else nextTxt = "Cari UGC core di blok zona 2–4."
    end
    if s.closed and not s.claimed and not s.coreFound then
        nextTxt = nextTxt .. " · penjualan masih ditutup"
    end
    setDesc(refs.log, nextTxt)
    return nextTxt
end

-- ============================================================
-- Auto mission
-- ============================================================
local function autoStep(s)
    if not s.ok then return end
    if s.claimed or s.soldout then return end

    if s.available and s.coreFound then
        if throttle("claim", 3) then
            local ok = fire("ugcClaim")
            if ok then log("Auto: claim UGC dikirim") end
        end
        return
    end

    if (not s.locator) and (s.cores or 0) >= (s.price or 40) then
        if throttle("locator", 4) then
            local ok = fire("ugcLocator")
            if ok then log(("Auto: beli Locator (%d cores)"):format(s.price or 40)) end
        end
        return
    end

    if s.canRebirth and (s.rebirths or 0) < 1 then
        if throttle("rebirth", 15) then
            local ok = fire("rebirth")
            if ok then log("Auto: rebirth dikirim (dunia 100%)") end
        end
    end
end

-- ============================================================
-- Farm helpers
-- ============================================================
local function goToPos(target, distance)
    local hrp = charParts()
    if not hrp or not target then return end
    local d = Vector3.new(hrp.Position.X - target.X, 0, hrp.Position.Z - target.Z)
    if d.Magnitude < 0.1 then d = Vector3.new(1, 0, 0) end
    d = d.Unit
    local stand = target - d * (distance or 8) + Vector3.new(0, 2.5, 0)
    hrp.CFrame = CFrame.lookAt(stand, target)
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
end

local function goTo(part, distance)
    if not part then return end
    goToPos(part.Position, distance)
end

-- ============================================================
-- Suction lewat instance HUD game (client ikut mengumpulkan)
-- ============================================================
local HUD_INST = nil

local function getHudInstance()
    if HUD_INST and not HUD_INST.destroyed then
        return HUD_INST
    end
    HUD_INST = nil
    local pg = playerGui()
    local hudGui = pg and pg:FindFirstChild("CyberCleanupHud")
    if not hudGui then return nil end

    local button
    for _, d in ipairs(hudGui:GetDescendants()) do
        if d.Name == "Suction" and (d:IsA("TextButton") or d:IsA("ImageButton")) then
            button = d
            break
        end
    end
    if not button then return nil end

    local okC, conns = pcall(getconnections, button.InputBegan)
    if not okC or type(conns) ~= "table" then return nil end
    for _, c in ipairs(conns) do
        local fn = c.Function
        if fn then
            local okU, v = pcall(debug.getupvalue, fn, 1)
            if okU and type(v) == "table" and type(v.action) == "function" and type(v._intent) == "function" then
                HUD_INST = v
                return v
            end
        end
    end
    return nil
end

stopSuction = function()
    local hud = getHudInstance()
    if hud then
        pcall(function() hud.action("suction", false) end)
    end
    if Net then
        pcall(function() Net:FireServer("NooAction", { action = "suction", value = false }) end)
    end
    suctionOn = false
end

local function forceSuction()
    local hud = getHudInstance()
    if not hud then return false end
    -- window tidak fokus membuat game mematikan suction; paksa hidup
    hud.unfocused = false
    hud.auto = true
    local ok = pcall(function() hud:_intent() end)
    return ok
end

local function setSuction(on)
    if suctionOn == on then
        if on then forceSuction() end
        return
    end
    local hud = getHudInstance()
    if hud then
        if on then
            hud.unfocused = false
            hud.auto = true
        else
            hud.auto = false
        end
        local ok = pcall(function() hud:_intent() end)
        if ok then
            suctionOn = on
            if on then
                pcall(function() Net:FireServer("NooAction", { action = "suction", value = true }) end)
            end
            return
        end
    end
    local ok = fire("suction", on)
    if ok then suctionOn = on end
end

-- ============================================================
-- BugField instance game (untuk tahu cube mana yang sudah mati)
-- ============================================================
local FIELD_INST = nil

local function getFieldInstance()
    if FIELD_INST and rawget(FIELD_INST, "suctionRows") ~= nil then
        return FIELD_INST
    end
    FIELD_INST = nil
    pcall(function()
        local okC, conns = pcall(getconnections, game:GetService("RunService").RenderStepped)
        if not okC or type(conns) ~= "table" then return end
        for _, c in ipairs(conns) do
            local fn = c.Function
            if type(fn) == "function" then
                local okU, ups = pcall(debug.getupvalues, fn)
                if okU and type(ups) == "table" then
                    for _, v in ipairs(ups) do
                        if type(v) == "table" and rawget(v, "suctionRows") ~= nil then
                            FIELD_INST = v
                            return
                        end
                    end
                end
            end
        end
    end)
    return FIELD_INST
end

local function isDeadCube(part)
    local field = getFieldInstance()
    if not field or type(field.dead) ~= "table" then return false end
    local cid = part:GetAttribute("CubeId")
    if cid == nil then return false end
    return field.dead[cid] == true
end

-- Shielded cube hanya bisa dibuka kalau model punya Impulse (model 8+)
local impulseOkCache, impulseOkAt = nil, 0
local function canBreakShield()
    local now = os.clock()
    if impulseOkCache ~= nil and now - impulseOkAt < 5 then return impulseOkCache end
    local st = getHudState()
    local m = st and tonumber(st.model)
    local ok = false
    if Balance and type(Balance.ImpulseRadiusForModel) == "function" then
        local okC, r = pcall(Balance.ImpulseRadiusForModel, m or 0)
        ok = okC and (tonumber(r) or 0) > 0
    else
        ok = (m or 0) >= 8
    end
    impulseOkCache, impulseOkAt = ok, now
    return ok
end

local function cubeKind(part)
    return part and part:GetAttribute("Kind")
end

-- Shielded hanya diambil saat Impulse siap (biar tidak buang waktu menunggu cooldown)
local pulseReadyAt = 0
local function shieldUsable()
    return canBreakShield() and os.clock() >= pulseReadyAt
end

local function isBlockedKind(part)
    return cubeKind(part) == "Shielded" and not shieldUsable()
end

-- ============================================================
-- Zona: cek cube dari WorldLayout
-- ============================================================
local getWorldLayout

local function cubeZone(part)
    local WL = getWorldLayout()
    local cid = part:GetAttribute("CubeId")
    if not WL or cid == nil then return nil end
    local rows = WL.Rows
    local row = rows and rows[cid]
    return row and row.zone or nil
end

local function nearestBug(maxDist, minDist)
    local hrp = charParts()
    if not hrp then return nil end
    local world = workspace:FindFirstChild("NoosphereClientWorld")
    local bugs = world and world:FindFirstChild("Bugs")
    if not bugs then return nil end
    local maxD = maxDist or 220
    local minD = minDist or 4
    local now = os.clock()
    local best, bestD
    for _, d in ipairs(bugs:GetDescendants()) do
        if d:IsA("BasePart") and d:GetAttribute("Kind") then
            local cid = d:GetAttribute("CubeId")
            local skipAt = cid ~= nil and farmProgress.skip[cid]
            if not (skipAt and (now - skipAt) < 20) and not isDeadCube(d) and not isBlockedKind(d) and zoneReachable(cubeZone(d)) then
                local dist = (d.Position - hrp.Position).Magnitude
                if dist >= minD and dist <= maxD and (not bestD or dist < bestD) then
                    best, bestD = d, dist
                end
            end
        end
    end
    return best, bestD
end

-- Cube di tengah kerumunan (paling banyak tetangga) — sekali tp dapat banyak cube.
-- Di-cache 0,6 detik supaya tidak O(n²) tiap tick (ngurangin lag).
local denseCache = { at = -1, maxD = 0, r = 0, part = nil, dist = 0, score = 0 }

local function densestBug(maxDist, radius)
    local maxD = maxDist or 240
    local r = radius or 26
    local now = os.clock()
    local cached = denseCache
    if now - cached.at < 0.6 and cached.maxD == maxD and cached.r == r then
        local p = cached.part
        local cid = p and p:GetAttribute("CubeId")
        local skipAt = cid ~= nil and farmProgress.skip[cid]
        if p and p.Parent and not isDeadCube(p) and not (skipAt and (now - skipAt) < 20) then
            return p, cached.dist, cached.score
        end
    end
    local hrp = charParts()
    if not hrp then return nil end
    local world = workspace:FindFirstChild("NoosphereClientWorld")
    local bugs = world and world:FindFirstChild("Bugs")
    if not bugs then return nil end
    local parts, poss, dists = {}, {}, {}
    for _, d in ipairs(bugs:GetDescendants()) do
        if d:IsA("BasePart") and d:GetAttribute("Kind") then
            local cid = d:GetAttribute("CubeId")
            local skipAt = cid ~= nil and farmProgress.skip[cid]
            if not (skipAt and (now - skipAt) < 20) and not isDeadCube(d) and not isBlockedKind(d) and zoneReachable(cubeZone(d)) then
                local dist = (d.Position - hrp.Position).Magnitude
                if dist >= 4 and dist <= maxD then
                    table.insert(parts, d)
                    table.insert(poss, d.Position)
                    table.insert(dists, dist)
                end
            end
        end
    end
    local n = #parts
    if n == 0 then return nil end
    local best, bestScore, bestD
    for i = 1, n do
        local score = 0
        local pi = poss[i]
        for j = 1, n do
            if i ~= j and (pi - poss[j]).Magnitude <= r then
                score = score + 1
            end
        end
        if not bestScore or score > bestScore or (score == bestScore and dists[i] < bestD) then
            best, bestScore, bestD = i, score, dists[i]
        end
    end
    cached.at = now
    cached.maxD = maxD
    cached.r = r
    cached.part = best and parts[best] or nil
    cached.dist = bestD or 0
    cached.score = bestScore or 0
    return cached.part, cached.dist, cached.score
end

local depositPos
local function findDeposit()
    if depositPos then return depositPos end
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d:GetAttribute("Action") == "deposit" then
            local p = d.Parent
            local base = p and (p:IsA("BasePart") and p or p:FindFirstChildWhichIsA("BasePart", true))
            if base then
                depositPos = base.Position
                return depositPos
            end
        end
    end
end

-- ============================================================
-- Roam helper (kalau cube di sekitar habis / server berhenti mengumpulkan)
-- ============================================================
local ZONE_RADIUS = { 300, 700, 1200, 1800 }

local WORLD_LAYOUT = nil
function getWorldLayout()
    if WORLD_LAYOUT then return WORLD_LAYOUT end
    pcall(function()
        local game_ = RS:FindFirstChild("Game")
        local m = game_ and (game_:FindFirstChild("WorldLayout") or game_:WaitForChild("WorldLayout", 5))
        if m then WORLD_LAYOUT = require(m) end
    end)
    return WORLD_LAYOUT
end

-- ============================================================
-- Daftar cube yang masih hidup (akurat, di-cache)
-- Di progress tinggi (mis. 99%) cube sisa sangat sedikit & tersebar,
-- jadi sampling bisa meleset. Scan penuh 219k baris ~130ms, cache 6 detik.
-- ============================================================
local LIVE_LIST, LIVE_AT, LIVE_JOB = nil, 0, nil
local LIVE_GOOD_AT = 0
local LIVE_HEALTHY = true

function refreshLiveList(force)
    local now = os.clock()
    if LIVE_JOB ~= game.JobId then
        force = true
        LIVE_JOB = game.JobId
    end
    if not force and LIVE_LIST and (now - LIVE_AT) < 6 then return LIVE_LIST end
    local WL = getWorldLayout()
    local field = getFieldInstance()
    if not WL or type(WL.Rows) ~= "table" or not field then return LIVE_LIST end
    local dead, complete = field.dead, field.complete
    local shieldOk = shieldUsable()

    -- Pass 1: hitung jumlah cube hidup (tanpa alokasi)
    local count = 0
    for id, row in pairs(WL.Rows) do
        if row.pos and not (dead and dead[id]) and not (complete and complete[row.sector]) then
            if shieldOk or row.kind ~= "Shielded" then count = count + 1 end
        end
    end
    -- Batasi ukuran daftar (biar tidak berat saat dunia masih 0%)
    local stride = 1
    if count > 6000 then stride = math.ceil(count / 6000) end

    local list = {}
    local i = 0
    if stride == 1 then
        for id, row in pairs(WL.Rows) do
            if row.pos and not (dead and dead[id]) and not (complete and complete[row.sector]) then
                if shieldOk or row.kind ~= "Shielded" then
                    list[#list + 1] = { id = id, pos = row.pos, kind = row.kind, zone = row.zone, sector = row.sector }
                end
            end
        end
    else
        for id, row in pairs(WL.Rows) do
            if row.pos and not (dead and dead[id]) and not (complete and complete[row.sector]) then
                if shieldOk or row.kind ~= "Shielded" then
                    i = i + 1
                    if i % stride == 0 then
                        list[#list + 1] = { id = id, pos = row.pos, kind = row.kind, zone = row.zone, sector = row.sector }
                    end
                end
            end
        end
    end
    if #list > 0 then
        LIVE_LIST = list
        LIVE_AT = now
        LIVE_GOOD_AT = now
        LIVE_HEALTHY = true
        return list
    end
    -- hasil kosong bisa transient (mis. saat field di-reset game).
    -- Jangan langsung buang daftar bagus yang lama.
    LIVE_HEALTHY = false
    if LIVE_LIST and #LIVE_LIST > 0 and (now - LIVE_GOOD_AT) < 3 then
        LIVE_AT = now
        return LIVE_LIST
    end
    LIVE_LIST = list
    LIVE_AT = 0
    return list
end
-- Sampel id per sektor (dipakai kalau daftar akurat belum siap)
local SECTOR_SAMPLES = nil

local function buildSectorSamples()
    local WL = getWorldLayout()
    if not WL or type(WL.Rows) ~= "table" then return nil end
    local samples = {}
    local counts = {}
    local any = false
    for id, row in pairs(WL.Rows) do
        local sec = row.sector
        if sec then
            any = true
            local c = (counts[sec] or 0) + 1
            counts[sec] = c
            if c % 37 == 0 then
                local t = samples[sec]
                if not t then
                    t = {}
                    samples[sec] = t
                end
                if #t < 120 then t[#t + 1] = id end
            end
        end
    end
    if not any then return nil end
    SECTOR_SAMPLES = samples
    return samples
end

-- Cari posisi cube yang masih hidup dari WorldLayout (bukan random),
-- supaya di map besar tidak muter-muter di area kosong.
-- skip: tabel id → waktu percobaan terakhir (biar tidak teleport ke cube yang sama terus)
local function findLiveCubePos(minDist, maxDist, skip)
    local hrp = charParts()
    local WL = getWorldLayout()
    if not hrp or not WL or type(WL.Rows) ~= "table" then return nil end
    local field = getFieldInstance()
    local dead = field and field.dead
    local complete = field and field.complete
    local minD = minDist or 30
    local maxD = maxDist or 3600
    local now = os.clock()

    -- 1) daftar akurat (paling penting saat sisa cube sedikit)
    local live = refreshLiveList(false)
    if live and #live > 0 then
        local best, bestD, bestId
        for _, c in ipairs(live) do
            local skipAt = skip and skip[c.id]
            local deadNow = LIVE_HEALTHY and dead and dead[c.id]
            if not (skipAt and (now - skipAt) < 20) and not deadNow and zoneReachable(c.zone) then
                local d = (c.pos - hrp.Position).Magnitude
                if d >= minD and d <= maxD and (not bestD or d < bestD) then
                    best, bestD, bestId = c.pos, d, c.id
                end
            end
        end
        if best then return best, bestD, bestId end
    end

    -- 2) fallback: sampel per sektor
    local samples = SECTOR_SAMPLES
    if not samples or next(samples) == nil then
        samples = buildSectorSamples()
    end
    if samples and next(samples) == nil then samples = nil end

    if samples then
        local best, bestD, bestId
        local maxZ = highestReachableZone()
        for zone = 1, maxZ do
            for sec = (zone - 1) * 8 + 1, zone * 8 do
                if not (complete and complete[sec] ~= nil) then
                    local list = samples[sec]
                    if list then
                        for _, id in ipairs(list) do
                            local row = WL.Rows[id]
                            local blockedKind = row and row.kind == "Shielded" and not shieldUsable()
                            if row and row.pos and not blockedKind and not (dead and dead[id]) then
                                local skipAt = skip and skip[id]
                                if not (skipAt and (now - skipAt) < 20) then
                                    local d = (row.pos - hrp.Position).Magnitude
                                    if d >= minD and d <= maxD and (not bestD or d < bestD) then
                                        best, bestD, bestId = row.pos, d, id
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        if best then return best, bestD, bestId end
    end

    -- fallback: iterator Near (tanpa batas jumlah, tapi hanya kalau sampel tidak ada)
    if type(WL.Near) ~= "function" then return nil end
    if samples then return nil end
    local radii = { 300, 700, 1200, 1800, 2600, 3600 }
    for _, r in ipairs(radii) do
        if r > maxD + 300 then break end
        local okN, iter = pcall(WL.Near, hrp.Position, r)
        if okN and iter then
            local best, bestD, bestId
            for _, j in iter do
                local row = WL.Rows[j]
                if row and row.pos then
                    local isDead = dead and dead[j]
                    local isDone = complete and row.sector ~= nil and complete[row.sector] ~= nil
                    local blockedKind = row.kind == "Shielded" and not shieldUsable()
                    local skipAt = skip and skip[j]
                    local skipped = skipAt ~= nil and (now - skipAt) < 20
                    if not isDead and not isDone and not blockedKind and not skipped and zoneReachable(row.zone) then
                        local d = (row.pos - hrp.Position).Magnitude
                        if d >= minD and (not bestD or d < bestD) then
                            best, bestD, bestId = row.pos, d, j
                        end
                    end
                end
            end
            if best then return best, bestD, bestId end
        end
    end
    return nil
end

-- ============================================================
-- Progresi: zona terjangkau, upgrade тяга, beli model
-- ============================================================
function getHudState()
    local hud = getHudInstance()
    local st = hud and hud.state
    return type(st) == "table" and st or nil
end

-- Ada cube hidup di zona yang bisa dihisap sekarang?
local function reachableLiveSectors()
    local field = getFieldInstance()
    local complete = field and field.complete
    if type(complete) ~= "table" then return nil end
    local maxZ = highestReachableZone()
    local live, done = 0, 0
    for sector = 1, maxZ * 8 do
        if complete[sector] ~= nil then done = done + 1 else live = live + 1 end
    end
    return live, done, maxZ
end

function zoneNeed(zoneId)
    local zones = getZones()
    local z = zones and zones[tonumber(zoneId) or 1]
    return z and tonumber(z.MinPull) or 0
end

function goToBase()
    local hrp = charParts()
    local WL = getWorldLayout()
    local spawn = WL and WL.Spawn
    if hrp and spawn then
        local p = spawn.Position
        hrp.CFrame = CFrame.new(p.X, p.Y + 3, p.Z)
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero
    end
    fire("returnBase")
end

-- Naikkan тяга / beli model berikutnya saat di base.
-- Hanya dipakai ketika cube di zona terjangkau sudah habis.
local function autoProgression()
    local st = getHudState()
    if not st then return false, "state belum siap", "wait" end
    if st.atBase ~= true then return false, "belum di base", "wait" end
    local stats = st.stats or {}
    local bytes = tonumber(st.bytes) or 0
    local pull = tonumber(st.pull) or 0

    local function tryUpgrade(key)
        local s = stats[key]
        if type(s) ~= "table" then return nil end
        local price = tonumber(s.price) or 0
        local level = tonumber(s.level) or 0
        local maxLevel = tonumber(s.maxLevel) or 0
        if price > 0 and level < maxLevel and bytes >= price then
            local ok = fire("upgrade", key)
            return ok, ("upgrade %s → %s"):format(key, tostring(level + 1))
        end
        return nil
    end

    -- 1) тяга dulu
    local okP, whatP = tryUpgrade("power")
    if okP ~= nil then return okP, whatP end

    local nm = tonumber(st.nextModel)
    local price = tonumber(st.nextModelPrice)

    -- 2) kalau тяга belum 400 (syarat anomali) dan model berikutnya mampu → beli
    if pull < 400 and nm and price and price > 0 then
        local reserve = price
        if bytes >= price + reserve then
            local ok = fire("buyModel", nm)
            return ok, ("beli model %d (%d B) · kejar тяга 400"):format(nm, price)
        end
    end

    -- 3) upgrade lain
    for _, key in ipairs({ "range", "tank", "speed" }) do
        local ok2, what2 = tryUpgrade(key)
        if ok2 ~= nil then return ok2, what2 end
    end

    if nm and price and price > 0 then
        local reserve = price
        if bytes >= price + reserve then
            local ok = fire("buyModel", nm)
            return ok, ("beli model %d (%d B)"):format(nm, price)
        end
        return false, ("butuh %d B lagi"):format((price + reserve) - bytes), "nomoney"
    end

    return false, "bytes belum cukup", "nomoney"
end

-- deklarasi awal (fungsi aim/hop ada di bawah)
local aimAtPart, clearAim, suctionRadius, hopNear

local function farmStuck(s, hrp)
    local live, done, maxZ = reachableLiveSectors()
    local pull = getPullPower()
    local nextZ = (maxZ or 1) + 1
    local need = zoneNeed(nextZ)

    if live == nil then return false end

    if live > 0 then
        -- masih ada sektor hidup, cuma belum ter-stream: pindah ke situ.
        -- Jangan matikan suction saat pindah (bikin server lambat mendeteksi ulang).
        if throttle("livehop", 0.8) then
            local pos, d, id = findLiveCubePos(5, 4000)
            if pos then
                farmProgress.targetPos = pos
                farmProgress.teleportAt = os.clock()
                local standDist = math.clamp(suctionRadius() * 0.6, 6, 10)
                hopNear(pos, standDist, hrp)
                aimAtPart(pos)
                setSuction(true)
                return true
            end
        else
            setSuction(true)
            return true
        end
        -- masih ada sektor hidup tapi belum dapat posisi:
        -- kalau model sudah bisa Impulse, cukup tunggu (jangan balik base)
        if canBreakShield() then
            setSuction(true)
            return true
        end
    end

    -- Tidak ada cube hidup di zona yang bisa dihisap sekarang.
    setSuction(false)
    if autoProgress then
        local st = getHudState()
        if st and st.atBase ~= true then
            if throttle("gotobase", 10) then
                goToBase()
                clearAim()
                log("Zona terjangkau habis → balik ke base untuk upgrade")
            end
            onceNotify("zonedone", "Zona habis", ("Butuh тяга %d untuk zona %d (sekarang %s). Balik ke base…"):format(
                need, nextZ, pull and ("%.0f"):format(pull) or "?"
            ), 10)
            return true
        end
        -- batasi 1 aksi progresi per 1 detik biar tidak spam/berat
        if throttle("progression", 1) then
            local ok, what, code = autoProgression()
            if ok then
                log("Progresi: " .. what)
                onceNotify("progressing", "Upgrade otomatis", what, 5)
                -- habis beli model, jangan langsung keluar: upgrade dulu di base
                if tostring(what):find("beli model", 1, true) then
                    farmProgress.reUpgradeAt = os.clock() + 30
                end
                return true
            end
            if code == "nomoney" then
                -- uang tidak cukup → matikan otomatis
                setProgressToggle(false)
                progressAutoOff = true
                log("Auto Upgrade OFF · " .. tostring(what))
                onceNotify("progoff", "Auto Upgrade dimatikan", "Bytes belum cukup untuk upgrade / model berikutnya.", 10)
                return true
            end
        end
    end

    onceNotify("zonedone2", "Zona terjangkau sudah bersih", ("Cube zona 1–%d habis. Butuh тяга %d untuk zona %d (sekarang %s). Deposit lalu upgrade di Workshop."):format(
        maxZ or 1, need, nextZ, pull and ("%.0f"):format(pull) or "?"
    ), 20)
    return true
end

local function roamToZone(zone)
    local hrp = charParts()
    if not hrp then return false end
    local pos, _, id = findLiveCubePos(40, 3600, farmProgress.skip)
    if pos then
        farmProgress.targetPos = pos
        farmProgress.teleportAt = os.clock()
        if id then farmProgress.skip[id] = os.clock() end
        hrp.CFrame = CFrame.new(pos.X, pos.Y + 3, pos.Z)
        hrp.AssemblyLinearVelocity = Vector3.zero
        return true
    end
    local maxZ = highestReachableZone()
    local z = math.clamp(tonumber(zone) or 1, 1, maxZ)
    local zones = getZones()
    local outer = (zones and zones[z] and tonumber(zones[z].OuterRadius)) or ZONE_RADIUS[z] or 300
    local inner = (zones and zones[z - 1] and tonumber(zones[z - 1].OuterRadius)) or (ZONE_RADIUS[z - 1] or 0)
    local angle = math.random() * math.pi * 2
    local r = inner + (outer - inner) * (0.25 + math.random() * 0.5)
    local x = math.cos(angle) * r
    local zz = math.sin(angle) * r
    farmProgress.targetPos = nil
    farmProgress.teleportAt = os.clock()
    hrp.CFrame = CFrame.new(x, hrp.Position.Y + 2, zz)
    hrp.AssemblyLinearVelocity = Vector3.zero
    return true
end

function suctionRadius()
    local f = getFieldInstance()
    local r = f and tonumber(f.scanRadius)
    if r and r > 0 then return r end
    local st = getHudState()
    return (st and tonumber(st.range)) or 32
end

local function getHumanoid()
    local char = LP.Character
    return char and char:FindFirstChildOfClass("Humanoid") or nil
end

-- Aim karakter + kamera dihaluskan per frame.
-- Penting: game memakai arah KAMERA (look vector) untuk menentukan area hisap
-- (Strip/Cone). Jadi kamera harus ikut menghadap cube, tapi diputar halus
-- supaya tidak "patah-patah".
local aimTarget = nil
local aimCamera = true
local aimBindName = "IPUY_AIM_CAMERA"
local camPrevType = nil
local lastAimDir = Vector3.new(0, 0, 1)

function aimAtPart(partPos)
    aimTarget = partPos
end

local function restoreCamera()
    if camPrevType then
        local cam = workspace.CurrentCamera
        if cam then cam.CameraType = camPrevType end
        camPrevType = nil
    end
end

function clearAim()
    aimTarget = nil
end

-- Kamera di-drive penuh selama farm/break aktif: posisinya selalu dihitung
-- ulang dari posisi karakter tiap frame, jadi saat karakter teleport kamera
-- langsung ikut (tidak ketinggalan).
local function applyAim(dt)
    if not alive() then return end
    local active = autoFarm or autoBreak
    if not active then
        restoreCamera()
        return
    end
    local hrp = charParts()
    if not hrp then return end

    local alpha = math.clamp(dt * 9, 0, 1)
    if aimTarget then
        local flat = Vector3.new(aimTarget.X, hrp.Position.Y, aimTarget.Z)
        local dir = flat - hrp.Position
        if dir.Magnitude >= 0.25 then
            lastAimDir = dir.Unit
            local goal = CFrame.lookAt(hrp.Position, hrp.Position + dir.Unit)
            local rot = hrp.CFrame.Rotation:Lerp(goal.Rotation, alpha)
            hrp.CFrame = CFrame.new(hrp.Position) * rot
        end
    end

    if aimCamera then
        local cam = workspace.CurrentCamera
        if cam then
            if cam.CameraType ~= Enum.CameraType.Scriptable then
                if not camPrevType then camPrevType = cam.CameraType end
                cam.CameraType = Enum.CameraType.Scriptable
            end
            local d = lastAimDir
            local eye = hrp.Position + Vector3.new(0, 7, 0) - d * 13
            local look = hrp.Position + Vector3.new(0, 1.5, 0) + d * 8
            cam.CFrame = CFrame.lookAt(eye, look)
        end
    end
end

local aimConn = nil
do
    local RunService = game:GetService("RunService")
    local ok = pcall(function()
        RunService:BindToRenderStep(aimBindName, Enum.RenderPriority.Camera.Value + 1, applyAim)
    end)
    if not ok then
        aimConn = RunService.RenderStepped:Connect(applyAim)
    end
end
G.IPUY_HUB_AIM_CONN = aimConn
G.IPUY_AIM_BIND = aimBindName

local function stopWalking()
    local hum = getHumanoid()
    if hum then
        pcall(function() hum:Move(Vector3.zero, false) end)
    end
end

-- Teleport hanya dipakai untuk lompat jauh / darurat (server bisa throttle
-- kalau player teleport terus-menerus, suction jadi diam beberapa detik).
local function hopTo(pos, hrp, tag)
    farmProgress.teleportAt = os.clock()
    farmProgress.lastHop = os.clock()
    hrp.CFrame = CFrame.new(pos.X, pos.Y + 3, pos.Z)
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    stopWalking()
    aimAtPart(pos)
end

-- teleport ke dekat target tanpa mengubah arah hadap (biar kamera/karakter tidak snap)
function hopNear(targetPos, distance, hrp)
    local d = Vector3.new(hrp.Position.X - targetPos.X, 0, hrp.Position.Z - targetPos.Z)
    if d.Magnitude < 0.1 then d = Vector3.new(1, 0, 0) end
    local stand = targetPos - d.Unit * (distance or 8) + Vector3.new(0, 2.5, 0)
    farmProgress.teleportAt = os.clock()
    farmProgress.lastHop = os.clock()
    hrp.CFrame = CFrame.new(stand) * hrp.CFrame.Rotation
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    stopWalking()
    aimAtPart(targetPos)
end

local function farmStep(s)
    G.IPUY_FARM_TICKS = (G.IPUY_FARM_TICKS or 0) + 1
    local hrp = charParts()
    if not hrp then return end
    -- ada cube yang baru terkumpul → daftar cube hidup perlu diperbarui
    -- (maks 1x per 2 detik, biar tidak scan 219k baris terlalu sering)
    if farmProgress.lastLiveClean ~= s.cleaned then
        farmProgress.lastLiveClean = s.cleaned
        local nowL = os.clock()
        if nowL - (farmProgress.lastLiveInvalidate or 0) > 2 then
            farmProgress.lastLiveInvalidate = nowL
            LIVE_AT = 0
        end
    end
    -- buang entri skip yang sudah kedaluwarsa
    if G.IPUY_FARM_TICKS % 50 == 0 then
        local nowS = os.clock()
        for id, at in pairs(farmProgress.skip) do
            if nowS - at > 60 then farmProgress.skip[id] = nil end
        end
    end
    if s.capacity > 0 and s.units >= s.capacity then
        local pos = findDeposit()
        if pos then
            local dist = (pos - hrp.Position).Magnitude
            goToPos(pos, (dist > 8) and 7 or 4)
            if os.clock() - lastDepositAt > 1.6 then
                lastDepositAt = os.clock()
                fire("deposit")
                -- siapkan tujuan berikutnya supaya setelah deposit tidak diam di base
                if not farmProgress.nextPos then
                    local pos, _, id = findLiveCubePos(30, 4000, farmProgress.skip)
                    if id then farmProgress.skip[id] = os.clock() end
                    farmProgress.nextPos = pos
                end
                if os.clock() - (farmProgress.lastDepositLog or 0) > 4 then
                    farmProgress.lastDepositLog = os.clock()
                    log("Baki penuh → deposit")
                end
            end
        else
            setSuction(false)
            onceNotify("depositmissing", "Baki penuh", "Titik deposit tidak ditemukan.", 10)
        end
        return
    end

    -- Baru selesai deposit: kalau masih ada yang bisa di-upgrade, lakukan dulu
    -- di base (jangan langsung keluar).
    if farmProgress.nextPos and s.units <= 2 then
        local stD = getHudState()
        local burst = false
        if autoProgress and stD and stD.atBase then
            if not farmProgress.reUpgraded and canAffordProgression(stD) then
                farmProgress.reUpgraded = true
                farmProgress.reUpgradeAt = os.clock() + 8
            end
            if farmProgress.reUpgradeAt and os.clock() < farmProgress.reUpgradeAt then
                burst = true
            end
        end
        if not burst then
            local nxt = farmProgress.nextPos
            farmProgress.nextPos = nil
            farmProgress.targetPos = nxt
            hopNear(nxt, math.clamp(suctionRadius() * 0.6, 6, 10), hrp)
            setSuction(true)
            return
        end
    end

    local now = os.clock()
    local radius = suctionRadius()

    -- Setelah beli model / mendarat di base: sempatkan upgrade dulu (maks 8 detik)
    local st0 = getHudState()
    if st0 and st0.atBase then
        if not farmProgress.reUpgraded then
            farmProgress.reUpgraded = true
            if autoProgress and canAffordProgression(st0) then
                farmProgress.reUpgradeAt = now + 8
            end
        end
    else
        farmProgress.reUpgraded = false
        farmProgress.reUpgradeAt = nil
    end
    if farmProgress.reUpgradeAt and now < farmProgress.reUpgradeAt and autoProgress then
        setSuction(false)
        if throttle("reup", 0.7) then
            local ok2, _, code2 = autoProgression()
            if not ok2 and code2 == "nomoney" then
                farmProgress.reUpgradeAt = nil
            end
        end
        return
    end

    -- Watchdog ringan: jangan teleport terus, cukup restart suction + aim ulang.
    if farmProgress.cleaned ~= s.cleaned then
        farmProgress.cleaned = s.cleaned
        farmProgress.at = now
        farmProgress.tries = 0
    elseif now - (farmProgress.at or 0) > 5 then
        farmProgress.at = now
        farmProgress.tries = (farmProgress.tries or 0) + 1
        local bug = nearestBug(radius * 2)
        if bug then aimAtPart(bug.Position) end
        stopSuction()
        setSuction(true)
        if farmProgress.tries >= 2 then
            -- benar-benar tidak ada progress: pindah cluster (maks 1x/8 detik)
            farmProgress.tries = 0
            if now - (farmProgress.lastHop or 0) > 8 then
                if farmTarget then
                    local cid = farmTarget:GetAttribute("CubeId")
                    if cid ~= nil then farmProgress.skip[cid] = now end
                end
                local pos, d, id = findLiveCubePos(60, 4000, farmProgress.skip)
                if pos then
                    if id then farmProgress.skip[id] = now end
                    hopTo(pos, hrp)
                    aimAtPart(pos)
                    setSuction(true)
                    log(("Farm macet → pindah %.0f stud"):format(d or 0))
                elseif roamToZone(highestReachableZone()) then
                    setSuction(true)
                    log("Farm macet → jelajah zona " .. tostring(highestReachableZone()))
                end
            end
        end
    end

    -- Mode teleport: lompat ke kerumunan cube terdekat (cepat, seperti versi lama)
    if farmTeleport then
        local sparseMode = #(LIVE_LIST or {}) <= 4000
        local clusterR = math.clamp(radius * 1.2, 10, 30)
        local bug = densestBug(240, clusterR)
        if not bug then bug = nearestBug(240) end
        if bug then
            farmTarget = bug
            local d = (bug.Position - hrp.Position).Magnitude
            if d > 10 then
                hopNear(bug.Position, math.clamp(radius * 0.55, 5, 9), hrp)
            end
            aimAtPart(bug.Position)
            if cubeKind(bug) == "Shielded" and canBreakShield() and throttle("pulse", 8) then
                pulseReadyAt = os.clock() + 8
                fire("pulse")
            end

            -- target macet (cube tidak bisa diambil / di balik terrain):
            -- tandai skip lalu pindah ke cube hidup berikutnya
            if farmProgress.tgt ~= bug or farmProgress.lastUnits ~= s.units or farmProgress.lastClean ~= s.cleaned then
                farmProgress.tgt = bug
                farmProgress.tgtAt = now
                farmProgress.lastUnits = s.units
                farmProgress.lastClean = s.cleaned
            elseif now - (farmProgress.tgtAt or now) > (sparseMode and 3.5 or 4.5) then
                local cid = bug:GetAttribute("CubeId")
                if cid ~= nil then farmProgress.skip[cid] = now end
                farmProgress.tgt = nil
                local pos2, d2 = findLiveCubePos(25, 4000, farmProgress.skip)
                if pos2 then
                    hopNear(pos2, math.clamp(radius * 0.6, 6, 10), hrp)
                    aimAtPart(pos2)
                    setSuction(true)
                    return
                end
            end

            setSuction(true)
            return
        end
        if farmStuck(s, hrp) ~= false then
            return
        end
        if now - (farmProgress.lastHop or 0) > 3 then
            local pos, d, id = findLiveCubePos(radius, 4000, farmProgress.skip)
            if pos then
                if id then farmProgress.skip[id] = now end
                farmProgress.targetPos = pos
                hopNear(pos, math.clamp(radius * 0.6, 6, 10), hrp)
                aimAtPart(pos)
                onceNotify("nobug", "Pindah ke cube hidup", ("Target %.0f stud dari sini."):format(d or 0), 6)
            elseif roamToZone(highestReachableZone()) then
                farmProgress.lastRoam = now
            end
        end
        setSuction(true)
        return
    end

    -- Cari cube dalam jangkauan hisap (sedikit lebih jauh supaya bisa jalan mendekat)
    local bug, dist = nearestBug(radius * 1.8)
    if bug then
        farmTarget = bug
        aimAtPart(bug.Position)
        if cubeKind(bug) == "Shielded" and canBreakShield() and throttle("pulse", 8) then
            pulseReadyAt = os.clock() + 8
            fire("pulse")
        end
        if dist and dist > radius * 0.85 then
            -- masih di luar jangkauan: jalan biasa (bukan teleport)
            if now - (farmProgress.lastWalk or 0) > 0.6 then
                farmProgress.lastWalk = now
                local hum = getHumanoid()
                if hum then
                    pcall(function() hum:MoveTo(bug.Position) end)
                else
                    hopTo(bug.Position, hrp)
                end
            end
        else
            stopWalking()
        end
        setSuction(true)
        return
    end

    -- Tidak ada cube di sekitar: cek apakah zona terjangkau masih ada isinya
    stopWalking()
    if farmStuck(s, hrp) ~= false then
        return
    end

    -- fallback (executor tanpa getconnections): lompat ke cube hidup terdekat
    if now - (farmProgress.lastHop or 0) > 3 then
        local pos, d, id = findLiveCubePos(radius, 4000, farmProgress.skip)
        if pos then
            if id then farmProgress.skip[id] = now end
            farmProgress.targetPos = pos
            hopTo(pos, hrp)
            farmProgress.lastRoam = now
            onceNotify("nobug", "Pindah ke cube hidup", ("Target %.0f stud dari sini."):format(d or 0), 6)
        elseif now - (farmProgress.lastRoam or 0) > 3 then
            farmProgress.lastRoam = now
            roamToZone(highestReachableZone())
        end
    end
    setSuction(true)
end

-- ============================================================
-- Auto Anomaly: kejar anomali, kuras HP-nya (hadiah failure cores)
-- ============================================================
local ANOM_ANGLES = { 0, math.pi * 0.5, math.pi, math.pi * 1.5 }

local function anomalyStep(s)
    if not autoAnomaly then return false end
    local st = getHudState()
    if not st or st.anomalyActive ~= true then
        farmProgress.anomStart = nil
        farmProgress.anomGiveUp = nil
        farmProgress.anomFrac = nil
        if farmProgress.anomWas then
            farmProgress.anomWas = false
            log("Anomali selesai · cores sekarang " .. tostring(st and st.cores or "?"))
            onceNotify("anomdone", "Anomali selesai", "Failure cores: " .. tostring(st and st.cores or "?"), 8)
        end
        return false
    end
    local a = st.anomaly
    if type(a) ~= "table" or typeof(a.pos) ~= "Vector3" then return false end
    local hrp = charParts()
    if not hrp then return true end
    farmProgress.anomWas = true

    -- Anomali butuh тяга 400 (lihat bar "Need Pull 400" di HUD).
    -- Kalau belum cukup, jangan berputar di anomali: farm dulu.
    local ANOM_PULL = 400
    local pullNow = getPullPower() or 0
    if pullNow < ANOM_PULL then
        if throttle("anompull", 30) then
            log(("Anomali butuh тяга %d (sekarang %.0f) · farm dulu"):format(ANOM_PULL, pullNow))
        end
        return false
    end

    -- kalau sudah dicoba lama tanpa damage, beri jeda 90 detik (biar farm jalan)
    if farmProgress.anomGiveUp and os.clock() < farmProgress.anomGiveUp then
        return false
    end

    local core = a.pos
    -- Cari celah terlebar di antara guard wall (dinding mengelilingi inti)
    local angles = {}
    for _, g in ipairs(a.guards or {}) do
        if typeof(g.pos) == "Vector3" then
            table.insert(angles, math.atan2(g.pos.Z - core.Z, g.pos.X - core.X))
        end
    end
    table.sort(angles)
    local gapMid = 0
    if #angles == 1 then
        gapMid = angles[1] + math.pi
    elseif #angles > 1 then
        local bestGap = -1
        for i = 1, #angles do
            local a1 = angles[i]
            local a2 = (i < #angles) and angles[i + 1] or (angles[1] + math.pi * 2)
            local gap = a2 - a1
            if gap > bestGap then
                bestGap = gap
                gapMid = a1 + gap * 0.5
            end
        end
    end
    local baseAway = Vector3.new(math.cos(gapMid), 0, math.sin(gapMid))

    -- kalau tidak ada progress, coba pendekatan dari sisi lain (keliling inti)
    local frac = tonumber(a.fraction) or 1
    if farmProgress.anomFrac ~= frac then
        farmProgress.anomFrac = frac
        farmProgress.anomAt = os.clock()
        farmProgress.anomStart = farmProgress.anomStart or os.clock()
        farmProgress.anomIdx = farmProgress.anomIdx or 1
    elseif os.clock() - (farmProgress.anomAt or 0) > 6 then
        farmProgress.anomAt = os.clock()
        farmProgress.anomIdx = ((farmProgress.anomIdx or 1) % #ANOM_ANGLES) + 1
        log("Anomali: coba sisi lain (" .. tostring(farmProgress.anomIdx) .. ")")
    end
    -- sudah 20 detik tanpa damage → beri jeda, lanjut farm dulu
    if farmProgress.anomStart and os.clock() - farmProgress.anomStart > 20 then
        farmProgress.anomStart = nil
        farmProgress.anomGiveUp = os.clock() + 90
        log("Anomali tidak bisa dilukai sekarang · farm dulu, coba lagi nanti")
        return false
    end

    local ang = ANOM_ANGLES[farmProgress.anomIdx or 1]
    local rot = CFrame.Angles(0, ang, 0)
    local away = (rot * baseAway)
    away = Vector3.new(away.X, 0, away.Z)
    if away.Magnitude < 0.1 then away = baseAway end
    away = away.Unit

    local stand = core + away * 12
    if (hrp.Position - stand).Magnitude > 5 then
        hopNear(stand, 0, hrp)
    end
    aimAtPart(core)
    setSuction(true)

    if st.canPulse == true and throttle("anomPulse", 8) then
        fire("pulse")
    end
    return true
end

-- Scan blok dibatasi + cache, supaya tidak lag dan tidak "menahan" Auto Farm
local BLOCKS = {}
local blockScanAt = 0

local function scanBlocks()
    local now = os.clock()
    if now - blockScanAt < 2 then return BLOCKS end
    blockScanAt = now
    table.clear(BLOCKS)
    local world = workspace:FindFirstChild("NoosphereClientWorld")
    local root = world or workspace
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("BasePart") then
            local k = d:GetAttribute("Kind")
            if (k == "Wall" or k == "Monolith" or k == "Shielded") and zoneReachable(cubeZone(d)) then
                table.insert(BLOCKS, d)
            end
        end
    end
    return BLOCKS
end

local function nearestBlock()
    local hrp = charParts()
    if not hrp then return nil end
    local best, bestD
    for _, d in ipairs(scanBlocks()) do
        if d.Parent then
            local dist = (d.Position - hrp.Position).Magnitude
            if not bestD or dist < bestD then
                best, bestD = d, dist
            end
        end
    end
    return best, bestD
end

-- Return true kalau Auto Break benar-benar mengambil alih gerakan.
-- Kalau tidak ada locator / blok, return false supaya Auto Farm tetap jalan.
local function breakStep(s)
    local hrp = charParts()
    if not hrp then return false end
    if not s.locator then
        onceNotify("nolocator", "Locator belum ada", "Auto Break menunggu Locator (40 cores). Auto Farm tetap jalan.", 20)
        return false
    end
    local block, dist = nearestBlock()
    if block and dist > 420 then
        -- blok terlalu jauh (beda zona); biarkan farm dulu
        return false
    end
    if block then
        if (block.Position - hrp.Position).Magnitude > 16 then
            goToPos(block.Position, 10)
        end
        aimAtPart(block.Position)
        setSuction(true)
        onceNotify("breaking", "Auto Break aktif", ("Target: %s · %d stud"):format(block.Name, math.floor(dist)), 8)
        return true
    end
    onceNotify("noblock", "Belum ada blok", "Tidak ada Wall/Monolith/Shielded di sekitar. Auto Farm tetap jalan.", 20)
    return false
end

-- ============================================================
-- Main loop
-- ============================================================
stopSuction()

task.spawn(function()
    local lastCaption
    local lastAvailable
    local lastCore
    local lastClaimed

    while alive() do
        local ok, err = pcall(function()
            local hrp = charParts()
            if not hrp and suctionOn then
                stopSuction()
            end
            if not autoFarm and not autoBreak then
                clearAim()
            end

            local s = readState()
            G.IPUY_LOOP = (G.IPUY_LOOP or 0) + 1
            G.IPUY_AUTO = { mission = autoMission, farm = autoFarm, break_ = autoBreak }
            local refs = s.name and UI[s.name]
            if s.ok and not refs and UI[UGC_LIST[1].Name] then
                refs = UI[UGC_LIST[1].Name]
            end
            if s.ok and refs then
                updateUI(s, refs)

                if lastClaimed ~= s.claimed then
                    if s.claimed then notify("UGC dimiliki", (s.name ~= "" and s.name or "Item") .. " sudah masuk ke akunmu.", "check", 6) end
                    lastClaimed = s.claimed
                end
                if lastAvailable ~= s.available then
                    if s.available then notify("Penjualan UGC dibuka", "Klaim sekarang sebelum stok habis!", "package-open", 6) end
                    lastAvailable = s.available
                end
                if lastCore ~= s.coreFound then
                    if s.coreFound then notify("UGC Core ditemukan", "Buka tab UGC dan klaim itemnya.", "gem", 8) end
                    lastCore = s.coreFound
                end

                if autoMission then autoStep(s) end
                local anom = false
                if autoAnomaly then anom = anomalyStep(s) end
                local breaking = false
                if not anom and autoBreak then breaking = breakStep(s) end
                if not anom and autoFarm and not breaking then farmStep(s) end

                -- kalau Auto Upgrade tadi mati karena bytes kurang,
                -- nyalakan lagi otomatis begitu bytes cukup
                if progressAutoOff and not autoProgress and (os.clock() - (G.IPUY_PROG_CHECK or 0) > 5) then
                    G.IPUY_PROG_CHECK = os.clock()
                    if canAffordProgression(getHudState()) then
                        progressAutoOff = false
                        setProgressToggle(true)
                        log("Auto Upgrade ON lagi · bytes cukup")
                    end
                end
            end
        end)
        if not ok then
            warn("[IPUY] loop error: " .. tostring(err) .. "\n" .. debug.traceback())
        end
        task.wait(0.4)
    end

    stopSuction()
end)

log("Hub siap · by IPUY · menunggu state game…")

-- Debug handle (untuk cek state tanpa buka UI)
G.IPUY_HUB = {
    readState = readState,
    fire = fire,
    log = log,
    window = Window,
    ui = UI,
    setAuto = function(o)
        o = o or {}
        if o.mission ~= nil then autoMission = o.mission end
        if o.farm ~= nil then autoFarm = o.farm end
        if o.break_ ~= nil then autoBreak = o.break_ end
        if o.progress ~= nil then
            autoProgress = o.progress
            if o.progress then progressAutoOff = false end
        end
        if o.teleport ~= nil then farmTeleport = o.teleport end
        if o.camera ~= nil then aimCamera = o.camera end
        if o.anomaly ~= nil then autoAnomaly = o.anomaly end
        if o.antiAfk ~= nil then
            antiAfkOn = o.antiAfk
            if antiAfkOn then startAntiAfk() else stopAntiAfk() end
        end
        if not autoFarm and not autoBreak then
            stopSuction()
        end
        return { mission = autoMission, farm = autoFarm, break_ = autoBreak, antiAfk = antiAfkOn, progress = autoProgress, teleport = farmTeleport, camera = aimCamera, anomaly = autoAnomaly }
    end,
    antiAfk = {
        set = function(v)
            antiAfkOn = v and true or false
            if antiAfkOn then startAntiAfk() else stopAntiAfk() end
            return antiAfkOn
        end,
        pulses = function()
            return antiAfkPulses
        end,
        test = function()
            antiAfkPulse()
            return antiAfkPulses
        end,
    },
    getHud = getHudInstance,
    forceSuction = forceSuction,
    getField = getFieldInstance,
    hudState = getHudState,
    autoProgression = autoProgression,
    goToBase = goToBase,
    setProgress = setProgressToggle,
    canAffordProgression = canAffordProgression,
    reachableLive = reachableLiveSectors,
    findLiveCubePos = findLiveCubePos,
    nearestBlock = function() return nearestBlock() end,
    worldLayout = getWorldLayout,
    densestBug = densestBug,
    zoneReachable = zoneReachable,
    highestReachableZone = highestReachableZone,
    getPullPower = getPullPower,
    suctionRadius = suctionRadius,
    getAim = function() return aimTarget end,
    setCamera = function(v) aimCamera = v and true or false return aimCamera end,
    anomalyStep = function() return anomalyStep(readState()) end,
    anomalyOn = function() return autoAnomaly end,
    liveCount = function() local l = refreshLiveList(false) return l and #l or -1 end,
    refreshLive = function() local l = refreshLiveList(true) return l and #l or -1 end,
}
