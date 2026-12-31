-- Mali Lite 1.5: the Mali Style look in Soulstone colors, for small addons.

local addonName, ns = ...
local lite = {}
ns.lite = lite
lite.VERSION = "1.5"

local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\media\\"
local FONT = MEDIA .. "Inter-Regular.ttf"
local GAME_FONT_LOCALES = { koKR = true, zhCN = true, zhTW = true }
local useGameFont = GetLocale and GAME_FONT_LOCALES[GetLocale()] or false

local function hex(value)
    return { tonumber(value:sub(2, 3), 16) / 255, tonumber(value:sub(4, 5), 16) / 255,
        tonumber(value:sub(6, 7), 16) / 255 }
end

lite.ICON = MEDIA .. "icon"
lite.colors = {
    background = hex("#0d0812"),
    raised = hex("#1d1028"),
    sunken = hex("#08050b"),
    border = hex("#4a2a5e"),
    accent = hex("#b06cff"),
    accentFill = hex("#2a1340"),
    hover = hex("#6cff9a"),
    selected = hex("#3a1650"),
    title = hex("#d6b0ff"),
    text = { 0.9, 0.88, 0.84 },
    muted = hex("#8c879a"),
}
local colors = lite.colors

-- One physical pixel in a frame's coordinates, so 1px lines stay crisp at any UI scale.
function lite.Pixel(frame)
    local height
    if GetPhysicalScreenSize then
        local _
        _, height = GetPhysicalScreenSize()
    end
    local scale = frame:GetEffectiveScale()
    if not height or height <= 0 or not scale or scale <= 0 then
        return 1
    end
    return 768 / height / scale
end

local flats, lines = {}, {}

local function SnapEdges(frame)
    local edges, size = frame.mliteEdges, lite.Pixel(frame)
    edges.top:SetHeight(size)
    edges.bottom:SetHeight(size)
    edges.left:SetWidth(size)
    edges.right:SetWidth(size)
end

-- A flat fill with a 1px border, drawn with textures (no BackdropTemplate needed).
local function Flat(frame)
    frame.mliteFill = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    frame.mliteFill:SetAllPoints()
    local edges = {}
    for _, side in ipairs({ "top", "bottom", "left", "right" }) do
        edges[side] = frame:CreateTexture(nil, "BORDER", nil, 7)
    end
    edges.top:SetPoint("TOPLEFT")
    edges.top:SetPoint("TOPRIGHT")
    edges.bottom:SetPoint("BOTTOMLEFT")
    edges.bottom:SetPoint("BOTTOMRIGHT")
    edges.left:SetPoint("TOPLEFT")
    edges.left:SetPoint("BOTTOMLEFT")
    edges.right:SetPoint("TOPRIGHT")
    edges.right:SetPoint("BOTTOMRIGHT")
    frame.mliteEdges = edges
    frame:HookScript("OnShow", SnapEdges)
    flats[frame] = true
    SnapEdges(frame)
end

local function Paint(frame, fill, edge)
    frame.mliteFill:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 1)
    for _, texture in pairs(frame.mliteEdges) do
        texture:SetColorTexture(edge[1], edge[2], edge[3], edge[4] or 1)
    end
end

-- A horizontal 1px line across a frame at a y offset.
local function Line(parent, y, left, right)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", left or 0, y)
    line:SetPoint("TOPRIGHT", right or 0, y)
    line:SetColorTexture(colors.border[1], colors.border[2], colors.border[3], 1)
    line.mliteParent = parent
    lines[line] = true
    line:SetHeight(lite.Pixel(parent))
    return line
end

lite.Divider = Line

function lite.Font(fontString, size)
    if not useGameFont then
        local file, height, flags = fontString:GetFont()
        fontString:SetFont(FONT, size, "")
        if not fontString:GetFont() then
            fontString:SetFont(file, height, flags or "")
        end
    end
    return fontString
end

