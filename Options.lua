--------------------------------------------------------------------------------
-- nugsAuras
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsAuras  -  Options.lua
-- The settings window.
--
-- Laid out as a list of groups on the left and that group's settings on the right,
-- rather than the tab-per-thing the other nugs addons use. Groups are created and
-- deleted by the player, so there is no fixed number of tabs to build - and the
-- list has to be visible anyway, because reordering it is what decides which group
-- an icon lands in.
--
-- The Spells tab carries the one piece of honesty this addon cannot do without:
-- every spell you add is marked with whether the client will actually let it be
-- read, and when. A tracker that silently shows nothing in a raid is worse than
-- one that says up front which of your spells will survive the pull.
--
-- Shared namespace: the second vararg is the same table across every Lua file in
-- this addon, so all state and functions hang off of it.
--------------------------------------------------------------------------------

local ADDON_NAME, NAU = ...

local C = {
    bg     = { 0.07, 0.07, 0.07, 0.96 },
    header = { 0.10, 0.10, 0.10, 1.00 },
    panel  = { 0.10, 0.10, 0.10, 0.90 },
    input  = { 0.14, 0.14, 0.14, 1.00 },
    btn    = { 0.16, 0.16, 0.16, 1.00 },
    btnHi  = { 0.24, 0.24, 0.24, 1.00 },
    accent = { 0.35, 0.72, 1.00, 1.00 },
    rowA   = { 1, 1, 1, 0.025 },
    rowB   = { 1, 1, 1, 0.055 },
    text   = { 0.82, 0.82, 0.82 },
    faint  = { 0.50, 0.50, 0.50 },
    gold   = { 1.00, 0.84, 0.42 },
}

local ADDON_ICON = "Interface\\AddOns\\nugsAuras\\icon"

local WIDTH, HEIGHT = 860, 660
local LEFT_W    = 236
local CONTENT_W = WIDTH - LEFT_W - 56
local COL_GAP   = 20
local COL_W     = math.floor((CONTENT_W - COL_GAP) / 2)
local ROW_H     = 22

local window, tabStrip, unlockBtn, groupList, emptyLabel, tipsBtn
local panels     = {}
local currentKey = "filter"
local selectedID                    -- which group the right-hand side is showing
local sink                          -- where newly built widgets register themselves
local RelayoutAll, RebuildGroupList

-- The group the settings columns are acting on. Every getter and setter closes
-- over this rather than a captured group table, so selecting a different group in
-- the list does not need the panels rebuilt.
-- SetPropagateKeyboardInput is protected during combat, and a blocked call is not a
-- Lua error: pcall does not contain it, it raises ADDON_ACTION_BLOCKED and taints the
-- addon for the rest of the session. So it is never called inside a lockdown, and the
-- next key pressed after combat ends restores propagation on its own.
local function SafePropagate(frame, value)
    if InCombatLockdown() then return end
    frame:SetPropagateKeyboardInput(value)
end

local function G()
    return NAU.db and NAU.db.groups[selectedID]
end

local function Apply()
    if NAU.Display then NAU.Display:ApplySettings() end
end

--------------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------------

