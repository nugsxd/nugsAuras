--------------------------------------------------------------------------------
-- nugsAuras
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsAuras  -  Options.lua
-- The settings window: your auras down the left, and the selected one's settings on
-- six pages across the top.
--
-- The pages are in the order the questions are asked: what is watched, which spells,
-- how it is drawn, its words and numbers, where it sits, and when it is there at all.
--
-- Every aura shows samples on screen while the window is open, so a change is seen the
-- moment it is made, in its real place and size.
--
-- This file says WHAT the settings are. How a row, a switch or a slider looks and works
-- is nugsUI.lua's business, shared with the rest of the nugs addons.
--------------------------------------------------------------------------------
local ADDON_NAME, NAU = ...
local Kit = NAU.Kit

-- The family's own colours, for the few things drawn here by hand.
local C = {
    accent = { 0.35, 0.72, 1.00, 1.00 },
    text   = { 0.82, 0.82, 0.82 },
    faint  = { 0.50, 0.50, 0.50 },
    gold   = { 1.00, 0.84, 0.42 },
}
local GREEN, GOLD, RED = "|cff73d982", "|cffffd66b", "|cfff56b66"
local LOADED, UNLOADED = { 0.45, 0.85, 0.51, 1 }, { 0.96, 0.42, 0.40, 1 }

local WIDTH, HEIGHT, RAIL_W = 1000, 650, 250
local QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark"

local window, displayNav
local selectedID                    -- the aura or group the pages are about

--------------------------------------------------------------------------------
-- What is being edited
--------------------------------------------------------------------------------

-- Nil only when there are no auras at all. The selection can go stale when one is
-- deleted from the slash command, and then moves to the first.
local function G()
    local db = NAU.db
    if not db then return nil end
    if not (selectedID and db.groups[selectedID]) then selectedID = db.groupOrder[1] end
    return selectedID and db.groups[selectedID]
end

-- The same for reading a setting, but never nil: rows on a hidden card are still asked
-- for their value, also when there is no aura to have one.
local blank
local function E()
    local g = G()
    if g then return g end
    blank = blank or NAU.DeepCopy(NAU.groupDefaults)
    return blank
end

local function IsGroup() local g = G() return g and NAU.IsContainer(g) or false end
local function IsAura()  local g = G() return g and not NAU.IsContainer(g) or false end

local function Watching(what)
    return function() return IsAura() and (E().watch or "auras") == what end
end
local IsUnit, IsCooldown, IsItems = Watching("auras"), Watching("cooldown"), Watching("items")

local function IsText() return IsAura() and NAU.DisplayMode(E()) == "text" end
local function IsIcon() return IsAura() and not IsText() end

-- Some settings decide which pieces an icon is made of, and those are fixed when it is
-- made. They need new icons, where the rest only restyle the ones there are.
local function Rebuild() NAU.Display:Rebuild() end

--------------------------------------------------------------------------------
-- Short ways to say "this setting of the selected aura"
--------------------------------------------------------------------------------

-- `after` runs once the setting is stored.
local function Setting(key, row, after)
    local default = NAU.groupDefaults[key]
    if default == nil then default = row.fallback end
    row.get = function()
        local v = E()[key]
        if v == nil then return default end
        return v
    end
    row.set = function(v)
        E()[key] = v
        if after then after() end
    end
    row.default = function() return default end
    return row
end

-- A Setting picked from row.options, a list of { key, label }.
local function Pick(key, row, after)
    row = Setting(key, row, after)
    row.text = function()
        for _, o in ipairs(row.options) do if o.key == row.get() then return o.label end end
        return tostring(row.get())
    end
    row.items = function()
        local out = {}
        for _, o in ipairs(row.options) do
            out[#out + 1] = { text = o.label, tip = o.tip, checked = o.key == row.get(),
                              func = function() row.set(o.key); window:Changed() end }
        end
        return out
    end
    return row
end

-- A font. `own` marks a piece of text that uses the aura's font until it is given one
-- of its own, which is stored as an empty name.
local function Font(key, row, own, after)
    row = Setting(key, row, after)
    row.text = function() local v = row.get() return v == "" and "Default" or v end
    row.font = function() local v = row.get() return NAU.FontPath(v == "" and E().font or v) end
    row.items = function()
        local out = {}
        if own then
            out[1] = { text = "Default (the aura's font)", checked = row.get() == "",
                       func = function() row.set(""); window:Changed() end }
        end
        for _, e in ipairs(NAU.FontList()) do
            out[#out + 1] = { text = e.name, font = e.path, checked = e.name == row.get(),
                              func = function() row.set(e.name); window:Changed() end }
        end
        return out
    end
    return row
end

-- A text size, up to where the font file stops: past that the game draws no bigger, and
-- the end of the slider would do nothing. A size stored for a bigger font is kept, only
-- shown as the most this one can do. `prefix` is "timer", "stack" or "name", whose zero
-- means "the aura's own size".
local function SizeSlider(card, key, prefix, most, row, after)
    row = Setting(key, row, after)
    local function Cap()
        local face = prefix and E()[prefix .. "Font"]
        if face == nil or face == "" then face = E().font end
        return math.min(most, NAU.MaxFontSize(NAU.FontPath(face)))
    end
    local stored = row.get
    row.get = function() return math.min(stored(), Cap()) end
    row.min, row.max, row.step = prefix and 0 or 6, most, 1
    if prefix then row.write = function(v) return v == 0 and "Default" or ("%d"):format(v) end end
    local made = card:Slider(row)
    -- The kit's sliders have a fixed end, so this one is moved from here.
    local slider
    for _, child in ipairs({ made.control:GetChildren() }) do
        if child:GetObjectType() == "Slider" then slider = child end
    end
    local update = made.Update
    function made:Update()
        -- Never narrower than the value it still holds: the slider would clamp that and
        -- report it as a change, on whichever aura is selected by now.
        local cap = Cap()
        if slider then slider:SetMinMaxValues(row.min, math.max(row.max, cap)) end
        row.max = cap
        update(self)
        if slider then slider:SetMinMaxValues(row.min, cap) end
    end
    return made
end

-- A field at the right of its name, for something short.
local function FieldRow(card, row)
    local w = row.width or 260
    local made = card:Row(row, w, 28)
    local box = Kit.Field(made, {
        label = row.label, placeholder = row.placeholder, get = row.get,
        set = function(text) row.set(text); window:Changed() end,
    })
    box:SetWidth(w)
    made.control = box
    made:Watch(box)
    function made:Update() box:Sync() end
    return made
end