function lite.Text(parent, size, color)
    local text = lite.Font(parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight"), size)
    color = color or colors.text
    text:SetTextColor(color[1], color[2], color[3])
    return text
end

function lite.Panel(frame)
    Flat(frame)
    local background = colors.background
    Paint(frame, { background[1], background[2], background[3], 0.97 }, colors.border)
    return frame
end

-- Title bar, 28 tall: an 18 px icon (the addon's own unless another is given), a lavender
-- title (14 unless another size is given), a close button and a divider below. Returns the
-- title, the close button and the icon.
function lite.Header(panel, title, texture, size)
    local icon = panel:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", 9, -5)
    icon:SetTexture(texture or lite.ICON)
    local text = lite.Text(panel, size or 14, colors.title)
    text:SetPoint("LEFT", icon, "RIGHT", 7, 0)
    text:SetText(title)
    local close = lite.IconButton(panel, "close", 22, 11, false)
    close:SetPoint("TOPRIGHT", -4, -3)
    close:SetScript("OnClick", function() panel:Hide() end)
    Line(panel, -28)
    return text, close, icon
end

local function TabState(tab)
    local color = tab.mliteHover and colors.hover or (tab.mliteActive and colors.text or colors.muted)
    tab.label:SetTextColor(color[1], color[2], color[3])
    tab.bar:SetShown(tab.mliteActive)
end

-- The title bar with the tabs on the same row, after the title. The active tab's bar sits
-- on the divider. onSelect(index) runs when a tab is chosen. tabs.right is where the last
-- tab ends, measured from the real text, so the window can be sized to fit the close button.
function lite.TabHeader(panel, labels, onSelect, title)
    local text = lite.Header(panel, title)
    local tabs = { buttons = {} }
    local x = 34 + math.ceil(text:GetStringWidth()) + 15
    for index, label in ipairs(labels) do
        local tab = CreateFrame("Button", nil, panel)
        tab.label = lite.Text(tab, 12)
        tab.label:SetPoint("CENTER", 0, 0)
        tab.label:SetText(label)
        local width = math.ceil(tab.label:GetStringWidth())
        tab:SetSize(width, 28)
        tab:SetPoint("TOPLEFT", x, 0)
        x = x + width + 12
        tab.bar = tab:CreateTexture(nil, "OVERLAY")
        tab.bar:SetHeight(2)
        tab.bar:SetPoint("BOTTOMLEFT", 0, 0)
        tab.bar:SetPoint("BOTTOMRIGHT", 0, 0)
        tab.bar:SetColorTexture(colors.accent[1], colors.accent[2], colors.accent[3], 1)
        tab:SetScript("OnClick", function() tabs:Select(index) end)
        tab:SetScript("OnEnter", function(self) self.mliteHover = true TabState(self) end)
        tab:SetScript("OnLeave", function(self) self.mliteHover = false TabState(self) end)
        tabs.buttons[index] = tab
    end
    tabs.right = x - 12
    function tabs:Select(index)
        self.current = index
        for i, tab in ipairs(self.buttons) do
            tab.mliteActive = i == index
            TabState(tab)
        end
        onSelect(index)
    end
    return tabs
end

-- Section title in small capitals with a line running to the right edge.
function lite.Section(parent, label, y)
    local text = lite.Text(parent, 11, colors.title)
    text:SetPoint("TOPLEFT", 14, y)
    text:SetText(label:upper())
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetPoint("LEFT", text, "RIGHT", 8, 0)
    line:SetPoint("RIGHT", parent, "RIGHT", -14, 0)
    line:SetColorTexture(colors.border[1], colors.border[2], colors.border[3], 1)
    line.mliteParent = parent
    lines[line] = true
    line:SetHeight(lite.Pixel(parent))
    return text
end

local function ButtonState(button)
    local enabled = button:IsEnabled()
    local hover = enabled and button.mliteHover
    local fill = button.mlitePrimary and colors.accentFill or colors.raised
    local edge = hover and colors.hover or (button.mlitePrimary and colors.accent or colors.border)
    local lift = button.mliteDown and 1.35 or 1
    Paint(button, { fill[1] * lift, fill[2] * lift, fill[3] * lift, 1 }, edge)
    local text = hover and colors.hover or (button.mlitePrimary and { 1, 1, 1 } or colors.text)
    if button.mliteLabel then
        button.mliteLabel:SetTextColor(text[1], text[2], text[3])
    end
    if button.mliteIcon then
        local tint = hover and colors.hover or (button.mliteIconTint or text)
        button.mliteIcon:SetVertexColor(tint[1], tint[2], tint[3])
    end
    button:SetAlpha(enabled and 1 or 0.5)
end

local function ButtonScripts(button)
    button:SetScript("OnEnter", function(self) self.mliteHover = true ButtonState(self) end)
    button:SetScript("OnLeave", function(self) self.mliteHover = false ButtonState(self) end)
    button:SetScript("OnMouseDown", function(self) self.mliteDown = true ButtonState(self) end)
    button:SetScript("OnMouseUp", function(self) self.mliteDown = false ButtonState(self) end)
    local setEnabled = button.SetEnabled
    function button:SetEnabled(enabled)
        setEnabled(self, enabled)
        ButtonState(self)
    end
end

-- A flat text button. Primary buttons get the violet edge; an optional icon sits left of the text.
function lite.Button(parent, label, width, x, y, callback, primary, iconName)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 26)
    button:SetPoint("TOPLEFT", x, y)
    Flat(button)
    button.mlitePrimary = primary
    button.mliteLabel = lite.Text(button, 12)
    button.mliteLabel:SetText(label)
    if iconName then
        button.mliteIcon = button:CreateTexture(nil, "ARTWORK")
        button.mliteIcon:SetSize(13, 13)
        button.mliteIcon:SetTexture(MEDIA .. "icons\\" .. iconName)
        button.mliteIcon:SetPoint("RIGHT", button.mliteLabel, "LEFT", -6, 0)
        button.mliteLabel:SetPoint("CENTER", 9, 0)
    else
        button.mliteLabel:SetPoint("CENTER")
    end
    button:SetScript("OnClick", callback)
    ButtonScripts(button)
    ButtonState(button)
    -- A lit button wears the primary look, for one that stays on until clicked again.
    function button:SetLit(on)
        self.mlitePrimary = on and true or false
        ButtonState(self)
    end
    return button
end

-- A square icon button. Framed ones get the flat box; unframed ones are just the icon.
function lite.IconButton(parent, iconName, size, iconSize, framed)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    button.mliteIcon = button:CreateTexture(nil, "ARTWORK")
    button.mliteIcon:SetSize(iconSize, iconSize)
    button.mliteIcon:SetPoint("CENTER")
    button.mliteIcon:SetTexture(MEDIA .. "icons\\" .. iconName)
    if framed == false then
        local function tint(hover)
            local color = hover and colors.hover or colors.muted
            button.mliteIcon:SetVertexColor(color[1], color[2], color[3])
        end
        button:SetScript("OnEnter", function() tint(true) end)
        button:SetScript("OnLeave", function() tint(false) end)
        tint(false)
        return button
    end
    Flat(button)
    button.mliteIconTint = colors.text
    ButtonScripts(button)
    ButtonState(button)
    return button
end

local function BoxState(box)
    local edge = box:HasFocus() and colors.accent or (box.mliteHover and colors.hover or colors.border)
    Paint(box, colors.sunken, edge)
end

function lite.EditBox(parent, width, x, y)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width, 26)
    box:SetPoint("TOPLEFT", x, y)
    box:SetAutoFocus(false)
    box:SetJustifyH("CENTER")
    box:SetTextInsets(4, 4, 0, 0)
    box:SetFontObject("GameFontHighlight")
    lite.Font(box, 13)
    box:SetTextColor(colors.text[1], colors.text[2], colors.text[3])
    Flat(box)
    box:HookScript("OnEditFocusGained", BoxState)
    box:HookScript("OnEditFocusLost", BoxState)
    box:HookScript("OnEnter", function(self) self.mliteHover = true BoxState(self) end)
    box:HookScript("OnLeave", function(self) self.mliteHover = false BoxState(self) end)
    BoxState(box)
    return box
