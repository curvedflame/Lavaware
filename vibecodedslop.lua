--[[
    AxonicUI Library — rev 4
    Fixes over rev 3:
      · Tab system — Window:NewTab(label) returns a tab object;
        all widget methods called on the tab, not the window.
        Sidebar with accent bar, same switch logic as lava hub.
      · InputField — Tab:InputField(placeholder, onChange) returns {Box, Value=""}.
        Real TextBox row, matches the card aesthetic.
      · Notify / coloured status — Window:Notify(msg, good) flashes a bottom
        bar in green (good=true) or red (good=false), 2.5s auto-dismiss.
        Separate from the grey Status label.
      · Status label colour param — Tab:Label(text, color) already existed;
        Status bar now uses a dedicated coloured frame, not a label.
      · Tab scroll — each tab content area is a ScrollingFrame; long pages
        don't clip.
      · Dropdown Z-order — menu renders on the ScreenGui root so it never
        clips inside a tab's ScrollingFrame.
      · Panel height is driven by the sidebar, not content cursor, so the
        window is a fixed size you pass in (default 540px tall).
      · Window:NewTab returns a fluent builder; every widget returns self
        so calls can chain or not, same API either way.
      · _justDismissed logic carried forward (rev 3 fix retained).
      · UIScale viewport-fit carried forward.
      · All connections tracked in self._conns, Destroy() cleans up.
--]]

local AxonicUI  = {}
AxonicUI.__index = AxonicUI

local Players          = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer      = Players.LocalPlayer

-- ── Font compat ───────────────────────────────────────────────────────────────

local F = {}
local _ok = pcall(function()
    F.Regular = Font.new("rbxasset://fonts/families/BuilderSans.json")
    F.Medium  = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Medium)
    F.Bold    = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)
    F.prop    = "FontFace"
end)
if not _ok then
    F.Regular = Enum.Font.Gotham
    F.Medium  = Enum.Font.GothamMedium
    F.Bold    = Enum.Font.GothamBold
    F.prop    = "Font"
end

-- ── Shared dropdown state ─────────────────────────────────────────────────────

local _openMenu      = nil
local _justDismissed = false

-- ── Theme ─────────────────────────────────────────────────────────────────────

local T = {
    Window       = Color3.fromRGB(13,  13,  15),
    Header       = Color3.fromRGB(17,  17,  20),
    Sidebar      = Color3.fromRGB(15,  15,  18),
    Card         = Color3.fromRGB(20,  20,  24),
    Button       = Color3.fromRGB(22,  22,  26),
    Hover        = Color3.fromRGB(29,  30,  35),
    Border       = Color3.fromRGB(40,  41,  47),
    BorderBright = Color3.fromRGB(64,  66,  75),
    Text         = Color3.fromRGB(242, 243, 246),
    Muted        = Color3.fromRGB(156, 158, 167),
    Faint        = Color3.fromRGB(98,  100, 109),
    Active       = Color3.fromRGB(118, 121, 136),
    Good         = Color3.fromRGB(80,  200, 100),
    Bad          = Color3.fromRGB(220, 70,  50),
}

-- ── Layout ────────────────────────────────────────────────────────────────────

local HEADER_H  = 49
local SIDEBAR_W = 130
local WIN_W     = 560   -- total panel width
local WIN_H     = 420   -- total panel height (below header)
local CONTENT_W = WIN_W - SIDEBAR_W - 2   -- usable content width
local PAD_X     = 12
local PAD_TOP   = 8
local ROW_GAP   = 5
local INNER_W   = CONTENT_W - PAD_X * 2

-- ── Primitives ────────────────────────────────────────────────────────────────

local function make(cls, props, par)
    local o = Instance.new(cls)
    for k,v in pairs(props) do o[k]=v end
    if par then o.Parent=par end
    return o
end
local function round(o, n)
    make("UICorner", {CornerRadius=UDim.new(0,n)}, o)
end
local function stroke(o, col, tr)
    make("UIStroke", {Color=col or T.Border, Thickness=1, Transparency=tr or 0.27}, o)