-- A list where several can be ticked. Nothing ticked means any. `entries` is asked
-- again after every tick, so the list may grow under the mouse.
local function MultiRow(card, row)
    row.items = function()
        local out = {}
        for _, e in ipairs(row.entries()) do
            out[#out + 1] = { text = e.label, indent = e.indent, checked = row.isSet(e.key), keepOpen = true,
                              func = function() row.toggle(e.key); window:Changed() end }
        end
        return out
    end
    row.text = row.text or function()
        local picked = {}
        for _, e in ipairs(row.entries()) do
            if row.isSet(e.key) then picked[#picked + 1] = e.label end
        end
        if #picked == 0 then return "Any" end
        return #picked <= 3 and table.concat(picked, ", ") or #picked .. " selected"
    end
    row.width = 280
    return card:Dropdown(row)
end

-- A card that is there only while something is selected.
local function Card(page, title, show)
    return page:Card(title, function() return G() ~= nil and (not show or show()) end)
end

--------------------------------------------------------------------------------
-- What an aura is, in words
--------------------------------------------------------------------------------
local WHO = { player = "me", target = "my target", focus = "my focus", pet = "my pet" }
local WHO_SHORT = { player = "me", target = "target", focus = "focus", pet = "pet" }

local function UnitWords(unit, words)
    return words[unit] or tostring(unit):gsub("^boss", "boss ")
end

local function KindWords(g)
    local kinds = {}
    for _, k in ipairs(NAU.ActiveKinds(g)) do kinds[#kinds + 1] = k == "HARMFUL" and "debuffs" or "buffs" end
    return (g.mineOnly and "my " or "") .. table.concat(kinds, " and ")
end

local function Capital(s) return (s:gsub("^%l", string.upper)) end

local function Describe(g)
    if NAU.IsContainer(g) then
        local n = #NAU.ChildrenOf(selectedID)
        return n == 0 and "An empty group." or ("A group of %d aura%s."):format(n, n == 1 and "" or "s")
    end
    local what
    if g.watch == "cooldown" then
        what = "My spell cooldowns"
    elseif g.watch == "items" then
        what = "Trinkets and consumables"
    else
        what = Capital(KindWords(g)) .. " on " .. UnitWords(g.unit, WHO)
    end
    return what .. (NAU.DisplayMode(g) == "text" and ", as text." or ", as icons.")
end

local function ShortWords(g)
    local what
    if g.watch == "cooldown" then
        what = "My cooldowns"
    elseif g.watch == "items" then
        what = "Items"
    else
        what = Capital(KindWords(g)) .. " on " .. UnitWords(g.unit, WHO_SHORT)
    end
    return what .. (NAU.DisplayMode(g) == "text" and ", text" or "")
end

-- Under the name on every page, so "why is it not there" is answered wherever it is asked.
local function Heading()
    local g = G()
    if not g then return "No auras yet", "An aura is a row of icons you can put anywhere on the screen." end
    local when = "Always loaded."
    if not g.enabled then
        when = RED .. "Switched off|r on the Load page."
    elseif not NAU.GroupLoads(g) then
        when = RED .. "Not loaded right now|r, see the Load page."
    elseif NAU.HasLoadConditions(g) then
        when = GOLD .. "Loads only sometimes|r, see the Load page."
    end
    return g.name, Describe(g) .. "  " .. when
end

--------------------------------------------------------------------------------
-- The list in the rail
--------------------------------------------------------------------------------
local AURA_H, GROUP_H = 38, 32
local list                          -- its scroll area
local listRows, listHeads = {}, {}
local copyBtn, deleteBtn
local RebuildList

local function SelectGroup(id)
    -- Finish what is being typed while it still belongs to the aura it was typed on.
    local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if focus then focus:ClearFocus() end
    Kit.Menu.Close()
    selectedID = id
    if NAU.char then NAU.char.lastGroup = id end
    -- A new one may have landed in a group that is folded, or below the end of the list.
    local g = id and NAU.db.groups[id]
    if g and g.parent and NAU.char.collapsed then NAU.char.collapsed[g.parent] = nil end
    NAU.RefreshOptions()
    for _, row in ipairs(listRows) do
        if row:IsShown() and row.groupID == id then
            local bottom = row.top + row:GetHeight() - list:GetHeight()
            if row.top < list.target then list:Go(row.top) elseif bottom > list.target then list:Go(bottom + 24) end
        end
    end
end

local function ToggleFold(key)
    NAU.char.collapsed = NAU.char.collapsed or {}
    NAU.char.collapsed[key] = not NAU.char.collapsed[key] or nil
    RebuildList()
end

-- The aura being dragged. Shared rather than a field on its row, because the drop lands
-- on a different row from the one that started it.
local draggingID

-- What is under the mouse, asked when a drag ends. Not OnReceiveDrag: that is for the
-- cursor carrying something the game knows about, and a plain frame drag does not.
-- Returns the aura or group, and whether it is a section heading instead.
local function RowUnderCursor()
    local foci
    if GetMouseFoci then foci = GetMouseFoci()
    elseif GetMouseFocus then foci = { GetMouseFocus() } end
    for _, frame in ipairs(foci or {}) do
        -- Up through the parents, so the eye on a row counts as the row.
        local f, guard = frame, 0
        while f and guard < 12 do
            if f.isSectionHead then return nil, true, f end
            if f.groupID then return f.groupID, false, f end
            f = f.GetParent and f:GetParent() or nil
            guard = guard + 1
        end
    end
    return nil, false
end

-- Where a drop here would put the aura: a group, or nil for on its own. False when it
-- would do nothing.
local function DropTarget()
    local overID, overHead = RowUnderCursor()
    if overHead then return nil end
    if not overID or overID == draggingID then return false end
    local target = NAU.db.groups[overID]
    if not target then return false end
    -- On to an aura means "with this one", in whatever group it is in.
    return NAU.IsContainer(target) and overID or target.parent
end

-- Mixed into the colour behind it rather than see-through: the pieces of a rounded box
-- overlap by a hair, and that would show as a line.
local function Light(frame, v)
    local a, b = Kit.C.rail, C.accent
    frame.lit:SetColor(a[1] + (b[1] - a[1]) * v, a[2] + (b[2] - a[2]) * v, a[3] + (b[3] - a[3]) * v, v > 0 and 1 or 0)
end

local function ShowDropTarget()
    if not draggingID then return end
    local into = DropTarget()
    for _, row in ipairs(listRows) do
        Light(row, row.groupID == draggingID and 0.30 or into and row.groupID == into and 0.16 or 0)
    end
    local _, overHead, head = RowUnderCursor()
    for _, h in ipairs(listHeads) do Light(h, overHead and h == head and 0.16 or 0) end
end

local function EndDrag()
    local moving, into = draggingID, false
    if moving then into = DropTarget() end
    -- Cleared on every path. A drop on nothing has to end the drag as surely as a drop on
    -- a row, or the next click on the list moves something.
    draggingID = nil
    if moving and into ~= false then
        NAU.SetParent(moving, into)
        NAU.Display:Rebuild()
    end
    NAU.RefreshOptions()
end

-- An eye, lit while the aura is shown for placing. Not a switch: a switch on the row
-- would read as the aura itself being on or off.
local function Eye(row)
    local eye = CreateFrame("Button", nil, row)
    eye:SetSize(26, 26)
    eye:SetPoint("RIGHT", -5, 0)
    eye.glyph = Kit.Glyph(eye, "eye", 14, Kit.C.sub)
    eye.glyph:SetPoint("CENTER")
    eye:SetScript("OnClick", function()
        local g = NAU.db.groups[row.groupID]
        if not g then return end
        g.previewOff = (not g.previewOff) or nil
        -- Touch, not Rebuild: this changes what is drawn, never what exists. A plain
        -- function, not a method, so called with a dot.
        NAU.Display.Touch(nil)
        RebuildList()
    end)
    eye:SetScript("OnEnter", function(self)
        row:Hot(true)
        self.glyph:SetVertexColor(1, 1, 1)
        Kit.ShowTip(self, "Show while placing", {
            "Whether this one appears on screen while you set up and place your auras. It does not switch the aura on or off.",
            "It goes dark when you switch an aura off. Light it again to place one that is off, or not loaded right now.",
        }, "ANCHOR_RIGHT")
    end)
    eye:SetScript("OnLeave", function()
        row:Hot(false)
        row:PaintEye()
        GameTooltip:Hide()
    end)
    function row:PaintEye()
        local g = NAU.db.groups[self.groupID]
        local off = g and g.previewOff
        eye.glyph:SetVertexColor(unpack(off and Kit.C.faint or C.accent))
        eye.glyph:SetAlpha(off and 0.45 or 0.9)
    end
    return eye
end

local function MakeListRow(i)
    local row = Kit.ListRow(list.content, { height = AURA_H, iconSize = 24 })
    row.lit = Kit.Round(row, 7, { 0, 0, 0, 0 }, "BACKGROUND", 1)
    row.eye = Eye(row)

    -- Stands where the icon would, for an aura with no spell of its own to show.
    row.badge = CreateFrame("Frame", nil, row)
    row.badge:SetSize(24, 24)
    Kit.Round(row.badge, 5, Kit.C.control)
    row.badge.glyph = Kit.Glyph(row.badge, "target", 13, Kit.C.sub)
    row.badge.glyph:SetPoint("CENTER")

    row.fold = CreateFrame("Button", nil, row)
    row.fold:SetSize(30, GROUP_H)
    row.fold:SetPoint("LEFT", 2, 0)
    row.fold:SetScript("OnClick", function() ToggleFold(row.groupID) end)
    row.fold:HookScript("OnEnter", function() row:Hot(true) end)
    row.fold:HookScript("OnLeave", function() row:Hot(false) end)

    -- Left only. A row that acted on another button could be moved or hidden while the
    -- mouse is down on it, and a frame hidden before the release never hears of it.
    row:RegisterForClicks("LeftButtonUp")
    row.onClick = function(self)
        -- The first click on a group selects it, to edit it. The next folds it.
        if self.groupID == selectedID and NAU.IsContainer(NAU.db.groups[self.groupID]) then
            ToggleFold(self.groupID)
        else
            SelectGroup(self.groupID)
        end
    end

    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function(self)
        -- Groups do not go inside anything: one level only.
        if not NAU.IsContainer(NAU.db.groups[self.groupID]) then
            draggingID = self.groupID
            RebuildList()
        end
    end)
    row:SetScript("OnDragStop", EndDrag)
    -- A row hidden in the middle of a drag never hears it end.
    row:HookScript("OnHide", function() draggingID = nil end)
    listRows[i] = row
    return row
end

local BADGES = { player = "user", pet = "user", target = "target", focus = "target" }

-- The first of an aura's own spells or items, so a row is known without being read. Nil
-- when the game's categories choose: what lands cannot be known in advance.
local function OwnIcon(g)
    if g.watch == "items" then
        local itemID = g.itemOrder and g.itemOrder[1] and NAU.ResolveItem(g.itemOrder[1])
        return itemID and NAU.ItemIcon(itemID)
    end
    local icons = NAU.PreviewIcons and NAU.PreviewIcons(g)
    return icons and icons[1]
end

local function SetListRow(row, id, depth)
    local g = NAU.db.groups[id]
    local group = NAU.IsContainer(g)
    local live = g.enabled and NAU.GroupLoads(g)
    row.groupID = id
    row:SetHeight(group and GROUP_H or AURA_H)
    row.fold:SetShown(group)
    row.eye:SetShown(not group)
    local indent = depth * 14 - 4
    local icon = not group and OwnIcon(g)
    row.badge:SetShown(not group and not icon)
    if group then
        local folded = NAU.char.collapsed and NAU.char.collapsed[id]
        row:Set({ title = g.name, glyph = folded and "chevronR" or "chevron", indent = indent,
                  note = tostring(#NAU.ChildrenOf(id)), selected = id == selectedID, dim = not live })
        row.glyph:SetSize(11, 11)
    else
        if not icon then
            row.badge:SetPoint("LEFT", 12 + indent, 0)
            row.badge:SetAlpha(live and 1 or 0.55)
            row.badge.glyph:SetGlyph(g.watch == "cooldown" and "clock" or g.watch == "items" and "drop"
                                     or BADGES[g.unit] or "shield")
        end
        row:Set({ title = g.name, sub = ShortWords(g), icon = icon or nil, indent = indent + (icon and 0 or 34),
                  selected = id == selectedID, dim = not live })
        row.note:SetPoint("RIGHT", -30, 0)
        row:PaintEye()
    end
    Light(row, id == draggingID and 0.30 or 0)
end

RebuildList = function()
    if not (list and NAU.db) then return end
    local db, collapsed = NAU.db, NAU.char.collapsed or {}

    -- What is live now, and what is not. Both headings are always there, also with
    -- nothing under them: "is this thing on" is what the list is for, and an empty "Not
    -- loaded" is the answer. The order inside each is the player's own.
    --
    -- A group is followed by its auras, which take their answer from it, so the two are
    -- never under different headings.
    local loaded, unloaded = {}, {}
    for _, id in ipairs(db.groupOrder) do
        local g = db.groups[id]
        -- One whose group is gone counts as on its own: in no list at all it could not be
        -- seen or mended from here.
        if g and not (g.parent and db.groups[g.parent]) then
            local into = (g.enabled and NAU.GroupLoads(g)) and loaded or unloaded
            into[#into + 1] = { id = id, depth = 0 }
            if NAU.IsContainer(g) and not collapsed[id] then
                for _, childID in ipairs(NAU.ChildrenOf(id)) do
                    into[#into + 1] = { id = childID, depth = 1 }
                end
            end
        end
    end

    local y, used = 0, 0
    for i, section in ipairs({
        { key = "loaded",   title = "Loaded",     rows = loaded,   color = LOADED },
        { key = "unloaded", title = "Not loaded", rows = unloaded, color = UNLOADED },
    }) do
        local head = listHeads[i]
        if not head then
            head = Kit.ListHead(list.content)
            head.lit = Kit.Round(head, 6, { 0, 0, 0, 0 }, "BACKGROUND", 1)
            -- Dropping an aura here takes it out of its group.
            head.isSectionHead = true
            listHeads[i] = head
        end
        local open = not collapsed[section.key]
        head:Set({ title = section.title, count = tostring(#section.rows), open = open, color = section.color })
        head.onClick = function() ToggleFold(section.key) end
        Light(head, 0)
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", 0, -y)
        head:SetPoint("TOPRIGHT", 0, -y)
        y = y + 26
        if open then
            for _, entry in ipairs(section.rows) do
                used = used + 1
                local row = listRows[used] or MakeListRow(used)
                SetListRow(row, entry.id, entry.depth)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 0, -y)
                row:SetPoint("TOPRIGHT", 0, -y)
                row:Show()
                row.top = y
                y = y + row:GetHeight() + 2
            end
        end
        y = y + 8
    end
    for i = used + 1, #listRows do listRows[i]:Hide() end
    list.content:SetHeight(math.max(1, y))
    list:UpdateBar()

    local none = G() == nil
    copyBtn:SetGrey(none)
    deleteBtn:SetGrey(none)
end

--------------------------------------------------------------------------------
-- Making, copying and deleting
--------------------------------------------------------------------------------

-- Into the selected group, or the one the selected aura is in: made next to something
-- and landing loose elsewhere would have to be put right by hand every time.
local function NewAura()
    local near = G()
    local id = NAU.NewGroup()
    if near then NAU.SetParent(id, NAU.IsContainer(near) and selectedID or near.parent) end
    NAU.Display:Rebuild()
    SelectGroup(id)
end

local function NewContainer()
    local id = NAU.NewContainer()
    NAU.Display:Rebuild()
    SelectGroup(id)
end

local function Duplicate()
    local g = G()
    if not g then return end
    local seed = NAU.DeepCopy(g)
    seed.name = g.name .. " copy"
    seed.y = (g.y or 0) - 60
    local id = NAU.NewGroup(seed)
    NAU.Display:Rebuild()
    SelectGroup(id)
end

local function Delete()
    if not G() then return end
    NAU.DeleteGroup(selectedID)
    NAU.Display:Rebuild()
    SelectGroup(NAU.db.groupOrder[1])
end

-- One more click, because there is no way back from this one.
local function AskDelete(button)
    local g = G()
    if not g then return end
    Kit.Menu.Open(button, {
        { text = IsGroup() and "The auras inside are kept" or "This cannot be undone", title = true },
        { text = "Delete " .. g.name, func = Delete },
    })
end

local function BuildList()
    local body = window:RailBody()
    local w = RAIL_W - 20
    local new = Kit.Button(body, "Aura", 76, 28, NewAura, "primary"):SetIcon("plus", 10)
    new:SetPoint("TOPLEFT")
    new.tipTitle, new.tip = "New aura", "A row of icons for one thing to watch. It joins the selected group, if there is one."
    local group = Kit.Button(body, "Group", 82, 28, NewContainer):SetIcon("plus", 10)
    group:SetPoint("LEFT", new, "RIGHT", 6, 0)
    group.tipTitle, group.tip = "New group", "Holds auras and moves them together. Drag auras on to it in the list."
    copyBtn = Kit.Button(body, "", 27, 28, Duplicate):SetIcon("copy", 13)
    copyBtn:SetPoint("LEFT", group, "RIGHT", 6, 0)
    copyBtn.tipTitle, copyBtn.tip = "Duplicate", "A copy of the selected one, a little lower on the screen."
    deleteBtn = Kit.Button(body, "", 27, 28, AskDelete, "danger"):SetIcon("trash", 13)
    deleteBtn:SetPoint("LEFT", copyBtn, "RIGHT", 6, 0)
    deleteBtn.tipTitle, deleteBtn.tip = "Delete", "Deletes the selected one. Deleting a group keeps the auras inside it."

    list = Kit.Scroll(body, w - 4)
    list:SetPoint("TOPLEFT", 0, -38)
    list:SetPoint("BOTTOMRIGHT", -4, 0)
    Kit.Fade(list, Kit.C.rail)
    list:SetScript("OnUpdate", ShowDropTarget)
end

-- Not about any one aura: it changes every tooltip in the game. So it is in the rail,
-- in reach from every page, for the moment an ID is needed.
local function TooltipSwitch()
    local foot = CreateFrame("Button", nil, window.rail)
    foot:SetSize(RAIL_W - 20, 20)
    local label = Kit.Text(foot, "Spell IDs on tooltips", 11.5, Kit.C.sub)
    label:SetPoint("LEFT", 4, 0)
    local function Flip()
        NAU.db.spellTips = not NAU.db.spellTips
        NAU.RefreshOptions()
    end
    foot.toggle = Kit.Toggle(foot, Flip, 16)
    foot.toggle:SetPoint("RIGHT", -2, 0)
    foot:SetScript("OnClick", Flip)
    local function Over()
        label:SetTextColor(unpack(Kit.C.text))
        Kit.ShowTip(foot, "Spell IDs on tooltips",
            "Adds the ID to every spell tooltip in the game: your bars, the spellbook, a debuff on your target. Also shows the tooltip of the spells listed in this window.")
    end
    local function Out()
        label:SetTextColor(unpack(Kit.C.sub))
        GameTooltip:Hide()
    end
    for _, f in ipairs({ foot, foot.toggle }) do
        f:HookScript("OnEnter", Over)
        f:HookScript("OnLeave", Out)
    end
    window.onRefresh[#window.onRefresh + 1] = function() foot.toggle:SetOn(NAU.db.spellTips) end
    window:Foot(foot, 12)
end

--------------------------------------------------------------------------------
-- What to show
--------------------------------------------------------------------------------
local OUTLINES = {
    { key = "", label = "Default" }, { key = "NONE", label = "None" },
    { key = "OUTLINE", label = "Thin" }, { key = "THICKOUTLINE", label = "Thick" },
}

local function BuildWhatPage()
    local page = window:Page({ key = "filter", label = "What to show", icon = "target" })

    local card = Card(page, function() return IsGroup() and "This group" or "This aura" end)
    FieldRow(card, {
        label = "Name", get = function() return E().name end,
        set = function(text)
            if text:match("%S") then E().name = text end
        end,
    })
    card:Dropdown({
        label = "In group", width = 260, show = IsAura,
        desc = "Or drag it in the list: on to a group, or on to a heading to take it out.",
        text = function()
            local parent = E().parent and NAU.db.groups[E().parent]
            return parent and parent.name or "Not in a group"
        end,
        items = function()
            local function Into(id)
                return function()
                    NAU.SetParent(selectedID, id)
                    Rebuild()
                    window:Changed()
                end
            end
            local out = { { text = "Not in a group", checked = not E().parent, func = Into(nil) } }
            for _, entry in ipairs(NAU.Containers()) do
                out[#out + 1] = { text = entry.label, checked = E().parent == entry.key, func = Into(entry.key) }
            end
            return out
        end,
    })
    local modes = {}
    for i, m in ipairs(NAU.DISPLAY_MODES) do modes[i] = { key = m.key, label = m.label, tip = m.hint } end
    card:Segment({
        label = "Show as", options = modes, show = IsAura,
        get = function() return NAU.DisplayMode(E()) end,
        -- Through SetDisplay, which holds the rule that exactly one is on: a profile or an
        -- old setting can arrive in a state this control would not allow.
        set = function(v) NAU.SetDisplay(E(), v, true); Rebuild() end,
        default = function() return "icon" end,
    })
    card:Note("A group holds auras and moves them together. What each one shows, and how it looks, is set on the aura itself.", IsGroup)
    card:Note("To put an aura in it, drag it on to the group in the list, or pick the group on the aura's own page.", IsGroup)

    card = Card(page, "Source", IsAura)
    card:Segment(Setting("watch", {
        label = "Watch", below = true,
        options = {
            { key = "auras", label = "Buffs and debuffs", tip = "What is on you, your target or a boss." },
            { key = "cooldown", label = "My cooldowns",
              tip = "Your own spells, and whether each is ready. The dark sweep runs while one is on cooldown." },
            { key = "items", label = "Trinkets and consumables",
              tip = "An item's icon, how many you have, and its cooldown when you use one, as on an action bar." },
        },
    }, Rebuild))

    card:Dropdown(Pick("unit", { label = "On", options = NAU.UNITS, show = IsUnit }, Rebuild))
    card:Segment({
        label = "Kind", show = IsUnit,
        options = { { key = "HARMFUL", label = "Debuffs" }, { key = "HELPFUL", label = "Buffs" },
                    { key = "both", label = "Both" } },
        get = function()
            local kinds = NAU.ActiveKinds(E())
            return #kinds > 1 and "both" or kinds[1]
        end,
        set = function(v)
            -- False, never nil: a missing key is filled in from the defaults at the next
            -- login, and the choice would undo itself.
            E().kinds = { HARMFUL = v ~= "HELPFUL", HELPFUL = v ~= "HARMFUL" }
            NAU.SyncKind(E())
            Rebuild()
        end,
        default = function() return "HARMFUL" end,
    })
    -- A place in a spell list takes one filter, and that is a buff or a debuff.
    card:Note("A spell list can only look for one kind, so there Both means debuffs.", function()
        local g = E()
        return IsUnit() and #NAU.ActiveKinds(g) > 1 and (g.spellMode == "only" or g.spellMode == "missing")
    end)
    card:Switch(Setting("mineOnly", { label = "Only auras I applied", show = IsUnit,
        desc = "Checked by the game itself, so it works in a fight too." }))

    card:Dropdown(Pick("cdShow", { label = "Show", width = 270, options = NAU.CD_SHOW, show = IsCooldown }))
    card:Note("For procs that are not buffs. List the spell you normally press, such as Eviscerate, and it stays hidden until a talent turns it into another one, such as Coup de Grace. Then it shows that spell.",
        function() return IsCooldown() and E().cdShow == "replaced" end)
    card:Switch(Setting("cdKnownOnly", { label = "Hide spells this character does not have", show = IsCooldown,
        desc = "Spells you have for a moment, or that a talent changed, count as yours." }, Rebuild))

    card:Switch(Setting("itemCount", { label = "Show how many I have", show = IsItems,
        desc = "Counted in your bags. A worn trinket has no count." }))
    card:Switch(Setting("itemHideEmpty", { label = "Hide when I have none left", show = IsItems,
        desc = "Otherwise it stays, greyed out." }))

    local function OwnThings() return IsCooldown() or IsItems() end
    card:Switch(Setting("cdDesatUsed", { label = "Grey out while on cooldown", show = OwnThings }))
    card:Switch(Setting("cdDimUnusable", { label = "Dim when I cannot use it", show = OwnThings,
        desc = "Out of range, not enough power, wrong form. Looks different from the cooldown grey." }))

    -- A spell list is drawn in the order it is written, so there is nothing to sort.
    card = Card(page, "Sorting", function() return IsUnit() and NAU.EngineArranged(E()) end)
    card:Dropdown(Pick("sort", { label = "Order", fallback = "default", options = {
        { key = "default",    label = "Mine first" },
        { key = "expiration", label = "Mine, then time" },
        { key = "expiryonly", label = "Time remaining" },
        { key = "name",       label = "Name" },
        { key = "unsorted",   label = "As they come" },
    } }))
    card:Switch(Setting("sortReverse", { label = "Reverse order", fallback = false }))

    card = Card(page, "Asked of the game", IsUnit)
    card:Note(function()
        -- One line for each kind: an aura that watches both sends two.
        local lines = {}
        for i, kind in ipairs(NAU.ActiveKinds(E())) do
            lines[i] = (NAU.BuildFilter(E(), kind):gsub("|", "||"))
        end
        return "The game finds, sorts and draws these itself. This is the filter it is given:\n|cff8cd2ff"
               .. table.concat(lines, "\n") .. "|r"
    end)
end

--------------------------------------------------------------------------------
-- Spells
--------------------------------------------------------------------------------
local PANE_GAP = 26
local ROW_GAP = 2

local function SpellName(id) return C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id) end
local function SpellIcon(id)
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(id)
    return info and info.iconID or QUESTION_MARK
end

-- Everything listed is drawn by the game, however little of it an addon may read. One
-- thing does need a readable aura: putting the icons away when none of them is up. For
-- a spell whose aura is always secret that cannot be answered.
local function CannotHide(spellID) return NAU.SpellSecrecy(spellID) == "never" end
local CANNOT_HIDE = GOLD .. "cannot auto-hide|r"

-- The game's own tooltip on a row that stands for a spell. A hundred spells can share a
-- name, and this is what tells them apart. Behind the switch in the rail, because it
-- follows the mouse around a list you may only be scrolling.
local function SpellTip(row)
    row:HookScript("OnEnter", function(self)
        if not (self.spellID and NAU.db and NAU.db.spellTips) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        -- The ID may be typed in by hand, or gone from this version of the game.
        if pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellID) then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Spell ID |cffffffff" .. self.spellID .. "|r", 0.55, 0.82, 1.0)
        else
            GameTooltip:SetText("Spell " .. self.spellID)
        end
        GameTooltip:Show()
    end)
    row:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- What an aura lists, whichever sort it is.
local function ListOf(g)
    if g.watch == "items" then return g.itemOrder or {} end
    return g.spellOrder or {}
end

local function AddSpell(spellID)
    local g = G()
    if not (g and spellID) or g.spells[spellID] then return end
    g.spells[spellID] = true
    g.spellOrder[#g.spellOrder + 1] = spellID
    window:Changed()
end

-- A number, or "trinket1" / "trinket2" for whatever is worn there.
local function AddItem(entry)
    local g = G()
    if not (g and entry) then return end
    g.items, g.itemOrder = g.items or {}, g.itemOrder or {}
    if g.items[entry] then return end
    g.items[entry] = true
    g.itemOrder[#g.itemOrder + 1] = entry
    Rebuild()
    window:Changed()
end

local function RemoveListed(entry)
    local g = G()
    if not g then return end
    if g.watch == "items" then
        g.items[entry] = nil
    else
        g.spells[entry] = nil
        -- And its number of stacks, or that would be back, unexplained, if the spell were
        -- added again weeks from now.
        if g.spellStacks then g.spellStacks[entry] = nil end
    end
    for i, other in ipairs(ListOf(g)) do
        if other == entry then table.remove(ListOf(g), i) break end
    end
    if g.watch == "items" then Rebuild() end
    window:Changed()
end

local function MoveListed(index, by)
    local g = G()
    local order = g and ListOf(g) or {}
    if not (order[index] and order[index + by]) then return end
    order[index], order[index + by] = order[index + by], order[index]
    -- Items are drawn by us, in the order they are listed.
    if g.watch == "items" then Rebuild() end
    window:Changed()
end

-- A list inside a page that scrolls itself: at either end the wheel moves the page.
local function InnerScroll(parent, page, width)
    local scroll = Kit.Scroll(parent, width)
    Kit.Fade(scroll, Kit.C.card)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local most = math.max(0, self.content:GetHeight() - self:GetHeight())
        if (delta > 0 and self.target <= 0) or (delta < 0 and self.target >= most) then
            page.scroll:Go(page.scroll.target - delta * 60)
        else
            self:Go(self.target - delta * 60)
        end
    end)
    return scroll
end

-- A small button on a list row. The row stays lit under it.
local function RowButton(row, icon, x, tip, onClick)
    local b = Kit.Button(row, "", 20, 22, onClick, "ghost"):SetIcon(icon, 10)
    b:SetPoint("RIGHT", x, 0)
    b.tip = tip
    b:HookScript("OnEnter", function() row:Hot(true) end)
    b:HookScript("OnLeave", function() row:Hot(false) end)
    return b
end

local STACK_TIP = {
    "The icon stays hidden until the aura has this many, and keeps its place meanwhile. Empty means any number.",
    "The game does not always say how many there are. Then the icon shows rather than hides. " .. GOLD
        .. "/na stacks|r tells which of yours it answers for.",
}

-- One number on a row: from how many stacks on that spell shows.
local function StackBox(row)
    local box = CreateFrame("EditBox", nil, row)
    box.kitLabel = "min stacks"
    box:SetSize(34, 22)
    box:SetPoint("RIGHT", -76, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(2)
    box:SetJustifyH("CENTER")
    box:SetTextColor(unpack(Kit.C.text))
    local well = Kit.Panel(box, 6, Kit.C.well, Kit.C.rim)
    local ghost = Kit.Text(box, "any", 11, Kit.C.faint)
    ghost:SetPoint("CENTER")
    box:SetFont((ghost:GetFont()), 11.5, "")
    local function Dress() ghost:SetShown((box:GetText() or "") == "" and not box:HasFocus()) end

    local function Commit()
        local g = G()
        -- The row is reused for whatever is selected. A number typed before another aura
        -- was picked, and saved after, must not land on that one.
        if not (g and row.spellID and row.ownerID == selectedID) then return end
        local n = tonumber(box:GetText())
        -- 1 is stored as nothing: every aura that is up has one.
        n = n and n > 1 and math.floor(n) or nil
        g.spellStacks = g.spellStacks or {}
        if g.spellStacks[row.spellID] == n then return end
        g.spellStacks[row.spellID] = n
        window:Changed()
    end
    function box:Sync()
        -- Not while somebody is typing in it.
        if not self:HasFocus() then
            local n = NAU.MinStacks(E(), row.spellID)
            self:SetText(n > 1 and tostring(n) or "")
        end
        Dress()
    end
    box:SetScript("OnTextChanged", Dress)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self)
        local n = NAU.MinStacks(E(), row.spellID)
        self:SetText(n > 1 and tostring(n) or "")   -- first: losing the focus saves what is in it
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusGained", function(self)
        well:SetRim(unpack(C.accent))
        self:HighlightText()
        Dress()
    end)
    -- Clicking away counts as well as Enter, or a number typed and left is silently lost.
    box:SetScript("OnEditFocusLost", function(self)
        well:SetRim(unpack(Kit.C.rim))
        self:HighlightText(0, 0)
        Commit()
        self:Sync()
    end)
    box:SetScript("OnEnter", function(self)
        row:Hot(true)
        Kit.ShowTip(self, "Only from this many stacks", STACK_TIP, "ANCHOR_RIGHT")
    end)
    box:SetScript("OnLeave", function()
        row:Hot(false)
        GameTooltip:Hide()
    end)
    return box
end

-- The left half: what the aura lists, in the order it is drawn.
local function BuildListed(pane, page, width)
    local title = Kit.Text(pane, "In this aura", 12.5)
    title:SetPoint("TOPLEFT", 0, -1)
    local count = Kit.Text(pane, "", 11, Kit.C.sub)
    count:SetPoint("LEFT", title, "RIGHT", 7, 0)
    local caption = Kit.Text(pane, "min stacks", 10.5, Kit.C.sub)
    local scroll = InnerScroll(pane, page, width - 2)
    scroll:SetPoint("TOPLEFT", -10, -24)
    scroll:SetPoint("BOTTOMRIGHT", -12, 0)
    -- Over the middle of the boxes, which sit 76 in from the end of a row.
    caption:SetPoint("CENTER", scroll, "TOPRIGHT", -93, 16)
    local empty = Kit.Text(pane, "", 11.5, Kit.C.sub)
    empty:SetPoint("TOPLEFT", 0, -34)
    empty:SetWidth(width - 40)
    empty:SetSpacing(3)

    local rows = {}
    local function Make(i)
        local row = Kit.ListRow(scroll.content, { height = 40, iconSize = 24 })
        row:SetPoint("TOPLEFT", 0, -(i - 1) * (40 + ROW_GAP))
        row:SetPoint("TOPRIGHT", 0, -(i - 1) * (40 + ROW_GAP))
        RowButton(row, "close", -6, "Remove", function() RemoveListed(row.entry) end)
        row.down = RowButton(row, "down", -28, "Later in the row", function() MoveListed(i, 1) end)
        row.up = RowButton(row, "up", -48, "Earlier in the row", function() MoveListed(i, -1) end)
        row.stacks = StackBox(row)
        SpellTip(row)
        rows[i] = row
        return row
    end

    local function ItemWords(entry)
        local itemID = NAU.ResolveItem(entry)
        local icon = itemID and NAU.ItemIcon(itemID) or QUESTION_MARK
        for _, t in ipairs(NAU.TRINKET_ENTRIES) do
            -- Named by the slot: that is what was chosen, and the trinket is what is in it today.
            if t.key == entry then return t.label, itemID and NAU.ItemName(itemID) or "nothing worn", icon end
        end
        local have = itemID and NAU.ItemCount(itemID)
        return itemID and NAU.ItemName(itemID) or "Unknown item",
               tostring(entry) .. (have and (", %d in your bags"):format(have) or ""), icon
    end

    local function SpellWords(g, spellID, onUnit)
        local words = { tostring(spellID) }
        if g.watch == "cooldown" then
            words[2] = NAU.SpellIsKnown(spellID) and GREEN .. "you know this|r" or "not known right now"
        else
            -- The ID people have is often the spell they cast, where the aura it puts up
            -- has another. That one is used, and it is said.
            local aura = NAU.ResolvedNote(spellID)
            if aura then words[2] = "aura " .. aura end
            -- What is really there is the check that catches a wrong ID.
            local who = UnitWords(g.unit, { player = "you" })
            if onUnit and NAU.MatchListedSpell(onUnit, spellID) then
                words[#words + 1] = GREEN .. "on " .. who .. " now|r"
            elseif CannotHide(spellID) then
                -- Not "not on target": the game would not say if it were.
                words[#words + 1] = CANNOT_HIDE
            elseif onUnit then
                words[#words + 1] = "not on " .. who
            end
        end
        return SpellName(spellID) or "Unknown spell", table.concat(words, ", "), SpellIcon(spellID)
    end

    return function()
        local g = E()
        local items = g.watch == "items"
        local order = ListOf(g)
        -- Only a spell with a place of its own can be held back until it has enough.
        local gated = IsUnit() and g.spellMode == "only"
        local onUnit
        if IsUnit() then
            NAU.Display:RefreshAuraMaps()
            onUnit = NAU.AuraMapBySpellID(g, g.unit)
        end
        for i, entry in ipairs(order) do
            local row = rows[i] or Make(i)
            row.entry, row.ownerID = entry, selectedID
            row.spellID = not items and entry or nil
            local name, words, icon
            if items then name, words, icon = ItemWords(entry) else name, words, icon = SpellWords(g, entry, onUnit) end
            row:Set({ title = name, sub = words, icon = icon })
            row.note:SetPoint("RIGHT", gated and -110 or -70, 0)
            row.up:SetGrey(i == 1)
            row.down:SetGrey(i == #order)
            row.stacks:SetShown(gated)
            if gated then row.stacks:Sync() end
            row:Show()
        end
        for i = #order + 1, #rows do rows[i]:Hide() end
        scroll.content:SetHeight(math.max(1, #order * (40 + ROW_GAP)))
        scroll:UpdateBar()
        count:SetText(#order > 0 and tostring(#order) or "")
        caption:SetShown(gated and #order > 0)
        empty:SetText(#order > 0 and "" or items and "Nothing yet. Click an item on the right to add it."
                      or "Nothing yet. Find a spell on the right and click it to add it.")
    end
end

-- The right half: finding something to list.
local function BuildFinder(pane, page, width)
    local title = Kit.Text(pane, "", 12.5)
    title:SetPoint("TOPLEFT", 0, -1)

    local results, note = {}, ""
    local itemFilter = ""
    local rows = {}

    local function Trim(text) return ((text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
    local function Say(found, words)
        results, note = found, words
        window:Refresh()
    end

    local function Search(text)
        text = Trim(text)
        if text == "" then return Say({}, "") end
        local id = tonumber(text)
        if id then
            -- The number a tooltip shows is often not the one meant, so what it stands for
            -- is shown before anything is added.
            local name = SpellName(id)
            if name then return Say({ { spellID = id, name = name } }, "Press Enter or click it to add it.") end
            return Say({}, RED .. "There is no spell with ID " .. text .. "|r in this version of the game.")
        end
        local found, more = NAU.SearchSpells(text, 40)
        if #found == 0 then
            -- Which list came up empty: "nothing found" would read as "no such spell".
            if NAU.SpellIndexState() == "ready" then return Say(found, "No spell is called that.") end
            return Say(found, "Nothing called that in your spellbook or among the auras seen so far. Cast it once, or type its ID.")
        end
        Say(found, more > 0 and ("%d spells, and %d more. Type a little more to narrow it down."):format(#found, more)
            or ("%d spell%s. Click one to add it."):format(#found, #found == 1 and "" or "s"))
    end

    local spellBox = Kit.Field(pane, { placeholder = "Spell name or ID", icon = "search", live = Search })
    spellBox:SetPoint("TOPLEFT", 0, -24)
    spellBox:SetPoint("TOPRIGHT", 0, -24)
    -- Enter adds only when there is nothing to choose between.
    spellBox:SetScript("OnEnterPressed", function(self)
        Search(self:GetText())
        self:ClearFocus()
        if #results == 1 then AddSpell(results[1].spellID) end
    end)

    local itemBox = Kit.Field(pane, { placeholder = "Item name or ID", icon = "search", live = function(text)
        itemFilter = Trim(text):lower()
        window:Refresh()
    end })
    itemBox:SetPoint("TOPLEFT", 0, -24)
    itemBox:SetPoint("TOPRIGHT", 0, -24)
    itemBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        local id = tonumber(Trim(self:GetText()))
        if id then AddItem(id) end
    end)

    -- Reading a unit is the sure way to an aura's own ID, but only between fights: in one
    -- the game keeps them from addons.
    local function Scan(unit, who)
        spellBox:SetText("")
        local found, skipped, err = NAU.ScanAuras(unit)
        found = found or {}
        if err then
            Say(found, RED .. Capital(err) .. ".|r")
        elseif skipped > 0 and #found == 0 then
            Say(found, RED .. ("The game will not say what is on %s right now.|r Try between fights, or search by name."):format(who))
        elseif skipped > 0 then
            Say(found, ("%d on %s, and %d the game keeps to itself right now."):format(#found, who, skipped))
        elseif #found == 0 then
            Say(found, ("Nothing on %s right now."):format(who))
        else
            Say(found, ("%d on %s. Click one to add it."):format(#found, who))
        end
    end
    local sources, x = {}, 0
    local BETWEEN = "Only works between fights, so try it on a target dummy."
    for _, s in ipairs({
        { "On target", function() Scan("target", "your target") end, "Lists what is on your target. " .. BETWEEN },
        { "On focus", function() Scan("focus", "your focus") end, "Lists what is on your focus. " .. BETWEEN },
        { "On me", function() Scan("player", "you") end, "Lists what is on you. Only works between fights." },
        { "Seen before", function()
            spellBox:SetText("")
            local found = NAU.SeenSpells()
            table.sort(found, function(a, b) return a.name < b.name end)
            Say(found, #found == 0 and "Nothing noted down yet. It fills in by itself as you play."
                or ("%d this character has seen. Click one to add it."):format(#found))
        end, "Every buff and debuff this character has come across, noted down as you play." },
    }) do
        local b = Kit.Button(pane, s[1], 60, 24, s[2])
        b:SetWidth(math.floor(b.text:GetStringWidth() + 20.5))
        b:SetPoint("TOPLEFT", x, -60)
        b.tipTitle, b.tip = s[1], s[3]
        x = x + b:GetWidth() + 6
        sources[#sources + 1] = b
    end

    local words = Kit.Text(pane, "", 11, Kit.C.sub)
    words:SetWidth(width)
    words:SetSpacing(2)
    words:SetWordWrap(true)
    local clear = Kit.Button(pane, "Clear", 44, 20, function()
        spellBox:SetText("")
        Say({}, "")
    end, "ghost")
    clear:SetPoint("TOPRIGHT", 6, 4)
    local scroll = InnerScroll(pane, page, width - 2)
    scroll:SetPoint("TOPLEFT", words, "BOTTOMLEFT", -10, -7)
    scroll:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -12, 0)

    local function Make(i)
        local row = Kit.ListRow(scroll.content, { height = 38, iconSize = 22 })
        row:SetPoint("TOPLEFT", 0, -(i - 1) * (38 + ROW_GAP))
        row:SetPoint("TOPRIGHT", 0, -(i - 1) * (38 + ROW_GAP))
        row:RegisterForClicks("LeftButtonUp")
        row.mark = Kit.Glyph(row, "plus", 11, C.accent)
        row.mark:SetPoint("RIGHT", -12, 0)
        row.onClick = function(self)
            if self.itemEntry then AddItem(self.itemEntry) else AddSpell(self.spellID) end
        end
        SpellTip(row)
        rows[i] = row
        return row
    end
    local function Show(i, name, sub, icon, listed)
        local row = rows[i] or Make(i)
        row:Set({ title = name, sub = sub, icon = icon, dim = listed })
        row.note:SetPoint("RIGHT", -28, 0)
        row.mark:SetGlyph(listed and "check" or "plus")
        row.mark:SetVertexColor(unpack(listed and Kit.C.sub or C.accent))
        row:Show()
        return row
    end

    local WHERE = { tracked = "cooldown manager", seen = "seen before", spellbook = "your spellbook" }
    local function SpellRows()
        for i, found in ipairs(results) do
            local listed = E().spells[found.spellID]
            local bits = { tostring(found.spellID) }
            -- Spells that share a name are one row. Which is added makes no difference: all
            -- of them are looked for.
            if (found.idCount or 1) > 1 then bits[1] = bits[1] .. (" and %d more"):format(found.idCount - 1) end
            if found.mine then bits[#bits + 1] = "yours" end
            if found.harmful ~= nil then bits[#bits + 1] = found.harmful and "debuff" or "buff" end
            bits[#bits + 1] = WHERE[found.source]
            if IsUnit() and CannotHide(found.spellID) then bits[#bits + 1] = CANNOT_HIDE end
            local row = Show(i, found.name, table.concat(bits, ", "), found.icon or SpellIcon(found.spellID), listed)
            row.spellID, row.itemEntry = found.spellID, nil
        end
        return #results
    end
    -- Read every time: bags change all the while.
    local function ItemRows()
        local n, have = 0, E().items or {}
        local function Fits(name) return itemFilter == "" or name:lower():find(itemFilter, 1, true) end
        for _, t in ipairs(NAU.TRINKET_ENTRIES) do
            if Fits(t.label) then
                n = n + 1
                local itemID = NAU.ResolveItem(t.key)
                local row = Show(n, t.label, itemID and NAU.ItemName(itemID) or "nothing worn",
                                 itemID and NAU.ItemIcon(itemID) or QUESTION_MARK, have[t.key])
                row.spellID, row.itemEntry = nil, t.key
            end
        end
        for _, item in ipairs(NAU.BagItems()) do
            if Fits(item.name or "") then
                n = n + 1
                local row = Show(n, item.name, ("%d, %d in your bags"):format(item.itemID, item.count or 0),
                                 item.icon, have[item.itemID])
                row.spellID, row.itemEntry = nil, item.itemID
            end
        end
        return n
    end

    return function()
        local items = IsItems()
        title:SetText(items and "Add an item" or "Add a spell")
        spellBox:SetShown(not items)
        itemBox:SetShown(items)
        for _, b in ipairs(sources) do b:SetShown(not items) end
        words:ClearAllPoints()
        words:SetPoint("TOPLEFT", 0, items and -62 or -95)
        -- What was typed has a cross of its own; this is for what a button listed.
        clear:SetShown(not items and note ~= "" and (spellBox:GetText() or "") == "")
        if items then
            words:SetText("A trinket slot follows whatever you wear there. For something not in your bags, type its ID and press Enter.")
        elseif note ~= "" then
            words:SetText(note)
        else
            local state, names = NAU.SpellIndexState()
            words:SetText(state == "ready"
                and ("Searches all %s spells in the game by name. The buttons list what is on somebody right now.")
                    :format(BreakUpLargeNumbers and BreakUpLargeNumbers(names) or names)
                or "Searches your spellbook and every aura this character has seen. The buttons list what is on somebody right now.")
        end
        local n = items and ItemRows() or SpellRows()
        for i = n + 1, #rows do rows[i]:Hide() end
        scroll.content:SetHeight(math.max(1, n * (38 + ROW_GAP)))
        scroll:UpdateBar()
    end, function() return results end
end

-- The four ways to choose, each with a small picture of what it puts on screen: lit
-- icons, places held empty, one left out, and dull ones that wait.
local TILE_H, TILE_GAP = 92, 10
local LIT, OFF, DULL, OTHER = { 0.35, 0.72, 1.00, 1 }, "gap", { 0.42, 0.20, 0.22, 1 }, { 0.45, 0.80, 0.55, 1 }
local MODE_LOOK = {
    off     = { icons = { { 0.90, 0.45, 0.42, 1 }, { 0.93, 0.75, 0.35, 1 }, OTHER, LIT },
                text = "The game picks, by the categories below." },
    only    = { icons = { LIT, OFF, LIT, LIT }, text = "Just your spells, each in its own place.",
                tip = "Each spell keeps its place in the order you list them, so one that is not up leaves a gap. Also the only way where a spell can wait for a number of stacks." },
    exclude = { icons = { LIT, OTHER, "out", LIT }, text = "What the categories pick, minus your spells." },
    missing = { icons = { LIT, DULL, LIT, DULL }, text = "All your spells, dull until they land.",
                tip = "Point it at your target and list your dots: what is dull you still owe, what is lit is ticking, and the row never moves." },
}

local function ModeTile(holder, mode, width)
    local look = MODE_LOOK[mode.key]
    local tile = CreateFrame("Button", nil, holder)
    tile.kitLabel = mode.label
    tile:SetSize(width, TILE_H)
    local box = Kit.Panel(tile, 8, Kit.C.well, Kit.C.cardRim)
    for i, kind in ipairs(look.icons) do
        local sq = CreateFrame("Frame", nil, tile)
        sq:SetSize(15, 15)
        sq:SetPoint("TOPLEFT", 11 + (i - 1) * 19, -11)
        if type(kind) == "table" then
            Kit.Round(sq, 3, kind)
        else
            Kit.Panel(sq, 3, Kit.C.well, Kit.C.hover)
            if kind == "out" then Kit.Glyph(sq, "close", 9, Kit.C.danger, "OVERLAY"):SetPoint("CENTER") end
        end
    end
    local name = Kit.Text(tile, mode.label, 12)
    name:SetPoint("TOPLEFT", 11, -36)
    local words = Kit.Text(tile, look.text, 10.5, Kit.C.sub)
    words:SetPoint("TOPLEFT", 11, -54)
    words:SetWidth(width - 20)
    words:SetSpacing(2)
    local tick = Kit.Glyph(tile, "check", 11, C.accent)
    tick:SetPoint("TOPRIGHT", -10, -12)

    local function Paint()
        box:SetRim(unpack(tile.chosen and C.accent or tile.over and Kit.C.hover or Kit.C.cardRim))
        name:SetTextColor(unpack((tile.chosen or tile.over) and { 1, 1, 1 } or Kit.C.text))
        tick:SetShown(tile.chosen)
    end
    tile:SetScript("OnClick", function()
        E().spellMode = mode.key
        window:Changed()
    end)
    tile:SetScript("OnEnter", function(self)
        self.over = true
        Paint()
        if look.tip then Kit.ShowTip(self, mode.label, look.tip) end
    end)
    tile:SetScript("OnLeave", function(self)
        self.over = false
        Paint()
        GameTooltip:Hide()
    end)
    function tile.Refresh()
        tile.chosen = E().spellMode == mode.key
        Paint()
    end
    return tile
end

local function BuildCategories(page, mode)
    local card = Card(page, "Categories", function() return IsUnit() and E().spellMode == mode end)
    card:Note("The game's own, so they catch what you have never met too. An aura must fit every one you switch on; with none on, all show.")
    for _, entry in ipairs(NAU.TOKENS) do
        local function Get() return E().tokens[entry.key] or "off" end
        local function Set(v) E().tokens[entry.key] = v ~= "off" and v or nil end
        local modes = NAU.TokenModes(entry)
        if #modes > 2 then
            for _, m in ipairs(modes) do m.label = Capital(m.label) end
            card:Segment({ label = entry.label, desc = entry.hint, options = modes, get = Get, set = Set,
                           default = function() return "off" end })
        else
            card:Switch({ label = entry.label, desc = entry.hint,
                          get = function() return Get() == "require" end,
                          set = function(on) Set(on and "require" or "off") end,
                          default = function() return false end })
        end
    end
    if mode ~= "off" then return end
    card:Note(function()
        local n = #ListOf(E())
        return ("Your list of %d spell%s is kept, for when you pick another way above."):format(n, n == 1 and "" or "s")
    end, function() return #ListOf(E()) > 0 end)
end

local function BuildSpellsPage()
    local page = window:Page({ key = "spells", label = "Spells", icon = "star" })

    Card(page, nil, IsGroup):Note("A group has no spells of its own. Pick one of the auras inside it to choose what that one shows.")

    local card = Card(page, nil, IsUnit)
    local holder, tiles = CreateFrame("Frame"), {}
    local tileW = (page.width - 32 - TILE_GAP * (#NAU.SPELL_MODES - 1)) / #NAU.SPELL_MODES
    for i, mode in ipairs(NAU.SPELL_MODES) do
        tiles[i] = ModeTile(holder, mode, tileW)
        tiles[i]:SetPoint("TOPLEFT", (i - 1) * (tileW + TILE_GAP), 0)
    end
    holder.Refresh = function() for _, t in ipairs(tiles) do t.Refresh() end end
    card:Custom(holder, TILE_H)

    -- Instead of the list where they do all the choosing, below it where they only start it.
    BuildCategories(page, "off")

    -- Not while the categories decide, when nothing on it is used.
    card = Card(page, nil, function() return IsAura() and not (IsUnit() and E().spellMode == "off") end)
    local both = CreateFrame("Frame")
    local width = (page.width - 32 - PANE_GAP) / 2
    local left, right = CreateFrame("Frame", nil, both), CreateFrame("Frame", nil, both)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(width)
    right:SetPoint("TOPRIGHT")
    right:SetPoint("BOTTOMRIGHT")
    right:SetWidth(width)
    local line = both:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOP")
    line:SetPoint("BOTTOM")
    line:SetWidth(1)
    line:SetColorTexture(unpack(Kit.C.line))
    local RefreshListed = BuildListed(left, page, width)
    local RefreshFinder, Found = BuildFinder(right, page, width)
    local bothRow
    both.Refresh = function()
        if not IsAura() then return end
        -- The page to itself when there is nothing above it.
        bothRow.controlH = IsUnit() and 300 or 474
        both:SetHeight(bothRow.controlH)
        RefreshListed()
        RefreshFinder()
    end
    bothRow = card:Custom(both, 300, { tight = true })
    card:Note(function()
        local any = false
        for _, id in ipairs(ListOf(E())) do any = any or CannotHide(id) end
        for _, found in ipairs(Found()) do any = any or CannotHide(found.spellID) end
        return "The game draws these itself, so they keep working in raids and keys."
            .. (any and " One marked " .. CANNOT_HIDE .. " looks the same, but the game never says whether it is up, so an aura that lists it is not put away when empty." or "")
    end, IsUnit)

    BuildCategories(page, "exclude")
end

--------------------------------------------------------------------------------
-- Icon, or Text: the page is named after how the aura is shown
--------------------------------------------------------------------------------

-- The colour, font and shadow every piece of text has. `prefix` is "name", "timer" or
-- "stack". What a piece of text is made of is fixed with its icon, so these rebuild.
local function TextRows(card, prefix, most, show)
    local function Shadowed() return show() and E()[prefix .. "Shadow"] end
    card:Color({
        label = "Colour", show = show,
        get = function() return E()[prefix .. "Color"] end,
        default = function() return NAU.groupDefaults[prefix .. "Color"] end,
    })
    card:Dropdown(Font(prefix .. "Font", { label = "Font", show = show }, true, Rebuild))
    SizeSlider(card, prefix .. "Size", prefix, most, { label = "Size", show = show }, Rebuild)
    card:Segment(Setting(prefix .. "Outline", { label = "Outline", options = OUTLINES, show = show }, Rebuild))
    card:Switch(Setting(prefix .. "Shadow", { label = "Drop shadow", show = show,
        desc = "Helps on a bright background, where an outline alone does not." }, Rebuild))
    card:Color({
        label = "Shadow colour", alpha = true, show = Shadowed,
        get = function() return E()[prefix .. "ShadowColor"] end,
        default = function() return NAU.groupDefaults[prefix .. "ShadowColor"] end,
    })
    card:Slider(Setting(prefix .. "ShadowX", { label = "Shadow across", min = -20, max = 20, step = 1, format = "%d px",
        show = Shadowed }, Rebuild))
    card:Slider(Setting(prefix .. "ShadowY", { label = "Shadow up", min = -20, max = 20, step = 1, format = "%d px",
        show = Shadowed }, Rebuild))
end

local function BuildDisplayPage()
    local page = window:Page({ key = "display", label = "Icon", icon = "grid" })

    Card(page, nil, IsGroup):Note("A group draws nothing itself. Each aura inside it has its own look.")

    local card = Card(page, "Icon", IsIcon)
    card:Switch(Setting("zoomIcon", { label = "Crop the icon border", desc = "Trims the dull edge off the game's icons." }))
    card:Switch(Setting("showSwipe", { label = "Cooldown swipe",
        desc = "The dark sweep that counts the time down. The game draws it, so it is always right." }))
    card:Segment(Setting("reverseSwipe", {
        label = "As time runs out", show = function() return E().showSwipe end,
        options = {
            { key = false, label = "Brightens", tip = "The dark part is the time left, and shrinks away." },
            { key = true, label = "Darkens", tip = "The icon starts clear and darkens as time is spent, as most cooldowns do." },
        },
    }))

    local function Bordered() return E().showBorder end
    card = Card(page, "Border", IsIcon)
    card:Switch(Setting("showBorder", { label = "Show a border" }))
    card:Slider(Setting("borderSize", { label = "Thickness", min = 1, max = 6, step = 1, format = "%d px", show = Bordered }))
    card:Color({
        label = "Colour", alpha = true, show = Bordered,
        get = function() return E().borderColor end,
        default = function() return NAU.groupDefaults.borderColor end,
    })

    card = Card(page, "While a spell is missing", function() return IsIcon() and IsUnit() and E().spellMode == "missing" end)
    card:Switch(Setting("missingDesat", { label = "Grey out the icon", desc = "So it cannot be mistaken for the real one." }))
    card:Color({
        label = "Tint", alpha = true,
        get = function() return E().missingTint end,
        default = function() return NAU.groupDefaults.missingTint end,
    })
    card:Switch(Setting("missingBorder", { label = "Border in the same colour" }))

    card = Card(page, "Text", IsText)
    FieldRow(card, {
        label = "Words", placeholder = "The spell's own name", desc = "Leave it empty for the spell's own name.",
        get = function() return E().nameText or "" end,
        set = function(text)
            local wanted = text:match("^%s*(.-)%s*$")
            if wanted == (E().nameText or "") then return end
            E().nameText = wanted
            Rebuild()
        end,
    })
    TextRows(card, "name", 200, IsText)
end

--------------------------------------------------------------------------------
-- Look: the numbers, and the font everything starts from
--------------------------------------------------------------------------------
local function BuildLookPage()
    local page = window:Page({ key = "look", label = "Look", icon = "pencil" })
    local function Numbers() return IsAura() and NAU.WantsNumbers(E()) and true or false end

    Card(page, nil, IsGroup):Note("A group has no look of its own. Pick one of the auras inside it.")

    local card = Card(page, "Font", IsAura)
    card:Dropdown(Font("font", { label = "Font", desc = "Every text on this aura starts from this one." }))
    SizeSlider(card, "fontSize", nil, 72, { label = "Size" })
    card:Segment(Setting("fontOutline", { label = "Outline", options = {
        { key = "NONE", label = "None" }, { key = "OUTLINE", label = "Thin" }, { key = "THICKOUTLINE", label = "Thick" },
    } }))

    local function Number(prefix, switch, title, label, desc)
        local function On() return E()[switch] end
        -- The offsets start from a chosen place, so they mean nothing until there is one.
        local function Placed() return On() and (E()[prefix .. "Anchor"] or "auto") ~= "auto" end
        card = Card(page, title, Numbers)
        card:Switch(Setting(switch, { label = label, desc = desc }))
        card:Dropdown(Pick(prefix .. "Anchor", { label = "Position", options = NAU.TEXT_ANCHORS, show = On }, Rebuild))
        card:Segment(Setting(prefix .. "Outside", {
            label = "Sits", options = { { key = false, label = "Inside the icon" }, { key = true, label = "Outside" } },
            -- There is no outside of the middle.
            show = function() return Placed() and E()[prefix .. "Anchor"] ~= "CENTER" end,
        }, Rebuild))
        card:Slider(Setting(prefix .. "X", { label = "Across", min = -80, max = 80, step = 1, format = "%d px", show = Placed }, Rebuild))
        card:Slider(Setting(prefix .. "Y", { label = "Up", min = -80, max = 80, step = 1, format = "%d px", show = Placed }, Rebuild))
        TextRows(card, prefix, 72, On)
    end
    Number("timer", "showTimer", "Time remaining", "Show the time remaining")
    Number("stack", "showStacks", "Stack count", "Show the stack count")

    Card(page, nil, function() return Numbers() and IsCooldown() end):Note(
        "For a cooldown the stack count is the number of charges, and a spell without charges shows none. In a fight the time is the sweep's own number.")
    Card(page, nil, function() return IsAura() and not Numbers() end):Note(
        "Shown as text, an aura has no countdown or stack count. Show it as an icon to get those.")

    card = Card(page, "Same look everywhere", IsAura)
    card:Button({
        label = "Use this look for every aura", button = "Copy to all", icon = "copy",
        desc = "Copies size, spacing, fonts and colours. What each aura shows, and where it sits, stays as it is.",
        func = function()
            local n = NAU.ApplyLookEverywhere(selectedID)
            NAU.Print(("copied this look onto %d other aura%s."):format(n, n == 1 and "" or "s"))
            window:Changed()
        end,
    })
end

--------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------
local function BuildLayoutPage()
    local page = window:Page({ key = "layout", label = "Layout", icon = "move" })

    -- The game lines these up itself. Which end it starts from is ours to say; wrapping
    -- is not.
    local function ByGame() return IsAura() and NAU.EngineArranged(E()) end
    local function ByUs() return not ByGame() end

    local card = Card(page, "Arrangement")
    card:Segment(Setting("growth", { label = "Grows", options = NAU.GROWTH, show = ByUs }))
    card:Segment({
        label = "Grows", show = ByGame, desc = "The game lines these up itself, in one row.",
        options = { { key = "RIGHT", label = "Right" }, { key = "LEFT", label = "Left" } },
        get = function() return E().growth == "LEFT" and "LEFT" or "RIGHT" end,
        set = function(v) E().growth = v end,
        default = function() return NAU.groupDefaults.growth end,
    })
    card:Slider(Setting("size", { label = "Icon size", min = 12, max = 96, step = 1, format = "%d px", show = IsIcon }))
    local spacing = Setting("spacing", { label = "Spacing", min = 0, max = 24, step = 1, format = "%d px" })
    -- A group starts looser: its gap is between whole auras.
    spacing.default = function() return IsGroup() and 8 or NAU.groupDefaults.spacing end
    card:Slider(spacing)
    card:Slider(Setting("scale", { label = "Scale", min = 0.5, max = 2, step = 0.05, percent = true }))
    -- An action, not a rule the group keeps to: that would throw away wherever each aura
    -- had been put, the moment it joined.
    card:Button({
        label = "Line up the auras inside", button = "Line them up", icon = "grid", show = IsGroup,
        desc = "A group leaves its auras where you put them, until you ask for this.",
        func = function()
            local n = NAU.ArrangeContainer(selectedID)
            if n > 0 then NAU.Print(("lined up %d aura%s."):format(n, n == 1 and "" or "s")) end
            NAU.RefreshOptions()
        end,
    })

    -- Not for cooldowns and items: those show everything on their list.
    card = Card(page, "How many", IsUnit)
    card:Slider(Setting("maxCount", { label = "Most icons shown", min = 1, max = 40, step = 1 }))
    card:Slider(Setting("perRow", { label = "Wrap after", min = 1, max = 20, step = 1, show = ByUs,
        desc = "Icons past this start a new line." }))
    card = Card(page, "How many", function() return IsAura() and not IsUnit() and ByUs() end)
    card:Slider(Setting("perRow", { label = "Wrap after", min = 1, max = 20, step = 1,
        desc = "Icons past this start a new line." }))

    -- An aura can hang from any corner of the screen, so an offset runs a whole screen
    -- either way. Read and written through the display: where a group is follows from the
    -- auras in it, and it moves by moving them.
    local wide = math.ceil(UIParent and UIParent:GetWidth() or 1920)
    local high = math.ceil(UIParent and UIParent:GetHeight() or 1080)
    local function At(axis)
        if not G() then return 0 end
        return (select(axis, NAU.GroupPosition(selectedID)))
    end
    card = Card(page, "Position")
    card:Slider({ label = "Across", min = -wide, max = wide, step = 1,
        get = function() return At(1) end,
        set = function(v) NAU.MoveGroupTo(selectedID, v, At(2)) end })
    card:Slider({ label = "Up", min = -high, max = high, step = 1,
        get = function() return At(2) end,
        set = function(v) NAU.MoveGroupTo(selectedID, At(1), v) end })
    card:Button({
        label = "Middle of the screen", button = "Move to centre", icon = "target",
        func = function() NAU.CentreGroup(selectedID); NAU.RefreshOptions() end,
    })
    card:Note(function()
        if IsGroup() then
            return "To drag it, unlock at the bottom left. The frame around the auras moves them all, and an aura inside it moves just that one."
        end
        return ("Measured from the aura's %s. To drag it instead, unlock at the bottom left."):format(
            ({ CENTER = "middle", TOP = "top edge", BOTTOM = "bottom edge", LEFT = "left edge", RIGHT = "right edge" })[E().point or "CENTER"]
            or (E().point:lower():gsub("^(top)", "%1 "):gsub("^(bottom)", "%1 ") .. " corner"))
    end)

    -- One for the whole addon: a grid only some of your auras land on is worse than none.
    card = Card(page, "Dragging, for every aura")
    card:Switch({
        label = "Snap to a grid", desc = "Only while dragging. A number set above is used as it is.",
        get = function() return (NAU.db.snap or 0) > 0 end,
        set = function(on) NAU.db.snap = on and 8 or 0 end,
        default = function() return (NAU.defaults.snap or 0) > 0 end,
    })
    card:Slider({
        label = "Grid size", min = 2, max = 64, step = 1, format = "%d px",
        show = function() return (NAU.db.snap or 0) > 0 end,
        get = function() return (NAU.db.snap or 0) > 0 and NAU.db.snap or 8 end,
        set = function(v) NAU.db.snap = v end,
        default = function() return 8 end,
    })
end

--------------------------------------------------------------------------------
-- Load: when it is there at all
--
-- The game allows two different things. Who and where decide whether an aura is made at
-- all, which it refuses in a fight. The live conditions only show and hide what is
-- already there, so they may change in the middle of a pull.
--------------------------------------------------------------------------------

-- Asked for once: the game's classes do not change.
local classEntries
local function ClassEntries()
    if classEntries then return classEntries end
    classEntries = {}
    for i = 1, GetNumClasses and GetNumClasses() or 0 do
        local name, file = GetClassInfo(i)
        if name and file then
            local color = C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(file)
            classEntries[#classEntries + 1] = { key = file, plain = name,
                label = color and color.GenerateHexColor and "|c" .. color:GenerateHexColor() .. name .. "|r" or name }
        end
    end
    return classEntries
end

local function SetOf(key)
    local g = E()
    g.load = g.load or {}
    g.load[key] = g.load[key] or {}
    return g.load[key]
end

-- Ticked is stored as true and unticked as nothing: a set of falses is not empty, and
-- would mean "loads nowhere".
local function LoadRow(card, label, key, entries, desc)
    return MultiRow(card, {
        label = label, desc = desc,
        entries = function() return entries end,
        isSet = function(member) return SetOf(key)[member] == true end,
        toggle = function(member)
            SetOf(key)[member] = (not SetOf(key)[member]) or nil
            Rebuild()
        end,
    })
end

-- One list: the classes, each with its specs under it once it is ticked. Every spec of
-- every class, not only the player's, because settings are shared between characters.
local function ClassRow(card)
    local function ClassOn(file) return SetOf("classes")[file] == true end
    local function SpecOn(id) local specs = E().specs return specs and specs[id] == true end
    -- A ticked spec shows its class's specs too, or it could not be found to untick.
    local function Open(file)
        if ClassOn(file) then return true end
        for _, s in ipairs(NAU.SpecsForClass(file)) do if SpecOn(s.id) then return true end end
        return false
    end
    MultiRow(card, {
        label = "Class", desc = "Tick a class to choose between its specs.",
        entries = function()
            local out = {}
            for _, c in ipairs(ClassEntries()) do
                out[#out + 1] = c
                if Open(c.key) then
                    for _, s in ipairs(NAU.SpecsForClass(c.key)) do
                        out[#out + 1] = { key = s.id, label = s.name, indent = true }
                    end
                end
            end
            return out
        end,
        -- Classes are text and specs are numbers, which is what tells them apart.
        isSet = function(key)
            if type(key) == "number" then return SpecOn(key) end
            return ClassOn(key)
        end,
        toggle = function(key)
            local g, classes = E(), SetOf("classes")
            g.specs = g.specs or {}
            if type(key) == "number" then
                g.specs[key] = (not g.specs[key]) or nil
                -- A spec of a class that is not ticked counts as no condition at all.
                local file = g.specs[key] and NAU.ClassOfSpec(key)
                if file then classes[file] = true end
            else
                classes[key] = (not classes[key]) or nil
                -- Its specs go with it, or they would go on filtering with no class above them.
                if not classes[key] then
                    for _, s in ipairs(NAU.SpecsForClass(key)) do g.specs[s.id] = nil end
                end
            end
            Rebuild()
        end,
        text = function()
            local parts = {}
            for _, c in ipairs(ClassEntries()) do
                if ClassOn(c.key) then
                    local specs = {}
                    for _, s in ipairs(NAU.SpecsForClass(c.key)) do
                        if SpecOn(s.id) then specs[#specs + 1] = s.name end
                    end
                    parts[#parts + 1] = #specs == 0 and c.plain or #specs == 1 and specs[1] .. " " .. c.plain
                                        or ("%s (%d specs)"):format(c.plain, #specs)
                end
            end
            if #parts == 0 then return "Any" end
            return #parts <= 2 and table.concat(parts, ", ") or #parts .. " classes"
        end,
    })
end

local HIDDEN = { flying = "while you fly", vehicle = "in a vehicle", petBattle = "in a pet battle" }

-- The answer to "why is it not showing", on the page that decides it.
local function Verdict()
    local g = E()
    local answer
    if not g.enabled then
        answer = RED .. "switched off|r."
    elseif not NAU.GroupLoads(g) then
        answer = RED .. "not loaded|r. Something under Who and where does not match."
    elseif NAU.HiddenBy() then
        answer = GOLD .. "hidden " .. (HIDDEN[NAU.HiddenBy()] or NAU.HiddenBy())
            .. "|r, like every aura. You only see it because this window is open."
    elseif not NAU.GroupVisible(g) then
        -- Samples show while this window is open, so it can be on screen and rightly
        -- hidden at once. Saying only "hidden" would read as a fault.
        answer = GOLD .. "hidden by a condition under Only while|r. You only see it because this window is open."
    else
        answer = GREEN .. "loaded and showing|r."
    end
    local function Label(entries, key)
        for _, e in ipairs(entries) do if e.key == key then return e.label end end
        return key and tostring(key)
    end
    local difficulty = Label(NAU.DIFFICULTIES, NAU.DifficultyBucket())
    return "Right now: " .. answer .. "\nYou are: " .. Label(NAU.GROUPTYPES, NAU.GroupType()):lower() .. ", "
        .. Label(NAU.CONTENT, NAU.ContentType()):lower()
        .. (difficulty and ", " .. difficulty or "") .. (InCombatLockdown() and ", in combat" or "") .. "."
end

local function BuildLoadPage()
    local page = window:Page({ key = "load", label = "Load", icon = "power" })

    local card = Card(page, "On or off")
    card:Switch({
        label = "Enabled", desc = "Off means never, whatever is set below.",
        get = function() return E().enabled end,
        set = function(on) NAU.SetEnabled(E(), on); Rebuild() end,
        default = function() return true end,
    })
    card:Note(Verdict)

    card = Card(page, "Who and where")
    ClassRow(card)
    LoadRow(card, "Group", "groupTypes", NAU.GROUPTYPES)
    LoadRow(card, "Place", "content", NAU.CONTENT)
    LoadRow(card, "Difficulty", "difficulty", NAU.DIFFICULTIES, "Any tick here also means not in the open world.")

    card = Card(page, "Only while")
    for _, c in ipairs(NAU.LIVE) do
        local row = Pick(c.key, { label = c.label, desc = c.hint, width = 280, options = c.choices })
        -- Kept under `load`, not on the aura itself.
        row.get = function() return E().load and E().load[c.key] or "any" end
        row.set = function(v)
            E().load = E().load or {}
            E().load[c.key] = v ~= "any" and v or nil
        end
        row.default = function() return "any" end
        card:Dropdown(row)
    end
    card:Button({
        label = "Start over", button = "Clear all conditions", icon = "revert",
        grey = function() return not NAU.HasLoadConditions(E()) end,
        func = function()
            if E().specs then wipe(E().specs) end
            E().load = {}
            Rebuild()
            window:Changed()
        end,
    })

    card = page:Card("Every aura")
    for _, opt in ipairs(NAU.HIDE_OPTIONS) do
        card:Switch({
            label = opt.label, desc = opt.tip,
            get = function() return NAU.db.hideWhen and NAU.db.hideWhen[opt.key] end,
            set = function(on)
                NAU.db.hideWhen = NAU.db.hideWhen or {}
                NAU.db.hideWhen[opt.key] = on
                NAU.RecheckHide()
                NAU.Display:UpdateAll()
            end,
            default = function() return NAU.defaults.hideWhen[opt.key] end,
        })
    end
    card:Button({
        label = "Something not working?", button = "Diagnostics", icon = "info",
        desc = "Prints what every aura is doing to the chat.", func = NAU.Diagnose,
    })
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------
local function Refreshed(self)
    local text = IsText()
    displayNav.text:SetText(text and "Text" or "Icon")
    displayNav.glyph:SetGlyph(text and "text" or "grid")
    -- The next opening starts on the same page.
    if NAU.char then NAU.char.lastTab = self.at end
    RebuildList()
end

local function ToggleLock() NAU.Display:ToggleLock(not NAU.db.locked) end

local function BuildWindow()
    window = Kit.Window({
        name = "nugsAurasOptions", title = "nugsAuras", version = NAU.version,
        icon = "Interface\\AddOns\\nugsAuras\\icon",
        width = WIDTH, height = HEIGHT, tabs = true, railWidth = RAIL_W,
        heading = Heading, refreshed = Refreshed,
        changed = function() NAU.Display:ApplySettings() end,
    })
    selectedID = NAU.char and NAU.char.lastGroup

    window:Signature("/na")
    TooltipSwitch()
    window:FootButton(function() return NAU.db.locked and "Unlock to drag" or "Lock in place" end,
        function() return NAU.db.locked and "lock" or "unlock" end, ToggleLock)
    BuildList()

    BuildWhatPage()
    BuildSpellsPage()
    BuildDisplayPage()
    BuildLookPage()
    BuildLayoutPage()
    BuildLoadPage()
    for _, page in ipairs(window.pages) do
        page:Card(nil, function() return G() == nil end):Button({
            label = "Nothing here yet", desc = "Make your first aura, then choose what it watches.",
            button = "New aura", icon = "plus", kind = "primary", func = NewAura,
        })
    end
    for _, nav in ipairs(window.nav) do if nav.key == "display" then displayNav = nav end end

    local last = NAU.char and NAU.char.lastTab
    window:Open(last and window.pages[last] and last or "filter")
end

function NAU.RefreshOptions()
    if window and NAU.db then window:Refresh() end
end

--------------------------------------------------------------------------------
-- Unlocking
--
-- The things to drag are usually behind this window, so it makes way: unlocking puts it
-- away and shows a small bar instead, and locking brings it back.
--------------------------------------------------------------------------------
local moveBar
-- Unlocking from the slash command with no window open must not bring one up on locking.
local windowWasOpen = false

function NAU.OnLockChanged(locked)
    if not locked then
        if window and window:IsShown() then
            windowWasOpen = true
            window:Hide()
        end
        moveBar = moveBar or Kit.MoveBar({
            name = "nugsAurasMoveBar", title = "Placing your auras",
            hint = "Drag each blue box to where you want it.",
            lock = "Lock auras", onLock = function() NAU.Display:ToggleLock(true) end,
            buttons = { { label = "Sample icons", icon = "eye", func = function() NAU.Display:Test() end } },
        })
        moveBar:Show()
    else
        if moveBar then moveBar:Hide() end
        if windowWasOpen then
            windowWasOpen = false
            if window then window:Show() end
        end
    end
end

--------------------------------------------------------------------------------
-- "Why can I not drag the window"
--
-- That has broken several times, always silently and always for another reason: something
-- lying over the title bar, a click-catcher left up, a flag cleared. So the addon looks
-- for itself on every open, and names the frame in chat when something is in the way.
--------------------------------------------------------------------------------
local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5,
                 FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

-- The strip along the top that drags the window: the one child that takes a drag.
local function TitleBar()
    for _, child in ipairs({ window:GetChildren() }) do
        if child:GetScript("OnDragStart") then return child end
    end
end

function NAU.CheckDraggable(quiet)
    if not window then
        if not quiet then NAU.Print("the options window has not been built yet.") end
        return {}
    end
    local header, problems = TitleBar(), {}
    local function Problem(...) problems[#problems + 1] = string.format(...) end

    if not window:IsMovable() then Problem("the window is not movable") end
    if not window:IsMouseEnabled() then Problem("the window does not take the mouse") end
    if not header then
        Problem("there is no title bar")
    else
        if not header:IsShown() then Problem("the title bar is hidden") end
        if not header:IsMouseEnabled() then Problem("the title bar does not take the mouse") end
    end

    local left, right = header and header:GetLeft(), header and header:GetRight()
    local top, bottom = header and header:GetTop(), header and header:GetBottom()
    if left and right and top and bottom then
        local level = header:GetFrameLevel()
        local function Covers(f)
            local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
            return l and r and t and b and r > left and l < right and t > bottom and b < top
        end

        -- Our own frames, all the way down: what covers it is as likely a button inside a
        -- panel as the panel. The cross in the corner is meant to be over it, and is the
        -- one button that belongs to the window itself.
        local function Walk(frame, depth)
            if depth > 6 then return end
            for _, child in ipairs({ frame:GetChildren() }) do
                local cross = depth == 1 and child:GetObjectType() == "Button"
                if child ~= header and not cross and child:IsShown() then
                    if child:IsMouseEnabled() and child:GetFrameLevel() >= level and Covers(child) then
                        local name = "a frame"
                        pcall(function() name = child:GetDebugName() or name end)
                        Problem("%s covers the title bar (level %d, title bar is %d)", name, child:GetFrameLevel(), level)
                    end
                    -- Not into a scroll area: what is scrolled out of it still says it is up
                    -- there, but is cut off, and takes no clicks.
                    if child:GetObjectType() ~= "ScrollFrame" then Walk(child, depth + 1) end
                end
            end
        end
        Walk(window, 1)

        -- And everybody else's. Every read is guarded: some of UIParent's children are
        -- forbidden to addons, and asking one whether it is shown throws. One that cannot
        -- be asked is the game's own, and is skipped.
        local mine = STRATA[window:GetFrameStrata()] or 0
        for _, other in ipairs({ UIParent:GetChildren() }) do
            if other ~= window then
                local ok, name, strata = pcall(function()
                    if not (other:IsShown() and other:IsMouseEnabled()) then return nil end
                    local s = other:GetFrameStrata()
                    if (STRATA[s] or 0) <= mine or not Covers(other) then return nil end
                    return other:GetDebugName() or "an unnamed frame", s
                end)
                if ok and name then
                    Problem("%s sits above the window (%s over %s)", name, strata, window:GetFrameStrata())
                end
            end
        end
    end
    if quiet then return problems end

    -- How things are, also when nothing is wrong.
    NAU.Print(("window: %s level %d, movable %s, mouse %s"):format(window:GetFrameStrata(), window:GetFrameLevel(),
        tostring(window:IsMovable()), tostring(window:IsMouseEnabled())))
    if header then
        NAU.Print(("title bar: level %d, mouse %s, shown %s"):format(header:GetFrameLevel(),
            tostring(header:IsMouseEnabled()), tostring(header:IsShown())))
    end
    if #problems == 0 then
        NAU.Print("|cff80ff80the window is draggable|r - by its title bar.")
    else
        NAU.Print("|cffff5555the window cannot be dragged:|r")
        for _, p in ipairs(problems) do print("   " .. p) end
    end
    return problems
end

--------------------------------------------------------------------------------
-- Opening and closing
--------------------------------------------------------------------------------
local function EnsureWindow()
    if window then return end
    BuildWindow()
    -- Hooks, never SetScript: the kit has its own on both, and one of them ends a drag
    -- that was still going when the window closed.
    window:HookScript("OnShow", function()
        if moveBar then moveBar:Hide() end
        NAU.Display:SetPreview(true)
        local problems = NAU.CheckDraggable(true)
        if #problems > 0 then
            NAU.Print("|cffff5555the title bar is blocked:|r " .. problems[1])
            NAU.Print("run |cffffd479/na drag|r for the full list.")
        end
    end)
    window:HookScript("OnHide", function()
        NAU.Display:SetPreview(false)
        -- Closed while still unlocked: the bar is the way out of that.
        if not NAU.db.locked then NAU.OnLockChanged(false) end
    end)
end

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

function NAU.InitOptions()
    Kit.GameSettings("nugsAuras", "Buffs, debuffs, cooldowns and items as icons, wherever you want them.", "/na",
        function() if not (window and window:IsShown()) then NAU.ToggleOptions() end end)
end

-- A fight closes the window and locks. Nothing here is protected; it is that both put
-- samples on screen, and in a real pull those cannot be told from the real thing. Nothing
-- comes back by itself afterwards.
local combat = CreateFrame("Frame")
combat:RegisterEvent("PLAYER_REGEN_DISABLED")
combat:SetScript("OnEvent", function()
    if NAU.db and not NAU.db.locked then
        -- First, or locking would open the window again at the start of a pull. And not
        -- through ToggleLock, which says so in chat every time.
        windowWasOpen = false
        NAU.Display:SetLocked(true)
        NAU.OnLockChanged(true)
        NAU.RefreshOptions()
    end
    if window and window:IsShown() then window:Hide() end
    NAU.Display:StopTest()
end)
