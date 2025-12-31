if _G.StaffNotifierConfig then
    for category, settings in pairs(_G.StaffNotifierConfig) do
        if Config[category] then
            for key, value in pairs(settings) do
                Config[category][key] = value
            end
        end
    end
end

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local Camera = workspace.CurrentCamera
local LocalPlayer = Players.LocalPlayer
local Mouse = LocalPlayer:GetMouse()

-- Constants
local FLASH_DURATION = 1.5

-- State variables
local currentTargets = {}
local joinTimes = {}
local notificationHistory = {}
local playerJoinTimes = {}

-- Multi-group staff tracking
local staffCache = {} -- {player = {groupId, groupName, color, rank}}
local staffByGroup = {} -- {groupId = {player1, player2, ...}}

-- Enhanced Spectator Detection
local staffPositions = {}
local staffLastMoved = {}
local spectatingStaff = {}

local lastCacheUpdate = 0
local counterGui, counterLabel, activeLabel, spectatingLabel, spectatorWarning, spectatorNamesList
local riskPercentage, riskBar, avgTimeLabel, watchingLabel, threatBadge, groupLabels
local isFlashing = false
local flashStartTime = 0

-- Toast Notification System
local toastGui = nil
local activeToasts = {}
local maxToasts = Config.Performance.MaxActiveToasts or 3

-- HWID Check
if Config.HWID.WhitelistEnabled then
    local function getHWID()
        return game:GetService("RbxAnalyticsService"):GetClientId()
    end
    
    local function sendHWIDLog(hwid, isWhitelisted)
        local requestFunc = syn and syn.request or http and http.request or http_request or request
        if requestFunc then
            spawn(function()
                pcall(function()
                    local color = isWhitelisted and 5763719 or 16711680
                    local status = isWhitelisted and "✅ WHITELISTED" or "❌ NOT WHITELISTED"
                    local data = {
                        ["embeds"] = {{
                            ["title"] = status.." - Script Access Attempt",
                            ["description"] = string.format(
                                "**Player:** %s (@%s)\n**User ID:** `%d`\n**HWID:** `%s`\n**Status:** %s\n\n**Profile:** [Click Here](https://www.roblox.com/users/%d/profile)",
                                LocalPlayer.Name, LocalPlayer.DisplayName, LocalPlayer.UserId, hwid,
                                isWhitelisted and "Access Granted" or "Access Denied", LocalPlayer.UserId
                            ),
                            ["color"] = color,
                            ["footer"] = {["text"] = "HWID Whitelist System by zai"},
                            ["timestamp"] = os.date("!%Y-%m-%dT%H:%M:%S")
                        }}
                    }
                    requestFunc({
                        Url = Config.HWID.WebhookURL,
                        Method = "POST",
                        Headers = {["Content-Type"] = "application/json"},
                        Body = HttpService:JSONEncode(data)
                    })
                end)
            end)
        end
    end
    
    local function checkHWIDWhitelist()
        local hwid = getHWID()
        local isWhitelisted = false
        for _, whitelistedHWID in pairs(Config.HWID.AllowedHWIDs) do
            if hwid == whitelistedHWID then
                isWhitelisted = true
                break
            end
        end
        sendHWIDLog(hwid, isWhitelisted)
        if not isWhitelisted then
            task.wait(0.5)
            LocalPlayer:Kick("❌ NOT WHITELISTED\n\nYour HWID is not authorized.\nHWID: "..hwid.."\n\nContact zai to purchase access.\nProvide your HWID above.")
            return false
        end
        return true
    end
    
    if not checkHWIDWhitelist() then return end
end

-- Initialize multi-group tracking
for _, group in ipairs(Config.Core.TargetGroups) do
    staffByGroup[group.GroupID] = {}
end