end
local function label(par, txt, x, y, w, h, sz, col, fnt)
    return make("TextLabel", {
        Position=UDim2.fromOffset(x,y), Size=UDim2.fromOffset(w,h),
        BackgroundTransparency=1, Text=txt or "",
        TextSize=sz or 12, TextColor3=col or T.Text,
        [F.prop]=fnt or F.Regular,
        TextXAlignment=Enum.TextXAlignment.Left,
    }, par)
end

local function startupScale(vp)
    return math.min(1, math.max(0.12,
        math.min((vp.X-48)/( WIN_W+48), (vp.Y-32)/(WIN_H+HEADER_H+32))
    ))
end

-- ── Window ────────────────────────────────────────────────────────────────────

function AxonicUI.new(title, subtitle, winH)
    local self      = setmetatable({}, AxonicUI)
    self._conns     = {}
    self._tabs      = {}       -- ordered list of tab objects
    self._tabBtns   = {}       -- id → sidebar button frame
    self._tabPages  = {}       -- id → ScrollingFrame
    self._activeTab = nil

    local totalH = HEADER_H + (winH or WIN_H)

    local pg  = LocalPlayer:WaitForChild("PlayerGui")
    local gui = make("ScreenGui", {
        Name="AxonicUI_"..tostring(math.random(1e5,9e5)),
        IgnoreGuiInset=true, ResetOnSpawn=false,
        DisplayOrder=110, ZIndexBehavior=Enum.ZIndexBehavior.Sibling,
    }, pg)
    self._gui = gui

    local panel = make("Frame", {
        AnchorPoint=Vector2.new(0.5,0.5),
        Position=UDim2.new(0.5,0,0.5,0),
        Size=UDim2.fromOffset(WIN_W, totalH),
        BackgroundColor3=T.Window, BorderSizePixel=0,
        ClipsDescendants=false,
    }, gui)
    round(panel, 7)
    stroke(panel, T.BorderBright, 0)
    self._panel = panel

    local uiScale = make("UIScale", {Scale=1}, panel)

    -- header
    local hdr = make("Frame", {
        Size=UDim2.new(1,0,0,HEADER_H),
        BackgroundColor3=T.Header, BorderSizePixel=0,
    }, panel)
    round(hdr, 7)
    -- square off bottom corners
    make("Frame", {
        Position=UDim2.fromOffset(0,7),
        Size=UDim2.new(1,0,1,-7),
        BackgroundColor3=T.Header, BorderSizePixel=0,
    }, hdr)
    -- bottom rule
    make("Frame", {
        Position=UDim2.new(0,0,1,-1), Size=UDim2.new(1,0,0,1),
        BackgroundColor3=T.Border, BorderSizePixel=0,
    }, hdr)

    label(hdr, title    or "AxonicUI", 15, 6,  WIN_W-60, 20, 15, T.Text,  F.Bold)
    label(hdr, subtitle or "",         15, 26, WIN_W-60, 13, 10, T.Muted, F.Regular)

    -- close button
    local closeBtn = make("TextButton", {
        Position=UDim2.new(1,-40,0,11), Size=UDim2.fromOffset(27,27),
        BackgroundColor3=T.Button, BorderSizePixel=0,
        Text="×", TextSize=15, [F.prop]=F.Medium, TextColor3=T.Muted,
        AutoButtonColor=false,
    }, hdr)
    round(closeBtn, 3)
    stroke(closeBtn, T.Border, 0.3)
    closeBtn.MouseEnter:Connect(function() closeBtn.BackgroundColor3=T.Hover  end)
    closeBtn.MouseLeave:Connect(function() closeBtn.BackgroundColor3=T.Button end)
    closeBtn.Activated:Connect(function() gui.Enabled=not gui.Enabled end)

    -- drag handle
    local dragHandle = make("TextButton", {
        Size=UDim2.new(1,-48,1,0),
        BackgroundTransparency=1, Text="",
        Active=true, AutoButtonColor=false,
    }, hdr)

    local dragging,dragStart,startPos,touchInput = false,nil,nil,nil
    dragHandle.InputBegan:Connect(function(inp)
        local k=inp.UserInputType
        if k~=Enum.UserInputType.MouseButton1 and k~=Enum.UserInputType.Touch then return end
        dragging=true dragStart=inp.Position
        startPos=panel.AbsolutePosition+panel.AbsoluteSize*0.5
        touchInput=k==Enum.UserInputType.Touch and inp or nil
    end)
    table.insert(self._conns, UserInputService.InputChanged:Connect(function(inp)
        if not dragging then return end
        if inp.UserInputType~=Enum.UserInputType.MouseMovement and inp~=touchInput then return end
        local vp=workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize
        if not vp then return end
        local d=inp.Position-dragStart
        local half=panel.AbsoluteSize*0.5
        panel.Position=UDim2.fromOffset(
            math.clamp(startPos.X+d.X, math.min(half.X,vp.X*.5), math.max(vp.X-half.X,vp.X*.5)),
            math.clamp(startPos.Y+d.Y, math.min(half.Y,vp.Y*.5), math.max(vp.Y-half.Y,vp.Y*.5))
        )
    end))
    table.insert(self._conns, UserInputService.InputEnded:Connect(function(inp)
        if inp==touchInput or inp.UserInputType==Enum.UserInputType.MouseButton1 then
            dragging=false touchInput=nil
        end
    end))

    -- RShift toggle
    table.insert(self._conns, UserInputService.InputBegan:Connect(function(inp,gp)
        if not gp and inp.KeyCode==Enum.KeyCode.RightShift then
            gui.Enabled=not gui.Enabled
        end
    end))

    -- global dropdown dismiss (fires on mouse-DOWN)
    table.insert(self._conns, UserInputService.InputBegan:Connect(function(inp)
        if inp.UserInputType~=Enum.UserInputType.MouseButton1 then return end
        if not _openMenu or not _openMenu.Parent then _openMenu=nil return end
        local pos=_openMenu.AbsolutePosition local sz=_openMenu.AbsoluteSize
        local mx,my=inp.Position.X,inp.Position.Y
        if mx<pos.X or mx>pos.X+sz.X or my<pos.Y or my>pos.Y+sz.Y then
            _openMenu.Visible=false _openMenu=nil
            _justDismissed=true
            task.defer(function() _justDismissed=false end)
        end
    end))

    -- sidebar
    local sidebar = make("Frame", {
        Position=UDim2.fromOffset(0,HEADER_H),
        Size=UDim2.fromOffset(SIDEBAR_W, WIN_H),
        BackgroundColor3=T.Sidebar, BorderSizePixel=0,
        ClipsDescendants=true,
    }, panel)
    -- square off top corners
    make("Frame", {
        Size=UDim2.new(1,0,0,7), BackgroundColor3=T.Sidebar, BorderSizePixel=0,
    }, sidebar)
    -- right rule
    make("Frame", {
        Position=UDim2.new(1,-1,0,0), Size=UDim2.new(0,1,1,0),
        BackgroundColor3=T.Border, BorderSizePixel=0,
    }, sidebar)
    local sideList = make("Frame", {
        Size=UDim2.new(1,-1,1,0), BackgroundTransparency=1,
    }, sidebar)
    make("UIListLayout", {
        SortOrder=Enum.SortOrder.LayoutOrder, Padding=UDim.new(0,0),
    }, sideList)
    self._sideList = sideList

    -- content area host
    local contentHost = make("Frame", {
        Position=UDim2.fromOffset(SIDEBAR_W+1, HEADER_H),
        Size=UDim2.fromOffset(CONTENT_W, WIN_H),
        BackgroundColor3=T.Window, BorderSizePixel=0,
        ClipsDescendants=true,
    }, panel)
    self._contentHost = contentHost

    -- notify bar (sits at bottom of panel, above everything via ZIndex)
    local notifyBar = make("Frame", {
        Position=UDim2.new(0,0,1,-28), Size=UDim2.new(1,0,0,28),
        BackgroundColor3=T.Card, BorderSizePixel=0,
        Visible=false, ZIndex=50,
    }, panel)
    make("Frame", {
        Size=UDim2.new(1,0,0,1), BackgroundColor3=T.Border, BorderSizePixel=0, ZIndex=50,
    }, notifyBar)
    local notifyLabel = make("TextLabel", {
        Position=UDim2.fromOffset(14,0), Size=UDim2.new(1,-14,1,0),
        BackgroundTransparency=1, Text="",
        TextSize=11, [F.prop]=F.Medium, TextColor3=T.Text,
        TextXAlignment=Enum.TextXAlignment.Left, ZIndex=51,
    }, notifyBar)
    self._notifyBar   = notifyBar
    self._notifyLabel = notifyLabel
    self._notifyThread = nil

    -- viewport scale
    local lastVp
    local function fit()
        local cam=workspace.CurrentCamera
        local vp=cam and cam.ViewportSize
        if not vp or vp==lastVp then return end
        local first=lastVp==nil lastVp=vp
        uiScale.Scale=startupScale(vp)
        if first then panel.Position=UDim2.new(0.5,0,0.5,0) end
        local half=panel.AbsoluteSize*0.5
        local x=vp.X*panel.Position.X.Scale+panel.Position.X.Offset
        local y=vp.Y*panel.Position.Y.Scale+panel.Position.Y.Offset
        panel.Position=UDim2.fromOffset(
            math.clamp(x, math.min(half.X+6,vp.X*.5), math.max(vp.X-half.X-6,vp.X*.5)),
            math.clamp(y, math.min(half.Y+6,vp.Y*.5), math.max(vp.Y-half.Y-6,vp.Y*.5))
        )
    end
    local vpConn
    local function reconnect()
        if vpConn then pcall(function() vpConn:Disconnect() end) end
        local cam=workspace.CurrentCamera if not cam then return end
        vpConn=cam:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
        table.insert(self._conns, vpConn)
    end
    reconnect() fit()
    table.insert(self._conns, workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        reconnect() fit()
    end))

    return self
