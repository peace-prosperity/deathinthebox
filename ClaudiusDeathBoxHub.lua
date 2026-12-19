--[[
  Claudius Hub – Death in the Box
  Place ID: 18781997723

  Built from the client-visible scripts of the game:

  Exploit sources
  ───────────────
  • workspace.Multiplayer.Games.MathQuiz.Answer      – the correct answer is
    replicated to the client (db_106_LocalScript checks it before submitting).
    → Auto Math Quiz submits it through Remote.SubmitAnswer.

  • workspace.React.isActive + Remote.ReactionTest    – the quick-time reaction
    round only needs the remote. The client guard refuses while the player has
    an "ACCooldown" object (the click-speed anti-cheat), so we pace our clicks
    and clear the flag before firing.
    → Auto Reaction.

  • workspace.DisarmBomb.Wires.<color>.bad           – the bad wire is a
    BoolValue on the client! DisarmBombClient even prints the hint text.
    → Bomb Helper shows the bad wire, Auto Defuse cuts the two safe wires
      through the game's own Remote.CutWire.

  • Players + characters                            – → Player ESP.

  Tabs: Info / Exploits / Cards / Stats / Settings

  All actions are paced with human-like delays (>0.12 s) because the only
  anti-cheat script found (PlayerScripts.ACDetect) measures click speed.
]]

-- ============================================================
-- SERVICES
-- ============================================================
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local TweenService      = game:GetService("TweenService")
local UserInputService  = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer

-- ============================================================
-- CONFIG
-- ============================================================
local CONFIG = {
    scanInterval = 0.25,
    reactionMin  = 0.25,
    reactionMax  = 0.40,
    actionMin    = 0.35,
    actionMax    = 0.70,
    espInterval  = 1.0,
}

-- ============================================================
-- STATE
-- ============================================================
local gui = nil
local UI  = {}

local autoMathOn   = false
local autoReactOn  = false
local bombHelperOn = false
local autoDefuseOn = false
local espOn        = false
local cardEspOn    = false
local autoPotatoOn = false
local nightVisionOn = false

local lastPotatoTry = 0
local nvEffect = nil
local nvSaved  = nil

local reactionMin = CONFIG.reactionMin
local reactionMax = CONFIG.reactionMax
local actionMin   = CONFIG.actionMin
local actionMax   = CONFIG.actionMax

local reacted         = false
local lastMathAnswer  = nil
local defuseStarted   = false
local espFolder       = nil
local lastEspUpdate   = 0

-- ============================================================
-- HELPERS
-- ============================================================
local function getRemote(name)
    local remoteFolder = ReplicatedStorage:FindFirstChild("Remote")
    local remote = remoteFolder and remoteFolder:FindFirstChild(name)
    if remote then return remote end
    return ReplicatedStorage:FindFirstChild(name, true)
end

local function findPath(root, names)
    local node = root
    for _, name in ipairs(names) do
        node = node and node:FindFirstChild(name)
    end
    return node
end

local function randomDelay(minV, maxV)
    if maxV < minV then maxV = minV end
    return minV + math.random() * (maxV - minV)
end

-- ============================================================
-- ACTION: AUTO MATH QUIZ
-- ============================================================
local function tickMathQuiz()
    if not autoMathOn then return end

    local multiplayer = workspace:FindFirstChild("Multiplayer")
    local games = multiplayer and multiplayer:FindFirstChild("Games")
    local quiz = games and games:FindFirstChild("MathQuiz")
    if not quiz then return end

    local question = quiz:FindFirstChild("Question")
    local answer = quiz:FindFirstChild("Answer")
    if not question or not answer then return end
    if question.Value == "" then return end

    local value = answer.Value
    if value == nil or value == lastMathAnswer then return end
    lastMathAnswer = value

    local submit = getRemote("SubmitAnswer")
    if not submit then return end

    local delay = randomDelay(actionMin, actionMax)
    task.delay(delay, function()
        if not quiz.Parent then return end
        if answer.Value ~= value then return end
        pcall(function()
            submit:FireServer(tostring(value))
        end)
    end)
end

-- ============================================================
-- ACTION: AUTO REACTION
-- ============================================================
local function tickReaction()
    local react = workspace:FindFirstChild("React")
    local active = react and react:FindFirstChild("isActive") and react.isActive.Value

    if not active then
        reacted = false
        return
    end

    if not autoReactOn or reacted then return end
    reacted = true

    local remote = getRemote("ReactionTest")
    if not remote then return end

    local delay = randomDelay(reactionMin, reactionMax)
    task.delay(delay, function()
        if not react.isActive.Value then return end

        -- the anti-cheat flag blocks the reaction remote
        local cooldown = player:FindFirstChild("ACCooldown")
        if cooldown then
            pcall(function() cooldown:Destroy() end)
        end

        pcall(function()
            remote:FireServer()
        end)
    end)
end

-- ============================================================
-- ACTION: BOMB HELPER / AUTO DEFUSE
-- ============================================================
local function getBombState()
    local bomb = workspace:FindFirstChild("DisarmBomb")
    if not bomb then return nil end

    local wires = bomb:FindFirstChild("Wires")
    local chosen = bomb:FindFirstChild("PlayerChosen")
    if not wires or not chosen then return nil end

    local badColor = nil
    local ids = {}
    for _, color in ipairs({ "red", "green", "yellow" }) do
        local wire = wires:FindFirstChild(color)
        if wire then
            local bad = wire:FindFirstChild("bad")
            local id = wire:FindFirstChild("id")
            if bad and bad.Value then badColor = color end
            ids[color] = id and id.Value or 0
        end
    end

    return {
        chosen = chosen.Value,
        bad = badColor,
        ids = ids,
    }
