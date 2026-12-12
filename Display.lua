--------------------------------------------------------------------------------
-- nugsAuras
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsAuras  -  Display.lua
-- Turns a group's filter into icons on the screen.
--
-- 12.1 changed the premise this file was built on. The old shape relied on an
-- aura's *existence* being readable even though its *identity* was secret: count
-- the instance ids, lay out that many icons, pour secret values straight into
-- widgets. That is over. On 12.1 every aura read is refused in combat - the by-id
-- lookups return nil and the enumerating ones throw - because an addon is tainted
-- by definition. Measured on the PTR, in the open world, not inferred.
--
-- So the addon stopped reading auras. It now builds an AuraContainer, hands the
-- engine a filter and a set of allowed spell ids, and supplies the widgets that
-- Blizzard pushes data into. The aura never enters Lua at all, which is why
-- secrecy stops applying: the same principle as letting a StatusBar do arithmetic
-- the addon is not permitted to do, applied to an entire display.
--
-- What that buys, concretely: the icons keep updating through a pull. What it
-- costs: the addon can no longer know which spell is in a given button, so
-- anything keyed on identity has to be said up front as a filter instead of
-- decided afterwards from a read.
--
-- The spell-search code further down survives untouched, because a settings window
-- is open out of combat by definition and every one of those calls still answers.
--------------------------------------------------------------------------------

local ADDON_NAME, NAU = ...

local Display = {}
NAU.Display = Display

local Plain = NAU.Plain

-- Live frames, keyed by group id. Never rebuilt wholesale while the group still
-- exists: the buttons are pooled and reused so a running cooldown swipe is not
-- restarted every time a setting changes.
local frames = {}

local anchorsShown = false     -- unlocked, so every group shows its grab handle
local testing      = false     -- /na test
local previewing   = false     -- the options window is open

--------------------------------------------------------------------------------
-- Capability probe
--
-- These are still reported by /na diag and still used by the options window, which
-- runs out of combat where they all answer. They no longer drive the display.
--------------------------------------------------------------------------------

local UA = C_UnitAuras or {}

local HAS = {
    unitAuras   = UA.GetUnitAuras                  ~= nil,
    byInstance  = UA.GetAuraDataByAuraInstanceID   ~= nil,
    bySpellID   = UA.GetUnitAuraBySpellID          ~= nil,
}
NAU.HAS = HAS

-- The engine is now a requirement rather than an upgrade, so a client without it
-- has to be detected once and said out loud. Failing quietly here would produce an
-- addon that loads, opens its settings, saves groups and draws nothing - which
-- reads as "my auras are not up yet" rather than as "this needs 12.1", and that is
-- the single most expensive kind of bug this project keeps rediscovering.
Display.hasEngine = false
do
    local ok, f = pcall(CreateFrame, "AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
    if ok and f and f.AddAuraGroup and f.AddAuraSlot then
        Display.hasEngine = true
        f:Hide()
    end
end
Display.engine = Display.hasEngine and "AuraContainer" or "unavailable"

--------------------------------------------------------------------------------
-- Layout
--
-- Plain arithmetic on plain numbers. The index of an icon within the group comes
-- from the position in the instance-id array, which is not secret, so none of this
-- touches anything it is not allowed to.
--------------------------------------------------------------------------------

local GROWTH = {
    RIGHT = { anchor = "TOPLEFT",    dx =  1, dy = -1, horizontal = true  },
    LEFT  = { anchor = "TOPRIGHT",   dx = -1, dy = -1, horizontal = true  },
    DOWN  = { anchor = "TOPLEFT",    dx =  1, dy = -1, horizontal = false },
    UP    = { anchor = "BOTTOMLEFT", dx =  1, dy =  1, horizontal = false },
}

-- `anchorTo` is passed in rather than discovered. Calling button:GetParent() on an
-- engine-owned button raises "Attempt to access forbidden object from code tainted by
-- an AddOn" - the parent is a restricted object and asking for it is the violation,
-- regardless of what we would do with it. Anchoring an engine button IS permitted;
-- interrogating it is not.
--
-- Passing the frame we already own avoids the question entirely, and it is a frame
-- this file created, so nothing about it is restricted.
local function PlaceButton(g, button, index, anchorTo)
    local dir  = GROWTH[g.growth] or GROWTH.RIGHT
    local per  = math.max(1, g.perRow)

    -- Per axis, not one number. An icon is square so a single step served both
    -- directions; a bar is 180 by 18 and stepping down the screen by 180 leaves nine
    -- rows of empty space between every bar.
    local w, h  = NAU.ElementSize(g)
    local stepX = w + g.spacing
    local stepY = h + g.spacing

    local major = (index - 1) % per          -- along the growth direction
    local minor = math.floor((index - 1) / per)  -- the wrapped line

    local offX, offY
    if dir.horizontal then
        offX = major * stepX * dir.dx
        offY = minor * stepY * dir.dy
    else
        offX = minor * stepX * dir.dx
        offY = major * stepY * dir.dy
    end

    -- Guarded, because moving an engine button is not always permitted.
    --
    -- Positioning one works when it is created and is refused later - "Attempt to
    -- access forbidden object" on ClearAllPoints - so calling this on every update
    -- threw once per slot per pass. 863 errors in one sitting.
    --
    -- Slots are therefore placed ONCE, at creation, and everything that would change
    -- a position - icon size, spacing, growth, per-row - is part of the look
    -- signature, which rebuilds the container and its slots anyway. A pcall on top,
    -- because "sometimes permitted" is not a thing to leave unguarded.
    local ok = pcall(button.ClearAllPoints, button)
    if not ok then return end
    pcall(button.SetPoint, button, dir.anchor, anchorTo, dir.anchor, offX, offY)
    pcall(button.SetSize, button, w, h)
end

--------------------------------------------------------------------------------
-- Buttons
--------------------------------------------------------------------------------

local function CreateButton(parent, index)
    local b = CreateFrame("Frame", nil, parent)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()

    -- The swipe is a real Cooldown frame rather than anything hand-drawn, because
    -- SetCooldownFromDurationObject is the only way a secret duration can drive an
    -- animation. The widget does the arithmetic the addon is not allowed to do.
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints()
    b.cd:SetDrawEdge(false)
    b.cd:SetDrawBling(false)
    b.cd:SetHideCountdownNumbers(true)

    b.border = b:CreateTexture(nil, "BACKGROUND")

    -- Preview counterparts of the bar and name the engine binds on a real button.
    -- Created here too, so a preview of a bar looks like a bar rather than like an
    -- icon standing in for one - the preview is how you judge the layout, and a
    -- preview drawn in the wrong shape is worse than none.
    b.bar = CreateFrame("StatusBar", nil, b)
    b.bar:SetAllPoints()
    b.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    b.barBG = b.bar:CreateTexture(nil, "BACKGROUND")
    b.barBG:SetAllPoints()
    b.barBG:SetColorTexture(0, 0, 0, 0.55)
    b.bar:Hide()

    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.name:Hide()

    b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.count:SetPoint("BOTTOMRIGHT", 2, -1)

    b.timer = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.timer:SetPoint("TOP", b, "BOTTOM", 0, -1)

    return b
end

-- The words the name line shows: whatever was typed, or the real name if nothing was.
--
-- One function because there are four places that write this string - the sample
-- painter, the cooldown painter, the item painter and the live binding - and a custom
-- caption that worked on three of them would read as a bug in the fourth rather than
-- as a setting that only half applies.
local function NameText(g, fallback)
    local custom = g and g.nameText
    if type(custom) == "string" and custom ~= "" then return custom end
    return fallback
end

-- Writes it, then fits it to the box. One call, because the fit has to happen AFTER
-- the words are in - measuring a font string before setting its text measures the
-- previous caption - and four separate places write this line.
local function SetName(fs, g, fallback)
    fs:SetText(NameText(g, fallback))
end

-- In Core, beside DisplayMode and ElementSize, because it is the same kind of
-- question - what this aura IS - rather than a detail of how one painter draws it.
-- Being answerable off the model is also what makes it testable.
local WantsSwipe = NAU.WantsSwipe

-- SAMPLE buttons only - the plain frames this addon creates for /na test. Engine
-- buttons are styled once inside BuildRegions, before their regions are handed over,
-- and must never be touched again.
local function StyleButton(g, b)
    -- Laid out the same way BuildRegions lays out a real button, so what you place
    -- while previewing is the shape the thing will actually be.
    local mode      = NAU.DisplayMode(g)
    local wantsBar  = mode == "bar"
    local wantsText = mode == "text"
    local wantsIcon = mode == "icon"
    local iconSize  = g.size or 36

    b.icon:ClearAllPoints()
    if wantsIcon then
        b.icon:SetAllPoints()
        b.icon:Show()
    else
        -- Text and bars draw no icon at all. This used to be "everything that is not
        -- a bar or an icon-with-text", which swept up text-only too and stretched the
        -- spell icon across the whole element with the words on top of it.
        b.icon:Hide()
    end

    if g.zoomIcon then
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    else
        b.icon:SetTexCoord(0, 1, 0, 1)
    end

    b.bar:SetShown(wantsBar)
    if wantsBar then
        local c = g.barColor or { 0.25, 0.55, 0.85, 1 }
        b.bar:SetStatusBarColor(c[1], c[2], c[3], c[4] or 1)
        b.bar:SetMinMaxValues(0, 1)
    end

    -- Room on the right for the countdown, and none when there is no countdown. A
    -- fixed 40px gap meant a text-only aura with the timer switched off was squeezed
    -- into a box 40 pixels narrower than the one it had asked for.
    local nameInset = ((g.showTimer and NAU.WantsNumbers(g)) and -40) or -2

    b.name:ClearAllPoints()
    if wantsBar then
        b.name:SetPoint("LEFT", b.bar, "LEFT", 4, 0)
        b.name:SetPoint("RIGHT", b.bar, "RIGHT", nameInset, 0)
    else
        -- ONE anchor, on purpose. Setting LEFT and RIGHT both makes the font string
        -- exactly as wide as the button and clips anything longer at the edge - so
        -- raising the size past what the box could hold made the words disappear off
        -- the end instead of getting bigger. Anchored on one side it draws at whatever
        -- width it needs, and the box is only there for the group's layout.
        b.name:SetPoint("LEFT", 2, 0)
    end
    b.name:SetShown(wantsText or wantsBar)
    NAU.ApplyFontFor(b.name, g, "name")
    b.name:SetTextColor(unpack(g.nameColor or g.timerColor))
    -- The words themselves are written by the painters, all of which go through
    -- NameText, so a caption shows up in the preview as well as on the real thing.

    if not NAU.PlaceText(b.timer, b, g.timerAnchor, g.timerX, g.timerY, g.timerOutside) then
        b.timer:ClearAllPoints()
        if wantsBar or wantsText then
            b.timer:SetPoint("RIGHT", b, "RIGHT", -4, 0)
            b.timer:SetJustifyH("RIGHT")
        else
            b.timer:SetPoint("TOP", b, "BOTTOM", 0, -1)
            b.timer:SetJustifyH("CENTER")
        end
    end

    if not NAU.PlaceText(b.count, b, g.stackAnchor, g.stackX, g.stackY, g.stackOutside) then
        b.count:ClearAllPoints()
        b.count:SetPoint("BOTTOMRIGHT", 2, -1)
    end

    -- The swipe belongs to the ICON. On a bar the drain is the swipe, and on text
    -- there is nothing for it to sweep across - it would just darken the words.
    b.cd:SetShown(WantsSwipe(g))

    -- The border frames the icon too. A group switched from Icon to Text keeps
    -- showBorder set - the checkbox is not even on screen in text mode - and without
    -- this it would go on drawing a box around the words.
    if g.showBorder and wantsIcon and not wantsBar then
        local s = g.borderSize
        b.border:ClearAllPoints()
        b.border:SetPoint("TOPLEFT", -s, s)
        b.border:SetPoint("BOTTOMRIGHT", s, -s)
        local c = g.borderColor
        b.border:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
        b.border:Show()
    else
        b.border:Hide()
    end

    NAU.ApplyFontFor(b.count, g, "stack")
    NAU.ApplyFontFor(b.timer, g, "timer")
    b.count:SetTextColor(unpack(g.stackColor))
    b.timer:SetTextColor(unpack(g.timerColor))
    -- Text on its own carries neither. See NAU.WantsNumbers.
    local numbers = NAU.WantsNumbers(g)
    b.count:SetShown(g.showStacks and numbers)
    b.timer:SetShown(g.showTimer and numbers)
end

--------------------------------------------------------------------------------
-- Timer text
--
-- Binding a duration object into a FontString by hand is gone: the engine button's
-- SetDurationText does it, and does it for auras this addon is not allowed to read.
-- Only the teardown survives, for the sample icons - those are drawn on plain
-- frames of our own and still need their text cleared between passes.
--------------------------------------------------------------------------------

local function UnbindTimer(b)
    if b.binding then pcall(b.binding.Disable, b.binding) end
    b.timer:SetText("")
end

--------------------------------------------------------------------------------
-- The spell database, for the options window only
--
-- Everything from here to the end of this section exists to let somebody BUILD a
-- group: search for a spell, see what it is called, and be told whether the client
-- will admit it exists. None of it draws anything, and none of it runs in combat.
--
-- That distinction is new in 12.1 and it is the reason this code survived the
-- rewrite. Reading auras to display them is dead - the engine does that now. But
-- reading them to populate a settings window is fine, because a settings window is
-- open out of combat by definition, and out of combat every one of these calls
-- still answers normally.
--
-- The inverted lookup below is still the trick that makes the picker work: asking
-- "which spell is this aura" is forbidden, but asking "does this unit have spell
-- 774 on it" takes a plain id from the addon and answers directly. It is used here
-- to show the player what is currently on them so they can add it to a list.
--
-- The catch worth keeping in mind: the lookup only answers for spells Blizzard has
-- declassified, and for anything else it returns nil - indistinguishable from "the
-- aura is not there". So the options window reports readability per spell rather
-- than pretending a nil means absent.
--------------------------------------------------------------------------------

-- Answers whether a specific spell can be read as an aura right now. Plain, and
-- safe to branch on. Used to decide whether the spell path is worth running and,
-- in the options window, to mark each listed spell as readable or not.
function NAU.SpellIsReadable(spellID)
    if not (C_Secrets and C_Secrets.ShouldSpellAuraBeSecret) then
        -- No secret system at all (Classic, or a build before 12.0): everything reads.
        return true
    end
    local ok, secret = pcall(C_Secrets.ShouldSpellAuraBeSecret, spellID)
    if not ok then return nil end
    return not secret
end

-- Static, context-free secrecy for a spell, so the options window can say "this
-- one never works" rather than "this one is not working at the moment".
function NAU.SpellSecrecy(spellID)
    if not (C_Secrets and C_Secrets.GetSpellAuraSecrecy and Enum and Enum.SecrecyLevel) then
        return nil
    end
    local ok, level = pcall(C_Secrets.GetSpellAuraSecrecy, spellID)
    if not ok then return nil end
    if level == Enum.SecrecyLevel.NeverSecret then return "always" end
    if level == Enum.SecrecyLevel.AlwaysSecret then return "never" end
    return "sometimes"
end

--------------------------------------------------------------------------------
-- Finding a spell id
--
-- Out of combat nothing is secret, so the auras actually on a unit can be read in
-- full - name, id and all. That is the only reliable way to learn the id of a
-- debuff you care about: the id in a tooltip addon or on a website is often the
-- *cast* spell rather than the aura it applies, and those differ more often than
-- people expect.
--
-- So the workflow is: put the aura on something out of combat, scan, and add it
-- from the list. No typing, and no chance of adding an id that was never going to
-- match anything.
--------------------------------------------------------------------------------

-- Returns an array of { spellID, name, icon, harmful, mine }, plus a count of the
-- auras that were present but unreadable. A non-zero skip count is the whole
-- explanation for a short list, so it is reported rather than swallowed.
function NAU.ScanAuras(unit)
    if not UnitName(unit) then
        return nil, 0, "there is no " .. unit
    end

    local out, seen, skipped = {}, {}, 0

    -- api121-ok: this is the options window's "what is on me right now" scanner. It
    -- is driven by a button in a settings panel, which cannot be open in combat, so
    -- the read below always answers. Nothing here draws a live display.
    for _, filter in ipairs({ "HARMFUL", "HELPFUL" }) do
        local auras
        if HAS.unitAuras then
            local ok, result = pcall(UA.GetUnitAuras, unit, filter, 60)
            if ok then auras = result end
        end

        if NAU.Walkable(auras) then
            for _, aura in ipairs(auras) do
                -- Plain() rather than a direct read: in combat every one of these
                -- is secret, and the count of what we could not read is the honest
                -- thing to show.
                local spellID = Plain(aura.spellId)
                if spellID == nil then
                    skipped = skipped + 1
                elseif not seen[spellID] then
                    seen[spellID] = true
                    -- The name is resolved from the plain id rather than taken off
                    -- the aura, so it is a plain string we may compare and sort.
                    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
                    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellID)
                    out[#out + 1] = {
                        spellID = spellID,
                        name    = name or ("spell " .. spellID),
                        icon    = info and info.iconID or nil,
                        harmful = (filter == "HARMFUL"),
                        mine    = aura.isFromPlayerOrPlayerPet,
                        -- Plain right now, because nothing is secret while this
                        -- runs. Recorded so a cast-driven estimate later has a real
                        -- length to count down instead of a guess.
                        duration = Plain(aura.duration),
                    }
                end
            end
        end
    end

    -- Yours first, then by name: the debuff you are hunting is nearly always one
    -- you applied, and everything here is plain, so sorting is allowed.
    table.sort(out, function(a, b)
        if (a.mine and true) ~= (b.mine and true) then return a.mine and true or false end
        return a.name < b.name
    end)

    return out, skipped
end

--------------------------------------------------------------------------------
-- Browsing for a spell id without needing the aura to be up
--
-- Scanning a live unit has a hole in it that cannot be closed: a debuff you want
-- to track exists in combat, and auras can only be read out of combat. Wait for
-- the aura and you cannot read it; wait until you can read it and it has fallen
-- off. Anything built on reading auras inherits that hole.
--
-- So these three sources do not read auras at all. They read *spell* data, which
-- is configuration rather than combat state and is never secret - so they work in
-- combat, out of combat, and whether or not the aura is anywhere near you.
--------------------------------------------------------------------------------

-- Forward-declared: the tracked-spell cache is defined further down with the rest
-- of the Cooldown Manager code, but the browser needs it here. Without these two
-- lines the functions below would close over globals of the same name and silently
-- read nil.
local trackedSpells, BuildTrackedSet

-- Every spell you know. The overriding id is preferred where there is one, because
-- a talent-overridden spell applies its override's aura, and the base id would
-- match nothing.
function NAU.SpellbookSpells()
    local out = {}
    if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines) then return out end

    local banks = { Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0 }

    for _, bank in ipairs(banks) do
        local okLines, numLines = pcall(C_SpellBook.GetNumSpellBookSkillLines)
        if okLines and numLines then
            for line = 1, numLines do
                local okInfo, lineInfo = pcall(C_SpellBook.GetSpellBookSkillLineInfo, line)
                if okInfo and lineInfo then
                    local first = (lineInfo.itemIndexOffset or 0) + 1
                    local last  = (lineInfo.itemIndexOffset or 0) + (lineInfo.numSpellBookItems or 0)
                    for slot = first, last do
                        local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, slot, bank)
                        if ok and info and info.spellID and not info.isPassive
                           and not info.isOffSpec then
                            out[#out + 1] = {
                                spellID = info.spellID,
                                name    = info.name,
                                icon    = info.iconID,
                                source  = "spellbook",
                            }
                        end
                    end
                end
            end
        end
    end
    return out
end

-- What the Cooldown Manager tracks for this spec, resolved to names. These are the
-- best candidates by a distance: they are exactly the spells with auras worth
-- following, and they are the ones the bridge can track in combat.
function NAU.TrackedSpells()
    local out = {}
    if trackedSpells == nil then trackedSpells = BuildTrackedSet() or false end
    if not trackedSpells then return out end

    for spellID in pairs(trackedSpells) do
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
        local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellID)
        if name then
            out[#out + 1] = {
                spellID = spellID,
                name    = name,
                icon    = info and info.iconID or nil,
                source  = "tracked",
            }
        end
    end
    return out
end

--------------------------------------------------------------------------------
-- The seen catalog
--
-- Recorded automatically whenever auras happen to be readable, rather than only
-- when you remember to press Scan. That matters for exactly the case scanning
-- cannot reach: your dots are still ticking for a few seconds after combat drops,
-- and the recorder catches them in that window without you having to time it.
--
-- Per character, because the spells worth tracking follow the class.
--------------------------------------------------------------------------------

local lastRecord = 0
local RECORD_INTERVAL = 2

local function RecordSeenAuras()
    if not (NAU.char and NAU.char.catalog) then return end
    if NAU.AurasAreSecret() then return end

    local now = GetTime()
    if now - lastRecord < RECORD_INTERVAL then return end
    lastRecord = now

    local catalog = NAU.char.catalog
    for _, unit in ipairs({ "target", "player", "focus" }) do
        if UnitName(unit) then
            local found = NAU.ScanAuras(unit)
            if found then
                for _, a in ipairs(found) do
                    local entry = catalog[a.spellID]
                    local known = entry ~= nil
                    if not entry then
                        entry = {}
                        catalog[a.spellID] = entry
                    end
                    -- Refreshed rather than left alone: a spell can be renamed or
                    -- re-iconed between patches, and a stale catalog entry is worse
                    -- than none because it looks authoritative.
                    entry.name    = a.name
                    entry.icon    = a.icon
                    entry.harmful = a.harmful
                    -- Only overwrite with a real length. A zero duration means the
                    -- aura is permanent *or* that we caught it mid-refresh, and
                    -- either way it would ruin a learned countdown.
                    if a.duration and a.duration > 0 then
                        entry.duration = a.duration
                    end
                    if not known then
                        -- Something new was learned, so a cast id that could not be
                        -- resolved before may resolve now.
                        NAU.ClearResolveCache()
                    end
                end
            end
        end
    end
end
NAU.RecordSeenAuras = RecordSeenAuras