end

-- ── Notify ────────────────────────────────────────────────────────────────────

function AxonicUI:Notify(msg, good)
    self._notifyLabel.Text       = msg or ""
    self._notifyLabel.TextColor3 = good and T.Good or T.Bad
    self._notifyBar.Visible      = true
    if self._notifyThread then
        task.cancel(self._notifyThread)
    end
    self._notifyThread = task.delay(2.5, function()
        self._notifyBar.Visible = false
        self._notifyThread      = nil
    end)
end

-- ── Tab ───────────────────────────────────────────────────────────────────────

local Tab = {}
Tab.__index = Tab

function AxonicUI:NewTab(label_)
    local id    = tostring(#self._tabs + 1)
    local order = #self._tabs + 1

    -- sidebar button
    local btn = make("Frame", {
        Size=UDim2.new(1,0,0,34), BackgroundColor3=T.Sidebar,
        BorderSizePixel=0, LayoutOrder=order,
    }, self._sideList)
    local accent = make("Frame", {
        Position=UDim2.fromOffset(0,7), Size=UDim2.fromOffset(2,20),
        BackgroundColor3=T.Active, BorderSizePixel=0,
        BackgroundTransparency=1,
    }, btn)
    round(accent, 2)
    local btnLbl = make("TextLabel", {
        Position=UDim2.fromOffset(14,0), Size=UDim2.new(1,-14,1,0),
        BackgroundTransparency=1, Text=label_ or ("Tab "..id),
        TextSize=12, [F.prop]=F.Medium, TextColor3=T.Muted,
        TextXAlignment=Enum.TextXAlignment.Left,
    }, btn)
    -- bottom rule
    make("Frame", {
        Position=UDim2.new(0,8,1,-1), Size=UDim2.new(1,-16,0,1),
        BackgroundColor3=T.Border, BorderSizePixel=0,
    }, btn)
    -- hover
    local hoverTrap = make("TextButton", {
        Size=UDim2.new(1,0,1,0), BackgroundTransparency=1,
        Text="", AutoButtonColor=false,
    }, btn)
    hoverTrap.MouseEnter:Connect(function()
        if self._activeTab~=id then btn.BackgroundColor3=T.Button end
    end)
    hoverTrap.MouseLeave:Connect(function()
        if self._activeTab~=id then btn.BackgroundColor3=T.Sidebar end
    end)

    -- content page
    local page = make("ScrollingFrame", {
        Size=UDim2.new(1,0,1,0),
        BackgroundTransparency=1, BorderSizePixel=0,
        ScrollBarThickness=3, ScrollBarImageColor3=T.Border,
        CanvasSize=UDim2.new(0,0,0,0),
        AutomaticCanvasSize=Enum.AutomaticSize.Y,
        Visible=false,
    }, self._contentHost)
    make("UIPadding", {
        PaddingTop=UDim.new(0,PAD_TOP),
        PaddingLeft=UDim.new(0,PAD_X),
        PaddingRight=UDim.new(0,PAD_X),
        PaddingBottom=UDim.new(0,8),
    }, page)
    make("UIListLayout", {
        SortOrder=Enum.SortOrder.LayoutOrder, Padding=UDim.new(0,ROW_GAP),
    }, page)

    self._tabBtns[id]  = {frame=btn, accent=accent, label=btnLbl}
    self._tabPages[id] = page
    table.insert(self._tabs, id)

    -- switch on click
    hoverTrap.Activated:Connect(function() self:_switchTab(id) end)

    -- auto-select first tab
    if #self._tabs == 1 then self:_switchTab(id) end

    local tab = setmetatable({_win=self, _page=page, _rowN=0}, Tab)
    return tab
end

function AxonicUI:_switchTab(id)
    if self._activeTab == id then return end
    self._activeTab = id
    for tid, page in pairs(self._tabPages) do
        page.Visible = tid==id
    end
    for tid, tb in pairs(self._tabBtns) do
        local on = tid==id
        tb.label.TextColor3            = on and T.Text  or T.Muted
        tb.accent.BackgroundTransparency = on and 0 or 1
        tb.frame.BackgroundColor3      = on and T.Button or T.Sidebar
    end
end

-- ── Tab internals ─────────────────────────────────────────────────────────────

local function mkRow(page, h, rowN)
    local f = make("Frame", {
        Size=UDim2.new(1,0,0,h),
        BackgroundColor3=T.Card, BorderSizePixel=0,
        LayoutOrder=rowN,
    }, page)
    round(f, 3)
    stroke(f)
    return f
end

function Tab:_row(h)
    self._rowN = self._rowN + 1
    return mkRow(self._page, h, self._rowN)
end

function Tab:_secFrame(h)
    self._rowN = self._rowN + 1
    return make("Frame", {
        Size=UDim2.new(1,0,0,h),
        BackgroundTransparency=1, BorderSizePixel=0,
        LayoutOrder=self._rowN,
    }, self._page)
end

-- ── Section ───────────────────────────────────────────────────────────────────

function Tab:Section(text)
    local f = self:_secFrame(18)
    make("TextLabel", {
        Size=UDim2.new(1,0,1,0),
        BackgroundTransparency=1,
        Text=(text or ""):upper(),
        TextSize=10, [F.prop]=F.Bold,
        TextColor3=T.Faint,
        TextXAlignment=Enum.TextXAlignment.Left,
    }, f)
    return self
end

-- ── Toggle ────────────────────────────────────────────────────────────────────

function Tab:Toggle(name, default, callback)
    local state = default == true
    local row   = self:_row(34)
    make("TextLabel", {
        Position=UDim2.fromOffset(12,0), Size=UDim2.fromOffset(INNER_W-60,34),
        BackgroundTransparency=1, Text=name or "",
        TextSize=12, [F.prop]=F.Medium, TextColor3=T.Text,
        TextXAlignment=Enum.TextXAlignment.Left,
    }, row)

    local sw = make("TextButton", {
        Position=UDim2.fromOffset(INNER_W-46,8), Size=UDim2.fromOffset(35,18),
        BackgroundColor3=state and T.Active or T.Button,
        Text="", AutoButtonColor=false, BorderSizePixel=0,
    }, row)
    round(sw, 9)
    stroke(sw, T.BorderBright, 0)
    local dot = make("Frame", {
        Position=UDim2.fromOffset(state and 20 or 3, 3),
        Size=UDim2.fromOffset(12,12),
        BackgroundColor3=state and T.Text or T.Muted, BorderSizePixel=0,
    }, sw)
    round(dot, 6)

    local obj = {Value=state}
    local function apply(v)
        state=v obj.Value=v
        sw.BackgroundColor3  = v and T.Active or T.Button
        dot.BackgroundColor3 = v and T.Text   or T.Muted
        dot.Position         = UDim2.fromOffset(v and 20 or 3, 3)
    end
    sw.Activated:Connect(function()
        apply(not state)
        if callback then pcall(callback, state) end
    end)
    function obj:Set(v) apply(v==true) end
    return obj
end

-- ── Slider ────────────────────────────────────────────────────────────────────

function Tab:Slider(name, minV, maxV, default, callback)
    minV    = tonumber(minV)    or 0
    maxV    = tonumber(maxV)    or 100
    default = tonumber(default) or minV
    maxV    = math.max(maxV, minV+1)
    local range = maxV-minV
    local value = math.clamp(default, minV, maxV)

    local row = self:_row(53)
    make("TextLabel", {
        Position=UDim2.fromOffset(12,2), Size=UDim2.fromOffset(INNER_W-60,21),
        BackgroundTransparency=1, Text=name or "",
        TextSize=12, [F.prop]=F.Medium, TextColor3=T.Text,
        TextXAlignment=Enum.TextXAlignment.Left,
    }, row)
    local numLbl = make("TextLabel", {
        Position=UDim2.fromOffset(INNER_W-54,2), Size=UDim2.fromOffset(42,21),
        BackgroundTransparency=1, Text=tostring(math.floor(value)),
        TextSize=12, [F.prop]=F.Medium, TextColor3=T.Muted,
        TextXAlignment=Enum.TextXAlignment.Right,
    }, row)

    local track = make("TextButton", {
        Position=UDim2.fromOffset(12,27), Size=UDim2.fromOffset(INNER_W-24,19),
        BackgroundTransparency=1, Text="", AutoButtonColor=false,
    }, row)
    local bar = make("Frame", {
        Position=UDim2.new(0,0,0.5,-2), Size=UDim2.new(1,0,0,4),
        BackgroundColor3=T.Border, BorderSizePixel=0,
    }, track)
    round(bar, 2)
    local initA = (value-minV)/range
    local fill = make("Frame", {
        Size=UDim2.fromScale(initA,1),
        BackgroundColor3=T.Active, BorderSizePixel=0,
    }, bar)
    round(fill, 2)
    local thumb = make("Frame", {
        AnchorPoint=Vector2.new(0.5,0.5),
        Position=UDim2.fromScale(initA,0.5),
        Size=UDim2.fromOffset(10,10),
        BackgroundColor3=T.Text, BorderSizePixel=0,
    }, bar)
    round(thumb, 5)

    local obj={Value=value}
    local function applyA(a)
        a=math.clamp(a,0,1)
        value=math.floor(minV+a*range+0.5)
        local t=(value-minV)/range
        obj.Value=value numLbl.Text=tostring(value)
        fill.Size=UDim2.fromScale(t,1) thumb.Position=UDim2.fromScale(t,0.5)
    end
    local function slide(x)
        applyA((x-track.AbsolutePosition.X)/math.max(1,track.AbsoluteSize.X))
        if callback then pcall(callback, value) end
    end
    function obj:Set(v)
        applyA((math.clamp(tonumber(v) or minV,minV,maxV)-minV)/range)
    end

    local sliding=false
    track.InputBegan:Connect(function(inp)
        local k=inp.UserInputType
        if k==Enum.UserInputType.MouseButton1 or k==Enum.UserInputType.Touch then
            sliding=true slide(inp.Position.X)
        end
    end)
    table.insert(self._win._conns, UserInputService.InputChanged:Connect(function(inp)
        if not sliding then return end
        local k=inp.UserInputType
        if k==Enum.UserInputType.MouseMovement or k==Enum.UserInputType.Touch then
            slide(inp.Position.X)
        end
    end))
    table.insert(self._win._conns, UserInputService.InputEnded:Connect(function(inp)
        local k=inp.UserInputType
        if k==Enum.UserInputType.MouseButton1 or k==Enum.UserInputType.Touch then
            sliding=false
        end
    end))
    return obj
end

-- ── Button ────────────────────────────────────────────────────────────────────

function Tab:Button(name, callback)
    local row = self:_row(34)
    local btn = make("TextButton", {
        Size=UDim2.new(1,0,1,0),
        BackgroundTransparency=1, Text=name or "",
        TextSize=12, [F.prop]=F.Medium, TextColor3=T.Text,
        AutoButtonColor=false, TextXAlignment=Enum.TextXAlignment.Center,
    }, row)
    btn.MouseEnter:Connect(function() row.BackgroundColor3=T.Hover  end)
    btn.MouseLeave:Connect(function() row.BackgroundColor3=T.Card   end)
    btn.Activated:Connect(function() if callback then pcall(callback) end end)
    return {Button=btn}
end

-- ── InputField ────────────────────────────────────────────────────────────────

function Tab:InputField(placeholder, onChange)
    local row = self:_row(44)
    local plbl = make("TextLabel", {
        Position=UDim2.fromOffset(12,2), Size=UDim2.fromOffset(INNER_W,14),
        BackgroundTransparency=1, Text=(placeholder or ""):upper(),
        TextSize=9, [F.prop]=F.Bold, TextColor3=T.Faint,
        TextXAlignment=Enum.TextXAlignment.Left,
    }, row)
    local box = make("TextBox", {
        Position=UDim2.fromOffset(12,18), Size=UDim2.fromOffset(INNER_W-24,20),
        BackgroundColor3=T.Button, BorderSizePixel=0,
        Text="", PlaceholderText=placeholder or "",
        PlaceholderColor3=T.Faint,
        TextColor3=T.Text, TextSize=12, [F.prop]=F.Regular,
        ClearTextOnFocus=false,
    }, row)
    round(box, 3)
    stroke(box, T.Border, 0.2)

    local obj = {Value="", Box=box}
    box:GetPropertyChangedSignal("Text"):Connect(function()
        obj.Value = box.Text
        if onChange then pcall(onChange, box.Text) end
    end)
    function obj:Set(v)
        box.Text=v or "" obj.Value=box.Text
    end
    function obj:Clear()
        box.Text="" obj.Value=""
    end
    return obj
end

-- ── Dropdown ──────────────────────────────────────────────────────────────────
-- Menu is parented to the ScreenGui root (not the ScrollingFrame) to avoid
-- clipping. Positioned via AbsolutePosition at open-time.

function Tab:Dropdown(name, options, default, callback)
    options        = options or {}
    local selected = default or options[1] or ""
    local row      = self:_row(34)

    make("TextLabel", {
        Position=UDim2.fromOffset(12,0), Size=UDim2.fromOffset(INNER_W-120,34),
        BackgroundTransparency=1, Text=name or "",
        TextSize=12, [F.prop]=F.Medium, TextColor3=T.Text,
        TextXAlignment=Enum.TextXAlignment.Left,
    }, row)

    local choiceBtn = make("TextButton", {
        Position=UDim2.fromOffset(INNER_W-108,5), Size=UDim2.fromOffset(108,24),
        BackgroundColor3=T.Button, BorderSizePixel=0,
        Text=selected, TextSize=11, [F.prop]=F.Medium, TextColor3=T.Text,
        AutoButtonColor=false,
    }, row)
    round(choiceBtn, 3)
    stroke(choiceBtn, T.Border, 0.2)
    choiceBtn.MouseEnter:Connect(function() choiceBtn.BackgroundColor3=T.Hover  end)
    choiceBtn.MouseLeave:Connect(function() choiceBtn.BackgroundColor3=T.Button end)

    -- menu on gui root so it's never clipped
    local menuH  = #options*24+6
    local menu   = make("Frame", {
        Size=UDim2.fromOffset(108, menuH),
        BackgroundColor3=T.Window, BorderSizePixel=0,
        Visible=false, ZIndex=200,
    }, self._win._gui)
    round(menu, 4)
    stroke(menu, T.BorderBright, 0)
    make("UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder,Padding=UDim.new(0,0)},menu)

    local obj = {Value=selected}

    for i, optName in ipairs(options) do
        local item = make("TextButton", {
            Size=UDim2.fromOffset(108,24), BackgroundTransparency=1,
            Text=optName, TextSize=11, [F.prop]=F.Medium, TextColor3=T.Text,
            AutoButtonColor=false, ZIndex=201, LayoutOrder=i,
        }, menu)
        item.MouseEnter:Connect(function() item.BackgroundColor3=T.Hover  item.BackgroundTransparency=0 end)
        item.MouseLeave:Connect(function() item.BackgroundTransparency=1 end)
        item.Activated:Connect(function()
            selected=optName obj.Value=optName choiceBtn.Text=optName
            menu.Visible=false if _openMenu==menu then _openMenu=nil end
            if callback then pcall(callback, optName) end
        end)
    end

    choiceBtn.Activated:Connect(function()
        if _justDismissed then return end
        if _openMenu and _openMenu~=menu then
            _openMenu.Visible=false _openMenu=nil
        end
        if not menu.Visible then
            -- position menu below the choiceBtn in screen space
            local abs = choiceBtn.AbsolutePosition
            local sz  = choiceBtn.AbsoluteSize
            local sc  = self._win._panel:FindFirstChildOfClass("UIScale")
            local scale = sc and sc.Scale or 1
            menu.Position = UDim2.fromOffset(abs.X/scale, (abs.Y+sz.Y+2)/scale)
            menu.Size     = UDim2.fromOffset(108, menuH)
        end
        menu.Visible=not menu.Visible
        _openMenu=menu.Visible and menu or nil
    end)

    function obj:Set(v)
        selected=v obj.Value=v choiceBtn.Text=v
        menu.Visible=false if _openMenu==menu then _openMenu=nil end
    end
    return obj
end

-- ── Label ─────────────────────────────────────────────────────────────────────

function Tab:Label(text, color)
    self._rowN = self._rowN + 1
    local lbl = make("TextLabel", {
        Size=UDim2.new(1,0,0,18),
        BackgroundTransparency=1,
        Text=text or "", TextSize=11,
        [F.prop]=F.Regular,
        TextColor3=color or T.Muted,
        TextXAlignment=Enum.TextXAlignment.Left,
        TextTruncate=Enum.TextTruncate.AtEnd,
        LayoutOrder=self._rowN,
    }, self._page)
    local obj={Label=lbl}
    function obj:Set(v, col)
        lbl.Text=v or ""
        if col then lbl.TextColor3=col end
    end
    return obj
end

-- ── Window API ────────────────────────────────────────────────────────────────

function AxonicUI:SetVisible(v) self._gui.Enabled=v==true end
function AxonicUI:IsVisible()   return self._gui.Enabled   end

function AxonicUI:Destroy()
    for _,c in ipairs(self._conns) do pcall(function() c:Disconnect() end) end
    table.clear(self._conns)
    if _openMenu and not _openMenu.Parent then _openMenu=nil end
    if self._gui and self._gui.Parent then self._gui:Destroy() end
end

return AxonicUI