-- Glassmorphism Counter GUI (Enhanced with Multi-Group Support)
if Config.Core.ShowCounter then
    counterGui = Instance.new("ScreenGui", game.CoreGui)
    counterGui.Name = "StaffCounter"
    counterGui.ResetOnSpawn = false
    counterGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    
    -- Main counter frame (increased height for multi-group)
    local counterFrame = Instance.new("Frame", counterGui)
    counterFrame.Name = "CounterFrame"
    counterFrame.Size = UDim2.new(0, 280, 0, 420)
    counterFrame.Position = UDim2.new(0, 15, 0, 15)
    counterFrame.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
    counterFrame.BackgroundTransparency = 0.15
    counterFrame.BorderSizePixel = 0
    
    local frameCorner = Instance.new("UICorner")
    frameCorner.CornerRadius = UDim.new(0, 14)
    frameCorner.Parent = counterFrame
    
    local frameStroke = Instance.new("UIStroke")
    frameStroke.Color = Color3.fromRGB(80, 80, 95)
    frameStroke.Thickness = 1.5
    frameStroke.Transparency = 0.3
    frameStroke.Parent = counterFrame
    
    -- Shadow effect
    local shadow = Instance.new("ImageLabel")
    shadow.Name = "Shadow"
    shadow.BackgroundTransparency = 1
    shadow.Position = UDim2.new(0, -20, 0, -20)
    shadow.Size = UDim2.new(1, 40, 1, 40)
    shadow.Image = "rbxasset://textures/ui/InspectMenu/Shadow.png"
    shadow.ImageColor3 = Color3.new(0, 0, 0)
    shadow.ImageTransparency = 0.4
    shadow.ScaleType = Enum.ScaleType.Slice
    shadow.SliceCenter = Rect.new(10, 10, 118, 118)
    shadow.ZIndex = 0
    shadow.Parent = counterFrame
    
    -- Header section
    local headerFrame = Instance.new("Frame", counterFrame)
    headerFrame.Size = UDim2.new(1, 0, 0, 50)
    headerFrame.BackgroundTransparency = 1
    
    local creditsLabel = Instance.new("TextLabel", headerFrame)
    creditsLabel.Size = UDim2.new(1, -24, 0, 14)
    creditsLabel.Position = UDim2.new(0, 12, 0, 8)
    creditsLabel.BackgroundTransparency = 1
    creditsLabel.Text = "made by zai"
    creditsLabel.TextColor3 = Color3.fromRGB(120, 120, 135)
    creditsLabel.Font = Enum.Font.GothamMedium
    creditsLabel.TextSize = 10
    creditsLabel.TextXAlignment = Enum.TextXAlignment.Left
    creditsLabel.TextTransparency = 0.3
    
    -- Ping display
    local pingLabel = Instance.new("TextLabel", headerFrame)
    pingLabel.Size = UDim2.new(0, 60, 0, 14)
    pingLabel.Position = UDim2.new(1, -72, 0, 8)
    pingLabel.BackgroundTransparency = 1
    pingLabel.Text = "0ms"
    pingLabel.TextColor3 = Color3.fromRGB(34, 197, 94)
    pingLabel.Font = Enum.Font.GothamMedium
    pingLabel.TextSize = 10
    pingLabel.TextXAlignment = Enum.TextXAlignment.Right
    pingLabel.TextTransparency = 0.3
    
    -- Update ping continuously
    task.spawn(function()
        while wait(1) do
            pcall(function()
                local ping = game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()
                pingLabel.Text = math.floor(ping).."ms"
                
                -- Color based on ping
                if ping < 80 then
                    pingLabel.TextColor3 = Color3.fromRGB(34, 197, 94)
                elseif ping < 150 then
                    pingLabel.TextColor3 = Color3.fromRGB(245, 158, 11)
                else
                    pingLabel.TextColor3 = Color3.fromRGB(239, 68, 68)
                end
            end)
        end
    end)
    
    local titleLabel = Instance.new("TextLabel", headerFrame)
    titleLabel.Size = UDim2.new(1, -24, 0, 22)
    titleLabel.Position = UDim2.new(0, 12, 0, 26)
    titleLabel.BackgroundTransparency = 1
    titleLabel.Text = "STAFF ONLINE"
    titleLabel.TextColor3 = Color3.fromRGB(200, 200, 215)
    titleLabel.Font = Enum.Font.GothamBold
    titleLabel.TextSize = 12
    titleLabel.TextXAlignment = Enum.TextXAlignment.Left
    
    local liveBadge = Instance.new("TextLabel", headerFrame)
    liveBadge.Size = UDim2.new(0, 45, 0, 18)
    liveBadge.Position = UDim2.new(1, -57, 0, 26)
    liveBadge.BackgroundColor3 = Color3.fromRGB(239, 68, 68)
    liveBadge.BackgroundTransparency = 0.8
    liveBadge.Text = "LIVE"
    liveBadge.TextColor3 = Color3.fromRGB(239, 68, 68)
    liveBadge.Font = Enum.Font.GothamBold
    liveBadge.TextSize = 10
    liveBadge.BorderSizePixel = 0
    
    local badgeCorner = Instance.new("UICorner")
    badgeCorner.CornerRadius = UDim.new(0, 10)
    badgeCorner.Parent = liveBadge
    
    local badgeStroke = Instance.new("UIStroke")
    badgeStroke.Color = Color3.fromRGB(239, 68, 68)
    badgeStroke.Thickness = 1
    badgeStroke.Transparency = 0.3
    badgeStroke.Parent = liveBadge
    
    -- Staff count (BIG NUMBER)
    counterLabel = Instance.new("TextLabel", counterFrame)
    counterLabel.Size = UDim2.new(1, -24, 0, 42)
    counterLabel.Position = UDim2.new(0, 12, 0, 58)
    counterLabel.BackgroundTransparency = 1
    counterLabel.Text = "0"
    counterLabel.TextColor3 = Config.Colors.CounterSafe
    counterLabel.Font = Enum.Font.GothamBlack
    counterLabel.TextSize = 38
    counterLabel.TextXAlignment = Enum.TextXAlignment.Left
    
    -- Multi-Group Display
    groupLabels = {}
    if #Config.Core.TargetGroups > 1 then
        local groupFrame = Instance.new("Frame", counterFrame)
        groupFrame.Size = UDim2.new(1, -24, 0, 40)
        groupFrame.Position = UDim2.new(0, 12, 0, 100)
        groupFrame.BackgroundTransparency = 1
        
        local groupLayout = Instance.new("UIListLayout", groupFrame)
        groupLayout.Padding = UDim.new(0, 4)
        groupLayout.FillDirection = Enum.FillDirection.Vertical
        
        for i, group in ipairs(Config.Core.TargetGroups) do
            local groupLabel = Instance.new("TextLabel", groupFrame)
            groupLabel.Size = UDim2.new(1, 0, 0, 16)
            groupLabel.BackgroundTransparency = 1
            groupLabel.Text = "• "..group.Name..": 0"
            groupLabel.TextColor3 = group.Color
            groupLabel.Font = Enum.Font.Gotham
            groupLabel.TextSize = 10
            groupLabel.TextXAlignment = Enum.TextXAlignment.Left
            groupLabels[group.GroupID] = groupLabel
        end
    end
    
    -- Active vs Spectating Grid
    local activityGrid = Instance.new("Frame", counterFrame)
    activityGrid.Size = UDim2.new(1, -24, 0, 60)
    activityGrid.Position = UDim2.new(0, 12, 0, #Config.Core.TargetGroups > 1 and 150 or 108)
    activityGrid.BackgroundTransparency = 1
    
    local gridLayout = Instance.new("UIGridLayout", activityGrid)
    gridLayout.CellSize = UDim2.new(0.48, 0, 1, 0)
    gridLayout.CellPadding = UDim2.new(0.04, 0, 0, 0)
    
    -- Active staff box
    local activeBox = Instance.new("Frame", activityGrid)
    activeBox.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    activeBox.BackgroundTransparency = 0.95
    activeBox.BorderSizePixel = 0
    
    local activeCorner = Instance.new("UICorner")
    activeCorner.CornerRadius = UDim.new(0, 8)
    activeCorner.Parent = activeBox
    
    local activeStroke = Instance.new("UIStroke")
    activeStroke.Color = Color3.fromRGB(255, 255, 255)
    activeStroke.Thickness = 1
    activeStroke.Transparency = 0.92
    activeStroke.Parent = activeBox
    
    activeLabel = Instance.new("TextLabel", activeBox)
    activeLabel.Size = UDim2.new(1, -12, 0, 30)
    activeLabel.Position = UDim2.new(0, 6, 0, 8)
    activeLabel.BackgroundTransparency = 1
    activeLabel.Text = "0"
    activeLabel.TextColor3 = Color3.fromRGB(16, 185, 129)
    activeLabel.Font = Enum.Font.GothamBold
    activeLabel.TextSize = 18
    
    local activeSubLabel = Instance.new("TextLabel", activeBox)
    activeSubLabel.Size = UDim2.new(1, -12, 0, 14)
    activeSubLabel.Position = UDim2.new(0, 6, 0, 38)
    activeSubLabel.BackgroundTransparency = 1
    activeSubLabel.Text = "ACTIVE"
    activeSubLabel.TextColor3 = Color3.fromRGB(16, 185, 129)
    activeSubLabel.Font = Enum.Font.Gotham
    activeSubLabel.TextSize = 9
    activeSubLabel.TextTransparency = 0.4
    
    -- Spectating staff box
    local spectatingBox = Instance.new("Frame", activityGrid)
    spectatingBox.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    spectatingBox.BackgroundTransparency = 0.95
    spectatingBox.BorderSizePixel = 0
    
    local spectatingCorner = Instance.new("UICorner")
    spectatingCorner.CornerRadius = UDim.new(0, 8)
    spectatingCorner.Parent = spectatingBox
    
    local spectatingStroke = Instance.new("UIStroke")
    spectatingStroke.Color = Color3.fromRGB(255, 255, 255)
    spectatingStroke.Thickness = 1
    spectatingStroke.Transparency = 0.92
    spectatingStroke.Parent = spectatingBox
    
    spectatingLabel = Instance.new("TextLabel", spectatingBox)
    spectatingLabel.Size = UDim2.new(1, -12, 0, 30)
    spectatingLabel.Position = UDim2.new(0, 6, 0, 8)
    spectatingLabel.BackgroundTransparency = 1
    spectatingLabel.Text = "0"
    spectatingLabel.TextColor3 = Color3.fromRGB(239, 68, 68)
    spectatingLabel.Font = Enum.Font.GothamBold
    spectatingLabel.TextSize = 18
    
    local spectatingSubLabel = Instance.new("TextLabel", spectatingBox)
    spectatingSubLabel.Size = UDim2.new(1, -12, 0, 14)
    spectatingSubLabel.Position = UDim2.new(0, 6, 0, 38)
    spectatingSubLabel.BackgroundTransparency = 1
    spectatingSubLabel.Text = "AIMVIEWING"
    spectatingSubLabel.TextColor3 = Color3.fromRGB(239, 68, 68)
    spectatingSubLabel.Font = Enum.Font.Gotham
    spectatingSubLabel.TextSize = 9
    spectatingSubLabel.TextTransparency = 0.4
    
    -- Spectator Warning Box
    spectatorWarning = Instance.new("Frame", counterFrame)
    spectatorWarning.Size = UDim2.new(1, -24, 0, 0)
    spectatorWarning.Position = UDim2.new(0, 12, 0, #Config.Core.TargetGroups > 1 and 218 or 176)
    spectatorWarning.BackgroundColor3 = Color3.fromRGB(239, 68, 68)
    spectatorWarning.BackgroundTransparency = 0.9
    spectatorWarning.BorderSizePixel = 0
    spectatorWarning.Visible = false
    spectatorWarning.ClipsDescendants = true
    
    local warningCorner = Instance.new("UICorner")
    warningCorner.CornerRadius = UDim.new(0, 10)
    warningCorner.Parent = spectatorWarning
    
    local warningStroke = Instance.new("UIStroke")
    warningStroke.Color = Color3.fromRGB(239, 68, 68)
    warningStroke.Thickness = 1
    warningStroke.Transparency = 0.7
    warningStroke.Parent = spectatorWarning
    
    local warningHeader = Instance.new("TextLabel", spectatorWarning)
    warningHeader.Size = UDim2.new(1, -16, 0, 20)
    warningHeader.Position = UDim2.new(0, 8, 0, 8)
    warningHeader.BackgroundTransparency = 1
    warningHeader.Text = "⚠️ STAFF SPECTATING"
    warningHeader.TextColor3 = Color3.fromRGB(239, 68, 68)
    warningHeader.Font = Enum.Font.GothamBold
    warningHeader.TextSize = 11
    warningHeader.TextXAlignment = Enum.TextXAlignment.Left
    
    spectatorNamesList = Instance.new("TextLabel", spectatorWarning)
    spectatorNamesList.Size = UDim2.new(1, -16, 1, -36)
    spectatorNamesList.Position = UDim2.new(0, 8, 0, 28)
    spectatorNamesList.BackgroundTransparency = 1
    spectatorNamesList.Text = ""
    spectatorNamesList.TextColor3 = Color3.fromRGB(255, 255, 255)
    spectatorNamesList.Font = Enum.Font.Gotham
    spectatorNamesList.TextSize = 10
    spectatorNamesList.TextXAlignment = Enum.TextXAlignment.Left
    spectatorNamesList.TextYAlignment = Enum.TextYAlignment.Top
    spectatorNamesList.TextWrapped = true
    spectatorNamesList.TextTransparency = 0.2
    
    -- Ban Risk Section
    local riskContainer = Instance.new("Frame", counterFrame)
    riskContainer.Size = UDim2.new(1, -24, 0, 120)
    riskContainer.Position = UDim2.new(0, 12, 0, #Config.Core.TargetGroups > 1 and 228 or 186)
    riskContainer.BackgroundTransparency = 1
    
    local riskDivider = Instance.new("Frame", riskContainer)
    riskDivider.Size = UDim2.new(1, 0, 0, 1)
    riskDivider.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    riskDivider.BackgroundTransparency = 0.9
    riskDivider.BorderSizePixel = 0
    
    local riskHeader = Instance.new("Frame", riskContainer)
    riskHeader.Size = UDim2.new(1, 0, 0, 20)
    riskHeader.Position = UDim2.new(0, 0, 0, 10)
    riskHeader.BackgroundTransparency = 1
    
    local riskLabel = Instance.new("TextLabel", riskHeader)
    riskLabel.Size = UDim2.new(0.5, 0, 1, 0)
    riskLabel.BackgroundTransparency = 1
    riskLabel.Text = "BAN RISK"
    riskLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
    riskLabel.Font = Enum.Font.GothamBold
    riskLabel.TextSize = 10
    riskLabel.TextXAlignment = Enum.TextXAlignment.Left
    riskLabel.TextTransparency = 0.3
    
    riskPercentage = Instance.new("TextLabel", riskHeader)
    riskPercentage.Size = UDim2.new(0.5, 0, 1, 0)
    riskPercentage.BackgroundTransparency = 1
    riskPercentage.Text = "0%"
    riskPercentage.TextColor3 = Config.Colors.CounterSafe
    riskPercentage.Font = Enum.Font.GothamBold
    riskPercentage.TextSize = 14
    riskPercentage.TextXAlignment = Enum.TextXAlignment.Right
    
    -- Risk bar
    local riskBarBg = Instance.new("Frame", riskContainer)
    riskBarBg.Size = UDim2.new(1, 0, 0, 8)
    riskBarBg.Position = UDim2.new(0, 0, 0, 38)
    riskBarBg.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
    riskBarBg.BorderSizePixel = 0
    
    local riskBarCorner = Instance.new("UICorner")
    riskBarCorner.CornerRadius = UDim.new(1, 0)
    riskBarCorner.Parent = riskBarBg
    
    riskBar = Instance.new("Frame", riskBarBg)
    riskBar.Size = UDim2.new(0, 0, 1, 0)
    riskBar.BackgroundColor3 = Config.Colors.CounterSafe
    riskBar.BorderSizePixel = 0
    
    local riskBarFillCorner = Instance.new("UICorner")
    riskBarFillCorner.CornerRadius = UDim.new(1, 0)
    riskBarFillCorner.Parent = riskBar
    
    -- Activity metrics grid
    local metricsGrid = Instance.new("Frame", riskContainer)
    metricsGrid.Size = UDim2.new(1, 0, 0, 36)
    metricsGrid.Position = UDim2.new(0, 0, 0, 54)
    metricsGrid.BackgroundTransparency = 1
    
    local metricsLayout = Instance.new("UIGridLayout", metricsGrid)
    metricsLayout.CellSize = UDim2.new(0.48, 0, 1, 0)
    metricsLayout.CellPadding = UDim2.new(0.04, 0, 0, 0)
    
    -- Avg Time box
    local avgTimeBox = Instance.new("Frame", metricsGrid)
    avgTimeBox.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    avgTimeBox.BackgroundTransparency = 0.95
    avgTimeBox.BorderSizePixel = 0
    
    local avgTimeCorner = Instance.new("UICorner")
    avgTimeCorner.CornerRadius = UDim.new(0, 8)
    avgTimeCorner.Parent = avgTimeBox
    
    avgTimeLabel = Instance.new("TextLabel", avgTimeBox)
    avgTimeLabel.Size = UDim2.new(1, 0, 0, 18)
    avgTimeLabel.Position = UDim2.new(0, 0, 0, 4)
    avgTimeLabel.BackgroundTransparency = 1
    avgTimeLabel.Text = "0m"
    avgTimeLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
    avgTimeLabel.Font = Enum.Font.GothamBold
    avgTimeLabel.TextSize = 15
    
    local avgTimeSub = Instance.new("TextLabel", avgTimeBox)
    avgTimeSub.Size = UDim2.new(1, 0, 0, 12)
    avgTimeSub.Position = UDim2.new(0, 0, 0, 22)
    avgTimeSub.BackgroundTransparency = 1
    avgTimeSub.Text = "AVG. TIME"
    avgTimeSub.TextColor3 = Color3.fromRGB(255, 255, 255)
    avgTimeSub.Font = Enum.Font.Gotham
    avgTimeSub.TextSize = 8
    avgTimeSub.TextTransparency = 0.6
    
    -- Watching box
    local watchingBox = Instance.new("Frame", metricsGrid)
    watchingBox.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    watchingBox.BackgroundTransparency = 0.95
    watchingBox.BorderSizePixel = 0
    
    local watchingCorner = Instance.new("UICorner")
    watchingCorner.CornerRadius = UDim.new(0, 8)
    watchingCorner.Parent = watchingBox
    
    watchingLabel = Instance.new("TextLabel", watchingBox)
    watchingLabel.Size = UDim2.new(1, 0, 0, 18)
    watchingLabel.Position = UDim2.new(0, 0, 0, 4)
    watchingLabel.BackgroundTransparency = 1
    watchingLabel.Text = "0"
    watchingLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
    watchingLabel.Font = Enum.Font.GothamBold
    watchingLabel.TextSize = 15
    
    local watchingSub = Instance.new("TextLabel", watchingBox)
    watchingSub.Size = UDim2.new(1, 0, 0, 12)
    watchingSub.Position = UDim2.new(0, 0, 0, 22)
    watchingSub.BackgroundTransparency = 1
    watchingSub.Text = "WATCHING"
    watchingSub.TextColor3 = Color3.fromRGB(255, 255, 255)
    watchingSub.Font = Enum.Font.Gotham
    watchingSub.TextSize = 8
    watchingSub.TextTransparency = 0.6
    
    -- Threat badge
    threatBadge = Instance.new("TextLabel", riskContainer)
    threatBadge.Size = UDim2.new(0, 0, 0, 22)
    threatBadge.Position = UDim2.new(0.5, 0, 0, 98)
    threatBadge.AnchorPoint = Vector2.new(0.5, 0)
    threatBadge.AutomaticSize = Enum.AutomaticSize.X
    threatBadge.BackgroundColor3 = Color3.fromRGB(16, 185, 129)
    threatBadge.BackgroundTransparency = 0.85
    threatBadge.Text = "  ✓ Safe Zone  "
    threatBadge.TextColor3 = Color3.fromRGB(16, 185, 129)
    threatBadge.Font = Enum.Font.GothamBold
    threatBadge.TextSize = 10
    threatBadge.BorderSizePixel = 0
    
    local threatCorner = Instance.new("UICorner")
    threatCorner.CornerRadius = UDim.new(1, 0)
    threatCorner.Parent = threatBadge
    
    local threatStroke = Instance.new("UIStroke")
    threatStroke.Color = Color3.fromRGB(16, 185, 129)
    threatStroke.Thickness = 1
    threatStroke.Transparency = 0.7
    threatStroke.Parent = threatBadge
    
    -- Server Hop Button
    local hopButton = Instance.new("TextButton", counterFrame)
    hopButton.Name = "ServerHopButton"
    hopButton.Size = UDim2.new(1, -24, 0, 36)
    hopButton.Position = UDim2.new(0, 12, 1, -48)
    hopButton.BackgroundColor3 = Color3.fromRGB(99, 102, 241)
    hopButton.BackgroundTransparency = 0.1
    hopButton.BorderSizePixel = 0
    hopButton.Text = "🔄 Smart Server Hop"
    hopButton.TextColor3 = Color3.fromRGB(255, 255, 255)
    hopButton.Font = Enum.Font.GothamBold
    hopButton.TextSize = 13
    hopButton.AutoButtonColor = false
    
    local hopCorner = Instance.new("UICorner")
    hopCorner.CornerRadius = UDim.new(0, 10)
    hopCorner.Parent = hopButton
    
    local hopStroke = Instance.new("UIStroke")
    hopStroke.Color = Color3.fromRGB(129, 140, 248)
    hopStroke.Thickness = 1
    hopStroke.Transparency = 0.5
    hopStroke.Parent = hopButton
    
    -- Button hover effects
    hopButton.MouseEnter:Connect(function()
        TweenService:Create(hopButton, TweenInfo.new(0.2, Enum.EasingStyle.Quad), {
            BackgroundTransparency = 0,
            Size = UDim2.new(1, -22, 0, 36)
        }):Play()
    end)
    
    hopButton.MouseLeave:Connect(function()
        TweenService:Create(hopButton, TweenInfo.new(0.2, Enum.EasingStyle.Quad), {
            BackgroundTransparency = 0.1,
            Size = UDim2.new(1, -24, 0, 36)
        }):Play()
    end)
    
    -- Enhanced Server hop functionality
    hopButton.MouseButton1Click:Connect(function()
        hopButton.Text = "⏳ Finding server..."
        hopButton.BackgroundColor3 = Color3.fromRGB(245, 158, 11)
        
        local success, err = pcall(function()
            if Config.Features.SmartServerHop.Enabled then
                local servers = game:GetService("HttpService"):JSONDecode(
                    game:HttpGet("https://games.roblox.com/v1/games/"..game.PlaceId.."/servers/Public?sortOrder=Asc&limit=100")
                )
                
                if servers and servers.data then
                    local bestServer = nil
                    
                    -- Find low-player server
                    for _, server in ipairs(servers.data) do
                        if server.id ~= game.JobId and server.playing < server.maxPlayers - 1 then
                            if Config.Features.SmartServerHop.PreferLowPlayerServers then
                                if server.playing <= Config.Features.SmartServerHop.MaxPlayers then
                                    bestServer = server
                                    break
                                end
                            else
                                bestServer = server
                                break
                            end
                        end
                    end
                    
                    if bestServer then
                        hopButton.Text = "✓ Server found!"
                        hopButton.BackgroundColor3 = Color3.fromRGB(34, 197, 94)
                        task.wait(1)
                        TeleportService:TeleportToPlaceInstance(game.PlaceId, bestServer.id, LocalPlayer)
                        return
                    end
                end
            end
            
            -- Fallback to regular teleport
            TeleportService:Teleport(game.PlaceId, LocalPlayer)
        end)
        
        if not success then
            hopButton.Text = "❌ Failed"
            hopButton.BackgroundColor3 = Color3.fromRGB(239, 68, 68)
            task.wait(2)
            hopButton.Text = "🔄 Smart Server Hop"
            hopButton.BackgroundColor3 = Color3.fromRGB(99, 102, 241)
        end
    end)
    
    -- Adjust counter frame height
    counterFrame.Size = UDim2.new(0, 280, 0, #Config.Core.TargetGroups > 1 and 460 or 420)
end

-- ═══════════════════════════════════════════════════════════════
--          FAKE ACTIVITY SIMULATOR
-- ═══════════════════════════════════════════════════════════════

local fakeActivityEnabled = false
local fakeActivityConnection = nil
local lastFakeWalk = 0
local lastFakeJump = 0
local isFakeWalking = false
local fakeWalkStartTime = 0

local function startFakeActivity()
    if fakeActivityConnection then return end
    
    fakeActivityEnabled = true
    print("[Fake Activity] Enabled - Simulating natural behavior")
    
    local humanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    
    fakeActivityConnection = RunService.Heartbeat:Connect(function()
        if not LocalPlayer.Character or not LocalPlayer.Character:FindFirstChildOfClass("Humanoid") then return end
        
        humanoid = LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        local now = tick()
        
        -- Random walking
        if Config.Features.FakeActivity.Patterns.RandomWalk then
            if isFakeWalking then
                local walkDuration = math.random(Config.Features.FakeActivity.WalkDuration[1], Config.Features.FakeActivity.WalkDuration[2])
                if now - fakeWalkStartTime >= walkDuration then
                    isFakeWalking = false
                    humanoid:Move(Vector3.new(0, 0, 0))
                    lastFakeWalk = now
                end
            else
                local walkInterval = math.random(Config.Features.FakeActivity.WalkInterval[1], Config.Features.FakeActivity.WalkInterval[2])
                if now - lastFakeWalk >= walkInterval then
                    isFakeWalking = true
                    fakeWalkStartTime = now
                    
                    -- Random direction
                    local randomAngle = math.random() * 2 * math.pi
                    local direction = Vector3.new(math.cos(randomAngle), 0, math.sin(randomAngle))
                    humanoid:Move(direction)
                end
            end
        end
        
        -- Random jumping
        if Config.Features.FakeActivity.Patterns.Jumping and not isFakeWalking then
            local jumpInterval = math.random(Config.Features.FakeActivity.JumpInterval[1], Config.Features.FakeActivity.JumpInterval[2])
            if now - lastFakeJump >= jumpInterval then
                if humanoid.FloorMaterial ~= Enum.Material.Air then
                    humanoid.Jump = true
                    lastFakeJump = now
                end
            end
        end
        
        -- Mouse movement simulation
        if Config.Features.FakeActivity.Patterns.MouseMovement then
            -- Small camera angle adjustments
            if math.random() < 0.1 then -- 10% chance each frame
                local camera = workspace.CurrentCamera
                if camera then
                    local smallAngle = (math.random() - 0.5) * 0.05
                    camera.CFrame = camera.CFrame * CFrame.Angles(0, smallAngle, 0)
                end
            end
        end
        
        -- Crouching (if enabled)
        if Config.Features.FakeActivity.Patterns.Crouching then
            if math.random() < 0.02 then -- 2% chance
                -- Toggle crouch state if the game supports it
                pcall(function()
                    game:GetService("ContextActionService"):BindAction("FakeCrouch", function() end, false)
                end)
            end
        end
    end)
end

local function stopFakeActivity()
    if fakeActivityConnection then
        fakeActivityConnection:Disconnect()
        fakeActivityConnection = nil
    end
    
    fakeActivityEnabled = false
    isFakeWalking = false
    
    local humanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
    if humanoid then
        humanoid:Move(Vector3.new(0, 0, 0))
    end
    
    print("[Fake Activity] Disabled")
end

-- ═══════════════════════════════════════════════════════════════
--          GHOST MODE SYSTEM
-- ═══════════════════════════════════════════════════════════════

local ghostModeEnabled = false
local ghostModeIndicator = nil

local function enableGhostMode()
    if ghostModeEnabled then return end
    ghostModeEnabled = true
    
    print("[Ghost Mode] 👻 ENABLED - Going legit...")
    
    -- Disable ESP
    if Config.Features.GhostMode.DisableESP then
        removeESP()
    end
    
    -- Stop fake activity
    if Config.Features.GhostMode.DisableFakeActivity and fakeActivityEnabled then
        stopFakeActivity()
    end
    
    -- Hide counter
    if Config.Features.GhostMode.HideCounter and counterGui then
        counterGui.Enabled = false
    end
    
    -- Reset character if enabled
    if Config.Features.GhostMode.ResetCharacter then
        LocalPlayer.Character:BreakJoints()
    end
    
    -- Create ghost mode indicator
    if not ghostModeIndicator then
        local indicatorGui = Instance.new("ScreenGui")
        indicatorGui.Name = "GhostModeIndicator"
        indicatorGui.ResetOnSpawn = false
        indicatorGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        indicatorGui.Parent = game.CoreGui
        
        local indicator = Instance.new("Frame")
        indicator.Size = UDim2.new(0, 180, 0, 40)
        indicator.Position = UDim2.new(0.5, -90, 0, 20)
        indicator.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
        indicator.BackgroundTransparency = 0.2
        indicator.BorderSizePixel = 0
        indicator.Parent = indicatorGui
        
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 10)
        corner.Parent = indicator
        
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(139, 92, 246)
        stroke.Thickness = 2
        stroke.Parent = indicator
        
        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, 0, 1, 0)
        label.BackgroundTransparency = 1
        label.Text = "👻 GHOST MODE ACTIVE"
        label.TextColor3 = Color3.fromRGB(196, 181, 253)
        label.Font = Enum.Font.GothamBold
        label.TextSize = 14
        label.Parent = indicator
        
        ghostModeIndicator = indicatorGui
        
        -- Pulse animation
        task.spawn(function()
            while ghostModeEnabled do
                TweenService:Create(stroke, TweenInfo.new(1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
                    Transparency = 0.3
                }):Play()
                task.wait(1)
                TweenService:Create(stroke, TweenInfo.new(1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
                    Transparency = 0
                }):Play()
                task.wait(1)
            end
        end)
    end
    
    -- Webhook notification
    sendWebhook(
        "👻 Ghost Mode Enabled",
        "Player entered legit mode\n\n**Actions taken:**\n"..
        (Config.Features.GhostMode.DisableESP and "• ESP disabled\n" or "")..
        (Config.Features.GhostMode.DisableFakeActivity and "• Fake activity stopped\n" or "")..
        (Config.Features.GhostMode.ResetCharacter and "• Character reset\n" or "")..
        "\nServer: ||"..game.JobId.."||",
        9055202
    )
end

local function disableGhostMode()
    if not ghostModeEnabled then return end
    ghostModeEnabled = false
    
    print("[Ghost Mode] 👻 DISABLED - Resuming normal operation...")
    
    -- Show counter again
    if Config.Features.GhostMode.HideCounter and counterGui then
        counterGui.Enabled = true
    end
    
    -- Remove indicator
    if ghostModeIndicator then
        ghostModeIndicator:Destroy()
        ghostModeIndicator = nil
    end
    
    sendWebhook(
        "👻 Ghost Mode Disabled",
        "Player resumed normal operation\n\nServer: ||"..game.JobId.."||",
        5763719
    )
end

-- ═══════════════════════════════════════════════════════════════
--          CLEAN STAFF LIST GUI
-- ═══════════════════════════════════════════════════════════════

local staffListGui = nil

local function createStaffListGUI()
    if staffListGui then
        staffListGui:Destroy()
    end
    
    staffListGui = Instance.new("ScreenGui")
    staffListGui.Name = "StaffListGUI"
    staffListGui.ResetOnSpawn = false
    staffListGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    staffListGui.Parent = game.CoreGui
    
    -- Background overlay
    local overlay = Instance.new("Frame")
    overlay.Size = UDim2.new(1, 0, 1, 0)
    overlay.BackgroundColor3 = Color3.new(0, 0, 0)
    overlay.BackgroundTransparency = 0.5
    overlay.BorderSizePixel = 0
    overlay.Parent = staffListGui
    
    -- Main window
    local window = Instance.new("Frame")
    window.Size = UDim2.new(0, 500, 0, 400)
    window.Position = UDim2.new(0.5, -250, 0.5, -200)
    window.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
    window.BorderSizePixel = 0
    window.Parent = staffListGui
    
    local windowCorner = Instance.new("UICorner")
    windowCorner.CornerRadius = UDim.new(0, 12)
    windowCorner.Parent = window
    
    local windowStroke = Instance.new("UIStroke")
    windowStroke.Color = Color3.fromRGB(100, 100, 115)
    windowStroke.Thickness = 2
    windowStroke.Parent = window
    
    -- Header
    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 50)
    header.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
    header.BorderSizePixel = 0
    header.Parent = window
    
    local headerCorner = Instance.new("UICorner")
    headerCorner.CornerRadius = UDim.new(0, 12)
    headerCorner.Parent = header
    
    local headerTitle = Instance.new("TextLabel")
    headerTitle.Size = UDim2.new(1, -60, 1, 0)
    headerTitle.Position = UDim2.new(0, 20, 0, 0)
    headerTitle.BackgroundTransparency = 1
    headerTitle.Text = "📋 STAFF ONLINE"
    headerTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
    headerTitle.Font = Enum.Font.GothamBold
    headerTitle.TextSize = 18
    headerTitle.TextXAlignment = Enum.TextXAlignment.Left
    headerTitle.Parent = header
    
    -- Close button
    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 40, 0, 40)
    closeBtn.Position = UDim2.new(1, -45, 0, 5)
    closeBtn.BackgroundColor3 = Color3.fromRGB(239, 68, 68)
    closeBtn.BackgroundTransparency = 0.9
    closeBtn.Text = "✕"
    closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.TextSize = 20
    closeBtn.BorderSizePixel = 0
    closeBtn.Parent = header
    
    local closeBtnCorner = Instance.new("UICorner")
    closeBtnCorner.CornerRadius = UDim.new(0, 8)
    closeBtnCorner.Parent = closeBtn
    
    closeBtn.MouseButton1Click:Connect(function()
        staffListGui:Destroy()
        staffListGui = nil
    end)
    
    closeBtn.MouseEnter:Connect(function()
        TweenService:Create(closeBtn, TweenInfo.new(0.2), {BackgroundTransparency = 0.7}):Play()
    end)
    
    closeBtn.MouseLeave:Connect(function()
        TweenService:Create(closeBtn, TweenInfo.new(0.2), {BackgroundTransparency = 0.9}):Play()
    end)
    
    -- Scroll frame for staff list
    local scrollFrame = Instance.new("ScrollingFrame")
    scrollFrame.Size = UDim2.new(1, -20, 1, -70)
    scrollFrame.Position = UDim2.new(0, 10, 0, 60)
    scrollFrame.BackgroundTransparency = 1
    scrollFrame.BorderSizePixel = 0
    scrollFrame.ScrollBarThickness = 6
    scrollFrame.ScrollBarImageColor3 = Color3.fromRGB(100, 100, 115)
    scrollFrame.Parent = window
    
    local listLayout = Instance.new("UIListLayout")
    listLayout.Padding = UDim.new(0, 8)
    listLayout.SortOrder = Enum.SortOrder.Name
    listLayout.Parent = scrollFrame
    
    -- Populate staff list
    local staffCount = 0
    for p, data in pairs(staffCache) do
        if p.Parent then
            staffCount = staffCount + 1
            
            local staffEntry = Instance.new("Frame")
            staffEntry.Size = UDim2.new(1, -10, 0, 70)
            staffEntry.BackgroundColor3 = Color3.fromRGB(30, 30, 35)
            staffEntry.BorderSizePixel = 0
            staffEntry.Parent = scrollFrame
            
            local entryCorner = Instance.new("UICorner")
            entryCorner.CornerRadius = UDim.new(0, 8)
            entryCorner.Parent = staffEntry
            
            local entryStroke = Instance.new("UIStroke")
            entryStroke.Color = data.color
            entryStroke.Thickness = 2
            entryStroke.Transparency = 0.7
            entryStroke.Parent = staffEntry
            
            -- Avatar
            local avatar = Instance.new("ImageLabel")
            avatar.Size = UDim2.new(0, 50, 0, 50)
            avatar.Position = UDim2.new(0, 10, 0, 10)
            avatar.BackgroundColor3 = Color3.fromRGB(40, 40, 45)
            avatar.BorderSizePixel = 0
            avatar.Image = "https://www.roblox.com/headshot-thumbnail/image?userId="..p.UserId.."&width=150&height=150&format=png"
            avatar.Parent = staffEntry
            
            local avatarCorner = Instance.new("UICorner")
            avatarCorner.CornerRadius = UDim.new(0, 8)
            avatarCorner.Parent = avatar
            
            -- Name
            local nameLabel = Instance.new("TextLabel")
            nameLabel.Size = UDim2.new(0, 300, 0, 20)
            nameLabel.Position = UDim2.new(0, 70, 0, 8)
            nameLabel.BackgroundTransparency = 1
            nameLabel.Text = p.Name
            nameLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
            nameLabel.Font = Enum.Font.GothamBold
            nameLabel.TextSize = 14
            nameLabel.TextXAlignment = Enum.TextXAlignment.Left
            nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
            nameLabel.Parent = staffEntry
            
            -- Group info
            local groupLabel = Instance.new("TextLabel")
            groupLabel.Size = UDim2.new(0, 300, 0, 16)
            groupLabel.Position = UDim2.new(0, 70, 0, 28)
            groupLabel.BackgroundTransparency = 1
            groupLabel.Text = "🛡️ "..data.groupName.." • Rank "..data.rank
            groupLabel.TextColor3 = data.color
            groupLabel.Font = Enum.Font.Gotham
            groupLabel.TextSize = 11
            groupLabel.TextXAlignment = Enum.TextXAlignment.Left
            groupLabel.Parent = staffEntry
            
            -- Time info
            local timeLabel = Instance.new("TextLabel")
            timeLabel.Size = UDim2.new(0, 300, 0, 14)
            timeLabel.Position = UDim2.new(0, 70, 0, 46)
            timeLabel.BackgroundTransparency = 1
            local timeElapsed = joinTimes[p] and math.floor((tick() - joinTimes[p]) / 60) or 0
            timeLabel.Text = "⏱️ Online: "..timeElapsed.."m"
            timeLabel.TextColor3 = Color3.fromRGB(150, 150, 160)
            timeLabel.Font = Enum.Font.Gotham
            timeLabel.TextSize = 10
            timeLabel.TextXAlignment = Enum.TextXAlignment.Left
            timeLabel.Parent = staffEntry
            
            -- Spectating indicator
            if spectatingStaff[p] then
                local spectatingBadge = Instance.new("TextLabel")
                spectatingBadge.Size = UDim2.new(0, 90, 0, 22)
                spectatingBadge.Position = UDim2.new(1, -100, 0, 24)
                spectatingBadge.BackgroundColor3 = Color3.fromRGB(239, 68, 68)
                spectatingBadge.BackgroundTransparency = 0.8
                spectatingBadge.Text = "👁️ VIEWING"
                spectatingBadge.TextColor3 = Color3.fromRGB(255, 255, 255)
                spectatingBadge.Font = Enum.Font.GothamBold
                spectatingBadge.TextSize = 10
                spectatingBadge.BorderSizePixel = 0
                spectatingBadge.Parent = staffEntry
                
                local badgeCorner = Instance.new("UICorner")
                badgeCorner.CornerRadius = UDim.new(0, 6)
                badgeCorner.Parent = spectatingBadge
            end
        end
    end
    
    -- Update canvas size
    listLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        scrollFrame.CanvasSize = UDim2.new(0, 0, 0, listLayout.AbsoluteContentSize.Y + 10)
    end)
    scrollFrame.CanvasSize = UDim2.new(0, 0, 0, listLayout.AbsoluteContentSize.Y + 10)
    
    -- Footer
    local footer = Instance.new("TextLabel")
    footer.Size = UDim2.new(1, 0, 0, 30)
    footer.Position = UDim2.new(0, 0, 1, -30)
    footer.BackgroundTransparency = 1
    footer.Text = staffCount.." staff member"..(staffCount ~= 1 and "s" or "").." online"
    footer.TextColor3 = Color3.fromRGB(150, 150, 160)
    footer.Font = Enum.Font.Gotham
    footer.TextSize = 12
    footer.Parent = window
    
    -- Close on overlay click
    overlay.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            staffListGui:Destroy()
            staffListGui = nil
        end
    end)
    
    -- Fade in animation
    window.Size = UDim2.new(0, 400, 0, 320)
    window.Position = UDim2.new(0.5, -200, 0.5, -160)
    overlay.BackgroundTransparency = 1
    
    TweenService:Create(overlay, TweenInfo.new(0.2), {BackgroundTransparency = 0.5}):Play()
    TweenService:Create(window, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
        Size = UDim2.new(0, 500, 0, 400),
        Position = UDim2.new(0.5, -250, 0.5, -200)
    }):Play()