local function Backdrop(frame, color, borderAlpha)
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(unpack(color))
    frame.bgTex = bg
    if borderAlpha then
        for _, p in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" } }) do
            local t = frame:CreateTexture(nil, "BORDER")
            t:SetPoint(p[1]); t:SetPoint(p[2]); t:SetHeight(1)
            t:SetColorTexture(0, 0, 0, borderAlpha)
        end
        for _, p in ipairs({ { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
            local t = frame:CreateTexture(nil, "BORDER")
            t:SetPoint(p[1]); t:SetPoint(p[2]); t:SetWidth(1)
            t:SetColorTexture(0, 0, 0, borderAlpha)
        end
    end
    return bg
end

local function Panel(parent, color)
    local f = CreateFrame("Frame", nil, parent)
    Backdrop(f, color or C.panel, 1)
    return f
end

local function Label(parent, text, template, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormalSmall")
    fs:SetText(text)
    fs:SetJustifyH("LEFT")
    fs:SetTextColor(unpack(color or C.text))
    return fs
end

-- `text` may be a function, for a heading that depends on what is selected: an aura
-- and a group are different things and the header is the cheapest place to say which
-- one you are looking at. A function gets a Refresh like any other widget.
local function SectionHeader(parent, text)
    local fs = Label(parent, type(text) == "function" and text() or text,
                     "GameFontNormal", C.accent)
    if type(text) == "function" then
        fs.Refresh = function() fs:SetText(text()) end
        sink[#sink + 1] = fs
    end
    return fs
end

-- One white triangle, pointed whichever way is asked for.
--
-- Our own art rather than Blizzard's: UI-SortArrow was tried and is a whole arrow with
-- a tail, which is not what a marker on a small button should look like, and stock
-- texture paths are the thing that gets renamed between expansions.
--
-- Rotated by texture coordinates rather than shipping four files. The eight-argument
-- form of SetTexCoord rotates the quad; the four-argument form can only flip it, which
-- is why "left" and "right" cannot be done by mirroring an up arrow.
local ARROW_TEX = "Interface\\AddOns\\nugsAuras\\arrow"
local ARROW_COORDS = {
    up    = { 0, 0, 0, 1, 1, 0, 1, 1 },     -- as drawn
    down  = { 1, 1, 1, 0, 0, 1, 0, 0 },     -- 180
    -- These two were the other way round to begin with, and the reason is worth
    -- writing down because it is not something you can eyeball: rotating the texture
    -- COORDINATES clockwise rotates the drawn image COUNTER-clockwise. Trace the apex
    -- to check rather than reasoning about the rotation - in the entry below, the
    -- texture's top edge (v = 0, where the apex is) is sampled by the quad's two LEFT
    -- corners, so the apex lands on the left and the arrow points left.
    left  = { 1, 0, 0, 0, 1, 1, 0, 1 },
    right = { 0, 1, 1, 1, 0, 0, 1, 0 },
}

local function Arrow(owner, facing, point, x)
    local a = owner:CreateTexture(nil, "OVERLAY")
    a:SetTexture(ARROW_TEX)
    a:SetTexCoord(unpack(ARROW_COORDS[facing]))
    a:SetVertexColor(1, 1, 1)
    a:SetSize(8, 8)
    a:SetPoint(point, x, 0)
    a:SetAlpha(0.8)
    return a
end

local function Button(parent, text, w, h, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    Backdrop(b, C.btn, 1)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.text:SetPoint("CENTER")
    b.text:SetText(text)
    b.text:SetTextColor(unpack(C.text))
    b:SetScript("OnEnter", function(self) self.bgTex:SetColorTexture(unpack(C.btnHi)) end)
    b:SetScript("OnLeave", function(self) self.bgTex:SetColorTexture(unpack(C.btn)) end)
    b:SetScript("OnClick", onClick)
    b.SetLabel = function(self, t) self.text:SetText(t) end
    b.SetGrey = function(self, grey)
        self.text:SetTextColor(unpack(grey and C.faint or C.text))
        if grey then self:Disable() else self:Enable() end
        if self.arrow then self.arrow:SetAlpha(grey and 0.25 or 0.75) end
    end

    -- Marks this button as one that opens a list.
    --
    -- Only ever put on controls that actually drop something down. A cycling control
    -- that wore one would be promising a list it does not have, which is a worse
    -- failure than no marker at all: the arrow is the only thing telling somebody
    -- which of these two identical-looking buttons behaves which way.
    --
    -- UI-SortArrow is Blizzard's own sort chevron and points up, so it is flipped
    -- vertically. The text is pulled left by the arrow's width so a long value cannot
    -- run underneath it.
    -- Marks this button as one that CYCLES: an arrow on each side, because the next
    -- value is one click away in one direction and there is no list to open.
    --
    -- The pair is the whole point. A dropdown and a cycler are the same rectangle with
    -- the same text in it, and the only way to know which you are looking at was to
    -- click it and find out. One chevron down means "a list appears"; arrows on both
    -- sides mean "this steps through".
    --
    -- The same sort chevron rotated by texture coordinates rather than a second piece
    -- of art, so there is one texture to be wrong about instead of three.
    b.MarkAsCycle = function(self)
        if self.leftArrow then return self end
        self.leftArrow  = Arrow(self, "left",  "LEFT",   5)
        self.rightArrow = Arrow(self, "right", "RIGHT", -5)
        self.text:ClearAllPoints()
        self.text:SetPoint("LEFT", 16, 0)
        self.text:SetPoint("RIGHT", -16, 0)
        return self
    end

    b.MarkAsDropdown = function(self)
        if self.arrow then return self end
        self.arrow = Arrow(self, "down", "RIGHT", -6)
        self.text:ClearAllPoints()
        self.text:SetPoint("LEFT", 6, 0)
        self.text:SetPoint("RIGHT", -18, 0)
        self.text:SetJustifyH("LEFT")
        return self
    end

    return b
end

-- Dragging is installed by NAU.InstallMove, which lives in the shared nugsMove.lua
-- and is identical in every nugs addon. See the long note at the top of that file:
-- it asserts that a frame nobody is holding is not moving, rather than closing one
-- more route by which a move could be left running.

-- Deliberately built to match RaidReady's header so the suite reads as one thing:
-- a 30px bar with a storm-blue underline, the addon icon on the left, a gold title
-- with a blue tail, and a small flat close button.
local function HeaderBar(f, titleText, tailText)
    local header = CreateFrame("Frame", nil, f)
    Backdrop(header, C.header, 1)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(30)
    -- The title bar drags the window, and so does the window's own background - which
    -- is why `body` is on. Everything else about the drag, including the invariant
    -- that ends a move nobody is holding, comes from the shared nugsMove.lua.
    NAU.InstallMove(f, { label = "the settings window", handle = header, body = true })

    -- Above every sibling, permanently.
    --
    -- Children of a frame all get the same level by default, and among equal levels
    -- the one created LAST is hit-tested first. The title bar is created first, so
    -- every panel and button added afterwards outranks it - and the day one of them
    -- is anchored a few pixels too high, the title bar stops responding with nothing
    -- on screen to show why. That is this bug, and it has come back repeatedly
    -- because the thing protecting it was "nobody has overlapped it yet".
    --
    -- A level nothing else sets ends the whole class: overlap it if you like, the
    -- drag still wins.
    header:SetFrameLevel(f:GetFrameLevel() + 20)

    -- Re-asserted every time the window opens. Exposed as a function rather than
    -- hooked here, because a HookScript set at this point does NOT survive: BuildWindow
    -- calls f:SetScript("OnShow", ...) further down, and SetScript replaces the whole
    -- handler including anything hooked onto it beforehand.
    --
    -- That is not a hypothetical. The 0.15.1 fix for this very bug hooked OnShow right
    -- here and was silently discarded by that later SetScript, so the re-assertion it
    -- promised never ran once. A fix that cannot run is worse than no fix: it closes
    -- the question while leaving the bug.
    -- THE FIX FOR "IT IS STUCK TO MY CURSOR" / "THE WINDOW JUMPS WHEN I GRAB THE BAR".
    --
    -- StartMoving is only ended by StopMovingOrSizing, and a frame that is HIDDEN
    -- between the two never gets the second one - no OnDragStop is delivered to a
    -- hidden frame. The move is then still live: the window follows the cursor with
    -- no button held, and nothing on screen explains why. Grabbing the title bar after
    -- that re-bases the still-running move onto the cursor, which is the jump.
    --
    -- This window hides itself on a pull, and hides and re-shows whenever the groups
    -- are unlocked, so being hidden mid-drag is not a corner case here - it is a
    -- Tuesday. Stopping unconditionally costs nothing when nothing was moving.
    --
    -- EXPOSED, NOT HOOKED. This was written as f:HookScript("OnHide", ...) right here,
    -- and BuildWindow calls f:SetScript("OnHide", ...) eight hundred lines further
    -- down, which threw the hook away. So the fix for the bug the user reports most
    -- often has never once run since it was written.
    --
    -- That is the SECOND time this exact mechanism has silently killed a fix in this
    -- file - see the OnShow note above, which was 0.15.1. It stops being bad luck at
    -- two, so dragcheck.js now has a HOOKKILL rule for it: a HookScript that a later
    -- SetScript on the same handler discards is now a checker finding, not a thing
    -- somebody has to remember.
    -- Written out at both call sites rather than behind a helper, so dragcheck's
    -- HIDDENMOVE rule can still see the call it is looking for. A rule that only
    -- passes because the guard moved somewhere it cannot read is worth nothing.
    f.nugsAssertDrag = function()
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        header:EnableMouse(true)
        header:RegisterForDrag("LeftButton")
        header:SetFrameLevel(f:GetFrameLevel() + 20)
        -- Belt and braces: a move left running when the window closed is cleared on
        -- the way back in, so a stuck state cannot outlive a single open. Through
        -- nugsEndMove so the bookkeeping is cleared with it - a move table left behind
        -- would have the invariant stopping a frame nobody is moving, every frame.
        f.nugsEndMove()
    end

    f.nugsHeader = header

    local accent = header:CreateTexture(nil, "OVERLAY")
    accent:SetPoint("BOTTOMLEFT", 0, 0)
    accent:SetPoint("BOTTOMRIGHT", 0, 0)
    accent:SetHeight(3)
    accent:SetColorTexture(unpack(C.accent))

    local icon = header:CreateTexture(nil, "OVERLAY")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", 10, 0)
    icon:SetTexture(ADDON_ICON)

    local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    title:SetText(titleText .. (tailText and (" |cff8cd2ff" .. tailText .. "|r") or ""))
    title:SetTextColor(unpack(C.gold))

    local close = Button(header, "x", 22, 18, function() f:Hide() end)
    close:SetPoint("RIGHT", -6, 0)

    -- Shown only when nugsSuite is absent. _G.nugsSuite is the suite's own handle,
    -- so this also reads correctly when it is installed but switched off - a
    -- disabled suite is no more use than a missing one.
    --
    -- A note, never a warning, and never a dependency: this addon works perfectly
    -- well on its own and the suite is only worth having once you run more than one.
    if not _G.nugsSuite then
        local suite = header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        suite:SetPoint("RIGHT", close, "LEFT", -10, 0)
        suite:SetText("Part of the |cff8cd2ffnugs suite|r")
        suite:SetTextColor(unpack(C.faint))
    end

    return header
end

local function Check(parent, text, getter, setter, tooltip)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(ROW_H)

    local box = CreateFrame("Frame", nil, b)
    box:SetSize(14, 14)
    box:SetPoint("LEFT", 0, 0)
    Backdrop(box, C.input, 1)

    local fill = box:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 3, -3)
    fill:SetPoint("BOTTOMRIGHT", -3, 3)
    fill:SetColorTexture(unpack(C.accent))

    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", box, "RIGHT", 6, 0)
    fs:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    fs:SetTextColor(unpack(C.text))

    b:SetScript("OnClick", function()
        setter(not getter())
        Apply()
        NAU.RefreshOptions()
    end)
    b:SetScript("OnEnter", function(self)
        fs:SetTextColor(1, 1, 1)
        if tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(text)
            GameTooltip:AddLine(tooltip, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        fs:SetTextColor(unpack(C.text))
        GameTooltip:Hide()
    end)

    b.Refresh = function() fill:SetShown(getter() and true or false) end
    sink[#sink + 1] = b
    return b
end

-- Declared here and defined with the other input widgets below, because Slider now
-- builds one and the checkers - rightly - treat a name used above its `local` as a
-- silent write to a global.
local EditBox

local sliderIndex = 0
-- `fmt` is a format string, or a function for a value that is not just a number
-- with a unit on it. Zero meaning "inherit" has to read as "same as above" and not
-- as "0 px", and no format string can say that.
-- `typed` swaps the read-only number on the right for an entry box you can type into.
--
-- For the settings people are exact about - position above all. "Eight pixels in from
-- the edge, the same as my other addon" is not a number a drag will ever land on, and
-- a slider alone makes the addon the reason you cannot have it. The slider still does
-- the coarse move; the box does the last three pixels.
-- `maxV` may be a FUNCTION, re-read on every refresh. A font size slider has to
-- stop where the font stops, and that moves when the face changes.
local function Slider(parent, title, minV, maxV, step, getter, setter, fmt, typed)
    local function MaxOf()
        local m = (type(maxV) == "function") and maxV() or maxV
        return (type(m) == "number" and m > minV) and m or minV
    end
    local function Show(v)
        if type(fmt) == "function" then return fmt(v) end
        return string.format(fmt or "%.2f", v)
    end
    sliderIndex = sliderIndex + 1
    local name = "nugsAurasSlider" .. sliderIndex

    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(40)

    local titleFS = Label(holder, title, "GameFontNormalSmall")
    titleFS:SetPoint("TOPLEFT", 0, 0)

    local valueFS, valueBox
    if typed then
        valueBox = EditBox(holder, 18)
        valueBox:SetWidth(58)
        valueBox:SetPoint("TOPRIGHT", 0, 3)
        valueBox:SetJustifyH("RIGHT")
    else
        valueFS = Label(holder, "", "GameFontHighlightSmall", C.accent)
        valueFS:SetPoint("TOPRIGHT", 0, 0)
        valueFS:SetJustifyH("RIGHT")
    end

    -- Never overwrites what is being typed. Without the focus test, the first
    -- keystroke is replaced by the current value on the next refresh and the box
    -- cannot be edited at all.
    local function ShowValue(v)
        if valueBox then
            if not valueBox:HasFocus() then valueBox:SetText(tostring(v)) end
        else
            valueFS:SetText(Show(v))
        end
    end

    local sl
    local ok = pcall(function()
        sl = CreateFrame("Slider", name, holder, "OptionsSliderTemplate")
    end)
    if not ok or not sl then
        -- Template missing on this client: fall back to a bare slider we skin ourselves.
        sl = CreateFrame("Slider", name, holder)
        sl:SetOrientation("HORIZONTAL")
        local track = sl:CreateTexture(nil, "BACKGROUND")
        track:SetPoint("LEFT"); track:SetPoint("RIGHT")
        track:SetHeight(4)
        track:SetColorTexture(0.25, 0.25, 0.25, 1)
        sl:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    end
    sl:SetPoint("TOPLEFT", 2, -18)
    sl:SetPoint("TOPRIGHT", -2, -18)
    sl:SetHeight(16)
    sl:SetMinMaxValues(minV, MaxOf())
    sl:SetValueStep(step)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end

    -- The template ships Low/High/Text labels we do not want.
    for _, suffix in ipairs({ "Low", "High", "Text" }) do
        local fs = sl[suffix] or _G[name .. suffix]
        if fs and fs.SetText then fs:SetText("") end
    end

    local applying = false
    sl:SetScript("OnValueChanged", function(self, value)
        if applying then return end
        -- SetValueStep does not round for us on every path, and the leftover float
        -- noise would end up in saved variables.
        value = tonumber(string.format("%.4f", math.floor(value / step + 0.5) * step))
        setter(value)
        ShowValue(value)
        Apply()
    end)

    if valueBox then
        -- Committed on Enter AND on losing focus, so a number typed and then clicked
        -- away from is not quietly thrown away - which is what a box that only takes
        -- Enter feels like it has done.
        local function Commit(self)
            local n = tonumber((self:GetText() or ""):match("^%s*(-?%d*%.?%d+)"))
            if n then
                n = math.max(minV, math.min(MaxOf(), math.floor(n / step + 0.5) * step))
                setter(n)
                applying = true
                sl:SetValue(n)
                applying = false
                Apply()
            end
            self:ClearFocus()
            -- Redrawn from the stored value either way: a rejected or clamped entry
            -- has to show what actually happened rather than leaving the number the
            -- reader typed sitting there looking accepted.
            self:SetText(tostring(getter()))
        end
        valueBox:SetScript("OnEnterPressed", Commit)
        valueBox:SetScript("OnEditFocusLost", Commit)
        valueBox:SetScript("OnEscapePressed", function(self)
            -- Put back first: losing focus saves whatever is in the box.
            self:SetText(tostring(getter()))
            self:ClearFocus()
        end)
    end

    holder.Refresh = function()
        applying = true
        -- Range first: setting a value against a stale maximum clamps it to the wrong
        -- number, and the label would then disagree with the thumb.
        sl:SetMinMaxValues(minV, MaxOf())
        -- Shown clamped. A stored size larger than this font can draw is kept as it
        -- is - switch to a bigger face and it comes back - but it is not displayed as
        -- though the slider were sitting somewhere it cannot go.
        local v = math.min(getter() or minV, MaxOf())
        sl:SetValue(v)
        ShowValue(v)
        applying = false
    end
    sink[#sink + 1] = holder
    return holder
end

-- Cycling choice button. A dropdown would be the obvious widget, but Blizzard has
-- renamed that one twice in two expansions, and with three or four options a
-- click-to-cycle button is fewer motions anyway.
local function Choice(parent, prefix, options, getter, setter)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(ROW_H)

    local function keyOf(o) return type(o) == "table" and o.key or o end
    local function labelOf(o) return type(o) == "table" and o.label or o end

    local btn
    btn = Button(holder, "", 100, ROW_H, function()
        local list = type(options) == "function" and options() or options
        local index = 1
        for i, o in ipairs(list) do
            if keyOf(o) == getter() then index = i break end
        end
        setter(keyOf(list[(index % #list) + 1]))
        Apply()
        NAU.RefreshOptions()
    end)
    btn:MarkAsCycle()
    btn:SetPoint("LEFT", 0, 0)
    btn:SetPoint("RIGHT", 0, 0)

    holder.Refresh = function()
        local list = type(options) == "function" and options() or options
        local text = tostring(getter())
        for _, o in ipairs(list) do
            if keyOf(o) == getter() then text = labelOf(o) end
        end
        btn:SetLabel(prefix .. ": " .. text)
    end
    sink[#sink + 1] = holder
    return holder
end

-- Colour swatch. Opens the game's own picker, which knows how to be a colour
-- picker better than anything hand-rolled would.
local function ShowColorPicker(r, g, b, a, hasAlpha, apply)
    local function currentAlpha()
        if ColorPickerFrame.GetColorAlpha then
            local ok, v = pcall(ColorPickerFrame.GetColorAlpha, ColorPickerFrame)
            if ok and type(v) == "number" then return v end
        end
        if _G.OpacitySliderFrame then return 1 - _G.OpacitySliderFrame:GetValue() end
        return a or 1
    end
    local function onChange()
        local nr, ng, nb = ColorPickerFrame:GetColorRGB()
        apply(nr, ng, nb, hasAlpha and currentAlpha() or a)
    end

    local info = {
        r = r, g = g, b = b,
        hasOpacity  = hasAlpha,
        opacity     = hasAlpha and (a or 1) or nil,
        swatchFunc  = onChange,
        opacityFunc = onChange,
        cancelFunc  = function() apply(r, g, b, a) end,
    }

    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow(info)
    else
        -- Pre-11.x shape, kept so the window is never dead on an older client.
        ColorPickerFrame.func        = info.swatchFunc
        ColorPickerFrame.opacityFunc = info.opacityFunc
        ColorPickerFrame.cancelFunc  = info.cancelFunc
        ColorPickerFrame.hasOpacity  = hasAlpha
        ColorPickerFrame.opacity     = hasAlpha and (1 - (a or 1)) or nil
        ColorPickerFrame:SetColorRGB(r, g, b)
        ColorPickerFrame:Hide()
        ColorPickerFrame:Show()
    end
end

local function Swatch(parent, text, getter, hasAlpha)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(ROW_H)

    local well = CreateFrame("Frame", nil, b)
    well:SetSize(30, 14)
    well:SetPoint("LEFT", 0, 0)
    Backdrop(well, { 0, 0, 0, 1 }, 1)

    local fill = well:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)

    local fs = Label(b, text, "GameFontHighlightSmall")
    fs:SetPoint("LEFT", well, "RIGHT", 8, 0)

    b:SetScript("OnClick", function()
        local c = getter()
        if not c then return end
        ShowColorPicker(c[1], c[2], c[3], c[4], hasAlpha, function(r, g, bb, a)
            -- Mutated in place: the colour array is handed out by reference to the
            -- display, and replacing the table would leave it holding the old one.
            c[1], c[2], c[3] = r, g, bb
            if hasAlpha then c[4] = a end
            fill:SetColorTexture(r, g, bb, hasAlpha and a or 1)
            Apply()
        end)
    end)
    b:SetScript("OnEnter", function() fs:SetTextColor(1, 1, 1) end)
    b:SetScript("OnLeave", function() fs:SetTextColor(unpack(C.text)) end)

    b.Refresh = function()
        local c = getter()
        if c then fill:SetColorTexture(c[1], c[2], c[3], hasAlpha and (c[4] or 1) or 1) end
    end
    sink[#sink + 1] = b
    return b
end

-- `onChanged` is a parameter rather than something the caller attaches afterwards,
-- because the placeholder needs OnTextChanged too and whichever of the two was set
-- last would silently win.
EditBox = function(parent, h, onEnter, placeholder, onChanged)
    local eb = CreateFrame("EditBox", nil, parent)
    eb:SetHeight(h or 22)
    eb:SetAutoFocus(false)
    eb:SetFontObject("GameFontHighlightSmall")
    eb:SetTextInsets(6, 6, 0, 0)
    Backdrop(eb, C.input, 1)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if onEnter then onEnter(self:GetText()) end
    end)

    local ph
    if placeholder then
        ph = Label(eb, placeholder, "GameFontDisableSmall", C.faint)
        ph:SetPoint("LEFT", 7, 0)
    end

    -- The placeholder is updated on every change, user-driven or not, so clearing
    -- the box from code brings it back. `onChanged` only fires for real typing.
    local function update(self, user)
        if ph then ph:SetShown(eb:GetText() == "") end
        if user and onChanged then onChanged(eb:GetText()) end
    end
    eb:SetScript("OnTextChanged", update)
    eb:SetScript("OnShow", update)
    update()

    return eb
end

-- Wheel-scrolled area: no Blizzard scroll template, just a child frame we shift
-- plus a thin position indicator on the right edge.
local function ScrollArea(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll.content = content

    -- Frames, not textures. The bar used to be two textures, and a texture cannot
    -- take mouse input - so it showed you where you were and gave you no way to act
    -- on it. On a long list that left the wheel as the only option.
    --
    -- BAR_W is the grab area and is wider than the 3px line you can see: a 3px
    -- target is not something anybody can reliably hit. It overlaps the right edge of
    -- the rows underneath, which is why it is hidden outright when everything fits -
    -- an invisible strip that eats row clicks would be worse than no bar at all.
    local BAR_W = 9

    local bar = CreateFrame("Frame", nil, scroll)
    bar:SetPoint("TOPRIGHT", 0, 0)
    bar:SetPoint("BOTTOMRIGHT", 0, 0)
    bar:SetWidth(BAR_W)
    bar:EnableMouse(true)

    local track = bar:CreateTexture(nil, "ARTWORK")
    track:SetPoint("TOPRIGHT", 0, 0)
    track:SetPoint("BOTTOMRIGHT", 0, 0)
    track:SetWidth(3)
    track:SetColorTexture(1, 1, 1, 0.05)

    local thumb = CreateFrame("Frame", nil, bar)
    thumb:SetWidth(BAR_W)
    thumb:EnableMouse(true)
    local thumbTex = thumb:CreateTexture(nil, "OVERLAY")
    thumbTex:SetPoint("TOPRIGHT", 0, 0)
    thumbTex:SetPoint("BOTTOMRIGHT", 0, 0)
    thumbTex:SetWidth(3)
    thumbTex:SetColorTexture(unpack(C.accent))

    local function MaxScroll()
        return math.max(0, (content:GetHeight() or 1) - (scroll:GetHeight() or 1))
    end

    local function ScrollTo(value)
        local maxScrol = MaxScroll()
        scroll:SetVerticalScroll(math.max(0, math.min(maxScrol, value)))
        scroll:UpdateBar()
    end

    function scroll:UpdateBar()
        local viewH    = self:GetHeight() or 1
        local totalH   = content:GetHeight() or 1
        local maxScrol = math.max(0, totalH - viewH)
        if self:GetVerticalScroll() > maxScrol then self:SetVerticalScroll(maxScrol) end
        if maxScrol <= 0 then
            bar:Hide()
            return
        end
        bar:Show()
        local frac   = math.min(1, viewH / totalH)
        local thumbH = math.max(20, viewH * frac)
        local travel = viewH - thumbH
        local pos    = (self:GetVerticalScroll() / maxScrol) * travel
        thumb:SetHeight(thumbH)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, -pos)
        -- Kept for the drag maths below, which needs the travel distance and cannot
        -- recompute it from a frame mid-drag without fighting its own SetPoint.
        self.thumbTravel = travel
    end

    -- Cursor position comes back in screen pixels at the *root* scale, so it has to
    -- be divided by the frame's effective scale before it can be compared with
    -- anything measured off the frame itself. Skipping that makes dragging track the
    -- cursor at the wrong speed on any UI scale other than 1.
    local function CursorY()
        local _, y = GetCursorPosition()
        return y / (thumb:GetEffectiveScale() or 1)
    end

    local function OnDrag(self)
        local travel = scroll.thumbTravel or 0
        if travel <= 0 then return end
        -- Cursor down is a decreasing y, and scrolling down is an increasing scroll
        -- value, hence grab minus now rather than the other way round.
        local delta = (self.grabY - CursorY()) * (MaxScroll() / travel)
        ScrollTo(self.grabScroll + delta)
    end

    thumb:SetScript("OnMouseDown", function(self)
        self.grabY      = CursorY()
        self.grabScroll = scroll:GetVerticalScroll()
        thumbTex:SetColorTexture(1, 1, 1, 0.9)
        self:SetScript("OnUpdate", OnDrag)
    end)
    -- OnHide as well as OnMouseUp: releasing the button outside the frame does not
    -- always deliver OnMouseUp, and an OnUpdate left running would drag the list
    -- around with the cursor forever.
    local function EndDrag(self)
        self:SetScript("OnUpdate", nil)
        thumbTex:SetColorTexture(unpack(C.accent))
    end
    thumb:SetScript("OnMouseUp", EndDrag)
    thumb:SetScript("OnHide", EndDrag)

    -- Clicking the track pages toward the click rather than jumping to it. A jump
    -- would be a guess at where in the list that pixel means; a page is the same
    -- thing the wheel does, only faster.
    bar:SetScript("OnMouseDown", function(self)
        local viewH = scroll:GetHeight() or 1
        local top   = thumb:GetTop()
        local bot   = thumb:GetBottom()
        local y     = CursorY()
        if top and bot and y <= top and y >= bot then return end   -- on the thumb
        ScrollTo(scroll:GetVerticalScroll() + ((top and y > top) and -viewH or viewH))
    end)

-- If the content frame is still sitting at zero when the scroll frame gets its
    -- real size, give it that size. A frame positioned by anchors measures 0 until a
    -- layout pass has run, so a caller that sized its content from scroll:GetWidth()
    -- on the very first call built every row zero-wide - which is the "the list is
    -- empty until I click a second time" bug, and it has now been found three times.
    --
    -- Only when it is zero: several callers set a deliberate width, and clobbering
    -- those would trade this bug for a layout one. Rows are anchored to the content's
    -- edges, so they take the corrected width with them.
    --
    -- The width of the *scroll frame* is checked too, and that is not belt and braces.
    -- This handler also fires during the first layout pass, while the scroll frame
    -- itself still measures 0. Without the check it copies that 0 onto the content, the
    -- content is then no longer "unset" - 0 is still <= 1 - and no further size change
    -- arrives to correct it. Rows anchored to the content's two top corners come out
    -- zero-wide, which still *draws*, because a FontString does not clip to its parent,
    -- but a zero-wide Button has no hit rectangle: a list you can read and cannot click.
    -- Every list here also sets an explicit content width at its call site, which is the
    -- primary mechanism; this stays a backstop for the next one that does not.
    scroll:SetScript("OnSizeChanged", function(self)
        local w = self:GetWidth() or 0
        if w > 1 and (self.content:GetWidth() or 0) <= 1 then
            self.content:SetWidth(w)
        end
        if self.UpdateBar then self:UpdateBar() end
    end)

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local viewH    = self:GetHeight() or 1
        local maxScrol = math.max(0, (content:GetHeight() or 1) - viewH)
        local new = math.max(0, math.min(maxScrol, self:GetVerticalScroll() - delta * 34))
        self:SetVerticalScroll(new)
        self:UpdateBar()
    end)

    return scroll
end

--------------------------------------------------------------------------------
-- Media picker
--
-- A scrolling list, not a cycling button. The font control used to step through the
-- list one press at a time, which is fine for four options and unusable for the
-- hundred-odd a LibSharedMedia user has - there is no way to see what is available,
-- and reaching the end means clicking past everything in front of it.
--
-- Every name is drawn IN ITS OWN FACE, because a font list written in one font tells
-- you nothing about any of them.
--
-- Ported from nugsBuffAlert, which already had this. The behaviour it brings with it
-- was worked out the hard way and is the same in every nugs window: closes on a click
-- away, closes on Escape without also closing the window behind it, opens upwards
-- when there is no room below, and never outlives the panel that owns it.
--------------------------------------------------------------------------------

local POPUP_BG = { 0.06, 0.07, 0.09, 0.97 }

local function PopupChrome(frame)
    Backdrop(frame, POPUP_BG, 1)
    for _, p in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
                         { "TOPLEFT", "BOTTOMLEFT", "v" }, { "TOPRIGHT", "BOTTOMRIGHT", "v" } }) do
        local edge = frame:CreateTexture(nil, "OVERLAY")
        edge:SetPoint(p[1]); edge:SetPoint(p[2])
        if p[3] == "h" then edge:SetHeight(1) else edge:SetWidth(1) end
        edge:SetColorTexture(0.35, 0.72, 1.00, 0.55)
    end
end

-- Shared behaviour for every floating list: closes when you click away from it,
-- closes on Escape, and never outlives the window it belongs to.
--
-- There is no "clicked anywhere" event, so the outside click is caught by a full
-- screen button underneath the popup, shown and hidden with it. It swallows the click
-- that dismisses - first click closes, second one acts - which is how every dropdown
-- in the game behaves, Blizzard's included.
-- Every click-catcher ever made, so they can be checked and cleared as a set.
--
-- Each is a full-screen, invisible, mouse-enabled button at FULLSCREEN_DIALOG. One
-- left shown swallows every click on the screen including the title bar of the
-- window it belongs to, and there is nothing to see because it is invisible. The
-- OnUpdate below hides each one on its own; this list is what lets the drag check
-- name it if that ever fails.
local catchers = {}

-- Listen for Escape, but never at the price of the keyboard. A frame that listens
-- without passing keys on swallows all of them, and passing them on cannot be switched
-- on in combat - so one first built mid-fight stays deaf until it is next opened.
local function ListenForKeys(frame)
    local function listen()
        if frame.nugsListening or InCombatLockdown() then return end
        frame.nugsListening = true
        frame:SetPropagateKeyboardInput(true)
        frame:EnableKeyboard(true)
    end
    frame:EnableKeyboard(false)
    frame:HookScript("OnShow", listen)
    listen()
end

local function AttachPopupBehaviour(popup)
    local catcher = CreateFrame("Button", nil, UIParent)
    catchers[#catchers + 1] = catcher
    catcher:SetAllPoints(UIParent)
    catcher:RegisterForClicks("AnyUp")
    catcher:Hide()
    catcher:SetScript("OnClick", function() popup:Hide() end)

    -- The catcher hides itself the moment its popup is not visible, rather than
    -- relying on the popup's OnHide to do it.
    --
    -- This is a full-screen button at FULLSCREEN_DIALOG strata. If it is ever left up
    -- it swallows EVERY click on the screen - the title bar of the window it belongs
    -- to included - and there is nothing on screen to show why, because it is
    -- invisible. It is parented to UIParent, not to the popup, so the one thing that
    -- would have hidden it for free does not apply: hiding an ancestor of the popup
    -- leaves this behind.
    --
    -- Cheap to run and it removes the whole class of bug rather than the paths
    -- somebody has thought of.
    catcher:SetScript("OnUpdate", function(self)
        if not popup:IsVisible() then self:Hide() end
    end)

    -- Escape closes the list rather than the window behind it. Propagation is left on
    -- for every other key, so this never swallows movement or typing; it is turned off
    -- only for the Escape actually being handled.
    ListenForKeys(popup)
    popup:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" and not InCombatLockdown() then
            SafePropagate(self, false)
            self:Hide()
        else
            SafePropagate(self, true)
        end
    end)

    -- The owner is read back from the popup's own SetPoint rather than passed in, so
    -- this works for every caller without any of them having to remember to say who
    -- owns them. IsVisible is false when any ancestor is hidden, which is exactly the
    -- case being watched for - a popup orphaned by its panel closing underneath it.
    local function WatchOwner(self)
        if self.owner and not self.owner:IsVisible() then self:Hide() end
    end

    popup:HookScript("OnShow", function(self)
        local _, relativeTo = self:GetPoint(1)
        self.owner = relativeTo
        self:SetScript("OnUpdate", WatchOwner)
        catcher:SetFrameStrata(self:GetFrameStrata())
        catcher:SetFrameLevel(110)
        self:SetFrameLevel(120)
        catcher:Show()
    end)
    popup:HookScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)
        SafePropagate(self, true)
        catcher:Hide()
    end)
    -- Frames are born shown, so without this the first opening is not a change and
    -- nothing above runs for it.
    popup:Hide()
    return popup
end

-- Drops down if there is room and opens upwards if there is not. Clamping alone would
-- slide the list over the button that opened it, hiding the thing being changed.
local function PlacePopup(popup, anchorTo)
    popup:ClearAllPoints()
    local below = (anchorTo:GetBottom() or 0) - popup:GetHeight()
    if below < 20 then
        popup:SetPoint("BOTTOMLEFT", anchorTo, "TOPLEFT", 0, 2)
    else
        popup:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, -2)
    end
    popup:Show()
end

local function EnsurePopup(existing, width, height)
    if existing then return existing end
    local popup = CreateFrame("Frame", nil, UIParent)
    popup:SetSize(width, height)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:EnableMouse(true)
    popup:SetClampedToScreen(true)
    PopupChrome(popup)
    popup.scroll = ScrollArea(popup)
    popup.scroll:SetPoint("TOPLEFT", 5, -5)
    popup.scroll:SetPoint("BOTTOMRIGHT", -5, 5)
    popup.rows = {}
    AttachPopupBehaviour(popup)
    return popup
end

-- `style` is handed each row so the font list can draw every name in its own face.
-- `keepOpen` is for the multi-select lists: ticking one of six instance types and
-- having the list shut is six round trips to say one thing.
local function FillPopup(popup, entries, onPick, style, keepOpen)
    local content = popup.scroll.content

    -- A multi-select list is redrawn in place after every tick, so where you were
    -- scrolled to has to survive the redraw.
    --
    -- Without this, ticking a class near the bottom of thirteen throws the list back
    -- to the top and you have to find your place again - and it is worst in the one
    -- list where ticking a row ADDS rows, which is the whole point of that list.
    -- A list that closes when you pick from it still reopens at the top, which is
    -- what you want there.
    local keepAt = keepOpen and popup.scroll:GetVerticalScroll() or 0
    -- Width from the popup's own SetSize, NOT from scroll:GetWidth(). The scroll is
    -- sized by anchors, so on the very first call - the frame having been created
    -- microseconds earlier with no layout pass yet - it measures 0, every row is built
    -- zero-wide, and the list looks empty until you click a second time.
    content:SetWidth(popup:GetWidth() - 10)

    for index, entry in ipairs(entries) do
        local row = popup.rows[index]
        if not row then
            row = CreateFrame("Button", nil, content)
            row:SetHeight(22)
            row:SetPoint("TOPLEFT", 0, -(index - 1) * 22)
            row:SetPoint("TOPRIGHT", 0, -(index - 1) * 22)
            row.stripe = row:CreateTexture(nil, "BACKGROUND")
            row.stripe:SetAllPoints()
            row.stripe:SetColorTexture(1, 1, 1, 0)
            row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.label:SetPoint("LEFT", 6, 0)
            row.label:SetPoint("RIGHT", -6, 0)
            row.label:SetJustifyH("LEFT")
            row.label:SetWordWrap(false)
            row:SetScript("OnEnter", function(self) self.stripe:SetColorTexture(unpack(C.rowB)) end)
            row:SetScript("OnLeave", function(self) self.stripe:SetColorTexture(1, 1, 1, 0) end)
            popup.rows[index] = row
        end

        row.label:SetFontObject("GameFontHighlightSmall")
        row.label:SetText(entry.name)
        if style then style(row, entry) end
        row:SetScript("OnClick", function()
            onPick(entry)
            if not keepOpen then popup:Hide() end
        end)
        row:Show()
    end

    for index = #entries + 1, #popup.rows do popup.rows[index]:Hide() end

    content:SetHeight(math.max(1, #entries * 22))
    -- UpdateBar clamps a scroll that is now past the end, so a list that SHRANK -
    -- untick a class and its specs go with it - needs no arithmetic here.
    popup.scroll:SetVerticalScroll(keepAt)
    popup.scroll:UpdateBar()
end

local fontPopup

-- `sharedToo` puts "the aura's own font" first, for the pieces of text that may have
-- one of their own - which is stored as an empty name.
local function ToggleFontPicker(anchorTo, onPick, sharedToo)
    if fontPopup and fontPopup:IsShown() then fontPopup:Hide() return end
    fontPopup = EnsurePopup(fontPopup, 232, 268)
    local entries = NAU.FontList()
    if sharedToo then
        local all = { { name = "Default (the aura's font)", shared = true } }
        for _, entry in ipairs(entries) do all[#all + 1] = entry end
        entries = all
    end
    FillPopup(fontPopup, entries, function(entry) onPick(entry.shared and "" or entry.name) end,
        function(row, entry)
            if entry.shared then return end
            -- Previewed in the font itself, and named as unavailable rather than
            -- silently drawn in the default face if the file will not load - a name
            -- you can pick that then does not draw is worse than not offering it.
            local ok, applied = pcall(row.label.SetFont, row.label, entry.path, 13, "")
            if not ok or applied == false then
                row.label:SetFontObject("GameFontHighlightSmall")
                row.label:SetText(entry.name .. " |cff888888(unavailable)|r")
            end
        end)
    PlacePopup(fontPopup, anchorTo)
end

-- A real dropdown: the current value on the face, the whole list on click.
--
-- Choice() cycles instead, which is right for two or three options where the next one
-- is always one click away. It is wrong for Unit, which has nine: finding "Boss 3"
-- means clicking six times and watching the label, and you cannot see what is on
-- offer without visiting all of them. Both are kept, because the cycling form is
-- still the better control for a pair of options.
local listPopup

local function ToggleListPicker(anchorTo, entries, onPick)
    if listPopup and listPopup:IsShown() then listPopup:Hide() return end
    -- Tall enough for the longest list this is used for, and no taller: the popup
    -- scrolls, so the only cost of guessing high is empty space under a short list.
    listPopup = EnsurePopup(listPopup, 160, math.min(#entries * 22 + 10, 224))
    -- As wide as the button it drops from, or the longer answers are cut off.
    listPopup:SetSize(math.max(160, anchorTo:GetWidth() or 0), math.min(#entries * 22 + 10, 224))
    FillPopup(listPopup, entries, function(entry) onPick(entry.key) end,
        function(row, entry) row.label:SetText(entry.label) end)
    PlacePopup(listPopup, anchorTo)
end

local function Dropdown(parent, prefix, options, getter, setter)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(ROW_H)

    local function list() return type(options) == "function" and options() or options end
    local function labelFor(key)
        for _, o in ipairs(list()) do
            if o.key == key then return o.label end
        end
        return tostring(key)
    end

    local btn
    btn = Button(holder, "", 100, ROW_H, function()
        ToggleListPicker(btn, list(), function(key)
            setter(key)
            Apply()
            NAU.RefreshOptions()
        end)
    end)
    btn:MarkAsDropdown()
    btn:SetPoint("LEFT", 0, 0)
    btn:SetPoint("RIGHT", 0, 0)

    holder.Refresh = function()
        btn:SetLabel(prefix .. ": " .. labelFor(getter()))
    end
    sink[#sink + 1] = holder
    return holder
end

-- The set version of Dropdown, for load conditions whose answer is "any of these"
-- rather than one of them: three instance types, two classes, four difficulties.
--
-- Checkboxes in a row were the obvious alternative and were tried first for the spec
-- filter. They do not survive thirteen classes, and six instance types already
-- outgrow the column. A list you open, tick and close costs one more click and
-- reads at a glance from the closed button, which is where it spends its life.
--
-- Empty means ANY, everywhere - the same convention the spec filter has always used.
-- So the face reads "Any" rather than "None" when nothing is ticked, because that is
-- what it does: no filter, not a filter that excludes everything.
local multiPopup

local function ToggleMultiPicker(anchorTo, entries, isSet, onToggle)
    if multiPopup and multiPopup:IsShown() then multiPopup:Hide() return end

    -- `entries` may be a FUNCTION, and if it is, it is called again on every redraw
    -- rather than once when the list opens.
    --
    -- That is what lets a list change shape as you tick things: the class rows grow
    -- their specs underneath them the moment the class goes on. Reading it once meant
    -- the popup held a snapshot from before the click, so the specs only appeared if
    -- you closed the list and opened it again - which reads as the option not working.
    local function Rows() return type(entries) == "function" and entries() or entries end

    multiPopup = EnsurePopup(multiPopup, 176, 224)

    local Fill
    Fill = function()
        local rows = Rows()
        -- Re-measured, because a list that grows rows has to grow with them. Capped
        -- at the same 224 as before, past which it scrolls.
        multiPopup:SetHeight(math.min(#rows * 22 + 10, 224))
        FillPopup(multiPopup, rows,
            function(entry)
                onToggle(entry.key)
                Apply()
                -- Redrawn in place rather than closed: the tick that was just put in
                -- has to appear, and the next one is usually one row away.
                Fill()
                NAU.RefreshOptions()
            end,
            function(row, entry)
                local on = isSet(entry.key)
                -- `entry.indent` makes a row a child of the one above it, which is
                -- how the specs of a class sit under it in the same list rather than
                -- in a second dropdown that has to be kept in step by hand.
                row.label:SetText((entry.indent and "      " or "")
                    .. (on and "|cff80ff80x|r  " or "|cff555555-|r  ") .. entry.label)
            end,
            true)
    end
    Fill()
    PlacePopup(multiPopup, anchorTo)
end

-- `faceText` overrides what the closed button says.
--
-- Counting ticks is the right summary for a flat list and the wrong one for a nested
-- one: with specs listed under their classes, "4 selected" counts two classes and two
-- specs together and describes neither. A list that nests knows how to say what it is.
local function MultiPicker(parent, prefix, entries, isSet, onToggle, faceText)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(ROW_H)

    local function list() return type(entries) == "function" and entries() or entries end

    local btn
    -- `list`, not `list()`. The picker re-reads it after every tick, which is what
    -- lets a nested list grow its children in place.
    btn = Button(holder, "", 100, ROW_H, function()
        ToggleMultiPicker(btn, list, isSet, onToggle)
    end)
    btn:MarkAsDropdown()
    btn:SetPoint("LEFT", 0, 0)
    btn:SetPoint("RIGHT", 0, 0)

    holder.Refresh = function()
        if faceText then
            btn:SetLabel(prefix .. ": " .. faceText())
            return
        end
        local picked = {}
        for _, e in ipairs(list()) do
            if isSet(e.key) then picked[#picked + 1] = e.label end
        end
        local text
        if #picked == 0 then
            text = "|cff888888Any|r"
        elseif #picked <= 2 then
            text = table.concat(picked, ", ")
        else
            text = #picked .. " selected"
        end
        btn:SetLabel(prefix .. ": " .. text)
    end
    sink[#sink + 1] = holder
    return holder
end

-- A button that reads "Font: Friz Quadrata TT" and opens the list.
local function MediaButton(parent, prefix, getter, onOpen)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(ROW_H)

    local btn
    -- The font and texture pickers open a list too, so they wear the same chevron.
    btn = Button(holder, "", 100, ROW_H, function() onOpen(btn) end)
    btn:MarkAsDropdown()
    btn:SetPoint("LEFT", 0, 0)
    btn:SetPoint("RIGHT", 0, 0)

    holder.Refresh = function()
        local v = getter()
        if v == nil or v == "" then v = "none" end
        btn:SetLabel(prefix .. ": " .. tostring(v))
    end
    sink[#sink + 1] = holder
    return holder
end

--------------------------------------------------------------------------------
-- Column layout
-- Widgets declare when they are relevant (`show`), and the column re-flows around
-- whatever is hidden. That is what lets one panel serve a group driven by tokens
-- and a group driven by a spell list without leaving holes where the other one's
-- controls would have been.
--------------------------------------------------------------------------------

local function NewColumn(parent, xOffset, width)
    local col = { parent = parent, x = xOffset, width = width, items = {} }

    function col:Add(region, height, show, indent)
        local isText = region.GetObjectType and region:GetObjectType() == "FontString"
        self.items[#self.items + 1] = {
            region = region, h = height, show = show,
            indent = indent or 0, stretch = not isText,
        }
        return region
    end

    -- The leading gap carries the section's own visibility, so a section that does
    -- not apply leaves no hole where it would have been.
    function col:Header(text, show)
        self:Gap(6, show)
        return self:Add(SectionHeader(self.parent, text), 22, show)
    end

    -- `text` may be a FUNCTION, re-read on every refresh, for a hint that describes
    -- what is currently selected rather than every possibility at once.
    function col:Hint(text, show)
        local dynamic = type(text) == "function"
        local initial = dynamic and (text() or "") or text

        local fs = Label(self.parent, initial, "GameFontDisableSmall", C.faint)
        fs:SetWordWrap(true)

        if dynamic then
            fs.Refresh = function() fs:SetText(text() or "") end
            sink[#sink + 1] = fs
        end

        -- The newline count is a FLOOR, not the height. These wrap, so a line long
        -- enough to need two rows took two and was given room for one, and whatever
        -- came next was drawn on top of it. Layout measures the real height once the
        -- width is known, which is the only moment a wrapping font string can answer -
        -- and it is also what lets a dynamic hint change length safely.
        local _, lines = initial:gsub("\n", "")
        self:Add(fs, 16 + lines * 12, show)
        self.items[#self.items].measure = true
        return fs
    end

    function col:Gap(h, show)
        self.items[#self.items + 1] = { h = h, show = show }
    end

    function col:Layout()
        local y = 0
        for _, item in ipairs(self.items) do
            local visible = (not item.show) or item.show()
            if item.region then
                if visible then
                    item.region:Show()
                    item.region:ClearAllPoints()
                    item.region:SetPoint("TOPLEFT", self.parent, "TOPLEFT",
                        self.x + item.indent, -y)
                    if item.stretch then
                        item.region:SetPoint("TOPRIGHT", self.parent, "TOPLEFT",
                            self.x + self.width, -y)
                    else
                        item.region:SetWidth(self.width - item.indent)
                    end
                    -- Asked AFTER the width is applied, which is the only point at
                    -- which a wrapping font string knows how tall it is.
                    local h = item.h
                    if item.measure then
                        local measured = item.region:GetStringHeight()
                        if measured and measured > 0 then h = math.max(h, measured + 6) end
                    end
                    y = y + h
                else
                    item.region:Hide()
                end
            elseif visible then
                y = y + item.h
            end
        end
        return y
    end

    return col
end

--------------------------------------------------------------------------------
-- Group list
--------------------------------------------------------------------------------

local function SelectGroup(id)
    -- Finish what is being typed while it still belongs to the aura it was typed on.
    local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if focus then focus:ClearFocus() end
    selectedID = id
    if NAU.char then NAU.char.lastGroup = id end
    RebuildGroupList()
    NAU.RefreshOptions()
end

-- The aura being dragged, while a drag is in progress. Module scope rather than a
-- field on the row, because the drop lands on a DIFFERENT row from the one that
-- started it and the two need somewhere shared to meet.
local draggingID

-- Which list row the cursor is over.
--
-- The drop is resolved here, from the SOURCE row's OnDragStop, rather than by giving
-- every row an OnReceiveDrag. OnReceiveDrag is built for the cursor carrying
-- something the client knows about - an item, a spell, a macro - and a plain frame
-- drag puts nothing there; whether it fires at all is not a thing to build a feature
-- on. Asking what is under the mouse always works.
--
-- Returns the group id under the cursor, and whether the cursor is over a section
-- header - which is the gesture for taking an aura out of its container.
local function RowUnderCursor()
    -- GetMouseFocus was replaced by GetMouseFoci in 11.0, which returns a LIST
    -- because several frames can be under the cursor at once. Both are handled: the
    -- old one is still present on this build and there is no reason to guess which
    -- a future one keeps.
    local foci
    if GetMouseFoci then
        foci = GetMouseFoci()
    elseif GetMouseFocus then
        foci = { GetMouseFocus() }
    end

    for _, frame in ipairs(foci or {}) do
        -- Up through the parents, so the eye button and the row's own regions all
        -- resolve to the row they belong to.
        local f = frame
        local guard = 0
        while f and guard < 12 do
            if f.isSectionHead then return nil, true end
            if f.groupID then return f.groupID, false end
            f = f.GetParent and f:GetParent() or nil
            guard = guard + 1
        end
    end
    return nil, false
end

RebuildGroupList = function()
    if not groupList then return end
    local db = NAU.db
    local content = groupList.content
    groupList.rows = groupList.rows or {}

    groupList.heads = groupList.heads or {}

    -- Split into what is live right now and what is not.
    --
    -- Both headers are always drawn, even when one side is empty. They were
    -- conditional, which read as tidier and was worse: "is this thing actually on"
    -- is the question the list exists to answer, and an answer that only appears
    -- once something is already wrong is not one you can rely on. An empty
    -- "Not loaded" is itself the answer.
    --
    -- Order is preserved within each section rather than resorted, because the order
    -- array is something the player arranged and a list that reshuffles itself when
    -- you change spec is worse than one that is merely grouped.
    --
    -- Entries are {id, depth}: a container is followed by its auras, indented, and a
    -- container's children are never in the other section from it - GroupLoads makes
    -- a child inherit its parent's answer, so the pair cannot be split.
    local loaded, unloaded = {}, {}
    local collapsed = NAU.char.collapsed or {}

    for _, id in ipairs(db.groupOrder) do
        local g = db.groups[id]
        -- Top level: no parent, or a parent that has been deleted out from under it.
        -- The second case should not happen - DeleteGroup frees its children - but an
        -- aura that is in the table and in no list at all is invisible and unfixable
        -- from this window, which is much worse than one that shows up loose.
        if g and not (g.parent and db.groups[g.parent]) then
            -- Disabled counts as NOT loaded. It is the bluntest reason a thing is
            -- not running, and leaving it under "Loaded" made that heading answer a
            -- narrower question than the one it looks like it answers.
            local into = (g.enabled and NAU.GroupLoads(g)) and loaded or unloaded
            into[#into + 1] = { id = id, depth = 0 }
            if NAU.IsContainer(g) and not collapsed[id] then
                for _, childID in ipairs(NAU.ChildrenOf(id)) do
                    into[#into + 1] = { id = childID, depth = 1 }
                end
            end
        end
    end

    local sections = {
        { key = "loaded",   label = "Loaded",     ids = loaded   },
        { key = "unloaded", label = "Not loaded", ids = unloaded },
    }

    local y, rowIndex, headIndex = 0, 0, 0

    for _, section in ipairs(sections) do
        do
            headIndex = headIndex + 1
            local head = groupList.heads[headIndex]
            if not head then
                head = CreateFrame("Button", nil, content)
                head:SetHeight(24)
                -- Bigger and bolder than the rows under it. This is the one line in
                -- the window that answers "is this thing actually running", and at
                -- the same weight as everything else it read as another row.
                head.fs = Label(head, "", "GameFontNormal", C.faint)
                head.fs:SetPoint("LEFT", 8, 0)
                groupList.heads[headIndex] = head
            end

            local sectionCollapsed = NAU.char.collapsed and NAU.char.collapsed[section.key]
            -- Green for loaded, red for not. Colour is doing the work here, so the
            -- count stays grey - three coloured things in one line and none of them
            -- means anything.
            head.fs:SetTextColor(unpack(section.key == "loaded"
                and { 0.45, 0.85, 0.45 } or { 0.90, 0.42, 0.42 }))
            head.fs:SetText(("%s %s  |cff777777%d|r")
                :format(sectionCollapsed and "+" or "-", section.label, #section.ids))
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", 0, -y)
            head:SetPoint("TOPRIGHT", 0, -y)
            head:SetScript("OnClick", function()
                NAU.char.collapsed = NAU.char.collapsed or {}
                NAU.char.collapsed[section.key] = not sectionCollapsed or nil
                RebuildGroupList()
            end)
            -- Marks this as a drop target meaning "out of any container". Read by
            -- RowUnderCursor; without a way back to the top level, dragging would be
            -- a one-way trip.
            head.isSectionHead = true
            head:Show()
            y = y + 26

            if sectionCollapsed then section.ids = {} end
        end

    for _, entry in ipairs(section.ids) do
        local id = entry.id
        local g = db.groups[id]
        local isContainer = NAU.IsContainer(g)
        rowIndex = rowIndex + 1
        local i = rowIndex
        local row = groupList.rows[i]
        if not row then
            row = CreateFrame("Button", nil, content)
            row:SetHeight(30)
            Backdrop(row, C.rowA, nil)

            -- The aura's OWN icon, so a row is recognisable without being read.
            -- Containers get a twisty in the same place instead: the two are never
            -- on the same row, so they can share the slot.
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(20, 20)
            row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

            row.twisty = Label(row, "", "GameFontNormalSmall", C.faint)

            row.name = Label(row, "", "GameFontHighlightSmall")
            row.sub = Label(row, "", "GameFontDisableSmall", C.faint)

            row.mark = row:CreateTexture(nil, "OVERLAY")
            row.mark:SetSize(3, 22)
            row.mark:SetPoint("LEFT", 0, 0)
            row.mark:SetColorTexture(unpack(C.accent))

            -- The eye. Its own button rather than a modifier-click, because it is a
            -- thing you reach for repeatedly while arranging and a hidden gesture is
            -- not something anybody discovers.
            row.eye = CreateFrame("Button", nil, row)
            row.eye:SetSize(20, 20)
            row.eye:SetPoint("RIGHT", -4, 0)
            -- Blizzard's own indicator dots rather than a glyph. There is no eye in
            -- the shipped art and a letter standing in for one reads as a typo; a lit
            -- dot against a dark one says on/off without needing to be named.
            row.eye.tex = row.eye:CreateTexture(nil, "OVERLAY")
            row.eye.tex:SetSize(14, 14)
            row.eye.tex:SetPoint("CENTER")
            row.eye:SetScript("OnClick", function(self)
                local grp = NAU.db.groups[self.groupID]
                if not grp then return end
                grp.previewOff = (not grp.previewOff) or nil
                -- Touch, not Rebuild: this changes what is drawn, never what exists.
                -- Called with a dot because Display.Touch is a plain function on the
                -- table, not a method - a colon here would pass Display as the unit.
                NAU.Display.Touch(nil)
                RebuildGroupList()
            end)
            row.eye:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine("Show while placing")
                GameTooltip:AddLine("Whether this appears on screen while the groups "
                    .. "are unlocked. It does not switch the aura on or off.",
                    1, 1, 1, true)
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Turns itself off when you disable something. "
                    .. "Turn it back on to position an aura that is disabled, or that "
                    .. "does not load on this spec.", 0.55, 0.82, 1.0, true)
                GameTooltip:Show()
            end)
            row.eye:SetScript("OnLeave", function() GameTooltip:Hide() end)

            -- Left only. The row is also a drag handle, and taking a second button
            -- meant a press that could restructure the list arriving on a frame that
            -- was in the middle of being one.
            row:RegisterForClicks("LeftButtonUp")

            -- Drag to move an aura into a container, or onto a header to take it out.
            -- RegisterForDrag rather than tracking mouse buttons by hand, so the
            -- client decides what counts as a drag and a click still clicks.
            row:RegisterForDrag("LeftButton")

            -- A row hidden mid-drag never delivers OnDragStop either, and the id it
            -- was carrying would stay set - so the next click on the list would move
            -- something nobody asked to move. Rows are hidden on every rebuild, which
            -- a drag itself triggers.
            row:HookScript("OnHide", function()
                if draggingID then
                    draggingID = nil
                end
            end)
            row:SetScript("OnDragStart", function(self)
                local grp = NAU.db.groups[self.groupID]
                -- Containers do not go inside anything - one level only - so there is
                -- nowhere for a drag of one to land.
                if grp and not NAU.IsContainer(grp) then
                    draggingID = self.groupID
                    RebuildGroupList()
                end
            end)
            row:SetScript("OnDragStop", function()
                local moving = draggingID
                -- Cleared FIRST, on every path. A drop into empty space has to end
                -- the drag as surely as a drop on a row does, or the list is left
                -- highlighted and the next click moves something.
                draggingID = nil
                if not moving then return end

                local overID, overHeader = RowUnderCursor()
                local into
                if overHeader then
                    into = nil                       -- out to the top level
                elseif overID then
                    local target = NAU.db.groups[overID]
                    -- Onto a container: go in. Onto an aura: join whatever that aura
                    -- is in, which for a top-level one means coming out. Dropping an
                    -- aura on itself is a no-op rather than an error.
                    into = NAU.IsContainer(target) and overID or (target and target.parent)
                    if overID == moving then into = NAU.db.groups[moving].parent end
                else
                    RebuildGroupList()
                    return                           -- released off the list entirely
                end

                NAU.SetParent(moving, into)
                NAU.Display:Rebuild()
                RebuildGroupList()
            end)
            groupList.rows[i] = row
        end

        row.groupID = id
        row.eye.groupID = id
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", 0, -y)

        local indent = 8 + entry.depth * 14
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", indent, 0)
        row.twisty:ClearAllPoints()
        row.twisty:SetPoint("LEFT", indent + 4, 0)
        row.name:ClearAllPoints()
        row.name:SetPoint("TOPLEFT", indent + 26, -4)
        row.name:SetPoint("RIGHT", -26, 0)
        row.sub:ClearAllPoints()
        row.sub:SetPoint("BOTTOMLEFT", indent + 26, 4)

        row.name:SetText(g.name)
        -- Dimmed when it is not live, for the same reason a disabled group is: the
        -- list should say which of these are actually doing something without being
        -- read word by word.
        local live = g.enabled and NAU.GroupLoads(g)
        row.name:SetTextColor(unpack((g.enabled and live) and C.text or C.faint))

        if isContainer then
            local kids = #NAU.ChildrenOf(id)
            row.icon:Hide()
            row.twisty:Show()
            row.twisty:SetText(collapsed[id] and "+" or "-")
            row.sub:SetText(("|cff666666group of %d|r"):format(kids))
        else
            row.twisty:Hide()
            -- The first of the aura's own spells. Nil for a category group, which has
            -- no named spell to draw - what it matches is decided by the game when an
            -- aura lands and cannot be known in advance.
            local icons = NAU.PreviewIcons and NAU.PreviewIcons(g)
            local tex = icons and icons[1]
            row.icon:SetShown(tex ~= nil)
            if tex then row.icon:SetTexture(tex) end
            row.icon:SetDesaturated(not (g.enabled and live))
            -- Says what the aura watches AND how it is drawn, because those are now
            -- two independent choices and the name alone answers neither.
            local kinds = {}
            for _, k in ipairs(NAU.ActiveKinds(g)) do
                kinds[#kinds + 1] = (k == "HARMFUL") and "debuffs" or "buffs"
            end
            local mode = NAU.DisplayMode(g)
            row.sub:SetText(string.format("%s  |cff666666%s%s  -  %s|r", g.unit,
                g.mineOnly and "mine " or "",
                table.concat(kinds, "+"),
                mode == "bar" and "bar"
                    or (g.display and g.display.text and g.display.icon) and "icon+text"
                    or mode))
        end

        row.eye:SetShown(not isContainer)
        row.eye.tex:SetTexture(g.previewOff
            and "Interface\\COMMON\\Indicator-Gray"
            or  "Interface\\COMMON\\Indicator-Green")

        row.mark:SetShown(id == selectedID)
        -- The row being dragged is lit, so it is obvious what is in flight when the
        -- list is long enough that the cursor and the source are far apart.
        local bg = (id == draggingID) and C.accent
                   or (id == selectedID and C.rowB or C.rowA)
        row.bgTex:SetColorTexture(bg[1], bg[2], bg[3], (id == draggingID) and 0.35 or (bg[4] or 1))

        row:SetScript("OnClick", function(self, button)
            -- RIGHT-CLICK TO DISABLE IS GONE.
            --
            -- It moved a row between sections while the mouse was down on it, which
            -- means the frame under the cursor was re-anchored, re-indexed and
            -- sometimes hidden mid-click. That is the shape of the drag bug that keeps
            -- coming back: a frame hidden between a press and its release never
            -- delivers the release, and whatever state that press started is left on.
            --
            -- It was also a hidden gesture that changed a setting. Enabled has a
            -- checkbox on the Load tab and the eye is right here on the row; neither
            -- of those needs somebody to guess that a right-click does something.
            if NAU.IsContainer(NAU.db.groups[self.groupID])
                   and self.groupID == selectedID then
                -- A second click on an already-selected container folds it. Clicking
                -- it the first time selects it, which is what you wanted if you came
                -- to edit it; folding on the way in would fight that.
                NAU.char.collapsed = NAU.char.collapsed or {}
                NAU.char.collapsed[self.groupID] = not NAU.char.collapsed[self.groupID] or nil
            end
            SelectGroup(self.groupID)
        end)
        row:Show()

        y = y + 31
    end
    end

    for i = rowIndex + 1, #groupList.rows do
        groupList.rows[i]:Hide()
    end
    for i = headIndex + 1, #groupList.heads do
        groupList.heads[i]:Hide()
    end

    content:SetHeight(math.max(1, y))
    groupList:UpdateBar()
end

--------------------------------------------------------------------------------
-- Panels
--------------------------------------------------------------------------------

-- Ordered as the questions are actually asked: which unit, which auras on it, where
-- they sit, what they look like, and when the whole thing is active at all.
--
-- Load is last and separate because it is the only tab that can switch a group off
-- entirely, and because it is the answer to a different question from the other
-- four - WeakAuras keeps it on its own tab for the same reason.
-- `label` is what the tab reads when nothing better applies. `labels` makes it change
-- with the group in front of you.
--
-- The second tab holds the settings for however this aura is DRAWN, and what that
-- means depends entirely on the mode picked on the first tab. Calling it "Icon" while
-- it holds bar width and bar colour would be a label that is wrong exactly when
-- somebody most needs it to be right - so it says Icon, Text or Bar, and Display when
-- more than one is on.
--
-- Its width is fixed to the widest of those, so picking a mode does not shove every
-- tab after it sideways.
local TABS = {
    { key = "filter",  label = "What to show" },
    { key = "display", label = "Icon", widest = "Display" },
    { key = "spells",  label = "Spells"       },
    { key = "layout",  label = "Layout"       },
    { key = "look",    label = "Look"         },
    { key = "load",    label = "Load"         },
}

-- What the second tab calls itself right now.
local function DisplayTabLabel(g)
    if not (g and g.display) or (NAU.IsContainer and NAU.IsContainer(g)) then return "Icon" end
    local mode = NAU.DisplayMode(g)
    if mode == "text" then return "Text" end
    if mode == "bar"  then return "Bar"  end
    return "Icon"
end

-- The drop shadow rows for one text element. Four controls, identical for the
-- countdown, the stack count and the label, so they are built once rather than typed
-- out three times and drifting apart.
--
-- The colour and the offsets are hidden until the shadow is on: with it off they are
-- three controls that change nothing you can see.
local function ShadowRows(col, content, prefix, applies)
    local function On()
        local g = G()
        return applies() and g and g[prefix .. "Shadow"] and true or false
    end

    col:Add(Check(content, "Drop shadow",
        function() return G() and G()[prefix .. "Shadow"] end,
        function(v) G()[prefix .. "Shadow"] = v and true or false
                    NAU.Display:Rebuild()
                    NAU.RefreshOptions() end,
        "A copy of the text drawn behind it, offset. Reads over a bright background where an outline alone does not."),
        ROW_H, applies)

    col:Add(Swatch(content, "Shadow colour",
        function() return G() and G()[prefix .. "ShadowColor"] end, true), ROW_H, On)

    col:Add(Slider(content, "Shadow across (x)", -20, 20, 1,
        function() return G() and G()[prefix .. "ShadowX"] or 0 end,
        function(v) G()[prefix .. "ShadowX"] = v; NAU.Display:Rebuild() end,
        "%d px", true), 42, On)

    col:Add(Slider(content, "Shadow up (y)", -20, 20, 1,
        function() return G() and G()[prefix .. "ShadowY"] or 0 end,
        function(v) G()[prefix .. "ShadowY"] = v; NAU.Display:Rebuild() end,
        "%d px", true), 42, On)
end

-- The largest size a control should offer for one element: the range it was designed
-- for, or the font file's own limit, whichever is smaller.
--
-- Per FONT, not a constant, which is why it is a function the slider calls rather than
-- a number passed once. Switching to a face that stops at 90 has to move the slider's
-- end, or the last third of it does nothing and looks broken - which is how this was
-- reported in the first place.
local function FontCap(hardMax, prefix)
    return function()
        local g = G()
        if not g then return hardMax end
        local face = prefix and g[prefix .. "Font"]
        if face == nil or face == "" then face = g.font end
        return math.min(hardMax, NAU.MaxFontSize(NAU.FontPath(face)))
    end
end

local BUILDERS = {}

function BUILDERS.filter(p)
    sink = p.widgets
    local content = p.content
    local L = NewColumn(content, 0, COL_W)
    local R = NewColumn(content, COL_W + COL_GAP, COL_W)
    p.cols = { L, R }

    ------------------------------------------------------------------ left column
    -- Named for what is selected. A container and an aura are different things and
    -- the header is the cheapest place to say which one you are looking at.
    --
    -- "(s)" because one aura here is not one icon on screen: a spell list draws a row
    -- of them and a category draws whatever the game matches. Players arriving from
    -- WeakAuras expect one aura to mean one thing, and the plural is the cheapest
    -- place to say otherwise - before they make eight of these to get eight icons.
    L:Header(function()
        return NAU.IsContainer(G()) and "Group name" or "Aura name(s)"
    end)

    local nameBox = EditBox(content, 22, function(text)
        local g = G()
        if g and text ~= "" then
            g.name = text
            Apply()
            RebuildGroupList()
        end
        NAU.RefreshOptions()
    end)
    nameBox.Refresh = function()
        local g = G()
        if g and not nameBox:HasFocus() then nameBox:SetText(g.name) end
    end
    sink[#sink + 1] = nameBox
    L:Add(nameBox, 26)

    -- Enabled has moved to the Load tab. It is the first and bluntest of the load
    -- conditions - off means never, whatever the other ten say - and it was the one
    -- of them left behind on this tab, which is the arrangement that made the old
    -- "What to show" hard to read in the first place.
    --
    -- A one-line pointer to where the rest of that question is answered.
    local loadFS = Label(content, "", "GameFontDisableSmall", C.faint)
    loadFS.Refresh = function()
        local g = G()
        if not g then loadFS:SetText("") return end
        -- Disabled is said first and said loudly. It outranks every condition and it
        -- is the likeliest reason something is not on screen.
        if not g.enabled then
            loadFS:SetText("|cffff8080Disabled|r on the Load tab.")
            return
        end
        loadFS:SetText(NAU.HasLoadConditions(g)
            and ("|cffffd479Load conditions are set|r - see the Load tab.")
            or  ("Loads always. Set conditions on the |cffffd479Load|r tab."))
    end
    sink[#sink + 1] = loadFS
    L:Add(loadFS, 18)

    -- The typed answer to "which group is this in". Dragging in the list is the
    -- quicker gesture and is the one most people will use, but it is a gesture -
    -- it cannot be seen, and in a long list it is a drag past things you did not
    -- mean to touch. This says where the aura is and moves it in two clicks.
    --
    -- Hidden on a container, which cannot go inside anything: one level only.
    local function IsAura() local g = G() return g and not NAU.IsContainer(g) end

    -- Its own heading. It sat directly under the name box with nothing to separate
    -- them, so it read as part of naming the aura rather than as the thing that
    -- decides where it lives.
    L:Header("Group", IsAura)

    L:Add(Dropdown(content, "In group",
        function()
            local out = { { key = "", label = "|cff888888Not in a group|r" } }
            for _, entry in ipairs(NAU.Containers()) do out[#out + 1] = entry end
            return out
        end,
        function() local g = G() return (g and g.parent) or "" end,
        function(v)
            NAU.SetParent(selectedID, v ~= "" and v or nil)
            NAU.Display:Rebuild()
            RebuildGroupList()
        end), 26, IsAura)

    L:Hint("Or drag it onto a group in the list. Dropping it on a |cffffd479Loaded|r or\n" ..
           "|cffffd479Not loaded|r header takes it back out.", IsAura)

    -- A container has no unit, no filter and no sorting - its auras have their own.
    -- The controls are hidden rather than greyed, because a greyed row still reads
    -- as a setting this thing has and merely cannot reach.
    L:Hint("This is a |cffffd479group|r. It holds auras and moves them together; what each\n" ..
           "one shows is set on the aura itself.\n\n" ..
           "Drag auras onto it in the list, or use |cffffd479In group|r on the aura. Its\n" ..
           "arrangement - which way it grows and how far apart - is on the\n" ..
           "|cffffd479Layout|r tab.",
        function() local g = G() return g and NAU.IsContainer(g) end)

    ----------------------------------------------------------------- display mode
    L:Header("Show as", IsAura)

    -- ONE choice, not three checkboxes.
    --
    -- Icon and text used to combine and the pair never looked right: a square icon
    -- with the name beside it, needing its own geometry in every path that draws
    -- anything. Three boxes also invited a state with all of them off, which is a
    -- group that loads, watches its unit and shows nothing.
    --
    -- The rule still lives in NAU.SetDisplay rather than here, because a profile
    -- string or an older saved variable can arrive in a state this control would not
    -- have allowed, and it has to hold for those too.
    L:Add(Dropdown(content, "Show as", NAU.DISPLAY_MODES,
        function() return NAU.DisplayMode(G()) end,
        function(v)
            NAU.SetDisplay(G(), v, true)
            -- Rebuild, not Apply. Which regions exist and which of them the engine is
            -- handed are decided when a button is created, so this needs new buttons
            -- rather than restyled ones.
            NAU.Display:Rebuild()
            NAU.RefreshOptions()
        end), 26, IsAura)

    L:Hint(function()
        for _, m in ipairs(NAU.DISPLAY_MODES) do
            if m.key == NAU.DisplayMode(G()) then return "|cff888888" .. m.hint .. "|r" end
        end
        return ""
    end, IsAura)

    -- The sizes each mode uses are on the tab named after the mode, not here. This
    -- question is "how is it drawn"; "how wide is the bar" is an answer to a different
    -- one, and having both here put three sliders under a checkbox on the tab people
    -- open first.

    ---------------------------------------------------------------------- source
    L:Header("Aura source", IsAura)

    -- The first question, above the unit, because it decides whether a unit is even
    -- the right question. Watching a spell's cooldown is not an aura on anybody.
    L:Add(Dropdown(content, "Watch",
        { { key = "auras",    label = "Buffs and debuffs on a unit" },
          { key = "cooldown", label = "My own spell cooldowns"      },
          { key = "items",    label = "Trinkets and consumables"    } },
        function() return G() and (G().watch or "auras") end,
        function(v)
            G().watch = v
            -- Rebuild: this changes which events are registered and whether an aura
            -- container is built at all.
            NAU.Display:Rebuild()
            RebuildGroupList()
            NAU.RefreshOptions()
        end), 26, IsAura)

    local function IsCooldown() local g = G()
        return g and not NAU.IsContainer(g) and g.watch == "cooldown" end
    local function IsItems() local g = G()
        return g and not NAU.IsContainer(g) and g.watch == "items" end
    local function IsAuraWatch() local g = G()
        return g and not NAU.IsContainer(g)
               and g.watch ~= "cooldown" and g.watch ~= "items" end

    -- Said here, at the moment of choosing it, because "why is my aura not showing"
    -- for a cooldown group is almost always "it is looking for a buff".
    L:Hint("Lists the spells you name on the |cffffd479Spells|r tab and shows whether each\n" ..
           "is ready. The sweep runs while it is on cooldown.\n\n" ..
           "|cffffd479No unit, no buffs, no categories|r - this asks your spellbook, not a\n" ..
           "target. Put |cffffd479Intercession|r in the list to see when you can cast it.\n\n" ..
           "|cffffd479Only while replaced|r is for procs that are not buffs. List the spell\n" ..
           "you normally press and it stays hidden until a talent turns it into\n" ..
           "something else - then it shows that spell's icon. List |cffffd479Eviscerate|r\n" ..
           "and you get Coup de Grace the moment Escalating Blade caps, with no aura\n" ..
           "involved and nothing the game can withhold mid-fight.",
        IsCooldown)

    L:Add(Dropdown(content, "Show", NAU.CD_SHOW,
        function() return G() and (G().cdShow or "always") end,
        function(v) G().cdShow = v end), 26, IsCooldown)

    L:Add(Check(content, "Grey it out while on cooldown",
        function() return G() and G().cdDesatUsed end,
        function(v) G().cdDesatUsed = v end), ROW_H, IsCooldown)


    L:Add(Check(content, "Dim when I cannot cast it",
        function() return G() and G().cdDimUnusable end,
        function(v) G().cdDimUnusable = v end,
        "Not enough resource, out of range, wrong form. A different look from the "
        .. "cooldown grey, because they are different reasons and you want to tell "
        .. "them apart at a glance."), ROW_H, IsCooldown)

    L:Add(Check(content, "Hide spells this character does not have",
        function() return G() and G().cdKnownOnly end,
        function(v) G().cdKnownOnly = v; NAU.Display:Rebuild() end,
        "Covers abilities granted temporarily and ones a talent has transformed, "
        .. "not just what is in the spellbook."), ROW_H, IsCooldown)

    L:Hint("|cff888888Timer and stacks both work here: the countdown is the time left, and\n" ..
           "stacks are charges. The game withholds the seconds during an encounter, so\n" ..
           "the number is drawn by the cooldown swipe itself in a fight and by the addon\n" ..
           "outside one - never both at once.|r", IsCooldown)

    ------------------------------------------------------------------------ items
    L:Hint("Shows the item's icon, how many you have, and its cooldown when you use\n" ..
           "one - the same thing an action bar button shows.\n\n" ..
           "Pick them on the |cffffd479Spells|r tab, from your bags or by id. Track a\n" ..
           "|cffffd479trinket slot|r rather than a trinket and it follows whatever you have\n" ..
           "equipped, instead of needing to be re-added every gear change.", IsItems)

    L:Add(Check(content, "Show how many I have",
        function() return G() and G().itemCount end,
        function(v) G().itemCount = v end,
        "Counted from your bags. An equipped trinket has no count and gets none."),
        ROW_H, IsItems)

    L:Add(Check(content, "Hide when I have none left",
        function() return G() and G().itemHideEmpty end,
        function(v) G().itemHideEmpty = v end,
        "Off by default: a greyed icon telling you that you are out of healthstones "
        .. "is usually more use than nothing where one used to be."), ROW_H, IsItems)

    L:Add(Check(content, "Grey it out while on cooldown",
        function() return G() and G().cdDesatUsed end,
        function(v) G().cdDesatUsed = v end), ROW_H, IsItems)

    L:Add(Check(content, "Dim when I cannot use it",
        function() return G() and G().cdDimUnusable end,
        function(v) G().cdDimUnusable = v end,
        "In combat, wrong form, on a vehicle - the reasons an item is there but "
        .. "cannot be used. A different look from the cooldown grey."), ROW_H, IsItems)

    L:Add(Dropdown(content, "Unit", NAU.UNITS,
        function() return G() and G().unit end,
        function(v) G().unit = v; NAU.Display:Rebuild() end), 26, IsAuraWatch)

    -- Buffs and debuffs are checkboxes, and both can be on.
    --
    -- Not a dropdown, because "both" is a real answer and a choice cannot express it.
    -- It costs an engine group each: HELPFUL|HARMFUL in one filter string is a
    -- contradiction the client rejects outright, so watching both is two filters.
    for _, entry in ipairs(NAU.KINDS) do
        local key = entry.key
        L:Add(Check(content, entry.label,
            function() local g = G() return g and g.kinds and g.kinds[key] end,
            function(v)
                local g = G()
                if not g then return end
                g.kinds = g.kinds or {}
                -- FALSE, never nil. A removed key is a key CopyDefaults will fill
                -- back in from the defaults on the next login, which is exactly how
                -- unticking Debuffs used to undo itself on every reload.
                g.kinds[key] = v and true or false
                -- Never none. An aura watching neither matches nothing at all, and
                -- the box that got you there would look like it had broken the aura.
                --
                -- Counted rather than asked with next(): every key is present now,
                -- so the table is never empty and next() would always say "fine".
                if not (g.kinds.HARMFUL or g.kinds.HELPFUL) then
                    g.kinds[key == "HARMFUL" and "HELPFUL" or "HARMFUL"] = true
                end
                NAU.SyncKind(g)
                NAU.Display:Rebuild()
                NAU.RefreshOptions()
            end), ROW_H, IsAuraWatch)
    end

    -- A limitation worth stating rather than hiding. A slot is created with one
    -- filter string and a named spell is a buff or a debuff, not both - so on the two
    -- spell-list modes the first type ticked is the one that applies.
    L:Hint("|cffffd479Named spell lists use the first type ticked.|r A slot matches one\n" ..
           "filter, and a spell you named by id is already a buff or a debuff.",
        function()
            local g = G()
            return g and not NAU.IsContainer(g)
                   and g.kinds and g.kinds.HARMFUL and g.kinds.HELPFUL
                   and (g.spellMode == "only" or g.spellMode == "missing")
        end)

    L:Add(Check(content, "Only auras I applied",
        function() return G() and G().mineOnly end,
        function(v) G().mineOnly = v end,
        "Adds the PLAYER filter, which the client evaluates. Works in combat."),
        ROW_H, IsAuraWatch)

    ----------------------------------------------------------------- right column
    -- A spell list is drawn in the order it is typed, so there is nothing to sort.
    local function Sorted() return IsAuraWatch() and NAU.EngineArranged(G()) end

    R:Header("Sorting", Sorted)

    R:Add(Dropdown(content, "Order",
        { { key = "default",    label = "Mine first"      },
          { key = "expiration", label = "Mine, then time" },
          { key = "expiryonly", label = "Time remaining"  },
          { key = "name",       label = "Name"            },
          { key = "unsorted",   label = "As they come"    } },
        function() return G() and (G().sort or "default") end,
        function(v) G().sort = v end), 26, Sorted)

    R:Add(Check(content, "Reverse order",
        function() return G() and G().sortReverse end,
        function(v) G().sortReverse = v end), ROW_H, Sorted)

    R:Hint("Sorting happens in the client. The addon is not allowed to compare\ntwo expiry times itself, so these are the orders that exist.", Sorted)

    R:Gap(8)
    local filterFS = Label(content, "", "GameFontDisableSmall", C.faint)
    filterFS.Refresh = function()
        local g = G()
        if not g or NAU.IsContainer(g) then filterFS:SetText("") return end
        -- One line per kind. A group watching both sends two filters, and showing
        -- only one of them is how a diagnostic starts lying.
        local lines = {}
        for _, kind in ipairs(NAU.ActiveKinds(g)) do
            lines[#lines + 1] = "|cff8cd2ff" .. NAU.BuildFilter(g, kind) .. "|r"
        end
        filterFS:SetText("Filter sent to the client:  " .. table.concat(lines, "\n" .. (" "):rep(26)))
    end
    sink[#sink + 1] = filterFS
    R:Add(filterFS, 30, IsAuraWatch)
end

function BUILDERS.layout(p)
    sink = p.widgets
    local content = p.content
    local L = NewColumn(content, 0, COL_W)
    local R = NewColumn(content, COL_W + COL_GAP, COL_W)
    p.cols = { L, R }

    -- A container arranges whole auras; an aura arranges icons. Growth, spacing and
    -- scale mean the same thing to both and are shown for both. Everything that is
    -- about icons - their size, how many, where the line wraps - is hidden on a
    -- container, which has none.
    local function IsAura()   local g = G() return g and not NAU.IsContainer(g) end
    local function IsGroup()  local g = G() return g and NAU.IsContainer(g) end
    -- The game lines these up itself. Which end the line starts from is ours to say;
    -- wrapping it is not.
    local function ByGame()   local g = G() return g and NAU.EngineArranged(g) end
    local function ByUs()     local g = G() return g and not NAU.EngineArranged(g) end
    local function Wraps()    return IsAura() and ByUs() end

    L:Header("Arrangement")

    L:Add(Choice(content, "Grows", NAU.GROWTH,
        function() return G() and G().growth end,
        function(v) G().growth = v end), 26, ByUs)
    L:Add(Choice(content, "Grows",
        { { key = "RIGHT", label = "Right" }, { key = "LEFT", label = "Left" } },
        function() return G() and (G().growth == "LEFT" and "LEFT" or "RIGHT") end,
        function(v) G().growth = v end), 26, ByGame)
    L:Hint("The game lines up category auras itself, in one row.", ByGame)

    -- Arranging is an ACTION now, not a rule the group enforces.
    --
    -- A group used to lay its auras out in a row and keep them there, which threw
    -- away wherever you had put them the moment they joined. Moving things together
    -- and deciding where they go are different jobs; this is the second one, offered
    -- when you want it.
    L:Hint("A group does not move your auras around - they stay where you put them.\n" ..
           "This is the arrangement |cffffd479Line them up|r will apply when you ask for it.",
        IsGroup)

    local arrangeBtn = Button(content, "Line them up", 150, 24, function()
        if not selectedID then return end
        local n = NAU.ArrangeContainer(selectedID)
        if n > 0 then NAU.Print(("lined up %d aura(s)."):format(n)) end
        NAU.RefreshOptions()
    end)
    sink[#sink + 1] = arrangeBtn
    L:Add(arrangeBtn, 28, IsGroup)

    L:Add(Slider(content, "Icon size", 12, 96, 1,
        function() return G() and G().size or 36 end,
        function(v) G().size = v end, "%d px"), 42,
        -- Text is sized by its font, on the Look tab.
        function() return IsAura() and NAU.DisplayMode(G()) ~= "text" end)

    L:Add(Slider(content, "Spacing", 0, 24, 1,
        function() return G() and G().spacing or 4 end,
        function(v) G().spacing = v end, "%d px"), 42)

    L:Add(Slider(content, "Scale", 0.5, 2.0, 0.05,
        function() return G() and G().scale or 1 end,
        function(v) G().scale = v end, "%.2fx"), 42)

    -- Not for cooldowns and items: those lists show everything you put on them.
    local function Limited()
        local g = G()
        return IsAura() and g.watch ~= "cooldown" and g.watch ~= "items"
    end

    R:Header("How many", IsAura)

    R:Add(Slider(content, "Most icons shown", 1, 40, 1,
        function() return G() and G().maxCount or 8 end,
        function(v) G().maxCount = v end, "%d"), 42, Limited)

    R:Add(Slider(content, "Wrap after", 1, 20, 1,
        function() return G() and G().perRow or 8 end,
        function(v) G().perRow = v end, "%d"), 42, Wraps)

    R:Hint("Icons past the wrap start a new line, offset in the direction\nthe group grows.", Wraps)

    R:Hint("Drag the frame AROUND the auras to move the whole group. Drag one of\n" ..
           "the auras to move just that one - being in a group does not stop you.\n\n" ..
           "|cffffd479Spacing|r is the gap |cffffd479Line them up|r leaves between them.", IsGroup)

    ------------------------------------------------------------------- position
    -- Exact coordinates, typed or slid.
    --
    -- Dragging is the fast way to get roughly right and the only way that is any use
    -- while you are looking at the screen. It is also incapable of "sixteen pixels in
    -- from the left, the same as the bar underneath it", which is a thing people
    -- genuinely want and were previously told to eyeball.
    --
    -- The pair replaced a section called "When to show", which held one checkbox that
    -- read as though it governed something much larger than it did. See the note where
    -- hide-when-empty's default used to live.
    R:Header("Position")

    -- The frame can be anchored from any corner, so the offsets run from a full screen
    -- width in one direction to a full screen width in the other. Read at build time,
    -- which is the only moment this can be sized to the screen it will be used on.
    local SPAN_X = math.ceil((UIParent and UIParent:GetWidth() or 1920))
    local SPAN_Y = math.ceil((UIParent and UIParent:GetHeight() or 1080))

    -- Read from and written through the display rather than straight onto the group.
    -- A container's stored position is derived, not authoritative - see
    -- NAU.GroupPosition - and a group moves by moving the auras it is a box around.
    local function PosX() if not selectedID then return 0 end
        return (NAU.GroupPosition(selectedID)) end
    local function PosY() if not selectedID then return 0 end
        return select(2, NAU.GroupPosition(selectedID)) end

    R:Add(Slider(content, "Across (x)", -SPAN_X, SPAN_X, 1, PosX,
        function(v) if selectedID then NAU.MoveGroupTo(selectedID, v, PosY()) end end,
        "%d px", true), 42)

    R:Add(Slider(content, "Up (y)", -SPAN_Y, SPAN_Y, 1, PosY,
        function(v) if selectedID then NAU.MoveGroupTo(selectedID, PosX(), v) end end,
        "%d px", true), 42)

    local posFS = Label(content, "", "GameFontDisableSmall", C.faint)
    posFS.Refresh = function()
        local g = G()
        if not g then posFS:SetText("") return end
        posFS:SetText(NAU.IsContainer(g)
            and "Moving a group moves its auras. They keep their arrangement."
            or ("Measured from the aura's %s corner."):format((g.point or "CENTER"):lower()))
    end
    sink[#sink + 1] = posFS
    R:Add(posFS, 18)

    local centreBtn = Button(content, "Move to centre", 140, 24, function()
        if selectedID then NAU.CentreGroup(selectedID) end
        NAU.RefreshOptions()
    end)
    sink[#sink + 1] = centreBtn
    R:Add(centreBtn, 28)

    ----------------------------------------------------------------------- snap
    -- One setting for the whole addon rather than one per group. Snapping is a
    -- property of how you are working, not of any particular aura, and a grid that
    -- only some of your auras land on is worse than no grid at all.
    R:Gap(8)
    R:Add(Check(content, "Snap to a grid when dragging",
        function() return NAU.db and (NAU.db.snap or 0) > 0 end,
        function(v)
            NAU.db.snap = v and 8 or 0
            NAU.RefreshOptions()
        end,
        "Applies to dragging only. A number typed above is used exactly as typed."), ROW_H)

    R:Add(Slider(content, "Grid size", 2, 64, 1,
        function() return (NAU.db and NAU.db.snap or 0) > 0 and NAU.db.snap or 8 end,
        function(v) NAU.db.snap = v end, "%d px", true), 42,
        function() return NAU.db and (NAU.db.snap or 0) > 0 end)
end

--------------------------------------------------------------------------------
-- Display tab
--
-- Everything about how the aura is DRAWN, and only that. The mode itself is picked on
-- the first tab; this is where the mode you picked is adjusted, which is why the tab
-- renames itself Icon, Text or Bar to match.
--
-- These used to be the left-hand column of the Look tab, sharing it with the fonts and
-- the two numbers. That made Look a tab about two unrelated things, and it meant the
-- bar settings sat on the first tab - three sliders under a checkbox - while the icon
-- settings were two tabs away.
--------------------------------------------------------------------------------
function BUILDERS.display(p)
    sink = p.widgets
    local content = p.content
    local L = NewColumn(content, 0, COL_W)
    local R = NewColumn(content, COL_W + COL_GAP, COL_W)
    p.cols = { L, R }

    local function Mode(key)
        return function()
            local g = G()
            return g and not NAU.IsContainer(g) and g.display and g.display[key] and true or false
        end
    end
    local IconMode, TextMode = Mode("icon"), Mode("text")

    local function borderOn() local g = G() return g and g.showBorder and IconMode() end

    -- A container is a box around other auras and draws nothing of its own, so there
    -- is no mode to adjust and nothing here applies to it.
    local function IsGroup() local g = G() return g and NAU.IsContainer(g) end
    L:Hint("A group draws nothing of its own - it is the box around the auras inside\n" ..
           "it. Each of those has its own look.", IsGroup)

    ------------------------------------------------------------------------ icon
    L:Header("Icon", IconMode)

    L:Add(Check(content, "Crop the icon border",
        function() return G() and G().zoomIcon end,
        function(v) G().zoomIcon = v end,
        "Trims the dull edge off the stock icon art."), ROW_H, IconMode)

    L:Add(Check(content, "Cooldown swipe",
        function() return G() and G().showSwipe end,
        function(v) G().showSwipe = v end,
        "The dark sweep counting the aura down. Driven by the client, so it stays accurate even when the addon cannot read the time."), ROW_H, IconMode)

    L:Add(Check(content, "Swipe the other way",
        function() return G() and G().reverseSwipe end,
        function(v) G().reverseSwipe = v end,
        "Off: the dark wedge covers what is left and shrinks away, so the icon gets brighter as the aura runs out. On: the icon starts clear and darkens as time is spent, the way most cooldown displays read."),
        ROW_H, function() local g = G() return g and g.showSwipe and IconMode() end)

    ---------------------------------------------------------------------- border
    L:Header("Border", IconMode)

    L:Add(Check(content, "Show a border",
        function() return G() and G().showBorder end,
        function(v) G().showBorder = v end), ROW_H, IconMode)

    L:Add(Slider(content, "Border thickness", 1, 6, 1,
        function() return G() and G().borderSize or 1 end,
        function(v) G().borderSize = v end, "%d px"), 42, borderOn)

    L:Add(Swatch(content, "Border colour",
        function() return G() and G().borderColor end, true), ROW_H, borderOn)

    -- "Colour it by dispel type" was removed in the 12.1 rewrite rather than left
    -- as a toggle that does nothing. The old version got the colour by handing a
    -- secret dispel type through a colour curve, which needed the aura in Lua. The
    -- engine draws the icon now and exposes bindings for icon, cooldown, duration
    -- text, stacks and name - there is no dispel binding among them.

    ----------------------------------------------------------------- placeholder
    -- Only meaningful in "Only what is missing", and hidden otherwise rather than
    -- sitting there doing nothing on every other group.
    local isMissing = function()
        local g = G() return g and g.spellMode == "missing" and IconMode()
    end

    L:Header("Placeholder", isMissing)

    L:Add(Check(content, "Grey out the placeholder",
        function() return G() and G().missingDesat end,
        function(v) G().missingDesat = v end,
        "The placeholder should not be mistakable for the live aura that replaces it - the whole point is telling at a glance which of your dots are still owed."),
        ROW_H, isMissing)

    L:Add(Swatch(content, "Placeholder tint",
        function() return G() and G().missingTint end, true), ROW_H, isMissing)

    L:Add(Check(content, "Border on the placeholder",
        function() return G() and G().missingBorder end,
        function(v) G().missingBorder = v end,
        "In the same colour as the tint."), ROW_H, isMissing)

    ------------------------------------------------------------------ right side
    -- Bar and text sizes lived on the first tab, under the checkbox that turns the
    -- mode on. They are adjustments to a mode, which is what this tab is for, and
    -- putting them here leaves the first tab asking one question instead of four.
    -- Text width and height were here and are gone.
    --
    -- They set the box, and the box is not the thing anybody was trying to change:
    -- WoW scales a font string uniformly and only uniformly, so no pair of numbers can
    -- stretch glyphs into a different shape. Making the box bigger just left the same
    -- text sitting in more space, which is not what the controls appeared to promise.
    --
    -- Size is the honest control, and it is the only one now.

    ------------------------------------------------------------------- the label
    -- The line of text itself: what it says, and what it looks like.
    --
    -- Shown for text AND bar modes, because a bar draws the same line along it. It is
    -- entirely its own thing - it used to be drawn in the shared font and in the
    -- TIMER's colour, so recolouring the countdown recoloured the spell name with it
    -- and a white name over an orange timer was not expressible.
    local function HasLabel() return TextMode() end

    R:Header("Text", HasLabel)

    -- Empty means the real spell name, which is the default and the reason most people
    -- turn text on at all. Anything typed is drawn literally instead.
    local nameBox
    local function CommitName(text)
        local g = G()
        if not g then return end
        local wanted = (text or ""):match("^%s*(.-)%s*$")
        -- Only when it actually changed. This also runs on losing focus, which happens
        -- every time the window is closed or another control is clicked, and a rebuild
        -- per click would throw every engine button away for nothing.
        if wanted == (g.nameText or "") then return end
        g.nameText = wanted
        -- Rebuild, not Apply: whether the engine's name binding is made at all depends
        -- on this, and a binding is decided when a button is created.
        NAU.Display:Rebuild()
        NAU.RefreshOptions()
    end

    nameBox = EditBox(content, 22, CommitName, "Spell name")
    -- Also on losing focus, so text typed and then clicked away from is not silently
    -- discarded - which is what a box that only takes Enter feels like it has done.
    nameBox:SetScript("OnEditFocusLost", function(self) CommitName(self:GetText()) end)
    nameBox:SetScript("OnEscapePressed", function(self)
        local g = G()
        self:SetText((g and g.nameText) or "")
        self:ClearFocus()
    end)
    nameBox.Refresh = function()
        local g = G()
        if nameBox:HasFocus() then return end
        nameBox:SetText((g and g.nameText) or "")
    end
    sink[#sink + 1] = nameBox
    R:Add(nameBox, 24, HasLabel)

    R:Hint("Leave it empty for the spell's own name. Anything you type replaces it.",
        HasLabel)

    R:Add(Swatch(content, "Colour",
        function() return G() and G().nameColor end, false), ROW_H, HasLabel)

    R:Add(MediaButton(content, "Font",
        function()
            local v = G() and G().nameFont
            return (v ~= nil and v ~= "") and v or "default"
        end,
        function(btn)
            ToggleFontPicker(btn, function(name)
                G().nameFont = name
                NAU.Display:Rebuild()
                NAU.RefreshOptions()
            end, true)
        end), ROW_H, HasLabel)

    -- Zero is the OFF position and reads as "default" rather than as a six-point font,
    -- which is what a minimum of 6 would have made it.
    -- Stops where the font stops. It used to run to 200 and explain that the last
    -- eighty did nothing, which is a worse answer than not offering them.
    R:Add(Slider(content, "Size", 0, FontCap(200, "name"), 1,
        function() return G() and G().nameSize or 0 end,
        function(v) G().nameSize = v; NAU.Display:Rebuild() end,
        function(v) return v == 0 and "default" or ("%d"):format(v) end), 42, HasLabel)

    R:Add(Dropdown(content, "Outline",
        { { key = "",             label = "Default"       },
          { key = "NONE",         label = "None"          },
          { key = "OUTLINE",      label = "Outline"       },
          { key = "THICKOUTLINE", label = "Thick outline" } },
        function() return G() and (G().nameOutline or "") end,
        function(v) G().nameOutline = v; NAU.Display:Rebuild() end), 26, HasLabel)

    ShadowRows(R, content, "name", HasLabel)

    R:Hint("|cff888888The countdown and the stack count are separate, on the |r" ..
           "|cffffd479Look|r|cff888888 tab.|r", HasLabel)

    -- Nothing at all is on: the mode checkboxes are all off, which is a real state
    -- and one that draws nothing on screen. Say so here rather than showing an empty
    -- tab and letting somebody wonder what broke.
    -- The "nothing is switched on" warning is gone with the state it warned about:
    -- Show as is one choice now and always answers one of the two.
end

function BUILDERS.look(p)
    sink = p.widgets
    local content = p.content
    local L = NewColumn(content, 0, COL_W)
    local R = NewColumn(content, COL_W + COL_GAP, COL_W)
    p.cols = { L, R }

    -- "Hide stacks below N" used to sit here and did nothing at all.
    --
    -- It cannot work: the engine pushes the count straight into the font string and
    -- the addon never sees a number, so there is nothing to compare against N. It was
    -- in the defaults, in the copy list and on screen, and no code read it. Removed
    -- rather than left as a control that quietly does nothing.

    ------------------------------------------------------------- per-element blocks
    -- The two numbers are different information doing different jobs - a countdown
    -- you read at a glance and a stack count you check - and wanting them in
    -- different places, at different sizes, in different colours is the normal case
    -- rather than an edge one. So they get a column each, side by side, and reading
    -- across compares the same setting on both.
    --
    -- SHOWN WHETHER OR NOT THEY ARE ON. Every one of these used to appear only once
    -- its number was ticked, which meant the tab rearranged itself under the cursor
    -- as you worked and you could not see what turning one on would give you. The
    -- switch at the top of each column is the only thing that decides whether the
    -- number is drawn; everything under it is set up ready either way.
    --
    -- Everything here overrides the default font above and is blank by default, so a
    -- group that has never been touched draws exactly as it did before these existed.
    -- Text on its own carries neither number, so neither block is offered there. Not
    -- greyed: a control that cannot do anything is better absent than present and
    -- inert, and the line below says where it went.
    local function Numbers()
        local g = G()
        return g and NAU.WantsNumbers(g) and true or false
    end

    L:Hint("An aura shown as |cffffd479Text|r alone is a line of words, not a tracker -\n" ..
           "no countdown and no stack count. Turn the icon on to get those.",
        function() local g = G() return g and not NAU.WantsNumbers(g) end)

    local function ElementText(col, prefix, title, switchLabel, switchKey)
        col:Header(title, Numbers)

        col:Add(Check(content, switchLabel,
            function() return G() and G()[switchKey] end,
            function(v) G()[switchKey] = v end), ROW_H, Numbers)

        -- "Automatic" keeps whatever the display mode already chose - the timer under
        -- an icon, to the right of a bar - so nothing anybody has built moves until
        -- they ask it to. The offsets under it are meaningless until a real anchor is
        -- picked, which is the one thing here still worth hiding: they would read as
        -- controls that do nothing.
        local function Placed()
            local g = G()
            return Numbers() and g and (g[prefix .. "Anchor"] or "auto") ~= "auto"
        end
        -- There is no outside of the middle, so the choice is not offered there.
        local function Sided()
            local g = G()
            return Placed() and (g[prefix .. "Anchor"] or "auto") ~= "CENTER"
        end

        col:Add(Dropdown(content, "Position", NAU.TEXT_ANCHORS,
            function() return G() and (G()[prefix .. "Anchor"] or "auto") end,
            function(v) G()[prefix .. "Anchor"] = v; NAU.Display:Rebuild() end),
            26, Numbers)

        col:Add(Dropdown(content, "Sits",
            { { key = false, label = "Inside the icon"  },
              { key = true,  label = "Outside the icon" } },
            function() return G() and G()[prefix .. "Outside"] and true or false end,
            function(v) G()[prefix .. "Outside"] = v and true or false
                        NAU.Display:Rebuild() end),
            26, Sided)

        col:Add(Slider(content, "Across (x)", -80, 80, 1,
            function() return G() and G()[prefix .. "X"] or 0 end,
            function(v) G()[prefix .. "X"] = v; NAU.Display:Rebuild() end,
            "%d px", true), 42, Placed)

        col:Add(Slider(content, "Up (y)", -80, 80, 1,
            function() return G() and G()[prefix .. "Y"] or 0 end,
            function(v) G()[prefix .. "Y"] = v; NAU.Display:Rebuild() end,
            "%d px", true), 42, Placed)

        col:Add(Swatch(content, "Colour",
            function() return G() and G()[prefix .. "Color"] end, false), ROW_H, Numbers)

        col:Add(MediaButton(content, "Font",
            function()
                local v = G() and G()[prefix .. "Font"]
                return (v ~= nil and v ~= "") and v or "default"
            end,
            function(btn)
                ToggleFontPicker(btn, function(name)
                    G()[prefix .. "Font"] = name
                    NAU.Display:Rebuild()
                    NAU.RefreshOptions()
                end, true)
            end), ROW_H, Numbers)

        -- Zero is the OFF position and reads as "default" rather than as a six-point
        -- font, which is what a minimum of 6 would have made it.
        col:Add(Slider(content, "Size", 0, FontCap(72, prefix), 1,
            function() return G() and G()[prefix .. "Size"] or 0 end,
            function(v) G()[prefix .. "Size"] = v; NAU.Display:Rebuild() end,
            function(v) return v == 0 and "default" or ("%d"):format(v) end), 42, Numbers)

        col:Add(Dropdown(content, "Outline",
            { { key = "",             label = "Default"       },
              { key = "NONE",         label = "None"          },
              { key = "OUTLINE",      label = "Outline"       },
              { key = "THICKOUTLINE", label = "Thick outline" } },
            function() return G() and (G()[prefix .. "Outline"] or "") end,
            function(v) G()[prefix .. "Outline"] = v; NAU.Display:Rebuild() end),
            26, Numbers)

        ShadowRows(col, content, prefix, Numbers)
    end

    -- Side by side and starting at the same height, so reading across compares the
    -- same setting on both. That is the whole reason they are columns rather than one
    -- block under the other.
    ElementText(L, "timer", "Time remaining", "Show the time remaining", "showTimer")
    ElementText(R, "stack", "Stack count",    "Show the stack count",    "showStacks")

    ----------------------------------------------------------------- the footers
    -- Below both columns rather than above them: putting the shared font first pushed
    -- Time remaining down the page and left the two headings at different heights,
    -- which is exactly the comparison the columns exist to make easy.
    L:Gap(10)
    L:Header("Default font")
    L:Hint("What both numbers use unless they override it, and the font the aura's\nname is drawn in.")

    -- A list, not a cycling button. Stepping through a hundred LibSharedMedia fonts
    -- one press at a time is not a control, and it never showed what was available.
    L:Add(MediaButton(content, "Font",
        function() return G() and G().font end,
        function(btn)
            ToggleFontPicker(btn, function(name)
                G().font = name
                Apply()
                NAU.RefreshOptions()
            end)
        end), ROW_H)

    L:Add(Slider(content, "Font size", 6, FontCap(72), 1,
        function() return G() and G().fontSize or 12 end,
        function(v) G().fontSize = v end, "%d"), 42)

    L:Add(Choice(content, "Outline", NAU.OUTLINES,
        function() return G() and G().fontOutline end,
        function(v) G().fontOutline = v end), 26)

    -- Both numbers mean something different on a cooldown group, and the difference is
    -- worth one line rather than being discovered.
    L:Hint("|cff888888On a cooldown group these are the time left and the number of\n" ..
           "charges. A spell with no charges shows no number. Charges keep working\n" ..
           "in combat; the countdown switches to the swipe's own number there.|r",
        function() local g = G() return g and g.watch == "cooldown" end)

    R:Gap(10)
    local copyBtn = Button(content, "Use this look for every group", 220, 24, function()
        local n = NAU.ApplyLookEverywhere(selectedID)
        Apply()
        NAU.Print("copied this group's look onto " .. n .. " other group(s).")
        NAU.RefreshOptions()
    end)
    sink[#sink + 1] = copyBtn
    R:Add(copyBtn, 28)
    R:Hint("Copies size, spacing, fonts and colours. Leaves each group's\nunit, filter, spells and position alone.")
end

--------------------------------------------------------------------------------
-- Spells tab
--
-- The readability mark beside each spell is the point of this whole panel. A spell
-- list looks like it works right up until the pull, and the client will not tell
-- us at read time whether a nil meant "absent" or "not allowed" - so the only
-- honest moment to say so is here, while the list is being built.
--------------------------------------------------------------------------------

local spellRows = {}

-- What a listed spell will actually do, which changed completely with the 12.1
-- rewrite and had been reporting the old answer.
--
-- These marks used to describe whether LUA could read the aura - "never readable",
-- "out of combat only", "via Cooldown Manager". None of that governs the display any
-- more. Blizzard's engine draws the icons from aura data the addon never touches, so
-- a spell this window called "never readable" shows up perfectly. Leaving the old
-- labels in place told people their working spells would not work.
--
-- One thing still depends on a readable aura, and only one: "hide the group when it
-- is empty" asks the game about each listed spell by id. A spell whose aura is always
-- secret cannot answer, so that group stays visible. Everything else is unaffected,
-- which is why that is the only caveat shown.
-- The game's own tooltip on any row that stands for a spell, with its id on the end.
--
-- This is what makes a search usable rather than merely possible. "kick" matches a
-- hundred and thirty-eight spells and their NAMES do not tell them apart - the real
-- tooltip does, immediately, because it is the same text you read on your action bar.
--
-- Behind a toggle because it follows the cursor around a list you may be scrolling
-- rather than reading, and that is the sort of thing people either want or resent.
local function AttachSpellTip(row, getID)
    row:SetScript("OnEnter", function(self)
        if not (NAU.db and NAU.db.spellTips) then return end
        local id = getID(self)
        if not id then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        -- pcall: this is called with ids typed in by hand and ids read out of a
        -- generated list, and neither is guaranteed to still exist on this client.
        local ok = pcall(GameTooltip.SetSpellByID, GameTooltip, id)
        if not ok then
            GameTooltip:SetText("Spell " .. id)
        else
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Spell ID |cffffffff" .. id .. "|r", 0.55, 0.82, 1.0)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function SpellMark(spellID)
    local secrecy = NAU.SpellSecrecy(spellID)
    if secrecy == "never" then
        return "|cffffd479", "shown by the game (cannot auto-hide)"
    end
    return "|cff80ff80", "shown by the game"
end

function BUILDERS.spells(p)
    sink = p.widgets
    local content = p.content
    local L = NewColumn(content, 0, CONTENT_W)
    p.cols = { L }

    -- Categories and the spell list are ONE question - "which auras go in this
    -- group" - and they used to be asked on two different tabs, with a paragraph on
    -- each explaining when the other one stopped applying. Nobody read either.
    --
    -- Together, the mode at the top decides which of the two is even on screen, so
    -- the rule that used to need explaining is now just what you can see: pick
    -- "Only these" and the categories are not there to wonder about.
    -- In cooldown mode this tab is just "which spells", and the mode dropdown and
    -- the categories below it mean nothing - there is no filter, the list IS the
    -- answer. Said here rather than leaving four controls that quietly do nothing.
    local function CooldownMode() local g = G() return g and g.watch == "cooldown" end
    local function ItemMode()     local g = G() return g and g.watch == "items" end
    local function AuraMode()     local g = G()
        return g and g.watch ~= "cooldown" and g.watch ~= "items" end

    ------------------------------------------------------------------------- items
    -- A different list from the spells, and a different picker, because a spell
    -- search cannot find a healthstone and 6262 is a valid id for both.
    local function AddItem(entry)
        local g = G()
        if not (g and entry) then return end
        g.items     = g.items or {}
        g.itemOrder = g.itemOrder or {}
        if not g.items[entry] then
            g.items[entry] = true
            g.itemOrder[#g.itemOrder + 1] = entry
            NAU.Display:Rebuild()
        end
        NAU.RefreshOptions()
    end
    local function DropItem(entry)
        local g = G()
        if not g then return end
        g.items[entry] = nil
        for i, e in ipairs(g.itemOrder) do
            if e == entry then table.remove(g.itemOrder, i) break end
        end
        NAU.Display:Rebuild()
        NAU.RefreshOptions()
    end

    L:Header("Trinkets", ItemMode)
    L:Hint("A slot, not a trinket - it follows whatever you have equipped there, so\n" ..
           "changing gear does not mean setting this up again.", ItemMode)

    for _, entry in ipairs(NAU.TRINKET_ENTRIES) do
        local key = entry.key
        L:Add(Check(content, entry.label,
            function() local g = G() return g and g.items and g.items[key] end,
            function(v) if v then AddItem(key) else DropItem(key) end end),
            ROW_H, ItemMode)
    end

    L:Header("Consumables in your bags", ItemMode)
    L:Hint("Consumables only. A list with every reagent and quest item in it would\n" ..
           "bury the four potions you are looking for.\n" ..
           "Type in the box at the bottom to narrow this, or to add an item by id.",
        ItemMode)

    -- Rebuilt on every refresh rather than cached: bags change constantly, and a
    -- picker showing what you had ten minutes ago is worse than a slow one.
    local bagHolder = CreateFrame("Frame", nil, content)
    local bagRows = {}
    -- Capped, and filtered by whatever is in the box above.
    --
    -- A full bag is forty consumables and this panel scrolls, so an uncapped list
    -- pushed everything below it - the tracked list, the id box - somewhere nobody
    -- would scroll to find. The box doubles as the filter, which is what makes a cap
    -- reasonable rather than a limitation.
    local BAG_ROWS = 12
    local bagFilter = ""
    local bagMore = 0

    bagHolder.Refresh = function()
        local g = G()
        local all = (g and g.watch == "items") and NAU.BagItems() or {}
        local list = {}
        for _, item in ipairs(all) do
            if bagFilter == "" or (item.name or ""):lower():find(bagFilter, 1, true) then
                if #list < BAG_ROWS then list[#list + 1] = item end
            end
        end
        bagMore = 0
        for _, item in ipairs(all) do
            if bagFilter == "" or (item.name or ""):lower():find(bagFilter, 1, true) then
                bagMore = bagMore + 1
            end
        end
        bagMore = math.max(0, bagMore - #list)
        local y = 0
        for i, item in ipairs(list) do
            local row = bagRows[i]
            if not row then
                row = CreateFrame("Frame", nil, bagHolder)
                row:SetHeight(24)
                Backdrop(row, C.rowA, nil)
                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetSize(18, 18)
                row.icon:SetPoint("LEFT", 4, 0)
                row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                row.text = Label(row, "", "GameFontHighlightSmall")
                row.text:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
                row.add = Button(row, "+", 22, 18, function()
                    AddItem(row.itemID)
                end)
                row.add:SetPoint("RIGHT", -6, 0)
                bagRows[i] = row
            end
            row.itemID = item.itemID
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            row.bgTex:SetColorTexture(unpack(i % 2 == 0 and C.rowB or C.rowA))
            row.icon:SetTexture(item.icon)
            row.text:SetText(("%s |cff666666x%d|r  |cff555555%d|r")
                :format(item.name, item.count or 0, item.itemID))
            local already = g and g.items and g.items[item.itemID]
            row.add:SetGrey(already and true or false)
            row:Show()
            y = y + 25
        end
        for i = #list + 1, #bagRows do bagRows[i]:Hide() end
        bagHolder:SetHeight(math.max(1, y))
    end

    -- Says what the cap is hiding, so a missing potion reads as "narrow the search"
    -- rather than as "this addon cannot see it".
    local bagMoreFS = Label(content, "", "GameFontDisableSmall", C.faint)
    bagMoreFS.Refresh = function()
        bagMoreFS:SetText(bagMore > 0
            and ("|cff888888%d more - type in the box below to narrow it.|r"):format(bagMore)
            or "")
    end
    sink[#sink + 1] = bagMoreFS
    L:Add(bagMoreFS, 16, ItemMode)

    -- The box below doubles as this list's filter. A local, declared here and closed
    -- over by the search handler further down - not a bare assignment, which would
    -- have written a global.
    local function SetBagFilter(text)
        bagFilter = (text or ""):lower()
    end
    p.setBagFilter = SetBagFilter
    sink[#sink + 1] = bagHolder
    -- Registered with the PANEL, not just the column, so RelayoutAll measures it
    -- after its own refresh. Without this it keeps the 1px height declared below and
    -- everything under it draws on top of it.
    p.bagHolder = bagHolder
    L:Add(bagHolder, 1, ItemMode)

    -- The tracked list is NOT here. It is the "In this group" list further down,
    -- which item mode renders too - one list, one place to remove from, and the
    -- reorder buttons for free. Having a second block here made the tab read as
    -- though items and spells were different kinds of thing; they are the same
    -- thing, which is what this aura is watching and in what order.

    L:Hint("Or type an item id in the box below and press |cffffd479Enter|r.", ItemMode)

    L:Hint("This aura is watching |cffffd479your own spell cooldowns|r, so the list below is\n" ..
           "simply which spells to show. There is no filter and no categories - a\n" ..
           "cooldown is not something on a unit.", CooldownMode)

    L:Header("Which auras", AuraMode)

    L:Add(Dropdown(content, "Mode", NAU.SPELL_MODES,
        function() return G() and G().spellMode end,
        function(v) G().spellMode = v end), 26, AuraMode)

    L:Hint("|cffffd479Categories decide|r - the categories below do the choosing, and the spell list is ignored.\n" ..
           "|cffffd479Only these|r - nothing but the spells you list, in the order you list them.\n" ..
           "|cffffd479All but these|r - the categories decide, minus the spells you list.\n" ..
           "|cffffd479Always show these|r - every listed spell stays on screen, lit when it lands.",
        AuraMode)

    ------------------------------------------------------------------- categories
    -- Shown only on the two modes that use them. "Only these" and "Always show
    -- these" ARE the whole filter, so a category there would narrow a list that is
    -- already exact - a category and a named spell together match only auras that
    -- are both, which is usually nothing.
    local function CategoriesApply()
        local g = G()
        -- Never in cooldown mode: there is no filter for a category to narrow.
        return g and g.watch ~= "cooldown" and g.watch ~= "items"
               and (g.spellMode == "off" or g.spellMode == "exclude")
    end

    L:Header("Categories", CategoriesApply)
    L:Hint("Blizzard's own classifications, evaluated by the game. Use these when you\n" ..
           "cannot know in advance what will be applied - a boss, or anything you have\n" ..
           "not seen yet.", CategoriesApply)

    for _, entry in ipairs(NAU.TOKENS) do
        local key   = entry.key
        local modes = NAU.TokenModes(entry)
        L:Add(Choice(content, entry.label, modes,
            function()
                local g = G()
                return g and (g.tokens[key] or "off")
            end,
            function(v)
                local g = G()
                g.tokens[key] = (v ~= "off") and v or nil
            end), 26, CategoriesApply)
        L:Hint("   " .. entry.hint, CategoriesApply)
    end

    L:Hint("|cff888888Categories do not apply on this mode - the spell list below is the\n" ..
           "whole filter.|r", function() return AuraMode() and not CategoriesApply() end)

    -- The spell list and its scanner are all spell machinery. In item mode the list
    -- above is the list, and the only thing shared is the box - which takes an item
    -- id there instead of a spell name.
    local function NotItems() local g = G() return g and g.watch ~= "items" end

    L:Header("Spell list", NotItems)

    L:Hint("Every listed spell keeps its own position, always. While it is |cffffd479not|r on the\n" ..
           "unit it shows as a tinted placeholder; the moment it lands the game draws it\n" ..
           "properly, with its swipe, timer and stacks like any other group.\n\n" ..
           "Point it at |cffffd479target|r or |cffffd479focus|r and list your dots: what is dull is what you\n" ..
           "still owe, what is lit is ticking, and the row never moves.",
        function() local g = G() return g and g.spellMode == "missing" end)

    L:Hint("Each listed spell holds its own slot, so an inactive one leaves a gap\n" ..
           "rather than shuffling the rest along. That fixed order is the point.",
        function() local g = G() return g and g.spellMode == "only" end)

    -- Declared up here rather than beside the scanner below, because the add box
    -- writes into them when a name matches more than one spell.
    local scanResults, scanNote = {}, ""

    local function AddSpell(spellID)
        local g = G()
        if not g or not spellID then return end
        if not g.spells[spellID] then
            g.spells[spellID] = true
            g.spellOrder[#g.spellOrder + 1] = spellID
            Apply()
        end
        NAU.RefreshOptions()
    end

    -- ONE box, not two. There used to be an "add" box here and a "search" box
    -- further down, and the difference between them was never visible: both took a
    -- name or an id, and the add box quietly turned into the search box whenever a
    -- name was ambiguous.
    --
    -- Merging them also fixes the more important problem, which is that the add box
    -- COMMITTED an id without ever showing what it resolved to. Most spells carry
    -- more than one id - the ability you cast and the aura it applies are different
    -- numbers, and a tooltip usually shows the wrong one for this purpose - so
    -- adding by number was a coin flip you could not see the result of.
    --
    -- Everything typed here now produces a list you look at before committing.
    -- Typing a number looks that number up and shows you the spell it belongs to,
    -- which is the check that was missing.
    local addBox
    local function RunSearch(text)
        text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")

        -- In item mode this box narrows the bag list rather than searching spells.
        -- There is no item-name index to search, and running a spell search on what
        -- somebody typed to find a potion would fill the panel with spells.
        local grp = G()
        if grp and grp.watch == "items" then
            if p.setBagFilter then p.setBagFilter(text) end
            scanResults, scanNote = {}, ""
            NAU.RefreshOptions()
            return
        end
        if text == "" then
            scanResults, scanNote = {}, ""
            NAU.RefreshOptions()
            return
        end

        local spellID = tonumber(text)
        if spellID then
            local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
            if name then
                scanResults = { { spellID = spellID, name = name } }
                scanNote = "|cff80ff80" .. name .. "|r is spell " .. spellID
                          .. ". Click |cff80ff80+|r to add it."
            else
                scanResults = {}
                scanNote = "|cffff8080no spell with id " .. spellID .. "|r on this client."
            end
            NAU.RefreshOptions()
            return
        end

        local found, more = NAU.SearchSpells(text, 40)
        scanResults = found

        if #found == 0 then
            -- Says WHICH list came up empty. Without the shipped spell list this can
            -- only search what this character has run into, and "nothing found" reads
            -- as "no such spell" rather than as "not in the part I can see".
            local state = NAU.SpellIndexState()
            scanNote = (state == "ready")
                and ("no spell called |cffffffff" .. text .. "|r.")
                or  ("nothing called |cffffffff" .. text .. "|r in your spellbook, tracked\n"
                     .. "cooldowns or auras seen so far. Cast it once, scan a unit below,\n"
                     .. "or type its id.")
        else
            scanNote = string.format("%d match(es)%s. Click |cff80ff80+|r to add one.",
                #found, more > 0 and (", " .. more .. " more not shown") or "")
        end
        NAU.RefreshOptions()
    end

    addBox = EditBox(content, 24, function(text)
        -- In item mode this box takes an item id and nothing else. There is no item
        -- name index to search - the bag list above is how items are found by name -
        -- and running a spell search on "5512" would offer a spell for an item id.
        local g = G()
        if g and g.watch == "items" then
            local itemID = tonumber((text or ""):match("%d+"))
            if itemID then AddItem(itemID) end
            return
        end
        -- Enter adds outright only when there is exactly one candidate, because then
        -- there is nothing to choose between. Anything else lists and waits.
        RunSearch(text)
        if #scanResults == 1 then AddSpell(scanResults[1].spellID) end
    end, "spell name or id", RunSearch)
    sink[#sink + 1] = addBox
    L:Add(addBox, 28)

    -- Said where the search box is, because "I typed the name and it found nothing"
    -- is the thing this whole index exists to stop, and it was true for years.
    local indexFS = Label(content, "", "GameFontDisableSmall", C.faint)
    indexFS.Refresh = function()
        local state, names = NAU.SpellIndexState()
        if state == "ready" then
            indexFS:SetText(("|cff80ff80Searching all %d spell names in the game.|r"):format(names))
        else
            indexFS:SetText("|cffffd479Searching only what this character has seen|r - your\n"
                .. "spellbook, tracked cooldowns and auras scanned off a unit.")
        end
    end
    sink[#sink + 1] = indexFS
    L:Add(indexFS, 28)

    -- The tooltip-id switch used to be a checkbox here. It is a button in the bottom
    -- right of the window now: it changes how the whole GAME's tooltips read rather
    -- than anything about this aura, so it does not belong on a per-aura tab.
    L:Hint("Need an id? Turn on |cffffd479Show spell id tooltips|r, bottom right - then\n" ..
           "hover anything, anywhere: your bars, the spellbook, a debuff on your\n" ..
           "target. That is where you meet the thing you want to track.")

    ---------------------------------------------------------------------- scanner
    -- The answer to "where do I get a spell id". Typing one in from a website or a
    -- tooltip addon is how people get it wrong: the id shown for an ability is
    -- often the *cast*, and the aura it applies carries a different one. Reading
    -- the aura off a live unit cannot make that mistake.
    L:Gap(4)

    -- Scanning answers a question searching cannot - "what is actually on this
    -- thing" - but it is much weaker than it looks, and the window used to oversell
    -- it. Two limits stack: auras can only be read OUT of combat, and this window
    -- closes itself when a fight starts. So scanning a boss mid-pull, which is the
    -- obvious use, is impossible in both directions at once.
    --
    -- What it is genuinely good for is a target dummy, or a debuff still ticking
    -- after a fight. Searching by name is the primary route and works anywhere,
    -- because it reads spell data rather than auras.
    L:Header("Or read what is on a unit", NotItems)
    L:Hint("|cffffd479Only works out of combat|r, and this window closes when a fight\n" ..
           "starts - so a boss mid-pull cannot be scanned. Use a target dummy, or\n" ..
           "search by name above, which works anywhere and needs nothing to be up.",
        NotItems)

    local scanRow = CreateFrame("Frame", nil, content)
    scanRow:SetHeight(26)

    local function DoScan(unit)
        local found, skipped, err = NAU.ScanAuras(unit)
        scanResults = found or {}
        if err then
            scanNote = "|cffff8080" .. err .. "|r"
        elseif skipped > 0 and #scanResults == 0 then
            scanNote = string.format(
                "|cffff8080%d aura(s) on %s, none readable right now.|r Scanning only works out of combat - search above instead.",
                skipped, unit)
        elseif skipped > 0 then
            scanNote = string.format("%d readable, |cffff8080%d withheld|r on %s.",
                #scanResults, skipped, unit)
        elseif #scanResults == 0 then
            scanNote = "no auras on " .. unit .. " right now."
        else
            scanNote = string.format("%d aura(s) on %s. Click |cff80ff80+|r to add one.",
                #scanResults, unit)
        end
        NAU.RefreshOptions()
    end

    local x = 0
    for _, entry in ipairs({ { "Scan target", "target" }, { "Scan focus", "focus" },
                            { "Scan me", "player" } }) do
        local b = Button(scanRow, entry[1], 92, 24, function()
            addBox:SetText("")
            DoScan(entry[2])
        end)
        b:SetPoint("LEFT", x, 0)
        x = x + 96
    end

    -- Everything this character has had on it while the client was naming auras.
    -- Recorded on its own; this button just shows the pile.
    local seenBtn = Button(scanRow, "Seen before", 100, 24, function()
        addBox:SetText("")
        scanResults = NAU.SeenSpells()
        table.sort(scanResults, function(a, b) return a.name < b.name end)
        scanNote = (#scanResults == 0)
            and "nothing recorded yet - it fills in by itself whenever auras are readable."
            or string.format("%d aura(s) this character has seen.", #scanResults)
        NAU.RefreshOptions()
    end)
    seenBtn:SetPoint("LEFT", x, 0)
    x = x + 104

    local clearBtn = Button(scanRow, "Clear", 56, 24, function()
        addBox:SetText("")
        scanResults, scanNote = {}, ""
        NAU.RefreshOptions()
    end)
    clearBtn:SetPoint("LEFT", x, 0)

    sink[#sink + 1] = scanRow
    L:Add(scanRow, 30, NotItems)

    local scanNoteFS = Label(content, "", "GameFontDisableSmall", C.faint)
    scanNoteFS.Refresh = function() scanNoteFS:SetText(scanNote) end
    sink[#sink + 1] = scanNoteFS
    L:Add(scanNoteFS, 18)

    -- Results are their own pooled block, rebuilt on scan rather than through the
    -- column, so a scan does not re-lay out everything above it.
    local scanRows = {}
    local scanHolder = CreateFrame("Frame", nil, content)
    scanHolder:SetHeight(1)

    scanHolder.Refresh = function()
        local g = G()
        local y = 0
        for i, found in ipairs(scanResults) do
            local row = scanRows[i]
            if not row then
                row = CreateFrame("Frame", nil, scanHolder)
                row:SetHeight(24)
                Backdrop(row, C.rowA, nil)

                row.icon = row:CreateTexture(nil, "ARTWORK")
                row.icon:SetSize(18, 18)
                row.icon:SetPoint("LEFT", 4, 0)
                row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

                row.text = Label(row, "", "GameFontHighlightSmall")
                row.text:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)

                row.state = Label(row, "", "GameFontDisableSmall", C.faint)
                row.state:SetPoint("RIGHT", -32, 0)
                row.state:SetJustifyH("RIGHT")

                row.add = Button(row, "+", 22, 18, function()
                    AddSpell(row.spellID)
                end)
                row.add:SetPoint("RIGHT", -6, 0)

                -- The real tooltip, which is the only thing that tells a hundred and
                -- thirty-eight spells called "kick" apart.
                AttachSpellTip(row, function(self) return self.spellID end)

                scanRows[i] = row
            end

            row.spellID = found.spellID
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            row.bgTex:SetColorTexture(unpack(i % 2 == 0 and C.rowB or C.rowA))
            row.icon:SetTexture(found.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            -- `mine` only exists on scan results; `source` only on search results.
            -- One row type renders both, so neither is assumed present.
            local WHERE = {
                tracked   = " |cff8cd2ff[cooldown manager]|r",
                seen      = " |cff888888[seen before]|r",
                spellbook = " |cff888888[spellbook]|r",
            }
            -- Several ids sharing this name are one row, and the count says so
            -- rather than leaving it looking like results are missing. Which of them
            -- gets added does not matter: the filter is built from every id with
            -- this name either way.
            local dupes = (found.idCount and found.idCount > 1)
                and string.format(" |cff888888(+%d more id)|r", found.idCount - 1) or ""
            row.text:SetText(string.format("%s%s|r |cff666666%d|r%s%s",
                found.mine and "|cffffffff" or "|cffaaaaaa",
                found.name, found.spellID,
                dupes,
                (found.source and WHERE[found.source]) or ""))

            local color, verdict = SpellMark(found.spellID)
            local already = g and g.spells[found.spellID]
            row.state:SetText(already and "|cff8cd2ffin the list|r" or (color .. verdict .. "|r"))
            row.add:SetGrey(already and true or false)
            row:Show()
            y = y + 25
        end

        for i = #scanResults + 1, #scanRows do scanRows[i]:Hide() end
        scanHolder:SetHeight(math.max(1, y))
    end

    sink[#sink + 1] = scanHolder
    L:Add(scanHolder, 1, NotItems)
    p.scanHolder = scanHolder

    L:Gap(10)
    L:Header("In this group")
    L:Gap(2)

    -- A column heading over the stack box.
    --
    -- The box on its own was not discoverable, and that is a layout problem rather than
    -- a wording one: a small input at the right-hand end of a row, next to the reorder
    -- arrows and the remove button, reads as more furniture. Nothing on screen said
    -- what it was for, and a tooltip only helps somebody who already suspects there is
    -- something there.
    --
    -- Naming the column once, directly above it, is where anybody scanning the list
    -- looks first - and it costs one line rather than a label on every row.
    local colHead = CreateFrame("Frame", nil, content)
    local stacksHead = Label(colHead, "min stacks", "GameFontDisableSmall", C.faint)
    stacksHead:SetPoint("RIGHT", -84, 0)
    L:Add(colHead, 13, function()
        local g = G()
        return (g and g.watch ~= "items" and g.watch ~= "cooldown" and g.spellMode == "only"
                and #(g.spellOrder or {}) > 0) and true or false
    end)

    -- The rows are rebuilt into a fixed holder rather than added to the column, so
    -- adding a spell does not have to re-lay out everything above it.
    local holder = CreateFrame("Frame", nil, content)
    holder:SetHeight(1)

    -- One row shape for both modes.
    --
    -- Spells and items are the same row - icon, name, a note, reorder, remove - and
    -- the only thing that differs is which list the buttons act on. That is one
    -- branch inside three handlers, rather than a second set of rows with a second
    -- set of bugs.
    local function ListFor(grp)
        return (grp.watch == "items") and grp.itemOrder or grp.spellOrder
    end

    local function EnsureRow(i)
        local row = spellRows[i]
        if row then return row end

        row = CreateFrame("Frame", nil, holder)
        row:SetHeight(26)
        Backdrop(row, C.rowA, nil)

        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(20, 20)
        row.icon:SetPoint("LEFT", 4, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

        row.text = Label(row, "", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)

        row.state = Label(row, "", "GameFontDisableSmall", C.faint)
        -- Clear of the stack box, which now runs from -118 to -84. Anchored at -118
        -- exactly, the two touched.
        row.state:SetPoint("RIGHT", -123, 0)
        row.state:SetJustifyH("RIGHT")
        -- The name gives way to it rather than running underneath.
        row.text:SetPoint("RIGHT", row.state, "LEFT", -8, 0)
        row.text:SetWordWrap(false)

        -- Per-spell stack threshold. One box per row rather than a setting on the
        -- group, because a stack count belongs to a spell: a row holding Icicles and
        -- a dot wants a number on one of them and nothing on the other, and a single
        -- group-wide figure would have to mean "any of them", which is not what
        -- anybody asks for.
        --
        -- Blank is the off state and is what an untouched list shows, so the column
        -- costs nothing to ignore.
        local function CommitStacks(text)
            local grp = G()
            if not (grp and row.spellID) then return end
            -- The row this box belongs to is reused for whatever group is selected, and
            -- a commit can arrive AFTER the selection moved: typing a number and then
            -- clicking a different group in the list loses focus once the new group is
            -- already current, which would write the threshold onto the wrong aura.
            -- Rows record whose spell they are showing; a mismatch means this number is
            -- for a group nobody is looking at any more, and it is dropped.
            if row.ownerID and row.ownerID ~= selectedID then return end
            grp.spellStacks = grp.spellStacks or {}
            local n = tonumber(text)
            -- 1 is stored as nothing. Every aura that is up has one application, so a
            -- threshold of 1 can never come back false - keeping it would run three
            -- reads a frame to answer a settled question.
            grp.spellStacks[row.spellID] = (n and n > 1) and math.floor(n) or nil
            Apply()
            NAU.RefreshOptions()
        end

        row.stacks = EditBox(row, 18, CommitStacks, "any")
        -- Committed on losing focus as well as on Enter.
        --
        -- Enter alone is the bug this had: type 4, click away, and the number is simply
        -- gone - no error, nothing on screen, and the threshold reads as not working
        -- rather than as never saved. The name box on the Look tab already carries this
        -- for exactly the same reason and the note there says so; I did not carry it
        -- across, and the first thing anybody did with the feature hit it.
        row.stacks:SetScript("OnEditFocusLost", function(self) CommitStacks(self:GetText()) end)
        -- Wide enough for the placeholder, with the insets cut down from the shared
        -- default so "any" fits in a box this size. The placeholder is doing real work
        -- here: an empty input says nothing about what empty MEANS, and "any" says the
        -- spell draws at any stack count.
        row.stacks:SetWidth(34)
        row.stacks:SetTextInsets(3, 3, 0, 0)
        row.stacks:SetNumeric(true)
        row.stacks:SetMaxLetters(2)
        row.stacks:SetJustifyH("CENTER")
        row.stacks:SetPoint("RIGHT", -84, 0)
        row.stacks:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Only at this many stacks")
            GameTooltip:AddLine("The icon stays parked until the aura reaches this many "
                .. "applications. Blank or 1 means no threshold.", 1, 1, 1, true)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Needs the client to be answering about this spell's count. "
                .. "When it will not, the icon shows rather than hides - "
                .. "|cffffd479/na stacks|r says which of yours are readable.", 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        row.stacks:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local function Swap(delta)
            local grp, idx = G(), row.index
            if not grp then return end
            local list = ListFor(grp)
            local to = idx + delta
            if to < 1 or to > #list then return end
            list[idx], list[to] = list[to], list[idx]
            Apply()
            -- Items are drawn by us in list order, so a reorder is a rebuild there.
            if grp.watch == "items" then NAU.Display:Rebuild() end
            NAU.RefreshOptions()
        end

        row.up = Button(row, "^", 22, 18, function() Swap(-1) end)
        row.up:SetPoint("RIGHT", -56, 0)
        row.down = Button(row, "v", 22, 18, function() Swap(1) end)
        row.down:SetPoint("RIGHT", -32, 0)

        row.remove = Button(row, "x", 22, 18, function()
            local grp = G()
            if not grp then return end
            if grp.watch == "items" then
                DropItem(row.entry)
                return
            end
            grp.spells[row.spellID] = nil
            -- And its threshold. Left behind, it would be silently reapplied if the
            -- same spell were added back later - an icon that refuses to draw for a
            -- reason set weeks ago and no longer on screen anywhere.
            if grp.spellStacks then grp.spellStacks[row.spellID] = nil end
            for j, sid in ipairs(grp.spellOrder) do
                if sid == row.spellID then
                    table.remove(grp.spellOrder, j)
                    break
                end
            end
            Apply(); NAU.RefreshOptions()
        end)
        row.remove:SetPoint("RIGHT", -6, 0)

        -- Only meaningful on a spell row; an item row leaves self.spellID nil and
        -- the tooltip helper simply does not fire.
        AttachSpellTip(row, function(self) return self.spellID end)

        spellRows[i] = row
        return row
    end

    local function ItemRow(_, i)
        local row = EnsureRow(i)
        row.spellID = nil
        -- An item has charges, not applications, and nothing reads a stack count off
        -- one. An empty box on the row would read as "no threshold set" rather than
        -- "there is no such thing here".
        row.stacks:Hide()
        return row
    end

    holder.Refresh = function()
        local g = G()
        local y = 0

        -- ITEM MODE renders through this same list rather than a second one of its
        -- own.
        --
        -- There were two for a while - a "Tracking" block for items and this one for
        -- spells - and having both on screen made the tab read as though the two
        -- were different things. They are the same thing: what this aura is watching,
        -- in the order it draws them. One list, one place to remove from, and the
        -- reorder buttons come along for free.
        if g and g.watch == "items" then
            local order = g.itemOrder or {}
            for i, entry in ipairs(order) do
                local row = ItemRow(holder, i)
                local itemID = NAU.ResolveItem(entry)
                row.index = i
                row.entry = entry
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetPoint("TOPRIGHT", 0, -y)
                row.bgTex:SetColorTexture(unpack(i % 2 == 0 and C.rowB or C.rowA))
                row.icon:SetTexture(itemID and NAU.ItemIcon(itemID)
                    or "Interface\\Icons\\INV_Misc_QuestionMark")

                local slotLabel
                for _, t in ipairs(NAU.TRINKET_ENTRIES) do
                    if t.key == entry then slotLabel = t.label end
                end
                if slotLabel then
                    -- Named by the SLOT with its contents after: the slot is what was
                    -- chosen, the item is what it happens to hold today.
                    row.text:SetText(("|cff8cd2ff%s|r  |cff888888%s|r"):format(slotLabel,
                        itemID and (NAU.ItemName(itemID) or "?") or "empty"))
                    row.state:SetText("|cff888888follows your gear|r")
                else
                    row.text:SetText(("%s |cff666666%s|r"):format(
                        itemID and (NAU.ItemName(itemID) or "unknown item") or tostring(entry),
                        tostring(entry)))
                    local count = itemID and NAU.ItemCount(itemID)
                    row.state:SetText(count and ("|cff888888%d in bags|r"):format(count) or "")
                end

                row.up:SetGrey(i == 1)
                row.down:SetGrey(i == #order)
                row:Show()
                y = y + 27
            end
            for i = #order + 1, #spellRows do spellRows[i]:Hide() end
            holder:SetHeight(math.max(1, y))
            return y
        end

        local order = (g and g.spellOrder) or {}

        -- What is genuinely on the group's unit, so each row can say whether its id
        -- matches reality. This is the check that catches a cast id standing in for
        -- an aura id, which is the most common reason a list shows nothing.
        NAU.Display:RefreshAuraMaps()
        local liveMap = g and NAU.AuraMapBySpellID(g, g.unit) or nil

        for i, spellID in ipairs(order) do
            if g.spells[spellID] then
                local row = EnsureRow(i)

                row.index   = i
                row.spellID = spellID
                row.ownerID = selectedID
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetPoint("TOPRIGHT", 0, -y)
                row.bgTex:SetColorTexture(unpack(i % 2 == 0 and C.rowB or C.rowA))

                local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
                local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellID)
                row.icon:SetTexture(info and info.iconID or "Interface\\Icons\\INV_Misc_QuestionMark")

                -- When the id entered is the ability and the aura is something
                -- else, say so rather than quietly tracking a different number.
                local cooldown = (g.watch == "cooldown")
                local resolvedID = not cooldown and NAU.ResolvedNote(spellID)
                row.text:SetText(string.format("%s |cff666666%d|r%s",
                    name or "unknown spell", spellID,
                    resolvedID and (" |cff8cd2ff-> aura " .. resolvedID .. "|r") or ""))

                -- The threshold box. Only a spell list drawn as individual slots can
                -- carry one: a category group has no named spell to ask the client
                -- about, and "exclude" hands the whole list to the engine as a filter
                -- rather than giving each spell a slot of its own to park.
                local gated = (g.spellMode == "only") and not cooldown
                row.stacks:SetShown(gated)
                -- NOT while it has focus. A refresh can fire from anywhere - another
                -- widget, a spell being added, the aura map being re-read - and
                -- rewriting the box mid-type throws the half-typed number away under
                -- the cursor.
                if gated and not row.stacks:HasFocus() then
                    local want = g.spellStacks and tonumber(g.spellStacks[spellID])
                    row.stacks:SetText((want and want > 1) and tostring(math.floor(want)) or "")
                end

                local color, verdict = SpellMark(spellID)
                -- "Is it on the unit right now" beats "could it be read in theory"
                -- when something is not showing, so it wins the label when known.
                if cooldown then
                    -- Your own spell: there is no unit for it to be on.
                    row.state:SetText(NAU.SpellIsKnown(spellID) and "|cff80ff80you know this|r"
                                                                or "|cff888888not known right now|r")
                elseif liveMap and NAU.MatchListedSpell(liveMap, spellID) then
                    row.state:SetText("|cff80ff80on " .. g.unit .. " now|r")
                elseif liveMap then
                    row.state:SetText("|cff888888not on " .. g.unit .. "|r  " .. color .. verdict .. "|r")
                else
                    row.state:SetText(color .. verdict .. "|r")
                end

                row.up:SetGrey(i == 1)
                row.down:SetGrey(i == #order)
                row:Show()
                y = y + 27
            end
        end

        for i = #order + 1, #spellRows do spellRows[i]:Hide() end
        holder:SetHeight(math.max(1, y))
        return y
    end

    sink[#sink + 1] = holder
    L:Add(holder, 1)   -- real height comes from Refresh; Layout reads it back below
    p.spellHolder = holder

    L:Gap(8)

    -- Where the stack threshold is, and - more useful - why it is not there.
    --
    -- An invisible control is worse than an absent one. The box exists only in "Only
    -- these" mode, because that is the mode that gives each spell a slot of its own to
    -- park, so a group on any other mode shows no box at all and the feature reads as
    -- missing rather than as unavailable. This is the one place somebody looking for it
    -- will be standing, so it answers them here instead of leaving them to guess.
    L:Hint(function()
        local g = G()
        if not g then return "" end
        if g.spellMode == "only" then
            return "The small box on each row is a |cffffd479stack threshold|r. Blank shows "
                .. "that spell\nalways; a number keeps its icon parked until the aura "
                .. "reaches that many\nstacks, with its place in the row kept either way.\n\n"
                .. "It needs the game to answer about that spell's count, which varies by "
                .. "spell\nand by fight. Where it will not answer the icon shows rather "
                .. "than hides -\n|cffffd479/na stacks|r says which of yours are readable "
                .. "right now."
        end
        return "|cffffd479Stack thresholds live on this list, in |rOnly these|cffffd479 "
            .. "mode.|r Each spell gets\na box for \"do not show this one under N stacks\". "
            .. "The other modes hand the whole\nlist to the game as a filter, so there is "
            .. "no per-spell icon to hold back."
    end, AuraMode)

    L:Gap(10, AuraMode)
    L:Hint("|cff80ff80shown by the game|r - the icon is drawn by Blizzard's aura engine, so it\n" ..
           "keeps working in raids and keys no matter how secret the aura is.\n\n" ..
           "|cffffd479cannot auto-hide|r - it still displays exactly the same. The game will\n" ..
           "not say whether this one is up, so a group holding it is never put away as\n" ..
           "empty.", AuraMode)
end

--------------------------------------------------------------------------------
-- Load
--
-- WHEN a group is active, as opposed to what it shows. Modelled on the tab
-- WeakAuras keeps for the same job, cut to the conditions that earn a row: theirs
-- has fifty-nine, most of which answer questions like "which realm am I on".
--
-- The two headings are not cosmetic - they are the two tiers the client forces on
-- us. "While playing" and "Where" decide whether a group is BUILT, and are only
-- ever acted on out of combat because building an aura slot mid-fight is refused.
-- "Right now" only shows and hides something that already exists, so it is free to
-- change mid-pull. Saying so on the tab is cheaper than the bug report that comes
-- from a player expecting a group to appear the instant they mount up in a fight.
--------------------------------------------------------------------------------

-- Built once. GetClassInfo walks the client's class table, which does not change.
local classEntries
local function ClassEntries()
    if classEntries then return classEntries end
    classEntries = {}
    local count = GetNumClasses and GetNumClasses() or 0
    for i = 1, count do
        local className, classFile = GetClassInfo(i)
        if className and classFile then
            -- Class colour if the client will give one, plain text if not. A
            -- coloured list is much faster to pick from and costs nothing to lose.
            local label = className
            local ok, colour = pcall(function()
                return C_ClassColor and C_ClassColor.GetClassColor(classFile)
            end)
            if ok and colour and colour.GenerateHexColor then
                label = "|c" .. colour:GenerateHexColor() .. className .. "|r"
            end
            -- `plain` is the uncoloured name, for the closed button. Colour codes are
            -- ten characters that do not draw, so a face built from the labels
            -- overflows long before it looks like it should.
            classEntries[#classEntries + 1] =
                { key = classFile, label = label, plain = className }
        end
    end
    return classEntries
end

function BUILDERS.load(p)
    sink = p.widgets
    local content = p.content
    local L = NewColumn(content, 0, COL_W)
    local R = NewColumn(content, COL_W + COL_GAP, COL_W)
    p.cols = { L, R }

    -- Reads and writes one of the four structural sets. Empty means any, so the
    -- setter deletes rather than storing false: a set of falses is not empty and
    -- would read as "this group loads nowhere".
    local function SetOf(key)
        local g = G()
        if not g then return nil end
        g.load = g.load or {}
        g.load[key] = g.load[key] or {}
        return g.load[key]
    end
    local function Has(key, member)
        local set = SetOf(key)
        return set and set[member] == true
    end
    local function Toggle(key, member)
        local set = SetOf(key)
        if not set then return end
        set[member] = (not set[member]) or nil
        -- Structural: which groups exist can have just changed.
        NAU.Display:Rebuild()
    end
    local function Picker(col, prefix, setKey, entries)
        col:Add(MultiPicker(content, prefix, entries,
            function(member) return Has(setKey, member) end,
            function(member) Toggle(setKey, member) end), 26)
    end

    ------------------------------------------------------------------ left column
    -- First, because it is the bluntest of the load conditions and it outranks every
    -- one below it. Off means never, whatever the ten conditions under it say - so
    -- reading this tab top to bottom now answers "is this thing on" before it starts
    -- explaining when.
    L:Header("On or off")

    L:Add(Check(content, "Enabled",
        function() return G() and G().enabled end,
        function(v)
            NAU.SetEnabled(G(), v)
            NAU.Display:Rebuild()
            RebuildGroupList()
            NAU.RefreshOptions()
        end,
        "Off means this never loads, whatever the conditions below say. "
        .. "The conditions decide WHEN; this decides whether at all."), ROW_H)

    L:Hint("Everything below decides |cffffd479when|r. This decides |cffffd479whether at all|r.")

    L:Header("While playing")

    -- ONE list: classes, with each class's specs under it as you tick it.
    --
    -- These were two separate controls, and the spec one could only ever list the
    -- specs of whoever was logged in. Settings are shared across characters, so a
    -- group set up on a paladin showed a priest a spec picker with nothing ticked -
    -- reading as "loads on no specs at all", which is the one answer that is flatly
    -- wrong, and which could not be corrected from that character even once you had
    -- worked out what it meant.
    --
    -- Reading the specs out of the client's class table instead of off the player
    -- makes every spec of every class selectable from anywhere, which removes the
    -- separate control, the note explaining it, and the whole failure mode.
    --
    -- A class's specs appear when the class is ticked, OR when any of its specs is -
    -- the second half matters, because it is what keeps an existing selection visible
    -- and fixable rather than hidden behind a row nobody has any reason to tick.
    local function ClassOn(classFile)
        local set = SetOf("classes")
        return set and set[classFile] == true
    end

    local function SpecOn(specID)
        local g = G()
        return g and g.specs and g.specs[specID] == true
    end

    local function AnySpecOn(classFile)
        for _, s in ipairs(NAU.SpecsForClass(classFile)) do
            if SpecOn(s.id) then return true end
        end
        return false
    end

    local function ClassSpecEntries()
        local out = {}
        for _, c in ipairs(ClassEntries()) do
            out[#out + 1] = { key = c.key, label = c.label }
            if ClassOn(c.key) or AnySpecOn(c.key) then
                for _, s in ipairs(NAU.SpecsForClass(c.key)) do
                    out[#out + 1] = { key = s.id, label = s.name, indent = true }
                end
            end
        end
        return out
    end

    -- Classes are strings and specs are numbers, so one key space holds both and the
    -- toggle can tell them apart without a parallel table saying which is which.
    local function ClassSpecSet(key)
        if type(key) == "number" then return SpecOn(key) end
        return ClassOn(key)
    end

    local function ToggleClassSpec(key)
        local g = G()
        if not g then return end

        if type(key) == "number" then
            g.specs = g.specs or {}
            g.specs[key] = (not g.specs[key]) or nil
            -- A spec implies its class. Without this the group would be filtered to a
            -- spec of a class it does not name, which GroupLoads reads - correctly -
            -- as no filter at all, so ticking a spec would appear to do nothing.
            if g.specs[key] then
                local classFile = NAU.ClassOfSpec(key)
                local set = SetOf("classes")
                if classFile and set then set[classFile] = true end
            end
        else
            local set = SetOf("classes")
            if not set then return end
            set[key] = (not set[key]) or nil
            -- Unticking a class takes its specs with it. Leaving them would hold the
            -- row open with ticks in it and no class above them - a filter still in
            -- force that reads as switched off.
            if not set[key] and g.specs then
                for _, s in ipairs(NAU.SpecsForClass(key)) do g.specs[s.id] = nil end
            end
        end

        -- Structural: which groups exist can have just changed.
        NAU.Display:Rebuild()
    end

    -- What the closed button says. Specs are named where a class has been narrowed to
    -- some of them, because "Paladin" and "Paladin, Holy only" are different answers
    -- and the difference is the whole reason for the nesting.
    local function ClassSpecFace()
        local parts, classes = {}, 0
        for _, c in ipairs(ClassEntries()) do
            if ClassOn(c.key) then
                classes = classes + 1
                local specs = {}
                for _, s in ipairs(NAU.SpecsForClass(c.key)) do
                    if SpecOn(s.id) then specs[#specs + 1] = s.name end
                end
                if #specs == 0 then
                    parts[#parts + 1] = c.plain or c.key
                elseif #specs == 1 then
                    parts[#parts + 1] = specs[1] .. " " .. (c.plain or c.key)
                else
                    parts[#parts + 1] = (c.plain or c.key) .. " (" .. #specs .. " specs)"
                end
            end
        end
        if classes == 0 then return "|cff888888Any|r" end
        if classes <= 2 then return table.concat(parts, ", ") end
        return classes .. " classes"
    end

    L:Add(MultiPicker(content, "Class", ClassSpecEntries,
        ClassSpecSet, ToggleClassSpec, ClassSpecFace), 26)

    L:Header("Where")

    Picker(L, "Group",      "groupTypes", NAU.GROUPTYPES)
    Picker(L, "Content",    "content",    NAU.CONTENT)
    Picker(L, "Difficulty", "difficulty", NAU.DIFFICULTIES)

    L:Hint("Picking any difficulty means the group is off in the open world, where\n" ..
           "there is no difficulty to match.")

    ----------------------------------------------------------------- right column
    R:Header("Right now")

    for _, c in ipairs(NAU.LIVE) do
        local key = c.key
        -- Each condition's own wording, so the row reads as one statement:
        -- "Mounted: Only while not mounted". The shared ignore/yes/no it replaced
        -- left "Mounted: no" meaning either "not mounted" or "do not check".
        R:Add(Dropdown(content, c.label, c.choices or NAU.TRISTATE,
            function()
                local g = G()
                return (g and g.load and g.load[key]) or "any"
            end,
            function(v)
                local g = G()
                if not g then return end
                g.load = g.load or {}
                g.load[key] = (v ~= "any") and v or nil
                -- No Rebuild. These are the live conditions: the group already
                -- exists and this only decides whether it is drawn, so the
                -- ApplySettings the dropdown runs on its own is the whole job -
                -- and unlike a rebuild it is safe during a fight.
            end), 26)
        -- No hint line. Each row states both of its answers in full, so a footnote
        -- under it was repeating the control in worse words.
    end

    R:Gap(6)
    -- No explanatory text here any more. The rows say what they do in full - "Only
    -- while not mounted" needs no footnote - and the readout below reports the one
    -- thing that is not derivable from them: that this window being open is why an
    -- aura you have just filtered out is still on screen.

    ------------------------------------------------------------------- right now
    -- The answer to "why is this not showing", on the tab that caused it. Everything
    -- above says what the group WANTS; this says what is true, and which of the two
    -- halves is currently vetoing it.
    R:Gap(8)
    local stateFS = Label(content, "", "GameFontDisableSmall", C.faint)
    stateFS.Refresh = function()
        local g = G()
        if not g then stateFS:SetText("") return end
        local built   = NAU.GroupLoads(g)
        local visible = built and NAU.GroupVisible(g)
        local verdict
        if not g.enabled then
            verdict = "|cffff8080disabled|r - see Enabled at the top of this tab"
        elseif not built then
            verdict = "|cffff8080not loaded|r - a condition above does not match"
        elseif NAU.HiddenBy and NAU.HiddenBy() then
            -- The account-wide hide, said in the same breath as the per-aura ones:
            -- otherwise an aura that vanished on take-off reads as a broken group.
            local why = ({ flying = "flying", vehicle = "in a vehicle",
                           petBattle = "in a pet battle" })[NAU.HiddenBy()] or NAU.HiddenBy()
            verdict = "|cffffd479hidden while " .. why .. "|r - every aura is, see below. "
                .. "It is only on screen because this window is open"
        elseif not visible then
            -- Says the contradiction out loud rather than letting you find it.
            --
            -- Previews are forced on while this window is open, so a Right now
            -- condition can be correctly refusing an aura that is nonetheless on
            -- screen in front of you. Reporting only "hidden" while you can see it is
            -- how a working filter gets reported as broken.
            verdict = "|cffffd479a Right now condition does not match|r - it would be "
                .. "hidden, and is only on screen because this window is open"
        else
            verdict = "|cff80ff80loaded and showing|r"
        end
        stateFS:SetText(("Right now: %s\n|cff666666%s, %s, %s%s|r"):format(
            verdict,
            NAU.GroupType(),
            NAU.ContentType(),
            NAU.DifficultyBucket() or "no difficulty",
            InCombatLockdown() and ", in combat" or ""))
    end
    sink[#sink + 1] = stateFS
    stateFS:SetWordWrap(true)
    R:Add(stateFS, 34)
    -- Two lines or four, depending on the answer.
    R.items[#R.items].measure = true

    local clearBtn = Button(content, "Clear all conditions", 160, 24, function()
        local g = G()
        if not g then return end
        if g.specs then wipe(g.specs) end
        g.load = {}
        NAU.Display:Rebuild()
        NAU.RefreshOptions()
    end)
    sink[#sink + 1] = clearBtn
    R:Add(clearBtn, 28)

    ------------------------------------------------------------------ every aura
    -- Not a property of the selected aura: these take EVERY aura off the screen. They
    -- sit here because this is the tab that answers "when is it shown", and the header
    -- says they are global so nobody hunts for the per-aura version. Like the Right
    -- now rows they only hide; placing and this window being open still show
    -- everything, or you could not set anything up on a flying mount.
    R:Header("Every aura")
    for _, opt in ipairs(NAU.HIDE_OPTIONS or {}) do
        local key = opt.key
        R:Add(Check(content, opt.label,
            function() return NAU.db and NAU.db.hideWhen and NAU.db.hideWhen[key] end,
            function(v)
                NAU.db.hideWhen = NAU.db.hideWhen or {}
                NAU.db.hideWhen[key] = v and true or false
                if NAU.RecheckHide then NAU.RecheckHide() end
                NAU.Display:UpdateAll()
            end,
            opt.tip), ROW_H)
    end
    R:Hint("Applies to every aura, not just this one.")
end

--------------------------------------------------------------------------------
-- Window
--------------------------------------------------------------------------------

local tabs = {}

local function SelectTab(key)
    currentKey = key
    if NAU.char then NAU.char.lastTab = key end
    for _, tab in ipairs(tabs) do
        local on = (tab.key == key)
        tab.underline:SetShown(on)
        tab.text:SetTextColor(unpack(on and C.gold or C.faint))
    end
    for k, p in pairs(panels) do
        p.panel:SetShown(k == key)
    end
    NAU.RefreshOptions()
end

local function BuildTabs(parent)
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetHeight(26)

    local x = 0
    for _, entry in ipairs(TABS) do
        local tab = CreateFrame("Button", nil, strip)
        tab.key = entry.key
        tab:SetHeight(24)

        tab.text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        tab.text:SetPoint("CENTER", 0, 1)

        -- Measured against the WIDEST label this tab can ever show, then set back to
        -- the one it starts on. A tab that renames itself must not resize itself: the
        -- strip is laid out left to right at fixed offsets, so a width that changed
        -- would slide every tab after it whenever a display mode was ticked.
        tab.text:SetText(entry.widest or entry.label)
        local w = math.max(60, tab.text:GetStringWidth() + 26)
        tab.text:SetText(entry.label)

        tab:SetWidth(w)
        tab:SetPoint("LEFT", x, 0)

        tab.underline = tab:CreateTexture(nil, "OVERLAY")
        tab.underline:SetPoint("BOTTOMLEFT", 4, 0)
        tab.underline:SetPoint("BOTTOMRIGHT", -4, 0)
        tab.underline:SetHeight(2)
        tab.underline:SetColorTexture(unpack(C.accent))
        tab.underline:Hide()

        tab:SetScript("OnClick", function() SelectTab(entry.key) end)
        tab:SetScript("OnEnter", function(self)
            if self.key ~= currentKey then self.text:SetTextColor(1, 1, 1) end
        end)
        tab:SetScript("OnLeave", function(self)
            self.text:SetTextColor(unpack(self.key == currentKey and C.gold or C.faint))
        end)

        x = x + w + 2
        tabs[#tabs + 1] = tab
    end

    strip:SetWidth(x)
    return strip
end

local function BuildWindow()
    local f = CreateFrame("Frame", "nugsAurasOptions", UIParent)
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    -- Dragging is installed by HeaderBar below, which owns the title bar and so is the
    -- one place that knows both the handle and the window it moves.
    Backdrop(f, C.bg, 1)
    tinsert(UISpecialFrames, "nugsAurasOptions")
    window = f

    HeaderBar(f, "nugsAuras", "v" .. NAU.version)

    ---------------------------------------------------------------- group list
    local left = Panel(f, { 0.05, 0.05, 0.05, 0.9 })
    left:SetPoint("TOPLEFT", 10, -38)
    -- Room for TWO rows of buttons underneath, plus the bottom bar. Raised from 78
    -- when the block went from one row to two; leaving it would have put the second
    -- row through the unlock button.
    left:SetPoint("BOTTOMLEFT", 10, 106)
    left:SetWidth(LEFT_W)

    local listTitle = Label(left, "Groups", "GameFontNormal", C.accent)
    listTitle:SetPoint("TOPLEFT", 10, -8)

    groupList = ScrollArea(left)
    groupList:SetPoint("TOPLEFT", 6, -30)
    groupList:SetPoint("BOTTOMRIGHT", -6, 6)
    groupList.content:SetWidth(LEFT_W - 15)

    -- New makes an AURA. Add group makes the box you put auras in.
    --
    -- Two buttons rather than one that asks which, because the two are not equally
    -- common: almost everything anybody makes is an aura, and a chooser in front of
    -- the button people press every time is a click charged on the wrong thing.
    -- Two rows of two, not four across.
    --
    -- Four fitted when there were three of them. Adding "Add group" took the row to
    -- 296 pixels inside a 236 pixel column, so Delete ran off the end and under the
    -- panel beside it - which reads as a drawing bug rather than as "this does not
    -- fit", because the button is still there and still clickable.
    --
    -- Sized off LEFT_W rather than by eye, so the next button added to this block
    -- cannot silently do the same thing again.
    local BTN_W = math.floor((LEFT_W - 4) / 2)

    local newBtn = Button(f, "New", BTN_W, 22, function()
        local id = NAU.NewGroup()
        -- Straight into whatever container is selected, or into the one the selected
        -- aura is already in. Making an aura while a group is highlighted and having
        -- it land loose on the other side of the screen is the sort of thing you have
        -- to undo by hand every time.
        local sel = G()
        if sel then
            NAU.SetParent(id, NAU.IsContainer(sel) and selectedID or sel.parent)
        end
        NAU.Display:Rebuild()
        SelectGroup(id)
    end)
    newBtn:SetPoint("TOPLEFT", left, "BOTTOMLEFT", 0, -6)

    local groupBtn = Button(f, "Add group", BTN_W, 22, function()
        local id = NAU.NewContainer()
        NAU.Display:Rebuild()
        SelectGroup(id)
    end)
    groupBtn:SetPoint("LEFT", newBtn, "RIGHT", 4, 0)

    local dupBtn = Button(f, "Duplicate", BTN_W, 22, function()
        local g = G()
        if not g then return end
        local seed = NAU.DeepCopy(g)
        seed.name = g.name .. " copy"
        seed.y = (g.y or 0) - 60
        local id = NAU.NewGroup(seed)
        NAU.Display:Rebuild()
        SelectGroup(id)
    end)
    dupBtn:SetPoint("TOPLEFT", newBtn, "BOTTOMLEFT", 0, -4)

    local delBtn = Button(f, "Delete", BTN_W, 22, function()
        if not selectedID then return end
        NAU.DeleteGroup(selectedID)
        selectedID = NAU.db.groupOrder[1]
        NAU.Display:Rebuild()
        SelectGroup(selectedID)
    end)
    delBtn:SetPoint("LEFT", dupBtn, "RIGHT", 4, 0)

    -------------------------------------------------------------- right panels
    tabStrip = BuildTabs(f)
    tabStrip:SetPoint("TOPLEFT", left, "TOPRIGHT", 10, -2)

    -- One panel per tab, each owning its own scroll frame, so switching tabs does
    -- not carry another tab's scroll position with it.
    for _, entry in ipairs(TABS) do
        local panel = Panel(f, { 0.05, 0.05, 0.05, 0.9 })
        panel:SetPoint("TOPLEFT", left, "TOPRIGHT", 10, -30)
        panel:SetPoint("BOTTOMRIGHT", -10, 44)

        local scroll = ScrollArea(panel)
        scroll:SetPoint("TOPLEFT", 10, -10)
        scroll:SetPoint("BOTTOMRIGHT", -10, 10)
        scroll.content:SetWidth(CONTENT_W)

        local p = { panel = panel, scroll = scroll, content = scroll.content, widgets = {} }
        panels[entry.key] = p
        BUILDERS[entry.key](p)
    end

    ---------------------------------------------------------------- bottom bar
    unlockBtn = Button(f, "", 128, 22, function()
        NAU.Display:ToggleLock(not NAU.db.locked)
    end)
    unlockBtn:SetPoint("BOTTOMLEFT", 10, 12)

    -- "Sample icons" used to sit here. Previews are automatic now - opening this
    -- window shows every loaded aura, and the eye on each row turns one off - so the
    -- button was a thing you had to press to get the behaviour you already wanted.
    -- /na test remains, for previewing with this window shut.
    local diagBtn = Button(f, "Diagnostics", 100, 22, function()
        NAU.Diagnose()
    end)
    diagBtn:SetPoint("LEFT", unlockBtn, "RIGHT", 6, 0)

    -- Spell ids on tooltips, in the corner rather than buried on the Spells tab.
    --
    -- It is not a property of an aura, or of the spell list, or of anything else on
    -- that tab - it changes how the whole GAME's tooltips read. A window-level
    -- switch belongs at window level, and this is the thing people flip on to find an
    -- id and off again once they have it, which wants one click and no navigation.
    --
    -- The label says what pressing it will DO, not what the state is. "Show" while
    -- they are hidden reads unambiguously; a checkbox in a corner would leave you
    -- working out which way round it is.
    tipsBtn = Button(f, "", 168, 22, function()
        if not NAU.db then return end
        NAU.db.spellTips = not NAU.db.spellTips
        NAU.RefreshOptions()
    end)
    tipsBtn:SetPoint("BOTTOMRIGHT", -10, 12)

    local hint = Label(f, "|cff8cd2ff/na|r for commands", "GameFontDisableSmall", C.faint)
    hint:SetPoint("RIGHT", tipsBtn, "LEFT", -10, 0)
    hint:SetJustifyH("RIGHT")

    -- Every setting on the right acts on the selected group, so with no groups at
    -- all there is nothing for them to act on. The panels are hidden rather than
    -- greyed, because a hidden control cannot be clicked into a nil.
    emptyLabel = Label(f, "No groups yet.\n\nPress |cffffd479New|r to make one.",
                       "GameFontDisableSmall", C.faint)
    emptyLabel:SetPoint("TOPLEFT", left, "TOPRIGHT", 24, -40)
    emptyLabel:SetJustifyH("LEFT")
    emptyLabel:Hide()

    f:SetScript("OnShow", function()
        -- FIRST, and inside this handler rather than hooked onto it. See
        -- f.nugsAssertDrag: a HookScript set before this SetScript is thrown away by
        -- it, which is how the previous attempt at this fix came to never run.
        if f.nugsAssertDrag then f.nugsAssertDrag() end
        NAU.Display:SetPreview(true)
        RebuildGroupList()
        NAU.RefreshOptions()
    end)
    -- HookScript, NOT SetScript. InstallMove already hooked OnHide to end a move that
    -- outlives the window closing, and a SetScript here would throw it away without a
    -- word - which is exactly what happened for two releases running. dragcheck's
    -- HOOKKILL rule caught this line the moment it was written; it is not left to
    -- anybody remembering.
    f:HookScript("OnHide", function()
        NAU.Display:SetPreview(false)
    end)

    selectedID = (NAU.char and NAU.char.lastGroup and NAU.db.groups[NAU.char.lastGroup])
                 and NAU.char.lastGroup or NAU.db.groupOrder[1]

    SelectTab((NAU.char and NAU.char.lastTab and panels[NAU.char.lastTab])
              and NAU.char.lastTab or "filter")

    -- CreateFrame hands back a *shown* frame, so without this the first /na would
    -- toggle the brand new window straight back off.
    f:Hide()
end

RelayoutAll = function()
    local p = panels[currentKey]
    if not p then return end

    -- The self-sizing blocks are measured after their own refresh rather than being
    -- given a height up front, so the column flows around whatever they turned out
    -- to be.
    -- Not ipairs over a list of them: any may be nil and ipairs would stop at the
    -- first hole, silently leaving the rest measured at 1px - which is what a block
    -- that has not been measured looks like, and what makes everything under it draw
    -- on top of it.
    --
    -- The item lists were added and NOT registered here, which is exactly that: the
    -- bag picker and the tracked list both declared a height of 1 and everything
    -- below them piled into the same few pixels.
    local selfSizing = { p.spellHolder, p.scanHolder, p.bagHolder }
    for i = 1, 3 do
        local holder = selfSizing[i]
        if holder then
            for _, item in ipairs(p.cols[1].items) do
                if item.region == holder then
                    item.h = holder:GetHeight()
                end
            end
        end
    end

    local h = 0
    for _, col in ipairs(p.cols or {}) do
        h = math.max(h, col:Layout())
    end
    p.content:SetHeight(h + 12)
    p.scroll:UpdateBar()
end

function NAU.RefreshOptions()
    if not window or not NAU.db then return end

    -- The selection can go stale when a group is deleted from the slash command.
    if selectedID and not NAU.db.groups[selectedID] then
        selectedID = NAU.db.groupOrder[1]
    end
    if not selectedID then
        selectedID = NAU.db.groupOrder[1]
    end

    local hasGroup = G() ~= nil

    -- The display tab renames itself to whatever the group is drawn as.
    for _, tab in ipairs(tabs) do
        if tab.key == "display" then tab.text:SetText(DisplayTabLabel(G())) end
    end

    if emptyLabel then emptyLabel:SetShown(not hasGroup) end
    if tabStrip then tabStrip:SetShown(hasGroup) end
    for key, panel in pairs(panels) do
        panel.panel:SetShown(hasGroup and key == currentKey)
    end
    if not hasGroup then
        if unlockBtn then
            unlockBtn:SetLabel(NAU.db.locked and "Unlock to drag" or "Lock in place")
        end
        -- Set here too: with no groups at all this function returns early, and the
        -- button would keep whatever label it was created with - which is none.
        if tipsBtn then
            tipsBtn:SetLabel(NAU.db.spellTips and "Hide spell id tooltips"
                                              or "Show spell id tooltips")
        end
        return
    end

    -- Two whole tabs mean nothing on a container: it has no spells and draws no
    -- icons. Swapped for one line rather than gated row by row - forty `show`
    -- predicates would all say the same thing, and the row that got missed would be
    -- a control editing a setting that is never read.
    --
    -- The TABS stay. The strip is laid out at fixed offsets, so removing one leaves
    -- a hole, and a tab that comes and goes as you click down the list is worse than
    -- one that explains itself.
    local isContainer = NAU.IsContainer(G())
    for key, p in pairs(panels) do
        local blocked = isContainer and (key == "spells" or key == "look")
        if blocked and not p.note then
            p.note = Label(p.panel, "", "GameFontDisableSmall", C.faint)
            p.note:SetPoint("TOPLEFT", 16, -16)
            p.note:SetPoint("RIGHT", -16, 0)
            p.note:SetJustifyH("LEFT")
            p.note:SetWordWrap(true)
        end
        if p.note then
            p.note:SetShown(blocked)
            if blocked then
                p.note:SetText(key == "spells"
                    and ("A |cffffd479group|r holds auras; it has no spells of its own.\n\n"
                         .. "Pick one of the auras inside it to choose what that one shows.")
                    or  ("A |cffffd479group|r draws nothing of its own, so it has no look.\n\n"
                         .. "Each aura inside it keeps its own icons, colours and fonts. Where\n"
                         .. "they sit relative to each other is on the |cffffd479Layout|r tab."))
            end
        end
        p.scroll:SetShown(not blocked)
    end

    local p = panels[currentKey]
    if p then
        for _, w in ipairs(p.widgets) do
            if w.Refresh then w.Refresh() end
        end
    end
    if unlockBtn then
        unlockBtn:SetLabel(NAU.db.locked and "Unlock to drag" or "Lock in place")
    end
    -- The label says what pressing it will do, not what the state is.
    if tipsBtn then
        tipsBtn:SetLabel(NAU.db.spellTips and "Hide spell id tooltips"
                                          or "Show spell id tooltips")
    end
    RelayoutAll()
end

--------------------------------------------------------------------------------
-- Move bar
--
-- Placing things means dragging boxes that the settings window is usually sitting on
-- top of, so the window had to be shoved aside first and dragged back after. The
-- window gets out of the way on its own now: unlocking hides it and puts up a small
-- bar instead, and locking brings it back exactly where it was.
--
-- It is deliberately not a saved position. It moves if it is in the way, and starts
-- near the top of the screen next time; persisting it would mean a new saved
-- variable, and a setting nobody would ever go looking for.
--------------------------------------------------------------------------------
local moveBar

local function BuildMoveBar()
    local f = CreateFrame("Frame", "nugsAurasMoveBar", UIParent)
    f:SetSize(246, 78)
    f:SetPoint("TOP", UIParent, "TOP", 0, -60)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    -- The same drag treatment as the settings window, from the same function.
    --
    -- This bar is the likeliest frame in the addon to be hidden mid-move: the settings
    -- window hides it the moment it opens. Giving it its own copy of the guard is how
    -- this bug kept surviving - three fixes in three handlers, each leaving the others
    -- alone - so it gets the one that is already written instead.
    NAU.InstallMove(f, { label = "the move bar" })
    Backdrop(f, C.bg, 1)

    -- Storm-blue edge, so a floating bar reads as sitting on top of the world rather
    -- than being part of it. nugsCooldownPulse gets the same from its PopupChrome
    -- helper; this file has no such helper, so it is drawn here.
    for _, p in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
                         { "TOPLEFT", "BOTTOMLEFT", "v" }, { "TOPRIGHT", "BOTTOMRIGHT", "v" } }) do
        local edge = f:CreateTexture(nil, "OVERLAY")
        edge:SetPoint(p[1]); edge:SetPoint(p[2])
        if p[3] == "h" then edge:SetHeight(1) else edge:SetWidth(1) end
        edge:SetColorTexture(0.35, 0.72, 1.00, 0.55)
    end

    local title = Label(f, "Placing your groups", "GameFontNormal", C.accent)
    title:SetPoint("TOPLEFT", 10, -9)

    local hint = Label(f, "Drag each blue box to where you want it.", "GameFontDisableSmall", C.faint)
    hint:SetPoint("TOPLEFT", 10, -28)

    -- Lock is the way out of this state, so it is first and it is the wide one.
    local lockBtn = Button(f, "Lock groups", 110, 22, function()
        NAU.Display:ToggleLock(true)
    end)
    lockBtn:SetPoint("BOTTOMLEFT", 10, 10)

    local extra0 = Button(f, "Sample icons", 100, 22, function()
        NAU.Display:Test()
    end)
    extra0:SetPoint("LEFT", lockBtn, "RIGHT", 6, 0)

    -- Escape locks rather than just dismissing the bar. Hiding it while things were
    -- still unlocked would leave the state with nothing on screen to end it.
    ListenForKeys(f)
    f:SetScript("OnKeyDown", function(self, key)
        if key == "ESCAPE" and not InCombatLockdown() then
            SafePropagate(self, false)
            NAU.Display:ToggleLock(true)
        else
            SafePropagate(self, true)
        end
    end)

    return f
end

-- Whether the settings window was open when things were unlocked, so locking can put
-- it back only if it was there to begin with. Unlocking from the slash command with
-- nothing open should not conjure a window on lock.
local windowWasOpen = false

function NAU.OnLockChanged(locked)
    if not locked then
        if window and window:IsShown() then
            windowWasOpen = true
            window:Hide()
        end
        moveBar = moveBar or BuildMoveBar()
        SafePropagate(moveBar, true)
        moveBar:Show()
    else
        if moveBar then moveBar:Hide() end
        if windowWasOpen then
            windowWasOpen = false
            if window then window:Show() end
        end
    end
end

-- Builds the window once and hooks it once. Hooked here rather than inside
-- BuildWindow because moveBar is declared in this block: a closure written above its
-- declaration would bind to a nil global instead, silently, until somebody clicked.
--
-- The two hooks keep the pair consistent whichever one the player acts on. Opening
-- settings while unlocked should not leave two lock buttons on screen, and closing
-- settings while unlocked should put the bar back rather than leaving the state with
-- no way out of it.
--------------------------------------------------------------------------------
-- "Why can I not drag the window"
--
-- This has broken several times, always silently, always for a different reason -
-- something anchored over the title bar, a click-catcher left up, a flag cleared.
-- Every fix was for one instance of it and none of them stopped the next.
--
-- So the addon checks itself now. It runs on every open and says what is wrong in
-- chat, which turns a bug you can only describe as "it feels broken" into a named
-- frame. It cannot prevent a regression; it can stop one being invisible, which is
-- the part that has cost the most.
--------------------------------------------------------------------------------
function NAU.CheckDraggable(quiet)
    if not window then
        if not quiet then NAU.Print("the options window has not been built yet.") end
        return {}
    end
    local header = window.nugsHeader
    local problems = {}

    if not window:IsMovable()      then problems[#problems+1] = "the window is not movable" end
    if not window:IsMouseEnabled() then problems[#problems+1] = "the window does not take the mouse" end
    if header then
        if not header:IsShown()         then problems[#problems+1] = "the title bar is hidden" end
        if not header:IsMouseEnabled()  then problems[#problems+1] = "the title bar does not take the mouse" end
    else
        problems[#problems+1] = "there is no title bar"
    end

    -- Anything mouse-enabled sitting on top of the title bar. This is the failure
    -- that keeps recurring, and it is only findable by measuring: the offending
    -- frame is usually doing its job perfectly, just twenty pixels too high.
    if header and header:GetLeft() then
        local hl, hr = header:GetLeft(), header:GetRight()
        local ht, hb = header:GetTop(),  header:GetBottom()
        local hLevel = header:GetFrameLevel()

        -- All the way down, not just the direct children. The frame that covers the
        -- title bar is as likely to be a button inside a panel as the panel itself,
        -- and "we checked the top level" is how this stayed hidden last time.
        local function Walk(frame, depth)
            if depth > 6 then return end
            for _, child in ipairs({ frame:GetChildren() }) do
                if child ~= header and child:IsShown() then
                    if child:IsMouseEnabled() and child:GetFrameLevel() >= hLevel then
                        local l, r = child:GetLeft(), child:GetRight()
                        local t, b = child:GetTop(),  child:GetBottom()
                        if l and r and t and b and r > hl and l < hr and t > hb and b < ht then
                            local name = "a frame"
                            pcall(function() name = child:GetDebugName() or name end)
                            problems[#problems+1] =
                                ("%s covers the title bar (level %d, title bar is %d)")
                                :format(name, child:GetFrameLevel(), hLevel)
                        end
                    end
                    Walk(child, depth + 1)
                end
            end
        end
        Walk(window, 1)
    end

    -- A click-catcher left up. Invisible, full screen, eats everything.
    for i, catcher in ipairs(catchers) do
        if catcher:IsShown() then
            problems[#problems+1] = ("a dropdown's click catcher (#%d) is still up"):format(i)
        end
    end

    -- Anything ANYWHERE covering the title bar, not just our own frames.
    --
    -- The first version of this check only walked the window's own children, which
    -- assumes the blocker is ours. A frame at a higher strata belonging to another
    -- addon - or to us but parented to UIParent, which every popup here is - would
    -- have sailed straight past it. Whatever is eating the click, this names it.
    if header and header:GetLeft() then
        local hl, hr = header:GetLeft(), header:GetRight()
        local ht, hb = header:GetTop(),  header:GetBottom()
        local ORDER = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5,
                        FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
        local mine = ORDER[window:GetFrameStrata()] or 0

        -- EVERY read here is guarded, because these are not our frames.
        --
        -- UIParent's children include objects an addon is forbidden to touch at all -
        -- calling IsShown() on one raises "Attempt to access forbidden object from
        -- code tainted by an AddOn" and takes this whole function with it. The first
        -- version of this check read them directly and threw five times on every
        -- window open, which is a diagnostic that is itself a bug.
        --
        -- A frame we cannot interrogate is simply skipped. It is Blizzard's, it is
        -- not our title bar, and there is nothing useful to say about it.
        for _, other in ipairs({ UIParent:GetChildren() }) do
            if other ~= window then
                local ok, blocking, name, strata = pcall(function()
                    if not (other:IsShown() and other:IsMouseEnabled()) then return false end
                    local s = other:GetFrameStrata()
                    if (ORDER[s] or 0) <= mine then return false end
                    local l, r = other:GetLeft(), other:GetRight()
                    local t, b = other:GetTop(),  other:GetBottom()
                    if not (l and r and t and b) then return false end
                    if not (r > hl and l < hr and t > hb and b < ht) then return false end
                    return true, other:GetDebugName() or "an unnamed frame", s
                end)
                if ok and blocking then
                    problems[#problems+1] = ("%s sits above the window (%s over %s)")
                        :format(name, strata, window:GetFrameStrata())
                end
            end
        end
    end

    -- The state itself, always, so the report is useful even when nothing is wrong.
    if not quiet then
        NAU.Print(("window: %s level %d, movable %s, mouse %s"):format(
            window:GetFrameStrata(), window:GetFrameLevel(),
            tostring(window:IsMovable()), tostring(window:IsMouseEnabled())))
        if header then
            NAU.Print(("title bar: level %d, mouse %s, shown %s"):format(
                header:GetFrameLevel(), tostring(header:IsMouseEnabled()),
                tostring(header:IsShown())))
        end
    end

    if not quiet then
        if #problems == 0 then
            NAU.Print("|cff80ff80the window is draggable|r - title bar and body both.")
        else
            NAU.Print("|cffff5555the window cannot be dragged:|r")
            for _, p in ipairs(problems) do print("   " .. p) end
        end
    end
    return problems
end

local function EnsureWindow()
    if window then return end
    BuildWindow()

    -- Checked on every open, and only ever heard from when something is wrong.
    -- Silence is the normal case, so this costs nothing to leave in.
    window:HookScript("OnShow", function()
        -- Any catcher still up from a dropdown that was open when the window last
        -- closed. Cleared rather than reported: it is always wrong, and the check
        -- below would otherwise report a state we could simply have fixed.
        for _, catcher in ipairs(catchers) do catcher:Hide() end

        local problems = NAU.CheckDraggable(true)
        if #problems > 0 then
            NAU.Print("|cffff5555the title bar is blocked:|r " .. problems[1])
            NAU.Print("run |cffffd479/na drag|r for the full list.")
        end
    end)
    window:HookScript("OnShow", function()
        if moveBar then moveBar:Hide() end
    end)
    window:HookScript("OnHide", function()
        if not NAU.db.locked then NAU.OnLockChanged(false) end
    end)
end

--------------------------------------------------------------------------------
-- Combat
--
-- The settings window closes and the anchor locks the moment a fight starts.
--
-- Not because anything here would be blocked: none of these windows touch a secure
-- frame, so nothing throws "action blocked" the way an addon driving action bars
-- does. The reason is that both states put FAKE data on screen - every group fills with sample icons while the window is open, which its own diagnostic calls out - and
-- sample data during a real pull is worse than none, because it cannot be told apart
-- from the real thing.
--
-- Nothing reopens when combat drops. A window appearing by itself while you are
-- looting is worse than pressing a button.
--------------------------------------------------------------------------------
local combatWatch = CreateFrame("Frame")
combatWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
combatWatch:SetScript("OnEvent", function()
    if NAU.db and not NAU.db.locked then
        -- SetLocked and OnLockChanged directly rather than ToggleLock: ToggleLock
        -- prints, and a line of chat on every pull is noise.
        --
        -- Clearing windowWasOpen FIRST is the part that matters. OnLockChanged puts
        -- the settings window back when it was open before the unlock, and doing that
        -- as a fight starts is precisely the wrong moment - it would read as a window
        -- popping open on every pull.
        windowWasOpen = false
        NAU.Display:SetLocked(true)
        NAU.OnLockChanged(true)
        if NAU.RefreshOptions then NAU.RefreshOptions() end
    end
    if window and window:IsShown() then window:Hide() end
    NAU.Display:StopTest()
end)

function NAU.ToggleOptions()
    EnsureWindow()
    if window:IsShown() then
        window:Hide()
    elseif InCombatLockdown() then
        -- The window fills your auras with samples while it is open.
        NAU.Print("the settings cannot be opened during combat - try again after the fight.")
    else
        window:Show()
    end
end

--------------------------------------------------------------------------------
-- A stub in the Blizzard settings list so the addon is findable there; the real
-- controls live in our own window, which stays movable.
--------------------------------------------------------------------------------

function NAU.InitOptions()
    if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end

    local panel = CreateFrame("Frame")
    panel.name = "nugsAuras"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("nugsAuras")

    local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    note:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
    note:SetJustifyH("LEFT")
    note:SetText("Free-floating buff and debuff groups you place wherever you want them." ..
        "\n\nAll settings live in the nugsAuras window - open it with the button below or with |cffffd479/na|r.")

    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetSize(220, 24)
    open:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -16)
    open:SetText("Open nugsAuras options")
    open:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        EnsureWindow()
        window:Show()
    end)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "nugsAuras")
    category.ID = "nugsAuras"
    Settings.RegisterAddOnCategory(category)
end
