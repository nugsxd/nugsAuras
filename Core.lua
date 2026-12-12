--------------------------------------------------------------------------------
-- nugsAuras
-- Copyright (c) 2026 nugs. All Rights Reserved.
-- Unauthorized copying, distribution, or modification is prohibited. See LICENSE.
--------------------------------------------------------------------------------
-- nugsAuras  -  Core.lua
-- The namespace, the group model, saved variables and the slash command.
--
-- Every other debuff tracker hangs its icons off a unit frame or a nameplate, so
-- where they appear is decided by something that is not the tracker. Here a group
-- owns its own anchor and nothing else does, which is the entire point: a group of
-- one is a single icon you can put anywhere on the screen.
--
-- The group is therefore the unit of everything - position, growth, size, look and
-- filter all live on it, and there is no global "look" to inherit from. Two groups
-- that should match are made to match by copying one onto the other, which is a
-- button in the options window rather than a layer of settings.
--
-- Shared namespace: the second vararg is the same table across every Lua file in
-- this addon, so all state and functions hang off of it.
--------------------------------------------------------------------------------

local ADDON_NAME, NAU = ...

NAU.name    = ADDON_NAME
NAU.version = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version"))
              or "0.1.0"

local PREFIX = "|cff6fc2ffnugsAuras|r: "
function NAU.Print(msg)
    print(PREFIX .. tostring(msg))
end

--------------------------------------------------------------------------------
-- Secret values (Midnight / 12.0)
--
-- Combat data is handed to addons as opaque "secret" values. Reading one is fine;
-- doing arithmetic or comparisons on it raises a Lua error. Every value we pull
-- out of an aura therefore goes through Plain(), which hands back nil rather than
-- something we are not allowed to compute with. nil means "cannot know right now"
-- and the numeric code paths stand down.
--
-- A secret *boolean* is the sharp edge: truth-testing one throws, because a
-- boolean's truthiness is its value. PlainBool() returns a true/false/nil
-- tri-state so a boolean from an aura can be branched on safely, where nil means
-- "not allowed to know".
--------------------------------------------------------------------------------

local issecretvalue = _G.issecretvalue
local issecrettable = _G.issecrettable

NAU.secretsExist = (issecretvalue ~= nil)

