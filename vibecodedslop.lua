--[[
    AxonicUI Library — rev 3
    Changes from rev 2:
      · _justDismissed flag: InputBegan dismiss sets it true,
        task.defer resets it after current-frame events flush.
        choiceBtn.Activated bails early when flag is set.
        Prevents mouse-down close → mouse-up reopen on the same button.
    Everything else identical to rev 2.
--]]

local AxonicUI  = {}
AxonicUI.__index = AxonicUI

local Players          = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer      = Players.LocalPlayer

-- ── Font compatibility ────────────────────────────────────────────────────────

local F = {}
local _fontOk = pcall(function()
    F.Regular = Font.new("rbxasset://fonts/families/BuilderSans.json")
    F.Medium  = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Medium)
    F.Bold    = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)
    F.prop    = "FontFace"
end)
if not _fontOk then
    F.Regular = Enum.Font.Gotham
    F.Medium  = Enum.Font.GothamMedium
    F.Bold    = Enum.Font.GothamBold
    F.prop    = "Font"
end

-- ── Shared dropdown state ─────────────────────────────────────────────────────

local _openMenu      = nil    -- Frame | nil
local _justDismissed = false  -- true for the duration of the frame a dismiss fires

-- ── Theme ─────────────────────────────────────────────────────────────────────

local theme = {
    Window       = Color3.fromRGB(13,  13,  15),
    Header       = Color3.fromRGB(17,  17,  20),
    Card         = Color3.fromRGB(20,  20,  24),
    Button       = Color3.fromRGB(22,  22,  26),
    Hover        = Color3.fromRGB(29,  30,  35),
    Border       = Color3.fromRGB(40,  41,  47),
    BorderBright = Color3.fromRGB(64,  66,  75),
    Text         = Color3.fromRGB(242, 243, 246),
    Muted        = Color3.fromRGB(156, 158, 167),
    Faint        = Color3.fromRGB(98,  100, 109),
    Active       = Color3.fromRGB(118, 121, 136),
}

-- ── Layout constants ──────────────────────────────────────────────────────────

local PANEL_W   = 320
local CONTENT_X = 15
local CONTENT_W = 290
local HEADER_H  = 49
local PAD_TOP   = 9
local PAD_BOT   = 8
local ROW_GAP   = 6

-- ── Primitives ────────────────────────────────────────────────────────────────

local function make(class, props, parent)
    local obj = Instance.new(class)
    for k, v in pairs(props) do obj[k] = v end
    obj.Parent = parent
    return obj
end

local function round(obj, n)
    make("UICorner", {CornerRadius = UDim.new(0, n)}, obj)
end

local function outline(obj, color, transparency)
    make("UIStroke", {
        Color        = color or theme.Border,
        Thickness    = 1,
        Transparency = transparency or 0.27,
    }, obj)
end

local function mkLabel(parent, text, x, y, w, h, size, color, font)
    return make("TextLabel", {
        Position               = UDim2.fromOffset(x, y),
        Size                   = UDim2.fromOffset(w, h),
        BackgroundTransparency = 1,
        Text                   = text or "",
        TextSize               = size or 12,
        TextColor3             = color or theme.Text,
        [F.prop]               = font or F.Regular,
        TextXAlignment         = Enum.TextXAlignment.Left,
    }, parent)
end

local function mkRow(parent, y, h)
    local f = make("Frame", {
        Position         = UDim2.fromOffset(CONTENT_X, y),
        Size             = UDim2.fromOffset(CONTENT_W, h),
        BackgroundColor3 = theme.Card,
        BorderSizePixel  = 0,
    }, parent)
    round(f, 3)
    outline(f)
    return f
end

local function mkButton(parent, text, x, y, w, h)
    local b = make("TextButton", {
        Position         = UDim2.fromOffset(x, y),
        Size             = UDim2.fromOffset(w, h),
        BackgroundColor3 = theme.Button,
        BorderSizePixel  = 0,
        AutoButtonColor  = false,
        Text             = text or "",
        [F.prop]         = F.Medium,
        TextSize         = 12,
        TextColor3       = theme.Text,
    }, parent)
    round(b, 3)
    outline(b)
    b.MouseEnter:Connect(function() b.BackgroundColor3 = theme.Hover  end)
    b.MouseLeave:Connect(function() b.BackgroundColor3 = theme.Button end)
    return b
end