end

-- A left-aligned text box for the player's own text. With lines above 1 the text wraps,
-- and typing stops once it would need another line, so it never scrolls out of sight.
function lite.TextBox(parent, width, x, y, maxLetters, lines)
    local box = lite.EditBox(parent, width, x, y)
    box:SetJustifyH("LEFT")
    lite.Font(box, 12)
    box:SetMaxLetters(maxLetters or 255)
    lines = lines or 1

    if lines == 1 then
        box:SetTextInsets(8, 8, 0, 0)
        return box
    end

    box:SetMultiLine(true)
    box:SetHeight(lines * 15 + 10)
    box:SetTextInsets(8, 8, 5, 5)
    local measure = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lite.Font(measure, 12)
    measure:SetWidth(width - 16)
    measure:SetWordWrap(true)
    measure:Hide()
    local kept = ""
    box:HookScript("OnTextChanged", function(self, typed)
        local text = self:GetText()
        local flat = text:gsub("\n$", ""):gsub("\n", " ")

        if flat ~= text then
            self:SetText(flat)
            return
        end

        measure:SetText(flat)
        local count = measure:GetNumLines()

        if typed and count and count > lines then
            self:SetText(kept)
            return
        end

        kept = flat
    end)
    return box
end

-- Arrow buttons either side of a small number box, like the Keep setting.
-- onStep(-1 or 1) runs on an arrow click; the caller handles what's typed in the box.
-- With a suffix such as "%", the box shows it, and drops it while you type.
function lite.Stepper(parent, x, y, onStep, suffix)
    local fewer = lite.IconButton(parent, "chevron-left", 26, 12)
    fewer:SetPoint("TOPLEFT", x, y)
    fewer:SetScript("OnClick", function() onStep(-1) end)
    local box = lite.EditBox(parent, 52, x + 32, y)
    box:SetNumeric(not suffix)

    if suffix then
        box:HookScript("OnEditFocusGained", function(self)
            self:SetText((self:GetText():gsub("%D", "")))
            self:SetNumeric(true)
            self:HighlightText()
        end)
        box:HookScript("OnEditFocusLost", function(self)
            self:SetNumeric(false)
        end)
    end

    local more = lite.IconButton(parent, "chevron-right", 26, 12)
    more:SetPoint("TOPLEFT", x + 90, y)
    more:SetScript("OnClick", function() onStep(1) end)
    return box