local function Plain(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
NAU.Plain = Plain

-- Separated from Plain because the caller has to know the difference between
-- "false" and "not allowed to know", and a bare Plain() would flatten both to nil
-- and read as false at the call site.
local function PlainBool(v)
    if v == nil then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v and true or false
end
NAU.PlainBool = PlainBool

-- A secret table throws on #, ipairs and pairs, not just on its contents. The
-- UNIT_AURA payload's addedAuras container is itself secret in combat on 12.x, so
-- anything we are about to iterate is checked before we walk it.
local function Walkable(t)
    if type(t) ~= "table" then return false end
    if issecrettable and issecrettable(t) then return false end
    if issecretvalue and issecretvalue(t) then return false end
    return true
end
NAU.Walkable = Walkable

-- Whether the client is currently withholding aura data. This is a mode, not a
-- constant: it turns on for combat, encounters, keystones and rated pvp, and off
-- again afterwards, so nothing may cache the answer.
function NAU.AurasAreSecret()
    if not C_Secrets then return false end
    local ok, secret = pcall(C_Secrets.ShouldAurasBeSecret)
    if not ok then return false end
    return secret and true or false
end

--------------------------------------------------------------------------------
-- Stack thresholds: "only show this spell at N stacks"
--
-- The Look tab once carried a "hide stacks below N" that could not work, and the
-- note where it used to live says why: the engine pushes the count straight into
-- the font string and the addon never sees a number, so there is nothing to
-- compare. That is still true OF THE DISPLAYED NUMBER.
--
-- It is not true of the count itself. Measured on live against Collapsing Star and
-- again against a Frost Mage's Icicles, mid-fight, `applications` comes back a plain
-- number through the by-id lookup. So a threshold is buildable - it just has to be
-- the addon deciding what to draw, rather than the engine being asked to blank a
-- region it owns.
--
-- Three rungs, most informative first:
--
--   applications                   a number. Compare it and be done.
--   GetAuraDataByAuraInstanceID    the same field by another door.
--   GetAuraApplicationDisplayCount EMPTY BELOW THE MINIMUM ASKED FOR, so asking with
--                                  min = N is itself the threshold test. No count is
--                                  compared, only "is this empty" - which answers for
--                                  some spells whose number is withheld.
--
-- When none of them answers the result is nil, meaning "not allowed to know", and
-- every caller treats that as SHOW. A threshold that hid an aura because the client
-- went quiet would be the same bug as the group that hid two ticking dots.
--
-- Deliberately NOT gated on AurasAreSecret() above, unlike the display's own
-- hide-when-empty read. That one bails because a nil from the lookup cannot be told
-- apart from a refused read; here secrecy is handled where it actually bites -
-- Plain() turns a withheld number into nil, which becomes "unknown", which shows.
-- Bailing early instead would switch the feature off for the whole of every
-- encounter, including for the spells the client is still answering about.
--------------------------------------------------------------------------------

-- A field off an aura table, or nil. Both steps can fail independently: indexing a
-- secret table can throw, and the value that comes back can itself be secret.
local function Field(t, key)
    local ok, v = pcall(function() return t[key] end)
    if not ok then return nil end
    return Plain(v)
end

-- The first of a spell's ids that has an aura on the unit. Asked across the whole
-- expansion for the same reason the engine's candidate filters are: the aura is often
-- registered under a different number from the ability, and asking about the wrong
-- one answers nil.
local function FindAura(unit, spellID)
    local UA = C_UnitAuras
    if not (UA and UA.GetUnitAuraBySpellID) then return nil end
    -- The expansion lives in Display.lua, which loads after this file and is absent
    -- from the test harness. One id is a worse question than all of them, but it is
    -- the same question the rest of the addon falls back to.
    local ids = (NAU.ExpandSpellIDs and NAU.ExpandSpellIDs({ spellID }))
                or { [spellID] = true }
    for id in pairs(ids) do
        local ok, aura = pcall(UA.GetUnitAuraBySpellID, unit, id)
        -- A secret table is safe to truth-test; it is the fields that are barred.
        if ok and aura then return aura end
    end
    return nil
end

-- true = at or above the threshold, false = definitely below it, nil = unknown.
function NAU.StacksAtLeast(unit, spellID, want)
    local UA = C_UnitAuras
    if not UA then return nil end

    local aura = FindAura(unit, spellID)
    -- Nothing up, or not allowed to look. Either way there is no count to judge, and
    -- the engine is the one deciding whether an absent aura draws.
    if not aura then return nil end

    local n = Field(aura, "applications")
    if type(n) == "number" then return n >= want end

    local instanceID = Field(aura, "auraInstanceID")
    if type(instanceID) ~= "number" then return nil end

    if UA.GetAuraDataByAuraInstanceID then
        local ok, data = pcall(UA.GetAuraDataByAuraInstanceID, unit, instanceID)
        if ok and data then
            local m = Field(data, "applications")
            if type(m) == "number" then return m >= want end
        end
    end

    if UA.GetAuraApplicationDisplayCount then
        -- The count AS A STRING, asked at the threshold we care about. Blank means
        -- "fewer than that", which is the whole test.
        local ok, str = pcall(UA.GetAuraApplicationDisplayCount, unit, instanceID, want, 9999)
        local plain = ok and Plain(str) or nil
        if type(plain) == "string" then return plain ~= "" end
    end

    return nil
end

-- Rung by rung, in words, for the probe.
--
-- "cannot know" is one answer covering five different failures, and they are not
-- equally bad: a withheld `applications` with a readable instance id still leaves the
-- display-count test, while a withheld instance id ends the chain outright. Which one
-- it is decides whether there is anything left to try, so the probe has to say.
--
-- Everything here is described, never compared, and every read goes through the same
-- Field() the real path uses - so what this prints is what the gate saw.
function NAU.StackRungs(unit, spellID, want)
    local UA = C_UnitAuras
    local out = {}
    local function say(s) out[#out + 1] = s end

    if not (UA and UA.GetUnitAuraBySpellID) then
        say("no by-id lookup on this client")
        return out
    end

    local aura = FindAura(unit, spellID)
    if not aura then
        say("no aura found for this spell on " .. tostring(unit)
            .. " (absent, or the lookup is refused)")
        return out
    end
    say("aura found")

    local raw = nil
    local okRaw = pcall(function() raw = aura.applications end)
    if not okRaw then
        say("applications: |cffdd5555indexing the aura threw|r - the table itself is secret")
    elseif raw == nil then
        say("applications: |cffffd479absent|r")
    elseif Plain(raw) == nil then
        say("applications: |cffdd5555withheld|r (secret)")
    else
        say("applications: |cff80ff80" .. tostring(raw) .. "|r")
    end

    local iid = Field(aura, "auraInstanceID")
    if iid == nil then
        local present = nil
        pcall(function() present = aura.auraInstanceID end)
        say("auraInstanceID: " .. ((present == nil) and "|cffffd479absent|r"
                                                     or "|cffdd5555withheld|r"))
        say("|cff888888the chain ends here - both remaining rungs need an instance id|r")
        return out
    end
    say("auraInstanceID: |cff80ff80" .. tostring(iid) .. "|r")

    if not UA.GetAuraDataByAuraInstanceID then
        say("GetAuraDataByAuraInstanceID: |cffffd479not on this client|r")
    else
        local ok, data = pcall(UA.GetAuraDataByAuraInstanceID, unit, iid)
        if not ok then
            say("GetAuraDataByAuraInstanceID: |cffdd5555threw|r")
        elseif not data then
            say("GetAuraDataByAuraInstanceID: |cffffd479returned nothing|r")
        else
            local m = Field(data, "applications")
            say("  its applications: " .. ((m == nil) and "|cffdd5555withheld or absent|r"
                                                       or ("|cff80ff80" .. tostring(m) .. "|r")))
        end
    end

    if not UA.GetAuraApplicationDisplayCount then
        say("GetAuraApplicationDisplayCount: |cffffd479not on this client|r")
    else
        local ok, str = pcall(UA.GetAuraApplicationDisplayCount, unit, iid, want, 9999)
        if not ok then
            say("GetAuraApplicationDisplayCount: |cffdd5555threw|r")
        else
            local plain = Plain(str)
            if plain == nil then
                say("GetAuraApplicationDisplayCount: |cffdd5555withheld|r (secret string)")
            else
                say("GetAuraApplicationDisplayCount(min=" .. want .. "): |cff80ff80\""
                    .. tostring(plain) .. "\"|r  (blank means under " .. want .. ")")
            end
        end
    end

    return out
end

-- The player's threshold for one spell, or 0 for "no threshold".
--
-- 1 is treated as no threshold rather than as a real minimum: every aura that is up
-- has at least one application, so "show at 1+" is what the group already does, and
-- keeping it as a live gate would mean three reads per spell per frame to answer a
-- question that cannot come back false.
function NAU.MinStacks(g, spellID)
    local t = g and g.spellStacks
    local n = t and tonumber(t[spellID])
    if not (n and n > 1) then return 0 end
    return math.floor(n)
end

-- Why each gated spell is or is not drawing, for /na stacks. "The icon is missing"
-- has three causes here - under the threshold, unreadable, or simply not up - and
-- they need different answers from the player.
NAU.gateReport = {}

-- The spell id a slot should point at this pass: the spell itself, or nil to park the
-- slot because the threshold is not met.
--
-- Parking is how it hides. We are not permitted to hide an engine button, but a slot
-- pointed at nothing holds nothing, and the engine only shows a button once an aura is
-- assigned to it - which is the same mechanism surplus slots already use. No alpha
-- trick, no SetShown on a frame the engine owns, and the position is still reserved,
-- so a gated spell leaves its gap rather than shuffling the row.
function NAU.GateSpell(g, spellID)
    local want = NAU.MinStacks(g, spellID)
    if want == 0 then return spellID end

    local enough = NAU.StacksAtLeast(g.unit or "player", spellID, want)
    local key = (g.name or "?") .. " / " .. tostring(spellID)
    if enough == false then
        NAU.gateReport[key] = "under " .. want .. ", parked"
        return nil
    end
    NAU.gateReport[key] = (enough == true) and ("at " .. want .. "+, showing")
                                           or  ("unknown - showing anyway (needs " .. want .. ")")
    return spellID
end

--------------------------------------------------------------------------------
-- Units and filters
--
-- Groups are described by Blizzard's filter tokens rather than by spell lists.
-- That is not a preference: under secrecy an aura's spellId and name are secret
-- and cannot be compared, so a list of spell IDs has nothing to match against in
-- a raid. The tokens are evaluated by the client, which is allowed to know.
--------------------------------------------------------------------------------

NAU.UNITS = {
    { key = "player", label = "Me"     },
    { key = "target", label = "Target" },
    { key = "focus",  label = "Focus"  },
    { key = "pet",    label = "Pet"    },
    { key = "boss1",  label = "Boss 1" },
    { key = "boss2",  label = "Boss 2" },
    { key = "boss3",  label = "Boss 3" },
    { key = "boss4",  label = "Boss 4" },
    { key = "boss5",  label = "Boss 5" },
}

-- The client's own filter vocabulary, taken from AuraUtil.AuraFilters in the
-- shipped 12.0.7 interface source. There are exactly thirteen and this is a
-- closed set: a token the client does not know is not ignored, it makes the whole
-- filter string useless, so nothing here may be invented.
--
-- Deliberately absent: MAW and INCLUDE_NAME_PLATE_ONLY are too situational to be
-- worth a row. IMPORTANT and STEALABLE are *not on this build* - IMPORTANT existed
-- in 12.0.1, was removed in 12.0.7, and returns in 12.1; STEALABLE was never a
-- filter at all. Both are easy to find in older documentation and neither works
-- here, which is exactly why they are called out rather than quietly omitted.
--
-- `negatable` marks the one token with a NOT_ partner. The `!TOKEN` negation
-- prefix that would make every token negatable is a 12.1 addition and does not
-- work on 12.0.7, so exclusion is offered only where Blizzard shipped the pair.
NAU.TOKENS = {
    { key = "CROWD_CONTROL",           label = "Crowd control",
      hint = "Stuns, roots, fears and the like." },
    { key = "BIG_DEFENSIVE",           label = "Major defensive",
      hint = "Personal cooldowns such as Shield Wall." },
    { key = "EXTERNAL_DEFENSIVE",      label = "External defensive",
      hint = "Defensives someone else put on the unit." },
    { key = "RAID_IN_COMBAT",          label = "Shows on raid frames",
      hint = "Combine with 'only auras I applied' to get your own HoTs." },
    { key = "RAID_PLAYER_DISPELLABLE", label = "Dispellable by me",
      hint = "Only auras your class can remove." },
    { key = "RAID",                    label = "Raid-relevant",
      hint = "What Blizzard's raid frames would consider worth showing." },
    { key = "CANCELABLE",              label = "Cancellable",
      hint = "Buffs you are allowed to click off.", negatable = true },
}

-- The negation partners the client ships. Only used for tokens marked negatable.
local NOT_TOKEN = {
    CANCELABLE = "NOT_CANCELABLE",
}
NAU.NOT_TOKEN = NOT_TOKEN

function NAU.TokenModes(entry)
    if entry.negatable then
        return { { key = "off",     label = "ignore"   },
                 { key = "require", label = "required" },
                 { key = "exclude", label = "excluded" } }
    end
    -- No NOT_ partner on this build, so "excluded" would be a control that cannot
    -- do anything, and a toggle that cannot do anything is worse than no toggle.
    return { { key = "off",     label = "ignore"   },
             { key = "require", label = "required" } }
end

NAU.GROWTH = {
    { key = "RIGHT", label = "Right" },
    { key = "LEFT",  label = "Left"  },
    { key = "UP",    label = "Up"    },
    { key = "DOWN",  label = "Down"  },
}

--------------------------------------------------------------------------------
-- Load conditions
--
-- WHEN a group is active, as opposed to WHAT it shows. Those are different
-- questions and they belong on different tabs; having the spec filter sat in the
-- middle of "What to show" is what made that tab hard to read.
--
-- Split in two, because the client forces the split. Building a group means
-- creating AuraContainer slots and that is refused during a fight, so anything
-- that can flip MID-combat cannot decide whether a group is built - only whether
-- one that already exists is on screen.
--
--   structural   class, spec, group type, content, difficulty
--                changes only at a boundary you are out of combat for. Decides
--                whether the frame and its unit registrations exist at all.
--
--   live         in combat, in a boss fight, alive, mounted
--                flips mid-fight. Shows and hides a group that is already built.
--
-- Nothing is stored unless it is set. An empty set means "any" and a nil tristate
-- means "ignore", so a group made before any of this existed loads exactly as it
-- always did.
--------------------------------------------------------------------------------

-- Every live condition says its own two answers in full.
--
-- These were a shared ignore/yes/no, and "In combat: no" is not a sentence anybody
-- can read confidently - no what? Not in combat, or do not check? The row label and
-- the value have to make one statement together, and the only way to guarantee that
-- is for each condition to carry its own wording.
--
-- Kept as a fallback for any condition that forgets to supply its own.
NAU.TRISTATE = {
    { key = "any", label = "Ignore" },
    { key = "yes", label = "Only when true"  },
    { key = "no",  label = "Only when false" },
}

-- The live half. `test` runs on every group update, so each is one cheap client
-- call and none of them allocate.
NAU.LIVE = {
    { key = "combat", label = "Combat",
      test = function() return InCombatLockdown() and true or false end,
      choices = { { key = "any", label = "Ignore" },
                  { key = "yes", label = "Only in combat"     },
                  { key = "no",  label = "Only out of combat" } } },

    { key = "encounter", label = "Boss fight",
      test = function() return NAU.inEncounter == true end,
      hint = "A real boss, not any pull - the game says when one starts and ends.",
      choices = { { key = "any", label = "Ignore" },
                  { key = "yes", label = "Only during a boss fight" },
                  { key = "no",  label = "Only outside a boss fight" } } },

    { key = "alive", label = "Alive",
      test = function() return not UnitIsDeadOrGhost("player") end,
      choices = { { key = "any", label = "Ignore" },
                  { key = "yes", label = "Only while alive" },
                  { key = "no",  label = "Only while dead"  } } },

    { key = "mounted", label = "Mounted",
      test = function() return IsMounted() and true or false end,
      choices = { { key = "any", label = "Ignore" },
                  { key = "yes", label = "Only while mounted"     },
                  { key = "no",  label = "Only while not mounted" } } },
}

NAU.GROUPTYPES = {
    { key = "solo",  label = "Solo"  },
    { key = "party", label = "Party" },
    { key = "raid",  label = "Raid"  },
}

-- Keys are exactly what IsInInstance() returns as its second value, so the test is
-- a table lookup on the client's own answer rather than a translation of it.
NAU.CONTENT = {
    { key = "none",     label = "Open world"   },
    { key = "party",    label = "Dungeon"      },
    { key = "raid",     label = "Raid"         },
    { key = "scenario", label = "Scenario"     },
    { key = "pvp",      label = "Battleground" },
    { key = "arena",    label = "Arena"        },
}

NAU.DIFFICULTIES = {
    { key = "lfr",         label = "Raid Finder" },
    { key = "normal",      label = "Normal"      },
    { key = "heroic",      label = "Heroic"      },
    { key = "mythic",      label = "Mythic"      },
    { key = "mythicplus",  label = "Mythic+"     },
    { key = "timewalking", label = "Timewalking" },
}

-- GetInstanceInfo's third return, bucketed. Spelled out rather than derived from
-- GetDifficultyInfo's isHeroic/displayMythic flags, because those cannot separate
-- Raid Finder from Normal and cannot see a keystone at all - and because a table
-- somebody can read and check against a wiki is worth more here than cleverness.
local DIFF_BUCKET = {
    [1]  = "normal",      -- dungeon normal
    [2]  = "heroic",      -- dungeon heroic
    [23] = "mythic",      -- dungeon mythic
    [8]  = "mythicplus",  -- keystone
    [14] = "normal",      -- raid normal
    [15] = "heroic",      -- raid heroic
    [16] = "mythic",      -- raid mythic
    [17] = "lfr",         -- raid finder
    [7]  = "lfr",         -- legacy raid finder
    [24] = "timewalking", -- dungeon
    [33] = "timewalking", -- raid
}

function NAU.GroupType()
    if IsInRaid() then return "raid" end
    if IsInGroup() then return "party" end
    return "solo"
end

function NAU.ContentType()
    local _, kind = IsInInstance()
    return kind or "none"
end

-- nil out in the world, where no difficulty applies. A group filtered by difficulty
-- is therefore not loaded outside an instance, which is the answer people mean.
function NAU.DifficultyBucket()
    local _, _, difficultyID = GetInstanceInfo()
    return difficultyID and DIFF_BUCKET[difficultyID] or nil
end

-- Where a piece of text sits on a button. "auto" defers to whatever the display mode
-- already does, which is what every group had before this was settable.
NAU.TEXT_ANCHORS = {
    { key = "auto",        label = "Automatic"    },
    { key = "CENTER",      label = "Centre"       },
    { key = "TOP",         label = "Top"          },
    { key = "BOTTOM",      label = "Bottom"       },
    { key = "LEFT",        label = "Left"         },
    { key = "RIGHT",       label = "Right"        },
    { key = "TOPLEFT",     label = "Top left"     },
    { key = "TOPRIGHT",    label = "Top right"    },
    { key = "BOTTOMLEFT",  label = "Bottom left"  },
    { key = "BOTTOMRIGHT", label = "Bottom right" },
}

-- Every class's specialisations, and which class each spec belongs to.
--
-- Read from the client's own class list rather than from whoever is logged in.
-- Settings are shared across characters, so "Holy priest" has to be selectable while
-- you are standing on a paladin. The old spec filter used GetSpecializationInfo,
-- which only ever answers for the current character - so a group set up on another
-- class showed no ticks at all, read as "loads on no specs", and could not be
-- corrected from here even once you knew what it meant.
--
-- Built once on first use, never at file scope: this runs before the client has
-- necessarily finished handing out class data.
local classSpecs, specClass

local function BuildSpecMap()
    if classSpecs then return end
    classSpecs, specClass = {}, {}

    local classCount = GetNumClasses and GetNumClasses() or 0
    for i = 1, classCount do
        -- Every read is guarded. A class whose spec list cannot be read drops out of
        -- the map and its row simply does not expand, which is a far better failure
        -- than an error thrown while somebody opens a dropdown.
        pcall(function()
            local _, classFile, classID = GetClassInfo(i)
            if not (classFile and classID) then return end

            -- The count lives on C_SpecializationInfo now. The old global still exists
            -- as a deprecated shim and is deliberately NOT used as the fallback: it
            -- would be dead code on every client this addon supports, and the only
            -- thing it would reliably do is put a deprecation warning in the checker.
            --
            -- If the count cannot be had, the specs are walked until one does not
            -- answer. Capped so a client that answers forever cannot spin - the cap is
            -- a termination guard, not a claim about how many specs a class has.
            local n
            if C_SpecializationInfo and C_SpecializationInfo.GetNumSpecializationsForClassID then
                n = C_SpecializationInfo.GetNumSpecializationsForClassID(classID)
            end

            local list = {}
            for index = 1, (n or 10) do
                local specID, specName = GetSpecializationInfoForClassID(classID, index)
                -- Zero is this API's "no answer", not a spec id.
                if not (specID and specID ~= 0) then
                    if not n then break end
                else
                    list[#list + 1] = { id = specID, name = specName or ("Spec " .. index) }
                    specClass[specID] = classFile
                end
            end
            classSpecs[classFile] = list
        end)
    end
end

function NAU.SpecsForClass(classFile)
    BuildSpecMap()
    return classFile and classSpecs[classFile] or {}
end

function NAU.ClassOfSpec(specID)
    BuildSpecMap()
    return specID and specClass[specID] or nil
end

-- The point diagonally across the frame from each one, which is what turns a
-- placement inside the icon into the same placement just outside it.
local OPPOSITE_POINT = {
    TOP = "BOTTOM", BOTTOM = "TOP", LEFT = "RIGHT", RIGHT = "LEFT",
    TOPLEFT = "BOTTOMRIGHT", TOPRIGHT = "BOTTOMLEFT",
    BOTTOMLEFT = "TOPRIGHT", BOTTOMRIGHT = "TOPLEFT",
    -- Deliberately absent: CENTER. There is no outside of the middle, so a group
    -- set to Centre and Outside stays inside rather than being silently moved
    -- somewhere nobody asked for.
}

-- Places a font string, or leaves it where the mode put it.
--
-- INSIDE anchors to the SAME point on the button as the text's own, so "Top right"
-- means the text's top-right corner sits on the button's top-right corner and the
-- offsets push it from there. Anything else needs the reader to hold two anchors in
-- their head at once to predict where a number will land.
--
-- OUTSIDE anchors the text's OPPOSITE corner to that same point, which pushes the
-- whole string clear of the icon in the direction it was already leaning: "Top" puts
-- the text's bottom edge on the icon's top edge, so it sits above and touching. The
-- offsets then work exactly as they do inside.
function NAU.PlaceText(fs, owner, anchor, x, y, outside)
    if not fs or not anchor or anchor == "auto" then return false end
    local selfPoint = anchor
    if outside and OPPOSITE_POINT[anchor] then selfPoint = OPPOSITE_POINT[anchor] end
    fs:ClearAllPoints()
    fs:SetPoint(selfPoint, owner, anchor, x or 0, y or 0)
    -- Cleared because the automatic placements span the button with two anchors, and
    -- a leftover width from one of those would clip a centred number.
    fs:SetJustifyH(anchor:find("LEFT") and "LEFT" or anchor:find("RIGHT") and "RIGHT" or "CENTER")
    return true
end

NAU.OUTLINES = { "NONE", "OUTLINE", "THICKOUTLINE" }

NAU.SPELL_MODES = {
    -- "Off" described what the SPELL LIST was doing and left the reader to work out
    -- what was deciding instead. Naming the thing that actually decides is the whole
    -- answer to "where do categories belong": they belong to this mode, and this mode
    -- is the only one that uses them.
    { key = "off",     label = "Categories decide" },
    { key = "only",    label = "Only these"  },
    { key = "exclude", label = "All but these" },
    -- The inverse of the other three: an icon for every listed spell that is NOT on
    -- the unit, disappearing as each one lands. A dot reminder rather than a tracker.
    { key = "missing", label = "Always show these" },
}

--------------------------------------------------------------------------------
-- Display modes
--------------------------------------------------------------------------------

-- THE PROGRESS BAR IS PARKED, NOT DELETED.
--
-- It is off the list rather than out of the addon: the drawing, the drain binding and
-- its width, height and colour are all still here and still work. What it does not
-- have is a way to be chosen, and `bar` is normalised away wherever it can arrive -
-- SetDisplay, DisplayMode and the login migration - so nothing reaches those paths.
--
-- Parked because it was the least finished of the three and this release is about
-- getting the other two right. Bringing it back is this entry plus the two lines in
-- DisplayMode and SetDisplay; anybody's bar settings are still on disk and untouched.
NAU.DISPLAY_MODES = {
    { key = "icon", label = "Icon",
      hint = "The spell's icon, with its swipe, timer and stacks." },
    { key = "text", label = "Text",
      hint = "A line of words that appears when the aura does." },
}

-- The one place the exclusivity lives.
--
-- A bar replaces the icon and text rather than joining them, and something must
-- always be drawn - an aura with every mode off is a group that loads, watches its
-- unit, and shows nothing, which is indistinguishable from a bug.
--
-- Enforced here rather than in the checkboxes so that a profile string, an older
-- saved variable or a copied group cannot arrive in a state the UI would refuse.
-- ONE mode at a time.
--
-- Icon and text used to combine, drawing a square icon with the name beside it. It
-- never looked right and it never worked right either: it needed its own geometry
-- everywhere - a name inset by the icon's width, a timer reserved a strip on the
-- right, a swipe sized to the icon rather than the element - and every one of those
-- was a branch that only that combination took, which is where a run of layout bugs
-- came from.
--
-- Still enforced HERE rather than by the control, because a profile string or a saved
-- variable written by an older version can arrive in a state the control would not
-- have allowed, and the rule has to hold for those too.
function NAU.SetDisplay(g, key, on)
    if not g then return end
    if on == false then
        -- Nothing to turn off any more: something must always be drawn, or the group
        -- loads, watches its unit and shows nothing, which is indistinguishable from
        -- a bug. Kept because callers used to pass false and old profiles still can.
        key = "icon"
    end
    -- "bar" included deliberately: it is parked, so anything asking for one is
    -- given an icon rather than a mode with no way to configure it.
    if key ~= "icon" and key ~= "text" then key = "icon" end
    g.display = { icon = key == "icon", text = key == "text", bar = false }
end

function NAU.DisplayMode(g)
    local d = g and g.display
    if not d then return "icon" end
    -- Parked: anything still marked as a bar reads as an icon, which is exactly what
    -- the login migration turns it into. They have to agree for every combination or a
    -- profile imported mid-session draws one thing and the next login draws another.
    if d.bar then return "icon" end
    return d.text and not d.icon and "text" or "icon"
end

-- The element size for how this aura is drawn. One answer, used by the layout, the
-- group frame's own size and the preview - they were three separate guesses at
-- g.size, which is only the right answer for icons.
function NAU.ElementSize(g)
    local mode = NAU.DisplayMode(g)
    if mode == "bar" then
        return g.barWidth or 180, g.barHeight or 18
    elseif mode == "text" then
        -- Built entirely from the text SIZE. There is no width or height setting any
        -- more: they sized the box, and a bigger box is just the same text with more
        -- space around it, because a font string cannot be stretched.
        --
        -- The name's own size, not the group's shared one - the name is the only thing
        -- this element draws, and at 200pt a box built from the 12pt default would be
        -- a sliver with the words spilling out of it.
        local size = NAU.EffectiveSize(g, "name")
        -- Wide enough that a call-out is not sitting in a box narrower than itself.
        -- Nothing measures the words: the name is usually handed over by the engine and
        -- measuring it is measuring a secret, which 12.1 refuses.
        return math.max(160, size * 8), size + 8
    end
    -- An icon is square. The "icon with the name beside it" case is gone with the
    -- combination that produced it.
    return g.size or 36, g.size or 36
end

-- Whether the cooldown sweep belongs on this aura at all.
--
-- It sweeps across an ICON. On a progress bar the drain IS the sweep, and running
-- both is two answers to one question drawn on top of each other. On TEXT there is
-- nothing for it to sweep over, so it draws a dark wedge across the words - a wide
-- black rectangle with a diagonal edge, which is exactly what it did.
--
-- One function because FOUR places decide this - the sample painter, the cooldown
-- painter, the item painter and the live binding - and a sweep suppressed in three of
-- them reads as a bug in the fourth rather than as a rule that half applies. The
-- binding path had it right from the start; the three painters each asked only
-- "is the swipe switched on", which is true in every mode.
-- NAU.FitTextBox lived here and is gone, along with the text width and height it
-- served. It scaled a caption to fill a box the user sized.
--
-- The box was never what anybody was trying to change. A FontString scales UNIFORMLY
-- and only uniformly - SetTextHeight sets its size, SetTextScale multiplies it, and
-- there is no way to stretch glyphs wide-and-short - so two numbers could not do what
-- two numbers appeared to promise, and what they actually did (more empty space around
-- the same text) read as broken. Size is the honest control and is now the only one.

-- Text on its own: no icon, no bar.
function NAU.TextOnly(g)
    return NAU.DisplayMode(g) == "text"
end

-- Whether the countdown and the stack count belong on this aura at all.
--
-- Text on its own is a line of words that appears when something is true - a call-out,
-- not a tracker. A countdown and a stack count beside it are two more things crowded
-- into a box that exists to hold one line, and together with the swipe they were what
-- made a text aura read as an icon's label rather than as text.
--
-- Not a setting. "Text with a timer on it" is an icon aura with the icon switched
-- off, and the way to get that is to turn the icon on.
function NAU.WantsNumbers(g)
    return not NAU.TextOnly(g)
end

function NAU.WantsSwipe(g)
    if not g or not g.showSwipe then return false end
    return NAU.DisplayMode(g) == "icon"
end

--------------------------------------------------------------------------------
-- Aura kinds
--------------------------------------------------------------------------------

NAU.KINDS = {
    { key = "HARMFUL", label = "Debuffs" },
    { key = "HELPFUL", label = "Buffs"   },
}

--------------------------------------------------------------------------------
-- Cooldowns
--
-- Tracking "can I press Intercession, and if not how long" is not an aura question -
-- nothing is on anybody - so it is a different thing to watch rather than another
-- unit to watch it on.
--
-- What 12.1 will and will not answer, measured rather than assumed:
--
--   C_Spell.GetSpellCooldown(id)          isActive and isOnGCD are NeverSecret, so
--                                         "is it ready" works in an encounter.
--                                         startTime and duration are NOT, and come
--                                         back nil in combat.
--   C_Spell.GetSpellCooldownDuration(id)  a duration OBJECT, which goes straight into
--                                         Cooldown:SetCooldownFromDurationObject and
--                                         animates itself. Nothing in Lua ever learns
--                                         the number, which is why the swipe works in
--                                         combat when reading the seconds does not.
--
-- So the sweep is exact and always available, and a printed countdown is not. That
-- shapes the display: the swipe is the answer, and the timer text is a bonus that
-- goes blank mid-fight.
--------------------------------------------------------------------------------

-- "Only while replaced" is the odd one out and the most useful of the four.
--
-- Some procs are not buffs. A Trickster rogue stacking Escalating Blade gets no aura
-- saying "Coup de Grace is ready" - at four stacks the finisher is simply REPLACED, and
-- the only sign is that the button on the bar is a different spell. Tracking the
-- stacking buff instead does not work: its count is withheld in combat on live, so a
-- stack threshold stands down exactly when the fight starts.
--
-- An override is not aura data. GetOverrideSpell is plain, never secret, and answers in
-- combat, so "my finisher is currently something else" is one of the most reliable
-- things this addon can ask - and it is the real signal behind a whole family of hero
-- talents that read as procs but are implemented as replacements.
NAU.CD_SHOW = {
    { key = "always",   label = "Always" },
    { key = "ready",    label = "Only when ready" },
    { key = "cooling",  label = "Only while on cooldown" },
    { key = "replaced", label = "Only while replaced by another spell" },
}

--------------------------------------------------------------------------------
-- Items
--
-- Trinkets and consumables are the same question as a spell cooldown wearing
-- different clothes: is it ready, how long until it is, and - the part a spell never
-- has - how many are left.
--
-- Two things are tracked by different means and it matters which:
--
--   an ITEM ID      a specific thing. A potion, a healthstone, a trinket you name.
--                   Counted in your bags.
--   a TRINKET SLOT  whatever happens to be equipped there. Written as "trinket1" or
--                   "trinket2", because tracking a trinket by id means re-adding it
--                   every time you change gear, which is not what anybody wants.
--------------------------------------------------------------------------------

-- The two equipment slots, by their inventory ids.
local TRINKET_SLOT = { trinket1 = 13, trinket2 = 14 }

NAU.TRINKET_ENTRIES = {
    { key = "trinket1", label = "Equipped trinket 1" },
    { key = "trinket2", label = "Equipped trinket 2" },
}

-- Turn a list entry into the item id it currently stands for.
--
-- A number is itself. A slot name is whatever is in that slot right now, which is nil
-- when the slot is empty - and an empty slot draws nothing rather than a blank icon.
function NAU.ResolveItem(entry)
    local slot = TRINKET_SLOT[entry]
    if slot then
        local ok, id = pcall(GetInventoryItemID, "player", slot)
        return ok and id or nil
    end
    return tonumber(entry)
end

function NAU.ItemIcon(itemID)
    local I = C_Item
    if I and I.GetItemIconByID then
        local ok, icon = pcall(I.GetItemIconByID, itemID)
        if ok and icon then return icon end
    end
    return nil
end

function NAU.ItemName(itemID)
    local I = C_Item
    if I and I.GetItemNameByID then
        local ok, name = pcall(I.GetItemNameByID, itemID)
        if ok and name then return name end
    end
    return nil
end

-- How many are in your bags.
--
-- nil for anything that is not a countable thing - an equipped trinket is not "1 in
-- your bags" and drawing a number on it would be nonsense.
function NAU.ItemCount(itemID)
    local I = C_Item
    if not (I and I.GetItemCount) then return nil end
    local ok, n = pcall(I.GetItemCount, itemID)
    if not ok then return nil end
    return NAU.Plain(n)
end

-- start, duration for an item, or nil where the client will not say.
--
-- An equipped trinket is asked about by SLOT and a bag item by id: the two go through
-- different calls, and asking about a trinket by its id answers for the copy in your
-- bags, which is usually no copy at all.
function NAU.ItemCooldown(entry, itemID)
    local slot = TRINKET_SLOT[entry]
    if slot then
        local r = { pcall(GetInventoryItemCooldown, "player", slot) }
        if r[1] then return NAU.Plain(r[2]), NAU.Plain(r[3]) end
        return nil
    end
    local I = C_Item
    if I and I.GetItemCooldown and itemID then
        local r = { pcall(I.GetItemCooldown, itemID) }
        if r[1] then return NAU.Plain(r[2]), NAU.Plain(r[3]) end
    end
    return nil
end

-- Everything in your bags that is worth offering as a thing to track.
--
-- Consumables only. A bag full of quest items, reagents and gear would bury the four
-- potions somebody is actually looking for, and the count is the point of this mode.
function NAU.BagItems()
    local seen, out = {}, {}
    local C = C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out end

    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local slots = C.GetContainerNumSlots(bag) or 0
        for slot = 1, slots do
            local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
            local itemID = ok and info and info.itemID
            if itemID and not seen[itemID] then
                seen[itemID] = true
                -- classID 0 is consumable. Taken from GetItemInfoInstant, which
                -- answers from the client's own data and never has to wait on the
                -- server - unlike GetItemInfo, which returns nothing for an item it
                -- has not cached and would silently drop half the bag.
                local okI, _, _, _, _, icon, classID = pcall(C_Item.GetItemInfoInstant, itemID)
                if okI and classID == 0 then
                    out[#out + 1] = {
                        itemID = itemID,
                        name   = NAU.ItemName(itemID) or ("Item " .. itemID),
                        icon   = icon,
                        count  = NAU.ItemCount(itemID),
                    }
                end
            end
        end
    end
    table.sort(out, function(a, b) return (a.name or "") < (b.name or "") end)
    return out
end

-- The spell this one has become, right now.
--
-- Abilities replace each other constantly: Judgment turns into Hammer of Wrath under
-- Avenging Wrath, Shadowfury into something else on a talent, and half a dozen
-- specs' rotations are built on it. The replacement is a DIFFERENT SPELL ID with its
-- own cooldown, so a tracker holding the original id asks about a spell that is not
-- on your bars and gets an answer about nothing.
--
-- That is the whole of the "it tracks fine until Avenging Wrath and then dies" bug:
-- the id was right and had simply stopped being the one in play.
--
-- NEVER cached. Which spell you are holding changes with a buff, a talent, a form -
-- it is the most volatile thing here, and a cached answer would break in exactly the
-- moment it exists to handle.
function NAU.LiveSpellID(spellID)
    local S = C_Spell
    if not (S and S.GetOverrideSpell) then return spellID end
    local ok, id = pcall(S.GetOverrideSpell, spellID)
    if ok and id and id ~= 0 then return id end
    return spellID
end

-- Whether the character actually has this spell.
--
-- IsSpellKnownOrInSpellBook rather than IsSpellKnown: it covers an ability granted
-- temporarily (not in the book) and one a talent has transformed (not "known" under
-- the id you are holding), and both of those are exactly the spells people track.
function NAU.SpellIsKnown(spellID)
    local B = C_SpellBook
    if B and B.IsSpellKnownOrInSpellBook then
        local ok, known = pcall(B.IsSpellKnownOrInSpellBook, spellID,
                                Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player, true)
        if ok then return known and true or false end
    end
    -- IsPlayerSpell is the one deprecated global that takes a single argument; its
    -- neighbours take (spellID, isPet) and calling those with one argument silently
    -- works, which is how a wrong signature survives review.
    if IsPlayerSpell then
        local ok, known = pcall(IsPlayerSpell, spellID)
        if ok then return known and true or false end
    end
    return true      -- no way to ask: show it rather than hide something real
end

-- true / false / nil, where nil means "not allowed to know right now".
--
-- Handles BOTH shapes GetSpellCooldown has had, because which one this client returns
-- is not something to take on faith. The modern one is a table with isActive and
-- isOnGCD; the older one is four plain returns, start / duration / enabled / modRate.
-- Reading the table shape from a client that returns the old one produced "ready"
-- for everything, forever - which looks exactly like the feature not being wired up.
--
-- The global cooldown is NOT "on cooldown". Every spell is briefly unavailable after
-- any cast, and a tracker that greys out your whole row for a second and a half every
-- global is unusable.
function NAU.SpellIsReady(spellID)
    local S = C_Spell
    if not (S and S.GetSpellCooldown) then return nil end
    -- Captured as a list because pcall passes through however many values the call
    -- makes, and the annotations say one while older clients returned four. Writing
    -- it as `local ok, a, b = pcall(...)` is correct Lua and reads as a mistake.
    local r = { pcall(S.GetSpellCooldown, spellID) }
    if not r[1] then return nil end
    local a, b = r[2], r[3]

    if type(a) == "table" then
        local active = NAU.PlainBool(a.isActive)
        local gcd    = NAU.PlainBool(a.isOnGCD)
        if active ~= nil then
            if active and gcd then return true end   -- only the global: still ready
            return not active
        end
        -- No readable flag, so try the numbers. They are withheld in combat, which is
        -- why they are the fallback and not the answer.
        local start, dur = NAU.Plain(a.startTime), NAU.Plain(a.duration)
        if start and dur then return not (start > 0 and dur > 1.5) end
        return nil
    end

    -- start, duration, ... - a duration at or under the global is the global.
    local start, dur = NAU.Plain(a), NAU.Plain(b)
    if start and dur then return not (start > 0 and dur > 1.5) end
    return nil
end

-- The remaining time on a cooldown, as a plain number, or nil.
--
-- nil is the normal answer during an encounter: startTime and duration are withheld
-- there, which is the whole reason the swipe is driven by an object instead. Callers
-- must treat nil as "cannot know" and not as "ready".
function NAU.SpellCooldownLeft(spellID)
    local S = C_Spell
    if not (S and S.GetSpellCooldown) then return nil end
    local r = { pcall(S.GetSpellCooldown, spellID) }
    if not r[1] then return nil end

    local a, b = r[2], r[3]
    local start, dur
    if type(a) == "table" then start, dur = NAU.Plain(a.startTime), NAU.Plain(a.duration)
    else                       start, dur = NAU.Plain(a), NAU.Plain(b) end
    if not (start and dur) or start <= 0 or dur <= 1.5 then return nil end

    local left = (start + dur) - GetTime()
    return left > 0 and left or nil
end

-- How long the cooldown is in total, for anything drawing a proportion rather than a
-- countdown. nil under the same conditions as SpellCooldownLeft.
function NAU.SpellCooldownTotal(spellID)
    local S = C_Spell
    if not (S and S.GetSpellCooldown) then return nil end
    local r = { pcall(S.GetSpellCooldown, spellID) }
    if not r[1] then return nil end
    local a, b = r[2], r[3]
    local dur = (type(a) == "table") and NAU.Plain(a.duration) or NAU.Plain(b)
    if not dur or dur <= 1.5 then return nil end
    return dur
end

-- Whether a spell has charges at all, learned while the numbers are readable.
--
-- maxCharges > 1 is a COMPARISON, and comparing a secret throws - so the question is
-- answered out of combat and remembered. A spell does not gain or lose charges
-- mid-fight, so a cached answer is not a stale one.
local spellHasCharges = {}

-- The current charge count, AS THE CLIENT GAVE IT, secret or not.
--
-- This is the whole trick and it is easy to miss. A secret number may be handed to a
-- display sink - FontString:SetText - and the widget draws it. What it may not be is
-- measured, compared, concatenated or run through string.format. So the value is
-- passed through untouched and never inspected, and the count shows up in combat.
--
-- Getting this wrong is what made charges look impossible: the first version ran the
-- value through Plain(), which turns a secret into nil, and then drew the nil. The
-- data was there the whole time and the addon was throwing it away.
--
-- BigWigs reads battle-res charges with plain arithmetic and comparisons, which is
-- proof that Rebirth's charges are NOT secret - Blizzard exposes that one on purpose.
-- Your own spells are a different matter, measured as secret in an encounter, which
-- is exactly why this hands the value over rather than reading it.
function NAU.SpellChargeValue(spellID)
    local S = C_Spell
    if not (S and S.GetSpellCharges) then return nil end
    local ok, info = pcall(S.GetSpellCharges, spellID)

    -- A FAILED read is "cannot know right now" and must never be written to the
    -- cache.
    --
    -- It used to record `false` here, and that was the bug behind "the stacks show
    -- and then stop": one transient nil - the call not answering for a moment, or
    -- answering differently the instant a fight starts - marked the spell as having
    -- no charges FOREVER, and every later frame returned early on the cached answer.
    -- The count vanished and could only come back with a reload.
    --
    -- Blanking for one frame is nothing. Poisoning the answer for the session is the
    -- kind of failure that gets reported as "it bugs out".
    if not ok or type(info) ~= "table" then return nil end

    -- The cache is written ONLY from a readable maxCharges. That is the one value
    -- that genuinely answers "does this spell have charges at all", and it is a
    -- property of the spell rather than of this moment - so once known it is right.
    local max = NAU.Plain(info.maxCharges)
    if max then spellHasCharges[spellID] = (max > 1) end

    -- Known to have none: nothing to draw. Not yet known: draw it, because hiding
    -- something real is worse than briefly drawing something that turns out to be a
    -- lone charge.
    if spellHasCharges[spellID] == false then return nil end

    return info.currentCharges
end

-- Charges, which are what "stacks" means for a spell.
--
-- Two charges of Intercession is the same shape of information as two stacks of a
-- buff, and it belongs in the same place on the icon. Returns nil for a spell that
-- has no charges at all, so a plain cooldown draws nothing rather than "1".
function NAU.SpellChargeCount(spellID)
    local S = C_Spell
    if not (S and S.GetSpellCharges) then return nil end
    local ok, info = pcall(S.GetSpellCharges, spellID)
    if not ok or type(info) ~= "table" then return nil end
    local max = NAU.Plain(info.maxCharges)
    if not max or max < 2 then return nil end
    return NAU.Plain(info.currentCharges), max
end

-- Will the Cooldown widget draw its own countdown if asked?
--
-- SetHideCountdownNumbers(false) is a request, not a guarantee: the game's
-- "Show cooldown numbers" setting gates it, and with that off the widget draws
-- nothing however politely we ask. Asked here so the display can pick one renderer
-- and stay with it, rather than discovering the answer per frame.
--
-- Read fresh each time rather than cached at login: somebody can change the setting,
-- and it is one CVar read. What it must never do is CHANGE mid-fight, and it cannot.
function NAU.WidgetCountdownAvailable()
    if not GetCVarBool then return false end
    local ok, on = pcall(GetCVarBool, "countdownForCooldowns")
    return ok and on and true or false
end

-- Seconds as something short enough to sit on an icon.
function NAU.FormatSeconds(left)
    if left >= 3600 then return ("%dh"):format(left / 3600 + 0.5) end
    if left >= 60   then return ("%dm"):format(left / 60 + 0.5) end
    if left >= 10   then return ("%d"):format(left + 0.5) end
    return ("%.1f"):format(left)
end

--------------------------------------------------------------------------------
-- "I cannot press this"
--
-- On cooldown is only one of the reasons. Final Verdict with no Holy Power is not on
-- cooldown - it is simply not castable - and a tracker that only knows about
-- cooldowns shows it lit and ready when it is neither.
--
-- C_Spell.IsSpellUsable answers that, and returns BOOLEANS, which is the awkward
-- part: a secret boolean may not even be truth-tested, because a boolean's
-- truthiness is its value. So this never branches on the answer. It hands it to
-- SetVertexColorFromBoolean, a display sink that takes a secret and picks one of two
-- colours inside the widget - the same trick as the duration object, for a different
-- shape of value.
--
-- Which means the dim works in combat, where reading the boolean would not.
--------------------------------------------------------------------------------

local USABLE_COLOR   = CreateColor and CreateColor(1, 1, 1, 1)
local UNUSABLE_COLOR = CreateColor and CreateColor(0.45, 0.45, 0.55, 1)

-- Tints a texture by whether its spell can be cast right now.
--
-- Deliberately a TINT and not desaturation, because desaturation is already saying
-- "on cooldown". Two different reasons you cannot press something want two different
-- looks, or the display has told you nothing you did not know.
function NAU.ApplyUsableTint(tex, spellID)
    if not (tex and C_Spell and C_Spell.IsSpellUsable) then return end
    local ok, usable = pcall(C_Spell.IsSpellUsable, spellID)
    if not ok then return end

    -- The sink first: it takes the boolean whether or not the client is willing to
    -- tell us what it is.
    if tex.SetVertexColorFromBoolean and USABLE_COLOR then
        if pcall(tex.SetVertexColorFromBoolean, tex, usable, USABLE_COLOR, UNUSABLE_COLOR) then
            return
        end
    end

    -- No sink on this build. PlainBool gives a tri-state, and nil - "not allowed to
    -- know" - leaves the icon alone rather than guessing at dim.
    local plain = NAU.PlainBool(usable)
    if plain == nil then return end
    if plain then tex:SetVertexColor(1, 1, 1, 1)
    else          tex:SetVertexColor(0.45, 0.45, 0.55, 1) end
end

-- The same for an item, which has its own usable call.
function NAU.ApplyItemUsableTint(tex, itemID)
    local I = C_Item
    if not (tex and I and I.IsUsableItem) then return end
    local ok, usable = pcall(I.IsUsableItem, itemID)
    if not ok then return end
    if tex.SetVertexColorFromBoolean and USABLE_COLOR then
        if pcall(tex.SetVertexColorFromBoolean, tex, usable, USABLE_COLOR, UNUSABLE_COLOR) then
            return
        end
    end
    local plain = NAU.PlainBool(usable)
    if plain == nil then return end
    if plain then tex:SetVertexColor(1, 1, 1, 1)
    else          tex:SetVertexColor(0.45, 0.45, 0.55, 1) end
end

-- Drive a Cooldown widget from whatever this client will give us.
--
-- Preferred: the duration OBJECT, which the widget animates itself and which is the
-- only path that works during an encounter - nothing in Lua learns the number.
-- Fallback: plain start and duration, which are readable out of combat.
--
-- Returns true if the swipe was set, so the caller can hide a Cooldown it could not
-- drive rather than leave a stale sweep on screen.
function NAU.ApplySpellCooldown(cd, spellID)
    local S = C_Spell
    if not S then return false end

    if cd.SetCooldownFromDurationObject then
        -- The base cooldown first, then the RECHARGE.
        --
        -- A spell with charges usually has no cooldown running at all while it still
        -- has one spare - what is ticking is the recharge - so asking only about the
        -- cooldown leaves a charge spell showing no sweep for most of its life.
        -- GetSpellChargeDuration is the object for that, and like the other one the
        -- widget animates it without anything in Lua reading a number.
        for _, get in ipairs({ S.GetSpellCooldownDuration, S.GetSpellChargeDuration }) do
            if get then
                local okD, dur = pcall(get, spellID)
                if okD and dur then
                    local okS = pcall(cd.SetCooldownFromDurationObject, cd, dur)
                    if okS then return true end
                end
            end
        end
    end

    if S.GetSpellCooldown and cd.SetCooldown then
        local r = { pcall(S.GetSpellCooldown, spellID) }
        if r[1] then
            local a, b = r[2], r[3]
            local start, dur
            if type(a) == "table" then start, dur = NAU.Plain(a.startTime), NAU.Plain(a.duration)
            else                       start, dur = NAU.Plain(a), NAU.Plain(b) end
            -- Anything at or under the global is not worth drawing.
            if start and dur and start > 0 and dur > 1.5 then
                local okS = pcall(cd.SetCooldown, cd, start, dur)
                if okS then return true end
            end
        end
    end

    pcall(cd.Clear, cd)
    return false
end

-- The kinds this aura watches, in a stable order.
--
-- Never empty: an aura watching neither buffs nor debuffs matches nothing at all,
-- and the checkbox that got you there would look like it had broken the group.
function NAU.ActiveKinds(g)
    local out = {}
    for _, entry in ipairs(NAU.KINDS) do
        if g and g.kinds and g.kinds[entry.key] then out[#out + 1] = entry.key end
    end
    if #out == 0 then out[1] = g and g.kind or "HARMFUL" end
    return out
end

-- Keeps the derived `kind` in step with the set. Called after any change to kinds.
function NAU.SyncKind(g)
    if not g then return end
    g.kind = NAU.ActiveKinds(g)[1]
end

-- Builds the pipe-joined filter string the client expects, e.g.
-- "HARMFUL|PLAYER|CROWD_CONTROL". Order is stable so the string can be compared
-- against the one a group was last built with.
--
-- `kind` is passed in rather than read off the group, because a group watching both
-- produces TWO filters and neither of them is "the" one. HELPFUL|HARMFUL in a single
-- string is a contradiction and the client rejects the whole thing.
function NAU.BuildFilter(g, kind)
    local parts = { kind or g.kind or "HARMFUL" }
    if g.mineOnly then
        parts[#parts + 1] = "PLAYER"
    end
    for _, entry in ipairs(NAU.TOKENS) do
        local mode = g.tokens and g.tokens[entry.key]
        if mode == "require" then
            parts[#parts + 1] = entry.key
        elseif mode == "exclude" and NOT_TOKEN[entry.key] then
            parts[#parts + 1] = NOT_TOKEN[entry.key]
        end
    end
    return table.concat(parts, "|")
end

--------------------------------------------------------------------------------
-- The spell index
--
-- "Search for a spell by name" has no API. GetSpellInfo(name) only answers for names
-- the client has already loaded - your spellbook, and whatever it has happened to
-- see this session - which is why a trinket proc you are actively tracking still
-- does not come up in a search. Nothing enumerates spells.
--
-- The only way to get the list is to ask for every spell id in turn and keep the
-- ones that answer. WeakAuras does that ON THE PLAYER'S MACHINE, at login, and pays
-- for it every session in scan time and in several megabytes of saved variables.
--
-- We do it once, here, and SHIP THE RESULT.
--
--   * SpellNames.lua is generated data. It is one long string, so loading it costs a
--     string allocation and no table building - there is nothing to parse until
--     somebody actually searches.
--   * Players never scan. There is no login cost, no stutter, no saved-variable
--     growth, and no "please wait, building cache" the first time they open a box.
--   * `/na scanspells` is the authoring tool, run here when the addon is updated or
--     when Blizzard ships a patch that adds spells. It writes a dump that
--     build-spellindex.js turns back into SpellNames.lua.
--
-- The cost of that trade is that the shipped list is as old as the last build. A
-- spell added by a patch is missing until the next release - which is why the file
-- records the build it came from, and why /na index says so.
--------------------------------------------------------------------------------

-- Ids are sparse and there is no call for "the highest one", so this is a bound
-- rather than a fact. Generous on purpose: overshooting costs the author a few
-- seconds once, undershooting silently loses spells off the top of the range, and
-- only one of those is discoverable by the person it happens to.
NAU.MAX_SPELL_ID = 1500000

-- The shipped list is SEARCHED IN PLACE. Nothing is ever unpacked into a table.
--
-- The obvious implementation parses the string into [name] = ids on first use, and
-- that table is the single biggest thing this addon would allocate: a hundred and
-- seventy thousand interned keys, a hundred thousand small tables for the names with
-- more than one id, and roughly twenty-five megabytes of hash overhead - four times
-- the size of the data it was built from, and permanent for the rest of the session.
--
-- Searching the string directly costs nothing to keep. `find(..., true)` is a plain
-- C substring scan over six megabytes, which is fast, and the only Lua strings
-- created are the handful of names that actually matched.
--
-- The format earns its keep here. One line per spell, `name<TAB>id,id,id`, sorted -
-- so a line can be located from any position inside it by looking for the tab and
-- the newline around it, without an index and without a parse.

-- Set by SpellNames.lua, so the count does not have to be derived by walking the
-- string every time something asks.
NAU.SPELL_COUNT = NAU.SPELL_COUNT or 0

function NAU.SpellIndexState()
    if type(NAU.SPELL_DATA) ~= "string" or NAU.SPELL_COUNT == 0 then
        return "absent", 0, NAU.SPELL_BUILD
    end
    return "ready", NAU.SPELL_COUNT, NAU.SPELL_BUILD
end

-- Split "9ix,a2p" into spell ids. Used for a handful of rows at a time.
--
-- BASE 36, which is why these do not look like numbers. Spell ids run to seven
-- digits and base 36 spends four characters on the same value - three quarters of a
-- megabyte across the file, for one tonumber(s, 36) per row actually displayed.
--
-- Written as a loop rather than a gmatch so it allocates nothing but the ids.
local function SplitIDs(text)
    local out = {}
    local from = 1
    while true do
        local comma = text:find(",", from, true)
        if not comma then
            out[#out + 1] = tonumber(text:sub(from), 36)
            break
        end
        out[#out + 1] = tonumber(text:sub(from, comma - 1), 36)
        from = comma + 1
    end
    return out
end

-- Every id the shipped list knows for an exact name.
--
-- One C-level search for "\nname\t", which finds the line without walking it. Called
-- when a spell is added to a list rather than while typing, so a single pass over the
-- string is well within its budget - and it allocates one small table, for the ids.
function NAU.IndexIDsForName(name)
    local blob = NAU.SPELL_DATA
    if not blob or not name then return nil end
    local key = "\n" .. name:lower() .. "\t"

    local at = blob:find(key, 1, true)
    -- The first line has no newline before it, so it is checked separately rather
    -- than by prepending one to six megabytes of string.
    if not at then
        if blob:sub(1, #key - 1) == key:sub(2) then at = 0 else return nil end
    end

    local tabAt  = at + #key - 1
    local lineEnd = blob:find("\n", tabAt, true) or (#blob + 1)
    return SplitIDs(blob:sub(tabAt + 1, lineEnd - 1))
end

-- Substring search across every spell name in the game.
--
-- Returns one entry per NAME rather than per id, matching what the window already
-- does with the local sources: choosing between two ids with the same name is a
-- decision with no consequence, because adding either expands to all of them.
function NAU.IndexSearch(query, limit)
    local blob = NAU.SPELL_DATA
    query = (query or ""):lower()
    -- One character matches tens of thousands of names and tells nobody anything.
    -- The cutoff is what keeps a keystroke cheap.
    if not blob or #query < 2 then return {}, 0 end

    limit = limit or 40
    -- A ceiling on how many candidates are collected, not on how many are counted.
    -- Without it a two-letter query builds thousands of throwaway strings on every
    -- keystroke; with it the count stays honest and only the ranking is limited.
    local CANDIDATE_CAP = 3000

    local names, idText = {}, {}
    local total = 0
    local pos, lineStart = 1, 1

    while true do
        local s = blob:find(query, pos, true)
        if not s then break end

        -- Walk the line cursor up to the match. Matches arrive in increasing
        -- position, so this only ever moves forward - the whole search costs one
        -- pass over the string, not one scan per hit.
        local nl = blob:find("\n", lineStart, true)
        while nl and nl < s do
            lineStart = nl + 1
            nl = blob:find("\n", lineStart, true)
        end

        local tabAt = blob:find("\t", lineStart, true)
        local lineEnd = nl or (#blob + 1)

        -- Only matches inside the NAME count. The ids are digits and the query is
        -- not, so this is belt and braces - but a query of "12" would otherwise
        -- match a spell id and return whatever line it landed in.
        if tabAt and tabAt < lineEnd and s < tabAt then
            total = total + 1
            if #names < CANDIDATE_CAP then
                names[#names + 1]  = blob:sub(lineStart, tabAt - 1)
                idText[#idText + 1] = blob:sub(tabAt + 1, lineEnd - 1)
            end
        end

        -- Straight to the next line: a second match on the same line is the same
        -- spell, and would be counted twice.
        pos = lineEnd + 1
        if pos > #blob then break end
    end

    -- Ranked in four bands rather than alphabetically. Alphabetical order is close
    -- to useless across a hundred and seventy thousand names - whatever sorts early
    -- has nothing to do with what was typed. "sand" should reach Sand Trap and
    -- Shifting Sands, not Quicksand Trap Trigger.
    local escaped = query:gsub("%W", "%%%0")
    local order, rankOf = {}, {}
    for i = 1, #names do
        local n = names[i]
        local r
        if n == query then r = 1
        elseif n:sub(1, #query) == query then r = 2
        -- Starts a WORD inside the name, which is the difference between the search
        -- understanding you and behaving like grep.
        elseif n:find("%f[%w]" .. escaped) then r = 3
        else r = 4 end
        rankOf[i] = r
        order[i] = i
    end

    -- Sorted by INDEX, so the two parallel arrays stay in step and neither has to be
    -- rebuilt into a table of pairs just to be ordered.
    table.sort(order, function(a, b)
        if rankOf[a] ~= rankOf[b] then return rankOf[a] < rankOf[b] end
        local na, nb = names[a], names[b]
        -- Then the shortest, which is almost always the plain version of a name
        -- rather than one of its variants.
        if #na ~= #nb then return #na < #nb end
        return na < nb
    end)

    local out, skipped = {}, 0
    for i = 1, #order do
        if #out >= limit then break end
        local at = order[i]
        local ids = SplitIDs(idText[at])
        local id = ids[1]

        -- The question-mark icon, dropped here rather than shipped.
        --
        -- 134400 is what the client hands back for anything with no art of its own,
        -- which internal spells overwhelmingly have. Checked at display time because
        -- it only costs anything for the rows being shown.
        local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
        if tex == 134400 then
            skipped = skipped + 1
        else
            out[#out + 1] = {
                spellID = id,
                -- Proper case from the client, for the few being shown, rather than
                -- being stored for all of them.
                name    = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id))
                          or names[at],
                icon    = tex,
                idCount = #ids,
            }
        end
    end
    return out, math.max(0, total - #out - skipped)
end

--------------------------------------------------------------------------------
-- Authoring: /na scanspells
--
-- NOT for players. This is how SpellNames.lua gets made, and it only ever runs when
-- somebody types the command. It walks every spell id the client will answer for,
-- which takes a few seconds, and writes the result to a saved variable for
-- build-spellindex.js to pick up after a reload.
--
-- Time-boxed rather than chunked by count: it works for 8ms and yields, so it takes
-- the same wall-clock time on any machine. A fixed chunk size is tuned for whatever
-- the author's machine happens to do.
--------------------------------------------------------------------------------

local scanner = CreateFrame("Frame")
scanner:Hide()

local scanFound, scanOther, scanAt = nil, nil, 0

scanner:SetScript("OnUpdate", function(self)
    if InCombatLockdown() then return end

    local started = debugprofilestop()
    local GetName = C_Spell and C_Spell.GetSpellName
    if not GetName then self:Hide() return end

    local GetTex  = C_Spell and C_Spell.GetSpellTexture
    local IsHarm  = C_Spell and C_Spell.IsSpellHarmful
    local IsHelp  = C_Spell and C_Spell.IsSpellHelpful

    local id = scanAt + 1
    -- pcall around the CHUNK, not around each id. A per-id pcall would dominate the
    -- cost of the scan; a throw here loses at most one chunk and stops the loop.
    pcall(function()
        while id <= NAU.MAX_SPELL_ID do
            local name = GetName(id)
            if name then
                -- Spells with no art of their own are not spells anybody means.
                --
                -- 134400 is the question mark the client hands back for anything
                -- without an icon, and internal machinery - quest tracking, camera
                -- effects, summon helpers - overwhelmingly has none. Dropping them
                -- HERE rather than at display time is what keeps the shipped file
                -- small, and the file is loaded by every player at every login.
                --
                -- The risk is dropping a real spell that happens to lack art. It is
                -- accepted deliberately: such a spell is unrecognisable in a list of
                -- search results anyway, and can still be added by id.
                local tex = GetTex and GetTex(id)
                if tex and tex ~= 134400 then
                    -- Does this spell target anybody?
                    --
                    -- This is the line that separates a spell worth tracking from a
                    -- world-interaction one, and it was found by asking the client
                    -- rather than by guessing - see /na spellprobe. Across a labelled
                    -- sample every tracked spell was harmful or helpful and not one
                    -- interaction spell was either:
                    --
                    --   tracked  harmful 4/8  helpful 4/8  ->  either 8/8
                    --   junk     harmful 0/6  helpful 0/6  ->  either 0/6
                    --
                    -- It is the union that separates, which is why neither half looked
                    -- conclusive on its own. "Kick can", "kick door" and "kickable keg"
                    -- are real spells with real names and real icons; what they are not
                    -- is aimed at a friend or an enemy.
                    local aimed = (IsHarm and IsHarm(id)) or (IsHelp and IsHelp(id))

                    -- BOTH buckets are kept, not just the one we mean to ship.
                    -- Two guesses at this filter have already been wrong, and having
                    -- the rejects on disk means the next one can be checked offline
                    -- instead of costing another scan.
                    local into = aimed and scanFound or scanOther
                    local key = name:lower()
                    local have = into[key]
                    if have == nil then
                        into[key] = tostring(id)
                    else
                        into[key] = have .. "," .. id
                    end
                end
            end
            id = id + 1
            -- Checked every 2000 rather than every id: debugprofilestop is itself a
            -- call, and asking it a million and a half times would cost more than the
            -- scan it is measuring.
            if id % 2000 == 0 and debugprofilestop() - started > 8 then break end
        end
    end)
    scanAt = id - 1

    if scanAt % 100000 < 2000 then
        NAU.Print(("scanning... %d%%"):format(math.floor(scanAt / NAU.MAX_SPELL_ID * 100)))
    end

    if scanAt >= NAU.MAX_SPELL_ID then
        self:Hide()
        -- Assembled into the shipped format here rather than in the generator, so
        -- there is one definition of it and the file that reads it back is the same
        -- code that will read the shipped string.
        local function Assemble(found)
            local names, parts = 0, {}
            for key, ids in pairs(found) do
                names = names + 1
                parts[#parts + 1] = key .. "\t" .. ids
            end
            table.sort(parts)
            return names, table.concat(parts, "\n")
        end

        -- `or {}` because these start life as nil and only ScanSpells fills them.
        -- Reaching here with either unset would mean the scanner ran without being
        -- started, which cannot happen - but an empty dump is a better outcome than
        -- an error inside a completion handler.
        local names, blob = Assemble(scanFound or {})
        local otherNames, otherBlob = Assemble(scanOther or {})

        _G.nugsAurasSpellDump = {
            build = (select(2, GetBuildInfo())),
            version = (select(1, GetBuildInfo())),
            names = names,
            blob  = blob,
            -- The spells the harmful/helpful test REJECTED, kept so the filter can be
            -- checked against real data offline rather than by scanning again. If
            -- something people track turns up in here, the filter is wrong and this
            -- is how that gets found before it ships rather than after.
            otherNames = otherNames,
            otherBlob  = otherBlob,
        }
        scanFound, scanOther = nil, nil
        NAU.Print(("scan done - |cffffd479%d|r targeted spells (%d KB), %d rejected as "
            .. "world interaction."):format(names, math.floor(#blob / 1024), otherNames))
        NAU.Print("now |cffffd479/reload|r, then run |cffffd479node build-spellindex.js|r.")
    end
end)

--------------------------------------------------------------------------------
-- Authoring: /na spellprobe
--
-- Which properties actually separate a spell worth tracking from a world-interaction
-- one? "kick can", "kick door" and "kickable keg" are real spells with real names and
-- real icons - they are simply never auras - and no amount of reading their names
-- tells you that reliably.
--
-- So this asks the client. Two labelled sets, every readable property, printed side
-- by side, and a separation score per property. The filter is then chosen from what
-- the answers show rather than from what seems likely, which is how the last two
-- guesses at this went wrong.
--------------------------------------------------------------------------------

-- Deliberately spells whose status is not in dispute. The first group is what people
-- track; the second is what clutters a search for "kick".
local PROBE_REAL = {
    { 1766,   "Kick (rogue interrupt)" },
    { 223817, "Divine Purpose" },
    { 31884,  "Avenging Wrath" },
    { 274234, "Shifting Sands (trinket)" },
    { 589,    "Shadow Word: Pain" },
    { 17,     "Power Word: Shield" },
    { 53600,  "Shield of the Righteous" },
    { 1079,   "Rip" },
}
local PROBE_JUNK = {
    { 1217193, "kick can" },
    { 216844,  "kick door" },
    { 386909,  "kick rock" },
    { 127863,  "kickable keg" },
    { 308966,  "kick up dust" },
    { 122419,  "kick the keg" },
}

function NAU.ProbeSpells()
    local S = C_Spell or {}

    -- Every property worth asking about, each reduced to one short value. pcall on
    -- all of them: this runs over ids nobody has validated, and a missing API here
    -- must read as "no answer" rather than take the command down.
    local PROPS = {
        { "desc",    function(id) local d = S.GetSpellDescription and S.GetSpellDescription(id)
                                   return d and #d or 0 end },
        { "cast",    function(id) local i = S.GetSpellInfo and S.GetSpellInfo(id)
                                   return i and i.castTime or nil end },
        { "range",   function(id) local i = S.GetSpellInfo and S.GetSpellInfo(id)
                                   return i and i.maxRange or nil end },
        { "passive", function(id) return S.IsSpellPassive and S.IsSpellPassive(id) end },
        { "harmful", function(id) return S.IsSpellHarmful and S.IsSpellHarmful(id) end },
        { "helpful", function(id) return S.IsSpellHelpful and S.IsSpellHelpful(id) end },
        { "level",   function(id) return S.GetSpellLevelLearned and S.GetSpellLevelLearned(id) end },
        { "subtext", function(id) local t = S.GetSpellSubtext and S.GetSpellSubtext(id)
                                   return (t and t ~= "") and t or nil end },
        { "icon",    function(id) return S.GetSpellTexture and S.GetSpellTexture(id) end },
    }

    local function Row(entry)
        local id, label = entry[1], entry[2]
        local bits = {}
        for _, prop in ipairs(PROPS) do
            local ok, v = pcall(prop[2], id)
            bits[#bits + 1] = prop[1] .. "=" .. (ok and tostring(v) or "ERR")
        end
        print(("  |cffffd479%-26s|r %7d  %s"):format(label, id, table.concat(bits, " ")))
    end

    NAU.Print("spells people TRACK:")
    for _, e in ipairs(PROBE_REAL) do Row(e) end
    NAU.Print("world interaction, never tracked:")
    for _, e in ipairs(PROBE_JUNK) do Row(e) end

    -- How well each property would separate the two sets on its own. A property that
    -- is always present on one side and always absent on the other is a filter; one
    -- that looks the same on both is not, however plausible it sounded.
    NAU.Print("separation (a property is only useful where these differ):")
    for _, prop in ipairs(PROPS) do
        local function summarise(set)
            local present, total = 0, 0
            for _, e in ipairs(set) do
                total = total + 1
                local ok, v = pcall(prop[2], e[1])
                if ok and v and v ~= 0 and v ~= false then present = present + 1 end
            end
            return present, total
        end
        local rp, rt = summarise(PROBE_REAL)
        local jp, jt = summarise(PROBE_JUNK)
        local useful = (rp == rt and jp == 0) or (rp == 0 and jp == jt)
        print(("  %-8s tracked %d/%d   junk %d/%d   %s"):format(
            prop[1], rp, rt, jp, jt,
            useful and "|cff80ff80<- separates cleanly|r" or ""))
    end
end

-- Everything the client will say about one spell's cooldown, and everything the
-- Cooldown widget will accept.
--
-- The swipe path has three links - a duration object exists, the widget has a setter
-- for it, and the setter takes - and a failure in any one of them looks identical
-- from outside: no sweep. This says which link.
function NAU.ProbeCooldown(spellID)
    spellID = tonumber(spellID)
    if not spellID then
        NAU.Print("usage: |cffffd479/na cdprobe <spell id>|r")
        return
    end
    local S = C_Spell or {}
    local name = S.GetSpellName and S.GetSpellName(spellID)
    NAU.Print(("cooldown probe: |cffffd479%s|r (%d)"):format(name or "unknown", spellID))

    print("  |cff888888-- what the client answers --|r")
    local ok, info = pcall(S.GetSpellCooldown, spellID)
    if not ok then
        print("  GetSpellCooldown        |cffff5555threw|r " .. tostring(info))
    elseif type(info) ~= "table" then
        print("  GetSpellCooldown        returned " .. type(info) .. " " .. tostring(info))
    else
        -- Printed through PlainBool because isActive is a boolean the client may be
        -- withholding, and truth-testing a secret boolean is a hard error.
        for _, key in ipairs({ "isActive", "isOnGCD", "startTime", "duration", "modRate" }) do
            local v = info[key]
            local shown
            if type(v) == "boolean" or v == nil then shown = tostring(NAU.PlainBool(v))
            else shown = tostring(NAU.Plain(v)) end
            print(("  info.%-12s     %s"):format(key, shown))
        end
    end

    -- Said first, because everything below is about the LIVE spell and being handed
    -- answers for a different id than the one you typed is confusing enough without
    -- having to work out that it happened.
    local live = NAU.LiveSpellID(spellID)
    if live ~= spellID then
        local liveName = S.GetSpellName and S.GetSpellName(live)
        NAU.Print(("  |cffffd479currently replaced by %s (%d)|r - everything below is about that.")
            :format(liveName or "?", live))
    end

    print("  |cff888888-- charges, which is what stacks means here --|r")
    local okC, ch = pcall(function() return C_Spell.GetSpellCharges(spellID) end)
    if not okC then
        print("  GetSpellCharges         |cffff5555threw|r " .. tostring(ch))
    elseif type(ch) ~= "table" then
        print("  GetSpellCharges         returned " .. type(ch) .. " (spell has no charges)")
    else
        for _, key in ipairs({ "currentCharges", "maxCharges" }) do
            local raw = ch[key]
            -- Reported as three separate facts, because "no number on screen" has
            -- three different causes and they need different answers: the field is
            -- absent, the field is there but withheld, or it is readable and the
            -- display is at fault.
            local secret = (issecretvalue and raw ~= nil and issecretvalue(raw)) and true or false
            print(("  charges.%-14s present=%s  secret=%s  value=%s"):format(
                key, tostring(raw ~= nil), tostring(secret), tostring(NAU.Plain(raw))))
        end
        print("  |cff888888run this again while in combat: if secret flips to true, the|r")
        print("  |cff888888count cannot be drawn there by any means.|r")
    end

    print("  |cff888888-- the swipe path, link by link --|r")
    print(("  GetSpellCooldownDuration exists?  %s")
        :format(tostring(S.GetSpellCooldownDuration ~= nil)))
    local okD, dur = pcall(S.GetSpellCooldownDuration, spellID)
    print(("  ...returns                        %s%s"):format(
        okD and type(dur) or "THREW ", okD and "" or tostring(dur)))
    if okD and dur then
        local okZ, zero = pcall(function() return dur:IsZero() end)
        print(("  ...:IsZero()                      %s"):format(
            okZ and tostring(NAU.PlainBool(zero)) or "not available"))
    end

    -- A throwaway Cooldown, so this reports the widget rather than whatever state one
    -- of ours happens to be in.
    local probe = CreateFrame("Cooldown", nil, UIParent, "CooldownFrameTemplate")
    probe:Hide()
    print(("  Cooldown:SetCooldownFromDurationObject exists?  %s")
        :format(tostring(probe.SetCooldownFromDurationObject ~= nil)))
    if okD and dur and probe.SetCooldownFromDurationObject then
        local okS, err = pcall(probe.SetCooldownFromDurationObject, probe, dur)
        print(("  ...accepts it                     %s"):format(
            okS and "|cff80ff80yes|r" or ("|cffff5555no|r " .. tostring(err))))
    end
    print(("  Cooldown:SetCooldown exists?      %s"):format(tostring(probe.SetCooldown ~= nil)))
end

--------------------------------------------------------------------------------
-- Authoring: /na cdwatch
--
-- Answers "does this stop being readable in combat" without anybody sampling it by
-- hand. Turn it on, play, read the chat.
--
-- Prints only when something CHANGES - the combat state, whether a value is being
-- withheld, or the value itself. A line per second would bury the one transition
-- that matters under two hundred that do not.
--------------------------------------------------------------------------------

local watcher = CreateFrame("Frame")
watcher:Hide()
local watchIDs, watchLast, watchStats = nil, nil, nil

-- One spell's readable state, as a string, so a change is a string comparison.
local function WatchSignature(spellID)
    local S = C_Spell or {}
    local inCombat = InCombatLockdown() and "combat" or "idle"

    local charges, chargeState = nil, "none"
    local okC, ch = pcall(function() return S.GetSpellCharges(spellID) end)
    if okC and type(ch) == "table" then
        local raw = ch.currentCharges
        if raw == nil then chargeState = "absent"
        elseif issecretvalue and issecretvalue(raw) then chargeState = "SECRET"
        else chargeState = "readable"; charges = raw end
    end

    local cdState = "none"
    local okD, info = pcall(function() return S.GetSpellCooldown(spellID) end)
    if okD and type(info) == "table" then
        local raw = info.duration
        if raw == nil then cdState = "absent"
        elseif issecretvalue and issecretvalue(raw) then cdState = "SECRET"
        else cdState = "readable" end
    end

    return ("%s charges=%s(%s) cooldownNumbers=%s"):format(
        inCombat, chargeState, tostring(charges), cdState), inCombat, chargeState
end

watcher:SetScript("OnUpdate", function(self, elapsed)
    self.t = (self.t or 0) + elapsed
    if self.t < 0.5 then return end
    self.t = 0

    for _, spellID in ipairs(watchIDs or {}) do
        local sig, inCombat, chargeState = WatchSignature(spellID)
        if watchLast[spellID] ~= sig then
            watchLast[spellID] = sig
            local name = (C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)) or spellID
            NAU.Print(("|cffffd479%s|r  %s"):format(name, sig))
        end
        -- Tallied regardless, so the summary can say how much of the fight each
        -- state actually covered rather than how many times it flipped.
        local bucket = inCombat .. "/" .. chargeState
        watchStats[bucket] = (watchStats[bucket] or 0) + 1
    end
end)

function NAU.WatchCooldowns(arg)
    arg = (arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")

    if arg == "off" or (arg == "" and watcher:IsShown()) then
        watcher:Hide()
        NAU.Print("cooldown watch off. What it saw:")
        local any = false
        for bucket, n in pairs(watchStats or {}) do
            any = true
            print(("   %-20s %d samples (%.0f seconds)"):format(bucket, n, n / 2))
        end
        if not any then print("   nothing - it was not running long enough to sample.") end
        print("  |cff888888combat/SECRET means the count cannot be drawn in a fight by|r")
        print("  |cff888888any means. combat/readable means it can, and something else is wrong.|r")
        return
    end

    -- Named spell, or everything in every cooldown group - which is what somebody
    -- who just set one up actually wants watched.
    watchIDs = {}
    local named = tonumber(arg)
    if named then
        watchIDs[1] = named
    elseif NAU.db then
        local seen = {}
        for _, id in ipairs(NAU.db.groupOrder or {}) do
            local g = NAU.db.groups[id]
            if g and g.watch == "cooldown" then
                for _, spellID in ipairs(g.spellOrder or {}) do
                    if not seen[spellID] then
                        seen[spellID] = true
                        watchIDs[#watchIDs + 1] = spellID
                    end
                end
            end
        end
    end

    if #watchIDs == 0 then
        NAU.Print("nothing to watch - put a spell in a cooldown group, or "
            .. "|cffffd479/na cdwatch <spell id>|r.")
        return
    end

    watchLast, watchStats = {}, {}
    watcher.t = 0
    watcher:Show()
    NAU.Print(("watching |cffffd479%d|r spell(s). Go and fight something - this only "
        .. "speaks when something changes."):format(#watchIDs))
    NAU.Print("|cffffd479/na cdwatch off|r when you are done, for the summary.")
end

function NAU.ScanSpells()
    if scanner:IsShown() then
        NAU.Print("already scanning.")
        return
    end
    scanFound, scanOther, scanAt = {}, {}, 0
    scanner:Show()
    NAU.Print(("scanning every spell id up to %d - a few seconds, out of combat."):format(
        NAU.MAX_SPELL_ID))
end

--------------------------------------------------------------------------------
-- Defaults
--------------------------------------------------------------------------------

-- Every setting a group owns. A group carries a full copy rather than inheriting
-- from a global look, so two groups can be completely different without either of
-- them being "the odd one out" that has to override everything.
NAU.groupDefaults = {
    -- Whether this is a CONTAINER rather than an aura.
    --
    -- A container draws nothing of its own. It owns an anchor and an arrangement, and
    -- the auras inside it are laid out along that and move with it. Only name,
    -- enabled, position, growth, spacing, scale and the load conditions mean anything
    -- on one; everything else below is ignored.
    --
    -- One shape rather than two defaults tables, deliberately: a container is a group
    -- whose job is smaller, not a different kind of object, and a second table would
    -- need every shared field kept in step with this one by hand.
    --
    -- NOT called `kind`. That name is taken, eight lines down, for HARMFUL/HELPFUL -
    -- and a second `kind` in this same table quietly won the tie and turned every
    -- group into a buff group. Caught before it shipped; the lesson is that a field
    -- as generic as "kind" is a landmine in a table this wide.
    container = false,

    -- The container this aura lives in, or nil for one sitting on its own. Stored on
    -- the child rather than as a list on the parent so there is one place to write
    -- when something moves; the ORDER of children is groupOrder's, which means
    -- rearranging the list rearranges the group.
    parent = nil,

    -- Preview visibility. Hides the aura while you are placing things WITHOUT
    -- switching it off - the eye in the list. `enabled` is a decision about whether
    -- the aura runs; this is about whether it is in your way right now, and the two
    -- want different controls.
    previewOff = false,

    -- [specID] = true for the specs this group loads on. Empty means every spec,
    -- which is what every group made before this existed had, so nothing changes for
    -- anybody until they say otherwise.
    specs = {},

    name     = "New group",
    enabled  = true,

    -- WHAT this watches.
    --
    --   "auras"     buffs and debuffs on a unit. Everything this addon did until now.
    --   "cooldown"  your own spells: whether they are ready, and how long until they
    --               are. Not an aura at all - nothing is on anybody - which is why it
    --               is a different answer here rather than another unit token.
    --
    --   "items"     trinkets and consumables. The same question as a spell cooldown
    --               plus the one a spell never has: how many are left.
    --
    -- The spell list drives both, deliberately. "Which spells" is the same question
    -- either way, and having a second list for cooldowns would mean two places to
    -- add Intercession depending on what you wanted to know about it.
    watch    = "auras",

    -- Cooldown mode only.
    cdShow      = "always",   -- always | ready | cooling | replaced
    cdKnownOnly = true,       -- hide spells this character does not have
    cdDesatUsed = true,       -- grey the icon while it is on cooldown
    -- Tint it when it cannot be cast for any OTHER reason - no resource, out of
    -- range, wrong form. A different look from the cooldown grey on purpose: two
    -- reasons you cannot press something want two answers.
    cdDimUnusable = true,

    -- Item mode. A separate list from the spells, deliberately: 6262 is a valid item
    -- id AND a valid spell id, so one list would have no way to say which was meant.
    -- Entries are item ids, or "trinket1"/"trinket2" for whatever is equipped there.
    items      = {},
    itemOrder  = {},
    itemCount  = true,        -- draw how many are in your bags
    itemHideEmpty = false,    -- hide one you have none of, rather than greying it

    unit     = "target",

    -- HOW this aura is drawn. Icon and text can be on together; a bar replaces both.
    --
    -- Not one setting with three values, because two of the three combine and a
    -- single choice cannot express that. The exclusivity is enforced in one place -
    -- NAU.SetDisplay - rather than by the checkboxes, so a profile string or an older
    -- saved variable cannot arrive in a state the UI would not have allowed.
    display  = { icon = true, text = false, bar = false },

    -- Element sizes, per mode. An icon is square and a bar is not, so one "size"
    -- cannot serve both - and a bar sized like an icon is a 32-pixel stub with a name
    -- in it that has nowhere to go.
    barWidth   = 180,
    barHeight  = 18,
    -- Zero means "as tall as the words need". Stored as a real number rather than
    -- left absent so clearing it back to automatic survives a login - CopyDefaults
    -- fills in what is MISSING, and an absent key would be refilled from the default.

    -- Which kinds of aura this watches. Both is allowed and needs two engine groups:
    -- HELPFUL and HARMFUL in one filter string is a contradiction the client rejects
    -- outright, so "both" is two filters, not one.
    --
    -- `kind` is kept alongside as the FIRST active kind. Plenty of code reads it, it
    -- is in every saved variable already, and migrating every reader to answer "which
    -- one" where the honest answer is "either" would have been a worse trade than
    -- keeping one derived field in step.
    -- BOTH keys, and false rather than absent. This is not tidiness.
    --
    -- CopyDefaults fills in anything the stored table is MISSING, and a key removed
    -- by unticking a box is missing. With only HARMFUL listed here, unticking Debuffs
    -- stored `{ HELPFUL = true }`, and the next login helpfully put HARMFUL back -
    -- so the setting reverted on every reload and only in one direction, which is
    -- what made it look like magic rather than like a bug.
    --
    -- An explicit `false` is a value, so there is nothing to fill in. Every setter
    -- writing into this table must store false and never nil, for the same reason.
    kinds    = { HARMFUL = true, HELPFUL = false },
    kind     = "HARMFUL",     -- derived: the first of `kinds`, for single-kind readers
    mineOnly = true,
    tokens   = {},            -- [token] = "require" | "exclude"

    -- Spell list. In "only" mode this drives the group directly, one lookup per
    -- spell, which is the only way to get icons in an order the player chose - and
    -- the only aura path that keeps working in combat, for spells Blizzard has
    -- declassified. When none of the listed spells are readable the group falls
    -- back to its tokens above, which is why every group has them.
    --
    -- spellOrder is kept beside spells because the order is the feature; a set
    -- alone has none, and pairs() would shuffle the icons on every reload.
    spellMode  = "off",       -- off | only | exclude
    spells     = {},          -- [spellID] = true
    spellOrder = {},          -- array of spellID, the order icons appear in

    -- Per-spell stack threshold: [spellID] = N, "do not draw this one under N
    -- stacks". Kept in its own table rather than turning `spells` into a record,
    -- because `spells` is a plain on/off set that profiles, the copy list and the
    -- remove button all already understand, and widening it would touch all three.
    -- Absent or 1 means no threshold. See NAU.MinStacks.
    spellStacks = {},

    -- Position. relPoint is saved beside point because StopMovingOrSizing is free
    -- to re-anchor to a different corner, and rebuilding from point alone walks
    -- the group across the screen on every reload.
    point    = "CENTER",
    relPoint = "CENTER",
    x        = 0,
    y        = -120,

    -- Layout
    growth   = "RIGHT",
    size     = 36,
    spacing  = 4,
    perRow   = 8,             -- wraps to a new line after this many
    maxCount = 8,
    scale    = 1.00,

    -- Look
    zoomIcon      = true,     -- crop the icon border rather than show it
    showSwipe     = true,
    -- Which way round the swipe runs. Off is Blizzard's default: the dark wedge
    -- covers what is left and shrinks away, so the icon brightens as the aura
    -- expires. On inverts it - the icon starts clear and darkens as time runs out,
    -- which is what most cooldown displays do and reads as "draining" rather than
    -- "filling". Left off by default so nobody's existing groups change look.
    reverseSwipe  = false,

    -- "Only what is missing" look. A missing icon has to be distinguishable at a
    -- glance from a real aura, because both kinds of group can be on screen at once
    -- and they mean opposite things.
    missingDesat  = true,                       -- grey the icon out
    missingTint   = { 1, 0.35, 0.35, 1 },       -- and wash it with a colour
    missingBorder = true,                       -- border in the same colour

    showTimer     = true,
    showStacks    = true,
    showBorder    = true,
    borderSize    = 1,
    borderColor   = { 0, 0, 0, 0.9 },
    desatOthers   = false,    -- dim auras that are not yours

    font        = "Friz Quadrata TT",
    fontSize    = 12,
    fontOutline = "OUTLINE",
    -- Where the two bits of text sit, and how far off that point.
    --
    -- "auto" keeps whatever the display mode already chose - the timer under an icon,
    -- to the right of a bar - so nobody's existing look moves. Picking a real anchor
    -- overrides that for good.
    timerAnchor  = "auto",
    timerX       = 0,
    timerY       = 0,
    -- Stored as a real false rather than left absent, for the CopyDefaults reason
    -- spelled out under the per-element fonts below.
    timerOutside = false,
    stackAnchor  = "auto",
    stackX       = 0,
    stackY       = 0,
    stackOutside = false,

    -- Per-element font, over the group's own.
    --
    -- Empty string and zero mean "use the group's", written out rather than left
    -- absent: CopyDefaults fills in what is MISSING, so an override somebody cleared
    -- would be handed back the default on the next login. That exact bug has already
    -- been through here once with the buff/debuff checkboxes.
    timerFont    = "",
    timerSize    = 0,
    timerOutline = "",
    stackFont    = "",
    stackSize    = 0,
    stackOutline = "",

    -- A drop shadow per text element, offset where you put it.
    --
    -- Off by default and stored as a real false, not left absent: CopyDefaults fills in
    -- what is MISSING, so a shadow somebody switched off would be handed back on at the
    -- next login. That exact bug has already been through here once.
    timerShadow      = false,
    timerShadowColor = { 0, 0, 0, 1 },
    timerShadowX     = 1,
    timerShadowY     = -1,
    stackShadow      = false,
    stackShadowColor = { 0, 0, 0, 1 },
    stackShadowX     = 1,
    stackShadowY     = -1,
    nameShadow       = false,
    nameShadowColor  = { 0, 0, 0, 1 },
    nameShadowX      = 1,
    nameShadowY      = -1,

    -- The aura's NAME, in text and progress bar modes. Its own everything.
    --
    -- It used to be drawn in the shared font and, worse, in the TIMER's colour - so
    -- recolouring the countdown recoloured the spell name with it, and there was no
    -- way to have a white name over an orange timer. They are different pieces of
    -- information and nothing about them should have been shared.
    --
    -- `nameText` empty means the real spell name, which is the default and the reason
    -- most people turn text on. Anything else is drawn literally instead - useful
    -- where the spell's own name is long, or says something less useful than you
    -- would write ("Soothing Mist" vs "HOT ON TANK").
    nameText     = "",
    nameFont     = "",
    nameSize     = 0,
    nameOutline  = "",

    timerColor  = { 1.00, 1.00, 1.00 },
    stackColor  = { 1.00, 0.82, 0.00 },
    nameColor   = { 1.00, 1.00, 1.00 },
    barColor    = { 0.25, 0.55, 0.85, 1 },

    -- "Hide the group when it is empty" used to be a checkbox here, defaulting on.
    --
    -- It is now simply what a spell-list group does. The control sat under a heading
    -- called "When to show" and read as though it governed something larger than it
    -- did, and the two states are almost impossible to tell apart on screen: an empty
    -- group draws no icons and no background either way. A setting nobody can see the
    -- effect of is a question asked for nothing.
    --
    -- The machinery is untouched and still self-limiting - only an ordered spell list
    -- can answer "is anything up", so category groups were never affected, and it
    -- still never hides during combat, where the read cannot tell "nothing there"
    -- from "not allowed to look".

    -- Load conditions. Everything in here is "unset means any", so an empty table
    -- is a group that always loads - which is what every group is until somebody
    -- says otherwise. See the Load conditions section above for the two tiers.
    --
    -- specs stays where it is, one level up, rather than being folded in here. It
    -- is the one condition that already ships in people's saved variables, and
    -- moving it would rewrite every stored group and churn every profile export
    -- for a tidier field name.
    load = {
        -- live: nil | "yes" | "no"
        combat    = nil,
        encounter = nil,
        alive     = nil,
        mounted   = nil,
        -- structural: empty set means any
        classes    = {},
        groupTypes = {},
        content    = {},
        difficulty = {},
    },
}

-- Whether a group should be live for the spec being played.
--
-- Per-character settings already solve the cross-character half of this: a paladin's
-- settings simply do not contain the priest's groups, so there is nothing to filter.
-- What is left is one character with two specs - Shadow's dots are noise on Discipline
-- - and that needs a real condition, because both specs read the same settings.
--
-- An empty table means every spec. Stored that way rather than as a list of the specs
-- to EXCLUDE so that a spec added to the class in a later patch is included by
-- default, which is the safer way to be wrong.
function NAU.GroupLoads(g, specID)
    if not g then return false end

    -- An aura in a container inherits the container's answer. The container owns the
    -- anchor, so a child that loaded while its parent did not would have nothing to
    -- be positioned against - and "the group is off but one of its auras is still on
    -- screen" is not a state anybody means to be in.
    if g.parent then
        local parent = NAU.db and NAU.db.groups[g.parent]
        if parent then
            if not parent.enabled then return false end
            if not NAU.GroupLoads(parent, specID) then return false end
        end
    end

    -- SPECS BELONG TO THEIR CLASS, and are only asked about for the class in front of
    -- them.
    --
    -- The set is shared across every character, so it routinely holds specs of classes
    -- you are not playing. Read as one flat list, "Retribution" silently also meant
    -- "and never on my priest, my druid or anything else" - which is not what picking
    -- a paladin spec says, and it is the reason a group set up on one character looked
    -- broken on the next.
    --
    -- So the set only has a say when it names a spec of THIS class. Naming none means
    -- this class was chosen by its class row alone, and every spec of it is allowed.
    if g.specs and next(g.specs) then
        specID = specID or NAU.CurrentSpecID()
        -- No answer yet - very early in login - loads everything rather than nothing.
        -- A group that fails to appear reads as a broken addon; one that appears a
        -- moment before it should reads as nothing at all.
        if specID and g.specs[specID] ~= true then
            local _, class = UnitClass("player")
            for _, s in ipairs(NAU.SpecsForClass(class)) do
                if g.specs[s.id] == true then return false end
            end
        end
    end

    local L = g.load
    if not L then return true end

    if L.classes and next(L.classes) then
        local _, class = UnitClass("player")
        -- Same rule as the spec one above: no answer yet loads it.
        if class and not L.classes[class] then return false end
    end
    if L.groupTypes and next(L.groupTypes) and not L.groupTypes[NAU.GroupType()] then
        return false
    end
    if L.content and next(L.content) and not L.content[NAU.ContentType()] then
        return false
    end
    if L.difficulty and next(L.difficulty) then
        local bucket = NAU.DifficultyBucket()
        -- No bucket means the open world, or a difficulty this client has and this
        -- table does not. Either way the group asked for a difficulty and is not in
        -- one, so it does not load.
        if not (bucket and L.difficulty[bucket]) then return false end
    end

    return true
end

-- The live half: whether a group that IS built should be on screen right now.
--
-- Deliberately separate from GroupLoads and deliberately cheap. This is asked on
-- every update of every group, where GroupLoads is asked when the world changes
-- shape, and only the latter is allowed to build or destroy anything.
function NAU.GroupVisible(g)
    if not g then return false end
    local L = g.load
    if not L then return true end
    for _, c in ipairs(NAU.LIVE) do
        local want = L[c.key]
        if want == "yes" or want == "no" then
            if c.test() ~= (want == "yes") then return false end
        end
    end
    return true
end

-- Whether the group has any load condition at all, for the list to mark and the
-- tab to summarise. Cheaper to ask than to render a summary nobody needed.
function NAU.HasLoadConditions(g)
    if not g then return false end
    if g.specs and next(g.specs) then return true end
    local L = g.load
    if not L then return false end
    for _, c in ipairs(NAU.LIVE) do
        if L[c.key] == "yes" or L[c.key] == "no" then return true end
    end
    for _, key in ipairs({ "classes", "groupTypes", "content", "difficulty" }) do
        if L[key] and next(L[key]) then return true end
    end
    return false
end

-- The namespaced form first, the deprecated global only as a fallback.
--
-- WoW Forever runs the modern engine but has REMOVED the deprecated globals retail
-- still ships as shims. Reaching for GetSpecialization there found nothing, and the
-- guard turned that into "no spec" - so every spec load condition silently stopped
-- filtering, which is the sort of failure nobody reports because nothing looks wrong.
local SpecIndex = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization)
                  or _G.GetSpecialization
local SpecInfo  = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo)
                  or _G.GetSpecializationInfo

function NAU.CurrentSpecID()
    if not (SpecIndex and SpecInfo) then return nil end
    local index = SpecIndex()
    if not index then return nil end
    return (SpecInfo(index))
end

NAU.defaults = {
    enabled       = true,
    locked        = true,
    minimapHidden = false,
    minimapAngle  = 200,

    -- The game's own tooltip on any row that stands for a spell, with its id.
    --
    -- On by default: the search can return a hundred and thirty-eight spells called
    -- "kick" and their names do not tell them apart, while the tooltip does instantly.
    -- A toggle rather than always-on because it follows the cursor around a list you
    -- may be scrolling rather than reading.
    spellTips     = true,

    -- Grid size a DRAGGED group lands on, in pixels. 0 is off.
    --
    -- Dragged only. Typing a coordinate into the Layout tab is somebody asking for
    -- that exact number, and rounding it away would make the box that promises
    -- precision the one control that will not give it.
    snap          = 0,

    -- Every aura comes off the screen while flying, in a vehicle or in a pet battle.
    -- One switch per state, all on: the user's call was that this is a necessity rather
    -- than a preference. The states are read by the shared nugsHide.lua, which loads
    -- before this file; copied rather than referenced so nothing can write through
    -- into that module's table. Applied in Display:UpdateGroup, beside the Right now
    -- conditions, because it is the same kind of rule - it can flip mid-fight, it may
    -- hide a group and never unbuild one.
    hideWhen      = (function()
        local t = {}
        for k, v in pairs(NAU.HIDE_DEFAULTS or {}) do t[k] = v end
        return t
    end)(),

    -- Groups are stored by id and ordered by a separate array, so renaming or
    -- reordering never has to touch the settings themselves.
    groups     = {},
    groupOrder = {},
    nextGroupID = 1,

    -- Shown once, then never again. A tracker that silently shows nothing in a
    -- raid because the client withheld the data is indistinguishable from a broken
    -- addon, and the one place to explain that is the first time it happens.
    warnedAboutSecrets = false,
}

NAU.charDefaults = {
    lastTab   = nil,

    -- Which sections of the group list are folded up. Per character because which
    -- half of that list is worth looking at is a per-character question - and it is
    -- a view state, not a setting, so it does not belong in a profile anybody copies.
    collapsed = {},

    lastGroup = nil,

    -- Every aura this character has seen while the client was willing to name it,
    -- as [spellID] = { name, icon, harmful }. Recorded passively rather than on
    -- demand, because the auras worth tracking exist in combat and can only be
    -- read out of it - and the few seconds after a fight, while your dots are
    -- still ticking, is the window that closes before anybody thinks to press a
    -- button. Per character, because the spells follow the class.
    catalog = {},

    -- [castSpellID] = auraSpellID, learned by watching which aura appeared when
    -- you cast something. Names cover most abilities, but Wake of Ashes applies
    -- Truth's Wake and nothing connects those two but observation.
    castToAura = {},
}

--------------------------------------------------------------------------------
-- Saved variables
--------------------------------------------------------------------------------

-- Recursive merge of missing keys only, so a new release can add a default without
-- touching anything the player has already changed. Duplicated from the other nugs
-- addons rather than shared, because a shared copy would be a load-order dependency.
local function CopyDefaults(dst, src)
    if type(dst) ~= "table" then dst = {} end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end
NAU.CopyDefaults = CopyDefaults

-- A fresh deep copy, for handing a group its own tables rather than references
-- into the defaults that every other group would then share.
--
-- A non-table comes straight back. Without this it was a function that could only be
-- called with a table, which was true of every caller for a year and then was not:
-- the profile merge copies a character's settings key by key, most of which are
-- numbers, and pairs(200) took the whole addon down at login. nugsProfile's own copy
-- of this has always had the guard; this one did not, and the difference was
-- invisible until something called it the other way.
local function DeepCopy(src)
    if type(src) ~= "table" then return src end
    local out = {}
    for k, v in pairs(src) do
        if type(v) == "table" then
            out[k] = DeepCopy(v)
        else
            out[k] = v
        end
    end
    return out
end
NAU.DeepCopy = DeepCopy

-- The two groups a new install starts with. Not zero: an addon whose first screen
-- is an empty list gives no clue what a group is supposed to look like, and these
-- two are the pair almost everybody wants anyway.
local STARTER_GROUPS = {
    {
        name = "My debuffs", unit = "target", kind = "HARMFUL", mineOnly = true,
        point = "CENTER", relPoint = "CENTER", x = 0, y = -140,
        growth = "RIGHT", size = 38,
    },
    {
        -- No tokens: on this build there is no "important" filter to lean on, so
        -- the honest default is every debuff on you, sorted soonest-first, and a
        -- small enough cap that it cannot swamp the screen.
        name = "On me", unit = "player", kind = "HARMFUL", mineOnly = false,
        sort = "expiryonly", maxCount = 6,
        point = "CENTER", relPoint = "CENTER", x = 0, y = 180,
        growth = "RIGHT", size = 42,
    },
}

function NAU.NewGroup(seed)
    local db = NAU.db
    local id = "g" .. tostring(db.nextGroupID or 1)
    db.nextGroupID = (db.nextGroupID or 1) + 1

    local g = DeepCopy(NAU.groupDefaults)
    if seed then
        for k, v in pairs(seed) do
            g[k] = type(v) == "table" and DeepCopy(v) or v
        end
    end

    db.groups[id] = g
    db.groupOrder[#db.groupOrder + 1] = id
    return id, g
end

--------------------------------------------------------------------------------
-- Containers
--
-- A container holds auras and moves them together. It is the answer to the thing
-- "group" always promised and never did: until now a group was one filter, so four
-- auras that belonged side by side were four separate anchors to line up by hand
-- and to re-line-up every time one of them changed size.
--
-- Deliberately ONE level deep. Nested containers would need a layout pass that
-- recurses and a list that indents arbitrarily, and neither buys anything - the
-- thing people actually want is "these four move together".
--------------------------------------------------------------------------------

-- Switch an aura on or off, and take its preview visibility with it.
--
-- Turning something off and still having it on screen while you place things is not
-- a state anybody means to be in - so the eye follows, and the aura goes away.
--
-- It is a DEFAULT and not a lock: the eye can be turned back on afterwards, which is
-- how you position something that is disabled or not currently loading. Being unable
-- to see a thing in order to place it is the reason that override exists.
function NAU.SetEnabled(g, on)
    if not g then return end
    g.enabled = on and true or false
    g.previewOff = (not g.enabled) or nil
end

function NAU.IsContainer(g)
    return g ~= nil and g.container == true
end

function NAU.NewContainer()
    return NAU.NewGroup({
        container = true,
        name = "New group",
        -- A container's own icon settings are never drawn, but its SPACING and
        -- growth lay its children out, and those want to start looser than a row of
        -- icons does: the gap here is between whole auras, not between icons.
        spacing = 8,
    })
end

-- The auras inside a container, in list order. Walks groupOrder rather than keeping
-- a child list on the parent, so there is exactly one thing to update when an aura
-- moves and no way for the two to disagree.
function NAU.ChildrenOf(parentID)
    local out = {}
    if not parentID then return out end
    for _, id in ipairs(NAU.db.groupOrder) do
        local g = NAU.db.groups[id]
        if g and g.parent == parentID then out[#out + 1] = id end
    end
    return out
end

-- Every container, for the "move into" menu.
function NAU.Containers()
    local out = {}
    for _, id in ipairs(NAU.db.groupOrder) do
        local g = NAU.db.groups[id]
        if NAU.IsContainer(g) then out[#out + 1] = { key = id, label = g.name } end
    end
    return out
end

-- Refused rather than silently ignored where it cannot work, so a caller that has
-- got it wrong finds out. A container cannot go inside another (one level only) and
-- cannot go inside itself.
function NAU.SetParent(childID, parentID)
    local child = NAU.db.groups[childID]
    if not child then return false end
    if NAU.IsContainer(child) then return false end
    if parentID then
        if parentID == childID then return false end
        if not NAU.IsContainer(NAU.db.groups[parentID]) then return false end
    end
    child.parent = parentID
    return true
end

function NAU.DeleteGroup(id)
    local db = NAU.db
    if not db.groups[id] then return end

    -- Deleting a container frees its auras rather than taking them with it. Losing
    -- four auras because you removed the box they were sitting in is not something
    -- anybody would ask for, and it is not recoverable.
    for _, childID in ipairs(NAU.ChildrenOf(id)) do
        db.groups[childID].parent = nil
    end

    db.groups[id] = nil
    for i, other in ipairs(db.groupOrder) do
        if other == id then
            table.remove(db.groupOrder, i)
            break
        end
    end
end

-- Copies one group's look onto every other, for the case where they should match.
-- Deliberately does not copy unit, filter, spells or position: those are what make
-- a group a different group, and overwriting them would merge rather than restyle.
local LOOK_KEYS = {
    "growth", "size", "spacing", "perRow", "maxCount", "scale",
    "zoomIcon", "showSwipe", "reverseSwipe", "showTimer", "showStacks",
    "missingDesat", "missingTint", "missingBorder",
    "showBorder", "borderSize",
    "desatOthers", "font", "fontSize", "fontOutline",
    "timerAnchor", "timerX", "timerY", "timerOutside",
    "stackAnchor", "stackX", "stackY", "stackOutside",
    "timerFont", "timerSize", "timerOutline", "stackFont", "stackSize", "stackOutline",
    "timerShadow", "timerShadowColor", "timerShadowX", "timerShadowY",
    "stackShadow", "stackShadowColor", "stackShadowX", "stackShadowY",
    "nameShadow", "nameShadowColor", "nameShadowX", "nameShadowY",
    -- nameText is deliberately NOT here. Font, size, outline and colour are a look;
    -- the words are what this particular aura says, and copying "HOT ON TANK" onto
    -- every group in the list is not what "use this look everywhere" offers to do.
    "nameFont", "nameSize", "nameOutline", "nameColor",
    "itemCount", "itemHideEmpty", "cdDimUnusable", "cdDesatUsed",
    "barWidth", "barHeight",
    -- `display` is deliberately NOT here, and neither is `kinds`. Both are tables,
    -- so a straight assignment would hand every group a reference to the same one
    -- and editing any of them would edit all - and more to the point, whether an
    -- aura is an icon or a bar is what it IS, not what it looks like.
    -- Load conditions are deliberately NOT here. "Apply this look everywhere" is
    -- about how groups are drawn; pushing one group's spec and instance filters
    -- onto every other group would silently switch most of them off.
}
local LOOK_COLORS = { "borderColor", "timerColor", "stackColor", "barColor" }

function NAU.ApplyLookEverywhere(fromID)
    local src = NAU.db.groups[fromID]
    if not src then return 0 end
    local count = 0
    for id, g in pairs(NAU.db.groups) do
        if id ~= fromID then
            for _, key in ipairs(LOOK_KEYS) do
                g[key] = src[key]
            end
            for _, key in ipairs(LOOK_COLORS) do
                local c, s = g[key], src[key]
                for i = 1, #s do c[i] = s[i] end
            end
            count = count + 1
        end
    end
    return count
end

-- One-time merge of the per-character era back into one account-wide list.
--
-- Per-character settings existed to stop a Shadow group being loaded and watched on
-- a paladin. Load conditions answer that properly now - the group is still there,
-- it just does not load - and they answer it BETTER, because the spec filter works
-- on one character with two specs, which separate profiles never could.
--
-- So the split has been undone, and undoing it has to keep everything: every
-- character's auras are merged into the one list rather than one character's being
-- chosen and the rest abandoned.
--
-- Two things make the merge safe to run once and never think about again:
--   * ids are reassigned. Every character numbered its groups from g1, so the ids
--     collide by construction and a straight copy would overwrite.
--   * names are disambiguated. Two paladins with a "Divine Purpose" each produce
--     "Divine Purpose" and "Divine Purpose (Aldrus)" rather than two identical rows
--     nobody can tell apart, which is the one real cost of merging.
--
-- chars/roster/template are left exactly as they were. Nothing is deleted, so a
-- merge that turns out wrong is recoverable from the saved variables file.
local function MergeCharacterProfiles(db, currentKey)
    local chars = db.chars
    if type(chars) ~= "table" or not next(chars) then return 0 end

    -- The character being played provides the base: its scalar settings - locked,
    -- minimap position, the look it had - become the account's, and its groups keep
    -- their names unsuffixed. Anyone else's are folded in around it.
    local base = (currentKey and chars[currentKey]) or select(2, next(chars))
    for key, value in pairs(base) do
        if db[key] == nil and key ~= "groups" and key ~= "groupOrder" then
            db[key] = DeepCopy(value)
        end
    end

    db.groups     = {}
    db.groupOrder = {}
    db.nextGroupID = 1

    local usedNames = {}
    local merged = 0

    local function TakeFrom(key, source, label)
        if type(source) ~= "table" or type(source.groups) ~= "table" then return end
        -- source.groupOrder rather than pairs(source.groups): the order is something
        -- the player arranged, and pairs() would shuffle it on the way across.
        local order = type(source.groupOrder) == "table" and source.groupOrder or {}
        -- Old id -> new id, so a child's `parent` still points at its container
        -- after every id has been renumbered.
        local remap = {}

        for _, oldID in ipairs(order) do
            local g = source.groups[oldID]
            if g then
                local newID = "g" .. db.nextGroupID
                db.nextGroupID = db.nextGroupID + 1
                remap[oldID] = newID

                local copy = DeepCopy(g)
                local name = copy.name or "Aura"
                if usedNames[name] and label then
                    name = name .. " (" .. label .. ")"
                end
                -- Still taken even with the character appended - the same character
                -- had two of them - so number it rather than making a third row that
                -- cannot be told from the second.
                local unique, n = name, 2
                while usedNames[unique] do
                    unique = name .. " " .. n
                    n = n + 1
                end
                usedNames[unique] = true
                copy.name = unique

                db.groups[newID] = copy
                db.groupOrder[#db.groupOrder + 1] = newID
                merged = merged + 1
            end
        end

        -- Second pass, once every id in this character's set has a new one. A
        -- container is not guaranteed to come before its children in the order.
        for _, newID in pairs(remap) do
            local g = db.groups[newID]
            if g and g.parent then g.parent = remap[g.parent] end
        end
    end

    if currentKey and chars[currentKey] then
        TakeFrom(currentKey, chars[currentKey], nil)
    end
    -- Sorted, so the merged list is the same on every character rather than in
    -- whatever order pairs() happened to walk the table.
    local others = {}
    for key in pairs(chars) do
        if key ~= currentKey then others[#others + 1] = key end
    end
    table.sort(others)
    for _, key in ipairs(others) do
        local info = (db.roster or {})[key] or {}
        TakeFrom(key, chars[key], info.name or key:match("^[^-]+") or key)
    end

    return merged
end

-- Runs the merge, once, as soon as the character is readable.
--
-- Called twice on purpose. ADDON_LOADED is the natural moment and usually works,
-- but UnitName is not guaranteed to answer there - that is the whole reason
-- nugsProfile has an Attach step - and the character being played decides which
-- setup becomes the base and whose group names stay unsuffixed. Getting that wrong
-- is not corruption, but it is a list where somebody else's auras are the plain
-- ones and yours are the suffixed ones, which nobody would choose.
--
-- Guarded on the flag rather than on having run, so the second call is free.
-- A version, not a boolean.
--
-- Version 1 shipped in 0.14.0 and threw before it copied a single group, leaving
-- files marked "merged" with nothing merged. A boolean flag has no way to say "that
-- attempt does not count" - it had already been written, so every later login read
-- it and skipped the work. A version can: anything not equal to this number is
-- re-merged once, which repairs those files without touching anyone whose merge
-- actually worked.
local MERGE_VERSION = 2

function NAU.MergeIfNeeded()
    local db = NAU.db
    if not db or db.aurasMerged == MERGE_VERSION then return false end

    local key = NAU.Profile and NAU.Profile.Key and NAU.Profile:Key() or nil
    -- No name yet AND something to merge: wait for the next caller. With nothing to
    -- merge there is nothing to get wrong, so a fresh install is finished here.
    if not key and type(db.chars) == "table" and next(db.chars) then return false end

    -- pcall, and the flag set only on success.
    --
    -- Both halves matter and version 1 had neither. An error here runs at
    -- ADDON_LOADED, so it takes InitDB down with it and the addon comes up with no
    -- group table at all - every later call then fails too, and the first error is
    -- buried under a dozen consequences of it. And marking the merge done before
    -- doing it meant the one attempt that failed was the only attempt there would be.
    local ok, merged = pcall(MergeCharacterProfiles, db, key)
    if not ok then
        -- Deliberately loud, and deliberately not fatal. Nothing has been deleted -
        -- chars is only ever read - so the honest thing is to come up with an empty
        -- list, say why, and leave the data where it is for the next attempt.
        NAU.mergeFailed = tostring(merged)
        db.groups     = db.groups     or {}
        db.groupOrder = db.groupOrder or {}
        return false
    end

    db.aurasMerged = MERGE_VERSION
    if merged > 0 then NAU.mergeNote = merged end
    return merged > 0
end

local function InitDB()
    -- Settings are account-wide again, and the Load tab is why.
    --
    -- The split into per-character profiles existed to keep a Shadow group off a
    -- paladin. Load conditions do that properly - and do the half that profiles
    -- never could, which is one character with two specs reading the same settings.
    -- With that in place a second mechanism for the same job was just somewhere else
    -- to look when an aura did not appear.
    --
    -- NAU.db points at the account table directly. Everything the per-character era
    -- stored is merged into it once, on the first login after this lands, and
    -- nothing from that era is deleted.
    local db = _G.nugsAurasDB
    if type(db) ~= "table" then
        db = {}
        _G.nugsAurasDB = db
    end

    NAU.db = db
    -- Defaults BEFORE the merge, so groups and groupOrder are real tables whatever
    -- the merge does. The merge replaces them on the way through; if it cannot run
    -- at all, everything downstream still has a list to iterate rather than a nil.
    CopyDefaults(db, NAU.defaults)
    NAU.MergeIfNeeded()
    CopyDefaults(db, NAU.defaults)

    nugsAurasCharDB = CopyDefaults(nugsAurasCharDB or {}, NAU.charDefaults)
    NAU.char = nugsAurasCharDB

    -- Seed the starter groups only on a genuinely fresh install. Checking the
    -- order array rather than the group table, because a player who deleted every
    -- group meant it and should not have them handed back on the next login.
    if not NAU.db.seeded then
        NAU.db.seeded = true
        if #NAU.db.groupOrder == 0 then
            for _, seed in ipairs(STARTER_GROUPS) do
                NAU.NewGroup(seed)
            end
        end
    end

    NAU.NormaliseGroups()
end

-- Bring the group table into a state the rest of the addon can rely on.
--
-- Split out of InitDB because it now has three callers, not one: first login, a
-- profile bound late at PLAYER_LOGIN, and a profile copied in from another
-- character. Groups arriving by copy have had exactly the same chance to be stale
-- or inconsistent as groups arriving from disk.
function NAU.NormaliseGroups()
    -- Every group is topped up with any setting added since it was created, so a
    -- new release lands on groups the player made months ago as well as new ones.
    for _, g in pairs(NAU.db.groups) do
        -- MIGRATIONS FIRST, defaults second. The order is the whole point.
        --
        -- Every one of these asks "is this field missing?", and CopyDefaults' entire
        -- job is to make sure it is not. Run it first and every test below answers
        -- "present" - so the migration silently never fires and the group keeps
        -- whatever the defaults handed it.
        --
        -- That is not hypothetical: with defaults filled first, a group whose only
        -- kind was HELPFUL was given the default set - debuffs - and the migration
        -- that would have carried its real kind across was skipped. Every buff group
        -- would have quietly become a debuff group on upgrade.
        --
        -- nugsProfile has the same rule for the same reason; see opts.migrate there.

        -- "Only in combat" was a checkbox on the Layout tab before load conditions
        -- existed. It is the same question as the tristate, so it moves rather than
        -- being offered twice, and the old field is cleared so it cannot come back
        -- and disagree with the new one.
        --
        -- Runs on copied-in groups as well as stored ones, which is why it lives
        -- here: a profile from a character that has not been updated yet still
        -- arrives carrying the old field.
        if g.onlyInCombat ~= nil then
            -- g.load may not exist yet, because defaults have deliberately not run.
            g.load = g.load or {}
            if g.onlyInCombat == true then g.load.combat = g.load.combat or "yes" end
            g.onlyInCombat = nil
        end

        -- A spec filter now implies its class, and has to say so out loud.
        --
        -- Specs used to be one flat set with no class beside it, and GroupLoads read
        -- it as "this spec, on any character" - which in practice meant the group
        -- loaded nowhere else, because no other character's spec was in the set.
        -- GroupLoads now scopes specs to their own class, so left alone, a group set
        -- to Retribution would start loading on every OTHER class as well.
        --
        -- Writing the class down keeps it doing exactly what it did. Only when no
        -- class is recorded: a group that already names its classes was made after
        -- the two were picked together and means what it says.
        if g.specs and next(g.specs) then
            g.load = g.load or {}
            if not (g.load.classes and next(g.load.classes)) then
                g.load.classes = g.load.classes or {}
                for specID in pairs(g.specs) do
                    local classFile = NAU.ClassOfSpec(specID)
                    if classFile then g.load.classes[classFile] = true end
                end
                -- Not a single class resolved - an unknown spec id, or class data the
                -- client has not handed over yet. Cleared rather than left as an empty
                -- table, so nothing reads it as "filtered to nothing" and so the next
                -- login tries again instead of recording the failure permanently.
                if not next(g.load.classes) then g.load.classes = nil end
            end
        end

        -- A group already set to a progress bar becomes an icon, because the bar is
        -- parked. Its bar width, height and colour are left exactly where they are, so
        -- switching back costs nothing if it returns.
        if type(g.display) == "table" and g.display.bar then
            g.display.bar = false
            g.display.icon = true
        end

        -- One display mode at a time, from the release that stopped icon and text
        -- combining.
        --
        -- Collapsed to the ICON rather than to the text, because DisplayMode already
        -- reported that pair as "icon" - so the element size, the swipe and the two
        -- numbers all keep answering exactly what they answered before, and the only
        -- thing that changes is the name no longer being drawn beside it.
        if type(g.display) == "table" then
            local d = g.display
            local picked = (d.bar and "bar") or (d.icon and "icon") or (d.text and "text")
            if picked then
                g.display = { icon = picked == "icon", text = picked == "text",
                              bar = picked == "bar" }
            end
        end

        -- One kind became a set of them. Seeded from whatever the group had, so an
        -- aura made before this loads exactly as it did.
        if type(g.kinds) ~= "table" then
            local was = g.kind or "HARMFUL"
            g.kinds = { HARMFUL = (was == "HARMFUL"), HELPFUL = (was == "HELPFUL") }
        else
            -- Absent means OFF, and has to be written down as false before
            -- CopyDefaults gets to read absent as "missing, fill it in".
            --
            -- This is the repair for settings already on disk. Unticking a box used
            -- to REMOVE its key, so anybody who turned Debuffs off is storing
            -- { HELPFUL = true } right now - and the defaults would hand HARMFUL
            -- straight back on the next login, which is the reverting-on-reload bug
            -- reported. Storing false from now on stops it happening again; this
            -- line is what fixes the files it already happened to.
            for _, entry in ipairs(NAU.KINDS) do
                if g.kinds[entry.key] == nil then g.kinds[entry.key] = false end
            end
        end

        -- Same repair, same reason: a display mode turned off must be false, not gone.
        if type(g.display) == "table" then
            for _, key in ipairs({ "icon", "text", "bar" }) do
                if g.display[key] == nil then g.display[key] = false end
            end
        end

        -- Same reasoning for the display modes: absent means "made before this
        -- existed", which means an icon.
        if type(g.display) ~= "table" then
            g.display = { icon = true, text = false, bar = false }
        end

        CopyDefaults(g, NAU.groupDefaults)
        NAU.SyncKind(g)
    end

    -- A parent that is not there any more, or is not a container any more.
    --
    -- DeleteGroup frees its children, so this should never fire - but an aura whose
    -- parent is missing is drawn by nothing and listed by nothing, which is the exact
    -- shape of a bug nobody can report because there is nothing on screen to point
    -- at. Cleared to loose, where it is at least visible and fixable.
    for _, g in pairs(NAU.db.groups) do
        if g.parent and not NAU.IsContainer(NAU.db.groups[g.parent]) then
            g.parent = nil
        end
    end

    -- Drop ids in the order array that no longer have a group, and append any
    -- group the order array has lost track of. Neither should happen, but a group
    -- that exists and cannot be reached is invisible and unfixable from the UI.
    local seen = {}
    for i = #NAU.db.groupOrder, 1, -1 do
        local id = NAU.db.groupOrder[i]
        if not NAU.db.groups[id] or seen[id] then
            table.remove(NAU.db.groupOrder, i)
        else
            seen[id] = true
        end
    end
    for id in pairs(NAU.db.groups) do
        if not seen[id] then
            NAU.db.groupOrder[#NAU.db.groupOrder + 1] = id
        end
    end
end

--------------------------------------------------------------------------------
-- Media
--------------------------------------------------------------------------------

local STOCK_FONTS = {
    { name = "Friz Quadrata TT", path = "Fonts\\FRIZQT__.TTF" },
    { name = "Arial Narrow",     path = "Fonts\\ARIALN.TTF"   },
    { name = "Skurri",           path = "Fonts\\SKURRI.TTF"   },
    { name = "Morpheus",         path = "Fonts\\MORPHEUS.TTF" },
}

-- Stock list first, LibSharedMedia appended if some other addon happens to have
-- loaded it, never depended on.
local function MediaList(stock, lsmKind)
    local list, seen = {}, {}
    for _, entry in ipairs(stock) do
        list[#list + 1] = entry
        seen[entry.name] = true
    end
    local LSM = _G.LibStub and _G.LibStub("LibSharedMedia-3.0", true)
    if LSM then
        local ok, names = pcall(LSM.List, LSM, lsmKind)
        if ok and type(names) == "table" then
            for _, name in ipairs(names) do
                if not seen[name] then
                    local okPath, path = pcall(LSM.Fetch, LSM, lsmKind, name)
                    if okPath and path then
                        list[#list + 1] = { name = name, path = path }
                        seen[name] = true
                    end
                end
            end
        end
    end
    return list
end

function NAU.FontList() return MediaList(STOCK_FONTS, "font") end

function NAU.FontPath(name)
    for _, entry in ipairs(NAU.FontList()) do
        if entry.name == name then return entry.path end
    end
    return STOCK_FONTS[1].path
end

-- NAU.ApplyFont, which drew a font string in the group's shared font with no
-- overrides, was removed rather than left unused: every piece of text this addon
-- draws is now one of three named elements, and each has its own.
--
-- The last caller was the aura's NAME, which also took the TIMER's colour - so
-- recolouring the countdown recoloured the spell name with it, and a white name over
-- an orange timer could not be expressed.

-- Draws one element, in its own font where it has one and the group's where it does
-- not.
--
-- `prefix` is "timer", "stack" or "name". An empty face or a zero size means
-- "whatever the group uses", so a group with no overrides behaves exactly as it did
-- before these existed - which is most groups, and all old ones.
--
-- SetFont answers false rather than erroring on a file it cannot use, so the return
-- has to be checked as well as the call.
-- The largest size a font will actually render at.
--
-- SetFont accepts any number and then draws at whatever it can manage, so asking for
-- 200 and being handed 120 is completely silent. Everything sized FROM the number goes
-- on growing - which is a box ballooning around text that has stopped getting bigger,
-- with the words pinned to the left of it. That was the reported symptom exactly.
--
-- GetFont reports what was really applied, so the cap is MEASURED rather than guessed
-- at. It matters that it is measured: the limit belongs to the font FILE, not to the
-- client, so a face out of LibSharedMedia can stop somewhere the stock ones do not.
--
-- Assumed monotonic - if a font cannot draw at 130 it cannot draw at 200 either -
-- which is what makes a binary search valid. Cached per file, so the probing runs once.
local FONT_CEILING = 200
local fontCap = {}
local probeFS

local function ProbeFontString()
    if probeFS then return probeFS end
    local ok = pcall(function()
        local f = CreateFrame("Frame", nil, UIParent)
        f:Hide()
        probeFS = f:CreateFontString(nil, "OVERLAY")
    end)
    return ok and probeFS or nil
end

function NAU.MaxFontSize(path)
    if not path then return FONT_CEILING end
    if fontCap[path] then return fontCap[path] end

    local fs = ProbeFontString()
    if not fs then return FONT_CEILING end

    local function Fits(size)
        local ok, applied = pcall(fs.SetFont, fs, path, size, "")
        if not ok or applied == false then return false end
        local _, got = fs:GetFont()
        -- Half a pixel of slack: the client rounds, and an exact compare would report
        -- every size as refused.
        return type(got) == "number" and got >= size - 0.5
    end

    local cap = FONT_CEILING
    if not Fits(FONT_CEILING) then
        local lo, hi = 6, FONT_CEILING
        while lo < hi do
            local mid = math.floor((lo + hi + 1) / 2)
            if Fits(mid) then lo = mid else hi = mid - 1 end
        end
        cap = lo
    end
    fontCap[path] = cap
    return cap
end

-- The size one element will really be drawn at: what was asked for, or the font's
-- limit, whichever is smaller. Everything that sizes a box off the text uses this,
-- so a box can never outgrow the words inside it.
function NAU.EffectiveSize(g, prefix)
    local size = g[prefix .. "Size"]
    if not size or size == 0 then size = g.fontSize or 12 end
    local face = g[prefix .. "Font"]
    if face == nil or face == "" then face = g.font end
    return math.min(size, NAU.MaxFontSize(NAU.FontPath(face)))
end

function NAU.ApplyFontFor(fs, g, prefix)
    local face  = g[prefix .. "Font"]
    local size  = g[prefix .. "Size"]
    local outl  = g[prefix .. "Outline"]
    if face == nil or face == "" then face = g.font end
    if not size or size == 0     then size = g.fontSize end
    if outl == nil or outl == "" then outl = g.fontOutline end
    -- Never ask for more than the file can draw. Asking is harmless on its own, but
    -- the box is sized from the same number and would grow past the words.
    size = math.min(size or 12, NAU.MaxFontSize(NAU.FontPath(face)))

    local flags = (outl ~= "NONE") and outl or ""
    local ok, applied = pcall(fs.SetFont, fs, NAU.FontPath(face), size, flags)
    if not ok or applied == false then
        fs:SetFontObject("GameFontHighlightSmall")
    end

    -- The drop shadow, which is a property of the font string rather than a second
    -- region drawn behind it - so it costs nothing and cannot drift out of step with
    -- the text it belongs to.
    --
    -- Cleared explicitly when off. Font strings are reused across rebuilds, and a
    -- shadow left set on one would follow it into the next group that borrowed it.
    if g[prefix .. "Shadow"] then
        local c = g[prefix .. "ShadowColor"] or { 0, 0, 0, 1 }
        pcall(fs.SetShadowColor, fs, c[1], c[2], c[3], c[4] or 1)
        pcall(fs.SetShadowOffset, fs,
              g[prefix .. "ShadowX"] or 1, g[prefix .. "ShadowY"] or -1)
    else
        pcall(fs.SetShadowColor, fs, 0, 0, 0, 0)
        pcall(fs.SetShadowOffset, fs, 0, 0)
    end
end

--------------------------------------------------------------------------------
-- Spell ids on every tooltip in the game
--
-- Hovering a row in our own window is not where you usually meet a spell. You meet it
-- on your action bar, in the spellbook, on a debuff you just took - and the id is
-- what you need to type into a spell list. Putting it only in our window meant
-- knowing the id before you could look it up, which is the wrong way round.
--
-- TooltipDataProcessor.AddTooltipPostCall is the sanctioned hook: the tooltip is
-- built and we add a line after. It replaced OnTooltipSetSpell, which no longer
-- fires for most tooltips.
--------------------------------------------------------------------------------

-- Does this tooltip already carry the id? Another addon may be doing exactly this -
-- EllesmereUI ships the same feature - and two "SpellID" lines is a bug report.
--
-- Matched on the VALUE as well as the label, because the labels vary ("SpellID",
-- "Spell ID", "ID") and the number is the thing that would be duplicated.
-- Whether one line already carries the id, and whether the line exists at all.
--
-- EVERY READ AND EVERY COMPARISON IS GUARDED, because a tooltip line's text can be a
-- SECRET STRING. A secret may be shown and never examined: comparing one, searching
-- one, or indexing one to call a method on it is a hard error.
--
--     ltext:find(needle, 1, true)
--
-- was exactly that, and it threw on every action bar hover the moment another addon
-- put a secret line on the tooltip - from a feature whose entire job is to be a
-- convenience. A diagnostic must never be the thing that breaks the game.
--
-- Returns `exists` separately from `hit` so an unreadable line does not end the scan:
-- it is still a line, and the ones under it are still worth reading.
local function LineCarriesID(region, needle, exact)
    if not region then return false, false end

    local ok, text = pcall(region.GetText, region)
    if not ok then return false, true end
    if issecretvalue and issecretvalue(text) then return false, true end
    if type(text) ~= "string" then return false, false end

    -- pcall'd as well as checked. issecretvalue is not guaranteed to exist on every
    -- client, and the cost of being wrong here is an error thrown from a tooltip.
    local matched = false
    pcall(function()
        if exact then
            matched = (text == needle)
        else
            matched = text:find(needle, 1, true) ~= nil
                  and text:lower():find("id", 1, true) ~= nil
        end
    end)
    return matched, true
end

local function TooltipAlreadyShows(tooltip, value)
    local ok, name = pcall(tooltip.GetName, tooltip)
    if not ok or not name then return false end
    local needle = tostring(value)
    for i = 1, 40 do
        -- The right column is the value on its own, so it is matched exactly. The left
        -- is a whole label line, so it has to contain both the number and the word.
        local rightHit, rightExists = LineCarriesID(_G[name .. "TextRight" .. i], needle, true)
        local leftHit,  leftExists  = LineCarriesID(_G[name .. "TextLeft"  .. i], needle, false)
        if rightHit or leftHit then return true end

        -- Nothing left to read. Tooltips are pooled, so the lines below this one are
        -- another tooltip's and reading them would match on stale text.
        if not (rightExists or leftExists) then break end
    end
    return false
end

local function AddIDLine(tooltip, label, id)
    if not (NAU.db and NAU.db.spellTips) then return end
    if id == nil then return end
    -- A secret id cannot be turned into text, and tostring() on one throws. Skipped
    -- rather than guessed at.
    if issecretvalue and issecretvalue(id) then return end
    if TooltipAlreadyShows(tooltip, id) then return end
    pcall(tooltip.AddDoubleLine, tooltip, label, tostring(id), 0.55, 0.82, 1.0, 1, 1, 1)
    pcall(tooltip.Show, tooltip)
end

-- Exported for the regression test that drives it with a secret tooltip line. The
-- bug it covers threw from inside a tooltip, which is the one place an error is both
-- constant and impossible to attribute, so it is worth being able to reach from Lua.
NAU.AddTooltipIDLine = AddIDLine

function NAU.InstallTooltipIDs()
    local P = TooltipDataProcessor
    if not (P and P.AddTooltipPostCall and Enum and Enum.TooltipDataType) then return end
    if NAU.tooltipIDsInstalled then return end
    NAU.tooltipIDsInstalled = true

    local T = Enum.TooltipDataType
    local function spellLine(tooltip, data) AddIDLine(tooltip, "Spell ID", data and data.id) end
    local function itemLine(tooltip, data)  AddIDLine(tooltip, "Item ID",  data and data.id) end

    -- Registered per type rather than once, because the hook is keyed by type and
    -- the types that matter are different objects: an aura on your target, a spell
    -- on your bars, a pet ability, and an item in your bags.
    for _, kind in ipairs({ T.Spell, T.UnitAura, T.PetAction, T.Macro }) do
        if kind then pcall(P.AddTooltipPostCall, kind, spellLine) end
    end
    if T.Item then pcall(P.AddTooltipPostCall, T.Item, itemLine) end
end

--------------------------------------------------------------------------------
-- nugsSuite
--
-- One entry in a plain global table, which the nugsSuite launcher reads to list
-- this addon, open its options and carry its settings between characters.
--
-- Written unconditionally and without checking whether nugsSuite exists: the table
-- is inert on its own, so this costs nothing when the suite is not installed, and
-- being a global rather than a call into it means neither addon has to load first.
--------------------------------------------------------------------------------

-- The groups block starts empty and is filled in per group, so handing over
-- NAU.defaults directly would make every setting of every group read as changed
-- from default and ride along in every export. Rebuilt here instead, with each
-- existing group's defaults spelled out so only real edits are diffed.
local function EffectiveDefaults()
    local eff = CopyDefaults({}, NAU.defaults)
    eff.groups = {}
    if NAU.db then
        for id in pairs(NAU.db.groups) do
            eff.groups[id] = DeepCopy(NAU.groupDefaults)
        end
    end
    return eff
end

local function RegisterWithSuite()
    _G.nugsSuiteRegistry = _G.nugsSuiteRegistry or {}
    _G.nugsSuiteRegistry[ADDON_NAME] = {
        title      = "nugsAuras",
        version    = NAU.version,
        icon       = "Interface\\AddOns\\nugsAuras\\icon",
        slash      = "/na",
        Open       = function() NAU.ToggleOptions() end,
        SetMinimap = function(shown)
            NAU.db.minimapHidden = not shown
            NAU.SetMinimapShown(shown)
        end,
        GetDB      = function() return NAU.db, EffectiveDefaults() end,
        GetCharDB  = function() return nugsAurasCharDB, NAU.charDefaults end,

        -- No Profile handoff any more. nugsAuras is account-wide again - the Load
        -- tab answers what per-character settings were for - so there is no
        -- copy-from-character for the suite to offer, and offering one that did
        -- nothing would be worse than the button being absent.
        --
        -- The per-character era's tables are still in the saved variables, deliberately
        -- unread, so a merge that went wrong is recoverable. They are excluded here for
        -- the same reason they are not read: a profile string describing this addon
        -- should not carry a copy of every character's old setup.
        exclude    = {
            minimapAngle = true, seeded = true, warnedAboutSecrets = true,
            chars = true, roster = true, template = true,
            profileVersion = true, aurasMerged = true,
        },
        -- The catalog is machine-written, per character and class-specific. The
        -- groups are the part of this addon worth sharing; a Paladin's seen-aura
        -- list is noise on a Druid and would bloat every profile string.
        excludeChar = { catalog = true, castToAura = true, why = true, whyAfterSwap = true, whyAfterProvider = true, trace = true },
    }
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        InitDB()
        NAU.Display:Init()
        if NAU.InitOptions then NAU.InitOptions() end
        RegisterWithSuite()

    elseif event == "PLAYER_LOGIN" then
        -- The merge deferred at ADDON_LOADED, if UnitName could not answer there.
        -- Free when it already ran.
        if NAU.MergeIfNeeded() then
            CopyDefaults(NAU.db, NAU.defaults)
            NAU.NormaliseGroups()
        end
        if NAU.mergeFailed then
            NAU.Print("|cffff5555could not merge the per-character settings|r - "
                .. NAU.mergeFailed)
            NAU.Print("nothing was deleted; every character's auras are still in the "
                .. "saved variables. It will try again on the next login.")
            NAU.mergeFailed = nil
        end
        if NAU.mergeNote then
            NAU.Print(("settings are account-wide now - the Load tab does what separate "
                .. "profiles used to. |cffffd479%d aura(s)|r from every character merged into "
                .. "one list; nothing was deleted."):format(NAU.mergeNote))
            NAU.mergeNote = nil
        end

        -- After login, so Blizzard's tooltip system is up and any other addon doing
        -- the same thing has already registered - which is what the duplicate guard
        -- needs to be able to see.
        NAU.InstallTooltipIDs()

        if NAU.InitMinimap then NAU.InitMinimap() end
        NAU.Display:Rebuild()

        -- Flying, a vehicle, a pet battle. nugsHide.lua only reports; UpdateGroup is
        -- what acts on it, so a change of state is just one more reason to run the
        -- coalesced update every other event already goes through. The options are
        -- read through NAU.db every time, never captured: a profile copy replaces
        -- the hideWhen table under us.
        if NAU.WatchHide and not NAU.hideWatcher then
            NAU.hideWatcher = NAU.WatchHide(
                function() return NAU.db and NAU.db.hideWhen end,
                function()
                    if NAU.Display and NAU.Display.Touch then NAU.Display.Touch(nil) end
                end)
        end
    end
end)

-- Why the display is off the screen right now, or nil. "flying", "vehicle" or
-- "petBattle", and only for a state whose option is on.
function NAU.HiddenBy()
    if not (NAU.db and NAU.HideReason) then return nil end
    return NAU.HideReason(NAU.db.hideWhen)
end

--------------------------------------------------------------------------------
-- Stack probe
--
-- Settles, on a live client and in whatever the player is currently doing, whether a
-- stack count can be REASONED about on their spells or only shown. That decides
-- whether a stack threshold will do anything, and it is not answerable from
-- documentation: the answer varies per spell and per context, so "this is secret" is
-- a hypothesis until the client is asked.
--
-- It goes through the same reads the gate itself uses, so what it prints is what the
-- threshold will act on - not a parallel implementation that can agree while the real
-- one fails.
--------------------------------------------------------------------------------

function NAU.StackProbe()
    local UA = C_UnitAuras
    if not (UA and UA.GetUnitAuraBySpellID) then
        NAU.Print("|cffdd5555this client has no by-id aura lookup|r - thresholds cannot work here.")
        return
    end

    NAU.Print("stack readability, right now"
        .. (InCombatLockdown() and " |cffffd479(in combat)|r" or " (out of combat)") .. ":")
    if NAU.AurasAreSecret() then
        print("  |cffffd479the client is in a withholding mode|r - anything that reads "
              .. "'cannot know' below is expected to answer again afterwards.")
    end

    local seen = false
    for _, id in ipairs(NAU.db.groupOrder) do
        local g = NAU.db.groups[id]
        local order = g and g.spellOrder or {}
        if g and g.spellMode == "only" and #order > 0 then
            print(("  |cff8cd2ff%s|r |cff888888(%s)|r"):format(g.name or id, g.unit or "player"))
            for _, spellID in ipairs(order) do
                if g.spells[spellID] then
                    seen = true
                    local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID))
                                 or "unknown"
                    local want = NAU.MinStacks(g, spellID)
                    -- Asked at the player's own threshold where they set one, and at 2
                    -- otherwise - 2 being the lowest number a threshold can be, so a
                    -- "yes" here means the feature would work on this spell.
                    local ask = (want > 0) and want or 2
                    local answer = NAU.StacksAtLeast(g.unit or "player", spellID, ask)
                    local verdict
                    if answer == nil then
                        verdict = "|cffdd5555cannot know|r - a threshold would show it anyway"
                    elseif answer then
                        verdict = "|cff80ff80readable|r - at " .. ask .. "+ right now"
                    else
                        verdict = "|cff80ff80readable|r - under " .. ask .. " right now"
                    end
                    print(("    %-28s |cff666666%7d|r  %s%s"):format(
                        name:sub(1, 28), spellID, verdict,
                        (want > 0) and ("  |cffffd479[set to " .. want .. "+]|r") or ""))
                end
            end
        end
    end

    if not seen then
        print("  |cff888888no spell lists to test.|r A threshold lives on a spell in a "
              .. "group set to |cffffd479Only these|r, so there is nothing to ask about yet.")
        return
    end
    print("  |cff888888'cannot know' is not a failure to fix - it is the client declining, "
          .. "and the threshold stands down rather than hiding an aura it cannot judge.|r")
end

--------------------------------------------------------------------------------
-- Slash command
--------------------------------------------------------------------------------

local function Usage()
    NAU.Print("v" .. NAU.version .. " commands:")
    print("  |cffffd479/na|r - open the options window")
    print("  |cffffd479/na unlock|r / |cffffd479/na lock|r - drag your groups into place")
    print("  |cffffd479/na search <name>|r - find a spell id without needing the aura to be up")
    print("  |cffffd479/na scan [unit]|r - list the auras on a unit with their spell ids")
    print("  |cffffd479/na stacks|r - whether your listed spells' stack counts are readable")
    print("  |cffffd479/na test|r - preview every aura with the options window shut")
    print("  |cffffd479/na drag|r - say why the options window will not move")
    print("  |cffffd479/na index|r - how many spell names are loaded for searching")
    print("  |cffffd479/na cdwatch|r - watch whether cooldown data survives combat, "
          .. "|cffffd479/na cdwatch off|r for the summary")
    print("  |cffffd479/na on|r / |cffffd479/na off|r - master switch")
    print("  |cffffd479/na new|r - add a group")
    print("  |cffffd479/na list|r - list your groups")
    print("  |cffffd479/na reset|r - back to the shipped groups and positions")
    print("  |cffffd479/na minimap|r - show or hide the minimap button")
    print("  |cffffd479/na diag|r - report what the client lets the addon see")
end

SLASH_NUGSAURAS1 = "/na"
SLASH_NUGSAURAS2 = "/nugsauras"
SlashCmdList["NUGSAURAS"] = function(msg)
    local db = NAU.db
    if not db then return end

    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()

    if cmd == "" or cmd == "config" or cmd == "options" then
        NAU.ToggleOptions()

    elseif cmd == "on" or cmd == "off" then
        db.enabled = (cmd == "on")
        NAU.Display:Rebuild()
        NAU.Print("tracker " .. (db.enabled and "enabled" or "disabled") .. ".")

    elseif cmd == "lock" then
        NAU.Display:ToggleLock(true)

    elseif cmd == "unlock" then
        NAU.Display:ToggleLock(false)

    elseif cmd == "test" then
        NAU.Display:Test()

    -- "I cannot move the window" answered by measurement rather than by guessing.
    -- Names the frame that is covering the title bar, or says there is nothing wrong.
    elseif cmd == "index" then
        local state, names, build = NAU.SpellIndexState()
        if state == "ready" then
            NAU.Print(("spell index: |cffffd479%d|r names, from client build %s.")
                :format(names, tostring(build or "?")))
            local now = select(2, GetBuildInfo())
            if build and now and build ~= now then
                NAU.Print(("|cffffd479this client is build %s|r - spells added since "
                    .. "build %s will not be found by name until the next release.")
                    :format(now, build))
            end
        else
            NAU.Print("no spell list shipped with this build - search falls back to "
                .. "your spellbook, tracked cooldowns and auras seen on units.")
        end

    -- Authoring only. Rebuilds the shipped list; see SpellNames.lua.
    elseif cmd == "scanspells" then
        NAU.ScanSpells()

    -- Authoring only. Asks the client which properties separate a trackable spell
    -- from a world-interaction one, so the filter is chosen from data.
    elseif cmd == "spellprobe" then
        NAU.ProbeSpells()

    -- Says which link of the swipe path is failing, rather than leaving "no sweep"
    -- to stand for three different causes.
    elseif cmd == "cdprobe" then
        NAU.ProbeCooldown(rest)

    -- The same question as cdprobe, answered over a whole fight instead of one
    -- moment, and without anybody typing a command per sample.
    elseif cmd == "cdwatch" then
        NAU.WatchCooldowns(rest)

    -- Whether a stack threshold can do anything on the spells this player tracks.
    -- Asked of the live client, because the answer is per spell and per context.
    elseif cmd == "stacks" then
        NAU.StackProbe()

    -- The other half of the same question: not "can the count be read" but "did the
    -- slot actually get parked". Those fail in different places and need different
    -- fixes, and from the screen they look identical.
    elseif cmd == "gate" then
        if NAU.GateProbe then NAU.GateProbe()
        else NAU.Print("the display has not loaded yet.") end

    -- What the aura engine will compare FOR us. The count is drawn on screen by a
    -- binding, so the engine can see it whether or not Lua is allowed to - and a
    -- filter or curve keyed on it would make a threshold work regardless.
    elseif cmd == "engine" then
        if NAU.EngineProbe then NAU.EngineProbe()
        else NAU.Print("the display has not loaded yet.") end

    -- Every group's state right now and where it stopped, printed and saved for a
    -- /reload. Built for groups that stop showing after a spec swap.
    elseif cmd == "why" then
        if NAU.WhyProbe then NAU.WhyProbe()
        else NAU.Print("the display has not loaded yet.") end

    elseif cmd == "drag" then
        if NAU.CheckDraggable then NAU.CheckDraggable(false)
        else NAU.Print("the options window has not been opened yet.") end

    elseif cmd == "new" then
        local id, g = NAU.NewGroup()
        if rest ~= "" then g.name = rest end
        NAU.Display:Rebuild()
        NAU.Print("added group '" .. g.name .. "'. |cffffd479/na unlock|r to place it.")

    elseif cmd == "list" then
        NAU.Print("groups:")
        for i, id in ipairs(db.groupOrder) do
            local g = db.groups[id]
            print(string.format("  %d. %s |cff888888(%s, %s%s)|r%s",
                i, g.name, g.unit,
                g.mineOnly and "mine " or "",
                g.kind == "HARMFUL" and "debuffs" or "buffs",
                g.enabled and "" or " |cffff8080disabled|r"))
        end

    elseif cmd == "reset" then
        for id in pairs(db.groups) do db.groups[id] = nil end
        wipe(db.groupOrder)
        db.nextGroupID = 1
        for _, seed in ipairs(STARTER_GROUPS) do NAU.NewGroup(seed) end
        NAU.Display:Rebuild()
        NAU.Print("groups reset to the shipped pair.")

    elseif cmd == "search" or cmd == "find" then
        if rest == "" then
            NAU.Print("usage: |cffffd479/na search <name or id>|r")
        else
            local found, more = NAU.SearchSpells(rest, 20)
            NAU.Print(string.format("spells matching '%s':", rest))
            for _, a in ipairs(found) do
                -- Secrecy no longer decides whether a spell can be shown - the engine
                -- draws it either way. It only decides whether hide-when-empty can
                -- ask about it, which is all this note claims now.
                local secrecy = NAU.SpellSecrecy(a.spellID)
                local note = (secrecy == "never")
                    and "|cffffd479shown; cannot auto-hide|r"
                    or  "|cff80ff80shown by the game|r"
                print(string.format("  |cffffd479%d|r  %s  %s", a.spellID, a.name, note))
            end
            if #found == 0 then print("  |cff888888(nothing matched)|r") end
            if more > 0 then print("  |cff888888(" .. more .. " more not shown)|r") end
        end

    elseif cmd == "scan" then
        local unit = (rest ~= "" and rest:lower()) or "target"
        local found, skipped, err = NAU.ScanAuras(unit)
        if err then
            NAU.Print(err .. ".")
        else
            NAU.Print(string.format("auras on %s:", unit))
            for _, a in ipairs(found) do
                -- Secrecy no longer decides whether a spell can be shown - the engine
                -- draws it either way. It only decides whether hide-when-empty can
                -- ask about it, which is all this note claims now.
                local secrecy = NAU.SpellSecrecy(a.spellID)
                local note = (secrecy == "never")
                    and "|cffffd479shown; cannot auto-hide|r"
                    or  "|cff80ff80shown by the game|r"
                print(string.format("  |cffffd479%d|r  %s%s|r  %s  %s",
                    a.spellID,
                    a.mine and "|cffffffff" or "|cffaaaaaa", a.name,
                    a.harmful and "|cff888888debuff|r" or "|cff888888buff|r",
                    note))
            end
            if skipped > 0 then
                print(string.format(
                    "  |cffff8080%d more the client would not let me read.|r Scan again out of combat.",
                    skipped))
            end
            if #found == 0 and skipped == 0 then
                print("  |cff888888(nothing up)|r")
            end
        end

    elseif cmd == "minimap" then
        db.minimapHidden = not db.minimapHidden
        NAU.SetMinimapShown(not db.minimapHidden)
        NAU.Print("minimap button " .. (db.minimapHidden and "hidden" or "shown") .. ".")

    elseif cmd == "diag" then
        NAU.Diagnose()

    else
        Usage()
    end

    if NAU.RefreshOptions then NAU.RefreshOptions() end
end

--------------------------------------------------------------------------------
-- Diagnostics
--
-- The one command that answers "why is my group empty". Everything it prints is
-- about what the client is willing to tell the addon, because that is the only
-- thing that ever explains an empty group on this expansion.
--------------------------------------------------------------------------------

local function YesNo(v)
    if v == nil then return "|cff888888unknown|r" end
    return v and "|cff80ff80yes|r" or "|cffff8080no|r"
end

function NAU.Diagnose()
    NAU.Print("v" .. NAU.version .. " diagnostics")
    NAU.Display:RefreshAuraMaps()

    print("  secret values exist: " .. YesNo(NAU.secretsExist))
    print("  auras secret right now: " .. YesNo(NAU.AurasAreSecret()))
    print("  display engine: " .. (NAU.Display.engine or "none"))

    -- Loud and first, because sample icons and real auras look identical on screen
    -- and every other number below is meaningless while these are on.
    if NAU.Display:IsPreviewing() or NAU.Display:IsTesting() then
        print("  |cffff8080SHOWING SAMPLE ICONS, NOT REAL AURAS.|r "
            .. (NAU.Display:IsPreviewing()
                and "Close the options window to see what is really being tracked."
                or "Run |cffffd479/na test|r again to turn the demo off."))
    end

    -- Cooldown and item groups, whose failures look nothing like an aura's.
    if NAU.chargeWrite then
        print("  charge count write: " .. (NAU.chargeWrite == "ok"
            and "|cff80ff80ok|r"
            or "|cffff5555REFUSED|r - the client will not draw that value at all"))
    end
    print("  game's cooldown numbers: " .. YesNo(NAU.WidgetCountdownAvailable())
        .. " |cff888888(on: the swipe draws the countdown, in the middle of the icon."
        .. " off: we draw it where you placed it, and it is blank in combat)|r")

    local u = C_UnitAuras or {}
    print("  AuraContainer frame type: " .. YesNo(NAU.Display.hasEngine))

    -- The bridge is only as good as the Cooldown Manager being switched on, and a
    -- hidden one silently stops updating, so its state is reported rather than
    -- assumed.
    local anyViewer = false
    for _, name in ipairs({ "EssentialCooldownViewer", "UtilityCooldownViewer",
                            "BuffIconCooldownViewer", "BuffBarCooldownViewer" }) do
        local viewer = _G[name]
        if viewer and viewer:IsShown() then anyViewer = true end
    end
    -- Which category tokens this client will actually accept in a filter string.
    -- Asked rather than assumed: the engine's grammar is narrower than the one these
    -- were written against, and an unrecognised token does NOT error - the group just
    -- never matches anything, which is indistinguishable from a broken addon.
    if AuraUtil and AuraUtil.IsValidFilterString then
        local good, bad = {}, {}
        for _, entry in ipairs(NAU.TOKENS or {}) do
            local kind = "HELPFUL"
            local ok, valid = pcall(AuraUtil.IsValidFilterString, kind .. "|" .. entry.key)
            if ok and valid then good[#good + 1] = entry.key
            else bad[#bad + 1] = entry.key end
        end
        if #bad > 0 then
            print("  |cffff8080categories this client REJECTS: " .. table.concat(bad, ", ") .. "|r")
        end
        if #good > 0 then
            print("  |cff80ff80categories accepted: " .. table.concat(good, ", ") .. "|r")
        end
    end

    print("  Cooldown Manager visible: " .. YesNo(anyViewer)
        .. (anyViewer and "" or "  |cff888888(bridge is asleep - spells that rely on it will not show)|r"))
    print("  GetUnitAuras: " .. YesNo(u.GetUnitAuras ~= nil)
        .. "   GetAuraDuration: " .. YesNo(u.GetAuraDuration ~= nil)
        .. "   stack display: " .. YesNo(u.GetAuraApplicationDisplayCount ~= nil))
    print("  by spell id: " .. YesNo(u.GetUnitAuraBySpellID ~= nil)
        .. "   by instance: " .. YesNo(u.GetAuraDataByAuraInstanceID ~= nil)
        .. "   instance ids: " .. YesNo(u.GetUnitAuraInstanceIDs ~= nil))

    print("  groups: " .. #NAU.db.groupOrder)
    for i, id in ipairs(NAU.db.groupOrder) do
        local g = NAU.db.groups[id]
        local shown = NAU.Display:ShownCount(id)
        local wanted = NAU.BuildFilter(g)
        -- Both filters, and loudly when they differ. The engine's grammar is narrower
        -- than the one these tokens were written for, and a token it does not know is
        -- not an error - it simply never matches, leaving a group that looks broken
        -- for no visible reason. Reporting only the intended filter hides exactly the
        -- case worth reporting.
        local effective = g._filter
        local filterText = wanted
        if effective and effective ~= wanted then
            filterText = string.format("%s |cffff8080(engine got: %s)|r", wanted, effective)
        end
        -- "frames built", not "icons". The engine pre-creates frames in batches, so
        -- this is pool capacity rather than matched auras - it read as the latter for
        -- several builds and sent the diagnosis in the wrong direction every time.
        print(string.format("   %d. %s |cff888888[%s]|r %s -> %s frame(s) built%s",
            i, g.name, g.unit, filterText, tostring(shown),
            g.enabled and "" or " |cffff8080disabled|r"))
        -- Which of the three routes actually produced those icons. Without this,
        -- "the spell list is set but I am seeing everything" has no explanation.
        print(string.format("      those icons came from: %s%s|r",
            NAU.Display:ShowingSamples(id) and "|cffff8080" or "|cff8cd2ff",
            g._path or "nothing yet"))

        -- The two ways an engine group shows nothing look identical on screen and
        -- have nothing in common underneath, so they are separated here.
        --
        --   0 frames built  -> nothing matched the filter. A filter or unit problem.
        --   frames built    -> the engine wanted icons and we drew them invisibly.
        --                      A binding or styling problem, on our side.
        if next(NAU.bindReport or {}) then
            local bad = {}
            for name, result in pairs(NAU.bindReport) do
                if result ~= "ok" then bad[#bad + 1] = name .. " " .. result end
            end
            if #bad > 0 then
                print("      |cffff8080aura bindings failed: " .. table.concat(bad, ", ") .. "|r")
            else
                print("      |cff8cd2ffaura bindings: all ok|r")
            end
        end

        -- The group's own configuration calls. These were bare pcalls whose results
        -- went nowhere, so a group could be built and filled and never laid out with
        -- nothing reporting it.
        if next(NAU.groupReport or {}) then
            local gbad = {}
            for name, result in pairs(NAU.groupReport) do
                -- Anything beginning "ok" counts as success. An exact match against
                -- "ok" reported "SetUnit ok (target)" as a failure, which is a
                -- diagnostic telling you the opposite of what it measured.
                if tostring(result):sub(1, 2) ~= "ok" then
                    gbad[#gbad + 1] = name .. " " .. tostring(result)
                end
            end
            print(#gbad > 0
                and ("      |cffff8080group setup failed: " .. table.concat(gbad, ", ") .. "|r")
                or  "      |cff8cd2ffgroup setup: all ok|r")

            -- When the sort call is the one complaining, the enum it wants is printed
            -- rather than guessed at again. Its field names are not documented, and
            -- one round of guessing them has already cost a build.
            if NAU.groupReport.SetAuraGroupSortMethod ~= "ok"
               and type(AuraContainerSortDirection) == "table" then
                local names = {}
                for k, v in pairs(AuraContainerSortDirection) do
                    names[#names + 1] = tostring(k) .. "=" .. tostring(v)
                end
                table.sort(names)
                print("      |cff888888AuraContainerSortDirection: "
                      .. (next(names) and table.concat(names, " ") or "empty") .. "|r")
            end
        end

        -- Where everything actually is. Reached only when the engine says it built
        -- frames, since that is the case where the screen and the addon disagree.
        -- The missing-icons path, when this group uses it. Each counter separates a
        -- different reason the icons might be stuck: never refreshed, the read
        -- refused, or the alpha sink refusing the value.
        if g.spellMode == "missing" and NAU.missReport then
            local R = NAU.missReport
            print(string.format(
                "      missing icons: %d refresh(es), IsShown %d ok / %d threw, alpha %d ok / %d threw",
                R.runs, R.isShownOK, R.isShownThrew, R.sinkOK, R.sinkThrew))
            print(string.format("      last refresh was in combat: %s%s",
                tostring(R.lastInCombat),
                R.lastErr and ("  |cffff8080" .. R.lastErr .. "|r") or ""))
        end

        -- What hide-when-empty last decided, and on what. "unknown" means the client
        -- was not answering, which must never hide the group.
        if NAU.Display.LastAnyUp then
            print("      hide-when-empty last saw: " .. tostring(NAU.Display:LastAnyUp(id)))
        end

        if NAU.SlotReport then
            for _, line in ipairs(NAU.SlotReport(id) or {}) do print("      " .. line) end
        end

        if NAU.GeometryReport then
            local lines = NAU.GeometryReport(id)
            if type(lines) == "table" then
                for _, line in ipairs(lines) do print("      " .. line) end
            else
                print("      " .. tostring(lines))
            end
        end
        if g.spellMode ~= "off" then
            -- Per spell, because the answer differs per spell: Blizzard declassified
            -- a specific list, and a group can easily be half readable. Reporting
            -- one verdict for the whole group would be a lie in the common case.
            local readable, total = 0, 0
            for _, spellID in ipairs(g.spellOrder or {}) do
                if g.spells[spellID] then
                    total = total + 1
                    if NAU.SpellIsReadable(spellID) ~= false then readable = readable + 1 end
                end
            end
            -- "Readable" no longer has anything to do with whether these display -
            -- the engine draws them regardless. It governs one thing, so it is
            -- labelled as that one thing. The old line said a group with nothing
            -- readable "is showing its token filter instead", which stopped being
            -- true at the rewrite and reads as an error about a working group.
            print(string.format("      spell list: %s, %d spell(s) (%d can answer auto-hide)",
                g.spellMode, total, readable))
            -- What is genuinely on the unit right now, so each listed id can be
            -- checked against reality rather than against our assumptions. This is
            -- what catches a *cast* id entered where the aura carries another one,
            -- which is the most common way a spell list ends up showing nothing.
            -- Can this unit be asked about a NAMED spell right now?
            --
            -- This is the question a "missing auras" display rests on. Absence cannot
            -- be shown by the engine - it draws auras that exist and has no binding
            -- for one that does not - so it has to come from a by-id read coming back
            -- empty. That read survives combat on the player, measured. On a target
            -- it is unmeasured, and if it is refused mid-fight then every dot would
            -- read as missing the moment a pull starts.
            --
            -- The catch is that "refused" and "genuinely absent" are the same nil, so
            -- no single reading settles it. Run this with a dot definitely ticking,
            -- once out of combat and once in, and compare the two lines.
            local UA = C_UnitAuras or {}
            if UA.GetUnitAuraBySpellID then
                local present, absent, threw = 0, 0, 0
                for _, spellID in ipairs(g.spellOrder or {}) do
                    if g.spells[spellID] then
                        local ok, aura = pcall(UA.GetUnitAuraBySpellID, g.unit, spellID)
                        if not ok then threw = threw + 1
                        elseif aura then present = present + 1
                        else absent = absent + 1 end
                    end
                end
                print(string.format(
                    "      by-id read on %s: %d present, %d absent, %d threw  |cff888888(in combat: %s)|r",
                    g.unit, present, absent, threw, tostring(InCombatLockdown() and true or false)))
            end

            local liveMap = NAU.AuraMapBySpellID(g, g.unit)
            local matched, unmatched = 0, {}

            for _, spellID in ipairs(g.spellOrder or {}) do
                if g.spells[spellID] then
                    local secrecy = NAU.SpellSecrecy(spellID)
                    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
                    -- Every listed spell displays, whatever its secrecy: the engine
                    -- draws it and the addon never reads the aura. The only thing
                    -- readability still governs is whether hide-when-empty can ask
                    -- about this spell, so that is all this column reports now.
                    --
                    -- It used to print "never readable" and "via Cooldown Manager",
                    -- which described a route this addon no longer takes and read as
                    -- "this spell will not work" about spells that work fine.
                    local how = (secrecy == "never")
                        and "|cffffd479shown; cannot auto-hide|r"
                        or  "|cff80ff80shown by the game|r"

                    -- How many ids this spell is actually being matched on. The
                    -- engine matches the AURA's id, which is frequently not the one
                    -- typed in, so the list is expanded by name before being handed
                    -- over. Showing the count makes that verifiable instead of
                    -- something to take on trust - and a spell expanding to exactly
                    -- one id is the case most likely to silently match nothing.
                    if NAU.RelatedSpellIDs then
                        local related = NAU.RelatedSpellIDs(spellID)
                        local ids, n = {}, 0
                        for rid in pairs(related or {}) do
                            n = n + 1
                            if n <= 4 then ids[#ids + 1] = tostring(rid) end
                        end
                        if n > 1 then
                            how = how .. string.format(" |cff888888[%d ids: %s%s]|r",
                                n, table.concat(ids, ","), n > 4 and ",..." or "")
                        else
                            how = how .. " |cff888888[1 id only]|r"
                        end
                    end

                    -- The lookup uses the aura this id resolves to, but the line
                    -- still reports the id that was entered - that is the one the
                    -- player recognises and would go looking for in the list.
                    local auraID, auraName = NAU.ResolvedNote(spellID)
                    local lookupID = auraID or spellID
                    if auraID then
                        name = (name or "?") .. " |cff8cd2ff-> "
                            .. (auraName or ("aura " .. auraID)) .. "|r"
                    end

                    local live = ""
                    if liveMap then
                        if NAU.MatchListedSpell(liveMap, spellID) then
                            live = "  |cff80ff80on " .. g.unit .. " now|r"
                            matched = matched + 1
                        else
                            live = "  |cff888888not on " .. g.unit .. "|r"
                            unmatched[#unmatched + 1] = spellID
                        end
                    end

                    print(string.format("        |cffffd479%d|r %s - %s%s",
                        spellID, name or "?", how, live))
                end
            end

            if g._viaScan or g._viaDirect or g._viaBridge or g._viaEstimate then
                print(string.format("      matched now: %d by reading the unit, %d direct, %d via Cooldown Manager, %d estimated from your casts",
                    g._viaScan or 0, g._viaDirect or 0, g._viaBridge or 0, g._viaEstimate or 0))
            end

            -- The specific, actionable warning. If the unit visibly has auras and
            -- none of the listed ids are among them, the ids are for something
            -- other than the auras that are up - almost always the cast spell.
            if liveMap and matched == 0 and #unmatched > 0 then
                local anyLive = false
                for _ in pairs(liveMap.byID) do anyLive = true break end
                if anyLive then
                    print("      |cffff8080None of these ids match anything on " .. g.unit
                        .. " right now.|r If the aura IS up, these are probably")
                    print("      |cffff8080cast spell ids and the aura carries a different one.|r Use "
                        .. "|cffffd479/na scan " .. g.unit .. "|r to read the real ones.")
                end
            end
        end
    end
end