local function startupScale(vp)
    return math.min(1, math.max(0.12, math.min(
        (vp.X - 48) / 1226,
        (vp.Y - 32) / 455
    )))
end

-- ── Window constructor ────────────────────────────────────────────────────────

function AxonicUI.new(title, subtitle)
    local self      = setmetatable({}, AxonicUI)
    self._conns     = {}
    self._y         = PAD_TOP
    self._statusObj = nil

    local pg  = LocalPlayer:WaitForChild("PlayerGui")
    local gui = make("ScreenGui", {
        Name           = "AxonicUILib_" .. tostring(math.random(100000, 999999)),
        IgnoreGuiInset = true,
        ResetOnSpawn   = false,
        DisplayOrder   = 110,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, pg)
    self._gui = gui

    local panel = make("Frame", {
        AnchorPoint      = Vector2.new(0.5, 0.5),
        Position         = UDim2.new(0.5, 0, 0.5, 0),
        Size             = UDim2.fromOffset(PANEL_W, HEADER_H + PAD_TOP + PAD_BOT),
        BackgroundColor3 = theme.Window,
        BorderSizePixel  = 0,
        ClipsDescendants = false,
    }, gui)
    round(panel, 7)
    outline(panel, theme.BorderBright)
    self._panel = panel

    local uiScale = make("UIScale", {Scale = 1}, panel)

    -- Header
    local header = make("Frame", {
        Size             = UDim2.new(1, 0, 0, HEADER_H),
        BackgroundColor3 = theme.Header,
        BorderSizePixel  = 0,
    }, panel)
    round(header, 7)
    make("Frame", {
        Position         = UDim2.fromOffset(0, 7),
        Size             = UDim2.new(1, 0, 1, -7),
        BackgroundColor3 = theme.Header,
        BorderSizePixel  = 0,
    }, header)
    make("Frame", {
        Position         = UDim2.new(0, 0, 1, -1),
        Size             = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = theme.Border,
        BorderSizePixel  = 0,
    }, header)

    mkLabel(header, title    or "AxonicUI", 15, 6,  220, 20, 15, theme.Text,  F.Bold)
    mkLabel(header, subtitle or "",         15, 26, 225, 13, 10, theme.Muted, F.Regular)

    local closeBtn = make("TextButton", {
        Position         = UDim2.new(1, -40, 0, 11),
        Size             = UDim2.fromOffset(27, 27),
        BackgroundColor3 = theme.Button,
        BorderSizePixel  = 0,
        Text             = "×",
        TextSize         = 15,
        [F.prop]         = F.Medium,
        TextColor3       = theme.Muted,
        AutoButtonColor  = false,
    }, header)
    round(closeBtn, 3)
    outline(closeBtn, theme.Border, 0.3)
    closeBtn.MouseEnter:Connect(function() closeBtn.BackgroundColor3 = theme.Hover  end)
    closeBtn.MouseLeave:Connect(function() closeBtn.BackgroundColor3 = theme.Button end)
    closeBtn.Activated:Connect(function() gui.Enabled = not gui.Enabled end)

    -- Drag handle
    local dragHandle = make("TextButton", {
        Size                   = UDim2.new(1, -48, 1, 0),
        BackgroundTransparency = 1,
        Text                   = "",
        Active                 = true,
        AutoButtonColor        = false,
    }, header)

    local dragging, dragStart, startPos, touchInput = false, nil, nil, nil

    dragHandle.InputBegan:Connect(function(input)
        local k = input.UserInputType
        if k ~= Enum.UserInputType.MouseButton1 and k ~= Enum.UserInputType.Touch then return end
        dragging   = true
        dragStart  = input.Position
        startPos   = panel.AbsolutePosition + panel.AbsoluteSize * 0.5
        touchInput = k == Enum.UserInputType.Touch and input or nil
    end)

    table.insert(self._conns, UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement and input ~= touchInput then return end
        local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize
        if not vp then return end
        local delta = input.Position - dragStart
        local half  = panel.AbsoluteSize * 0.5
        panel.Position = UDim2.fromOffset(
            math.clamp(startPos.X + delta.X, math.min(half.X, vp.X*0.5), math.max(vp.X - half.X, vp.X*0.5)),
            math.clamp(startPos.Y + delta.Y, math.min(half.Y, vp.Y*0.5), math.max(vp.Y - half.Y, vp.Y*0.5))
        )
    end))

    table.insert(self._conns, UserInputService.InputEnded:Connect(function(input)
        if input == touchInput or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging   = false
            touchInput = nil
        end
    end))

    table.insert(self._conns, UserInputService.InputBegan:Connect(function(input, processed)
        if not processed and input.KeyCode == Enum.KeyCode.RightShift then
            gui.Enabled = not gui.Enabled
        end
    end))

    -- Global dropdown dismiss ─────────────────────────────────────────────────
    -- Fires on mouse-DOWN (before the button's Activated on mouse-up).
    -- Sets _justDismissed so choiceBtn.Activated knows this frame already
    -- handled the close and must not re-open.
    table.insert(self._conns, UserInputService.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        if not _openMenu or not _openMenu.Parent then _openMenu = nil; return end
        local pos    = _openMenu.AbsolutePosition
        local sz     = _openMenu.AbsoluteSize
        local mx, my = input.Position.X, input.Position.Y
        if mx < pos.X or mx > pos.X + sz.X or my < pos.Y or my > pos.Y + sz.Y then
            _openMenu.Visible = false
            _openMenu         = nil
            _justDismissed    = true          -- block this frame's Activated
            task.defer(function()
                _justDismissed = false        -- clear after all InputEnded / Activated fire
            end)
        end
    end))

    -- Viewport fit — signal-driven, not RenderStepped
    local lastVp
    local function fit()
        local cam = workspace.CurrentCamera
        local vp  = cam and cam.ViewportSize
        if not vp or vp == lastVp then return end
        local first = lastVp == nil
        lastVp        = vp
        uiScale.Scale = startupScale(vp)
        if first then panel.Position = UDim2.new(0.5, 0, 0.5, 0) end
        local half = panel.AbsoluteSize * 0.5
        local x    = vp.X * panel.Position.X.Scale + panel.Position.X.Offset
        local y    = vp.Y * panel.Position.Y.Scale + panel.Position.Y.Offset
        panel.Position = UDim2.fromOffset(
            math.clamp(x, math.min(half.X+6, vp.X*0.5), math.max(vp.X - half.X - 6, vp.X*0.5)),
            math.clamp(y, math.min(half.Y+6, vp.Y*0.5), math.max(vp.Y - half.Y - 6, vp.Y*0.5))
        )
    end

    local vpConn
    local function reconnectVp()
        if vpConn then pcall(function() vpConn:Disconnect() end) end
        local cam = workspace.CurrentCamera
        if not cam then return end
        vpConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
        table.insert(self._conns, vpConn)
    end

    reconnectVp()
    table.insert(self._conns, workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        reconnectVp()
        fit()
    end))
    fit()

    return self