end

local function RowState(row)
    local lit = row.mliteHover or row.mliteSelected
    row.fill:SetShown(lit)
    row.edge:SetShown(lit and not row.mlitePlain)
end

-- A tooltip that waits half a second, then shows up and to the right of the cursor, so it
-- never sits on what you're pointing at, and goes as soon as you leave. fill(tooltip, frame)
-- adds the lines; returning false shows nothing.
local tipToken = 0
function lite.Tip(frame, fill)
    frame:HookScript("OnEnter", function(self)
        tipToken = tipToken + 1
        local token = tipToken
        C_Timer.After(0.5, function()
            if token ~= tipToken or not self:IsMouseOver() or not self:IsVisible() then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR_RIGHT", 14, 10)
            if fill(GameTooltip, self) == false then
                GameTooltip:Hide()
                return
            end
            GameTooltip:Show()
        end)
    end)
    frame:HookScript("OnLeave", function()
        tipToken = tipToken + 1
        GameTooltip:Hide()
    end)
end

-- A list row that lights up on hover with a soft fill and the violet edge on its left (plain
-- rows keep just the fill): a name on the left and a muted tag on the right. Pass
-- "SecureActionButtonTemplate" for a row that acts in game.
function lite.ListRow(parent, template, plain)
    local row = CreateFrame("Button", nil, parent, template)
    row.mlitePlain = plain
    row:SetHeight(24)
    row.fill = row:CreateTexture(nil, "BACKGROUND")
    row.fill:SetAllPoints()
    row.fill:SetColorTexture(colors.selected[1], colors.selected[2], colors.selected[3], 1)
    row.edge = row:CreateTexture(nil, "BORDER")
    row.edge:SetPoint("TOPLEFT")
    row.edge:SetPoint("BOTTOMLEFT")
    row.edge:SetWidth(2)
    row.edge:SetColorTexture(colors.accent[1], colors.accent[2], colors.accent[3], 1)
    row.tag = lite.Text(row, 11, colors.muted)
    row.tag:SetPoint("RIGHT", -11, 0)
    row.label = lite.Text(row, 12)
    row.label:SetPoint("LEFT", 13, 0)
    row.label:SetPoint("RIGHT", row.tag, "LEFT", -8, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row:SetScript("OnEnter", function(self) self.mliteHover = true RowState(self) end)
    row:SetScript("OnLeave", function(self) self.mliteHover = false RowState(self) end)
    function row:SetSelected(on)
        self.mliteSelected = on and true or false
        RowState(self)
    end
    RowState(row)
    return row
end

-- A small number box with a suffix such as "%". Type a number, or scroll over it to step.
-- onChange(value) runs when the value changes.
function lite.NumberBox(parent, width, x, y, low, high, step, suffix, onChange)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width, 20)
    box:SetPoint("TOPLEFT", x, y)
    box:SetAutoFocus(false)
    box:SetJustifyH("CENTER")
    box:SetTextInsets(2, 2, 0, 0)
    box:SetFontObject("GameFontHighlight")
    lite.Font(box, 12)
    box:SetTextColor(colors.text[1], colors.text[2], colors.text[3])
    box:SetMaxLetters(3)
    Flat(box)
    box.value = low
    suffix = suffix or ""

    local function clamp(value)
        return math.max(low, math.min(high, math.floor(value + 0.5)))
    end

    local function show(self)
        self:SetNumeric(false)
        self:SetText(self.value .. suffix)
    end

    local function set(self, value)
        value = clamp(value)
        if value ~= self.value then
            self.value = value
            onChange(value)
        end
        show(self)
    end

    function box:SetValue(value)
        self.value = clamp(value)
        if not self:HasFocus() then
            show(self)
        end
    end

    box:SetScript("OnEditFocusGained", function(self)
        self:SetText(tostring(self.value))
        self:SetNumeric(true)
        self:HighlightText()
        BoxState(self)
    end)
    box:SetScript("OnEditFocusLost", function(self)
        local typed = tonumber(self:GetText())
        if typed then
            set(self, typed)
        else
            show(self)
        end
        BoxState(self)
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(self.value))
        self:ClearFocus()
    end)
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(self, delta)
        if delta > 0 then
            set(self, (math.floor(self.value / step) + 1) * step)
        else
            set(self, (math.ceil(self.value / step) - 1) * step)
        end
    end)
    box:SetScript("OnEnter", function(self) self.mliteHover = true BoxState(self) end)
    box:SetScript("OnLeave", function(self) self.mliteHover = false BoxState(self) end)
    BoxState(box)
    show(box)
    return box