end

-- ═══════════════════════════════════════════════════════════════
--          ENHANCED SPECTATOR DETECTION (FIXED)
-- ═══════════════════════════════════════════════════════════════

local function updateStaffPosition(player)
    if not Config.Features.AFKDetectionEnabled then return end
    if not staffCache[player] then return end
    
    local char = player.Character
    if not char then return end
    
    local root = char:FindFirstChild("HumanoidRootPart")
    if not root then return end
    
    local currentPos = root.Position
    local currentTime = tick()
    local lastPos = staffPositions[player]
    
    if lastPos then
        local distance = (currentPos - lastPos.pos).Magnitude
        local timeDiff = currentTime - lastPos.time
        
        -- Check if movement exceeds threshold
        if distance >= Config.Features.MovementThreshold then
            -- Player is moving
            staffLastMoved[player] = currentTime
            spectatingStaff[player] = false
        else
            -- Player hasn't moved significantly
            if not staffLastMoved[player] then
                staffLastMoved[player] = currentTime
            end
            
            local timeWithoutMovement = currentTime - staffLastMoved[player]
            
            -- Mark as spectating if no movement for threshold duration
            if timeWithoutMovement >= Config.Features.AFKThreshold then
                if not spectatingStaff[player] then
                    spectatingStaff[player] = true
                    print(string.format("[Spectator Detection] %s is now spectating (no movement for %.1fs)", player.Name, timeWithoutMovement))
                end
            end
        end
    else
        staffLastMoved[player] = currentTime
    end
    
    staffPositions[player] = {pos = currentPos, time = currentTime}