end

-- ── Internal cursor ───────────────────────────────────────────────────────────

function AxonicUI:_advance(h)
    self._y = self._y + h
    local tail = self._statusObj and (19 + PAD_BOT) or PAD_BOT
    self._panel.Size = UDim2.fromOffset(PANEL_W, HEADER_H + self._y + tail)
    if self._statusObj then
        self._statusObj.Position = UDim2.fromOffset(CONTENT_X, HEADER_H + self._y)
    end
end

-- ── Section ───────────────────────────────────────────────────────────────────

function AxonicUI:Section(text)
    mkLabel(
        self._panel,
        (text or ""):upper(),
        CONTENT_X, HEADER_H + self._y,
        CONTENT_W, 13,
        10, theme.Faint, F.Bold
    )
    self:_advance(20)
    return self
end

-- ── Toggle ────────────────────────────────────────────────────────────────────

function AxonicUI:Toggle(name, default, callback)
    local state = default == true
    local row   = mkRow(self._panel, HEADER_H + self._y, 34)
    mkLabel(row, name or "", 12, 0, 220, 34, 12, theme.Text, F.Medium)

    local switch = make("TextButton", {
        Position         = UDim2.fromOffset(243, 8),
        Size             = UDim2.fromOffset(35, 18),
        BackgroundColor3 = state and theme.Active or theme.Button,
        Text             = "",
        AutoButtonColor  = false,
        BorderSizePixel  = 0,
    }, row)
    round(switch, 9)
    outline(switch, theme.BorderBright)

    local dot = make("Frame", {
        Position         = UDim2.fromOffset(state and 20 or 3, 3),
        Size             = UDim2.fromOffset(12, 12),
        BackgroundColor3 = state and theme.Text or theme.Muted,
        BorderSizePixel  = 0,
    }, switch)
    round(dot, 6)

    local obj = {Value = state}

    local function apply(val)
        state                   = val
        obj.Value               = val
        switch.BackgroundColor3 = val and theme.Active or theme.Button
        dot.BackgroundColor3    = val and theme.Text   or theme.Muted
        dot.Position            = UDim2.fromOffset(val and 20 or 3, 3)
    end

    switch.Activated:Connect(function()
        apply(not state)
        if callback then pcall(callback, state) end
    end)

    function obj:Set(val) apply(val == true) end

    self:_advance(34 + ROW_GAP)
    return obj