--------------------------------------------------------------------------------
-- Cast id to aura id
--
-- The single most common way a spell list ends up empty: the id people have is the
-- one for the *ability*, because that is what the spellbook, the Cooldown Manager
-- and every website hand you - and the aura it applies carries a different one.
-- 343527 casts Execution Sentence; the debuff sitting on the target is not 343527.
--
-- Rather than making that the player's problem, the catalog is searched for an
-- aura with the same name. Names are readable whenever auras are, so any aura this
-- character has ever had recorded can be matched back to the ability that applies
-- it, and the id the player pasted in starts working on its own.
--------------------------------------------------------------------------------

local resolveCache = {}

function NAU.ResolveAuraID(spellID)
    local cached = resolveCache[spellID]
    if cached ~= nil then return cached end

    local resolved = spellID
    local catalog = NAU.char and NAU.char.catalog

    -- A learned pairing beats every guess below: it was observed, not inferred.
    local links = NAU.char and NAU.char.castToAura
    if links and links[spellID] then
        resolveCache[spellID] = links[spellID]
        return links[spellID]
    end

    if catalog then
        -- Already an aura we have seen: nothing to resolve.
        if catalog[spellID] then
            resolved = spellID
        else
            local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
            if name then
                for auraID, entry in pairs(catalog) do
                    if entry.name == name then
                        resolved = auraID
                        break
                    end
                end
            end
        end
    end

    resolveCache[spellID] = resolved
    return resolved
end

-- The catalog grows as auras are seen, so a resolution that failed a minute ago
-- may succeed now. Cleared whenever something new is recorded.
function NAU.ClearResolveCache()
    wipe(resolveCache)
end

-- What a listed id will actually be looked up as, for the options window to show.
-- Returns nil when it resolves to itself, so the UI only speaks up when there is
-- something surprising to say.
function NAU.ResolvedNote(spellID)
    local resolved = NAU.ResolveAuraID(spellID)
    if resolved == spellID then return nil end
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(resolved)
    return resolved, name
end

function NAU.SeenSpells()
    local out = {}
    if not (NAU.char and NAU.char.catalog) then return out end
    for spellID, entry in pairs(NAU.char.catalog) do
        out[#out + 1] = {
            spellID = spellID,
            name    = entry.name or ("spell " .. spellID),
            icon    = entry.icon,
            harmful = entry.harmful,
            source  = "seen",
        }
    end
    return out
end

-- One search across all three, deduplicated, best source first. `query` may be a
-- name fragment or a bare spell id.
-- Every id that shares a name with this one, including it.
--
-- This exists because the engine matches candidate filters on the aura's OWN spell
-- id, and most abilities carry at least two: the one you cast and the one the aura
-- it applies is registered under. A tooltip generally shows the first. Adding a
-- spell by the number on its tooltip therefore had a real chance of matching nothing
-- at all, with no way to tell that apart from "the aura is not up".
--
-- The old read-based version dodged this by matching on NAME when it looked an aura
-- up. That option is gone: the engine is handed numbers and does the matching
-- itself. So the resolution moves to where the filter is built - hand it every id
-- that spell could plausibly be, and whichever one the aura actually carries will
-- match.
--
-- The cost is a name shared by two unrelated spells matching both. That is rare, and
-- far better than the failure it replaces, which was silent.
local relatedCache = {}

function NAU.ClearRelatedCache()
    wipe(relatedCache)
end

function NAU.RelatedSpellIDs(spellID)
    spellID = tonumber(spellID)
    if not spellID then return nil end
    if relatedCache[spellID] then return relatedCache[spellID] end

    local set = { [spellID] = true }
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
    if name then
        local wanted = name:lower()
        for _, list in ipairs({ NAU.TrackedSpells(), NAU.SeenSpells(), NAU.SpellbookSpells() }) do
            for _, entry in ipairs(list) do
                if entry.name and entry.name:lower() == wanted then
                    set[entry.spellID] = true
                end
            end
        end

        -- And every id the full index knows for that name, which is the point of
        -- having it. The three lists above only contain spells this character has
        -- encountered, so the aura id for a trinket proc you have never had up was
        -- unreachable - the filter went out naming only the id you typed, and the
        -- aura that actually landed carried a different one.
        for _, id in ipairs(NAU.IndexIDsForName(name) or {}) do
            set[id] = true
        end
    end

    relatedCache[spellID] = set
    return set
end

-- Merges the expansions of a whole list into one set, which is the shape both
-- includeSpellIDs and excludeSpellIDs want.
function NAU.ExpandSpellIDs(ids)
    local set = {}
    for i = 1, #ids do
        for id in pairs(NAU.RelatedSpellIDs(ids[i]) or { [ids[i]] = true }) do
            set[id] = true
        end
    end
    return set
end