end

local function tickBomb()
    local state = getBombState()

    if not state or state.chosen ~= player then
        defuseStarted = false
        if UI.badWireLbl then
            UI.badWireLbl.Text = "Bomb:  not defusing"
            UI.badWireLbl.TextColor3 = Color3.fromRGB(140, 140, 155)
        end
        return
    end

    if UI.badWireLbl and bombHelperOn then
        if state.bad then
            UI.badWireLbl.Text = "BAD WIRE:  " .. state.bad:upper()
            UI.badWireLbl.TextColor3 = Color3.fromRGB(255, 80, 80)
        else
            UI.badWireLbl.Text = "Bomb:  reading wires…"
            UI.badWireLbl.TextColor3 = Color3.fromRGB(230, 230, 235)
        end
    end

    if not autoDefuseOn or not state.bad or defuseStarted then
        return
    end
    defuseStarted = true

    local safe = {}
    for _, color in ipairs({ "red", "green", "yellow" }) do
        if color ~= state.bad then safe[#safe + 1] = color end
    end

    -- shuffle
    for i = #safe, 2, -1 do
        local j = math.random(i)
        safe[i], safe[j] = safe[j], safe[i]
    end

    local cutWire = getRemote("CutWire")
    if not cutWire then return end

    task.spawn(function()
        for _, color in ipairs(safe) do
            task.wait(randomDelay(actionMin, actionMax))
            local current = getBombState()
            if not current or current.bad ~= state.bad or current.chosen ~= player then
                return
            end
            pcall(function()
                cutWire:FireServer(color)
            end)
        end
    end)
end

-- ============================================================
-- ACTION: PLAYER ESP
-- ============================================================
local ESP_PALETTE = {
    Color3.fromRGB(255, 90, 90),
    Color3.fromRGB(90, 200, 255),
    Color3.fromRGB(120, 255, 140),
    Color3.fromRGB(255, 200, 80),
    Color3.fromRGB(220, 130, 255),
}

local function espColor(plr)
    return ESP_PALETTE[(plr.UserId % #ESP_PALETTE) + 1]
end

local function clearEsp()
    for _, plr in ipairs(Players:GetPlayers()) do
        local char = plr.Character
        if char then
            local hl = char:FindFirstChild("ClaudiusHL")
            if hl then hl:Destroy() end
            local tag = char:FindFirstChild("ClaudiusTag")
            if tag then tag:Destroy() end
        end
    end
end

local function updateEsp()
    if not espOn then
        clearEsp()
        return
    end

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= player then
            local char = plr.Character
            local head = char and char:FindFirstChild("Head")
            if char and head then
                local hl = char:FindFirstChild("ClaudiusHL")
                if not hl then
                    hl = Instance.new("Highlight")
                    hl.Name = "ClaudiusHL"
                    hl.FillTransparency = 0.55
                    hl.OutlineTransparency = 0
                    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    hl.Parent = char
                end
                hl.FillColor = espColor(plr)
                hl.OutlineColor = Color3.new(1, 1, 1)

                local tag = char:FindFirstChild("ClaudiusTag")
                if not tag then
                    tag = Instance.new("BillboardGui")
                    tag.Name = "ClaudiusTag"
                    tag.Size = UDim2.new(0, 120, 0, 18)
                    tag.StudsOffset = Vector3.new(0, 2.3, 0)
                    tag.AlwaysOnTop = true
                    tag.Parent = head

                    local label = Instance.new("TextLabel")
                    label.Name = "Name"
                    label.Size = UDim2.fromScale(1, 1)
                    label.BackgroundTransparency = 1
                    label.TextColor3 = Color3.new(1, 1, 1)
                    label.TextStrokeTransparency = 0.3
                    label.Font = Enum.Font.GothamBold
                    label.TextSize = 13
                    label.Parent = tag
                end
                local label = tag:FindFirstChild("Name")
                if label then
                    label.Text = plr.DisplayName
                end
            end
        end
    end
end

-- ============================================================
-- ACTION: CARD ESP  (cards are folders inside Character.Cards)
-- ============================================================
local function clearCardEsp()
    for _, plr in ipairs(Players:GetPlayers()) do
        local char = plr.Character
        local head = char and char:FindFirstChild("Head")
        local tag = head and head:FindFirstChild("ClaudiusCards")
        if tag then tag:Destroy() end
    end
end

local function updateCardEsp()
    if not cardEspOn then
        clearCardEsp()
        return
    end

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= player then
            local char = plr.Character
            local head = char and char:FindFirstChild("Head")
            if head then
                local cards = char:FindFirstChild("Cards")
                local names = {}
                if cards then
                    for _, v in ipairs(cards:GetChildren()) do
                        if v:IsA("Folder") then
                            names[#names + 1] = v.Name
                        elseif v:IsA("BoolValue") and v.Name == "HiddenCard" and v.Value then
                            names[#names + 1] = "HIDDEN CARD"
                        elseif v:IsA("Decal") then
                            names[#names + 1] = "hidden?"
                        end
                    end
                end

                local tag = head:FindFirstChild("ClaudiusCards")
                if #names > 0 then
                    if not tag then
                        tag = Instance.new("BillboardGui")
                        tag.Name = "ClaudiusCards"
                        tag.Size = UDim2.new(0, 170, 0, 20)
                        tag.StudsOffset = Vector3.new(1.9, 0.9, 0)
                        tag.AlwaysOnTop = true
                        tag.Parent = head

                        local label = Instance.new("TextLabel")
                        label.Name = "Text"
                        label.Size = UDim2.fromScale(1, 1)
                        label.BackgroundTransparency = 1
                        label.TextColor3 = Color3.fromRGB(255, 220, 120)
                        label.TextStrokeTransparency = 0.35
                        label.Font = Enum.Font.GothamBold
                        label.TextSize = 13
                        label.TextXAlignment = Enum.TextXAlignment.Left
                        label.Parent = tag
                    end
                    local label = tag:FindFirstChild("Text")
                    if label then
                        label.Text = table.concat(names, "  ·  ")
                    end
                elseif tag then
                    tag:Destroy()
                end
            end
        end
    end
end

-- ============================================================
-- ACTION: AUTO POTATO
-- The client throws with a renamed remote, so we use the same
-- route the player does: aim at the target and simulate a click.
-- ============================================================
local function tickPotato()
    if not autoPotatoOn then return end

    local potato = workspace:FindFirstChild("HotPotato")
    local holder = potato and potato:FindFirstChild("CurrentHolder")
    local canThrow = potato and potato:FindFirstChild("CanBeThrown")
    if not holder or not canThrow then return end
    if holder.Value ~= player or not canThrow.Value then return end

    local now = tick()
    if now - lastPotatoTry < 1 then return end
    lastPotatoTry = now

    local char = player.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not root then return end

    local best, bestDist = nil, nil
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= player then
            local other = plr.Character
            local hum = other and other:FindFirstChildOfClass("Humanoid")
            local otherRoot = other and other:FindFirstChild("HumanoidRootPart")
            if otherRoot and hum and hum.Health > 0 then
                local d = (otherRoot.Position - root.Position).Magnitude
                if not bestDist or d < bestDist then
                    best, bestDist = plr, d
                end
            end
        end
    end

    local camera = workspace.CurrentCamera
    local targetHead = best and best.Character and best.Character:FindFirstChild("Head")
    if not camera or not targetHead then return end

    local screen, onScreen = camera:WorldToViewportPoint(targetHead.Position)
    if not onScreen then return end

    task.delay(randomDelay(actionMin, actionMax), function()
        if holder.Value ~= player or not canThrow.Value then return end

        local cooldown = player:FindFirstChild("ACCooldown")
        if cooldown then pcall(function() cooldown:Destroy() end) end

        pcall(function()
            local vim = game:GetService("VirtualInputManager")
            vim:SendMouseMoveEvent(screen.X, screen.Y, game)
            task.wait(0.05)
            vim:SendMouseButtonEvent(screen.X, screen.Y, 0, true,  game, 1)
            task.wait(0.05)
            vim:SendMouseButtonEvent(screen.X, screen.Y, 0, false, game, 1)
        end)
    end)
end

-- ============================================================
-- ACTION: NIGHT VISION
-- ============================================================
local function applyNightVision()
    local lighting = game:GetService("Lighting")

    if nightVisionOn then
        if not nvSaved then
            nvSaved = {
                Ambient     = lighting.Ambient,
                Outdoor     = lighting.OutdoorAmbient,
                Brightness  = lighting.Brightness,
                Exposure    = lighting.ExposureCompensation,
            }
        end

        lighting.Ambient              = Color3.fromRGB(150, 150, 150)
        lighting.OutdoorAmbient       = Color3.fromRGB(150, 150, 150)
        lighting.Brightness           = 2
        lighting.ExposureCompensation = 1

        if not nvEffect or not nvEffect.Parent then
            nvEffect = Instance.new("ColorCorrectionEffect")
            nvEffect.Name       = "ClaudiusNightVision"
            nvEffect.Brightness = 0.15
            nvEffect.Contrast   = 0.2
            nvEffect.Saturation = 0.1
            nvEffect.TintColor  = Color3.fromRGB(205, 255, 215)
            nvEffect.Parent     = lighting
        end
    else
        if nvSaved then
            pcall(function()
                lighting.Ambient              = nvSaved.Ambient
                lighting.OutdoorAmbient       = nvSaved.Outdoor
                lighting.Brightness           = nvSaved.Brightness
                lighting.ExposureCompensation = nvSaved.Exposure
            end)
            nvSaved = nil
        end
        if nvEffect then
            nvEffect:Destroy()
            nvEffect = nil
        end
    end
end

-- ============================================================
-- MAIN TICK
-- ============================================================
local function mainTick()
    pcall(tickMathQuiz)
    pcall(tickReaction)
    pcall(tickBomb)
    pcall(tickPotato)
    pcall(applyNightVision)

    local now = tick()
    if now - lastEspUpdate >= CONFIG.espInterval then
        lastEspUpdate = now
        pcall(updateEsp)
        pcall(updateCardEsp)
    end
end

-- ============================================================
-- MOUSE UNLOCK (Infinite-Yield style · AltGr+F / Alt+F)
-- ============================================================
local mouseUnlocked = false
local RENDER_BINDING = "ClaudiusDeathBoxMouse"
local DEFAULT_CURSOR = "rbxasset://textures/Cursors/CursorArrow.png"
local savedBehavior, savedIconEnabled, savedCursorIcon
local enforcerStarted = false

local function applyFreeMouse()
    pcall(function()
        UserInputService.MouseBehavior    = Enum.MouseBehavior.Default
        UserInputService.MouseIconEnabled = true
    end)
    pcall(function()
        player:GetMouse().Icon = DEFAULT_CURSOR
    end)
end

local function applySavedMouse()
    pcall(function()
        UserInputService.MouseBehavior    = savedBehavior or Enum.MouseBehavior.LockCenter
        UserInputService.MouseIconEnabled = (savedIconEnabled ~= false)
    end)
    pcall(function()
        player:GetMouse().Icon = savedCursorIcon or ""
    end)
end

local function startMouseEnforcer()
    if enforcerStarted then return end
    enforcerStarted = true

    pcall(function() RunService:UnbindFromRenderStep(RENDER_BINDING) end)
    pcall(function()
        RunService:BindToRenderStep(RENDER_BINDING, Enum.RenderPriority.Last.Value, function()
            if mouseUnlocked then applyFreeMouse() end
        end)
    end)
    RunService.Heartbeat:Connect(function()
        if mouseUnlocked then applyFreeMouse() end
    end)
end

local function setMouseUnlocked(state)
    if state and not mouseUnlocked then
        pcall(function()
            savedBehavior    = UserInputService.MouseBehavior
            savedIconEnabled = UserInputService.MouseIconEnabled
            savedCursorIcon  = player:GetMouse().Icon
        end)
    end
    mouseUnlocked = state
    if state then applyFreeMouse() else applySavedMouse() end
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.KeyCode ~= Enum.KeyCode.F then return end
    local alt = UserInputService:IsKeyDown(Enum.KeyCode.LeftAlt)
            or UserInputService:IsKeyDown(Enum.KeyCode.RightAlt)
            or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
            or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
    if alt then
        setMouseUnlocked(not mouseUnlocked)
    end
end)

-- ============================================================
-- THEME
-- ============================================================
local C = {
    bg        = Color3.fromRGB(18, 18, 22),
    panel     = Color3.fromRGB(26, 26, 32),
    sidebar   = Color3.fromRGB(22, 22, 28),
    accent    = Color3.fromRGB(0, 120, 215),
    text      = Color3.fromRGB(230, 230, 235),
    textDim   = Color3.fromRGB(140, 140, 155),
    border    = Color3.fromRGB(45, 45, 55),
    toggleOn  = Color3.fromRGB(0, 180, 120),
    toggleOff = Color3.fromRGB(55, 55, 65),
    red       = Color3.fromRGB(200, 60, 60),
    green     = Color3.fromRGB(0, 200, 130),
}

-- ============================================================
-- GUI HELPERS
-- ============================================================
local function mkCorner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 6)
    c.Parent = parent
end

local function mkStroke(parent, color, thickness)
    local s = Instance.new("UIStroke")
    s.Color           = color or C.border
    s.Thickness       = thickness or 1
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = parent
end

local function mkLabel(parent, props)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.TextColor3 = C.text
    l.Font = Enum.Font.GothamMedium
    l.TextSize = 13
    l.TextXAlignment = Enum.TextXAlignment.Left
    for k, v in pairs(props) do l[k] = v end
    l.Parent = parent
    return l
end

local function mkButton(parent, props)
    local b = Instance.new("TextButton")
    b.AutoButtonColor  = false
    b.BackgroundColor3 = C.panel
    b.TextColor3       = C.text
    b.Font             = Enum.Font.GothamMedium
    b.TextSize         = 13
    for k, v in pairs(props) do b[k] = v end
    b.Parent = parent
    mkCorner(b, 6)
    return b
end

local function mkToggle(parent, props, getter, setter)
    local row = Instance.new("Frame")
    row.Size             = UDim2.new(1, -20, 0, 36)
    row.BackgroundColor3 = C.panel
    row.BorderSizePixel  = 0
    row.Parent           = parent
    mkCorner(row, 8)

    mkLabel(row, {
        Text     = props.text or "Toggle",
        Position = UDim2.new(0, 12, 0, 0),
        Size     = UDim2.new(1, -90, 1, 0),
    })

    local btn = Instance.new("TextButton")
    btn.Size            = UDim2.new(0, 60, 0, 24)
    btn.Position        = UDim2.new(1, -70, 0.5, -12)
    btn.AutoButtonColor = false
    btn.Font            = Enum.Font.GothamBold
    btn.TextSize        = 11
    btn.Parent          = row
    mkCorner(btn, 12)

    local function refresh()
        local on = getter()
        btn.Text             = on and "ON" or "OFF"
        btn.BackgroundColor3 = on and C.toggleOn or C.toggleOff
    end
    refresh()

    btn.MouseButton1Click:Connect(function()
        setter(not getter())
        refresh()
    end)

    return row
end

local function mkStepper(parent, order, labelText, getValue, setValue, step, minV, maxV, fmt)
    local row = Instance.new("Frame")
    row.Size             = UDim2.new(1, -20, 0, 36)
    row.BackgroundColor3 = C.panel
    row.BorderSizePixel  = 0
    row.LayoutOrder      = order
    row.Parent           = parent
    mkCorner(row, 8)

    mkLabel(row, {
        Text     = labelText,
        Position = UDim2.new(0, 12, 0, 0),
        Size     = UDim2.new(0, 140, 1, 0),
    })

    local minus = mkButton(row, {
        Text = "-", Size = UDim2.new(0, 30, 0, 26),
        Position = UDim2.new(0, 160, 0.5, -13),
        BackgroundColor3 = C.border, TextSize = 16,
    })
    local valLbl = mkLabel(row, {
        Text = fmt(getValue()),
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Center,
        Position = UDim2.new(0, 196, 0, 0),
        Size = UDim2.new(0, 70, 1, 0),
    })
    local plus = mkButton(row, {
        Text = "+", Size = UDim2.new(0, 30, 0, 26),
        Position = UDim2.new(0, 272, 0.5, -13),
        BackgroundColor3 = C.border, TextSize = 16,
    })

    minus.MouseButton1Click:Connect(function()
        setValue(math.max(minV, getValue() - step))
        valLbl.Text = fmt(getValue())
    end)
    plus.MouseButton1Click:Connect(function()
        setValue(math.min(maxV, getValue() + step))
        valLbl.Text = fmt(getValue())
    end)
end

-- ============================================================
-- LOADING SCREEN
-- ============================================================
local function showLoadingScreen(done)
    local pg = player:FindFirstChild("PlayerGui")
    if not pg then
        if done then done() end
        return
    end

    local ok, err = pcall(function()
        local sg = Instance.new("ScreenGui")
        sg.Name           = "ClaudiusDeathBoxLoading"
        sg.IgnoreGuiInset = true
        sg.ResetOnSpawn   = false
        sg.DisplayOrder   = 999
        sg.Parent         = pg

        local bg = Instance.new("Frame")
        bg.Size             = UDim2.fromScale(1, 1)
        bg.BackgroundColor3 = C.bg
        bg.BorderSizePixel  = 0
        bg.Parent           = sg

        mkLabel(bg, {
            Text           = "C L A U D I U S",
            Size           = UDim2.new(1, 0, 0, 60),
            Position       = UDim2.new(0, 0, 0.35, 0),
            Font           = Enum.Font.GothamBold,
            TextSize       = 36,
            TextColor3     = C.accent,
            TextXAlignment = Enum.TextXAlignment.Center,
        })

        mkLabel(bg, {
            Text           = "Death in the Box  ·  Hub",
            Size           = UDim2.new(1, 0, 0, 24),
            Position       = UDim2.new(0, 0, 0.35, 55),
            Font           = Enum.Font.Gotham,
            TextSize       = 14,
            TextColor3     = C.textDim,
            TextXAlignment = Enum.TextXAlignment.Center,
        })

        local barBG = Instance.new("Frame")
        barBG.Size             = UDim2.new(0, 300, 0, 6)
        barBG.Position         = UDim2.new(0.5, -150, 0.35, 100)
        barBG.BackgroundColor3 = C.border
        barBG.BorderSizePixel  = 0
        barBG.Parent           = bg
        mkCorner(barBG, 3)

        local barFill = Instance.new("Frame")
        barFill.Size             = UDim2.new(0, 0, 1, 0)
        barFill.BackgroundColor3 = C.accent
        barFill.BorderSizePixel  = 0
        barFill.Parent           = barBG
        mkCorner(barFill, 3)

        local statusLabel = mkLabel(bg, {
            Text           = "Initialising…",
            Size           = UDim2.new(1, 0, 0, 20),
            Position       = UDim2.new(0, 0, 0.35, 115),
            TextColor3     = C.textDim,
            Font           = Enum.Font.Gotham,
            TextSize       = 12,
            TextXAlignment = Enum.TextXAlignment.Center,
        })

        local steps = {
            { 0.5, "Reading game scripts…" },
            { 1.0, "Ready!" },
        }
        for _, step in ipairs(steps) do
            local pct, msg = step[1], step[2]
            pcall(function()
                TweenService:Create(
                    barFill,
                    TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                    { Size = UDim2.new(pct, 0, 1, 0) }
                ):Play()
            end)
            statusLabel.Text = msg
            task.wait(0.4)
        end

        task.wait(0.25)

        pcall(function()
            for _, child in ipairs(bg:GetDescendants()) do
                if child:IsA("TextLabel") or child:IsA("Frame") then
                    TweenService:Create(
                        child, TweenInfo.new(0.4),
                        { BackgroundTransparency = 1, TextTransparency = 1 }
                    ):Play()
                end
            end
        end)
        task.wait(0.45)

        pcall(function() sg:Destroy() end)
        if done then done() end
    end)

    if not ok then
        print("[Claudius] Loading screen error: " .. tostring(err))
        pcall(function()
            local existing = pg:FindFirstChild("ClaudiusDeathBoxLoading")
            if existing then existing:Destroy() end
        end)
        if done then done() end
    end
end

-- ============================================================
-- MAIN GUI
-- ============================================================
local activeTab = "Info"

local function buildMainGUI()
    local pg = player:FindFirstChild("PlayerGui")
    if not pg then return end

    if gui then pcall(function() gui:Destroy() end) end

    local sg = Instance.new("ScreenGui")
    sg.Name           = "ClaudiusDeathBoxHub"
    sg.IgnoreGuiInset = true
    sg.ResetOnSpawn   = false
    sg.DisplayOrder   = 500
    sg.Parent         = pg
    gui = sg

    -- WINDOW
    local window = Instance.new("Frame")
    window.Name             = "Window"
    window.Size             = UDim2.new(0, 640, 0, 420)
    window.Position         = UDim2.new(0.5, -320, 0.5, -210)
    window.BackgroundColor3 = C.bg
    window.BorderSizePixel  = 0
    window.Parent           = sg
    mkCorner(window, 10)
    mkStroke(window, C.border, 1)

    -- TITLE BAR
    local titleBar = Instance.new("Frame")
    titleBar.Name             = "TitleBar"
    titleBar.Size             = UDim2.new(1, 0, 0, 36)
    titleBar.BackgroundColor3 = C.sidebar
    titleBar.BorderSizePixel  = 0
    titleBar.Parent           = window
    mkCorner(titleBar, 10)

    local titleCover = Instance.new("Frame")
    titleCover.Size             = UDim2.new(1, 0, 0, 14)
    titleCover.Position         = UDim2.new(0, 0, 0, 22)
    titleCover.BackgroundColor3 = C.sidebar
    titleCover.BorderSizePixel  = 0
    titleCover.Parent           = titleBar

    mkLabel(titleBar, {
        Text       = "  Claudius",
        Font       = Enum.Font.GothamBold,
        TextSize   = 14,
        TextColor3 = C.accent,
        Size       = UDim2.new(0, 200, 1, 0),
    })

    mkLabel(titleBar, {
        Text       = "Death in the Box  ·  v1.0",
        Font       = Enum.Font.Gotham,
        TextSize   = 11,
        TextColor3 = C.textDim,
        Size       = UDim2.new(0, 240, 1, 0),
        Position   = UDim2.new(0, 120, 0, 0),
    })

    local minBtn = mkButton(titleBar, {
        Text             = "–",
        Size             = UDim2.new(0, 30, 0, 26),
        Position         = UDim2.new(1, -70, 0, 5),
        BackgroundColor3 = C.panel,
        TextColor3       = C.text,
        Font             = Enum.Font.GothamBold,
        TextSize         = 16,
    })

    local closeBtn = mkButton(titleBar, {
        Text             = "X",
        Size             = UDim2.new(0, 30, 0, 26),
        Position         = UDim2.new(1, -34, 0, 5),
        BackgroundColor3 = C.red,
        TextColor3       = Color3.new(1, 1, 1),
        Font             = Enum.Font.GothamBold,
        TextSize         = 12,
    })
    closeBtn.MouseButton1Click:Connect(function()
        pcall(function() sg:Destroy() end)
    end)

    -- DRAGGING
    local dragging, dragStart, startPos = false, nil, nil
    titleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging  = true
            dragStart = input.Position
            startPos  = window.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            local delta = input.Position - dragStart
            window.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)

    -- SIDEBAR
    local sidebar = Instance.new("Frame")
    sidebar.Name             = "Sidebar"
    sidebar.Size             = UDim2.new(0, 150, 1, -36)
    sidebar.Position         = UDim2.new(0, 0, 0, 36)
    sidebar.BackgroundColor3 = C.sidebar
    sidebar.BorderSizePixel  = 0
    sidebar.Parent           = window

    local tabs       = { "Info", "Exploits", "Cards", "Stats", "Settings" }
    local tabButtons = {}
    local tabFrames  = {}

    -- CONTENT
    local content = Instance.new("Frame")
    content.Name             = "Content"
    content.Size             = UDim2.new(1, -150, 1, -36)
    content.Position         = UDim2.new(0, 150, 0, 36)
    content.BackgroundColor3 = C.bg
    content.BorderSizePixel  = 0
    content.Parent           = window

    for _, name in ipairs(tabs) do
        local f = Instance.new("ScrollingFrame")
        f.Name                   = "Tab_" .. name
        f.Size                   = UDim2.fromScale(1, 1)
        f.BackgroundTransparency = 1
        f.BorderSizePixel        = 0
        f.ScrollBarThickness     = 4
        f.ScrollBarImageColor3    = C.accent
        f.CanvasSize             = UDim2.new(0, 0, 0, 0)
        f.AutomaticCanvasSize    = Enum.AutomaticSize.Y
        f.Parent                 = content
        f.Visible                = (name == activeTab)

        local layout = Instance.new("UIListLayout")
        layout.SortOrder = Enum.SortOrder.LayoutOrder
        layout.Padding   = UDim.new(0, 8)
        layout.Parent    = f

        local pad = Instance.new("UIPadding")
        pad.PaddingTop    = UDim.new(0, 12)
        pad.PaddingBottom = UDim.new(0, 12)
        pad.PaddingLeft   = UDim.new(0, 12)
        pad.PaddingRight  = UDim.new(0, 12)
        pad.Parent        = f

        tabFrames[name] = f
    end

    for i, name in ipairs(tabs) do
        local btn = Instance.new("TextButton")
        btn.Name             = "TabBtn_" .. name
        btn.Size             = UDim2.new(1, -16, 0, 30)
        btn.Position         = UDim2.new(0, 8, 0, 8 + (i - 1) * 36)
        btn.AutoButtonColor  = false
        btn.BackgroundColor3 = (name == activeTab) and C.accent or C.sidebar
        btn.TextColor3       = (name == activeTab) and Color3.new(1, 1, 1) or C.textDim
        btn.Font             = Enum.Font.GothamMedium
        btn.TextSize         = 12
        btn.TextXAlignment   = Enum.TextXAlignment.Left
        btn.Text             = "  " .. name
        btn.Parent           = sidebar
        mkCorner(btn, 6)

        btn.MouseButton1Click:Connect(function()
            activeTab = name
            for n, b in pairs(tabButtons) do
                local isActive = (n == name)
                b.BackgroundColor3 = isActive and C.accent or C.sidebar
                b.TextColor3       = isActive and Color3.new(1, 1, 1) or C.textDim
            end
            for n, f in pairs(tabFrames) do
                f.Visible = (n == name)
            end
        end)

        tabButtons[name] = btn
    end

    -- MINIMIZE
    local minimized = false
    local expandedHeight = 420
    local function setMinimized(state)
        minimized       = state
        content.Visible = not state
        sidebar.Visible = not state
        window.Size     = state and UDim2.new(0, 640, 0, 36)
                                or UDim2.new(0, 640, 0, expandedHeight)
        minBtn.Text     = state and "+" or "–"
    end
    minBtn.MouseButton1Click:Connect(function()
        setMinimized(not minimized)
    end)

    local lastTitleClick = 0
    titleBar.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        local now = tick()
        if now - lastTitleClick < 0.35 then
            setMinimized(not minimized)
        end
        lastTitleClick = now
    end)

    -- ========================================================
    -- TAB: INFO
    -- ========================================================
    local infoF = tabFrames["Info"]

    mkLabel(infoF, {
        Text        = "Death in the Box – Claudius Hub",
        Font        = Enum.Font.GothamBold,
        TextSize    = 18,
        Size        = UDim2.new(1, 0, 0, 28),
        LayoutOrder = 1,
    })

    mkLabel(infoF, {
        Text = [[
Exploits built from the game's own client scripts.

• Auto Math Quiz – the correct answer is
  replicated in workspace.Multiplayer.Games.
  MathQuiz.Answer, so it is submitted through
  Remote.SubmitAnswer.

• Auto Reaction – fires Remote.ReactionTest
  with a human delay and clears the
  "ACCooldown" flag the anti-cheat sets.

• Bomb Helper – DisarmBombClient marks the
  bad wire with a BoolValue; the hub shows it.

• Auto Defuse – cuts the two safe wires via
  Remote.CutWire.

• Player ESP – highlight + name over every
  other player, through walls.

• Card ESP – shows each player's cards
  (and HIDDEN CARD) next to them.

• Auto Potato – when you hold the hot
  potato, aims at the nearest player and
  clicks to throw it.

• Night Vision – brightens the map with a
  client-side lighting override.

All actions are paced (0.25–0.7 s) because the
game's ACDetect only watches click speed.

AltGr+F / Alt+F unlocks the mouse.
Drag the title bar; "–" minimizes.]],
        Font           = Enum.Font.Gotham,
        TextSize       = 13,
        TextColor3     = C.textDim,
        TextWrapped    = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        Size           = UDim2.new(1, 0, 0, 360),
        LayoutOrder    = 2,
    })

    -- ========================================================
    -- TAB: EXPLOITS
    -- ========================================================
    local exF = tabFrames["Exploits"]

    mkLabel(exF, {
        Text        = "Exploits",
        Font        = Enum.Font.GothamBold,
        TextSize    = 18,
        Size        = UDim2.new(1, 0, 0, 28),
        LayoutOrder = 1,
    })

    mkToggle(exF, { text = "Auto Math Quiz" },
        function() return autoMathOn end,
        function(v) autoMathOn = v end)

    mkToggle(exF, { text = "Auto Reaction" },
        function() return autoReactOn end,
        function(v) autoReactOn = v end)

    mkToggle(exF, { text = "Bomb Helper" },
        function() return bombHelperOn end,
        function(v) bombHelperOn = v end)

    mkToggle(exF, { text = "Auto Defuse" },
        function() return autoDefuseOn end,
        function(v) autoDefuseOn = v end)

    mkToggle(exF, { text = "Player ESP" },
        function() return espOn end,
        function(v)
            espOn = v
            if not v then clearEsp() end
        end)

    mkToggle(exF, { text = "Card ESP" },
        function() return cardEspOn end,
        function(v)
            cardEspOn = v
            if not v then clearCardEsp() end
        end)

    mkToggle(exF, { text = "Auto Potato" },
        function() return autoPotatoOn end,
        function(v) autoPotatoOn = v end)

    mkToggle(exF, { text = "Night Vision" },
        function() return nightVisionOn end,
        function(v)
            nightVisionOn = v
            applyNightVision()
        end)

    local statusPanel = Instance.new("Frame")
    statusPanel.Size             = UDim2.new(1, -20, 0, 90)
    statusPanel.BackgroundColor3 = C.panel
    statusPanel.BorderSizePixel  = 0
    statusPanel.LayoutOrder      = 7
    statusPanel.Parent           = exF
    mkCorner(statusPanel, 8)

    UI.badWireLbl = mkLabel(statusPanel, {
        Text     = "Bomb:  not defusing",
        TextSize = 14,
        Position = UDim2.new(0, 12, 0, 10),
        Size     = UDim2.new(1, -24, 0, 20),
    })

    UI.gameLbl = mkLabel(statusPanel, {
        Text       = "Current game:  –",
        TextSize   = 12,
        TextColor3 = C.textDim,
        Position   = UDim2.new(0, 12, 0, 36),
        Size       = UDim2.new(1, -24, 0, 18),
    })

    UI.reactLbl = mkLabel(statusPanel, {
        Text       = "Reaction round:  idle",
        TextSize   = 12,
        TextColor3 = C.textDim,
        Position   = UDim2.new(0, 12, 0, 58),
        Size       = UDim2.new(1, -24, 0, 18),
    })

    -- ========================================================
    -- TAB: CARDS
    -- ========================================================
    local cardsF = tabFrames["Cards"]

    mkLabel(cardsF, {
        Text        = "Cards",
        Font        = Enum.Font.GothamBold,
        TextSize    = 18,
        Size        = UDim2.new(1, 0, 0, 28),
        LayoutOrder = 1,
    })

    local cardsFolder = ReplicatedStorage:FindFirstChild("Cards")
    local order = 1
    if cardsFolder then
        local cardNames = {}
        for _, card in ipairs(cardsFolder:GetChildren()) do
            cardNames[#cardNames + 1] = card
        end
        table.sort(cardNames, function(a, b) return a.Name < b.Name end)

        for _, card in ipairs(cardNames) do
            local props = card:FindFirstChild("Properties")
            local desc  = card:FindFirstChild("Description")
            if desc then
                order = order + 1
                local row = Instance.new("Frame")
                row.Size             = UDim2.new(1, -20, 0, 54)
                row.BackgroundColor3 = C.panel
                row.BorderSizePixel  = 0
                row.LayoutOrder      = order
                row.Parent           = cardsF
                mkCorner(row, 8)

                mkLabel(row, {
                    Text       = card.Name,
                    Font       = Enum.Font.GothamBold,
                    TextSize   = 13,
                    Position   = UDim2.new(0, 10, 0, 5),
                    Size       = UDim2.new(1, -20, 0, 18),
                })

                mkLabel(row, {
                    Text       = (props and tostring(props.Value) or "") .. "  ·  " .. tostring(desc.Value),
                    TextSize   = 11,
                    TextColor3 = C.textDim,
                    TextWrapped = true,
                    Position   = UDim2.new(0, 10, 0, 23),
                    Size       = UDim2.new(1, -20, 0, 28),
                    TextYAlignment = Enum.TextYAlignment.Top,
                })
            end
        end
    end

    -- ========================================================
    -- TAB: STATS
    -- ========================================================
    local statsF = tabFrames["Stats"]

    mkLabel(statsF, {
        Text        = "Stats",
        Font        = Enum.Font.GothamBold,
        TextSize    = 18,
        Size        = UDim2.new(1, 0, 0, 28),
        LayoutOrder = 1,
    })

    local statsLbl = mkLabel(statsF, {
        Text        = "Loading…",
        Font        = Enum.Font.Code,
        TextSize    = 12,
        TextColor3  = C.textDim,
        TextWrapped = true,
        Size        = UDim2.new(1, -20, 0, 300),
        LayoutOrder = 2,
        TextYAlignment = Enum.TextYAlignment.Top,
    })
    UI.statsLbl = statsLbl

    -- ========================================================
    -- TAB: SETTINGS
    -- ========================================================
    local setF = tabFrames["Settings"]

    mkLabel(setF, {
        Text        = "Settings",
        Font        = Enum.Font.GothamBold,
        TextSize    = 18,
        Size        = UDim2.new(1, 0, 0, 28),
        LayoutOrder = 1,
    })

    mkStepper(setF, 2, "Reaction min (s)", function() return reactionMin end,
        function(v) reactionMin = v end, 0.05, 0.10, 2,
        function(v) return string.format("%.2f", v) end)

    mkStepper(setF, 3, "Reaction max (s)", function() return reactionMax end,
        function(v) reactionMax = v end, 0.05, 0.10, 2,
        function(v) return string.format("%.2f", v) end)

    mkStepper(setF, 4, "Action min (s)", function() return actionMin end,
        function(v) actionMin = v end, 0.05, 0.15, 3,
        function(v) return string.format("%.2f", v) end)

    mkStepper(setF, 5, "Action max (s)", function() return actionMax end,
        function(v) actionMax = v end, 0.05, 0.15, 3,
        function(v) return string.format("%.2f", v) end)
end

-- ============================================================
-- STATS REFRESH
-- ============================================================
local function refreshStats()
    if not UI.statsLbl then return end

    local lines = {}
    local stats = ReplicatedStorage:FindFirstChild("PlayerStats")
    if stats then
        local ls = stats:FindFirstChild("leaderstats")
        if ls then
            for _, v in ipairs(ls:GetChildren()) do
                if v:IsA("ValueBase") then
                    lines[#lines + 1] = v.Name .. ": " .. tostring(v.Value)
                end
            end
        end

        local adv = stats:FindFirstChild("AdvancedStats")
        if adv then
            for _, v in ipairs(adv:GetChildren()) do
                if v:IsA("ValueBase") then
                    lines[#lines + 1] = v.Name .. ": " .. tostring(v.Value)
                end
            end
        end

        local total = stats:FindFirstChild("TotalTimeSpent")
        if total then lines[#lines + 1] = "TotalTimeSpent: " .. tostring(total.Value) end
        local revives = stats:FindFirstChild("Revive")
        if revives then lines[#lines + 1] = "Revives: " .. tostring(revives.Value) end
        local robux = stats:FindFirstChild("RobuxSpent")
        if robux then lines[#lines + 1] = "RobuxSpent: " .. tostring(robux.Value) end
    end

    if #lines == 0 then lines[#lines + 1] = "No stats available." end
    UI.statsLbl.Text = table.concat(lines, "\\n")
end

-- ========================================================
-- GAME STATUS LABELS
-- ========================================================
local function refreshGameLabels()
    if UI.gameLbl then
        local mp = workspace:FindFirstChild("Multiplayer")
        local cg = mp and mp:FindFirstChild("CurrentGame")
        UI.gameLbl.Text = "Current game:  " .. tostring(cg and cg.Value and cg.Value.Name or "–")
    end
    if UI.reactLbl then
        local react = workspace:FindFirstChild("React")
        local active = react and react.isActive and react.isActive.Value
        UI.reactLbl.Text = "Reaction round:  " .. (active and "ACTIVE" or "idle")
        UI.reactLbl.TextColor3 = active and C.green or C.textDim
    end
end

-- ============================================================
-- STARTUP
-- ============================================================
local function waitForCharacter(timeout)
    timeout = timeout or 30
    local t0 = tick()
    repeat
        local char = player.Character
        if char and char:FindFirstChildOfClass("Humanoid")
            and char:FindFirstChild("HumanoidRootPart") then
            return char
        end
        task.wait(0.5)
    until tick() - t0 >= timeout
    return player.Character
end

local function safeInit()
    print("[Claudius] Waiting for character (max 30 s)…")
    local char = waitForCharacter(30)
    if char then
        print("[Claudius] Character found: " .. char.Name)
    else
        print("[Claudius] No character yet – continuing anyway.")
    end

    print("[Claudius] Waiting 5 s for the game UI…")
    task.wait(5)

    showLoadingScreen(function()
        local ok, err = pcall(buildMainGUI)
        if ok then
            print("[Claudius] GUI ready.")
        else
            print("[Claudius] ERROR building GUI: " .. tostring(err))
        end
    end)

    task.delay(8, function()
        if not gui then
            pcall(buildMainGUI)
        end
    end)

    startMouseEnforcer()

    task.spawn(function()
        while true do
            pcall(mainTick)
            task.wait(CONFIG.scanInterval)
        end
    end)

    task.spawn(function()
        while true do
            pcall(refreshStats)
            pcall(refreshGameLabels)
            task.wait(1)
        end
    end)
end

task.spawn(function()
    print("[Claudius] Script loaded. Starting…")
    local ok, err = pcall(safeInit)
    if not ok then
        print("[Claudius] FATAL init error: " .. tostring(err))
    end
end)