end

-- A small framed label, used for "3 to trim" or "all good".
function lite.Badge(parent)
    local badge = CreateFrame("Frame", nil, parent)
    badge:SetHeight(18)
    Flat(badge)
    badge.text = lite.Text(badge, 11)
    badge.text:SetPoint("CENTER")
    function badge:Set(text, active)
        self.text:SetText(text)
        self:SetWidth(math.floor(self.text:GetStringWidth() + 16))
        if active then
            Paint(self, { 0.06, 0.14, 0.09, 1 }, { 0.18, 0.42, 0.28, 1 })
            self.text:SetTextColor(colors.hover[1], colors.hover[2], colors.hover[3])
        else
            Paint(self, { 0.08, 0.05, 0.11, 1 }, colors.border)
            self.text:SetTextColor(colors.muted[1], colors.muted[2], colors.muted[3])
        end
    end
    return badge
end

-- A slim gauge: violet up to the limit, green past it, and a marker at the limit.
function lite.Gauge(parent, width)
    local gauge = CreateFrame("Frame", nil, parent)
    gauge:SetSize(width, 6)
    Flat(gauge)
    Paint(gauge, { 0.1, 0.06, 0.14, 1 }, colors.border)
    gauge.fill = gauge:CreateTexture(nil, "ARTWORK")
    gauge.fill:SetPoint("TOPLEFT", 1, -1)
    gauge.fill:SetPoint("BOTTOMLEFT", 1, 1)
    gauge.fill:SetColorTexture(colors.accent[1], colors.accent[2], colors.accent[3], 1)
    gauge.over = gauge:CreateTexture(nil, "ARTWORK")
    gauge.over:SetPoint("TOPLEFT", gauge.fill, "TOPRIGHT")
    gauge.over:SetPoint("BOTTOMLEFT", gauge.fill, "BOTTOMRIGHT")
    gauge.over:SetColorTexture(colors.hover[1], colors.hover[2], colors.hover[3], 1)
    gauge.mark = gauge:CreateTexture(nil, "OVERLAY")
    gauge.mark:SetSize(1, 12)
    gauge.mark:SetColorTexture(colors.title[1], colors.title[2], colors.title[3], 1)
    function gauge:Set(count, limit)
        local inner = width - 2
        local scale = math.max(limit * 1.5, count, 1)
        local kept = math.min(count, limit) / scale * inner
        local extra = math.max(0, count - limit) / scale * inner
        self.fill:SetWidth(math.max(kept, 0.01))
        self.fill:SetShown(kept > 0)
        self.over:SetWidth(math.max(extra, 0.01))
        self.over:SetShown(extra > 0)
        self.mark:ClearAllPoints()
        self.mark:SetPoint("CENTER", self, "LEFT", 1 + limit / scale * inner, 0)
    end
    return gauge
