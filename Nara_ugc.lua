-- Script path: game:GetService("Players").LocalPlayer.PlayerScripts.ClientMain
-- Modified: Auto Daily / UGC Quest + Anti AFK (Nara UI)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
local Overture = require(ReplicatedStorage:WaitForChild("Overture"))

if ReplicatedStorage:GetAttribute("GameReady") ~= true then
    ReplicatedStorage:GetAttributeChangedSignal("GameReady"):Wait()
end

Overture:LoadLibrary("CatalogRules").include_test_skins(
    Overture:LoadLibrary("CatalogConfig"),
    Overture:LoadLibrary("FeatureConfig").catalog_test_skins == true
)

-- ============================================================
-- 1. LOAD LIBRARY ORIGINAL (tidak diubah)
-- ============================================================
local v1 = {
    "ClientState", "AccessController", "HudController", "ShootController",
    "DesktopController", "ShopController", "BodyController", "WardrobeController",
    "SocialController", "PhoneController", "HouseController", "EquipmentController",
    "StatusController", "NameplateController", "RatingController", "PromoController",
    "PublicProfileController", "GuestController", "GateFx", "BuildController",
    "BuildUi", "TycoonController", "OnboardingController", "WeekRewardController",
    "DailyController", "UgcController", "SnowController", "SprintController",
    "StoreShowcase", "SeatPrompts", "StudioFocus", "SettingsController",
    "PromptPlate", "DevController",
}

for i, j in v1, nil, nil do
    local library_2 = Overture:LoadLibrary(j)
    if type(library_2) ~= "table" or type(library_2.init) ~= "function" then
        warn(("[ClientMain] у %* нет init() — пропускаю"):format(j))
    else
        local success, result = pcall(library_2.init)
        if not success then
            warn(("[ClientMain] %*.init() упал: %*"):format(j, result))
        end
    end
end

print("[ClientMain] клиент запущен")

-- ============================================================
-- 2. KONFIGURASI AUTO FEATURES
-- ============================================================
local Config = {
    AutoDailyQuest  = true,
    AutoUgcQuest    = true,
    AutoClaimUgc    = true,
    AntiAFK         = true,

    -- Interval (detik)
    DailyInterval   = 30,
    UgcInterval     = 20,
    ClaimInterval   = 15,
    AfkInterval     = 60,
}

-- ============================================================
-- 3. HELPER: Ambil library controller
-- ============================================================
local DailyController = Overture:LoadLibrary("DailyController")
local UgcController   = Overture:LoadLibrary("UgcController")

-- Safe call helper
local function safeCall(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        warn("[Auto] error:", err)
    end
    return ok
end

-- ============================================================
-- 4. AUTO DAILY QUEST
-- ============================================================
local function runDailyQuest()
    if not Config.AutoDailyQuest then return end
    if not DailyController then return end

    -- Coba beberapa kemungkinan method
    if type(DailyController.claimAll) == "function" then
        safeCall(DailyController.claimAll)
    end
    if type(DailyController.completeAll) == "function" then
        safeCall(DailyController.completeAll)
    end
    if type(DailyController.refresh) == "function" then
        safeCall(DailyController.refresh)
    end

    -- Fallback: panggil semua method yang namanya mengandung "claim"/"complete"
    for name, fn in pairs(DailyController) do
        if type(fn) == "function" then
            local lower = name:lower()
            if lower:find("claim") or lower:find("complete") or lower:find("take") then
                safeCall(fn)
            end
        end
    end
end

-- ============================================================
-- 5. AUTO UGC QUEST + AUTO CLAIM UGC
-- ============================================================
local function runUgcQuest()
    if not Config.AutoUgcQuest then return end
    if not UgcController then return end

    for name, fn in pairs(UgcController) do
        if type(fn) == "function" then
            local lower = name:lower()
            if lower:find("claim") or lower:find("complete") or lower:find("quest") then
                safeCall(fn)
            end
        end
    end
end

local function runUgcClaim()
    if not Config.AutoClaimUgc then return end
    if not UgcController then return end

    for name, fn in pairs(UgcController) do
        if type(fn) == "function" then
            local lower = name:lower()
            if lower:find("claim") or lower:find("reward") or lower:find("collect") then
                safeCall(fn)
            end
        end
    end
end

-- ============================================================
-- 6. ANTI AFK
-- ============================================================
local function antiAfk()
    if not Config.AntiAFK then return end
    -- VirtualUser anti idle
    safeCall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton1(Vector2.new(0, 0))
    end)
    -- Reset idle timer
    LocalPlayer.Idled:Connect(function()
        if Config.AntiAFK then
            safeCall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton1(Vector2.new(0, 0))
            end)
        end
    end)