end

-- ── Slider ────────────────────────────────────────────────────────────────────

function AxonicUI:Slider(name, minVal, maxVal, default, callback)
    minVal  = tonumber(minVal)  or 0
    maxVal  = tonumber(maxVal)  or 100
    default = tonumber(default) or minVal
    maxVal  = math.max(maxVal, minVal + 1)
    local range = maxVal - minVal
    local value = math.clamp(default, minVal, maxVal)

    local row = mkRow(self._panel, HEADER_H + self._y, 53)
    mkLabel(row, name or "", 12, 2, 220, 21, 12, theme.Text, F.Medium)

    local numLbl = mkLabel(row, tostring(math.floor(value)), 238, 2, 40, 21, 12, theme.Muted, F.Medium)
    numLbl.TextXAlignment = Enum.TextXAlignment.Right

    local track = make("TextButton", {
        Position               = UDim2.fromOffset(12, 27),
        Size                   = UDim2.fromOffset(266, 19),
        BackgroundTransparency = 1,
        Text                   = "",
        AutoButtonColor        = false,
    }, row)

    local bar = make("Frame", {
        Position         = UDim2.new(0, 0, 0.5, -2),
        Size             = UDim2.new(1, 0, 0, 4),
        BackgroundColor3 = theme.Border,
        BorderSizePixel  = 0,
    }, track)
    round(bar, 2)

    local initA = (value - minVal) / range
    local fill  = make("Frame", {
        Size             = UDim2.fromScale(initA, 1),
        BackgroundColor3 = theme.Active,
        BorderSizePixel  = 0,
    }, bar)
    round(fill, 2)

    local thumb = make("Frame", {
        AnchorPoint      = Vector2.new(0.5, 0.5),
        Position         = UDim2.fromScale(initA, 0.5),
        Size             = UDim2.fromOffset(10, 10),
        BackgroundColor3 = theme.Text,
        BorderSizePixel  = 0,
    }, bar)
    round(thumb, 5)

    local obj = {Value = value}

    local function applyAlpha(alpha)
        alpha          = math.clamp(alpha, 0, 1)
        value          = math.floor(minVal + alpha * range + 0.5)
        local a        = (value - minVal) / range
        obj.Value      = value
        numLbl.Text    = tostring(value)
        fill.Size      = UDim2.fromScale(a, 1)
        thumb.Position = UDim2.fromScale(a, 0.5)
    end

    local function slide(x)
        applyAlpha((x - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X))
        if callback then pcall(callback, value) end
    end

    function obj:Set(v)
        applyAlpha((math.clamp(tonumber(v) or minVal, minVal, maxVal) - minVal) / range)
    end

    local sliding = false

    track.InputBegan:Connect(function(input)
        local k = input.UserInputType
        if k == Enum.UserInputType.MouseButton1 or k == Enum.UserInputType.Touch then
            sliding = true
            slide(input.Position.X)
        end
    end)

    table.insert(self._conns, UserInputService.InputChanged:Connect(function(input)
        if not sliding then return end
        local k = input.UserInputType
        if k == Enum.UserInputType.MouseMovement or k == Enum.UserInputType.Touch then
            slide(input.Position.X)
        end
    end))

    table.insert(self._conns, UserInputService.InputEnded:Connect(function(input)
        local k = input.UserInputType
        if k == Enum.UserInputType.MouseButton1 or k == Enum.UserInputType.Touch then
            sliding = false
        end
    end))

    self:_advance(53 + ROW_GAP)
    return obj
end

-- ── Dropdown ──────────────────────────────────────────────────────────────────