end

local function SwitchState(switch)
    local on, hover = switch.mliteOn, switch.mliteHover
    Paint(switch.track, on and colors.accentFill or colors.sunken,
        hover and colors.hover or (on and colors.accent or colors.border))
    switch.knob:ClearAllPoints()
    switch.knob:SetPoint("LEFT", switch.track, "LEFT", on and 16 or 2, 0)
    local knob = on and colors.title or colors.muted
    switch.knob:SetColorTexture(knob[1], knob[2], knob[3], 1)
    local text = hover and colors.hover or colors.text
    switch.label:SetTextColor(text[1], text[2], text[3])
end

-- A label with an on/off switch at the right edge. onChange(on) runs when it's clicked.
function lite.Switch(parent, label, y, onChange, tooltip)
    local switch = CreateFrame("Button", nil, parent)
    switch:SetPoint("TOPLEFT", 14, y)
    switch:SetPoint("TOPRIGHT", -14, y)
    switch:SetHeight(22)
    switch.label = lite.Text(switch, 12)
    switch.label:SetPoint("LEFT")
    switch.label:SetText(label)
    switch.track = CreateFrame("Frame", nil, switch)
    switch.track:SetSize(28, 14)
    switch.track:SetPoint("RIGHT")
    Flat(switch.track)
    switch.knob = switch.track:CreateTexture(nil, "OVERLAY")
    switch.knob:SetSize(10, 10)
    function switch:SetOn(on)
        self.mliteOn = on and true or false
        SwitchState(self)
    end
    switch:SetScript("OnClick", function(self)
        self:SetOn(not self.mliteOn)
        onChange(self.mliteOn)
    end)
    switch:SetScript("OnEnter", function(self)
        self.mliteHover = true
        SwitchState(self)
    end)
    switch:SetScript("OnLeave", function(self)
        self.mliteHover = false
        SwitchState(self)
    end)
    if tooltip then
        lite.Tip(switch, function(tip)
            tip:SetText(label)
            tip:AddLine(tooltip, 1, 1, 1, true)
        end)
    end
    switch:SetOn(false)
    return switch
end

-- Keep 1px lines crisp when the UI scale or resolution changes.
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("UI_SCALE_CHANGED")
watcher:RegisterEvent("DISPLAY_SIZE_CHANGED")
watcher:SetScript("OnEvent", function()
    for frame in pairs(flats) do
        SnapEdges(frame)
    end
    for line in pairs(lines) do
        line:SetHeight(lite.Pixel(line.mliteParent))
    end
end)