end

-- ============================================================
-- 7. LOOP AUTO
-- ============================================================
task.spawn(function()
    while task.wait(Config.DailyInterval) do
        runDailyQuest()
    end
end)

task.spawn(function()
    while task.wait(Config.UgcInterval) do
        runUgcQuest()
    end
end)

task.spawn(function()
    while task.wait(Config.ClaimInterval) do
        runUgcClaim()
    end
end)

task.spawn(function()
    while task.wait(Config.AfkInterval) do
        antiAfk()
    end
end)

-- ============================================================
-- 8. UI KEREN — NARA UI
-- ============================================================
local function createNaraUI()
    local ScreenGui = Instance.new("ScreenGui")
    ScreenGui.Name = "NaraAutoUI"
    ScreenGui.ResetOnSpawn = false
    ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    ScreenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")

    -- Main Frame
    local Main = Instance.new("Frame")
    Main.Name = "Main"
    Main.Size = UDim2.new(0, 320, 0, 420)
    Main.Position = UDim2.new(0.5, -160, 0.5, -210)
    Main.BackgroundColor3 = Color3.fromRGB(18, 18, 28)
    Main.BorderSizePixel = 0
    Main.ClipsDescendants = true
    Main.Parent = ScreenGui

    -- Corner
    local Corner = Instance.new("UICorner")
    Corner.CornerRadius = UDim.new(0, 14)
    Corner.Parent = Main

    -- Gradient background
    local Gradient = Instance.new("UIGradient")
    Gradient.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(30, 25, 55)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(15, 15, 25)),
    })
    Gradient.Rotation = 45
    Gradient.Parent = Main

    -- Stroke
    local Stroke = Instance.new("UIStroke")
    Stroke.Color = Color3.fromRGB(120, 80, 255)
    Stroke.Thickness = 1.5
    Stroke.Transparency = 0.3
    Stroke.Parent = Main

    -- Title Bar
    local TitleBar = Instance.new("Frame")
    TitleBar.Name = "TitleBar"
    TitleBar.Size = UDim2.new(1, 0, 0, 50)
    TitleBar.BackgroundColor3 = Color3.fromRGB(25, 22, 45)
    TitleBar.BorderSizePixel = 0
    TitleBar.Parent = Main

    local TitleCorner = Instance.new("UICorner")
    TitleCorner.CornerRadius = UDim.new(0, 14)
    TitleCorner.Parent = TitleBar

    local Title = Instance.new("TextLabel")
    Title.Name = "Title"
    Title.Size = UDim2.new(1, -60, 1, 0)
    Title.Position = UDim2.new(0, 20, 0, 0)
    Title.BackgroundTransparency = 1
    Title.Text = "✨ NARA AUTO UI ✨"
    Title.TextColor3 = Color3.fromRGB(200, 180, 255)
    Title.TextSize = 18
    Title.Font = Enum.Font.GothamBold
    Title.TextXAlignment = Enum.TextXAlignment.Left
    Title.Parent = TitleBar

    -- Minimize Button
    local MinBtn = Instance.new("TextButton")
    MinBtn.Name = "MinBtn"
    MinBtn.Size = UDim2.new(0, 36, 0, 36)
    MinBtn.Position = UDim2.new(1, -46, 0, 7)
    MinBtn.BackgroundColor3 = Color3.fromRGB(60, 45, 110)
    MinBtn.Text = "—"
    MinBtn.TextColor3 = Color3.fromRGB(220, 200, 255)
    MinBtn.TextSize = 18
    MinBtn.Font = Enum.Font.GothamBold
    MinBtn.AutoButtonColor = false
    MinBtn.Parent = TitleBar

    local MinCorner = Instance.new("UICorner")
    MinCorner.CornerRadius = UDim.new(0, 8)
    MinCorner.Parent = MinBtn

    -- Scroll Frame
    local Scroll = Instance.new("ScrollingFrame")
    Scroll.Name = "Scroll"
    Scroll.Size = UDim2.new(1, -20, 1, -70)
    Scroll.Position = UDim2.new(0, 10, 0, 60)
    Scroll.BackgroundTransparency = 1
    Scroll.BorderSizePixel = 0
    Scroll.ScrollBarThickness = 4
    Scroll.ScrollBarImageColor3 = Color3.fromRGB(120, 80, 255)
    Scroll.CanvasSize = UDim2.new(0, 0, 0, 320)
    Scroll.Parent = Main

    local Layout = Instance.new("UIListLayout")
    Layout.Padding = UDim.new(0, 10)
    Layout.SortOrder = Enum.SortOrder.LayoutOrder
    Layout.Parent = Scroll

    -- Toggle helper
    local function createToggle(name, default, callback)
        local Btn = Instance.new("TextButton")
        Btn.Name = name
        Btn.Size = UDim2.new(1, 0, 0, 48)
        Btn.BackgroundColor3 = Color3.fromRGB(28, 26, 44)
        Btn.Text = ""
        Btn.AutoButtonColor = false
        Btn.Parent = Scroll

        local BtnCorner = Instance.new("UICorner")
        BtnCorner.CornerRadius = UDim.new(0, 10)
        BtnCorner.Parent = Btn

        local BtnStroke = Instance.new("UIStroke")
        BtnStroke.Color = Color3.fromRGB(80, 60, 160)
        BtnStroke.Thickness = 1
        BtnStroke.Transparency = 0.4
        BtnStroke.Parent = Btn

        local Label = Instance.new("TextLabel")
        Label.Size = UDim2.new(1, -70, 1, 0)
        Label.Position = UDim2.new(0, 14, 0, 0)
        Label.BackgroundTransparency = 1
        Label.Text = name
        Label.TextColor3 = Color3.fromRGB(230, 220, 255)
        Label.TextSize = 14
        Label.Font = Enum.Font.GothamMedium
        Label.TextXAlignment = Enum.TextXAlignment.Left
        Label.Parent = Btn

        local Switch = Instance.new("Frame")
        Switch.Size = UDim2.new(0, 46, 0, 24)
        Switch.Position = UDim2.new(1, -56, 0.5, -12)
        Switch.BackgroundColor3 = default and Color3.fromRGB(120, 80, 255) or Color3.fromRGB(50, 50, 70)
        Switch.BorderSizePixel = 0
        Switch.Parent = Btn

        local SwitchCorner = Instance.new("UICorner")
        SwitchCorner.CornerRadius = UDim.new(0, 12)
        SwitchCorner.Parent = Switch

        local Knob = Instance.new("Frame")
        Knob.Size = UDim2.new(0, 18, 0, 18)
        Knob.Position = default and UDim2.new(1, -22, 0.5, -9) or UDim2.new(0, 4, 0.5, -9)
        Knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        Knob.BorderSizePixel = 0
        Knob.Parent = Switch

        local KnobCorner = Instance.new("UICorner")
        KnobCorner.CornerRadius = UDim.new(0, 9)
        KnobCorner.Parent = Knob

        local state = default

        local function update()
            TweenService:Create(Switch, TweenInfo.new(0.2), {
                BackgroundColor3 = state and Color3.fromRGB(120, 80, 255) or Color3.fromRGB(50, 50, 70)
            }):Play()
            TweenService:Create(Knob, TweenInfo.new(0.2), {
                Position = state and UDim2.new(1, -22, 0.5, -9) or UDim2.new(0, 4, 0.5, -9)
            }):Play()
        end

        Btn.MouseButton1Click:Connect(function()
            state = not state
            update()
            if callback then callback(state) end
        end)

        return Btn
    end

    -- Toggles
    createToggle("Auto Daily Quest", Config.AutoDailyQuest, function(v) Config.AutoDailyQuest = v end)
    createToggle("Auto UGC Quest", Config.AutoUgcQuest, function(v) Config.AutoUgcQuest = v end)
    createToggle("Auto Claim UGC", Config.AutoClaimUgc, function(v) Config.AutoClaimUgc = v end)
    createToggle("Anti AFK", Config.AntiAFK, function(v) Config.AntiAFK = v end)

    -- Status label
    local Status = Instance.new("TextLabel")
    Status.Name = "Status"
    Status.Size = UDim2.new(1, 0, 0, 30)
    Status.BackgroundTransparency = 1
    Status.Text = "Status: Running ✅"
    Status.TextColor3 = Color3.fromRGB(150, 255, 180)
    Status.TextSize = 12
    Status.Font = Enum.Font.GothamMedium
    Status.Parent = Scroll

    -- Drag support
    local dragging, dragInput, dragStart, startPos
    TitleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            dragStart = input.Position
            startPos = Main.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)
    TitleBar.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement then
            dragInput = input
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if input == dragInput and dragging then
            local delta = input.Position - dragStart
            Main.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)

    -- Minimize
    local minimized = false
    MinBtn.MouseButton1Click:Connect(function()
        minimized = not minimized
        TweenService:Create(Main, TweenInfo.new(0.25), {
            Size = minimized and UDim2.new(0, 320, 0, 50) or UDim2.new(0, 320, 0, 420)
        }):Play()
        Scroll.Visible = not minimized
    end)

    return ScreenGui
end

createNaraUI()
print("[Nara UI] Auto features aktif!")