end

-- ═══════════════════════════════════════════════════════════════
--          BAN RISK & COUNTER UPDATES
-- ═══════════════════════════════════════════════════════════════

local cachedRiskData = {risk = 0, spectatingCount = 0, activeCount = 0, avgTime = 0, lastUpdate = 0}

local function calculateBanRisk()
    if tick() - cachedRiskData.lastUpdate < 1 then
        return cachedRiskData.risk, cachedRiskData.spectatingCount, cachedRiskData.activeCount, cachedRiskData.avgTime
    end
    
    local staffCount = 0
    local spectatingCount = 0
    local activeCount = 0
    local totalTime = 0
    local staffWithTime = 0
    
    for p, _ in pairs(staffCache) do
        if p.Parent then
            staffCount = staffCount + 1
            if spectatingStaff[p] then
                spectatingCount = spectatingCount + 1
            else
                activeCount = activeCount + 1
            end
            
            if joinTimes[p] then
                totalTime = totalTime + (tick() - joinTimes[p])
                staffWithTime = staffWithTime + 1
            end
        end
    end
    
    local avgTimeMinutes = staffWithTime > 0 and (totalTime / staffWithTime) / 60 or 0
    
    -- Enhanced ban risk algorithm
    local risk = 0
    risk = risk + math.min(staffCount * 6, 30)
    risk = risk + math.min((avgTimeMinutes / 60) * 25, 25)
    risk = risk + (spectatingCount * 20) -- Increased weight for spectators
    risk = risk + (activeCount * 2.5)
    
    risk = math.min(math.floor(risk), 100)
    
    cachedRiskData = {
        risk = risk,
        spectatingCount = spectatingCount,
        activeCount = activeCount,
        avgTime = avgTimeMinutes,
        lastUpdate = tick()
    }
    
    return risk, spectatingCount, activeCount, avgTimeMinutes