function AxonicUI:Dropdown(name, options, default, callback)
    options        = options or {}
    local selected = default or options[1] or ""
    local rowAbsY  = HEADER_H + self._y

    local row = mkRow(self._panel, rowAbsY, 34)
    mkLabel(row, name or "", 12, 0, 150, 34, 12, theme.Text, F.Medium)

    local choiceBtn = mkButton(row, selected, 166, 5, 112, 24)

    local menuH = math.max(1, #options) * 24 + 6
    local menu  = make("Frame", {
        Position         = UDim2.fromOffset(CONTENT_X + 166, rowAbsY + 34 + 2),
        Size             = UDim2.fromOffset(112, menuH),
        BackgroundColor3 = theme.Window,
        BorderSizePixel  = 0,
        Visible          = false,
        ZIndex           = 20,
    }, self._panel)
    round(menu, 4)
    outline(menu, theme.BorderBright)

    local obj = {Value = selected}

    for i, optName in ipairs(options) do
        local item = mkButton(menu, optName, 3, 3 + (i-1)*24, 106, 23)
        item.ZIndex = 21
        item.Activated:Connect(function()
            selected       = optName
            obj.Value      = optName
            choiceBtn.Text = optName
            menu.Visible   = false
            if _openMenu == menu then _openMenu = nil end
            if callback then pcall(callback, optName) end
        end)
    end

    choiceBtn.Activated:Connect(function()
        -- Mouse-down already dismissed this menu this frame — eat the mouse-up.
        if _justDismissed then return end

        -- Close any other open menu before toggling this one.
        if _openMenu and _openMenu ~= menu then
            _openMenu.Visible = false
            _openMenu         = nil
        end

        menu.Visible = not menu.Visible
        _openMenu    = menu.Visible and menu or nil
    end)

    function obj:Set(v)
        selected       = v
        obj.Value      = v
        choiceBtn.Text = v
        menu.Visible   = false
        if _openMenu == menu then _openMenu = nil end
    end

    self:_advance(34 + ROW_GAP)
    return obj
end

-- ── Button ────────────────────────────────────────────────────────────────────

function AxonicUI:Button(name, callback)
    local row = mkRow(self._panel, HEADER_H + self._y, 34)

    local btn = make("TextButton", {
        Position               = UDim2.new(0, 0, 0, 0),
        Size                   = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Text                   = name or "",
        TextSize               = 12,
        [F.prop]               = F.Medium,
        TextColor3             = theme.Text,
        AutoButtonColor        = false,
    }, row)

    btn.MouseEnter:Connect(function() row.BackgroundColor3 = theme.Hover end)
    btn.MouseLeave:Connect(function() row.BackgroundColor3 = theme.Card  end)
    btn.Activated:Connect(function()
        if callback then pcall(callback) end
    end)

    self:_advance(34 + ROW_GAP)
    return {Button = btn}
end

-- ── Label ─────────────────────────────────────────────────────────────────────

function AxonicUI:Label(text, color)
    local lbl = mkLabel(
        self._panel, text or "",
        CONTENT_X, HEADER_H + self._y,
        CONTENT_W, 19,
        11, color or theme.Muted
    )
    lbl.TextTruncate = Enum.TextTruncate.AtEnd

    local obj = {Label = lbl}
    function obj:Set(v) lbl.Text = v or "" end

    self:_advance(19 + ROW_GAP)
    return obj
end

-- ── Status ────────────────────────────────────────────────────────────────────

function AxonicUI:Status()
    local lbl = mkLabel(
        self._panel, "Ready",
        CONTENT_X, HEADER_H + self._y,
        CONTENT_W, 19,
        10, theme.Muted
    )
    lbl.TextTruncate = Enum.TextTruncate.AtEnd
    self._statusObj  = lbl
    self._panel.Size = UDim2.fromOffset(PANEL_W, HEADER_H + self._y + 19 + PAD_BOT)

    local obj = {Label = lbl}
    function obj:Set(text)
        local t = text or "Ready"
        if lbl.Text ~= t then lbl.Text = t end
    end
    return obj
end

-- ── Window API ────────────────────────────────────────────────────────────────

function AxonicUI:SetVisible(val) self._gui.Enabled = val == true end
function AxonicUI:IsVisible()     return self._gui.Enabled         end

function AxonicUI:Destroy()
    for _, c in ipairs(self._conns) do pcall(function() c:Disconnect() end) end
    table.clear(self._conns)
    if _openMenu and not _openMenu.Parent then _openMenu = nil end
    if self._gui and self._gui.Parent then self._gui:Destroy() end
end

return AxonicUI