function NAU.SearchSpells(query, limit)
    query = (query or ""):lower()
    local asID = tonumber(query)

    local out, seen = {}, {}
    local function consider(list)
        for _, entry in ipairs(list) do
            if not seen[entry.spellID] then
                local match
                if asID then
                    match = (entry.spellID == asID)
                elseif query == "" then
                    match = true
                else
                    match = entry.name and entry.name:lower():find(query, 1, true) ~= nil
                end
                if match then
                    seen[entry.spellID] = true
                    out[#out + 1] = entry
                end
            end
        end
    end

    -- Tracked first: those are the ones that will still work once the pull starts.
    consider(NAU.TrackedSpells())
    consider(NAU.SeenSpells())
    consider(NAU.SpellbookSpells())

    -- Collapsed by NAME, because picking between two ids with the same name is a
    -- choice with no consequence: adding either one expands to all of them when the
    -- filter is built, so both would behave identically. Listing them separately
    -- asked the player to decide something that does not matter, and implied getting
    -- it wrong was possible.
    --
    -- Skipped when searching by id, where the exact number IS the question.
    if not asID then
        local byName, collapsed = {}, {}
        for _, entry in ipairs(out) do
            local key = entry.name and entry.name:lower()
            if not key then
                collapsed[#collapsed + 1] = entry
            elseif byName[key] then
                byName[key].idCount = (byName[key].idCount or 1) + 1
            else
                entry.idCount = 1
                byName[key] = entry
                collapsed[#collapsed + 1] = entry
            end
        end
        out = collapsed

        -- Then everything else in the game.
        --
        -- After the local sources and never instead of them: a spell the Cooldown
        -- Manager tracks, or one already on your bars, is a better answer than the
        -- same name pulled out of a scan of every id in the client, and it is the one
        -- that keeps working once a fight starts.
        --
        -- This is what makes a trinket proc findable. Nothing this character has ever
        -- done puts "Shifting Sands" in the spellbook or the tracked set, so before
        -- the index existed the only route to it was knowing its number.
        local already = {}
        for _, entry in ipairs(out) do
            if entry.name then already[entry.name:lower()] = true end
        end
        local room = (limit or 40) - #out
        if room > 0 then
            local extra = NAU.IndexSearch(query, room + 20)
            for _, entry in ipairs(extra) do
                if room <= 0 then break end
                if not already[entry.name:lower()] then
                    already[entry.name:lower()] = true
                    entry.source = "index"
                    out[#out + 1] = entry
                    room = room - 1
                end
            end
        end
    end

    -- A bare id that matched nothing known is still worth offering - it may be a
    -- boss debuff this character has never had on it.
    if asID and #out == 0 then
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(asID)
        local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(asID)
        if name then
            out[#out + 1] = { spellID = asID, name = name,
                              icon = info and info.iconID or nil, source = "id" }
        end
    end

    if limit and #out > limit then
        local trimmed = {}
        for i = 1, limit do trimmed[i] = out[i] end
        return trimmed, #out - limit
    end
    return out, 0
end

-- Whether Blizzard's Cooldown Manager is tracking this spell for the current spec.
-- That matters because a CDM-tracked spell can be followed in combat even when its
-- own aura lookup is secret - see the bridge above.
--
-- Built once into a set and cached, because the options window asks this per row
-- per refresh and the honest answer costs four category queries plus a lookup per
-- cooldown. Doing that on every slider tick was measurably the slowest thing in
-- the addon. Invalidated on the events that can change what the manager tracks.
trackedSpells = nil

BuildTrackedSet = function()
    if not (C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCategorySet
            and C_CooldownViewer.GetCooldownViewerCooldownInfo) then
        return nil
    end
    if not (Enum and Enum.CooldownViewerCategory) then return nil end

    local set = {}
    for _, category in pairs(Enum.CooldownViewerCategory) do
        local ok, ids = pcall(C_CooldownViewer.GetCooldownViewerCategorySet, category, false)
        if ok and type(ids) == "table" then
            for _, cooldownID in ipairs(ids) do
                local okInfo, info = pcall(C_CooldownViewer.GetCooldownViewerCooldownInfo, cooldownID)
                if okInfo and info and info.spellID then
                    set[info.spellID] = true
                    -- A talent can override the spell that is actually cast, and
                    -- the aura then carries the override's id rather than the base.
                    if info.overrideSpellID then set[info.overrideSpellID] = true end
                    if type(info.linkedSpellIDs) == "table" then
                        for _, linked in ipairs(info.linkedSpellIDs) do
                            set[linked] = true
                        end
                    end
                end
            end
        end
    end
    return set
end

function NAU.CooldownManagerTracks(spellID)
    if trackedSpells == nil then
        trackedSpells = BuildTrackedSet() or false
    end
    if trackedSpells == false then return nil end
    return trackedSpells[spellID] and true or false
end

function NAU.InvalidateTrackedSet()
    trackedSpells = nil
    -- The name expansion is built from the tracked and spellbook lists, so it goes
    -- stale for exactly the same reasons - a spec change can rename or replace the
    -- spell an id belongs to.
    if NAU.ClearRelatedCache then NAU.ClearRelatedCache() end
end

--------------------------------------------------------------------------------
-- The Cooldown Manager bridge
--
-- Blizzard's own Cooldown Manager tracks auras for the current spec, and it is not
-- an addon - its code is untainted, so it may read the aura data we may not. What
-- it then leaves lying on its item frames is the useful part:
--
--   frame.cooldownID      plain, it is configuration rather than combat state
--   frame.auraInstanceID  plain, auraInstanceID is NeverSecret
--   frame.auraDataUnit    plain, "player" or "target"
--
-- Resolving cooldownID through GetCooldownViewerCooldownInfo gives a plain spellID.
-- So reading those three fields recovers exactly the spellID-to-aura mapping the
-- secret system withholds, **without calling a single restricted API ourselves**.
--
-- Two hard limits, both worth knowing before relying on it:
--   * it only covers spells the Cooldown Manager tracks for your current spec;
--   * CooldownViewerMixin:OnHide unregisters UNIT_AURA, so a hidden Cooldown
--     Manager stops updating and the bridge goes stale. It has to be switched on
--     and visible, which is why this is a fallback and not the primary path.
--------------------------------------------------------------------------------

local VIEWERS = {
    "EssentialCooldownViewer",
    "UtilityCooldownViewer",
    "BuffIconCooldownViewer",
    "BuffBarCooldownViewer",
}

-- Rebuilt once per update pass rather than per group: several groups can be dirty
-- at once and walking four frame pools for each of them would be waste.
local cdmMap, cdmGeneration, generation = nil, -1, 0

local function CooldownManagerMap()
    if cdmGeneration == generation then return cdmMap end
    cdmGeneration = generation
    cdmMap = nil

    if not (C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo) then
        return nil
    end

    local map
    for _, name in ipairs(VIEWERS) do
        local viewer = _G[name]
        -- A viewer that is hidden has unregistered UNIT_AURA and is no longer being
        -- told about aura changes, so whatever it is still holding is stale. Better
        -- to have no answer than a wrong one.
        if viewer and viewer:IsShown() then
            local frames
            if viewer.GetItemFrames then
                local ok, result = pcall(viewer.GetItemFrames, viewer)
                if ok then frames = result end
            end
            if not frames and viewer.itemFramePool then
                frames = {}
                local ok = pcall(function()
                    for f in viewer.itemFramePool:EnumerateActive() do
                        frames[#frames + 1] = f
                    end
                end)
                if not ok then frames = nil end
            end

            if type(frames) == "table" then
                for _, f in ipairs(frames) do
                    local cooldownID     = f and f.cooldownID
                    local auraInstanceID = f and f.auraInstanceID
                    if cooldownID and auraInstanceID ~= nil then
                        local ok, info = pcall(C_CooldownViewer.GetCooldownViewerCooldownInfo, cooldownID)
                        if ok and info and info.spellID then
                            map = map or {}
                            map[info.spellID] = {
                                id   = auraInstanceID,
                                unit = f.auraDataUnit or "player",
                            }
                        end
                    end
                end
            end
        end
    end

    cdmMap = map
    return map
end

-- Returns an ordered array of instance ids for the group's listed spells, or nil
-- if no path could answer for any of them.
--
-- Each spell is tried twice: the direct lookup first, which is exact but only
-- answers for declassified spells, then the Cooldown Manager bridge. A list can
-- easily be half and half, so the choice is made per spell rather than per group.
-- When auras are not secret, reading spellId straight off an enumeration is both
-- allowed and the most reliable match there is: it compares what is *actually on
-- the unit* rather than asking the client about an id we hope is right.
--
-- It exists because GetUnitAuraBySpellID answers about the id you pass in, so an
-- id that is nearly-but-not-quite correct - a cast id where the aura carries a
-- different one - comes back nil and looks exactly like "the aura is not up".
-- This path cannot make that mistake, and comparing what it finds against the
-- list is what lets the options window say so out loud.
local auraMaps, auraMapGeneration = {}, -1

local function AuraMapBySpellID(g, unit)
    if NAU.AurasAreSecret() then return nil end
    if not HAS.unitAuras then return nil end

    if auraMapGeneration ~= generation then
        auraMapGeneration = generation
        wipe(auraMaps)
    end

    -- The explicit list is the filter, so only kind and ownership narrow the pool.
    -- Applying the group's category tokens as well would let a token silently veto
    -- a spell the player asked for by name.
    local filter = (g.kind or "HARMFUL") .. (g.mineOnly and "|PLAYER" or "")
    local cached = auraMaps[unit .. filter]
    if cached ~= nil then return cached or nil end

    -- api121-ok: reached only from the options window, where it answers "is this
    -- listed spell actually on the unit" so a spell row can be ticked. The display
    -- itself no longer calls this - the engine matches spells now.

    local map
    local ok, auras = pcall(UA.GetUnitAuras, unit, filter, 60)
    if ok and NAU.Walkable(auras) then
        map = { byID = {}, byName = {} }
        for _, aura in ipairs(auras) do
            local spellID = Plain(aura.spellId)
            if spellID and aura.auraInstanceID ~= nil then
                map.byID[spellID] = aura.auraInstanceID
                -- Also indexed by name, because the id somebody has for a spell is
                -- as likely to be the ability as the aura, and the two share a name
                -- far more reliably than they share a number.
                local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
                if name then map.byName[name] = aura.auraInstanceID end
            end
        end
    end

    auraMaps[unit .. filter] = map or false
    return map
end

-- One place that answers "is this listed spell on the unit, whichever id it was
-- given as". Everything that needs to match a listed id against a live aura goes
-- through here so the id-versus-name fallback cannot drift between callers.
function NAU.MatchListedSpell(map, listedID)
    if not map then return nil end
    if map.byID[listedID] then return map.byID[listedID] end

    local resolved = NAU.ResolveAuraID(listedID)
    if resolved ~= listedID and map.byID[resolved] then return map.byID[resolved] end

    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(listedID)
    if name and map.byName[name] then return map.byName[name] end

    return nil
end
NAU.AuraMapBySpellID = AuraMapBySpellID

--------------------------------------------------------------------------------
-- Estimates from your own casts
--
-- The last resort, and the only one that needs nothing from anybody. Cast data for
-- *the player* is never secret - the predicate reads "produce secret values if the
-- unit being queried is not the player or their pet" - so UNIT_SPELLCAST_SUCCEEDED
-- tells us, in plain numbers, that you cast spell X at time T. In combat, in a
-- raid, in a key, with the Cooldown Manager switched off.
--
-- Combined with a duration learned out of combat, that is enough to draw the icon
-- and count it down without reading the aura at all.
--
-- It is an estimate and is labelled as one, because dead reckoning cannot know
-- about a dispel, an early death, or the target being swapped. For "is my dot
-- still up on the thing I am hitting" it is right nearly all of the time, and a
-- nearly-always-right icon beats the empty space that is the honest alternative.
--------------------------------------------------------------------------------

local estimates = {}        -- [castSpellID] = { start, duration, target }

-- Forward-declared: Touch schedules the coalesced redraw and lives with the event
-- code at the bottom of the file, but a cast and the estimate ticker both need to
-- ask for one from up here. Without this they would close over a nil global.
local Touch

--------------------------------------------------------------------------------
-- The 12.1 engine
--
-- Everything that used to live here - the cast watching, the duration estimates,
-- the aura maps, the instance-id gathering - existed for one reason: an addon could
-- not read auras in combat. 12.1 solves that properly by never letting the data
-- into Lua at all. Blizzard populates the buttons; we supply the widgets and say
-- which auras are allowed in.
--
-- Two rules govern every line below, and both were learned the hard way:
--
--  1. Never ask an engine button about its state. IsShown() on a bound button
--     returns a SECRET boolean, and a secret boolean cannot even be truth-tested -
--     `if b:IsShown()` is a hard error, not a false. We track what we put there.
--  2. An empty include set is MATCH-ALL, not match-nothing. A group switched off by
--     emptying its filter silently catches every aura on the unit instead. Parking
--     it on an impossible spell id is the only way to say "nothing".
--------------------------------------------------------------------------------

-- Rule 2, in one place. Any slot that should currently show nothing points here.
local DORMANT = { includeSpellIDs = { [599999] = true } }

-- Slots are back, and with them the ordering that is the point of "Only these": one
-- slot per list position, each placed by us, so the row reads in the order you typed
-- rather than in whatever order the engine sorts.
--
-- They were switched off after a slot carrying includeSpellIDs never matched anything
-- across four attempts. That conclusion was wrong. "Always show these" was later built
-- on slots and worked immediately, and the difference between the two was one thing:
-- the broken path passed sortMethod and sortDirection. A slot holds a single aura, so
-- sorting is meaningless, and supplying it stops the slot matching - silently, since
-- the options validate.
local SLOTS_WORK = true

-- Forward-declared: FilterString needs it, and it is defined further down beside the
-- other spell-list helpers. Without this the name would resolve to a global, read as
-- nil, and fail at the call rather than at load - which is the exact trap the
-- fwdref check exists to catch, and did.
local ListedSpells

local SORT_METHODS = {
    default    = "Default",
    expiration = "Expiration",
    expiryonly = "ExpirationOnly",
    name       = "Name",
    unsorted   = "Default",
}

local function SortMethod(g)
    local name = SORT_METHODS[g.sort or "default"] or "Default"
    local e = AuraContainerSortMethod
    return (e and (e[name] or e.Default)) or nil
end

-- Read from Blizzard's own source rather than guessed at:
--     AuraContainerSortDirection = { Normal = 0, Reverse = 1 }
-- SetAuraGroupSortMethod takes the direction as a third argument and THROWS without
-- it - "sortDirection must be a valid AuraContainerSortDirection" - which fired on
-- every update and left the group populated but never laid out.
--
-- The literals are the documented fallback because an enum table missing at load is
-- not worth failing over, and these two values are fixed in the shipped source.
local function SortDirection(g)
    local e = AuraContainerSortDirection
    local normal  = (e and e.Normal)  or 0
    local reverse = (e and e.Reverse) or 1
    return g.sortReverse and reverse or normal
end

-- The engine's filter grammar is NARROWER than the one the old instance-id reads
-- accepted, and that is a trap worth spelling out. A group's category tokens were
-- written against the old grammar: CROWD_CONTROL, BIG_DEFENSIVE, EXTERNAL_DEFENSIVE
-- and friends. Handing an unrecognised token to the engine does not raise anything -
-- the slot simply never matches, and the group sits there empty looking like an
-- addon that does not work.
--
-- So every token is graded by the client and the rejects are dropped rather than
-- guessed at. NAU.rejectedTokens is what /na diag reports, so "that category does
-- nothing on 12.1" is answerable instead of mysterious.
NAU.rejectedTokens = {}
NAU.bindReport = {}
NAU.groupReport = {}

-- Geometry of our own frames, for the case where the engine says it drew something
-- and the screen says otherwise. The container and the group frame are ours, so their
-- size and position are plain and safe to print. A button belongs to the engine, so
-- everything about it is asked for inside a pcall and rendered secret-safe - and its
-- shown state is never asked for at all, because that is a secret boolean and testing
-- one is a hard error.

-- What each slot is actually filtering on, which is the thing that decides whether
-- "Only these" shows anything. Reported rather than reasoned about, because a slot
-- that matches nothing and a slot that was never pointed at a spell look identical
-- on screen - both are empty.
function Display:LastAnyUp(id)
    local f = frames[id]
    return f and f.lastAnyUp or "not evaluated"
end

function NAU.SlotReport(id)
    local f = frames[id]
    if not (f and f.slots) then return nil end
    local out = {}
    for i = 1, #f.slots do
        local spellID = f.slotSpell and f.slotSpell[i]
        if spellID then
            local n = 0
            for _ in pairs(NAU.ExpandSpellIDs({ spellID })) do n = n + 1 end
            local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
            -- Whether the button was ever given its regions, and whether we placed
            -- it. A slot can be correctly pointed at a spell and still draw nothing
            -- if either of those was skipped - both are refused during combat, so a
            -- slot first needed mid-fight ends up configured and invisible.
            local built  = f.slots[i] and f.slots[i]._nugsBuilt
            local placed = f.slotPlaced and f.slotPlaced[i]
            out[#out + 1] = string.format("slot %d -> %s (%d) matching %d id(s)  %s %s",
                i, name or "?", spellID, n,
                built and "|cff80ff80built|r" or "|cffff8080NOT BUILT|r",
                placed and "|cff80ff80placed|r" or "|cffff8080NOT PLACED|r")
        else
            out[#out + 1] = string.format("slot %d -> |cff888888parked|r", i)
        end
    end
    return out
end

function NAU.GeometryReport(id)
    local f = frames[id]
    if not f then return { "no frame" } end
    local out = {}

    local fw, fh = f:GetWidth() or 0, f:GetHeight() or 0
    local p, _, _, px, py = f:GetPoint(1)
    out[#out + 1] = string.format("group frame %dx%d at %s %d,%d shown=%s alpha=%.2f",
        fw, fh, tostring(p), px or 0, py or 0, tostring(f:IsShown()), f:GetAlpha())

    local c = f.container
    if not c then
        out[#out + 1] = "container: NONE"
        return out
    end

    -- Every field asked for separately and inside a pcall. The previous version built
    -- this line in one string.format, so a single unreadable value threw and took the
    -- whole line with it - the container line simply never appeared, which read as
    -- "there is no container" when there is one. An AuraContainer can carry secret
    -- aspects (Shown among them), so any of these may legitimately refuse to answer.
    local function ask(label, fn, ...)
        local ok, v = pcall(fn, ...)
        if not ok then return label .. "=unreadable" end
        if issecretvalue and issecretvalue(v) then return label .. "=secret" end
        return label .. "=" .. tostring(v)
    end
    out[#out + 1] = "container  " .. table.concat({
        ask("w", c.GetWidth, c), ask("h", c.GetHeight, c),
        ask("shown", c.IsShown, c), ask("alpha", c.GetAlpha, c),
        ask("strata", c.GetFrameStrata, c),
    }, " ")

    -- The first engine button, if the engine has handed one over. Anchoring is the
    -- suspect when frames exist and nothing appears, so its point matters most.
    local b = f.firstButton
    if not b then
        out[#out + 1] = "engine buttons: none handed over yet"
    else
        -- The engine's buttons are deliberately NOT questioned. GetSize and GetPoint
        -- on one raise "Attempt to access forbidden object from code tainted by an
        -- AddOn" - the button is a restricted object and asking is itself the
        -- violation. The previous version wrapped both in pcall and reported
        -- "unreadable", which was true, useless, and raised a taint error to say so.
        out[#out + 1] = "engine buttons: " .. tostring(f.initCount or 0)
                        .. " pooled - restricted objects, not measurable"
    end
    -- Returned as a LIST, and printed one line per call by the caller. WoW's print
    -- does not reliably render an embedded newline, so a multi-line string arrives as
    -- one truncated line or not at all - which is why this report appeared to be
    -- missing entirely across three separate diagnostics.
    return out
end

local function Valid(s)
    if not (AuraUtil and AuraUtil.IsValidFilterString) then return true end
    local ok, valid = pcall(AuraUtil.IsValidFilterString, s)
    return ok and valid and true or false
end

-- `kind` names which of the group's kinds this string is for. A group watching
-- both buffs and debuffs is built twice, once per kind, because HELPFUL|HARMFUL in
-- one string is a contradiction the client rejects outright - it does not ignore the
-- second token, it discards the whole filter.
local function FilterString(g, kind)
    kind = kind or g.kind or "HARMFUL"
    -- "Only these" means only these. When a spell list is driving the group, the
    -- category tokens are dropped and just the kind and ownership remain.
    --
    -- They combine as AND otherwise, and that is a silent trap: naming Expurgation
    -- and also ticking Crowd control asks for auras that are both, which is nothing
    -- at all. A category could veto a spell the player asked for BY NAME and there
    -- would be no way to see why.
    --
    -- This restores a decision the addon had already made before the rewrite, in the
    -- old spell-list path: "the explicit list is the filter, so only kind and
    -- ownership narrow the pool".
    -- "missing" narrows the same way "only" does, and for the same reason: the
    -- sensors behind it are per-spell, so a category could veto a spell the player
    -- named and that dot would then never register as present - the icon would sit
    -- there claiming it was missing while it ticked away on the target.
    if (g.spellMode == "only" or g.spellMode == "missing") and ListedSpells(g) then
        local parts = { (g.kind == "HARMFUL") and "HARMFUL" or "HELPFUL" }
        if g.mineOnly then parts[#parts + 1] = "PLAYER" end
        local s = table.concat(parts, "|")
        g._filter = s
        return s
    end

    -- NAU.BuildFilter is the single definition of what a group means; this only
    -- strains out the parts 12.1's engine will not accept.
    --
    -- Each candidate is tested by appending it to the string ACTUALLY being built,
    -- which matters more than it looks. A first version graded every token against a
    -- fixed "HELPFUL|" prefix, so a HARMFUL group was asked whether "HELPFUL|HARMFUL"
    -- was valid - it is not, being a contradiction - and HARMFUL was dropped as
    -- unsupported. The group was left filtering on PLAYER alone and showed no
    -- debuffs at all. Tokens are not independent of each other, so they cannot be
    -- graded in isolation.
    local full = NAU.BuildFilter(g, kind)
    -- Recorded so /na diag can show what the engine was ACTUALLY given. Printing only
    -- the intended filter is what let a group quietly run on "PLAYER" while the
    -- diagnostic cheerfully reported "HARMFUL|PLAYER".
    g._filter = full
    if Valid(full) then return full end

    -- The kind is not optional and is never strained out: it is the difference
    -- between buffs and debuffs, not a refinement of either.
    local base = (g.kind == "HARMFUL") and "HARMFUL" or "HELPFUL"
    local out  = base

    for token in full:gmatch("[^|]+") do
        if token ~= base then
            local try = out .. "|" .. token
            if Valid(try) then
                out = try
            else
                NAU.rejectedTokens[token] = true
            end
        end
    end
    g._filter = out
    return out
end

-- The ordered spell list, as plain numbers. This is the one place the addon still
-- names spells - and it may, because a spell id the player typed into the options
-- window is not secret. It never asks whether that aura is present; it hands the
-- list to the engine and lets the engine decide.
-- The listed spell ids, in the player's order. The mode keys are "off", "only" and
-- "exclude" - NOT "list", which is what this tested for and which no group has ever
-- been set to. Every group therefore fell through to the category path and the spell
-- list was never consulted at all.
function ListedSpells(g)
    local order, spells = g.spellOrder, g.spells
    if not (order and spells and #order > 0) then return nil end

    local out = {}
    for i = 1, #order do
        local id = tonumber(order[i])
        if id and spells[id] ~= false then out[#out + 1] = id end
    end
    return (#out > 0) and out or nil
end

-- "Only these" is the mode that gets a slot per spell, because position is what
-- carries the order.
local function OrderedSpells(g)
    if g.spellMode ~= "only" then return nil end
    return ListedSpells(g)
end

--------------------------------------------------------------------------------
-- Containers
--
-- One per group, parented to that group's frame. Buzzard shares a single container
-- per unit - the filter is a per-slot argument, so it can - but a container per
-- group buys something worth more than the saving: hiding the group frame hides its
-- buttons. Engine buttons cannot be hidden by us directly, and we are not allowed
-- to ask whether they are hidden, so owning the parent is how a group turns off.
--------------------------------------------------------------------------------

-- Everything about a button that is decided BEFORE binding. Once bound, none of it
-- can be changed, so a change here means the buttons have to be built again.
-- Everything decided before binding means EVERYTHING, not just the look.
--
-- This used to list the look settings only, which was a slow-burning bug: a filter
-- is a creation-time argument to AddAuraSlot and AddAuraGroup exactly as the look
-- is, so changing "only auras I applied", the type, a category or the spell list
-- left the old container in place with the old filter still bound. The setting was
-- stored, the window redrew, and the group carried on matching whatever it had
-- matched before - or nothing - until the next full reload rebuilt it from disk.
-- That reads as "the addon randomly stops showing debuffs after I change options".
--
-- The filter is signed by the STRING actually sent to the engine rather than by the
-- fields it is derived from, so anything that changes what the engine is asked for
-- is covered, including changes made in Core to how the filter is composed.
local function LookSignature(g)
    local function rgba(t) return t and table.concat(t, ",") or "" end
    local function idList(list)
        if not list then return "" end
        return table.concat(list, ",")
    end

    return table.concat({
        -- Look
        g.size or 0, g.zoomIcon and 1 or 0,
        g.showSwipe and 1 or 0, g.reverseSwipe and 1 or 0,
        g.showTimer and 1 or 0, g.showStacks and 1 or 0,
        g.showBorder and 1 or 0, g.borderSize or 0, rgba(g.borderColor),
        g.font or "", g.fontSize or 0, g.fontOutline or "",
        rgba(g.stackColor), rgba(g.timerColor),
        -- Where the text sits is decided when a button is created and handed to the
        -- engine, so moving it needs new buttons rather than restyled ones.
        g.timerAnchor or "", g.timerX or 0, g.timerY or 0, g.timerOutside and 1 or 0,
        g.stackAnchor or "", g.stackX or 0, g.stackY or 0, g.stackOutside and 1 or 0,

        -- The name's own look, and its words. The words are here because whether the
        -- engine's SetSpellName binding is made AT ALL depends on them, and a binding
        -- is a creation-time decision - so typing custom text has to build new buttons
        -- rather than restyle the ones already bound to the spell's own name.
        g.nameText or "", g.nameFont or "", g.nameSize or 0, g.nameOutline or "",
        rgba(g.nameColor),

        -- Drop shadows, per element. Set when the font is set, which for an engine
        -- button is once, before its regions are handed over.
        g.timerShadow and 1 or 0, rgba(g.timerShadowColor),
        g.timerShadowX or 0, g.timerShadowY or 0,
        g.stackShadow and 1 or 0, rgba(g.stackShadowColor),
        g.stackShadowX or 0, g.stackShadowY or 0,
        g.nameShadow and 1 or 0, rgba(g.nameShadowColor),
        g.nameShadowX or 0, g.nameShadowY or 0,

        -- What the engine is asked to match. FilterString covers the unit type,
        -- mine-only and every category token in one value - per kind, because a group
        -- watching both builds two of them and gaining or losing one has to rebuild.
        FilterString(g, "HARMFUL") or "",
        FilterString(g, "HELPFUL") or "",
        table.concat(NAU.ActiveKinds(g), ","),

        -- How the aura is drawn. Every one of these decides which regions are created
        -- and which bindings are handed over, and the engine takes both at creation -
        -- so changing any of them means new buttons, not restyled ones. Leaving these
        -- out is exactly the bug the filters had: the setting changed, nothing
        -- rebuilt, and the display went on doing what it was built to do.
        NAU.DisplayMode(g),
        g.barWidth or 0, g.barHeight or 0, rgba(g.barColor),

        g.unit or "",
        g.spellMode or "",
        idList(ListedSpells(g)),

        -- How many buttons there are and how they are laid out, both of which are
        -- creation-time arguments too.
        g.maxCount or 0, g.perRow or 0, g.spacing or 0, g.growth or "",
        g.sortMethod or "", g.sortDirection or "",
        g.missingCover or "", g.missingDesat and 1 or 0,
        g.missingBorder and 1 or 0, rgba(g.missingTint),
        g.desatOthers and 1 or 0,
    }, "|")
end

-- Throw a container away so the next Ensure builds a fresh one.
--
-- Hidden and dropped rather than destroyed, because frames cannot be destroyed in
-- this API. That leaks one container per settings change, which is acceptable for
-- something that happens when a person edits a setting and never during play.
local function DropContainer(f)
    if not f or not f.container then return end
    if NAU.Trace then pcall(NAU.Trace, "  dropped container " .. tostring(f.groupID)) end
    f.container:Hide()
    -- slotPlaced goes with them: the new slots are new frames and have never been
    -- positioned, so carrying the old table over would leave every one of them
    -- unanchored and invisible.
    f.container, f.slots, f.slotKeys, f.slotSpell = nil, nil, nil, nil
    f.slotPlaced = nil
    f.groupBuilt, f.initCount, f.firstButton = nil, 0, nil
end

-- Drop every container whose settings have moved since it was built.
--
-- Called from the settings path only - never from the aura path. The comparison
-- costs a filter string per group, which means asking the client to grade tokens,
-- and this used to sit inside EnsureContainer where UpdateGroup reaches it on every
-- aura event. Signing the filter there would have put that work into combat.
--
-- Editing settings is rare and human-paced, so it can afford to be thorough; drawing
-- auras is neither.
local function ResignContainers()
    if not NAU.db then return end
    for id, f in pairs(frames) do
        local g = NAU.db.groups[id]
        if g then
            local sig = LookSignature(g)
            if f.lookSig and f.lookSig ~= sig then DropContainer(f) end
            f.lookSig = sig
        end
    end
end

local function EnsureContainer(id)
    local f = frames[id]
    local g = NAU.db and NAU.db.groups[id]
    if not (f and g) then return nil end

    if f.container then return f.container end

    -- Stamped at creation, so the next settings change has something to compare
    -- against. The engine takes ownership of a region the moment it is bound - an
    -- existing button cannot be restyled and its filter cannot be changed - so the
    -- only way to apply new settings is a fresh container with fresh buttons.
    f.lookSig = LookSignature(g)

    local ok, c = pcall(CreateFrame, "AuraContainer", nil, f, "CustomAuraContainerTemplate")
    if not (ok and c) then
        f.engineFailed = true
        return nil
    end

    -- ONE anchor point, never SetAllPoints. The engine sizes the container itself
    -- when its flow layout finishes:
    --     function CustomAuraContainerFlowLayoutMixin:OnLayoutComplete(container, w, h)
    --         container:SetSize(secretwrap(w, h))
    -- and SetSize does nothing to a frame whose four corners are already anchored.
    -- Pinning all four sides to the group frame was therefore a fight with the layout
    -- manager over who owns the container's dimensions - which the addon cannot win,
    -- and which leaves the elements laid out against a container that never took the
    -- size the layout computed for it.
    --
    -- The corner is chosen to match the group's growth direction so it still expands
    -- the way the settings say, while the extent stays Blizzard's to decide.
    local corner = (GROWTH[g.growth] or GROWTH.RIGHT).anchor
    c:ClearAllPoints()
    c:SetPoint(corner, f, corner, 0, 0)

    -- Recorded, not discarded. SetUnit is what points the container at a unit, and it
    -- is not defined anywhere in the shipped CustomAuraContainer Lua - so whether it
    -- exists at all, and under this name, was an assumption. A container watching
    -- nothing produces exactly what is being seen: frames created, bindings fine,
    -- nothing ever shown, because the button shows itself only when an aura is
    -- assigned to it (SetShown(auraData ~= nil)).
    if not c.SetUnit then
        NAU.groupReport.SetUnit = "MISSING - container has no SetUnit method"
    else
        local okU, errU = pcall(c.SetUnit, c, g.unit or "player")
        NAU.groupReport.SetUnit = okU and ("ok (" .. tostring(g.unit or "player") .. ")")
                                       or ("FAILED: " .. tostring(errU))
    end
    f.container = c
    f.slots = {}
    f.slotKeys = {}
    return c
end

-- Regions are ours until they are bound, and the engine's afterwards.
--
-- That order is not a style preference, it is the whole contract. Handing a region to
-- a binding runs it through InitializeInboundScriptObject and adds secret aspects:
--
--     cooldown:AddSecretAspect(Enum.SecretAspect.Shown)
--     fontString:AddSecretAspect(Enum.SecretAspect.Text)
--     fontString:AddSecretAspect(Enum.SecretAspect.Alpha)
--     fontString:AddSecretAspect(Enum.SecretAspect.VertexColor)
--
-- After that, touching one of those aspects - or in the icon's case touching the
-- texture at all - raises "Attempt to access forbidden object from code tainted by an
-- AddOn". Styling used to run on every update, after binding, so it threw once per
-- button per pass.
--
-- So: create, style completely, and only then bind. Nothing styles an engine button
-- afterwards. A settings change is handled by rebuilding the container, because these
-- bindings cannot be taken back.
local function BuildRegions(b, g)
    if b._nugsBuilt then return end

    -- NOT gated on combat, deliberately.
    --
    -- Creating a texture on an engine button can be refused - "Attempt to access
    -- forbidden object" on CreateTexture - which is what a slot built mid-fight ran
    -- into. The obvious fix was to refuse to build during combat at all, and that was
    -- wrong: the engine calls initializeFrame when it needs a frame, and for a
    -- category group that is precisely when an aura appears, which is mid-fight. It
    -- would have left every category group permanently blank.
    --
    -- So the attempt is made whenever asked, and simply does not stick if it fails.
    -- The marker is set at the END - it used to be set first, which meant a throw
    -- partway through flagged a button as built with nothing on it, and every later
    -- pass skipped it. A half-built thing must not claim to be finished.
    local ok = pcall(function()
    -- How this aura is drawn. Every region below is created either way - they are
    -- cheap, and a region that exists but is never bound simply never draws - but
    -- WHERE they sit, and which of them the engine is handed, depends on the mode.
    local mode      = NAU.DisplayMode(g)
    local wantsBar  = mode == "bar"
    local wantsText = mode == "text"
    local wantsIcon = mode == "icon"
    local iconSize  = (g and g.size) or 36

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()

    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints()
    b.cd:SetDrawEdge(false)
    b.cd:SetDrawBling(false)
    b.cd:SetHideCountdownNumbers(true)

    b.border = b:CreateTexture(nil, "BACKGROUND")

    -- The bar. A real StatusBar, because SetDurationBar is the only way a secret
    -- duration can drive one - the widget does the arithmetic the addon is not
    -- allowed to do, exactly as the Cooldown does for the swipe.
    b.bar = CreateFrame("StatusBar", nil, b)
    b.bar:SetAllPoints()
    b.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    b.barBG = b.bar:CreateTexture(nil, "BACKGROUND")
    b.barBG:SetAllPoints()
    b.barBG:SetColorTexture(0, 0, 0, 0.55)
    b.bar:SetShown(wantsBar)

    -- Room on the right for the countdown, and none when there is no countdown. A
    -- fixed 40px gap meant a text-only aura with the timer switched off was squeezed
    -- into a box 40 pixels narrower than the one it had asked for.
    local nameInset = ((not g or (g.showTimer and NAU.WantsNumbers(g))) and -40) or -2

    -- The spell's name. Bound, never set: the name of an aura is secret on 12.1 and
    -- SetSpellName is the engine handing it to a font string we own without it ever
    -- passing through Lua.
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    if wantsBar then
        b.name:SetPoint("LEFT", b.bar, "LEFT", 4, 0)
        b.name:SetPoint("RIGHT", b.bar, "RIGHT", nameInset, 0)
    else
        -- One anchor: see the note in StyleButton.
        b.name:SetPoint("LEFT", 2, 0)
    end
    b.name:SetShown(wantsText or wantsBar)

    b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if not (g and NAU.PlaceText(b.count, b, g.stackAnchor, g.stackX, g.stackY, g.stackOutside)) then
        b.count:SetPoint("BOTTOMRIGHT", 2, -1)
    end

    b.timer = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    -- A chosen anchor wins. Otherwise: under the icon in icon mode, which is where it
    -- has always been, and inside the element right-aligned in the two modes that are
    -- wider than they are tall - hanging it under a bar puts it in the next row.
    if not (g and NAU.PlaceText(b.timer, b, g.timerAnchor, g.timerX, g.timerY, g.timerOutside)) then
        if wantsBar or wantsText then
            b.timer:SetPoint("RIGHT", b, "RIGHT", -4, 0)
            b.timer:SetJustifyH("RIGHT")
        else
            b.timer:SetPoint("TOP", b, "BOTTOM", 0, -1)
        end
    end

    -- The bindings themselves. Every one of these replaces a read that 12.1 refuses.
    --
    -- Each result is recorded. A failed bind does not error and does not draw: the
    -- button exists, is sized, is positioned, and is completely transparent - which
    -- on screen is indistinguishable from "no auras matched the filter". Those two
    -- have completely different causes and the addon could not tell them apart, so
    -- the outcome is now reported by /na diag instead of guessed at.
    -- STYLE FIRST, while these are still ours. Everything below this point is the
    -- last chance to touch them.
    if g then
        b.icon:SetTexCoord(g.zoomIcon and 0.07 or 0, g.zoomIcon and 0.93 or 1,
                           g.zoomIcon and 0.07 or 0, g.zoomIcon and 0.93 or 1)

        -- Which way the swipe runs, set BEFORE SetDurationCooldown hands this widget
        -- over. The engine takes the Cooldown and Shown aspects on binding, so this
        -- is the last moment it can be changed - which is why toggling the setting
        -- rebuilds the container rather than adjusting the existing buttons.
        b.cd:SetReverse(g.reverseSwipe and true or false)

        -- Only where there is an icon to frame. A group switched from Icon to Text
        -- keeps showBorder set - the checkbox is not on screen in text mode - and
        -- without this it would go on drawing a box around the words.
        if g.showBorder and wantsIcon and not wantsBar then
            local s = g.borderSize or 1
            b.border:ClearAllPoints()
            b.border:SetPoint("TOPLEFT", -s, s)
            b.border:SetPoint("BOTTOMRIGHT", s, -s)
            local col = g.borderColor
            b.border:SetColorTexture(col[1], col[2], col[3], col[4] or 1)
            b.border:Show()
        else
            b.border:Hide()
        end

        NAU.ApplyFontFor(b.count, g, "stack")
        NAU.ApplyFontFor(b.timer, g, "timer")
        NAU.ApplyFontFor(b.name,  g, "name")
        b.count:SetTextColor(unpack(g.stackColor))
        b.timer:SetTextColor(unpack(g.timerColor))
        -- Its own colour. This was g.timerColor, which meant recolouring the countdown
        -- silently recoloured the spell name with it.
        b.name:SetTextColor(unpack(g.nameColor or g.timerColor))

        if g.barColor then
            b.bar:SetStatusBarColor(g.barColor[1], g.barColor[2], g.barColor[3],
                                    g.barColor[4] or 1)
        end
    end

    -- The bindings themselves. Every one of these replaces a read that 12.1 refuses.
    --
    -- Each result is recorded. A failed bind does not error and does not draw: the
    -- button exists, is sized, is positioned, and is completely transparent - which
    -- on screen is indistinguishable from "no auras matched the filter".
    local function bind(name, fn, region)
        if not fn then NAU.bindReport[name] = "missing"; return end
        local ok, err = pcall(fn, b, region)
        NAU.bindReport[name] = ok and "ok" or ("FAILED: " .. tostring(err))
    end

    -- Only what the group actually wants is bound. Visibility cannot be toggled
    -- afterwards - the engine owns Shown on these once bound - so "off" has to mean
    -- "never handed over" rather than "handed over and hidden".
    if wantsIcon then bind("SetIcon", b.SetIcon, b.icon) else b.icon:Hide() end

    -- The swipe belongs to the icon. On a bar the drain IS the swipe, and running
    -- both would be two answers to the same question drawn on top of each other.
    if (not g) or WantsSwipe(g) then
        bind("SetDurationCooldown", b.SetDurationCooldown, b.cd)
    else
        b.cd:Hide()
    end

    -- SetDurationBar drives the StatusBar the way SetDurationCooldown drives the
    -- swipe. If this client does not have it the bind records "missing" and the bar
    -- stays empty rather than erroring - /na diag is where that shows up.
    if wantsBar then bind("SetDurationBar", b.SetDurationBar, b.bar) end

    -- The name, on the two modes that show one.
    --
    -- Custom text is a plain SetText, and the binding is deliberately NOT made: our
    -- own words are a string we already have, not something secret to be handed over,
    -- and binding as well would let the engine overwrite them with the spell's name.
    --
    -- Without custom text it is a binding and never a SetText - the name of an aura is
    -- secret on 12.1, and SetSpellName is the engine putting it into a font string we
    -- own without it ever passing through Lua.
    if wantsText or wantsBar then
        local custom = g and g.nameText
        if type(custom) == "string" and custom ~= "" then
            SetName(b.name, g, custom)
        else
            bind("SetSpellName", b.SetSpellName, b.name)
        end
    else
        b.name:Hide()
    end

    -- Text on its own carries neither number. See NAU.WantsNumbers - and note that
    -- "off" here has to mean NEVER HANDED OVER rather than handed over and hidden,
    -- because the engine owns Shown on a region once it is bound.
    local numbers = (not g) or NAU.WantsNumbers(g)
    if numbers and (not g or g.showTimer)  then bind("SetDurationText",     b.SetDurationText,     b.timer) else b.timer:Hide() end
    if numbers and (not g or g.showStacks) then bind("SetApplicationCount", b.SetApplicationCount, b.count) else b.count:Hide() end
    end)

    -- Only when the whole thing came through. A failure leaves the button unmarked,
    -- so a later pass - out of combat, or the next time the engine hands it back -
    -- tries again rather than skipping it forever.
    if ok then b._nugsBuilt = true end
end

-- One slot per position in the ordered list. Position implies identity, which is how
-- "my spells, in my order" survives without the addon knowing what is in any button.
local function EnsureSlot(id, index, spellID)
    local f = frames[id]
    local g = NAU.db.groups[id]
    local c = EnsureContainer(id)
    if not c then return nil end

    local b = f.slots[index]
    if not b then
        -- Not during a fight. A slot is no use without its regions, and building
        -- those is refused in combat - so creating one here would produce a button
        -- that can never be finished. Skipped instead, and built by the warm-up or
        -- by the pass that runs when combat ends.
        if InCombatLockdown() then return nil end

        local key = "nau" .. id .. "s" .. index
        -- Created pointing at the real spell, not parked and re-pointed afterwards.
        --
        -- The engine test proves a slot draws when its filters are supplied at
        -- creation. The only thing the real path did differently was start every slot
        -- at DORMANT and then call SetAuraSlotCandidateFilters - so that setter is the
        -- suspect, and its result was being thrown away by a bare pcall, which is how
        -- it stayed invisible.
        local filters = spellID and { includeSpellIDs = NAU.ExpandSpellIDs({ spellID }) }
                                 or DORMANT
        -- NO sortMethod or sortDirection. A slot holds exactly one aura, so sorting
        -- it means nothing - and passing them appears to stop it matching at all.
        -- Validation accepts them, so this failed silently and cost several builds
        -- before "Always show these" turned out to use slots successfully while
        -- differing in precisely this.
        local ok, button = pcall(c.AddAuraSlot, c, key, FilterString(g), {
            candidateFilters = filters,
        })
        if not (ok and button) then
            NAU.groupReport["AddAuraSlot" .. index] = "FAILED: " .. tostring(button)
            return nil
        end
        b = button
        f.slots[index]    = b
        f.slotKeys[index] = key
        BuildRegions(b, g)

        -- The remembered spell is deliberately NOT recorded here, so the next pass
        -- sees a change and re-applies the candidate filters.
        --
        -- A slot created during the first update has nothing to match yet - the
        -- engine has not bound anything to this container - and it does not go back
        -- and reconsider on its own. The symptom was auras never appearing on a fresh
        -- pull and then working perfectly once combat dropped and restarted, because
        -- that round trip forced the pass that should have happened immediately.
        -- Flags the group for one more pass shortly after, so the filters get applied
        -- once the engine has something to bind. Placement is NOT keyed off this -
        -- see slotPlaced in UpdateGroup for why that broke.
        f.newSlot = true
        return b
    end

    -- Re-pointed rather than rebuilt, so changing a spell in the list does not
    -- restart a running swipe on the slots either side of it.
    if f.slotSpell ~= nil and f.slotSpell[index] ~= spellID then
        -- Every id sharing this spell's name, not just the one that was typed in.
        -- The aura may be registered under a different number from the ability, and
        -- the engine matches on the aura's.
        local okF, errF = pcall(c.SetAuraSlotCandidateFilters, c, f.slotKeys[index],
              spellID and { includeSpellIDs = NAU.ExpandSpellIDs({ spellID }) } or DORMANT)
        -- Recorded rather than discarded. If re-pointing a slot does not work, that
        -- has to be visible in /na diag instead of presenting as an empty group.
        NAU.groupReport["SetAuraSlotCandidateFilters"] =
            okF and "ok" or ("FAILED: " .. tostring(errF))
        f.slotSpell[index] = spellID
    end

    -- Retried on every pass, not only when the slot is created.
    --
    -- BuildRegions returns immediately once a button is genuinely built, so this is
    -- free in the normal case. It matters when a build was refused: an existing slot
    -- used to return here untouched, so a button whose regions failed once stayed
    -- empty for the rest of the session with nothing ever looking at it again.
    --
    -- That is what a delve exposed. In one you are in combat almost continuously, so
    -- the first attempt failed and no later pass retried; at a target dummy combat
    -- drops every few seconds and something always got through.
    BuildRegions(b, g)
    return b
end

-- Is any spell on this group's list currently up? This is the ONLY read left in the
-- display path, and it is deliberately the smallest one available.
--
-- It asks about existence, never identity. The returned table is not opened - no
-- icon, no stacks, no duration, no instance id - so nothing secret is ever touched
-- and there is nothing here to compare or use as a key. What comes back is a plain
-- boolean about a spell id we already knew, because the player typed it in.
--
-- api121-ok: 12.1 refuses to ENUMERATE auras in combat; a by-id lookup for one named
-- spell is still served, and returns plain values. Verified on live by watching a
-- Frost Mage's Icicles tracked through this exact call mid-fight.
--
-- Only ordered groups can answer. A category group is defined by a filter rather than
-- by named spells, so there is no list to ask about - which is why hide-when-empty
-- applies to spell lists only rather than silently doing nothing everywhere else.
local function AnyListedSpellUp(g, ids)
    if not (UA.GetUnitAuraBySpellID and ids) then return nil end
    local unit = g.unit or "player"

    -- If the client is withholding aura data, this question cannot be answered at
    -- all, and the honest return is "unknown" rather than "nothing is up".
    --
    -- The distinction matters because a refused read and an absent aura both come
    -- back nil. Returning false for both is the mistake that hid a working group: the
    -- slot was pointed at the right spell, matching the right ids, and the frame was
    -- hidden anyway because this reported "empty" when it meant "not allowed to
    -- look". The comment below the loop already said nil meant unknown - the function
    -- simply had no path that produced one.
    --
    -- It also fails much more readily on another unit than on the player: reading a
    -- named spell off yourself is served in combat, off a target it frequently is
    -- not.
    if NAU.AurasAreSecret and NAU.AurasAreSecret() then return nil end
    -- Asked against every id the spell could be, for the same reason the candidate
    -- filters are: the aura is often registered under a different number from the
    -- ability, and asking about the wrong one returns nil - which here would read as
    -- "nothing is up" and hide a group that has icons in it.
    local answered = false
    for id in pairs(NAU.ExpandSpellIDs(ids)) do
        local ok, aura = pcall(UA.GetUnitAuraBySpellID, unit, id)
        -- A secret table is still safe to truth-test; it is the FIELDS that are
        -- barred, and none are read here.
        if ok then
            answered = true
            if aura then return true end
        end
    end
    -- Only a pass where at least one call actually returned may say "nothing is up".
    -- If every one of them threw, nothing was learned.
    if not answered then return nil end
    return false
end

--------------------------------------------------------------------------------
-- "Only what is missing"
--
-- The inverse of everything else here, and it works without reading a single aura.
--
-- The engine can only draw what EXISTS - there is no binding for an aura that is
-- absent - so the obvious implementation is to ask "is this spell on the unit" and
-- draw when the answer is no. That question is a read, and a read can be refused;
-- on a target during a fight, which is the only time a dot reminder matters, it
-- might always come back empty and light up every icon.
--
-- So nothing asks. Instead:
--
--   1. An engine slot is created per listed spell, filtered to that spell. It is
--      given no regions at all, so it draws nothing - it exists purely so the engine
--      will track that spell's presence for us.
--   2. We draw our own icon for that spell.
--   3. The slot's IsShown() is a SECRET boolean. It cannot be tested, but it can be
--      handed to SetAlphaFromBoolean, which is the display sink for exactly this -
--      and handed over INVERTED: alpha 0 when the aura is present, 1 when it is not.
--
-- Nothing is ever compared, so no restriction applies. The engine decides presence
-- and a widget does the arithmetic, which is the same principle as letting a
-- StatusBar count down a secret duration.
--
-- Measured working before this was built: IsShown on a bound button returns rather
-- than raising a forbidden access, it really is secret, and the sink accepts it.
--------------------------------------------------------------------------------

local function MissingSpells(g)
    if g.spellMode ~= "missing" then return nil end
    return ListedSpells(g)
end

-- Everything this mode puts on screen, taken back down.
--
-- Needed because the icons are plain frames of OURS and the sensors are engine slots,
-- and neither goes away on its own when the mode changes. Switching to another mode
-- left both sitting there until a reload, which reads as the addon ignoring the
-- setting - the same class of bug as a group and its slots both staying live.
local function ParkMissing(id, c)
    local f = frames[id]
    if not f then return end
    for _, icon in pairs(f.missIcons or {}) do icon:Hide() end
    if c and f.missSpell then
        for i in pairs(f.missSpell) do
            pcall(c.SetAuraSlotCandidateFilters, c, "naum" .. id .. "s" .. i, DORMANT)
            f.missSpell[i] = nil
        end
    end
end

-- SetAlphaFromBoolean evaluates ONCE, when called - it is a sink, not a binding. So
-- the alpha only follows the aura if something re-applies it, and the first call
-- happens before the engine has bound anything. Re-applied on UNIT_AURA and shortly
-- after a group is built, which covers both.
-- Every outcome is recorded rather than swallowed. "The icons stay up in combat" has
-- several possible causes that look identical on screen - the read being refused, the
-- sink refusing the value, or this simply never running - and a bare pcall hides
-- which. That mistake has been made enough times in this file already.
NAU.unitStamp = {}
NAU.missReport = { runs = 0, isShownOK = 0, isShownThrew = 0,
                   sinkOK = 0, sinkThrew = 0, lastInCombat = false, lastErr = nil }

-- Nothing to refresh any more: the inversion is done by stacking, and the engine
-- shows and hides its own button. Kept as a no-op counter so /na diag can still say
-- the mode is alive, and so the shape is here if a future build needs it.
-- Nothing to refresh. The inversion is done by stacking and the engine shows and
-- hides its own button, so this only keeps a counter for /na diag.
--
-- It used to drive our icon's alpha from a secret boolean, which made a satisfied
-- spell vanish outright rather than be covered. That is gone, and it is worth
-- recording why so it is not attempted a third time:
--
--   * asking the engine's BUTTON whether it is shown is a forbidden object access
--     in combat - measured, 68 throws to 32
--   * lending the engine a Cooldown of our own and asking THAT is refused the same
--     way - measured, 95 throws to 96. Marking a widget with a secret aspect makes
--     it restricted regardless of who created it
--
-- There is no third source. Our icon cannot be a child of the engine's button
-- either, since that hides it when the aura is ABSENT, which is backwards, and no
-- filter can match "this aura is not here". Occlusion is the only inversion that
-- survives combat, and occlusion has to draw something - hence the covered look
-- being a setting rather than an absence.
local function RefreshMissing(id)
    local f = frames[id]
    if not (f and f.missSlots) then return end
    local R = NAU.missReport
    R.runs = R.runs + 1
    R.lastInCombat = InCombatLockdown() and true or false
end
NAU.RefreshMissing = RefreshMissing

local function EnsureMissing(id, index, spellID)
    local f = frames[id]
    local g = NAU.db.groups[id]
    local c = EnsureContainer(id)
    if not c then return nil end

    f.missSlots = f.missSlots or {}
    f.missIcons = f.missIcons or {}
    f.missSpell = f.missSpell or {}

    if not f.missSlots[index] then
        local key = "naum" .. id .. "s" .. index
        local ok, button = pcall(c.AddAuraSlot, c, key, FilterString(g), {
            candidateFilters = spellID and { includeSpellIDs = NAU.ExpandSpellIDs({ spellID }) }
                                       or DORMANT,
        })
        if not (ok and button) then
            NAU.groupReport["AddAuraSlot(missing)" .. index] = "FAILED: " .. tostring(button)
            return nil
        end
        -- The slot is a real, VISIBLE icon that sits directly on top of our missing
        -- icon and covers it.
        --
        -- The first attempt asked the button whether it was shown and drove our
        -- alpha from the answer. That works out of combat and is forbidden in it -
        -- "Attempt to access forbidden object" - so the icons froze at whatever they
        -- last were, in a fight, which is the only time they matter.
        --
        -- Nothing is asked now. The engine shows its button when the aura is present
        -- and hides it when it is not, entirely on its own; ours is underneath, so
        -- presence covers it and absence reveals it. An opaque backing texture is
        -- what makes that a clean swap rather than two icons bleeding through each
        -- other.
        pcall(button.SetSize, button, g.size or 32, g.size or 32)
        if not button._nugsMissBuilt then
            button._nugsMissBuilt = true

            -- An opaque backing FIRST, so whatever the engine draws on top of it
            -- completely hides the placeholder underneath. Without this the two
            -- icons bleed through each other and the swap reads as a rendering bug.
            local bg = button:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(0, 0, 0, 1)
            button._nugsCover = { bg = bg }

            -- Then the ordinary treatment - icon, swipe, timer, stacks - so a spell
            -- that IS applied is tracked exactly like it would be in any other
            -- group. That is the whole shape of this mode: the listed spells always
            -- hold their positions, showing a placeholder until they land and a live
            -- aura once they have.
            BuildRegions(button, g)
        end
        f.missSlots[index] = button
        f.missSpell[index] = spellID
    else
        -- Re-applied EVERY pass, not only when the listed spell changes.
        --
        -- Swapping targets left the engine's icons up as though the dots were still
        -- there. The container is told SetUnit("target") on the change, but it was
        -- already "target" - the token has not changed, only what it points at - so
        -- nothing re-evaluates and the button carries on showing what it matched on
        -- the previous mob.
        --
        -- Re-setting the candidate filters forces that re-evaluation. This only runs
        -- when something has actually happened - an aura event or a target change -
        -- so it is not a poll.
        pcall(c.SetAuraSlotCandidateFilters, c, "naum" .. id .. "s" .. index,
              spellID and { includeSpellIDs = NAU.ExpandSpellIDs({ spellID }) } or DORMANT)
        f.missSpell[index] = spellID
    end

    -- Our icon. Entirely ours - a plain frame parented to the group frame - so every
    -- ordinary setter works on it and none of the engine's restrictions apply.
    local icon = f.missIcons[index]
    if not icon then
        icon = CreateFrame("Frame", nil, f)
        icon.border = icon:CreateTexture(nil, "BACKGROUND")
        icon.tex = icon:CreateTexture(nil, "ARTWORK")
        icon.tex:SetAllPoints()
        f.missIcons[index] = icon
    end
    -- Ours goes UNDERNEATH the engine's, which is the whole mechanism. The container
    -- holds every engine button, so lifting it once puts all of them above every
    -- missing icon; without this the two draw in creation order and the cover is a
    -- coin toss.
    icon:SetFrameLevel(f:GetFrameLevel() + 1)
    pcall(c.SetFrameLevel, c, f:GetFrameLevel() + 10)

    -- The sensor is parked directly over its icon, so presence hides absence.
    local slot = f.missSlots[index]
    if slot then
        pcall(slot.ClearAllPoints, slot)
        pcall(slot.SetPoint, slot, "TOPLEFT", icon, "TOPLEFT", 0, 0)
        pcall(slot.SetSize, slot, g.size or 32, g.size or 32)
    end

    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellID)
    icon.tex:SetTexture(info and info.iconID or "Interface\\Icons\\INV_Misc_QuestionMark")
    icon.tex:SetTexCoord(g.zoomIcon and 0.07 or 0, g.zoomIcon and 0.93 or 1,
                         g.zoomIcon and 0.07 or 0, g.zoomIcon and 0.93 or 1)
    icon.tex:SetDesaturated(g.missingDesat and true or false)
    local t = g.missingTint or { 1, 0.35, 0.35, 1 }
    icon.tex:SetVertexColor(t[1], t[2], t[3])

    if g.missingBorder then
        local s = g.borderSize or 1
        icon.border:ClearAllPoints()
        icon.border:SetPoint("TOPLEFT", -s, s)
        icon.border:SetPoint("BOTTOMRIGHT", s, -s)
        icon.border:SetColorTexture(t[1], t[2], t[3], t[4] or 1)
        icon.border:Show()
    else
        icon.border:Hide()
    end

    icon:Show()
    return icon
end

-- The unordered pile: one managed group, the engine lays it out and compacts it as
-- auras come and go. Growth and perRow are deliberately not applied here - the
-- engine's group layout exposes elementSpacing and nothing else, and quietly
-- ignoring two settings the options window still offers is worse than not offering
-- them.
local function EnsureGroup(id)
    local f = frames[id]
    local g = NAU.db.groups[id]
    local c = EnsureContainer(id)
    if not c then return nil end

    -- One engine group per kind this aura watches.
    --
    -- "Both" cannot be one group: HELPFUL|HARMFUL in a filter string is a
    -- contradiction and the client discards the whole string rather than ignoring
    -- half of it. So watching buffs and debuffs together is two groups on the same
    -- container, which the engine lays out one after the other.
    --
    -- The names are fixed per kind rather than numbered, so a group that stops
    -- watching buffs can have that one parked by name on the next pass.
    local kinds = NAU.ActiveKinds(g)
    local w, h = NAU.ElementSize(g)

    if not f.groupBuilt then
        -- Everything the group needs is supplied at creation. Blizzard's
        -- CustomAuraContainerGroupDefaultOptions documents exactly these fields -
        -- templateNames, initializeFrame, candidateFilters, sortMethod, sortDirection,
        -- layout, maxFrameCount - so the sort no longer depends on a separate call
        -- that throws when its third argument is missed.
        local built = 0
        for _, kind in ipairs(kinds) do
        local groupName = (kind == "HELPFUL") and "helpful" or "main"
        local ok = pcall(c.AddAuraGroup, c, groupName, FilterString(g, kind), {
            maxFrameCount   = math.max(1, g.maxCount or 8),
            sortMethod      = SortMethod(g),
            sortDirection   = SortDirection(g),
            -- elementWidth/elementHeight are how the LAYOUT is told how big an
            -- element is, and they matter more than they look. The frames the
            -- provider hands over carry access restrictions - GetSize and GetPoint on
            -- one throw outright - so a SetSize from this side is not something the
            -- addon can confirm took effect. Telling the layout the dimensions is the
            -- sanctioned route, and a layout that thinks its elements are zero-sized
            -- produces a zero-sized container full of invisible buttons.
            layout          = {
                elementSpacing = g.spacing or 2,
                elementWidth   = w,
                elementHeight  = h,
            },
            initializeFrame = function(button)
                -- Frames the engine has BUILT - which is not the same as auras
                -- matched. The provider creates them in batches ahead of need
                -- (FrameCreationBatchSize), so this counts pool capacity, not
                -- content. It was reported as "icons" for several builds and is not
                -- evidence that anything matched the filter.
                f.initCount = (f.initCount or 0) + 1
                f.firstButton = f.firstButton or button
                -- Sizing comes first and is not optional: the provider hands over a
                -- frame with no dimensions, and a SetAllPoints texture on a
                -- zero-sized frame draws nothing at all. That failure looks exactly
                -- like "the container never worked", which is where a day went.
                button:SetSize(w, h)
                BuildRegions(button, g)
            end,
        })
        if ok then built = built + 1 end
        end
        -- Built only if at least one kind took. Zero means the container refused
        -- everything and there is nothing to configure below.
        if built == 0 then return nil end
        f.groupBuilt = true
        f.builtKinds = kinds
    end

    -- Recorded rather than swallowed. Every one of these was a bare pcall whose
    -- result went nowhere, which meant a group could be built, populated by the
    -- engine, and never laid out - with nothing anywhere saying so.
    --
    -- Applied to every group this aura built, not just "main". A group watching both
    -- kinds has two, and configuring one of them would leave the other running the
    -- creation-time defaults - a max count and a sort order that silently disagreed
    -- with the settings, on half the icons.
    local function call(name, fn, ...)
        if not fn then NAU.groupReport[name] = "missing"; return end
        for _, kind in ipairs(kinds) do
            local groupName = (kind == "HELPFUL") and "helpful" or "main"
            local ok2, err = pcall(fn, c, groupName, ...)
            NAU.groupReport[name] = ok2 and "ok" or ("FAILED: " .. tostring(err))
        end
    end
    call("SetAuraGroupMaxFrameCount", c.SetAuraGroupMaxFrameCount, math.max(1, g.maxCount or 8))
    call("SetAuraGroupLayout", c.SetAuraGroupLayout, { elementSpacing = g.spacing or 2 })
    call("SetAuraGroupSortMethod", c.SetAuraGroupSortMethod, SortMethod(g), SortDirection(g))

    -- "All but these" hides the listed spells from whatever the filter string lets
    -- through. The engine has excludeSpellIDs for exactly this, so it is one field
    -- rather than the post-filtering the old read-based version had to do.
    local excluded = (g.spellMode == "exclude") and ListedSpells(g) or nil
    if excluded then
        -- Expanded by name, exactly as the include path is. An exclusion that missed
        -- because the listed id was the ability's rather than the aura's would leave
        -- the spell on screen while the settings said it was hidden.
        call("SetAuraGroupCandidateFilters", c.SetAuraGroupCandidateFilters,
             { excludeSpellIDs = NAU.ExpandSpellIDs(excluded) })
        return true
    end

    local ids = OrderedSpells(g)
    if ids then
        call("SetAuraGroupCandidateFilters", c.SetAuraGroupCandidateFilters,
             { includeSpellIDs = NAU.ExpandSpellIDs(ids) })
    else
        -- NO candidate filters at all, which is not the same as empty ones.
        --
        -- This previously passed `{ includeSpellIDs = {} }` on the belief that an
        -- empty include set means match-all. That belief came from a comment in
        -- another addon's source, not from the API, and it is the difference between
        -- a group that draws and one that never matches anything: an empty list of
        -- included spell ids is a list that includes no spell ids.
        --
        -- The engine test in this file passes no candidateFilters and draws, which is
        -- what the real group needs to match.
        call("SetAuraGroupCandidateFilters", c.SetAuraGroupCandidateFilters, nil)
    end
    return true
end

--------------------------------------------------------------------------------

function Display:UpdateGroup(id)
    local g = NAU.db and NAU.db.groups[id]
    local f = frames[id]
    if not (g and f) then return end

    -- While the groups are UNLOCKED, nothing may hide a frame. Everything below can
    -- otherwise hide it - no target, not in combat yet, nothing on the unit - and
    -- these run on every aura event, so an unlocked group would vanish the moment one
    -- fired and leave nothing to drag.
    --
    -- This is what made placing an empty group impossible. The version before the
    -- rewrite carried `or anchorsShown` in its final SetShown and that condition was
    -- lost; a disabled group is still hidden, because switching it off is a
    -- deliberate instruction rather than a passing state.
    local placing = anchorsShown

    -- Preview mode: anything that means "you are working on these right now" -
    -- the options window open, the groups unlocked, or the slash command.
    --
    -- One name for the three, because every rule below wants the same answer from
    -- all of them. They were treated separately and it showed: an aura set to load
    -- only in combat would preview while unlocked and not while the window was open,
    -- for no reason anybody could have worked out from the screen.
    local preview = placing or previewing or testing

    -- Nothing may hide a frame while previewing. Everything below can otherwise hide
    -- it - no target, not in combat yet, nothing on the unit - and these run on every
    -- aura event, so an aura being previewed would vanish the moment one fired and
    -- leave nothing to look at or drag.
    local function HideUnlessPreviewing()
        if not preview then f:Hide() end
    end

    -- The addon's own master switch is absolute; nothing overrides it.
    if not NAU.db.enabled then
        f:Hide()
        return
    end

    -- A disabled aura, or one that does not load right now, is hidden - UNLESS you
    -- have asked to see it while placing.
    --
    -- That override is the whole point of the eye. Turning something off should take
    -- it off the screen, and it does; but positioning something you cannot see is
    -- impossible, so there has to be a way to put it back temporarily without
    -- switching it on. The eye is that way.
    if not (g.enabled and NAU.GroupLoads(g)) then
        if not (preview and not g.previewOff) then
            f:Hide()
            return
        end
    end

    -- A container draws nothing of its own. Its children are separate frames laid
    -- out against it, so all it owns is the grab handle and the label - and it must
    -- not fall through to the aura code below, which would try to build an
    -- AuraContainer for a group that has no unit and no filter.
    if NAU.IsContainer(g) then
        f:SetShown(preview)
        return
    end

    -- The eye in the list. Hides the aura while you work without switching it off, so
    -- a stack you are trying to see behind can be got out of the way and put back
    -- without touching what it does.
    --
    -- Only while previewing. Off duty it means nothing: the aura runs normally, which
    -- is the difference between this and `enabled`.
    if preview and g.previewOff then
        f:Hide()
        return
    end

    -- Previews are drawn whenever the options window is open, or the groups are
    -- unlocked. No button to press: if you are looking at the settings for an aura,
    -- you want to see the aura.
    --
    -- This was once conditional on /na test, for a reason that no longer holds. Back
    -- then previews were painted on plain frames of ours WHILE the engine kept
    -- drawing the real auras in its own container, so both sets appeared at once and
    -- opening the window changed what was on screen. The engine's filters are parked
    -- for the duration now, below, so there is only ever one set of icons - and what
    -- gets drawn is the aura's own spells rather than stock art, so what you see is
    -- the thing you are editing.
    --
    -- `testing` survives as the slash command's force-on, for previewing with the
    -- window shut. The button it used to share has gone: it now does automatically
    -- what people were pressing it for.
    -- Cooldowns are drawn by us, entirely, and never touch the aura engine.
    --
    -- Nothing here is an aura - no unit has anything on it - so there is no container,
    -- no filter and no secrecy to work around. The icons are spell textures, which are
    -- plain data, and the only restricted value in the whole path is the remaining
    -- time, which is handed to a Cooldown widget as an object rather than read.
    --
    -- Placed BEFORE the preview branch so a cooldown group shows the real thing while
    -- the options window is open: unlike an aura, its state is always readable, so
    -- there is nothing to stand in for.
    -- The live half of the load conditions: in combat, in a boss fight, alive,
    -- mounted. Allowed to hide a group, never to unbuild one, because every one of
    -- them can flip mid-fight and rebuilding there is refused.
    --
    -- CHECKED HERE, above the cooldown and item paths, and that position is the whole
    -- point. It used to sit further down, past the two `return`s below - so a cooldown
    -- or item group never reached it and its Right now conditions did nothing at all.
    -- Setting Mounted on a potion and watching it stay on screen was exactly this.
    --
    -- Flying, a vehicle, a pet battle: the same kind of rule, account-wide rather than
    -- per group, and held to the same two promises - it may hide, it never unbuilds,
    -- and anything you are placing or previewing stays up. Hiding the group frame is
    -- what these conditions already do mid-fight, and that frame is ours, not a
    -- protected one; the engine's buttons inside it are hidden with it rather than
    -- touched. Nothing is remembered about what was showing - the next pass simply
    -- works it out again, so it comes back exactly as it would have been.
    if not NAU.GroupVisible(g) or (NAU.HiddenBy and NAU.HiddenBy()) then
        HideUnlessPreviewing()
        if not preview then return end
    end

    if g.watch == "cooldown" then
        Display:UpdateCooldowns(id, g, f, preview)
        return
    end
    if g.watch == "items" then
        Display:UpdateItems(id, g, f, preview)
        return
    end

    if preview then
        f:Show()
        f.showingSamples = true
        g._path = placing and "PREVIEW (unlocked)"
                  or previewing and "PREVIEW (options window open)"
                  or "PREVIEW (/na test)"
        -- The engine is parked while samples are up, so the two cannot be on screen
        -- together. Its filters are restored by the normal path below as soon as
        -- testing stops.
        -- The always-show placeholders too, or samples land on top of them.
        ParkMissing(id, f.container)
        if f.container then
            if f.groupBuilt then
                for _, gname in ipairs({ "main", "helpful" }) do
                pcall(f.container.SetAuraGroupCandidateFilters, f.container, gname, DORMANT)
            end
            end
            -- Slots are cleared to nil as well as parked, because EnsureSlot only
            -- re-points a slot whose spell has CHANGED. Leaving the remembered spell
            -- in place would make it skip the restore and the slot would stay empty
            -- after testing ended.
            for i, key in pairs(f.slotKeys or {}) do
                pcall(f.container.SetAuraSlotCandidateFilters, f.container, key, DORMANT)
                if f.slotSpell then f.slotSpell[i] = nil end
            end
        end
        self:FillWithSamples(id, g, f)
        return
    end
    if f.showingSamples then
        -- Sample art is drawn on plain frames of our own. They have to go before the
        -- engine's buttons are shown again or the two sets overlap. The engine's own
        -- filters need no special restore: EnsureGroup re-applies them on every pass.
        for i = 1, #f.buttons do f.buttons[i]:Hide() end
        f.showingSamples = false
    end

    -- The container and its slots are built BEFORE the "is the unit there" test, and
    -- deliberately so.
    --
    -- Everything below returns early when there is no target, so with nothing
    -- selected at login the slots were never created. The first update that reached
    -- them was the one after you targeted something and opened on it - by which time
    -- you are in combat, where building and configuring a slot does not take. It then
    -- worked perfectly the moment combat dropped and restarted, because that was the
    -- first out-of-combat pass with a target.
    --
    -- Built while idle, they are simply waiting when the pull starts.
    if not InCombatLockdown() and OrderedSpells(g) then
        local pre = EnsureContainer(id)
        if pre then
            local warm = OrderedSpells(g)
            f.slotSpell = f.slotSpell or {}
            for i = 1, math.min(#warm, g.maxCount or #warm) do
                -- Gated here too, not only in the real pass below. Both run in the
                -- same frame, so they agree - but a warm-up that ignored the
                -- threshold would re-point the slot at its spell and the pass below
                -- would immediately park it again, flipping the filter twice per
                -- update for as long as the aura sat under the threshold.
                EnsureSlot(id, i, NAU.GateSpell(g, warm[i]))
            end
        end
    end

    -- UnitName is nil for a unit that is not there, which replaces UnitExists and
    -- its landmine boolean.
    if not UnitName(g.unit) then
        HideUnlessPreviewing()
        if not preview then return end
        -- Nothing to point a container at, but the grab box still has to be here.
        f:Show()
        return
    end

    local c = EnsureContainer(id)
    if not c then
        HideUnlessPreviewing()
        if not preview then return end
        f:Show()
        return
    end
    -- A container does not follow a unit token: when target or focus repoints, the
    -- same container is now watching somebody else and has to be told.
    --
    -- And telling it the SAME token is not enough. "target" is still "target" after
    -- you swap mobs, so re-setting it changes nothing and the engine carries on
    -- displaying what it matched on the last one. The unit is cleared first, which
    -- makes the re-set a real change and forces a re-evaluation.
    if c.SetUnit then
        local okU, errU = pcall(c.SetUnit, c, g.unit)
        NAU.groupReport.SetUnit = okU and ("ok (" .. tostring(g.unit) .. ")")
                                       or ("FAILED: " .. tostring(errU))
        local stamp = NAU.unitStamp and NAU.unitStamp[g.unit] or 0
        if f.lastUnitStamp ~= stamp then
            pcall(c.SetUnit, c, "none")
            pcall(c.SetUnit, c, g.unit)
            f.lastUnitStamp = stamp
        end
    else
        NAU.groupReport.SetUnit = "MISSING - container has no SetUnit method"
    end

    -- "Only what is missing" - our icons, alpha-driven inverse off engine slots.
    local missing = MissingSpells(g)
    if missing then
        g._path = "always-show (" .. #missing .. " listed)"
        local n = math.min(#missing, g.maxCount or #missing)
        for i = 1, n do
            local icon = EnsureMissing(id, i, missing[i])
            if icon then PlaceButton(g, icon, i, f) end
        end
        -- Surplus icons from a shortened list, and the sensors behind them.
        for i = n + 1, #(f.missIcons or {}) do
            if f.missIcons[i] then f.missIcons[i]:Hide() end
            if f.missSpell and f.missSpell[i] then
                pcall(c.SetAuraSlotCandidateFilters, c, "naum" .. id .. "s" .. i, DORMANT)
                f.missSpell[i] = nil
            end
        end
        -- Nothing else may be drawing into this container.
        if f.groupBuilt then
            for _, gname in ipairs({ "main", "helpful" }) do
                pcall(c.SetAuraGroupCandidateFilters, c, gname, DORMANT)
            end
        end
        f.shown = n
        RefreshMissing(id)
        -- The first pass runs before the engine has bound anything, so the alphas are
        -- all "absent" whatever the truth is. One re-apply a moment later settles it;
        -- UNIT_AURA keeps it right from then on.
        if C_Timer and C_Timer.After then
            C_Timer.After(0.1, function() RefreshMissing(id) end)
        end
        f:Show()
        return
    end

    -- Not in that mode, so anything it left behind comes down before another path
    -- draws over the top of it.
    ParkMissing(id, c)

    -- "Only these" is one slot per list position, each placed by us - so the icons
    -- read in the order you typed them, which is the whole reason for the mode. The
    -- engine sorts a group; it does not sort a row of individual slots.
    --
    -- An inactive spell leaves its position empty rather than closing the gap. That
    -- is deliberate: a fixed row can be read by shape, and one that compacts cannot.
    local ids = SLOTS_WORK and OrderedSpells(g)
    if ids then
        g._path = "ordered slots (" .. #ids .. ")"
        f.slotSpell = f.slotSpell or {}
        local n = math.min(#ids, g.maxCount or #ids)
        for i = 1, n do
            local b = EnsureSlot(id, i, NAU.GateSpell(g, ids[i]))
            -- Placed ONCE, tracked by whether THIS slot has been placed - not by
            -- whether this call happened to create it.
            --
            -- Keying off "did I just create it" broke the display completely: the
            -- warm-up pass above creates the slots while idle and discards the
            -- return, so by the time this ran they already existed, nothing was ever
            -- placed, and every icon sat unanchored and invisible. Two changes that
            -- were each correct alone and cancelled each other out.
            --
            -- Placing once is still the rule: moving an engine button is only
            -- permitted while it is being built. Anything that would change a
            -- position is in the look signature, which rebuilds the container and
            -- its slots, and this table goes with them.
            f.slotPlaced = f.slotPlaced or {}
            if b and not f.slotPlaced[i] then
                f.slotPlaced[i] = true
                PlaceButton(g, b, i, f)
            end
        end
        -- The category group is parked while slots are driving this group. Both live
        -- on the same container, and a group that was built during an earlier "Off"
        -- setting keeps matching after the mode changes - so every aura appeared
        -- twice, once from its slot and once from the group, with the group laying
        -- its copy out on top of the positioned one.
        if f.groupBuilt then
            for _, gname in ipairs({ "main", "helpful" }) do
                pcall(c.SetAuraGroupCandidateFilters, c, gname, DORMANT)
            end
        end

        -- Surplus slots from a shortened list are parked, never hidden: we are not
        -- permitted to hide an engine button, but an impossible candidate id empties
        -- it just as well.
        for i = n + 1, #f.slots do
            if f.slotSpell[i] ~= nil then
                pcall(c.SetAuraSlotCandidateFilters, c, f.slotKeys[i], DORMANT)
                f.slotSpell[i] = nil
            end
        end
        f.shown = n

        -- A slot built this pass has not been given a real chance to match: the
        -- engine had nothing bound to this container when it was created. One more
        -- pass a moment later applies its filters properly, which is what dropping
        -- and re-entering combat was doing by accident.
        if f.newSlot then
            f.newSlot = nil
            if C_Timer and C_Timer.After then
                C_Timer.After(0.1, function() Display:UpdateGroup(id) end)
            end
        end

        -- Hide when empty, for spell lists only. The engine owns the buttons and we
        -- may not ask one whether it is shown - that returns a secret boolean and
        -- truth-testing it is a hard error - so emptiness is established the other
        -- way round, by asking the game about the spells we named.
        -- No longer behind a setting: see the note where the default used to live.
        -- AnyListedSpellUp answers nil for anything that is not an ordered spell
        -- list, so this stays limited to the groups it was ever offered for.
        if not anchorsShown then
            local anyUp = AnyListedSpellUp(g, ids)
            -- Never hides during combat, whatever the read said.
            --
            -- The read is the only way to tell "empty" from "not allowed to look",
            -- and in a fight it cannot tell them apart on any unit - a target
            -- especially. It answered "nothing is up" for two dots that were
            -- actually ticking, and hid the whole group; the icons were correct and
            -- the anchor was not there to show them.
            --
            -- So the rule is now the blunt one rather than the clever one: an empty
            -- anchor out of combat is tidy, and an anchor that vanishes mid-pull is
            -- the addon breaking. Only a definite "nothing is up", established while
            -- the client is answering honestly, may hide it.
            local mayHide = (anyUp == false)
                            and not InCombatLockdown()
                            and not (NAU.AurasAreSecret and NAU.AurasAreSecret())
            f.lastAnyUp = (anyUp == nil) and "unknown" or tostring(anyUp)
            f:SetShown(not mayHide)
            return
        end
    else
        -- The label has to say which of the three it actually did, because they are
        -- one code path now and look identical from outside. Reporting "categories"
        -- for a working spell list is how a correct group gets diagnosed as broken.
        local listed = ListedSpells(g)
        if g.spellMode == "exclude" and listed then
            g._path = "engine group, excluding " .. #listed .. " listed spell(s)"
        elseif g.spellMode == "only" and listed then
            g._path = "engine group, only your " .. #listed .. " listed spell(s)"
        elseif g.spellMode == "only" then
            -- "Only these" with an empty list. The filter string is all that is left,
            -- so the group behaves as a category group - said out loud, because
            -- otherwise it looks like the mode is being ignored.
            g._path = "engine group (categories) - spell list is set to 'only' but is empty"
        else
            g._path = "engine group (categories)"
        end
        -- And the mirror image: slots left over from a previous "Only these" keep
        -- matching their spells once the group takes over, so they are parked here.
        -- Their remembered spell is cleared too, or EnsureSlot would decide nothing
        -- had changed and never restore them when the mode is switched back.
        if f.slotKeys then
            for i, key in pairs(f.slotKeys) do
                pcall(c.SetAuraSlotCandidateFilters, c, key, DORMANT)
                if f.slotSpell then f.slotSpell[i] = nil end
            end
        end
        EnsureGroup(id)
        -- Frames the engine actually asked us to build, not the group's capacity.
        f.shown = f.initCount or 0
    end

    f:Show()
end

-- Sample icons for the options window and /na test. Real aura instance ids cannot
-- be invented, so these are drawn with plain values through the ordinary setters -
-- which is allowed, because nothing here came from a restricted API.
local SAMPLE_ICONS = {
    "Interface\\Icons\\Spell_Shadow_ShadowWordPain",
    "Interface\\Icons\\Spell_Shadow_AbominationExplosion",
    "Interface\\Icons\\Spell_Fire_Immolation",
    "Interface\\Icons\\Spell_Nature_CorrosiveBreath",
    "Interface\\Icons\\Spell_Shadow_CurseOfSargeras",
    "Interface\\Icons\\Spell_Frost_FrostShock",
    "Interface\\Icons\\Spell_Holy_Renew",
    "Interface\\Icons\\Spell_Nature_Rejuvenation",
}

-- The icons a preview should draw for this aura.
--
-- Its OWN spells wherever it has them, which is the whole point: an aura built on
-- Divine Purpose should preview as Divine Purpose, not as a stock debuff that tells
-- you nothing about which row on screen you are looking at.
--
-- Generic art is the fallback and only the fallback - a category group has no named
-- spells to draw, because what it matches is decided by the game at the moment an
-- aura lands and cannot be known in advance.
local function PreviewIcons(g)
    local out = {}
    local spells = OrderedSpells(g)
    if spells then
        for _, spellID in ipairs(spells) do
            local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)
            if tex then out[#out + 1] = tex end
        end
    end
    return out
end
NAU.PreviewIcons = PreviewIcons

function Display:FillWithSamples(id, g, f)
    local real = PreviewIcons(g)
    -- As many icons as the aura actually has, capped by its own limit. A three-spell
    -- aura previewing as five icons is a lie about how much room it needs, and room
    -- is exactly what you are judging while you place it.
    local count = #real > 0 and math.min(#real, g.maxCount)
                            or math.max(1, math.min(g.maxCount, 5))
    for i = 1, count do
        local b = f.buttons[i]
        if not b then
            b = CreateButton(f, i)
            f.buttons[i] = b
        end
        StyleButton(g, b)
        PlaceButton(g, b, i, f)

        b.icon:SetTexture(real[i] or SAMPLE_ICONS[((i - 1) % #SAMPLE_ICONS) + 1])

        -- The name, in the preview, set rather than bound. Allowed here and nowhere
        -- else: this id came out of the player's own spell list, not off a live aura,
        -- so it is a plain value and never a secret one.
        if b.name:IsShown() then
            local spells = OrderedSpells(g)
            local sid = spells and spells[i]
            local nm = sid and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(sid)
            SetName(b.name, g, nm or "Aura name")
        end
        if b.bar:IsShown() then
            -- Staggered, so a column of bars reads as a set of different timers
            -- rather than as one block of colour.
            b.bar:SetValue(1 - (i * 0.17) % 1)
        end
        pcall(b.icon.SetDesaturated, b.icon, false)
        b.icon:SetTexCoord(g.zoomIcon and 0.07 or 0, g.zoomIcon and 0.93 or 1,
                           g.zoomIcon and 0.07 or 0, g.zoomIcon and 0.93 or 1)

        if WantsSwipe(g) then
            -- Plain numbers, so the ordinary setter is fine here.
            b.cd:SetCooldown(GetTime() - (i * 2), 30)
            b.cd:Show()
        else
            b.cd:Hide()
        end

        UnbindTimer(b)
        b.timer:SetText(g.showTimer and string.format("%ds", 30 - i * 2) or "")
        b.count:SetText(g.showStacks and (i > 1 and tostring(i) or "") or "")
        b:Show()
    end

    for i = count + 1, #f.buttons do
        UnbindTimer(f.buttons[i])
        f.buttons[i]:Hide()
    end
    f.shown = count
end

-- Draw a cooldown group: one icon per listed spell, lit when ready.
--
-- Entirely our own buttons. There is no AuraContainer involved because there is no
-- aura - "can I press Intercession" is a question about the spellbook, not about
-- anything sitting on a unit - so none of the secrecy machinery applies and the
-- icons are plain spell textures.
--
-- The one restricted value is how long is left, and it is never read: 12.1 hands out
-- a duration OBJECT which goes straight into the Cooldown widget and animates itself.
-- That is why the sweep is exact during an encounter while a printed countdown is not.
function Display:UpdateCooldowns(id, g, f, preview)
    local spells = OrderedSpells(g) or {}
    local shown = 0

    for _, listed in ipairs(spells) do
        -- What the listed spell has BECOME. Judgment is Hammer of Wrath while
        -- Avenging Wrath is up, and that is a different spell id with its own
        -- cooldown - so everything below asks about the live one, and the row shows
        -- the live one's icon and name, exactly as your action bar does.
        --
        -- Resolved every pass, never cached: this is the single most volatile thing
        -- in the file, and a stale answer breaks precisely when it matters.
        local spellID = NAU.LiveSpellID(listed)

        -- Known-ness is asked of the LISTED spell, not the live one. You know
        -- Judgment; Hammer of Wrath is something Judgment temporarily is, and asking
        -- whether you "know" it would hide the row for everyone without the buff up.
        local known = (not g.cdKnownOnly) or NAU.SpellIsKnown(listed)
        -- nil means "not allowed to know", which happens for a spell the client is
        -- withholding. Treated as ready: an icon that is there and might be wrong is
        -- better than one that vanishes mid-fight for no visible reason.
        local ready = NAU.SpellIsReady(spellID)
        if ready == nil then ready = true end

        -- Is the listed spell currently something else? That is the whole of the
        -- "replaced" mode, and it is a straight comparison of two plain spell ids -
        -- no aura, no secrecy, no stack count.
        --
        -- It is the only honest way to track a proc that replaces an ability instead of
        -- applying a buff: Coup de Grace at four Escalating Blades, Hammer of Wrath
        -- under Avenging Wrath. The stacking buff behind such a proc exists, but its
        -- count is withheld in combat on live, so watching the stacks fails in a fight
        -- while watching the override does not.
        local replaced = (spellID ~= listed)

        local wanted = known and (preview
            or g.cdShow == "always"
            or (g.cdShow == "ready"    and ready)
            or (g.cdShow == "cooling"  and not ready)
            or (g.cdShow == "replaced" and replaced))

        if wanted then
            shown = shown + 1
            local b = f.buttons[shown]
            if not b then
                b = CreateButton(f, shown)
                f.buttons[shown] = b
            end
            StyleButton(g, b)
            PlaceButton(g, b, shown, f)

            local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)
            b.icon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
            -- Two different reasons you cannot press it, given two different looks.
            --
            -- Desaturated means "on cooldown". Tinted means "cannot cast it right
            -- now" - no Holy Power, out of range, silenced. Final Verdict with an
            -- empty bar is not on cooldown, and a display that only knew about
            -- cooldowns showed it lit and ready when it was neither.
            pcall(b.icon.SetDesaturated, b.icon, (g.cdDesatUsed and not ready) or false)
            if g.cdDimUnusable then
                NAU.ApplyUsableTint(b.icon, spellID)
            else
                b.icon:SetVertexColor(1, 1, 1, 1)
            end

            -- The sweep. ApplySpellCooldown picks whichever route this client
            -- supports - the duration object, which works in combat, or plain
            -- numbers, which do not - and says whether it managed to set one.
            -- Hidden when it could not, so a stale sweep is never left on screen.
            if WantsSwipe(g) then
                b.cd:SetShown(NAU.ApplySpellCooldown(b.cd, spellID))
            else
                b.cd:Hide()
            end

            if b.name:IsShown() then
                SetName(b.name, g, (C_Spell and C_Spell.GetSpellName
                                and C_Spell.GetSpellName(spellID)) or "")
            end

            -- Charges, handed straight to the font string.
            --
            -- The value is withheld in combat - measured, with /na cdwatch, over a
            -- real pull: readable while idle, secret in the fight. That does NOT mean
            -- it cannot be shown. A secret number may be given to a display sink; it
            -- may only never be measured, compared or formatted. So it is passed
            -- through untouched.
            --
            -- SetText and not SetFormattedText, and no tostring: either of those
            -- would throw on the exact value this exists to draw.
            if g.showStacks then
                local charges = NAU.SpellChargeValue(spellID)
                -- Blanked when the write FAILS, not just when there is no value.
                --
                -- A refused SetText leaves whatever was there before, so a count that
                -- stopped being writable showed its last readable value for the rest
                -- of the fight - a number that looks live and is not, which is the
                -- worst thing a tracker can put on screen.
                local wrote = false
                if charges ~= nil then
                    wrote = pcall(b.count.SetText, b.count, charges)
                    NAU.chargeWrite = wrote and "ok" or "REFUSED"
                end
                if not wrote then b.count:SetText("") end
            else
                b.count:SetText("")
            end

            -- ONE renderer for the countdown, chosen from something that does not
            -- change during a fight.
            --
            -- The first version picked per frame: our own text where the seconds were
            -- readable, the widget's own numbers where they were not. Those two draw
            -- in DIFFERENT PLACES - ours under the icon, the widget's in the middle of
            -- it - so the number hopped between them every time readability flipped,
            -- which in combat is constantly. A display that moves is worse than one
            -- that is occasionally blank.
            --
            -- The choice now comes from the game's own cooldown-numbers setting,
            -- which nobody changes mid-pull:
            --   on  - the widget draws it, in the middle, and works in combat.
            --   off - we draw it, where the anchor settings say, and it is blank in
            --         combat because the seconds are withheld there.
            if g.showTimer then
                if NAU.WidgetCountdownAvailable() then
                    b.timer:SetText("")
                    pcall(b.cd.SetHideCountdownNumbers, b.cd, false)
                else
                    local left = NAU.SpellCooldownLeft(spellID)
                    b.timer:SetText(left and NAU.FormatSeconds(left) or "")
                    pcall(b.cd.SetHideCountdownNumbers, b.cd, true)
                end
            else
                b.timer:SetText("")
                pcall(b.cd.SetHideCountdownNumbers, b.cd, true)
            end

            -- Bar mode, driven from the same numbers. It empties as the cooldown runs
            -- down, and holds full where the numbers are withheld - the swipe is the
            -- honest display during an encounter and the bar cannot be.
            if b.bar:IsShown() then
                local left = NAU.SpellCooldownLeft(spellID)
                b.bar:SetMinMaxValues(0, 1)
                if left then
                    local total = NAU.SpellCooldownTotal(spellID) or left
                    b.bar:SetValue(total > 0 and (left / total) or 1)
                else
                    b.bar:SetValue(ready and 1 or 0)
                end
            end
            b:Show()
        end
    end

    for i = shown + 1, #f.buttons do f.buttons[i]:Hide() end
    f.shown = shown
    f.showingSamples = false
    g._path = "COOLDOWNS (" .. shown .. " shown)"

    -- An empty cooldown group still has its grab box while you are placing.
    f:SetShown(shown > 0 or preview)
end

-- The two list entries that mean "whatever is equipped there" rather than an item id.
local TRINKET_ENTRY = { trinket1 = true, trinket2 = true }

-- Draw an item group: trinkets and consumables.
--
-- Almost the cooldown path with a count on it, and kept separate anyway. The two
-- differ in every read - a different cooldown call, a different icon call, and the
-- one thing a spell never has, a number in your bags - so sharing the loop would mean
-- a branch on every line of it.
function Display:UpdateItems(id, g, f, preview)
    local order = g.itemOrder or {}
    local shown = 0

    for _, entry in ipairs(order) do
        local itemID = NAU.ResolveItem(entry)
        -- An empty trinket slot draws nothing. A blank icon in a row of real ones
        -- reads as a broken aura rather than as an empty slot.
        if itemID then
            local count = NAU.ItemCount(itemID)
            local start, dur = NAU.ItemCooldown(entry, itemID)
            -- Anything at or under the global is the global, exactly as for spells.
            local cooling = (start and dur and start > 0 and dur > 1.5) or false
            local none = (count ~= nil and count <= 0)

            local wanted = preview or not (none and g.itemHideEmpty)
            if wanted then
                shown = shown + 1
                local b = f.buttons[shown]
                if not b then
                    b = CreateButton(f, shown)
                    f.buttons[shown] = b
                end
                StyleButton(g, b)
                PlaceButton(g, b, shown, f)

                b.icon:SetTexture(NAU.ItemIcon(itemID)
                    or "Interface\\Icons\\INV_Misc_QuestionMark")
                -- Greyed while it is on cooldown OR while you have none left, which
                -- are the two reasons you cannot press it.
                pcall(b.icon.SetDesaturated, b.icon,
                      ((g.cdDesatUsed and cooling) or none) and true or false)
                -- An item you cannot use right now - wrong form, in combat, on a
                -- vehicle - reads differently from one on cooldown, same as a spell.
                if g.cdDimUnusable then
                    NAU.ApplyItemUsableTint(b.icon, itemID)
                else
                    b.icon:SetVertexColor(1, 1, 1, 1)
                end

                if WantsSwipe(g) and cooling then
                    pcall(b.cd.SetCooldown, b.cd, start, dur)
                    b.cd:Show()
                else
                    pcall(b.cd.Clear, b.cd)
                    b.cd:Hide()
                end

                -- The count, which is the whole reason this is not just the cooldown
                -- mode. An equipped trinket has no meaningful count, so it gets none.
                if g.itemCount and g.showStacks and count and not TRINKET_ENTRY[entry] then
                    b.count:SetText(tostring(count))
                else
                    b.count:SetText("")
                end

                if g.showTimer and cooling then
                    local left = (start + dur) - GetTime()
                    b.timer:SetText(left > 0 and NAU.FormatSeconds(left) or "")
                else
                    b.timer:SetText("")
                end

                if b.name:IsShown() then
                    SetName(b.name, g, NAU.ItemName(itemID) or "")
                end

                if b.bar:IsShown() then
                    b.bar:SetMinMaxValues(0, 1)
                    b.bar:SetValue(cooling and math.max(0,
                        ((start + dur) - GetTime()) / dur) or 1)
                end
                b:Show()
            end
        end
    end

    for i = shown + 1, #f.buttons do f.buttons[i]:Hide() end
    f.shown = shown
    f.showingSamples = false
    g._path = "ITEMS (" .. shown .. " shown)"
    f:SetShown(shown > 0 or preview)
end

function Display:ShownCount(id)
    local f = frames[id]
    return f and f.shown or 0
end

-- Whether what is on screen for this group is sample art rather than real auras.
-- Reported by /na diag, because five placeholder icons and five real debuffs look
-- identical from the outside and that cost an evening of confusion.
function Display:ShowingSamples(id)
    local f = frames[id]
    return f and f.showingSamples or false
end

function Display:IsPreviewing() return previewing end
function Display:IsTesting()    return testing end

-- The aura map is cached per update pass. A diagnostic asking a question about
-- right now must not be handed an answer from several seconds ago, so it forces a
-- rebuild first.
function Display:RefreshAuraMaps()
    auraMapGeneration = -1
end

--------------------------------------------------------------------------------
-- Group frames
--------------------------------------------------------------------------------

-- Rounds a dragged coordinate onto the grid, if there is one.
--
-- Applied where a DRAG is saved and nowhere else. A number typed into the Layout tab
-- is a request for that exact number, and quietly rounding it would make the control
-- that exists for precision the one that refuses to be precise.
local function Snap(v)
    local grid = NAU.db and NAU.db.snap or 0
    if not grid or grid <= 1 then return math.floor(v + 0.5) end
    return math.floor(v / grid + 0.5) * grid
end

-- Moves a frame onto the grid where it stands, keeping whatever it is anchored to.
--
-- Used on a CONTAINER before its auras are detached, which is the whole trick: they
-- are anchored to it for the duration of the drag, so nudging it moves all of them by
-- the same amount and the arrangement inside is untouched.
local function SnapFrame(f)
    local grid = NAU.db and NAU.db.snap or 0
    if not f or not grid or grid <= 1 then return end
    local point, rel, relPoint, x, y = f:GetPoint(1)
    if not point then return end
    f:ClearAllPoints()
    f:SetPoint(point, rel or UIParent, relPoint or point,
               math.floor(x / grid + 0.5) * grid, math.floor(y / grid + 0.5) * grid)
end

local function SavePosition(id)
    local g = NAU.db.groups[id]
    local f = frames[id]
    if not (g and f) then return end
    -- StopMovingOrSizing is free to re-anchor the frame to whichever corner it
    -- likes, so the relative point has to be saved as well. Reconstructing the
    -- position from `point` alone would move the group on every reload.
    local point, _, relPoint, x, y = f:GetPoint(1)
    if point then
        g.point    = point
        g.relPoint = relPoint or point
        g.x = Snap(x)
        g.y = Snap(y)
        -- Re-anchored to the snapped value rather than left where the cursor let go,
        -- so the frame is where the numbers say it is. Without this the group sits
        -- off-grid until the next reload, which is the sort of thing that reads as
        -- "snapping does not work".
        f:ClearAllPoints()
        f:SetPoint(g.point, UIParent, g.relPoint, g.x, g.y)
    end
end

local function RestorePosition(id)
    local g = NAU.db.groups[id]
    local f = frames[id]
    if not (g and f) then return end

    -- An aura in a container keeps its OWN position, exactly like a loose one.
    --
    -- Containers used to lay their children out in a row, which threw away wherever
    -- you had put them the moment they joined - four auras you had arranged went into
    -- a line in list order. A group is for moving things together, not for deciding
    -- where they go, so nothing here treats a child differently.
    f:ClearAllPoints()
    f:SetPoint(g.point or "CENTER", UIParent, g.relPoint or g.point or "CENTER",
               g.x or 0, g.y or 0)
    f:SetScale(g.scale or 1)
end

-- A frame's rectangle in SCREEN pixels.
--
-- GetRect answers in the frame's own coordinate space, which is its own scale - so
-- two frames with different scales cannot have their positions compared or
-- subtracted without this. Groups carry a per-group scale, so that is not a corner
-- case here, it is the normal one.
local function ScreenRect(fr)
    local l, b, w, h = fr:GetRect()
    if not l then return nil end
    local s = fr:GetEffectiveScale()
    return l * s, b * s, w * s, h * s
end

-- The band between a group's outermost aura and the edge of its grab handle.
--
-- There has to be some. The auras sit on top of the container and take their own
-- clicks - that is what keeps them individually draggable - so if the handle ended
-- exactly at their edges there would be nowhere left to grab the group by.
--
-- Wide enough to aim at without looking. It was 10, which is a target you have to
-- hunt for and miss into the aura underneath; at 18 the ring drawn in it is an
-- obvious thing to grab, which is the whole point of a group being visible at all.
local GROUP_PAD = 18

-- Size and place a container around the auras it holds, WITHOUT moving any of them.
--
-- This used to arrange them in a row, and that was the wrong model: joining a group
-- threw away wherever you had put things. A group moves its auras together and
-- otherwise leaves them exactly where they are.
--
-- Runs after every child has been sized, which is why it is its own pass at the end
-- of Rebuild: the bounding box is computed from the children's real rectangles, and
-- one measured before it was sized contributes nonsense.
local function LayoutContainer(id)
    local g = NAU.db.groups[id]
    local f = frames[id]
    if not (g and f) then return end

    -- Scale 1, always. The container draws nothing, so its own scale would only be a
    -- second coordinate system to convert through - and with it at 1 the container's
    -- units are UIParent's units, which is what the arithmetic below assumes.
    f:SetScale(1)

    -- UNDER its auras. They are siblings on UIParent, not its children, so nothing
    -- decides the stacking for us - and it decides more than looks: a click on an
    -- aura has to reach the aura (drag it alone) and a click on the surrounding
    -- handle has to reach the container (drag the group).
    f:SetFrameLevel(1)

    local minL, minB, maxR, maxT
    for _, childID in ipairs(NAU.ChildrenOf(id)) do
        local cf = frames[childID]
        if cf then
            cf:SetFrameLevel(10)
            local l, b, w, h = ScreenRect(cf)
            if l then
                minL = math.min(minL or l, l)
                minB = math.min(minB or b, b)
                maxR = math.max(maxR or (l + w), l + w)
                maxT = math.max(maxT or (b + h), b + h)
            end
        end
    end

    local us = UIParent:GetEffectiveScale()

    -- An empty group has no auras to be a box around, so it falls back to a position
    -- of its own. Without this it would be zero-sized and impossible to drop anything
    -- onto - which is precisely the state every group is in when you make one.
    if not minL then
        f:SetSize(120, 40)
        f:ClearAllPoints()
        f:SetPoint(g.point or "CENTER", UIParent, g.relPoint or g.point or "CENTER",
                   g.x or 0, g.y or 0)
        return
    end

    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT",
               minL / us - GROUP_PAD, minB / us - GROUP_PAD)
    f:SetSize(math.max(1, (maxR - minL) / us + GROUP_PAD * 2),
              math.max(1, (maxT - minB) / us + GROUP_PAD * 2))
end

-- Dragging a group takes its auras with it, and changes nothing about where they sit
-- relative to each other.
--
-- Done by anchoring each aura to the container for the duration and putting it back
-- afterwards, rather than by adding a delta to saved coordinates on every frame. The
-- client does the moving, which means no arithmetic runs mid-drag and there is no
-- accumulating rounding error to chase.
local function BeginGroupDrag(id)
    local f = frames[id]
    if not f then return end
    local fl, fb = ScreenRect(f)
    if not fl then return end
    for _, childID in ipairs(NAU.ChildrenOf(id)) do
        local cf = frames[childID]
        -- NOT `local cl, cb = cf and ScreenRect(cf)`. An `and` truncates a multiple
        -- return to its first value, so cb would have been nil and every aura would
        -- have jumped to the bottom of the group the moment you dragged it.
        local cl, cb
        if cf then cl, cb = ScreenRect(cf) end
        if cl and cb then
            -- Offsets are in the ANCHORED frame's units, so the screen-pixel gap is
            -- divided by the child's scale and not by the container's.
            local cs = cf:GetEffectiveScale()
            cf:ClearAllPoints()
            cf:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", (cl - fl) / cs, (cb - fb) / cs)
        end
    end
end

local function EndGroupDrag(id)
    for _, childID in ipairs(NAU.ChildrenOf(id)) do
        local cf = frames[childID]
        local g  = NAU.db.groups[childID]
        if cf and g then
            -- GetRect is already in this frame's units, and an offset from UIParent's
            -- BOTTOMLEFT is read in those same units - so this detaches the aura
            -- without moving it by a pixel, whatever its scale.
            local l, b = cf:GetRect()
            if l then
                g.point, g.relPoint = "BOTTOMLEFT", "BOTTOMLEFT"
                -- NOT snapped here. The container was already nudged onto the grid
                -- while these were still riding it, so the group as a whole is on
                -- grid; rounding each aura again on its own would change how they sit
                -- relative to each other on every single drag, which is the one thing
                -- a group promises not to do.
                g.x, g.y = math.floor(l + 0.5), math.floor(b + 0.5)
                cf:ClearAllPoints()
                cf:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", g.x, g.y)
            end
        end
    end
end

-- Where the Layout tab's coordinate boxes read from.
--
-- A loose aura holds its own position and that is the answer. A CONTAINER does not:
-- its box is recomputed as the rectangle around its auras on every settings pass, so
-- whatever is stored on it went stale the moment an aura inside it moved. The live
-- frame is the only thing that knows where a group actually is.
function NAU.GroupPosition(id)
    local g = NAU.db.groups[id]
    if not g then return 0, 0 end
    local f = frames[id]
    if f and NAU.IsContainer(g) then
        local point, _, _, x, y = f:GetPoint(1)
        if point then return math.floor(x + 0.5), math.floor(y + 0.5) end
    end
    return g.x or 0, g.y or 0
end

-- And where they write to.
--
-- For a container this cannot just store the number, for the reason above - the next
-- settings pass would throw it away. It moves the auras instead, which is the only
-- thing that moves a group.
--
-- Done by running the drag path rather than by adding a delta to each aura's saved
-- coordinates: attach them to the container, move the container, let go. Groups carry
-- a per-group scale, so an offset that means one distance on the container means
-- another on an aura inside it, and that arithmetic is already written, already
-- proven by every drag, and already the thing that keeps a group's shape.
function NAU.MoveGroupTo(id, x, y)
    local g = NAU.db.groups[id]
    if not g then return end
    local f = frames[id]

    if not (f and NAU.IsContainer(g)) then
        g.x, g.y = x, y
        Display:ApplySettings()
        return
    end

    local point, rel, relPoint = f:GetPoint(1)
    BeginGroupDrag(id)
    f:ClearAllPoints()
    f:SetPoint(point or "BOTTOMLEFT", rel or UIParent, relPoint or "BOTTOMLEFT", x, y)
    EndGroupDrag(id)
    -- Kept for the empty case, which has no auras to be a box around and so does hold
    -- its own position.
    g.point, g.relPoint = point or "BOTTOMLEFT", relPoint or "BOTTOMLEFT"
    g.x, g.y = x, y
    Display:ApplySettings()
end

-- Applies the old row-stacking, once, when asked for. It stopped being what a group
-- DOES and became something you can ask it to do - which is the useful half without
-- the half that threw your arrangement away.
function NAU.ArrangeContainer(id)
    local g = NAU.db.groups[id]
    if not (g and NAU.IsContainer(g)) then return 0 end
    local dir     = GROWTH[g.growth] or GROWTH.RIGHT
    local spacing = g.spacing or 8
    local kids    = NAU.ChildrenOf(id)
    local f       = frames[id]
    if not f or #kids == 0 then return 0 end

    local us = UIParent:GetEffectiveScale()
    local fl, fb = ScreenRect(f)
    if not fl then return 0 end
    -- From the group's top-left corner, inside the padding, so an arranged group sits
    -- where it already was rather than jumping by the handle's width.
    local x, y = fl / us + GROUP_PAD, (fb + select(4, ScreenRect(f))) / us - GROUP_PAD

    local offset = 0
    for _, childID in ipairs(kids) do
        local cf = frames[childID]
        local cg = NAU.db.groups[childID]
        if cf and cg then
            local w, h = cf:GetWidth(), cf:GetHeight()
            local px, py
            if dir.horizontal then
                px, py = x + dir.dx * offset, y
                offset = offset + w + spacing
            else
                px, py = x, y + dir.dy * offset
                offset = offset + h + spacing
            end
            cg.point, cg.relPoint = "TOPLEFT", "BOTTOMLEFT"
            cg.x, cg.y = math.floor(px + 0.5), math.floor(py + 0.5)
            cf:ClearAllPoints()
            cf:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", cg.x, cg.y)
        end
    end
    LayoutContainer(id)
    return #kids
end

local function CreateGroupFrame(id)
    local g = NAU.db.groups[id]

    local f = CreateFrame("Frame", "nugsAurasGroup" .. id, UIParent)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)

    -- Dragging, and the guarantee that a move ends. From the shared nugsMove.lua, the
    -- same installer every window in every nugs addon uses - group frames are hidden
    -- constantly, by a load condition, by locking, by the aura simply not being up, so
    -- this is the likeliest frame in the addon to be hidden mid-move.
    --
    -- A container takes its auras with it; an aura moves alone, whether or not it is
    -- in a group. Which one you get is decided by what you clicked: the auras sit on
    -- top and take their own clicks, and the handle around them is the container.
    NAU.InstallMove(f, {
        label = "an aura group",

        -- The mouse belongs to the lock state, not to this call: a group takes clicks
        -- only while the anchors are shown, so that every click lands in the world the
        -- rest of the time. See f:EnableMouse(anchorsShown) further down.
        mouse = false,

        onBegin = function()
            if NAU.IsContainer(NAU.db.groups[id]) then BeginGroupDrag(id) end
        end,

        -- Runs however the move ended, including when the invariant ended it because
        -- the mouse-up never arrived. That matters here more than anywhere: this is
        -- where the position is saved, and a drag that ends without saving would put
        -- the aura back where it started on the next settings pass.
        onEnd = function(self)
            local grp = NAU.db.groups[id]
            if NAU.IsContainer(grp) then
                -- The auras hold the position now, so the container has none of its
                -- own worth saving - it is recomputed as the box around them. Saved
                -- anyway for the empty case, which has nothing to be a box around.
                --
                -- SnapFrame BEFORE the auras are let go of: they are anchored to the
                -- container until EndGroupDrag runs, so this is the one moment the
                -- whole group can be put on the grid in a single move.
                SnapFrame(self)
                EndGroupDrag(id)
                SavePosition(id)
                LayoutContainer(id)
            else
                SavePosition(id)
                -- The group this aura is in has just changed shape around it.
                if grp and grp.parent and frames[grp.parent] then
                    LayoutContainer(grp.parent)
                end
            end
            if NAU.RefreshOptions then NAU.RefreshOptions() end
        end,
    })

    f.buttons = {}
    f.shown = 0
    f.groupID = id

    -- Only drawn while unlocked, so there is something to grab when the group is
    -- empty - which is most of the time, and exactly when you want to move it.
    f.grip = f:CreateTexture(nil, "BACKGROUND")
    f.grip:SetPoint("TOPLEFT", -4, 4)
    f.grip:SetPoint("BOTTOMRIGHT", 4, -4)
    f.grip:SetColorTexture(0.35, 0.72, 1.00, 0.22)
    f.grip:Hide()

    -- A GROUP is drawn as a ring, not as a block.
    --
    -- The two things on screen while unlocked mean opposite things - one moves an
    -- aura, one moves everything in the group - and they were the same blue rectangle
    -- in two sizes. A filled block also reads as "this whole area is the handle",
    -- which is exactly wrong: the middle belongs to the auras, and clicking there
    -- moves one of them.
    --
    -- A ring says what is true. The band IS the handle, and the hole in the middle is
    -- where the auras are and where they take their own clicks.
    f.ring = {}
    local RING = 6
    for _, p in ipairs({
        { "TOPLEFT",    "TOPRIGHT",    "h" },
        { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
        { "TOPLEFT",    "BOTTOMLEFT",  "v" },
        { "TOPRIGHT",   "BOTTOMRIGHT", "v" },
    }) do
        local t = f:CreateTexture(nil, "BACKGROUND")
        t:SetPoint(p[1]); t:SetPoint(p[2])
        if p[3] == "h" then t:SetHeight(RING) else t:SetWidth(RING) end
        t:SetColorTexture(1.00, 0.78, 0.20, 0.55)
        t:Hide()
        f.ring[#f.ring + 1] = t
    end

    f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.label:SetPoint("BOTTOM", f, "TOP", 0, 4)
    f.label:Hide()

    frames[id] = f
    return f
end

-- What a frame looks like while things are unlocked, and what its label says.
--
-- One function rather than the three places that each set part of this, because the
-- whole point is that a group and an aura must not look alike - and that is only
-- true if every property is decided together.
local function StyleAnchor(id)
    local g = NAU.db.groups[id]
    local f = frames[id]
    if not (g and f) then return end
    local isGroup = NAU.IsContainer(g)

    -- Ring for a group, filled block for an aura. Never both.
    f.grip:SetShown(anchorsShown and not isGroup)
    for _, t in ipairs(f.ring or {}) do t:SetShown(anchorsShown and isGroup) end

    if isGroup then
        -- Gold, and it says what dragging it will do. "(drag)" on both of them was
        -- true of both and told you nothing about the difference.
        f.label:SetText(("|cffffc733%s|r  |cff888888- drag this edge to move all %d|r")
            :format(g.name, #NAU.ChildrenOf(id)))
    else
        f.label:SetText(g.name .. (g.parent and " |cff888888(in a group - drag to move alone)|r"
                                            or " |cff888888(drag)|r"))
    end
    f.label:SetShown(anchorsShown)
end
NAU.StyleAnchor = StyleAnchor

-- The group frame is sized to the block its icons occupy, so the grab handle
-- covers the whole group rather than a single corner of it.
local function SizeGroupFrame(id)
    local g = NAU.db.groups[id]
    local f = frames[id]
    if not (g and f) then return end

    -- The same per-axis element size the buttons are placed with. Asking g.size here
    -- while PlaceButton asks ElementSize would give a grab handle that does not cover
    -- what it is supposed to grab.
    local w, h = NAU.ElementSize(g)
    local per  = math.max(1, g.perRow)
    local majorCount = math.min(g.maxCount, per)
    local minorCount = math.ceil(g.maxCount / per)

    local dir = GROWTH[g.growth] or GROWTH.RIGHT
    if dir.horizontal then
        f:SetSize(math.max(1, majorCount * (w + g.spacing) - g.spacing),
                  math.max(1, minorCount * (h + g.spacing) - g.spacing))
    else
        f:SetSize(math.max(1, minorCount * (w + g.spacing) - g.spacing),
                  math.max(1, majorCount * (h + g.spacing) - g.spacing))
    end
end

--------------------------------------------------------------------------------
-- Public surface
--------------------------------------------------------------------------------

function Display:Init()
    -- Said once, at login, and deliberately not swallowed. Without the engine this
    -- addon draws nothing at all, and an empty screen is indistinguishable from
    -- "none of my auras are up" - the user would sit there adjusting settings that
    -- were never going to do anything.
    if not self.hasEngine then
        NAU.Print("|cffff5555this build of the game has no AuraContainer|r - nugsAuras needs "
                  .. "patch 12.1 or later and will not draw anything until then.")
    end
    self:Rebuild()
end

function Display:Rebuild()
    if not NAU.db then return end
    if NAU.Trace then pcall(NAU.Trace, "Rebuild spec=" .. tostring(NAU.CurrentSpecID())) end

    -- Retire frames whose group is gone. The frame itself cannot be destroyed, so
    -- it is hidden and forgotten; a new group with the same id would reuse it.
    for id, f in pairs(frames) do
        if not NAU.db.groups[id] then
            f:Hide()
            frames[id] = nil
        end
    end

    -- A group that does not load on this spec gets no frame at all.
    --
    -- Hiding one would be cheaper to write and would miss the point: a hidden group
    -- still holds its buttons and still has its units registered, so it still costs
    -- work every time an aura changes on them. The saving is in not building it.
    -- While placing, everything gets a frame - loaded or not.
    --
    -- Normally a group that does not load gets none at all, and that is deliberate:
    -- a hidden frame still holds buttons and still has its units registered, so the
    -- saving is in not building it. But you cannot position something you cannot
    -- see, and "disabled, or not loading on this spec, but I want it where the others
    -- are" is a real thing to want. The frames go away again when you lock.
    local placingNow = anchorsShown or previewing

    for _, id in ipairs(NAU.db.groupOrder) do
        local g = NAU.db.groups[id]
        if NAU.GroupLoads(g) or placingNow then
            if not frames[id] then
                CreateGroupFrame(id)
                if NAU.Trace then pcall(NAU.Trace, "  built frame " .. tostring(id)) end
            end
            if not NAU.IsContainer(g) then SizeGroupFrame(id) end
            RestorePosition(id)
            StyleAnchor(id)
            for _, b in ipairs(frames[id].buttons) do StyleButton(g, b) end
        elseif frames[id] then
            -- It was live and is not any more, because the spec changed under it.
            frames[id]:Hide()
            frames[id] = nil
            if NAU.Trace then pcall(NAU.Trace, "  retired frame " .. tostring(id)) end
        end
    end

    -- Containers last, and in a pass of their own. Each one arranges its children
    -- against their sizes, and those are only final once every child above has been
    -- sized - laying out against a stale size produces gaps and overlaps in equal
    -- measure, and looks exactly like a layout bug.
    for _, id in ipairs(NAU.db.groupOrder) do
        if NAU.IsContainer(NAU.db.groups[id]) and frames[id] then
            LayoutContainer(id)
        end
    end

    -- A rebuild is also a settings change as far as the engine is concerned: it is
    -- what a profile copy and a spec change come through, and both can have moved
    -- every filter in the list.
    ResignContainers()

    self:SetLocked(NAU.db.locked)
    self:UpdateAll()
    self:RegisterUnits()
end

function Display:UpdateAll()
    if not NAU.db then return end
    for _, id in ipairs(NAU.db.groupOrder) do
        self:UpdateGroup(id)
    end
end

function Display:UpdateUnit(unit)
    if not NAU.db then return end
    for _, id in ipairs(NAU.db.groupOrder) do
        local g = NAU.db.groups[id]
        if g and g.unit == unit then
            self:UpdateGroup(id)
        end
    end
end

-- Silent: the options window calls this on every slider tick, so anything chatty
-- or expensive belongs in ToggleLock.
function Display:SetLocked(locked)
    -- The guard lives HERE, not only in ToggleLock, because this is where the state
    -- actually changes. ToggleLock refuses to unlock in combat and every button and
    -- slash command goes through it - but "every caller is polite" is not a
    -- guarantee, it is an assumption, and it only takes one direct call to leave
    -- drag boxes on screen mid-pull.
    if not locked and InCombatLockdown() then return end

    NAU.db.locked = locked and true or false
    anchorsShown = not NAU.db.locked

    for id, f in pairs(frames) do
        -- Everything is grabbable, auras in a group included.
        --
        -- They used to have the mouse switched off so a click fell through to the
        -- container, which made a group a box you could only move as a unit. That is
        -- half of what a group is for; the other half is being able to nudge one of
        -- them without taking it out first. The auras sit above the container, so
        -- clicking one drags it alone and clicking the handle around them drags the
        -- group - no setting to choose between the two.
        f:EnableMouse(anchorsShown)
        -- One place decides how this presents itself: ring or block, and what the
        -- label says. A group and an aura must not look alike, and that only holds if
        -- every property is set together.
        StyleAnchor(id)
        if anchorsShown then
            f:Show()
            -- The grab box is what you drag, and it has to be there whether or not
            -- the group currently holds any icons. Sample icons used to be switched
            -- on alongside it, which made placing a group look like it depended on
            -- them; it never did, but an unlocked empty group had nothing obvious to
            -- aim at. The box is drawn from the group's configured size, so it is the
            -- same size the icons will occupy.
            f.grip:SetAlpha(1)
            f:SetFrameStrata("HIGH")
        else
            f:SetFrameStrata("MEDIUM")
        end
    end

    if not anchorsShown then self:UpdateAll() end
end

function Display:ToggleLock(locked)
    -- Unlocking mid-fight is refused, for the same reason a pull locks the groups:
    -- placing them puts every drag box and its sample contents on screen, and that
    -- cannot be told apart from the real thing during a real pull. The button and the
    -- slash command both come through here, so this is the only place it needs saying.
    if not locked and InCombatLockdown() then
        NAU.Print("groups cannot be placed during combat - try again after the fight.")
        return
    end

    self:SetLocked(locked)
    if locked then
        NAU.Print("groups locked.")
    else
        NAU.Print("groups unlocked - drag each blue box, then |cffffd479/na lock|r.")
    end
    if NAU.RefreshOptions then NAU.RefreshOptions() end
    -- The options window gets out of the way while you are placing things, and a
    -- small bar takes its place. Options.lua owns that; guarded because that file
    -- is only loaded on demand.
    if NAU.OnLockChanged then NAU.OnLockChanged(NAU.db.locked) end
end

function Display:Test()
    testing = not testing
    self:UpdateAll()
    if testing then
        NAU.Print("sample icons on - |cffffd479/na test|r again to stop.")
    else
        NAU.Print("sample icons off.")
    end
end

-- Called by the options window as it opens and closes.
function Display:SetPreview(on)
    on = on and true or false
    if on == previewing then return end
    previewing = on
    self:UpdateAll()
end

function Display:ApplySettings()
    if not NAU.db then return end

    -- Anything decided before a button was bound - its look, and just as importantly
    -- the filter it was created with - can only be changed by building the buttons
    -- again. Done here, on the settings path, so a toggle takes effect immediately
    -- instead of at the next reload.
    ResignContainers()

    -- Over the frames that EXIST, not over every group.
    --
    -- groupOrder lists every group this character has; a group that does not load on
    -- the current spec has no frame, so walking the order array and indexing frames
    -- by id throws on the first one. Iterating the frames themselves cannot go out of
    -- step with which groups are actually built, however the loading rules change.
    for id, f in pairs(frames) do
        local g = NAU.db.groups[id]
        if g then
            if not NAU.IsContainer(g) then SizeGroupFrame(id) end
            RestorePosition(id)
            StyleAnchor(id)
            for _, b in ipairs(f.buttons) do StyleButton(g, b) end
        end
    end

    -- After every child has its new size, for the same reason Rebuild does it last.
    -- Changing an aura's icon size changes the shape of the container holding it.
    for id in pairs(frames) do
        if NAU.IsContainer(NAU.db.groups[id]) then LayoutContainer(id) end
    end

    self:UpdateAll()
end

--------------------------------------------------------------------------------
-- Engine surface probe
--
-- The count is on screen. Our own stack text draws it, which means the ENGINE can
-- compare it even though Lua may not read it - the same arrangement as a StatusBar
-- counting down a duration we are not allowed to measure.
--
-- So the question stops being "can we read the number" and becomes "what will the
-- engine compare it against for us". That is answerable only by asking this client:
-- the filter grammar is narrower than the old aura API's, unrecognised keys are
-- IGNORED rather than refused, and a list written down in August is not evidence
-- about a patch shipped since.
--
-- Three things are asked here, in order of how directly they would solve it:
--
--   1. the default options tables, whose keys ARE the accepted grammar
--   2. every method on a real slot button, in case a binding exists that we have
--      never called
--   3. whether a suspected filter key is real, by handing it a value of the wrong
--      type: a key the engine knows will complain about the type, and a key it does
--      not know will be silently accepted. That asymmetry is the test.
--
-- Nothing here touches a group that is on screen - the container is thrown away.
--------------------------------------------------------------------------------

-- `tbl`, not `t`. A local called `t` holding something fetched out of _G reads to the
-- wowcheck COMBAT rule as a Blizzard frame, and it then flags every `t:Hide()` in the
-- file - including one in an unrelated function three hundred lines up. The checker is
-- right to be suspicious of that shape; the cheap answer is not to use the name.
local function PrintKeys(label, tbl, filter)
    if type(tbl) ~= "table" then
        print("  |cff888888" .. label .. ": absent|r")
        return
    end
    local keys = {}
    for k in pairs(tbl) do
        if type(k) == "string" and ((not filter) or k:lower():find(filter)) then
            keys[#keys + 1] = k
        end
    end
    table.sort(keys)
    if #keys == 0 then
        print("  |cff888888" .. label .. ": no matching keys|r")
        return
    end
    print("  |cff8cd2ff" .. label .. "|r |cff888888(" .. #keys .. ")|r")
    -- Three to a line: a long key list is the point of this, but one per line scrolls
    -- the chat frame past the part worth reading.
    for i = 1, #keys, 3 do
        print("    " .. table.concat({ keys[i], keys[i + 1] or "", keys[i + 2] or "" }, "   "))
    end
end

function NAU.EngineProbe()
    NAU.Print("what this client's aura engine exposes:")

    if InCombatLockdown() then
        NAU.Print("|cffdd5555not in combat|r - this creates a throwaway container and the "
                  .. "client refuses that in a fight. Try again out of combat.")
        return
    end

    ------------------------------------------------------------------ 1. the grammar
    for _, name in ipairs({
        "CustomAuraContainerGroupDefaultOptions",
        "CustomAuraContainerSlotDefaultOptions",
        "AuraContainerCandidateFilters",
    }) do
        PrintKeys(name, _G[name])
    end

    -- The candidateFilters sub-table carries the filter grammar itself, where the
    -- options table only names the slot's own fields.
    for _, name in ipairs({
        "CustomAuraContainerGroupDefaultOptions",
        "CustomAuraContainerSlotDefaultOptions",
    }) do
        local defaults = _G[name]
        if type(defaults) == "table" and type(defaults.candidateFilters) == "table" then
            PrintKeys(name .. ".candidateFilters", defaults.candidateFilters)
        end
    end

    -- Anything in Enum about application counts or display bindings. A curve keyed on
    -- the count would let the engine do the comparison and hand back only a colour.
    if type(Enum) == "table" then
        local hits = {}
        for k, v in pairs(Enum) do
            if type(k) == "string" then
                local low = k:lower()
                if low:find("application") or low:find("binding") or low:find("auracontainer") then
                    hits[#hits + 1] = k
                    if type(v) == "table" then
                        local inner = {}
                        for ik in pairs(v) do inner[#inner + 1] = tostring(ik) end
                        table.sort(inner)
                        print("  |cff8cd2ffEnum." .. k .. "|r = " .. table.concat(inner, ", "))
                    end
                end
            end
        end
        if #hits == 0 then print("  |cff888888no Enum entry mentions applications or bindings|r") end
    end

    ------------------------------------------------------- 2. a real slot's bindings
    local host = CreateFrame("Frame", nil, UIParent)
    host:Hide()
    local okC, c = pcall(CreateFrame, "AuraContainer", nil, host, "CustomAuraContainerTemplate")
    if not (okC and c) then
        print("  |cffdd5555could not create a container to probe:|r " .. tostring(c))
        return
    end
    pcall(c.SetUnit, c, "player")

    local okS, b = pcall(c.AddAuraSlot, c, "nauprobe", "HELPFUL", { candidateFilters = DORMANT })
    if okS and b then
        -- Walked off the metatable, which is where a widget's methods live.
        local mt = getmetatable(b)
        local idx = mt and mt.__index
        PrintKeys("slot button methods mentioning 'application'", idx, "application")
        PrintKeys("slot button methods mentioning 'alpha' or 'shown'", idx, "alpha")
    else
        print("  |cffdd5555could not add a slot to probe:|r " .. tostring(b))
    end

    ------------------------------------------------- 3. is a suspected key even real?
    --
    -- An unknown filter key is IGNORED, so "it did not error" means "the engine has
    -- never heard of this". A key it knows is type-checked, so a string where a number
    -- belongs comes back as a complaint naming the field. The complaint is the finding.
    print("  |cff8cd2ffsuspected count filters, handed a string on purpose|r")
    for _, key in ipairs({
        "minApplications", "maxApplications", "applications",
        "minApplicationCount", "maxApplicationCount", "applicationCount",
        "minStacks", "stackCount", "minCharges",
    }) do
        local ok, err = pcall(c.SetAuraSlotCandidateFilters, c, "nauprobe",
                              { includeSpellIDs = { [1] = true }, [key] = "not-a-number" })
        print(("    %-22s %s"):format(key,
            ok and "|cff888888accepted - so the engine does not know it|r"
                or ("|cff80ff80REFUSED:|r " .. tostring(err))))
    end

    print("  |cff888888a REFUSED line above is a real field and the thing to build on - the "
          .. "engine would compare the count itself and never hand it to us.|r")
end

--------------------------------------------------------------------------------
-- Gate probe
--
-- A stack threshold that does not hide an icon has two completely different causes
-- and they are indistinguishable from the screen:
--
--   1. the decision never said "park"   - the read, the threshold, or the call site
--   2. the decision said park and the icon stayed - the engine keeping an aura it
--      had already assigned to that slot, which re-pointing its filters does not
--      necessarily take back
--
-- The first is ours to fix in Lua. The second means the whole approach is wrong for a
-- slot that is already holding something, and the feature needs a different mechanism
-- rather than a better threshold.
--
-- Guessing between them is how five wrong root causes happened in one sitting once.
-- This prints both sides at the same moment: what the gate decided, and what the slot
-- is actually pointed at afterwards.
--------------------------------------------------------------------------------

function NAU.GateProbe()
    NAU.Print("stack gates, right now"
        .. (InCombatLockdown() and " |cffffd479(in combat)|r" or " (out of combat)") .. ":")

    local any = false
    for _, id in ipairs(NAU.db.groupOrder) do
        local g = NAU.db.groups[id]
        local f = frames[id]
        local ids = g and OrderedSpells(g)
        if g and ids and f then
            print(("  |cff8cd2ff%s|r |cff888888(%s, path: %s)|r"):format(
                g.name or id, g.unit or "player", tostring(g._path)))
            local n = math.min(#ids, g.maxCount or #ids)
            for i = 1, n do
                local spellID = ids[i]
                local want = NAU.MinStacks(g, spellID)
                any = any or (want > 0)
                local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID))
                             or "?"
                if want == 0 then
                    print(("    %d. %-24s |cff666666no threshold|r"):format(i, name:sub(1, 24)))
                else
                    -- Both halves, measured in the same breath.
                    local answer = NAU.StacksAtLeast(g.unit or "player", spellID, want)
                    local decided = NAU.GateSpell(g, spellID)
                    -- What the slot is pointed at AFTER that decision. nil here means
                    -- the addon has parked it; an icon on screen with nil here is the
                    -- engine holding on, which is cause 2.
                    local pointed = f.slotSpell and f.slotSpell[i]
                    print(("    %d. %-24s want %d  read=%s  decided=%s  slot=%s"):format(
                        i, name:sub(1, 24), want,
                        (answer == nil) and "|cffdd5555cannot know|r"
                            or (answer and "|cff80ff80at " .. want .. "+|r"
                                        or "|cff80ff80under " .. want .. "|r"),
                        (decided == nil) and "|cffffd479PARK|r" or "show",
                        (pointed == nil) and "|cffffd479parked|r" or tostring(pointed)))

                    -- "cannot know" covers five different failures and they are not
                    -- equally final, so when the read comes back unknown the chain is
                    -- printed rung by rung rather than left as one word.
                    if answer == nil and NAU.StackRungs then
                        for _, line in ipairs(NAU.StackRungs(g.unit or "player", spellID, want)) do
                            print("       |cff888888-|r " .. line)
                        end
                    end
                end
            end
            print("      |cff888888last filter write: "
                  .. tostring(NAU.groupReport and NAU.groupReport["SetAuraSlotCandidateFilters"])
                  .. "|r")
        end
    end

    if not any then
        print("  |cff888888no thresholds set on any spell list.|r")
        return
    end
    print("  |cff888888read vs decided vs slot: if read says 'under' and decided says PARK and")
    print("  the slot is parked, the addon has done its part and the icon on screen is the")
    print("  engine holding an aura it already assigned - which is a different fix.|r")
end

--------------------------------------------------------------------------------
-- Events
--
-- Registration is rebuilt from the groups rather than fixed, so an addon watching
-- only the player never hears a raid's worth of target aura churn. UNIT_AURA is a
-- synchronous event and fires hard during a fight, so the work is coalesced into
-- one pass on the next frame instead of running per event.
--------------------------------------------------------------------------------

local events = CreateFrame("Frame")
local dirty = {}
local dirtyAll = false
local pending = false

local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(self)
    self:Hide()
    pending = false
    -- One generation per pass, so the Cooldown Manager map is walked once however
    -- many groups turned out to be dirty.
    generation = generation + 1
    if dirtyAll then
        dirtyAll = false
        wipe(dirty)
        Display:UpdateAll()
        return
    end
    for unit in pairs(dirty) do
        Display:UpdateUnit(unit)
    end
    wipe(dirty)

    -- Piggy-backed on the update pass rather than given a timer of its own: an
    -- aura changed, which is exactly when there is something new worth recording,
    -- and the function throttles itself and bails immediately while auras are
    -- secret.
    RecordSeenAuras()
end)

Touch = function(unit)
    if unit then dirty[unit] = true else dirtyAll = true end
    if not pending then
        pending = true
        driver:Show()
    end
end
Display.Touch = Touch

-- A slow tick for cooldown groups, and only while one is on screen.
--
-- The sweep animates itself once it has been set, so this is not driving the
-- animation. It is there for the two things that happen at the MOMENT a cooldown
-- ends: an icon set to "only when ready" has to come back, and a greyed one has to
-- brighten. SPELL_UPDATE_COOLDOWN is reliable when a cooldown starts and is not
-- something to depend on for when one finishes.
--
-- Four times a second, over the handful of spells in a cooldown group, and only when
-- such a group exists at all.
local cdTicker = CreateFrame("Frame")
cdTicker:Hide()
cdTicker.elapsed = 0
cdTicker:SetScript("OnUpdate", function(self, elapsed)
    self.elapsed = self.elapsed + elapsed
    if self.elapsed < 0.25 then return end
    self.elapsed = 0
    if not NAU.db then return end
    for _, id in ipairs(NAU.db.groupOrder) do
        local g = NAU.db.groups[id]
        if g and (g.watch == "cooldown" or g.watch == "items") and frames[id] then
            Display:UpdateGroup(id)
        end
    end
end)

function Display:RegisterUnits()
    events:UnregisterAllEvents()
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_TARGET_CHANGED")
    events:RegisterEvent("PLAYER_FOCUS_CHANGED")
    events:RegisterEvent("UNIT_PET")
    events:RegisterEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:RegisterEvent("PLAYER_REGEN_DISABLED")

    -- Load conditions, live half. Each of these only ever shows or hides a group
    -- that is already built, so they cost one update pass and nothing else.
    events:RegisterEvent("ENCOUNTER_START")
    events:RegisterEvent("ENCOUNTER_END")
    events:RegisterEvent("PLAYER_DEAD")
    events:RegisterEvent("PLAYER_ALIVE")
    events:RegisterEvent("PLAYER_UNGHOST")
    events:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED")

    -- Cooldown groups. Registered only when something is watching one, because
    -- SPELL_UPDATE_COOLDOWN is one of the noisiest events the client has - it fires
    -- on every global cooldown - and an addon with no cooldown group has no reason
    -- to hear any of it.
    local wantsCooldowns = false
    for _, gid in ipairs(NAU.db.groupOrder) do
        local grp = NAU.db.groups[gid]
        if grp and grp.enabled and NAU.GroupLoads(grp)
           and (grp.watch == "cooldown" or grp.watch == "items") then
            wantsCooldowns = true
            break
        end
    end
    if wantsCooldowns then
        events:RegisterEvent("SPELL_UPDATE_COOLDOWN")
        events:RegisterEvent("SPELL_UPDATE_USABLE")
        events:RegisterEvent("SPELLS_CHANGED")
        -- Items. The bag count changes when you use or buy one, and which trinket
        -- "trinket1" means changes when you swap gear.
        events:RegisterEvent("BAG_UPDATE_DELAYED")
        events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        events:RegisterEvent("ACTIONBAR_UPDATE_COOLDOWN")
    end
    -- Shown and hidden with the feature, so an addon with no cooldown group runs no
    -- OnUpdate for one.
    cdTicker:SetShown(wantsCooldowns)

    -- Load conditions, structural half. These change which groups EXIST, so they
    -- rebuild - deferred out of combat, because building a slot mid-fight is
    -- refused and would leave a group that can never be finished.
    events:RegisterEvent("GROUP_ROSTER_UPDATE")
    events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    events:RegisterEvent("PLAYER_DIFFICULTY_CHANGED")

    -- The restriction state is a mode that turns on for combat, encounters,
    -- keystones and rated pvp. Every group is re-evaluated when it flips, because
    -- a spell list that applied a second ago may not apply now.
    -- YOUR spec only. Registered plainly, this fires for every unit the client knows
    -- about - party, raid, arena1-3, nameplates, target, even softenemy - and each one
    -- was treated as your own swap and rebuilt the whole display. Measured in a solo
    -- shuffle: 8 to 15 full rebuilds per round, eight of them inside combat at once,
    -- where building a slot is refused.
    events:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")

    if C_EventUtils and C_EventUtils.IsEventValid then
        for _, name in ipairs({ "ADDON_RESTRICTION_STATE_CHANGED", "AURA_DATA_PROVIDER_SWITCH",
                                "COOLDOWN_VIEWER_DATA_LOADED", "COOLDOWN_VIEWER_TABLE_HOTFIXED",
                                "COOLDOWN_VIEWER_SPELL_OVERRIDE_UPDATED", "TRAIT_CONFIG_UPDATED" }) do
            if C_EventUtils.IsEventValid(name) then
                pcall(events.RegisterEvent, events, name)
            end
        end
    end

    -- Every unit token is a fixed string, so each group listens on its own unit
    -- rather than to the whole world's aura traffic.
    local units, list = {}, {}
    for _, id in ipairs(NAU.db.groupOrder) do
        local g = NAU.db.groups[id]
        -- GroupLoads as well as enabled, or a Shadow group would keep the priest
        -- listening to aura traffic on its unit while playing Discipline - which is
        -- the exact cost this was meant to remove.
        -- Containers skipped: they have no unit and watch nothing. Registering one
        -- would put a group's default unit on the aura-traffic list for a frame that
        -- never reads an aura.
        --
        -- Cooldown groups skipped for the same reason: they watch your spellbook,
        -- not a unit, so aura traffic on their nominal unit is pure cost.
        if g and g.enabled and not NAU.IsContainer(g)
           and g.watch ~= "cooldown" and g.watch ~= "items"
           and NAU.GroupLoads(g) and not units[g.unit] then
            units[g.unit] = true
            list[#list + 1] = g.unit
        end
    end
    if #list > 0 then
        pcall(function() events:RegisterUnitEvent("UNIT_AURA", unpack(list)) end)
    end

    -- UNIT_SPELLCAST_SUCCEEDED is deliberately not registered any more. Watching
    -- your own casts existed only to estimate an aura the addon could not read; the
    -- engine reads it for us now, and guessing alongside it would be worse than
    -- useless - two sources disagreeing on the same icon.
end

-- What the Cooldown Manager tracks changes with spec, talents and hotfixes, and
-- the cached set has to go with it.
local RETRACK_EVENTS = {
    PLAYER_SPECIALIZATION_CHANGED          = true,
    TRAIT_CONFIG_UPDATED                   = true,
    COOLDOWN_VIEWER_DATA_LOADED            = true,
    COOLDOWN_VIEWER_TABLE_HOTFIXED         = true,
    COOLDOWN_VIEWER_SPELL_OVERRIDE_UPDATED = true,
}

-- Structural load conditions - group type, content, difficulty - change which
-- groups exist, and that is a rebuild. A rebuild creates AuraContainer slots, which
-- the client refuses during a fight, so one asked for mid-combat is remembered and
-- run the moment combat drops rather than attempted and silently half-done.
--
-- Entering an instance while in combat is not hypothetical: a Mythic+ pull can start
-- before the loading screen has finished settling.
local rebuildPending = false
local function RebuildWhenSafe()
    if InCombatLockdown() then
        rebuildPending = true
        -- Still refresh what is on screen. The live conditions can be answered
        -- during a fight even though the structural ones cannot be acted on.
        Touch(nil)
        return
    end
    rebuildPending = false
    Display:Rebuild()
    if NAU.RefreshOptions then NAU.RefreshOptions() end
end

-- Which groups exist can depend on being in a boss fight, so this is tracked rather
-- than asked for on demand: there is no "am I in an encounter" call, only the two
-- events that bracket one.
local function SetEncounter(state)
    if NAU.inEncounter == state then return end
    NAU.inEncounter = state
    Touch(nil)
end

--------------------------------------------------------------------------------
-- /na why - what every group is doing right now, and why.
--
-- Written for "my auras stop showing after a spec swap, and a reload does not bring
-- them back". Reading the code found no cause, so this measures instead of guessing:
-- every step UpdateGroup can stop at, per group, printed AND kept in the character's
-- saved variables (nugsAurasCharDB.why) so it can be read from the WTF folder after
-- a /reload without anybody copying chat.
--
-- Read-only. It asks our own frames and the game's plain answers; it never asks an
-- engine button anything, because a bound button's state is secret and testing it
-- is a hard error.
--------------------------------------------------------------------------------
local function Safe(v)
    if issecretvalue and issecretvalue(v) then return "secret" end
    return tostring(v)
end

local function Ask(fn, ...)
    local ok, a, b = pcall(fn, ...)
    if not ok then return "err" end
    return Safe(a), Safe(b)
end

local function GroupWhy(id, g)
    local parts = {}
    local function add(k, v) parts[#parts + 1] = k .. "=" .. tostring(v) end

    add("en", g.enabled)
    add("loads", NAU.GroupLoads(g))
    add("visible", NAU.GroupVisible(g))
    add("watch", g.watch)
    add("unit", g.unit)
    -- The display decides "is the unit there" from UnitName. If the client withholds
    -- the name while the unit exists, every target group is hidden - so the two
    -- answers are recorded side by side, and the name's secrecy with them.
    local okN, nm = pcall(UnitName, g.unit or "player")
    add("unitThere", okN and (issecretvalue and issecretvalue(nm) and "SECRET-NAME" or tostring(nm ~= nil)) or "err")
    add("unitExists", Ask(UnitExists, g.unit or "player"))
    add("mode", g.spellMode)

    local f = frames[id]
    if not f then
        add("frame", "NONE")
    else
        add("shown", Ask(f.IsShown, f))
        add("onScreen", Ask(f.IsVisible, f))
        add("alpha", Ask(f.GetAlpha, f))
        local x, y = Ask(f.GetCenter, f)
        add("center", tostring(x) .. "," .. tostring(y))
        add("container", f.container and "yes" or "NONE")
        add("engineFailed", f.engineFailed and true or false)
        add("slots", f.slots and #f.slots or 0)
        local spells = {}
        for i, s in pairs(f.slotSpell or {}) do spells[#spells + 1] = i .. ":" .. tostring(s) end
        table.sort(spells)
        add("slotSpell", "[" .. table.concat(spells, " ") .. "]")
        local placed = 0
        for _ in pairs(f.slotPlaced or {}) do placed = placed + 1 end
        add("placed", placed)
        add("samples", f.showingSamples and true or false)
        add("sigStale", f.lookSig ~= nil and f.lookSig ~= LookSignature(g))
    end

    local ids = OrderedSpells(g)
    if ids then
        add("listed", table.concat(ids, ","))
        local ok, up = pcall(AnyListedSpellUp, g, ids)
        add("anyUp", ok and Safe(up) or "err")
    end
    add("path", g._path)
    return parts
end

-- For one aura group: every id its slots match, which of those the game says is on
-- the unit right now, and - when enumeration is allowed - what IS on the unit.
-- Answers "the slot is right but the aura carries an id the slot does not include".
local function AuraIDsWhy(g, line)
    local ids = OrderedSpells(g)
    if not ids or g.watch == "cooldown" or g.watch == "items" then return end
    local unit = g.unit or "player"

    for _, listed in ipairs(ids) do
        local set = NAU.ExpandSpellIDs({ listed })
        local all, hits, refused = {}, {}, 0
        for sid in pairs(set) do
            all[#all + 1] = sid
            if UA.GetUnitAuraBySpellID then
                local ok, aura = pcall(UA.GetUnitAuraBySpellID, unit, sid)
                if not ok then refused = refused + 1
                elseif aura then hits[#hits + 1] = sid end
            end
        end
        table.sort(all)
        line(("   listed %s (%s): matches %d id(s) [%s]  on %s now: [%s]%s"):format(
            listed, tostring(C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(listed)),
            #all, table.concat(all, ","), unit, table.concat(hits, ","),
            refused > 0 and ("  refused=" .. refused) or ""))
    end

    -- What is actually there. Refused in combat; fine out of it.
    -- api121-ok: /na why diagnostics only, and a refusal is reported as "refused"
    -- rather than swallowed - that refusal is itself one of the things it measures.
    if UA.GetUnitAuras then
        local filter = (g.kind == "HARMFUL" and "HARMFUL" or "HELPFUL") .. (g.mineOnly and "|PLAYER" or "")
        local ok, list = pcall(UA.GetUnitAuras, unit, filter)
        if not ok or type(list) ~= "table" then
            line("   on " .. unit .. " (" .. filter .. "): cannot list (" .. (ok and "nothing returned" or "refused") .. ")")
        else
            local seen = {}
            for _, a in ipairs(list) do
                local okF, sid, name = pcall(function() return a.spellId, a.name end)
                if okF then seen[#seen + 1] = Safe(sid) .. " " .. Safe(name) end
            end
            line("   on " .. unit .. " (" .. filter .. "): " .. (#seen > 0 and table.concat(seen, " | ") or "none"))
        end
    end
end

-- A running record of the events that change what the aura engine is allowed to
-- serve, kept in the character's saved variables. Solo shuffle is where groups were
-- seen to stop, and a shuffle is a string of these: loading in, the restriction
-- state flipping, rounds starting and ending, and - the suspect - the aura data
-- provider being switched (its one payload is literally "useRealDataProvider").
local TRACE_MAX = 300
local lastProvider = "never switched"

local function RestrictionStates()
    local R, E = C_RestrictedActions, Enum and Enum.AddOnRestrictionType
    if not (R and R.GetAddOnRestrictionState and E) then return "n/a" end
    local out = {}
    for name, value in pairs(E) do
        local ok, state = pcall(R.GetAddOnRestrictionState, value)
        out[#out + 1] = name .. "=" .. (ok and tostring(state) or "err")
    end
    table.sort(out)
    return table.concat(out, ",")
end

local function Where()
    local okI, inside, kind = pcall(IsInInstance)
    return (okI and tostring(kind) or "?") .. (okI and inside and "" or "(outside)")
end

function NAU.Trace(text)
    local c = NAU.char
    if not c then return end
    if type(c.trace) ~= "table" then c.trace = {} end
    local t = c.trace
    t[#t + 1] = ("%s %.1f %s combat=%s where=%s"):format(
        date and date("%H:%M:%S") or "", GetTime(), text,
        tostring(InCombatLockdown()), Where())
    while #t > TRACE_MAX do table.remove(t, 1) end
end

local TRACED = {
    AURA_DATA_PROVIDER_SWITCH = true, ADDON_RESTRICTION_STATE_CHANGED = true,
    PLAYER_SPECIALIZATION_CHANGED = true, PLAYER_ENTERING_WORLD = true,
    ZONE_CHANGED_NEW_AREA = true, PLAYER_REGEN_DISABLED = true,
    PLAYER_REGEN_ENABLED = true, ENCOUNTER_START = true, ENCOUNTER_END = true,
}

function NAU.WhyProbe(quiet)
    if not NAU.db then return end
    local lines = {}
    local function line(s) lines[#lines + 1] = s end

    line("where=" .. Where() .. "  provider=" .. lastProvider .. "  restrictions=" .. RestrictionStates()
         .. "  hiddenBy=" .. tostring(NAU.HiddenBy and NAU.HiddenBy()))

    local _, class = UnitClass("player")
    line(("spec=%s class=%s combat=%s secret=%s enabled=%s locked=%s unlocked=%s options=%s test=%s engine=%s")
        :format(tostring(NAU.CurrentSpecID()), tostring(class), tostring(InCombatLockdown()),
                tostring(NAU.AurasAreSecret and NAU.AurasAreSecret()),
                tostring(NAU.db.enabled), tostring(NAU.db.locked), tostring(anchorsShown),
                tostring(previewing), tostring(testing), tostring(Display.hasEngine)))
    for k, v in pairs(NAU.groupReport or {}) do line("report " .. tostring(k) .. " = " .. tostring(v)) end

    for _, id in ipairs(NAU.db.groupOrder) do
        local g = NAU.db.groups[id]
        if g then
            line(id .. " '" .. tostring(g.name) .. "'  " .. table.concat(GroupWhy(id, g), "  "))
            if NAU.GroupLoads(g) and g.enabled then AuraIDsWhy(g, line) end
        end
    end

    if NAU.char then
        NAU.char.why = { when = date and date("%Y-%m-%d %H:%M:%S") or GetTime(), lines = lines }
    end
    if not quiet then
        for _, s in ipairs(lines) do print("|cff8cd2ffnugsAuras|r " .. s) end
        NAU.Print("saved - /reload so it is written to disk.")
    end
end

events:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    -- Wrapped: this is diagnostics riding on the handler every event goes through,
    -- and a mistake in it must cost the record, never the display.
    if TRACED[event] and not (event == "PLAYER_SPECIALIZATION_CHANGED" and arg1 ~= "player")
    then pcall(function()
        if event == "AURA_DATA_PROVIDER_SWITCH" then
            lastProvider = "useReal=" .. tostring(arg1) .. " at " .. (date and date("%H:%M:%S") or "?")
            if C_Timer then
                C_Timer.After(3, function()
                    NAU.WhyProbe(true)
                    if NAU.char and NAU.char.why then NAU.char.whyAfterProvider = NAU.char.why end
                end)
            end
        end
        NAU.Trace(event .. "(" .. tostring(arg1) .. "," .. tostring(arg2) .. ")"
                  .. " pending=" .. tostring(rebuildPending))
    end) end

    -- Spec swaps are recorded with what each group looked like a few seconds after,
    -- once the rebuild and the one-more-pass timers have run. Kept, so the moment
    -- a group stopped is on disk even if nobody typed anything.
    if event == "PLAYER_SPECIALIZATION_CHANGED" and arg1 == "player" and C_Timer then
        C_Timer.After(5, function()
            NAU.WhyProbe(true)
            if NAU.char and NAU.char.why then NAU.char.whyAfterSwap = NAU.char.why end
        end)
    end

    -- Belt to the registration's braces: anybody else's spec is not our business, and
    -- must not even clear the caches below.
    if event == "PLAYER_SPECIALIZATION_CHANGED" and arg1 and arg1 ~= "player" then return end

    if RETRACK_EVENTS[event] then
        NAU.InvalidateTrackedSet()
    end

    if event == "ENCOUNTER_START" then SetEncounter(true)  return end
    if event == "ENCOUNTER_END"   then SetEncounter(false) return end

    if event == "GROUP_ROSTER_UPDATE" or event == "ZONE_CHANGED_NEW_AREA"
       or event == "PLAYER_DIFFICULTY_CHANGED" then
        RebuildWhenSafe()
        return
    end

    -- Which groups exist at all depends on the spec, so this is a rebuild rather than
    -- a refresh: a group the new spec does not load has to lose its frame and its
    -- unit registrations, and one it does load may never have been built.
    -- Through RebuildWhenSafe like the other structural events: a rebuild creates
    -- slots, which combat refuses, so one asked for mid-fight waits for it to end.
    if event == "PLAYER_SPECIALIZATION_CHANGED" then
        RebuildWhenSafe()
        return
    end

    -- A loading screen can change the content type, the difficulty and the group
    -- all at once, so it is a rebuild rather than a refresh.
    if event == "PLAYER_ENTERING_WORLD" then
        RebuildWhenSafe()
        return
    end

    if event == "PLAYER_REGEN_ENABLED" then
        -- The one moment a deferred rebuild is allowed to run.
        if rebuildPending then RebuildWhenSafe() else Touch(nil) end
        return
    end

    if event == "PLAYER_REGEN_DISABLED" then
        -- Locking on a pull belongs HERE, in the display, not only in the options
        -- window. The window's copy of this can be missed - it is a different file
        -- with its own state - and this event was already being registered here and
        -- then handled by nothing, which is the worst of both.
        --
        -- Placing groups puts a drag box on every one of them; leaving that up during
        -- a fight is unusable and looks like the addon has come apart.
        if NAU.db and not NAU.db.locked then
            Display:SetLocked(true)
            if NAU.OnLockChanged then NAU.OnLockChanged(true) end
            if NAU.RefreshOptions then NAU.RefreshOptions() end
        end
        Touch(nil)

    elseif event == "UNIT_AURA" then
        Touch(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" then
        -- Counted rather than compared. Knowing the unit CHANGED is all that is
        -- needed, and the alternatives - a GUID or a name - can both be secret on the
        -- units this matters for.
        NAU.unitStamp.target = (NAU.unitStamp.target or 0) + 1
        Touch("target")
    elseif event == "PLAYER_FOCUS_CHANGED" then
        NAU.unitStamp.focus = (NAU.unitStamp.focus or 0) + 1
        Touch("focus")
    elseif event == "UNIT_PET" then
        Touch("pet")
    else
        Touch(nil)
    end
end)