end

local function updateCounter()
    if not Config.Core.ShowCounter or not counterLabel then return end
    
    local staffCount = 0
    for p, _ in pairs(staffCache) do
        if p.Parent then staffCount = staffCount + 1 end
    end
    
    -- Update group counts
    if #Config.Core.TargetGroups > 1 then
        for _, group in ipairs(Config.Core.TargetGroups) do
            local groupCount = 0
            for p, _ in pairs(staffByGroup[group.GroupID] or {}) do
                if p.Parent then groupCount = groupCount + 1 end
            end
            if groupLabels[group.GroupID] then
                groupLabels[group.GroupID].Text = "• "..group.Name..": "..groupCount
            end
        end
    end
    
    local risk, spectatingCount, activeCount, avgTime = calculateBanRisk()
    
    pcall(function() 
        counterLabel.Text = tostring(staffCount)
        
        if activeLabel then activeLabel.Text = tostring(activeCount) end
        if spectatingLabel then spectatingLabel.Text = tostring(spectatingCount) end
        
        -- Show/hide spectator warning
        if spectatorWarning and spectatingCount > 0 then
            local names = {}
            for p, isSpec in pairs(spectatingStaff) do
                if isSpec and p.Parent then
                    local groupInfo = staffCache[p]
                    local groupName = groupInfo and groupInfo.groupName or "Staff"
                    table.insert(names, "• "..p.Name.." ("..groupName..")")
                end
            end
            
            if #names > 0 and spectatorNamesList then
                spectatorNamesList.Text = table.concat(names, "\n")
                local contentHeight = 36 + (#names * 14)
                
                if not spectatorWarning.Visible then
                    spectatorWarning.Visible = true
                    spectatorWarning.Size = UDim2.new(1, -24, 0, 0)
                    
                    TweenService:Create(spectatorWarning, TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
                        Size = UDim2.new(1, -24, 0, contentHeight)
                    }):Play()
                    
                    if riskContainer then
                        local basePos = #Config.Core.TargetGroups > 1 and 228 or 186
                        TweenService:Create(riskContainer, TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
                            Position = UDim2.new(0, 12, 0, basePos + contentHeight + 10)
                        }):Play()
                    end
                end
            end
        else
            if spectatorWarning and spectatorWarning.Visible then
                TweenService:Create(spectatorWarning, TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.In), {
                    Size = UDim2.new(1, -24, 0, 0)
                }):Play()
                
                task.delay(0.3, function()
                    spectatorWarning.Visible = false
                end)
                
                if riskContainer then
                    local basePos = #Config.Core.TargetGroups > 1 and 228 or 186
                    TweenService:Create(riskContainer, TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.In), {
                        Position = UDim2.new(0, 12, 0, basePos)
                    }):Play()
                end
            end
        end
        
        -- Update ban risk display
        if riskPercentage then riskPercentage.Text = risk.."%" end
        if avgTimeLabel then avgTimeLabel.Text = math.floor(avgTime).."m" end
        if watchingLabel then watchingLabel.Text = tostring(spectatingCount) end
        
        local riskColor
        local threatText
        if risk <= 25 then
            riskColor = Color3.fromRGB(16, 185, 129)
            threatText = "  ✓ Safe Zone  "
        elseif risk <= 60 then
            riskColor = Color3.fromRGB(245, 158, 11)
            threatText = "  ⚡ Caution  "
        else
            riskColor = Color3.fromRGB(239, 68, 68)
            threatText = "  ⚠️ High Risk  "
        end
        
        if riskBar then
            TweenService:Create(riskBar, TweenInfo.new(0.5, Enum.EasingStyle.Quart), {
                Size = UDim2.new(risk / 100, 0, 1, 0),
                BackgroundColor3 = riskColor
            }):Play()
        end
        
        if riskPercentage then
            TweenService:Create(riskPercentage, TweenInfo.new(0.3, Enum.EasingStyle.Quad), {
                TextColor3 = riskColor
            }):Play()
        end
        
        if threatBadge then
            threatBadge.Text = threatText
            TweenService:Create(threatBadge, TweenInfo.new(0.3, Enum.EasingStyle.Quad), {
                BackgroundColor3 = riskColor,
                TextColor3 = riskColor
            }):Play()
            
            local stroke = threatBadge:FindFirstChildOfClass("UIStroke")
            if stroke then
                TweenService:Create(stroke, TweenInfo.new(0.3, Enum.EasingStyle.Quad), {
                    Color = riskColor
                }):Play()
            end
        end
    end)
    
    -- Flash effect
    local baseColor = staffCount > 0 and Config.Colors.CounterDanger or Config.Colors.CounterSafe
    
    if isFlashing then
        local elapsed = tick() - flashStartTime
        if elapsed < FLASH_DURATION then
            local progress = elapsed / FLASH_DURATION
            local pulse = math.abs(math.sin(progress * math.pi * 4))
            local flashColor = baseColor:Lerp(Config.Colors.FlashColor, pulse)
            
            TweenService:Create(counterLabel, TweenInfo.new(0.1, Enum.EasingStyle.Quad), {
                TextColor3 = flashColor
            }):Play()
        else
            isFlashing = false
            TweenService:Create(counterLabel, TweenInfo.new(0.3, Enum.EasingStyle.Quad), {
                TextColor3 = baseColor
            }):Play()
        end
    else
        TweenService:Create(counterLabel, TweenInfo.new(0.3, Enum.EasingStyle.Quad), {
            TextColor3 = baseColor
        }):Play()
    end
end

-- ═══════════════════════════════════════════════════════════════
--          ENHANCED AUTO-LEAVE LOGIC
-- ═══════════════════════════════════════════════════════════════

local function shouldAutoLeave()
    if not Config.Features.AutoLeaveEnabled then return false end
    
    local staffCount = 0
    for p, _ in pairs(staffCache) do
        if p.Parent then staffCount = staffCount + 1 end
    end
    
    if Config.Features.AutoLeaveConditions.Enabled then
        local risk = calculateBanRisk()
        local playerCount = #Players:GetPlayers()
        
        -- Check all conditions
        if staffCount < Config.Features.AutoLeaveConditions.MinStaffCount then
            return false
        end
        
        if risk < Config.Features.AutoLeaveConditions.MinBanRisk then
            return false
        end
        
        if Config.Features.AutoLeaveConditions.IgnoreIfLowPlayers and playerCount < 10 then
            return false
        end
    end
    
    return true
end

local function executeAutoLeave()
    if not shouldAutoLeave() then return end
    
    print("[Auto-Leave] Conditions met, executing leave...")
    
    sendWebhook(
        "🚪 Auto-Leave Triggered",
        string.format("Leaving server due to staff detection.\n\n**Staff Count:** %d\n**Ban Risk:** %d%%\n\nServer: ||%s||",
            #staffCache, calculateBanRisk(), game.JobId),
        16711680
    )
    
    task.wait(Config.Features.AutoLeaveDelay)
    
    if Config.Features.FakeDisconnect.Enabled then
        -- Simulate network error
        LocalPlayer:Kick(Config.Features.FakeDisconnect.ErrorMessage)
    elseif Config.Features.SmartServerHop.Enabled then
        -- Smart server hop
        local success, servers = pcall(function()
            return HttpService:JSONDecode(
                game:HttpGet("https://games.roblox.com/v1/games/"..game.PlaceId.."/servers/Public?sortOrder=Asc&limit=100")
            )
        end)
        
        if success and servers and servers.data then
            for _, server in ipairs(servers.data) do
                if server.id ~= game.JobId and server.playing < server.maxPlayers - 1 then
                    if Config.Features.SmartServerHop.PreferLowPlayerServers then
                        if server.playing <= Config.Features.SmartServerHop.MaxPlayers then
                            TeleportService:TeleportToPlaceInstance(game.PlaceId, server.id, LocalPlayer)
                            return
                        end
                    else
                        TeleportService:TeleportToPlaceInstance(game.PlaceId, server.id, LocalPlayer)
                        return
                    end
                end
            end
        end
        
        -- Fallback
        TeleportService:Teleport(game.PlaceId, LocalPlayer)
    else
        TeleportService:Teleport(game.PlaceId, LocalPlayer)
    end
end

-- ═══════════════════════════════════════════════════════════════
--          TOAST NOTIFICATIONS & HELPER FUNCTIONS
-- ═══════════════════════════════════════════════════════════════

local function createToastGui()
    toastGui = Instance.new("ScreenGui")
    toastGui.Name = "ToastNotifications"
    toastGui.ResetOnSpawn = false
    toastGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    toastGui.Parent = game.CoreGui
end

local function getAvatarUrl(userId)
    return "https://www.roblox.com/headshot-thumbnail/image?userId="..userId.."&width=150&height=150&format=png"
end

local function createToastNotification(staffData)
    if not toastGui then createToastGui() end
    
    if #activeToasts >= maxToasts then
        local oldest = activeToasts[1]
        if oldest and oldest.Parent then
            oldest:Destroy()
        end
        table.remove(activeToasts, 1)
    end
    
    local toast = Instance.new("Frame")
    toast.Name = "Toast_"..staffData.userId
    toast.Size = UDim2.new(0, 380, 0, 120)
    toast.Position = UDim2.new(1, 400, 0, 20 + (#activeToasts * 130))
    toast.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
    toast.BackgroundTransparency = 0.15
    toast.BorderSizePixel = 0
    toast.ClipsDescendants = false
    toast.Parent = toastGui
    
    local toastCorner = Instance.new("UICorner")
    toastCorner.CornerRadius = UDim.new(0, 14)
    toastCorner.Parent = toast
    
    local toastStroke = Instance.new("UIStroke")
    toastStroke.Color = Color3.fromRGB(80, 80, 95)
    toastStroke.Thickness = 1.5
    toastStroke.Transparency = 0.3
    toastStroke.Parent = toast
    
    local toastShadow = Instance.new("ImageLabel")
    toastShadow.Name = "Shadow"
    toastShadow.BackgroundTransparency = 1
    toastShadow.Position = UDim2.new(0, -20, 0, -20)
    toastShadow.Size = UDim2.new(1, 40, 1, 40)
    toastShadow.Image = "rbxasset://textures/ui/InspectMenu/Shadow.png"
    toastShadow.ImageColor3 = Color3.new(0, 0, 0)
    toastShadow.ImageTransparency = 0.4
    toastShadow.ScaleType = Enum.ScaleType.Slice
    toastShadow.SliceCenter = Rect.new(10, 10, 118, 118)
    toastShadow.ZIndex = 0
    toastShadow.Parent = toast
    
    local avatar = Instance.new("ImageLabel", toast)
    avatar.Size = UDim2.new(0, 80, 0, 80)
    avatar.Position = UDim2.new(0, 20, 0, 20)
    avatar.BackgroundTransparency = 1
    avatar.Image = getAvatarUrl(staffData.userId)
    
    local avatarCorner = Instance.new("UICorner")
    avatarCorner.CornerRadius = UDim.new(0, 10)
    avatarCorner.Parent = avatar
    
    local titleLabel = Instance.new("TextLabel", toast)
    titleLabel.Size = UDim2.new(1, -120, 0, 30)
    titleLabel.Position = UDim2.new(0, 110, 0, 20)
    titleLabel.BackgroundTransparency = 1
    titleLabel.Text = "Staff Joined"
    titleLabel.TextColor3 = Color3.fromRGB(255, 50, 50)
    titleLabel.Font = Enum.Font.GothamBold
    titleLabel.TextSize = 18
    titleLabel.TextXAlignment = Enum.TextXAlignment.Left
    
    local nameLabel = Instance.new("TextLabel", toast)
    nameLabel.Size = UDim2.new(1, -120, 0, 20)
    nameLabel.Position = UDim2.new(0, 110, 0, 50)
    nameLabel.BackgroundTransparency = 1
    nameLabel.Text = staffData.name
    nameLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
    nameLabel.Font = Enum.Font.Gotham
    nameLabel.TextSize = 14
    nameLabel.TextXAlignment = Enum.TextXAlignment.Left
    
    local groupLabel = Instance.new("TextLabel", toast)
    groupLabel.Size = UDim2.new(1, -120, 0, 20)
    groupLabel.Position = UDim2.new(0, 110, 0, 70)
    groupLabel.BackgroundTransparency = 1
    groupLabel.Text = staffData.groupName .. " • Rank: " .. staffData.rank
    groupLabel.TextColor3 = Color3.fromRGB(200, 200, 215)
    groupLabel.Font = Enum.Font.Gotham
    groupLabel.TextSize = 12
    groupLabel.TextXAlignment = Enum.TextXAlignment.Left
    
    local roleLabel = Instance.new("TextLabel", toast)
    roleLabel.Size = UDim2.new(1, -120, 0, 20)
    roleLabel.Position = UDim2.new(0, 110, 0, 90)
    roleLabel.BackgroundTransparency = 1
    roleLabel.Text = "Role: " .. staffData.role
    roleLabel.TextColor3 = Color3.fromRGB(150, 150, 165)
    roleLabel.Font = Enum.Font.Gotham
    roleLabel.TextSize = 11
    roleLabel.TextXAlignment = Enum.TextXAlignment.Left
    
    table.insert(activeToasts, toast)
    
    TweenService:Create(toast, TweenInfo.new(Config.Performance.NotificationSlideSpeed, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
        Position = UDim2.new(1, -400, 0, 20 + ((#activeToasts - 1) * 130))
    }):Play()
    
    task.delay(Config.Performance.NotificationDuration, function()
        if toast and toast.Parent then
            TweenService:Create(toast, TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.In), {
                Position = UDim2.new(1, 400, 0, toast.Position.Y.Offset)
            }):Play()
            task.delay(0.3, function()
                if toast then toast:Destroy() end
            end)
            for i, t in ipairs(activeToasts) do
                if t == toast then
                    table.remove(activeToasts, i)
                    break
                end
            end
        end
    end)
end

local function addToHistory(title, text)
    table.insert(notificationHistory, {
        time = os.date("%H:%M:%S"),
        title = title,
        text = text
    })
    if #notificationHistory > 10 then
        table.remove(notificationHistory, 1)
    end
end

local function playSound(soundId)
    if not Config.Features.BeepOnJoin then return end
    task.spawn(function()
        local success, err = pcall(function()
            local sound = Instance.new("Sound")
            sound.SoundId = soundId
            sound.Volume = Config.Features.BeepVolume
            sound.Parent = game:GetService("SoundService")
            sound:Play()
            game:GetService("Debris"):AddItem(sound, 5)
        end)
    end)
end

local function sendWebhook(title, description, color)
    if not Config.Webhook.Enabled then return end
    if Config.Webhook.NotificationMode == "ingame" then return end
    
    task.spawn(function()
        local data = {
            ["embeds"] = {{
                ["title"] = title,
                ["description"] = description,
                ["color"] = color,
                ["footer"] = {["text"] = "Staff Notifier by zai"},
                ["timestamp"] = os.date("!%Y-%m-%dT%H:%M:%S")
            }}
        }
        
        local requestFunc = syn and syn.request or http and http.request or http_request or request
        if requestFunc then
            pcall(function()
                requestFunc({
                    Url = Config.Webhook.URL,
                    Method = "POST",
                    Headers = {["Content-Type"] = "application/json"},
                    Body = HttpService:JSONEncode(data)
                })
            end)
        end
    end)
end

local function updateStaffCache()
    local now = tick()
    if now - lastCacheUpdate < Config.Performance.CacheUpdateInterval then return end
    lastCacheUpdate = now
    
    local newCache = {}
    
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then
            for _, group in ipairs(Config.Core.TargetGroups) do
                local success, inGroup = pcall(function()
                    return p:IsInGroup(group.GroupID)
                end)
                
                if success and inGroup then
                    local passesRankFilter = true
                    local rank = 0
                    
                    if group.RankFilterEnabled then
                        local rankSuccess, rankResult = pcall(function()
                            return p:GetRankInGroup(group.GroupID)
                        end)
                        
                        if rankSuccess then
                            rank = rankResult
                            passesRankFilter = rank >= group.MinimumRankAlert
                        end
                    end
                    
                    if passesRankFilter then
                        newCache[p] = {
                            groupId = group.GroupID,
                            groupName = group.Name,
                            color = group.Color,
                            rank = rank
                        }
                        
                        if not staffByGroup[group.GroupID] then
                            staffByGroup[group.GroupID] = {}
                        end
                        staffByGroup[group.GroupID][p] = true
                        break
                    end
                end
            end
        end
    end
    
    staffCache = newCache
end

local function isStaff(player)
    return staffCache[player] ~= nil
end

-- ESP System
local espElements = {}
local function createESPElements()
    return {
        Box = Drawing.new("Square"),
        NameTag = Drawing.new("Text"),
        Highlight = nil
    }
end

for i = 1, Config.ESP.MaxTargets do
    local elements = createESPElements()
    elements.Box.Thickness = 2
    elements.Box.Filled = false
    elements.Box.Visible = false
    elements.NameTag.Size = 16
    elements.NameTag.Center = true
    elements.NameTag.Outline = true
    elements.NameTag.Font = 2
    elements.NameTag.Visible = false
    espElements[i] = elements
end

local function createHighlight(character, color)
    if not Config.ESP.ShowChams then return nil end
    local highlight = Instance.new("Highlight")
    highlight.FillTransparency = 0.5
    highlight.OutlineTransparency = 0
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.FillColor = color
    highlight.OutlineColor = color
    highlight.Parent = character
    return highlight
end

local function removeESP()
    for i, elements in ipairs(espElements) do
        elements.Box.Visible = false
        elements.NameTag.Visible = false
        if elements.Highlight then
            elements.Highlight:Destroy()
            elements.Highlight = nil
        end
    end
    currentTargets = {}
end

local function removeTargetESP(target)
    for i, t in ipairs(currentTargets) do
        if t == target then
            table.remove(currentTargets, i)
            break
        end
    end
end

local function getClosest()
    local best, dist = nil, Config.Performance.ESPUpdateDistance
    local mx, my = Mouse.X, Mouse.Y
    for _, p in Players:GetPlayers() do
        if p ~= LocalPlayer and p.Character then
            local root = p.Character:FindFirstChild("HumanoidRootPart")
            if root then
                local pos, on = Camera:WorldToViewportPoint(root.Position)
                if on then
                    local d = (Vector2.new(pos.X, pos.Y) - Vector2.new(mx, my)).Magnitude
                    if d < dist then 
                        dist = d 
                        best = p 
                    end
                end
            end
        end
    end
    return best
end

local function drawESP()
    for i, target in ipairs(currentTargets) do
        if target and target.Parent then
            local char = target.Character
            if char then
                local root = char:FindFirstChild("HumanoidRootPart")
                if root then
                    local head = Camera:WorldToViewportPoint(root.Position + Vector3.new(0, 3, 0))
                    local foot = Camera:WorldToViewportPoint(root.Position - Vector3.new(0, 4, 0))
                    
                    if head.Z >= 0 then
                        local height = math.abs(head.Y - foot.Y)
                        local width = height * 0.8
                        local targetIsStaff = isStaff(target)
                        
                        local col
                        if i == 1 then col = Config.Colors.ESPTarget1
                        elseif i == 2 then col = Config.Colors.ESPTarget2
                        elseif i == 3 then col = Config.Colors.ESPTarget3
                        else col = targetIsStaff and Config.Colors.StaffESP or Config.Colors.NonStaffESP end
                        
                        local elements = espElements[i]
                        if elements then
                            if Config.ESP.ShowBox then
                                elements.Box.Position = Vector2.new(head.X - width/2, head.Y)
                                elements.Box.Size = Vector2.new(width, height)
                                elements.Box.Color = col
                                elements.Box.Visible = true
                            else
                                elements.Box.Visible = false
                            end

                            if Config.ESP.ShowName then
                                local suffix = targetIsStaff and " (STAFF)" or ""
                                local targetNumber = " ["..i.."]"
                                elements.NameTag.Text = target.Name..suffix..targetNumber
                                elements.NameTag.Position = Vector2.new(head.X, head.Y - 25)
                                elements.NameTag.Color = col
                                elements.NameTag.Visible = true
                            else
                                elements.NameTag.Visible = false
                            end
                            
                            if Config.ESP.ShowChams then
                                if not elements.Highlight or elements.Highlight.Parent ~= char then
                                    if elements.Highlight then elements.Highlight:Destroy() end
                                    elements.Highlight = createHighlight(char, col)
                                end
                            else
                                if elements.Highlight then
                                    elements.Highlight:Destroy()
                                    elements.Highlight = nil
                                end
                            end
                        end
                    else
                        local elements = espElements[i]
                        if elements then
                            elements.Box.Visible = false
                            elements.NameTag.Visible = false
                        end
                    end
                end
            end
        end
    end
    
    for i = #currentTargets + 1, Config.ESP.MaxTargets do
        local elements = espElements[i]
        if elements then
            elements.Box.Visible = false
            elements.NameTag.Visible = false
            if elements.Highlight then
                elements.Highlight:Destroy()
                elements.Highlight = nil
            end
        end
    end
end

-- Optimized ESP rendering
local lastESPUpdate = 0
RunService.Heartbeat:Connect(function()
    local now = tick()
    if now - lastESPUpdate >= Config.Performance.ESPUpdateRate then
        drawESP()
        lastESPUpdate = now
    end
end)

-- Optimized updates with spectator detection
local lastCounterUpdate = 0
local lastAFKCheck = 0
local staffCheckQueue = {}
local currentCheckIndex = 1

local function batchCheckStaffPositions()
    staffCheckQueue = {}
    for p, _ in pairs(staffCache) do
        if p.Parent then
            table.insert(staffCheckQueue, p)
        end
    end
end

RunService.Heartbeat:Connect(function()
    local now = tick()
    
    if now - lastCacheUpdate >= Config.Performance.CacheUpdateInterval then
        updateStaffCache()
    end
    
    -- Enhanced spectator detection
    if Config.Features.AFKDetectionEnabled and now - lastAFKCheck >= Config.Features.AFKCheckInterval then
        if #staffCheckQueue == 0 then
            batchCheckStaffPositions()
            currentCheckIndex = 1
        end
        
        local batchSize = Config.Performance.PositionCheckBatchSize
        for i = 1, batchSize do
            if currentCheckIndex <= #staffCheckQueue then
                local player = staffCheckQueue[currentCheckIndex]
                if player and player.Parent then
                    updateStaffPosition(player)
                end
                currentCheckIndex = currentCheckIndex + 1
            else
                break
            end
        end
        
        if currentCheckIndex > #staffCheckQueue then
            staffCheckQueue = {}
            currentCheckIndex = 1
            lastAFKCheck = now
        end
    end
    
    if now - lastCounterUpdate >= Config.Performance.CounterUpdateRate then
        updateCounter()
        lastCounterUpdate = now
    end
end)

-- Input Handler
UserInputService.InputBegan:Connect(function(i, gp)
    if gp then return end
    
    if i.KeyCode == Config.Keybinds.GhostMode then
        if ghostModeEnabled then
            disableGhostMode()
        else
            enableGhostMode()
        end
        
    elseif i.KeyCode == Config.Keybinds.FakeActivityToggle then
        if fakeActivityEnabled then
            stopFakeActivity()
        else
            startFakeActivity()
        end
        
    elseif i.KeyCode == Config.Keybinds.StaffList then
        createStaffListGUI()
    
    elseif i.KeyCode == Config.Keybinds.ToggleESP then
        local p = getClosest()
        if p then
            local alreadyTracking = false
            for i, target in ipairs(currentTargets) do
                if target == p then
                    removeTargetESP(p)
                    alreadyTracking = true
                    break
                end
            end
            
            if not alreadyTracking then
                if #currentTargets < Config.ESP.MaxTargets then
                    table.insert(currentTargets, p)
                else
                    table.remove(currentTargets, 1)
                    table.insert(currentTargets, p)
                end
            end
        end
    
    elseif i.KeyCode == Config.Keybinds.AutoLeaveToggle then
        Config.Features.AutoLeaveEnabled = not Config.Features.AutoLeaveEnabled
        local status = Config.Features.AutoLeaveEnabled and "ENABLED" or "DISABLED"
        print("[Auto-Leave] "..status)
    
    elseif i.KeyCode == Config.Keybinds.ToggleCounter then
        if counterGui then
            counterGui.Enabled = not counterGui.Enabled
            addToHistory("Staff Counter", counterGui.Enabled and "Visible" or "Hidden")
        end
    end
end)

local function alert(eventType, p, groupData)
    addToHistory(eventType, p.Name)
    print("[Staff Notifier] "..eventType..": "..p.Name.." ("..groupData.groupName..")")
    
    local role = "Member"
    local rank = groupData.rank or 0
    
    pcall(function() 
        role = p:GetRoleInGroup(groupData.groupId)
    end)
    
    if eventType == "Staff Joined" then
        playSound(Config.Sounds.StaffJoin)
        isFlashing = true
        flashStartTime = tick()
        
        createToastNotification({
            userId = p.UserId,
            name = p.Name,
            groupName = groupData.groupName,
            rank = rank,
            role = role
        })
        
        -- Auto-enable fake activity if configured
        if Config.Features.FakeActivity.AutoEnableOnStaff and not fakeActivityEnabled and not ghostModeEnabled then
            startFakeActivity()
        end
        
        -- Auto-enable ghost mode if high risk
        if Config.Features.GhostMode.AutoEnableOnHighRisk and not ghostModeEnabled then
            local risk = calculateBanRisk()
            if risk >= Config.Features.GhostMode.AutoEnableRiskThreshold then
                enableGhostMode()
            end
        end
        
        executeAutoLeave()
    elseif eventType == "Staff Left" then
        playSound(Config.Sounds.StaffLeave)
    end
    
    updateCounter()
end

-- Initial scan
for _, p in Players:GetPlayers() do 
    if p ~= LocalPlayer then
        playerJoinTimes[p] = tick()
    end
end

updateStaffCache()

for p, data in pairs(staffCache) do
    joinTimes[p] = tick()
    alert("Staff Joined", p, data)
end

-- Player events
Players.PlayerAdded:Connect(function(p)
    playerJoinTimes[p] = tick()
    
    task.wait(1.5)
    updateStaffCache()
    
    if staffCache[p] then
        joinTimes[p] = tick()
        alert("Staff Joined", p, staffCache[p])
    end
end)

Players.PlayerRemoving:Connect(function(p)
    playerJoinTimes[p] = nil
    removeTargetESP(p)
    staffPositions[p] = nil
    staffLastMoved[p] = nil
    spectatingStaff[p] = nil
    
    if staffCache[p] then
        local data = staffCache[p]
        alert("Staff Left", p, data)
        staffCache[p] = nil
        joinTimes[p] = nil
        
        if staffByGroup[data.groupId] then
            staffByGroup[data.groupId][p] = nil
        end
    end
end)

updateCounter()

if Config.Webhook.Enabled then
    sendWebhook(
        "✅ Staff Notifier Initialized - Enhanced Version",
        string.format("Script loaded successfully!\n\n**Features:**\n• Multi-Group Support (%d groups)\n• Enhanced Auto-Leave with Smart Conditions\n• Fixed Spectator Detection (%.1fs threshold)\n• Fake Activity Simulator\n• Smart Server Hop\n\nServer: ||%s||",
            #Config.Core.TargetGroups, Config.Features.AFKThreshold, game.JobId),
        5763719
    )
end

print("[Staff Notifier] Enhanced version loaded by zai")
print("[Staff Notifier] Features: Multi-group, Smart auto-leave, Fixed spectator detection, Fake activity")
print("[Staff Notifier] Press K to toggle fake activity simulator")
