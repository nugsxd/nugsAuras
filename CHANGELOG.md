## 0.43.0

- **A new settings window.** Redrawn from scratch. Your auras stay listed on the left, in
  their groups, whichever page you're on. Drag one on to a group to put it in, or on to a
  heading to take it out.
- **How the spell list works is four pictures now:** categories decide, only these, all but
  these, or always show these.
- Settings for a number you've switched off are hidden, so the pages are shorter.
- Deleting an aura asks first. Deleting a group still keeps the auras inside it.
- A new or copied aura opens its group and scrolls into view.
- The list of items from your bags is no longer cut off at 12.
- "Content" on the Load page is called "Place", and Diagnostics has moved to that page.

## 0.42.1

- **WoW Forever: specs work.** Your spec there is the talent tree with the most points in
  it. "Holy" and "Shadow" are separate choices in the Class list, and auras come and go
  as you respec or swap dual spec. Before, every spec of a class counted as the same one.
- With no talent points spent there's no spec yet, and every aura for your class loads.

## 0.42.0

- **"Always show these" keeps working after you change a setting.** The icons used to
  stay in their missing look until a reload. It also works on your first target after
  logging in when you're already in combat.
- A cooldown aura shows its spells whatever its spell mode was set to before.
- An aura showing both buffs and debuffs no longer loses its debuff filter when the
  game turns down one of the categories.
- **"Use this look everywhere" copies colours properly.** Changing a colour on one aura
  afterwards used to change it on all of them.
- Typing in a box and then clicking another aura saves to the one you typed it for, and
  Escape puts the old text back.
- Reloading in the middle of a boss fight is recognised as being in one.
- Sample icons go away when you lock your auras or a fight starts, and the settings
  window doesn't open in combat, because it fills your auras with samples.
- Previews use your own spells in "Always show these" and cooldown auras.
- Opening a list in combat for the first time no longer eats your key presses.
- **Settings that did nothing are gone.** "Dim auras that are not mine" is removed, and
  wrapping, sorting, icon size, icon limits, categories and stack counts only show for
  the auras they apply to.
- "As they come" sorts by when each aura landed. It used to be the same as "Mine first".
- A timer, count or name with its own font can go back to the aura's font: pick
  "Default" at the top of the list.
- "Move to centre" works on groups.
- Cooldown lists say whether you know each spell instead of "not on target".
- Long dropdown choices, long spell names and the "Right now" line on the Load tab no
  longer get cut off or overlap. "Shadow down" is now "Shadow up", which is what it did.
- Lighter while a raid fills: people joining and leaving no longer rebuilds every aura.

## 0.41.0

- **Your auras get out of the way while flying, in a vehicle and in a pet battle.**
  Take off, climb into a vehicle or start a pet battle and every aura leaves the
  screen; land, get out or finish the battle and they are back exactly as they would
  have been. Flight paths count as flying. Standing on the ground on a flying mount
  does not.

  All three are on by default and each can be switched off on its own, at the bottom
  of the **Load** tab under **Every aura** - they apply to every aura, not just the
  one selected. Like the Right now conditions above them, they only hide: unlocking
  to place your auras, or having the settings window open, still shows everything.

  Works in combat, which matters for vehicle fights: the aura groups are hidden the
  same way a Right now condition hides them, so nothing is rebuilt mid-fight.
  `/na why` now also says whether one of these is what is hiding your auras.

## 0.40.6

- **Updated for patch 12.1.7.** No behaviour changes — this marks the addon as current
  so the client stops reporting it out of date.

## 0.40.5

- `/na why` now shows, for each group, whether the game says its unit exists next to
  whether it returns the unit's name. The display uses the name to decide whether
  your target is there, so if the game withholds the name while the target exists,
  the two answers disagree and this shows it.


## 0.40.4

- **Other players' spec changes no longer rebuild your display.** The game announces a
  spec change for every unit it knows about: party members, arena opponents,
  nameplates, your target, even your soft target. Each one was being treated as your
  own swap and rebuilt every group. The solo shuffle log showed 8 to 15 full rebuilds
  a round, eight of them in one second during combat, where the game refuses to
  build aura slots. Only your own spec change counts now, and like the other rebuild
  triggers it waits for combat to end.


## 0.40.3

- **A running record for solo shuffle.** The events that change what the game lets
  addons read about auras are now logged with their values and kept for the next
  `/reload`: loading in, the PvP-match restriction switching on and off, combat, spec
  swaps, and the game switching its aura data source. Rebuilds and the groups they
  create or retire are logged with them. A snapshot of every group is also taken
  three seconds after the aura data source switches. `/na why` now opens with the
  zone type, the last data-source switch and every restriction state.


## 0.40.2

- **`/na why` now checks the auras themselves.** For each loaded group it lists every
  spell id its slots match and which of them the game reports on the unit. Out of
  combat it also lists the ids of the auras that are actually there, which shows
  when an aura carries an id the group isn't matching.


## 0.40.1

- **`/na why`** reports what every group is doing right now and where it stopped:
  whether it loads on this spec, whether its frame exists and is on screen, its
  slots, and whether any listed spell is up. It prints in chat and is saved for the
  next `/reload`. A snapshot is also kept automatically five seconds after every spec
  swap. Added to track down groups that stop showing after changing spec.


## 0.40.0

- **New Show mode for cooldown groups: "Only while replaced by another spell".** Some
  procs are not buffs. A Trickster rogue capping Escalating Blade gets no aura saying
  Coup de Grace is ready — the finisher is simply *replaced*, and the only sign is that
  the button on the bar is a different spell.

  List the spell you normally press and the group stays empty until a talent turns it
  into something else, then shows that spell's icon. List **Eviscerate** and you get
  Coup de Grace the moment Escalating Blade caps.

  No aura is involved, so there is nothing for the game to withhold: an override is
  plain spell data and answers in combat. This is the reliable way to track the whole
  family of hero talents that read as procs but are built as replacements.
- **Stack thresholds.** On a group set to *Only these*, each spell on the list now has
  a **min stacks** box. Blank shows the spell always; a number keeps its icon parked
  until the aura reaches that many stacks, with its place in the row kept either way.

  **This only works where the game will tell the addon the count, and for a lot of
  spells it will not — in combat especially.** Escalating Blade is one of them. Where
  the count cannot be read the icon shows rather than hides, because an aura that
  vanished because the client went quiet would look exactly like the addon breaking.
  If what you are tracking is a proc rather than a count, the override mode above is
  the one that works.
- **New: `/na stacks`, `/na gate` and `/na engine`.** Between them: whether a spell's
  stack count is readable right now, what the gate decided and what the slot actually
  did about it, and what this client's aura engine will compare for you.
- Removing a spell from a list now clears its threshold too.

## 0.38.0

- **Runs on WoW Forever.** The addon now declares both 12.1.5 and 1.60.1, so one build
  works on retail and on Forever.

  Forever turned out to be the modern engine wearing a 1.x version number — 271 `C_`
  namespaces, secret values, duration objects, all of it. What it does *not* have is
  the deprecated globals retail still ships as shims, and this addon was already
  written against the namespaced forms.
- **Spec load conditions work on WoW Forever.** `GetSpecialization` was reached for
  directly, behind a guard. Forever has removed the deprecated globals that retail
  still ships as shims, so the guard turned "this client does not have that function"
  into "this character has no spec" — and every spec filter silently stopped filtering
  with nothing to show why. It uses `C_SpecializationInfo` now, with the old global
  only as a fallback.


## 0.37.2

- **Updated for patch 12.1.5.** No behaviour changes — this marks the addon as current
  so the client stops reporting it out of date.


## 0.37.1

- **Fixed an error thrown on every action bar hover.**

  The addon puts a spell id on tooltips across the game, and checks first whether
  another addon has already added one — by reading the tooltip's existing lines and
  searching them for the number.

  A tooltip line's text can be a **secret string** on 12.1. A secret may be shown and
  never examined: comparing one, searching one, or indexing one to call a method on it
  is a hard error. So the moment another addon put a secret line on a tooltip, hovering
  an action button threw — from inside Blizzard's tooltip handler, which is the hardest
  possible place for a player to attribute it to the addon that caused it.

  Every read and every comparison in that check is guarded now, and an unreadable line
  no longer ends the scan: it is still a line, and the readable ones under it are the
  ones the guard exists to find.


## 0.37.0

- **The progress bar is parked.** "Show as" offers Icon or Text.

  Parked, not deleted: the drawing, the drain binding and the bar's width, height and
  colour are all still in the addon and still work. What it does not have is a way to
  be chosen. It was the least finished of the three, and this release is about getting
  the other two right.

- **A group already set to a bar becomes an icon**, and its bar width, height and
  colour are left on disk exactly as they were — so if the bar comes back, nothing has
  to be set up again.

- `bar` is normalised away everywhere it can arrive — the setter, the mode reader and
  the login migration — so a profile string cannot leave a group drawing something with
  no way to configure it. Those three now agree for **every** combination, including
  `bar + text`, which the mode reader and the migration briefly disagreed about: one
  said text, the other made it an icon, so an imported profile would have drawn one
  thing and the next login another.

- The "nothing is switched on to draw" warning is gone with the state it warned about.
  Show as is a single choice and always answers one of the two.


## 0.36.0

- **Icon, Text and Progress bar are one choice now, not three checkboxes.** Icon and
  text combined into a square icon with the name beside it, and it never looked right.

  It never *worked* right either, and that is the more interesting half: the pair
  needed its own geometry in every path that draws anything — a name inset by the
  icon's width, a countdown reserving a strip on the right, a swipe sized to the icon
  rather than the element. Every one of those was a branch only that combination took,
  and a run of the layout bugs from the last few versions came out of them. All of it
  is gone rather than fixed.

  Three checkboxes also invited a state with all of them off: a group that loads,
  watches its unit, and shows nothing — indistinguishable from a bug.

- **Groups already set to icon + text collapse to the icon**, which changes as little
  as possible: that pair *already* reported itself as an icon, so the element size, the
  swipe and the two numbers all keep answering exactly what they answered before. The
  only difference is the name no longer drawn beside it.

- The rule still lives in one place in the model rather than in the control, because a
  profile string or an older saved variable can arrive in a state the control would
  never have allowed.

- The hint under the picker now describes the mode you have chosen instead of listing
  all three.

- Ten assertions on the exclusivity and the migration, verified to fail without it.


## 0.35.1

- **The size sliders stop where the font stops.** 0.35.0 let them run to 200 and
  printed *"font stops at 120"* when you went past — which is a worse answer than not
  offering the last eighty at all.

  The end of the slider moves with the font, because the limit belongs to the font
  file: pick a face that stops at 90 and the slider stops at 90. A fixed maximum would
  be wrong for somebody either way round — too short for the stock fonts, or too long
  for a face out of LibSharedMedia.

- Applies to all four size controls: the label, the countdown, the stack count and the
  shared default.

- A size already stored above what the current font can draw is kept rather than
  overwritten — switch to a bigger face and it comes back — but the slider no longer
  shows a number it cannot reach.


## 0.35.0

- **The size cap is measured, and the box stops where the text does.**

  `SetFont` takes any number and then draws at whatever the font file can manage, so
  asking for 200 and being handed 120 is completely silent — while everything sized
  *from* the number keeps growing. That is the box ballooning around text that has
  stopped getting bigger, with the words pinned to its left.

  `GetFont` reports what was really applied, so the limit is now found by asking the
  client rather than hardcoding a number. It belongs to the font **file**, not the
  client, so a face out of LibSharedMedia can stop somewhere the stock ones do not —
  which is exactly why it could not be a constant.

  Past the cap nothing changes at all now, and the Size slider says so: *"140 (font
  stops at 120)"*. Dragging past the limit used to look like the addon ignoring you.

- **Drop shadows**, on all three pieces of text — the label, the countdown and the
  stack count. Colour, and an offset you move where you like.

  It is a property of the font string rather than a second copy of the text drawn
  behind it, so it costs nothing and cannot drift out of step with the words it belongs
  to. Off by default, and stored as a real `false` — settings turned off by removing
  their key get handed back on at the next login, which has been through here before.

- Seven assertions on the cap, against a font string that clamps the way a real file
  does, verified to fail without the clamping.


## 0.34.0

- **Text width and height are gone. Size does the job, and goes to 200.**

  They sized the *box*, and the box was never the thing worth changing — a font string
  cannot be stretched, so a bigger box was the same words with more space around them.
  Two controls that looked like they should do something and didn't are worse than one
  that does.

- **A big size no longer makes the words disappear off the end.** The label was
  anchored on both sides, which makes a font string exactly as wide as its button and
  clips anything longer at the edge. So raising the size past what the box could hold
  cut the caption off rather than growing it. In text mode it is anchored on one side
  now and draws at whatever width it needs.

- The element the group lays out is sized from the text size too, so a 200pt call-out
  is not sitting in a box built for 12pt.


## 0.33.0

- **Text on its own carries no countdown and no stack count.** Text is a line of words
  that appears when something is true — a call-out, not a tracker — and the two numbers
  crowded in beside it were most of what made it read as an icon's label. Both blocks
  disappear from the Look tab in text mode, with a line saying where they went.

  Not a setting. "Text with a timer on it" is an icon aura with the icon switched off,
  and the way to ask for that is to turn the icon on.

- **Text height sizes the text**, rather than only the box around it. Zero is still
  automatic — there the box is built *from* the text size, and deriving each from the
  other in both directions is a loop.

- **Text width shrinks a caption that would run past the edge**, instead of clipping
  it.

  What it cannot do, stated plainly: **WoW scales a font string uniformly and only
  uniformly.** `SetTextHeight` changes the size, `SetTextScale` multiplies it, and
  there is no way to stretch glyphs wide-and-short. Width and height cannot pull the
  letters into a different shape and this does not pretend otherwise.

  The shrink also runs only on text *you* typed. Without a caption the words are handed
  over by the engine, and measuring them is measuring a secret, which 12.1 refuses — so
  a bound spell name is sized and then left alone.

- The countdown no longer reserves 40px beside the label in a mode that has no
  countdown.

- Twenty-three assertions across the new rules, including the secret-measurement one.


## 0.32.2

- **The cooldown swipe no longer draws over text.** 0.32.1 fixed this in one place and
  missed three: the sweep is decided by *four* separate paths — the live aura binding,
  the cooldown painter, the item painter and the preview — and only the binding checked
  the display mode. The other three asked "is the swipe switched on", which is true in
  every mode, so a text aura got a dark wedge drawn across its words. That is the wide
  black rectangle with the diagonal edge.

  It is now one rule, in one place, asked by all four. Bars are covered by the same
  rule: a bar's drain *is* its sweep, and running both was two answers to one question
  drawn on top of each other.

- Nine assertions on it, verified to fail against the old "is it switched on" test.


## 0.32.1

- **Text mode is text now.** An aura set to Text alone was drawing its spell icon
  stretched across the whole element with the words on top of it — the icon background
  you could see. The branch that positions the icon read "not a bar, and not an icon
  with text beside it", which swept up text-only along with icon-only and gave it
  `SetAllPoints` and `Show`.

  Text-only now draws no icon, no cooldown swipe, and no border. The swipe and the
  border both belong to the icon, and a group switched from Icon to Text kept those
  settings — the checkboxes are not even on screen in text mode — so they went on
  drawing a sweep and a box around the words.

- **Font sizes go to 72** everywhere: the default font, the text label, the countdown
  and the stack count. They were capped at 24, and the label at 32.

- **Text height is settable**, alongside the width it already had. Zero means
  automatic, and automatic is worked out from the **label's own size** rather than the
  group's shared one — a name set to 72pt inside a box built from the 12pt default is
  a clipped name.

- **The countdown no longer reserves space that nothing uses.** The label always gave
  up 40px on its right for the timer, whether or not the timer was switched on, so a
  text-only aura with no countdown was squeezed into a box 40px narrower than the one
  it asked for.

- Seven assertions on the size of the box each mode draws in, verified to fail against
  the old behaviour.


## 0.32.0

- **The text line is its own thing now, with its own everything.** Custom words or the
  spell's own name, and its own colour, font, size and outline — none of it shared with
  the countdown or the stack count.

  It was drawn in the shared font and, worse, in the **timer's colour**. So recolouring
  the countdown silently recoloured the spell name with it, and a white name over an
  orange timer simply could not be expressed. That was never a decision, it was a line
  of code reaching for the nearest colour that existed.

- **Type anything you like, or leave it empty for the spell's name.** Empty is the
  default and the reason most people turn text on at all. Anything typed replaces it —
  useful where a spell's own name is long, or says something less useful than you would
  write yourself.

  Custom words are a plain string, so the engine's name binding is deliberately *not*
  made when you set one: binding as well would let the engine overwrite what you typed.

- Shown for **progress bars too**, which draw the same line along the bar.

- The caption shows up in the preview as well as on the real thing, in every mode —
  aura, cooldown and item. Four different places write that line, and a caption that
  worked in three of them would read as a bug in the fourth rather than as a setting
  that only half applies.

- Typing is committed on Enter **and** on clicking away, so text you typed and then
  clicked out of is not silently thrown away.

- "Use this look for every group" copies the font, size, outline and colour, but not
  the words. The look is a look; the words are what that particular aura says.


## 0.31.0

- **How an aura is drawn has its own tab now**, second in the row, and it renames
  itself to match: Icon, Text or Bar, and Display when more than one is on. A tab
  called "Icon" holding bar width and bar colour would be wrong exactly when somebody
  most needs it to be right. Its width is fixed to the longest of those names, so
  ticking a mode does not shove every tab after it sideways.

- **Bar width, bar height and text width moved off "What to show".** They were three
  sliders under a checkbox on the tab people open first, and they are adjustments to a
  mode rather than part of choosing one. Bar colour joined them, from the Look tab.

- **Look is just the text now** — the icon, border and placeholder settings went to
  the new tab.

- **Time remaining and Stack count are side-by-side columns**, starting at the same
  height so reading across compares the same setting on both.

- **Their settings are always on screen, whether the number is switched on or not.**
  Every one of them used to appear only once its number was ticked, so the tab
  rearranged itself under the cursor as you worked, and you could not see what turning
  one on would give you. A single switch at the top of each column decides whether the
  number is drawn; everything under it is set up ready either way.

  The one thing still hidden is the x/y pair while the position is on Automatic, where
  they genuinely do nothing.

- The default font moved below both columns, with a line saying what it is: what both
  numbers use unless they override it, and the font the aura's name is drawn in.


## 0.30.0

- **Every movable window in this addon now uses one shared drag installer.**

  "The window sticks to the cursor" / "the window jumps when I grab the title bar"
  has been fixed four times across this family and come back every time. Each fix
  named a *path* by which a move could be left running - hidden mid-drag, a guard
  thrown away by a later `SetScript`, a click swallowed by a dropdown - closed that
  one path, and lived in its own handler, leaving every other frame untouched.

  The shared installer names no path. It asserts the thing that is true whatever the
  path was: **a frame nobody is holding must not be moving**, re-checked every frame.
  Anything that survives - known or unknown - is over on the next one. Starting a move
  also stops any previous one first, because `StartMoving` on an already-moving frame
  re-bases the move onto the cursor, which is exactly what the jump looked like.

- **And it measures.** If a frame ever moves by an amount the cursor did not ask for,
  it now says so in chat with the numbers - how far, what it was anchored to, whether
  a move was already running, and what was under the cursor. Silent otherwise.


## 0.29.0

- **The window drag, rebuilt around an invariant instead of another fix.**

  This bug has been "fixed" four times and come back four times, and every fix had the
  same shape: it named a *path* by which a move could be left running — hidden
  mid-drag, a hook thrown away by a later `SetScript`, a list row restructured under
  the cursor, a click swallowed by a dropdown's catcher — and closed that one path.
  There was always another path.

  This one names no path. It asserts the thing that is true whatever the path was:
  **a window nobody is holding must not be moving.** That is checked every frame the
  window is open, so a move that survives anything at all — known or not, understood
  or not — is over on the next frame.

  Around it: starting a move now stops any previous one *first*, because calling
  `StartMoving` on a frame that is already moving re-bases the running move onto the
  cursor, which is exactly what "it jumps when I grab the title bar" looks like. Plus
  the existing stops on hide and on show, which cover the one gap the invariant has —
  a hidden frame is not given `OnUpdate` either.

- **One function installs all of it, used by every movable window here.** The settings
  window and the move bar had separate copies of this logic, and "three fixes in three
  handlers, each leaving the others alone" is the literal history of this bug. The
  move bar is the likeliest frame in the addon to be hidden mid-move — the settings
  window hides it the instant it opens — and it had none of the guards.

- **And it measures.** Being wrong about the cause four times is enough. If the window
  ever moves by an amount the cursor did not ask for, it now says so in chat with the
  numbers: how far it jumped, what it was anchored to, whether a move was already
  running, and what was under the cursor at the time. Silent otherwise.

- `dragcheck.js` caught a new `HOOKKILL` in this very change, on the line that
  introduced it, before it ever ran. That is the rule paying for itself.

## 0.28.1

- **The class list expands as you tick, without closing it.** The popup read its rows
  once when it opened, so ticking a class changed the answer underneath a list that
  was still showing the old snapshot — the specs only turned up if you closed the
  dropdown and opened it again, which reads as the option not working. It re-reads
  after every tick now, and re-measures its height with it.

- **Ticking no longer throws the list back to the top.** It was resetting the scroll
  on every redraw, which is invisible on a short list and infuriating on thirteen
  classes — worst in the one list where ticking a row *adds* rows. Lists that close
  when you pick from them still reopen at the top, which is what you want there.

## 0.28.0

- **Class and spec are one list.** Tick a class and its specs appear indented
  underneath it in the same dropdown; tick the ones you want, or none of them to mean
  every spec of that class. Ticking a spec ticks its class, and unticking a class
  takes its specs with it.

- **Every class's specs, from any character.** The specs come out of the client's own
  class table now instead of off the player, so Holy Priest is selectable while you
  are standing on a paladin. The old picker could only ever list the specs of whoever
  was logged in — so a group set up on one character showed a different one a spec
  filter with nothing ticked, which reads as "loads on no specs at all", and could not
  be corrected from there even once you had worked out what it meant. That is gone,
  and so is the note that used to explain it.

- **A spec no longer filters classes it has nothing to do with.** Specs were one flat
  set with no class beside them, so "Retribution" also quietly meant "and never on my
  priest, my druid or anything else" — because no other character's spec was in the
  set either. Specs are scoped to their own class now: the set only has a say when it
  names a spec of the class being asked about. Tick Paladin and Priest, narrow only
  the priest, and the paladin still loads on all three of its specs.

  Existing groups are migrated so they keep doing exactly what they did — a spec
  filter with no class recorded has its class written down on the next login, because
  without it the new rule would let the group start loading on every *other* class.

- Both halves are tested: **25 assertions** on the load rule, including the failure
  this could have introduced rather than only the one it fixes, and verified to fail
  against the old rule. In the release gate.

## 0.27.0

- **The window jumping when you grab the title bar: found it, and it is not what
  anybody was looking at.** The guard that stops a drag left running when the window
  is hidden mid-move had never run once. It was written as
  `HookScript("OnHide", ...)` where the title bar is built, and `BuildWindow` calls
  `SetScript("OnHide", ...)` eight hundred lines further down — and `SetScript`
  replaces the entire handler, hooks included. So the move stayed live after the
  window hid on a pull, the frame was already tracking the cursor, and grabbing the
  bar re-based that move onto the pointer. That is the jump. The handler that was
  discarding the guard now runs it first, and a move left running is also cleared on
  the way back in, so a stuck state cannot outlive a single open.

- This is the **second** time that exact mechanism has silently killed a fix in this
  file — the 0.15.1 attempt at the same bug died the same way. So it is now a checker
  rule rather than something to remember: `HOOKKILL` in `dragcheck.js`. It found six
  more dead guards across five other addons, all shipped this session, all fixed.

- **Time remaining and Stack count each have a complete section on the Look tab.**
  Position, inside or outside the icon, x and y, colour, font, size and outline, all
  in one place per element. Where a number sat and what it looked like used to be
  split across two parts of the tab under headings with the same names, so setting up
  one piece of text meant working in two places and reading labels carefully enough to
  keep the timer's controls apart from the stack count's.

- **Text can sit outside the icon.** "Top" puts the number's bottom edge on the icon's
  top edge, so it sits above and touching, and the offsets work from there exactly as
  they do inside. Centre has no outside and does not offer the choice.

- **Exact coordinates on the Layout tab**, as a slider and a box you can type into.
  Dragging is the fast way to get roughly right; it cannot do "sixteen pixels in from
  the left, the same as the bar underneath", which is a thing people actually want.
  A typed number is used exactly as typed.

  Typing a coordinate for a **group** moves its auras, keeping their arrangement to
  the pixel — a group has no position of its own, it is the box around what is in it,
  so anything written to it would be recomputed away a moment later.

- **Snap to a grid while dragging**, off by default, one setting for the whole addon
  rather than one per group. A group snaps as a whole — the auras inside keep their
  arrangement to the pixel, because the container is put on the grid while they are
  still riding it rather than each of them being rounded on its own.

- **Spec is a dropdown now, under Class.** It was the only control on the Load tab
  that was not a picker, so the setting people come here for looked like a different
  sort of thing from everything around it — and it sat above the class it belongs
  under. Nothing ticked still means any. This also drops a rule that only existed to
  prop the checkboxes up: unticking one spec used to have to write out all the others
  first, and with account-wide settings that "tick everything" step could quietly
  wipe spec choices belonging to another character.

- **Removed the "When to show" section** on the Layout tab. It held one checkbox whose
  heading promised something much larger than it did, and whose two states are almost
  impossible to tell apart: an empty group draws no icons and no background either
  way. Hiding an empty spell list is simply what a spell list does now — the same
  machinery, still limited to ordered lists, still never hiding during a fight.

- **Removed the stale note under Class** on the Load tab. It said settings were per
  character, which stopped being true in 0.14.0.

## 0.26.1

- **The hints under Right now are gone.** Each row states both of its answers in full
  now, so a footnote under it was repeating the control in worse words. The readout
  below still reports the one thing the rows cannot: that this window being open is
  why an aura you have just filtered out is still on screen.

- **A spec filter can name specs this class does not have**, because settings are
  shared across characters and those boxes only list the specs of whoever you are
  logged in as. The tab says so now. Without it the aura read as "loads on no specs at
  all" - true where you are standing, and not the whole truth, since it loads fine on
  the character it was set up for. Somebody would untick and retick their way around a
  filter that was never wrong.

## 0.26.0

**Right now conditions did nothing on cooldown and item groups.**

The check that applies them sat *below* the two `return`s that draw a cooldown group
and an item group, so neither ever reached it. Setting **Mounted** on a tracked potion
and watching it stay on screen was exactly that - the condition was correct and was
never consulted. It is checked above those branches now.

**Every condition says its own two answers in full.** They shared one ignore / yes /
no, and "Mounted: no" is not a sentence anybody can read confidently - no what? Not
mounted, or do not check? Each row now reads as one statement:

- Combat - *Only in combat* / *Only out of combat*
- Boss fight - *Only during a boss fight* / *Only outside a boss fight*
- Alive - *Only while alive* / *Only while dead*
- Mounted - *Only while mounted* / *Only while not mounted*

**And the tab admits why testing them looks broken.** Everything is drawn while the
options window is open so you can place it, which means a Right now condition can be
working perfectly and the aura still be on screen in front of you. The readout said
"loaded but hidden" while you could plainly see it; it now says it *would* be hidden
and is only visible because the window is open, and the tab says to close it to test.

## 0.25.2

**The drag bug that keeps coming back, found.**

Right-clicking a row to disable it and then failing to drag the window was the
reproduction, and the right-click was only how it got triggered.

**A frame hidden between `StartMoving` and `StopMovingOrSizing` never receives
`OnDragStop`** - no drag script is delivered to a hidden frame. The move is then still
live: the window follows the cursor with no button held, and nothing on screen says
why. Every per-frame check passed the whole time, because `OnDragStart` and
`OnDragStop` are both present and both correct. The missing piece was an `OnHide` that
stops the move anyway.

This window hides itself on a pull and hides and re-shows whenever the groups are
unlocked, so being hidden mid-drag was never a corner case here.

- **Both the options window and every group frame now stop moving when hidden.**
- **List rows drop the drag they were carrying when hidden**, so a rebuild during a
  drag cannot leave the next click moving something nobody asked to move.
- **Right-click to disable is gone.** It restructured the list while the mouse was
  down on a row - re-anchoring, re-indexing and sometimes hiding the very frame being
  clicked. It was also a hidden gesture that changed a setting, when Enabled has a
  checkbox on the Load tab and the eye is on the row itself.

`dragcheck` gained a **HIDDENMOVE** rule for this, and it was verified by removing the
fix and confirming it fires. Unlike the "something is anchored over the title bar"
case, this one *is* statically checkable, so it belongs in the gate rather than in the
runtime check.

### 0.25.1

**Disabled now means disabled, everywhere.**

- **Disabled auras sit under Not loaded.** The split was asking `GroupLoads` alone,
  which does not consider whether the thing is switched on - so the bluntest reason an
  aura is not running was the one reason that heading did not cover.

- **Disabling turns its visibility off with it.** Switching something off and still
  having it on screen while you place things is not a state anybody means to be in.

- **But the eye can still bring it back.** It is a default, not a lock: turn *show
  while placing* back on and a disabled aura - or one that does not load on this spec -
  appears while the groups are unlocked, so it can be positioned. Being unable to see
  a thing in order to place it is the reason that override exists at all.

  Frames are built for those while placing and are not built otherwise, which is the
  arrangement that keeps a group that does not load from costing anything the rest of
  the time.

## 0.25.0

**One list, not two.**

Item mode had a *Tracking* block of its own and *In this group* underneath it, and
having both on screen made the tab read as though items and spells were different
kinds of thing. They are the same thing: what this aura is watching, in the order it
draws them.

- **Tracking is gone.** *In this group* renders items now, so there is one list and
  one place to remove from.
- **Reorder buttons come along for free.** Items can be moved up and down like spells
  could, which they could not before.
- A trinket slot shows as the slot with what it currently holds, and says *follows
  your gear*. An item shows its bag count.

The rows are one shape for both modes rather than two sets - the only thing that
differed was which list the buttons act on, and that is one branch inside three
handlers instead of a second set of rows with a second set of bugs.

*In this group* was also never hidden in item mode, which is what put both blocks on
screen at once in the first place.

## 0.24.2

- **Spell id tooltips are a button in the bottom right**, reading **Show spell id
  tooltips** or **Hide spell id tooltips**, instead of a checkbox on the Spells tab.

  It never belonged there: it is not a property of an aura, or of the spell list, or
  of anything else on that tab - it changes how the whole game's tooltips read. A
  window-level switch belongs at window level, and it is the thing you flip on to find
  an id and off again once you have it, which wants one click and no navigating.

  The label says what pressing it will *do* rather than what the state is. "Show"
  while they are hidden reads unambiguously; a checkbox in a corner leaves you working
  out which way round it is.

## 0.24.1

**The Spells tab on an item group was a pile-up.**

Three separate causes, all mine:

- **The two item lists were never registered as self-sizing.** The column asks a
  block how tall it turned out to be only for blocks the panel knows about, and the
  bag picker and the tracked list were not on that list - so both kept the 1px height
  they declare and everything below them drew into the same few pixels. The mechanism
  already existed for the spell list; the new blocks simply were not added to it.

- **The unit scanner was still on screen.** Its heading was hidden in item mode and
  the scanner itself, its row of controls and its results were not - a whole block of
  spell machinery underneath a list of potions.

- **The bag list was unbounded.** A full bag is forty consumables, which pushed the
  tracked list and the id box somewhere nobody would scroll to find. It is capped at
  twelve now, says how many more there are, and **the box at the bottom filters it** -
  which is what makes a cap reasonable rather than a limitation. In item mode that box
  narrows your bags or takes an item id; it no longer runs a spell search.

## 0.24.0

**A spell that turns into another spell is now followed.**

Judgment becomes Hammer of Wrath under Avenging Wrath. That replacement is a
**different spell id with its own cooldown**, so a tracker holding the original was
asking the client about a spell that was not on your bars - and getting an answer
about nothing. The icon sat there looking like it was tracking and never caught up
again.

Cooldown rows now resolve through `C_Spell.GetOverrideSpell` on every pass, so the
row shows the live spell's icon, name, cooldown, charges and usability - exactly what
your action bar does with the same button.

Never cached, deliberately: which spell you are holding changes with a buff, a talent
or a form. It is the most volatile thing in the file, and a cached answer would go
wrong in precisely the moment this exists to handle.

Whether you *know* the spell is still asked of the one you listed. You know Judgment;
Hammer of Wrath is something Judgment temporarily is, and asking whether you know
*that* would hide the row for everyone without the buff up.

`/na cdprobe` says when a spell is currently replaced, and by what.

## 0.23.2

**Charge counts stopping partway through a session.**

"Does this spell have charges" has to be cached, because `maxCharges > 1` is a
comparison and comparing a secret throws - so the question is answered while the
numbers are readable and remembered.

It was also being answered `false` whenever the CALL failed, rather than only when
maxCharges came back readable and equal to one. So a single transient nil - the call
not answering for a moment, or answering differently the instant a fight started -
marked the spell as having no charges **for the rest of the session**, and every later
frame returned early on that. The count disappeared and could only come back with a
reload. Which is exactly "it shows them properly and then bugs out".

A failed read is now "cannot know right now" and touches nothing. Blanking for one
frame is nothing; poisoning the answer for a session is not.

## 0.23.1

- **The countdown stopped hopping between two places.** It was picking a renderer per
  frame - our own text where the seconds were readable, the cooldown swipe's own
  numbers where they were not - and those two draw in different places. Every time
  readability flipped, the number moved, which in combat is constantly.

  It now picks one from the game's own *Show cooldown numbers* setting, which nobody
  changes mid-pull: on, and the swipe draws it in the middle; off, and we draw it
  where the anchor settings say and it is blank in combat. `/na diag` reports which.

- **A refused text write blanks rather than leaving the last value.** `SetText` can be
  refused for a value the client is withholding, and a refused write leaves whatever
  was there - so a count that stopped being writable showed its last readable number
  for the rest of the fight. A number that looks live and is not is the worst thing a
  tracker can draw.

## 0.23.0

**"I cannot press this" has more than one reason, and now they look different.**

On cooldown was the only one being shown. Final Verdict with no Holy Power is not on
cooldown - it is simply not castable - and the display had it lit and ready when it
was neither.

- **Desaturated** still means *on cooldown*.
- **Tinted** now means *cannot cast it right now*: not enough resource, out of range,
  wrong form, silenced. Two reasons want two answers, or the icon has told you
  nothing you did not already know.

`Dim when I cannot cast it` on cooldown groups, `Dim when I cannot use it` on item
ones. Both on by default.

**It works in combat**, which is the part worth explaining. `IsSpellUsable` answers
with booleans, and a secret boolean may not even be *truth-tested* - a boolean's
truthiness is its value, so branching on one is exactly the leak the system exists to
prevent. So this never branches on it. The answer goes straight to
`SetVertexColorFromBoolean`, a display sink that takes a secret and picks one of two
colours inside the widget. Same trick as the duration object, for a different shape of
value.

## 0.22.0

- **Spell and item ids on tooltips everywhere in the game**, not just in this window:
  your action bars, the spellbook, a debuff on your target, an item in your bags.
  That is where you actually meet a spell you want to track, and putting the id only
  in our own window meant knowing it before you could look it up.

  Skipped when another addon already shows the same id - EllesmereUI ships the same
  feature, and two "SpellID" lines is a bug report. Matched on the value rather than
  the label, because the labels vary and the number is the thing that would be
  duplicated.

## 0.21.2

**Charges work in combat after all, and the mistake was mine.**

Measuring said `currentCharges` is withheld the moment a fight starts, and I was
about to remove the option on that basis. Reading BigWigs first - which shows the
raid battle-res count perfectly well - showed two things:

- **Battle-res charges are not secret.** `BigWigs_Plugins/BattleRes.lua` runs
  `currentCharges == 0`, `SetFormattedText(fmt, currentCharges)` and
  `currentCharges > previousCharges`. Every one of those throws on a secret value, so
  Rebirth's charges are plain. Blizzard exposes that one deliberately.
- **A secret number can still be displayed.** It may be handed to `SetText`; it may
  only never be measured, compared, concatenated or formatted. The addon was running
  the value through `Plain()` first, which turns a secret into nil, and then drawing
  the nil. **The number was there the whole time and we were throwing it away.**

So charges show in combat now, passed through untouched. Three different mechanisms,
which is why the answers looked contradictory: debuff stacks come from the engine's
`SetApplicationCount` binding, battle res is a plain read, and your own spell charges
are a secret handed straight to a font string.

Also: **the sweep now tries `GetSpellChargeDuration`** as well as the cooldown one. A
charge spell usually has no cooldown running while it still has a spare - what is
ticking is the recharge - so a swipe driven only by the cooldown showed nothing for
most of its life.

**Removed "Hide stacks below N"**, which never worked and could not: the engine pushes
the count into the font string and the addon never sees a number to compare.

## 0.21.0

**Trinkets and consumables.**

**Watch -> Trinkets and consumables.** A bag picker (consumables only - a list with
every reagent and quest item in it would bury the four potions you are looking for),
an item-id box, and the two trinket slots.

The trinket slots track the SLOT, not a trinket, so they follow whatever you have
equipped instead of needing to be set up again after every gear change. They also go
through `GetInventoryItemCooldown` by slot: asking about a trinket by its item id
answers for the copy in your bags, which is usually no copy at all.

Each icon shows the item, how many you have, and its cooldown when you use one.
Hiding at zero is off by default - a greyed icon telling you that you are out of
healthstones is more use than nothing where one used to be.

**Time remaining and stack count have separate sections**, each with its own colour,
font, size and outline on top of the anchor and offsets. Blank and zero mean "same as
above", so nothing already built moves.

## 0.20.0

**Cooldowns: fixed, and now with text and charges.**

### The fixes

Both symptoms - no sweep, and *Only when ready* never removing anything - were one
cause: `ready` came back true no matter what, so nothing greyed, nothing hid, and the
swipe never mattered.

- **The cooldown read handles both API shapes.** `GetSpellCooldown` returns a table
  (`isActive`, `isOnGCD`) on this client and returned four plain values on older ones.
  Only the table was handled, and reading a table off a client that returns the other
  gives "ready" forever.
- **The global cooldown is no longer a cooldown.** Every spell is briefly unavailable
  after any cast; without excluding the GCD the whole row greys out for a second and a
  half on every global.
- **The sweep has a fallback.** The duration object is preferred and is the only route
  that works in combat; plain start/duration is used where it does not exist. The
  Cooldown is hidden when neither worked, so a stale sweep is never left up.
- **A 0.25 second tick, only while a cooldown group is on screen.**
  `SPELL_UPDATE_COOLDOWN` is dependable for a cooldown starting and is not for one
  finishing - which is the exact moment *Only when ready* needs to notice.

### Text and stacks

Both work on cooldown groups now: **the timer is the time remaining, and stacks are
charges.** A spell with no charges shows no number, so a plain cooldown does not
display "1".

The countdown takes whichever route can answer. The addon draws it from real numbers
where they are readable, and inside an encounter - where the seconds are withheld -
the **cooldown swipe's own numbers** are switched on instead, because the widget holds
the duration and can draw what Lua is not allowed to see. Never both at once.

### Text placement

**Timer at** and **Stacks at**: centre, any edge, any corner, plus an offset across
and up. The anchor is the corner of the text *and* the corner of the icon it sits on,
so "Top right" puts the number's top-right on the icon's.

Defaults to **Automatic**, which keeps whatever the display mode already chose - the
timer under an icon, to the right of a bar - so nothing anybody has already built
moves. The offsets only appear once a real anchor is picked, because until then they
would do nothing.

## 0.19.0

**Track your own cooldowns, not just auras.**

An aura is something sitting on a unit. "Can I press Intercession, and if not how
long" is not that - nothing is on anybody - so it is a different thing to *watch*
rather than another unit to watch it on.

**What to show -> Watch: My own spell cooldowns.** The Spells tab list drives it, the
same list that drives everything else, because "which spells" is the same question
either way. Then: show always, only when ready, or only while on cooldown; grey the
icon while it runs; hide spells this character does not have.

What the client will and will not answer, measured rather than assumed:

- `GetSpellCooldown(id)` - `isActive` is never secret, so **"is it ready" works inside
  an encounter**.
- `GetSpellCooldownDuration(id)` returns a duration **object** that goes straight into
  the Cooldown widget and animates itself, so **the sweep is exact in combat** - Lua
  never learns the number.
- `startTime` and `duration` *are* withheld in combat, so there is deliberately **no
  countdown text**. A number that is right out of combat and blank inside one reads as
  broken; the sweep says the same thing and always works.

Known-checks use `IsSpellKnownOrInSpellBook`, which covers an ability granted
temporarily and one a talent has transformed - both of which are exactly the spells
people track.

Cooldown groups register no unit aura events and build no aura container. They also
only register `SPELL_UPDATE_COOLDOWN` when one actually exists; it fires on every
global cooldown and an addon with no cooldown group has no reason to hear any of it.

### Spell tooltips on hover

Hover any spell row - in the search results or in the list - for the game's own
tooltip with the spell id on the end. This is what makes the search usable rather than
merely possible: "kick" matches 138 spells and their *names* cannot tell them apart,
while the tooltip does instantly. On by default, toggleable on the Spells tab.

### Categories have a name now

The spell-list mode called **Off** is called **Categories decide**. "Off" described
what the spell list was doing and left you to work out what was deciding instead -
which is most of why nobody could find where categories belonged. They belong to that
mode, and it is the only mode that uses them.

## 0.18.0

**3.7 MB, down from 5.0 MB. Only spells that are aimed at somebody.**

124,615 names, 256,967 spell ids, client build 69587.

The junk in a search was never badly named - "kick can", "kick door" and "kickable
keg" are real spells with real names and real icons. They are world interaction, and
nothing about a name says so.

So the client was asked instead of guessed at. `/na spellprobe` runs a labelled set of
tracked spells and a labelled set of interaction spells past every readable property
and scores which ones separate them:

```
             harmful   helpful   either
  tracked      4/8       4/8      8/8
  junk         0/6       0/6      0/6
```

**`IsSpellHarmful(id) or IsSpellHelpful(id)`.** It is the union that separates, which
is why neither half looked conclusive alone - a spell worth tracking is aimed at a
friend or an enemy, and an interaction spell is aimed at nobody. That drops 44,114
names and 1.3 MB.

**What it costs.** A handful of fight-related casts are not technically aimed at
anyone and go with it - *Afflicted Cry* and *Tyrannical* are the two found by checking
44 known raid and Mythic+ debuffs against the filter, of which 39 survived. They can
still be added by id. The scan now keeps the rejected spells as well as the accepted
ones, so that check runs offline instead of costing a rescan.

Two other hypotheses died on the way here, both mine and both confident:
*description length* separated 2/8, and the *missing-icon* filter was worth 1.7%.
Neither survived contact with the numbers, which is why this one was measured before
it was written.

## 0.17.3

**5.0 MB, down from 6.3 MB, and no table on top of it.**

160,707 names, 359,112 spell ids, client build 69587.

- **30,330 internal spells filtered**, up from 20,368. The `[DNT]` rule only matched
  the *start* of a name, so "disenchant [dnt]" went straight through - it matches
  anywhere now, which is another 7,600. Development spells are named after the patch
  they were made for ("10.2.5 hsann - hs board - ...") and no shipped spell is; that
  is 1,686 more. Plus conversation and cinematic triggers, and quest plumbing.

- **Spell ids are stored in base 36.** 377,000 ids at six or seven digits each was
  2.3 MB of the file; base 36 spends four characters on the same value, for one
  `tonumber(s, 36)` on the rows actually shown. Safe against the search, which only
  ever matches inside the name half of a line.

- **Filtering by length was considered and rejected.** It looks like a clean
  discriminator and is not: the long names are mostly internal, but "throw thunderfury,
  blessed blade of the windseeker" is 48 characters and perfectly real. A real spell
  that has been filtered out cannot be found by name at all, which is the exact
  complaint this feature exists to answer. Every rule that survived matches something
  Blizzard writes deliberately; length is a guess about what looks unimportant.

- **The icon filter turned out to be worth almost nothing** - 1.7%. Internal spells
  mostly do have icons. It is kept because it is free, but it is not why the file
  shrank.

A new check runs the real shipped list through the real search rather than a fixture:
`node .claude/tools/luatests/verify-real-index.js`. It is not in the release gate,
because a checkout without generated data is a valid state.

## 0.17.2

**The spell list is searched in place. Nothing is unpacked.**

The obvious implementation parses the shipped string into a `[name] = ids` table on
first use, and that table was going to be by far the largest thing this addon ever
allocated: 173,000 interned keys, ~100,000 small tables for the names with more than
one id, and roughly **25 MB** of hash overhead - four times the size of the data it
was built from, and permanent for the rest of the session.

It is gone. Searching the string directly is a plain C substring scan, and the only
Lua strings created are the names that actually matched.

- **~25 MB never allocated.** Memory is now just the 6.3 MB string the file loads.
- **Exact lookups are a single search** for `\nname\t`, which finds the line without
  walking it.
- **Searching needs two characters.** One matches tens of thousands of names and
  tells nobody anything; the cutoff is what keeps a keystroke cheap now that a search
  walks the string rather than a prepared table.
- **The line cursor only moves forward**, so a search is one pass over the string
  rather than one scan per hit.

The format earns its keep: `name<TAB>id,id,id` per line, sorted, so a line can be
located from any position inside it by finding the tab and newline around it - no
index, no parse.

**Also: the scan now drops spells with no icon of their own.** 134400 is the question
mark the client returns for anything without art, and internal machinery
overwhelmingly has none. Dropping them during the scan rather than at display time is
what shrinks the shipped file, and the file is loaded by every player at every login.

## 0.17.1

**The spell list is generated, and searching it now finds what you meant.**

173,526 spell names and 381,654 ids, from client build 69587.

- **20,368 internal spells filtered out.** The scan is honest and returns everything
  the client will name, and most of that is machinery - quest tracking, conversation
  triggers, camera effects. 18,000 of them are `[DNT]` entries ("do not translate",
  Blizzard's marker for internal spells), and because they start with a bracket they
  sorted *above* everything real: searching "sand" returned fourteen `[dnt]` rows
  before it got anywhere near Shifting Sands. Dropped at generation, so they are not
  bytes anybody parses at login.

- **Results are ranked in four bands** rather than sorted alphabetically: exact match,
  then names starting with what you typed, then names where it starts a *word*, then
  anything containing it. Alphabetical order is close to useless across 173,000 names
  - the ones that happen to sort early have nothing to do with the query. "sand" now
  reaches Sand Trap and Shifting Sands instead of Quicksand Trap Trigger.

- **Spells with the question-mark icon are dropped from results.** That is what the
  client hands back for anything with no art of its own, which internal spells
  overwhelmingly have. Checked only for the forty rows being shown, so it costs
  nothing.

- **Search results carry their icon**, so a row is recognisable without being read.

## 0.17.0

**Search for a spell by name, and actually find it.**

There is no API that lists the game's spells, and `GetSpellInfo(name)` only resolves
names the client has already loaded - your spellbook, and whatever it happens to have
seen this session. That is why a trinket proc you are actively tracking still would
not come up in a search. The only way to answer the question is a list built by asking
about every spell id in turn.

WeakAuras runs that scan **on every player's machine, at login**, and caches it in
their saved variables. It works, and it costs each of them scan time every session
plus several megabytes of settings file.

This ships the answer instead.

- **`SpellNames.lua` is generated data** - one long string, so loading it costs a
  string allocation and no table building. Nothing is parsed until somebody actually
  searches, and most sessions never do.
- **No player ever scans.** No login cost, no stutter, no growing saved variables, no
  "building cache, please wait" the first time you open a box.
- **All the ids for a name are kept, not one.** The ability you cast and the aura it
  applies are different numbers and a tooltip shows the wrong one for this purpose -
  so a spell picked by name now matches the aura that actually lands, for any spell
  rather than only ones this character has met.
- **Results are ranked and stable.** Names starting with what you typed come first,
  and the same search twice gives the same answer - `pairs()` walks a hash in a
  different order every time, so an unsorted trim would hand back a different
  arbitrary forty per keystroke.

The trade is that the list is as old as the release. `/na index` says which client
build it came from and warns when yours is newer.

`/na scanspells` is the authoring tool, not a player-facing one. It runs the scan,
`build-spellindex.js` turns the dump back into `SpellNames.lua`, and that is the only
machine it ever happens on.

### Also

- **Fixed `/na drag` erroring five times on every window open.** It walked UIParent's
  children looking for anything covering the title bar, and some of those are frames
  an addon is forbidden to touch - calling `IsShown()` on one raises *"Attempt to
  access forbidden object"* and took the whole check down with it. Every read of a
  frame that is not ours is guarded now, and one we cannot interrogate is skipped. A
  diagnostic that is itself a bug is worse than no diagnostic.

## 0.16.1

**A group and an aura no longer look alike while you are placing things.**

They meant opposite things - one moves an aura, the other moves everything in the
group - and they were the same blue rectangle in two sizes.

- **A group is drawn as a gold ring, not a filled block.** A filled block reads as
  "this whole area is the handle", which is exactly wrong: the middle belongs to the
  auras and clicking there moves one of them. A ring says what is true - the band is
  the handle, the hole is where the auras are.
- **The band is 18 pixels rather than 10.** Ten is a target you have to hunt for, and
  missing it means grabbing the aura underneath instead of the group.
- **The labels say what dragging will do.** A group reads *drag this edge to move all
  4*; an aura inside one reads *in a group - drag to move alone*. Both used to say
  "(drag)", which was true of both and explained neither.

All of it is decided in one place now. It was set across three, which is how they
came to look the same in the first place.

## 0.16.0

**A group moves your auras. It no longer moves them around.**

- **Joining a group leaves an aura exactly where it is.** Groups used to lay their
  auras out in a row and keep them there, so four auras you had arranged went into a
  line in list order the moment you grouped them. Moving things together and deciding
  where they go are different jobs, and a group only does the first.

- **Drag the frame around the auras to move the whole group. Drag one of the auras to
  move just that one.** No setting to choose between them - the auras sit above the
  group's handle and take their own clicks, and the handle is the border around them.
  That border is why there is padding: with the handle ending at their edges there
  would be nowhere left to grab the group by.

- **"Line them up"** on a group's Layout tab does the old row-stacking once, when you
  ask for it. Growth and spacing describe what that button will do rather than a rule
  the group enforces.

- **Loaded and Not loaded are bigger, bolder, green and red.** That line answers "is
  this thing actually running", and at the same weight as the rows under it, it read
  as another row.

### The window drag, again - and why the last fix could not have worked

The 0.15.1 fix hooked `OnShow` to re-assert movable/mouse/drag. `BuildWindow` calls
`SetScript("OnShow", ...)` further down, and **SetScript replaces the whole handler
including anything hooked onto it beforehand** - so that re-assertion never ran once.
A fix that cannot run is worse than none: it closes the question and leaves the bug.

It now runs from inside the handler that replaced it.

`/na drag` also looks wider than it did. It only walked the window's own children,
which assumes the blocker is ours; it now checks every frame at a higher strata
anywhere on screen, and prints the window's strata, level and flags either way.

## 0.15.4

**Unticking Buffs or Debuffs no longer undoes itself on reload.**

Unticking a box *removed* its key from the settings. `CopyDefaults` fills in anything
missing on every login, so a removed key was read as "this group has never had one"
and the default was handed straight back. It only ever reverted in one direction -
the default listed Debuffs and not Buffs - which is what made it look like magic
rather than like a bug.

- **A setting that is off is now stored as `false`**, which is a value, so there is
  nothing to fill in.
- **Settings already on disk are repaired**, since anyone who unticked a box before
  this is storing the removed-key shape right now.
- **Migrations run before defaults**, not after. Every migration asks "is this field
  missing?" and `CopyDefaults`' whole job is to make sure it is not - so with the
  order the wrong way round, a group whose only kind was *HELPFUL* would have been
  handed the default, debuffs, and the migration carrying its real kind across would
  never have fired. Every buff group made before 0.15.0 was one login away from
  silently becoming a debuff group.

A test now runs `NormaliseGroups` under a real Lua VM - 27 assertions, all of the form
"I set this, then I logged in" - and it is in the release gate.

Worth recording how nearly that test was useless: the first version built its fixture
in the *fixed* shape, passed against the bug, and would have shipped a broken repair
looking verified. It starts from the shape actually on disk now, and fails without the
fix.

## 0.15.3

- **"Aura name(s)"**, plural. One aura here is not one icon on screen - a spell list
  draws a row of them and a category draws whatever the game matches. Anyone arriving
  from WeakAuras expects one aura to mean one thing, and the header is the cheapest
  place to say otherwise, before they make eight of these to get eight icons.
  A group is still singular; it has one name.

## 0.15.2

- **Enabled has moved to the top of the Load tab.** It is the bluntest of the load
  conditions and it outranks all ten below it - off means never, whatever they say -
  so it was the odd one left behind on What to show. That tab now reads top to bottom
  as "is this on" before it starts explaining when.

  What to show still says so, and says it first: a disabled aura reports
  *Disabled on the Load tab* rather than describing conditions that cannot apply.

- **The group dropdown has its own heading.** It sat directly under the name box with
  nothing between them, so it read as part of naming the aura rather than as the thing
  that decides where it lives.

## 0.15.1

**The title bar, for the last time.**

This has broken repeatedly, always silently and always for a different reason, and
every fix so far has been for one instance of it. This release goes after the class.

- **The title bar now sits 20 frame levels above everything else in the window.**
  Children of a frame all get the same level by default, and among equal levels the
  one created *last* wins the click. The title bar is created first, so every panel
  and button added since has outranked it - and the day one of them is anchored a few
  pixels too high, dragging stops working with nothing on screen to show why. At a
  level nothing else sets, overlap it all you like; the drag still wins.

- **Movable, mouse-enabled and drag-registered are re-asserted every time the window
  opens**, rather than being set once and trusted for the rest of the session.

- **Any dropdown click-catcher still up is cleared on open.** Those are full-screen,
  invisible and mouse-enabled - one left showing swallows every click on the screen,
  including the title bar of the window it belongs to.

- **The window checks itself and says what is wrong.** On every open it walks its own
  frames and reports anything mouse-enabled sitting over the title bar, naming it.
  `/na drag` runs the same check on demand. It cannot stop a regression; it stops one
  being invisible, which is the part that has cost the most.

The static `dragcheck` tool cannot see this failure - every call is present and
correct, and the problem is geometry at runtime. Its header now says so, and points
at the runtime check instead of implying it has this covered.

## 0.15.0

**Auras are not just icons any more.**

- **Show as: Icon, Text, Progress bar**, on the What to show tab. Checkboxes rather
  than a choice, because Icon and Text combine - an icon with the spell's name beside
  it - while a bar replaces both. The rule is enforced in one place rather than by the
  checkboxes, so a profile string or an older saved variable cannot arrive in a state
  the window would have refused.

  The name and the bar are **bound, never set**: an aura's name is secret on 12.1, so
  `SetSpellName` and `SetDurationBar` hand them to regions we own without the value
  ever passing through the addon. Same reason the swipe has always been a real
  Cooldown widget.

  **Bar width/height** and **text width** appear only on the modes that use them, and
  a **bar colour** on the Look tab. Element size is one answer now rather than three
  guesses at `size` - a bar stepped down the screen by its width used to be the sort
  of thing that only shows up on screen.

- **Buffs and debuffs are checkboxes, and both can be ticked.** That costs an engine
  group each: `HELPFUL|HARMFUL` in one filter string is a contradiction the client
  rejects outright - it discards the whole string rather than ignoring half - so
  watching both is two filters on one container.

  One honest limit, stated in the window rather than hidden: **named spell lists use
  the first type ticked.** A slot matches one filter, and a spell you named by id is
  already a buff or a debuff.

- **"Group name" is "Aura name"**, and "Source" is "Aura source" - and the name header
  says *Group name* when a group is selected, because those really are two things now.

- **The list row says how each aura is drawn** as well as what it watches -
  `target  mine debuffs - bar` - since those are independent choices and the name
  answers neither.

- **Previews draw bars and text too.** They are how you judge a layout, and a bar
  previewed as an icon is worse than no preview.

- **Removed `showIcon`**, which was in the defaults, the look keys and the rebuild
  signature and was never read by anything. `display.icon` does that job now.

## 0.14.2

- **Previews are automatic.** Opening the options window now shows every loaded aura
  on screen, drawn from its own spells. The **Sample icons** button has gone - it was
  a thing you had to press to get the behaviour you already wanted. The green dot on
  each row still turns one off, and `/na test` still previews with the window shut.

  Preview now means one thing rather than three. The window being open, the groups
  being unlocked and the slash command were handled separately, and it showed: an
  aura set to load only in combat previewed while unlocked but not while the window
  was open, for no reason visible on screen. While previewing, load conditions no
  longer hide anything - you see every aura that loads, whether or not it happens to
  be up.

- **Delete is back inside the window.** The button row was 296 pixels wide in a 236
  pixel column, so Delete ran under the panel beside it. It is two rows of two now,
  sized off the column rather than by eye, so the next button added to that block
  cannot do the same thing again.

## 0.14.1

**Fixes the 0.14.0 merge, which threw at login and left the list empty.**

Nothing was lost by it. The merge only ever reads the per-character tables, and it
died before writing anything, so every character's auras were sitting in the saved
variables the whole time. This release picks them back up.

- **`DeepCopy` had no non-table guard.** The merge copies a character's settings key
  by key and most of them are numbers; `pairs(200)` threw on the first one. It ran at
  ADDON_LOADED, so it took the whole of InitDB with it - which is why the group table
  was nil afterwards and why New, the display rebuild and the options window all
  failed too. Those were consequences, not separate bugs.

- **The merge is now versioned rather than a boolean, so a file marked done by the
  broken release is repaired.** 0.14.0 set its flag *before* doing the work, so the
  one attempt that failed was the only attempt there would ever be.

- **It runs under pcall and only records success on success.** If it ever fails again
  the addon comes up with an empty list and says so in chat, instead of failing to
  come up at all.

- **Defaults are applied before the merge**, so the group tables exist whatever
  happens to it.

- **A test now runs the merge under a real Lua VM against a saved-variables file** and
  checks that every aura survives, ids and names stay unique, parent links still
  resolve, and the per-character tables are untouched - including the repair path from
  the broken flag. It is in the release gate. Static checks could not have caught this
  one: the call was well-formed and only the runtime types were wrong.

## 0.14.0

**Groups that are actually groups.**

- **A group can now hold auras and move them together.** Until now "group" meant one
  filter, so four auras that belonged side by side were four separate anchors to line
  up by hand - and to line up again every time one of them changed size.

  - **New** makes an aura. **Add group** makes the box you put them in.
  - **Drag an aura onto a group** in the list to move it in; drop it on a **Loaded**
    or **Not loaded** header to take it back out. There is also an **In group**
    dropdown on the What to show tab, for when a drag past forty rows is not what you
    want.
  - The group owns the anchor. Grabbing any aura inside one moves the whole
    arrangement, and its growth direction and spacing are on its **Layout** tab.
  - Deleting a group frees its auras rather than taking them with it.

  One level deep, deliberately. Groups inside groups need a layout pass that recurses
  and a list that indents forever, and buy nothing over "these four move together".

- **Previews show your actual auras.** Unlock the groups and every aura draws its own
  spell icons - a Divine Purpose aura previews as Divine Purpose - rather than stock
  art that tells you nothing about which row you are looking at. Category groups still
  fall back to placeholders, because what they match is decided by the game when an
  aura lands and cannot be known in advance.

- **An eye on every aura**, to hide it while you arrange things without switching it
  off. `Enabled` is a decision about whether the aura runs; this is about whether it
  is in your way right now, and the two wanted different controls.

- **The list is a tree**, with each aura's own icon on its row, and **Loaded** and
  **Not loaded** headers that are always drawn. They used to appear only once
  something was in both - which read as tidier and was worse, because "is this thing
  actually on" is the question the list exists to answer, and an empty *Not loaded*
  is itself the answer.

- **Settings are account-wide again.** Per-character profiles existed to keep a Shadow
  group off a paladin; the Load tab does that properly, and does the half profiles
  never could - one character with two specs. Every character's auras are **merged**
  into one list on the first login, with names disambiguated where two characters had
  the same one. Nothing is deleted: the per-character tables stay in the saved
  variables untouched.

## 0.13.0

**A Load tab, and one fewer place to look.**

- **Load conditions are their own tab.** WeakAuras keeps "when is this active" apart
  from "what does it show", and that is the right split - the spec filter sitting in
  the middle of *What to show* was answering a different question from everything
  around it. The tab has ten conditions where WeakAuras has fifty-nine; the ones left
  out either answer questions like "which realm am I on", or are already answered by
  settings being per character.

  - **While playing** - specialization (moved here, unchanged) and class.
  - **Where** - group type, content type, difficulty. Mythic+ is separate from
    dungeon Mythic, because they are different runs.
  - **Right now** - in combat, in a boss fight, alive, mounted. Each is
    ignore / yes / no, so "not while mounted" is now sayable and not just "only
    while mounted".

  The two halves are split because the client forces it, and the tab says so.
  *While playing* and *Where* decide whether a group is **built**, and are only acted
  on out of combat - the game refuses to build an aura slot mid-fight. *Right now*
  only shows and hides a group that already exists, so it takes effect immediately.

- **A "right now" readout on the Load tab**, saying whether the selected group is
  loaded, loaded-but-hidden, or off - and which half is responsible. The answer to
  "why is this not showing" now lives on the tab that caused it.

- **"Only in combat" has moved** off the Layout tab and become the *In combat* row of
  the Load tab. Existing settings carry over on their own.

- **Categories have moved onto the Spells tab**, under a single *Which auras*
  heading, because they are the same question: either you name the spells or you name
  a category. Picking *Only these* now **hides** the categories instead of leaving
  them on screen with a paragraph explaining that they no longer apply.

- **"Group" is now "Group name"**, which is what it is.

## 0.12.2

- **The cycle arrows pointed the wrong ways.** Rotating a texture's COORDINATES
  clockwise rotates the drawn image counter-clockwise, so the two rotations were
  swapped. Each of the four is now checked by rendering it and looking at which edge
  the apex lands on, rather than by reasoning about the rotation - the reasoning is
  what got it backwards.

## 0.12.1

- **The markers are a plain white triangle now.** The first version borrowed Blizzard's
  sort arrow, which is a whole arrow with a tail - not what a small button should wear.
  This is our own art: one triangle, pointed four ways by texture coordinates rather
  than shipped as four files, so there is one thing to be wrong about instead of four.
  It also cannot be renamed out from under us the way a stock path can.

## 0.12.0

- **Order and Mode are dropdowns.** Order has five options and Mode has four whose
  names are easy to confuse with one another - "Only these", "All but these", "Always
  show these" - so seeing them side by side is worth more than a quick flick between
  them.
- **Grows and Outline stay cycling, on purpose.** Grows is four spatial values with a
  live preview, where tapping through them and watching the display beats opening a
  list four times; Outline is three. Now that a cycling control wears arrows on both
  sides, nothing is hidden by leaving them as they are.

## 0.11.0

- **Controls say what they do.** A chevron on the right means a list drops down; arrows
  on both sides mean the button steps through its options. Those were the same
  rectangle with the same text in it, and the only way to tell them apart was to click
  one and find out.
- The cycling control keeps its arrows and is still the right thing for two or three
  options. The marker is only ever put on a control that really behaves that way - one
  wearing a chevron with no list behind it would be worse than no marker at all.

## 0.10.0

- **Unit and Type are real dropdowns.** They cycled, which is the right control for two
  or three options and the wrong one for Unit's nine: finding "Boss 3" meant clicking
  six times and watching the label, and you could not see what was on offer without
  visiting all of it. The cycling control is kept where it still suits.
- **Hardened the full-screen click catcher that sits under every dropdown.** It is an
  invisible button covering the whole screen, shown while a list is open so that
  clicking away closes it - and it is parented to the screen rather than to the popup,
  so hiding whatever owns the popup leaves it behind. Left up, it swallows every click
  on screen, the title bar of the window it belongs to included, with nothing visible
  to explain why. It now hides itself the moment its list is not visible, rather than
  relying on the paths somebody thought of.

## 0.9.1

- **Fixed groups going blank after changing their options.** Toggling anything that
  changes what a group MATCHES - the type, "only auras I applied", a category, the
  spell list, how many icons - stored the setting and left the old filter running.
  The engine takes a filter when a button is created and never again, and only the
  look settings were being watched for change, so the container was kept and carried
  on matching whatever it had matched before. The setting looked applied, the window
  redrew, and the group showed nothing until the next reload rebuilt it from disk -
  which is why it read as random and why restarting appeared to be the fix.
  - Everything decided before a button is bound is now watched, filter included, and
    signed by the string actually sent to the engine rather than the fields it is
    built from.
  - The comparison runs on the settings path only. It costs a filter string per
    group, which means asking the client to grade tokens, and the obvious place to
    put it was reached on every aura event - that would have moved the work into
    combat to fix a bug that only happens when somebody edits a setting.

## 0.9.0

- **The group list splits into Loaded and Not loaded, and both fold up.** Either
  header collapses with a click, and the count sits next to it so a folded section
  still says how much is in it. Groups that are not live on this spec are dimmed the
  same way a disabled one is, so the list says what is actually doing something
  without being read line by line.
  - The headers only appear once there is something in both halves. Until any group
    has a spec filter, everything is loaded, and a lone "Loaded" header over the
    whole list is a label that divides nothing.
  - Order within each section is left as you arranged it rather than resorted. A list
    that reshuffles itself when you change spec is worse than one that is grouped.
  - Which sections are folded is remembered per character, and kept out of profile
    strings - it is a view state, not a setting.

## 0.8.2

- **Hints no longer have the next control drawn on top of them.** Their height was
  counted off the newlines written into the text, but they word-wrap too - so any
  line long enough to need a second row was given room for one, and everything below
  it moved up into the overlap. The height is now measured once the width is known,
  which is the only moment a wrapping font string can answer it. The Categories
  column was the worst of it, and every hint in the window benefits.
- **The spec checkboxes fit the column.** Three across at a guessed width ran the last
  one out of the left column and into the right; a fourth spec would have put it off
  the window entirely. Two per row, sized off the column, which fits every class -
  the most any of them has is four specs.

## 0.8.1

- **Fixed an error on every settings change once a group was limited by spec.**
  ApplySettings walked the list of groups and indexed the frames by id, which stopped
  being safe the moment an unloaded group correctly had no frame. It walks the frames
  that exist instead, so it cannot go out of step with which groups are built however
  the loading rules change later.

## 0.8.0

- **Settings are per character now.** A tweak on the paladin no longer changes the
  priest. Not shared profiles - nothing is linked at all: a character's settings are
  seeded once, from the template or another character, and are its own from then on.
  Copying is something you do, not something you leave switched on.
  - On your first login after this, the settings you have become this character's AND
    the starting point every other character seeds from, so nobody arrives to an
    empty screen.
  - Copy between characters from nugsSuite's new Characters tab.
- **Groups can be limited to particular specs.** Per-character settings already stop a
  paladin loading a priest's groups; this is the case they cannot cover - Shadow's
  dots are noise on Discipline, and both specs read the same settings. A group that
  does not load on the current spec gets no frame and no unit registration at all,
  rather than being built and hidden: a hidden group still costs work every time an
  aura changes on its unit. Ticking no specs means every spec, which is what every
  existing group has, so nothing changes until you say otherwise.
- Profile strings now carry this character's settings rather than the account table.
  Left as it was, exporting would have put every character you own into a string
  meant to describe one of them.

## 0.7.19

- **Fixed: icons could be left permanently blank.** Building one is refused during
  combat, and a group that first needed building mid-fight ended up with buttons
  that were marked as finished before they were - so every later pass skipped them
  and they stayed empty for the session. Nothing is built during a fight now, and a
  button is not marked built until it actually is, and a failed one is retried on
  the next pass rather than being written off for the session.
- This showed up most in a delve, where you are in combat almost continuously so
  the first attempt was the only attempt. At a target dummy combat drops every few
  seconds and something always got through, which is why it looked intermittent.

## 0.7.16

- **Fixed: anchors could be left unlocked during a fight.** Placing mode puts a drag
  handle on everything this addon draws, which is unusable mid-pull and looks like
  the addon has come apart. It was already refused at the button and locked on a
  pull - but the check sat on the toggle rather than on the function that actually
  changes the state, so anything calling that directly went straight past it. The
  guard is now where it cannot be bypassed.

## 0.7.14

**Your spell list decides the order again.** Each listed spell holds its own
position, and an inactive one leaves a gap rather than letting the rest shuffle
along - a fixed row can be read by shape, one that compacts cannot.

- **Fixed: a flood of errors during combat.** Icons were being repositioned on every
  update, and moving one is only permitted while it is being built. They are placed
  once now.
- **Fixed: nothing appeared until you left combat and came back.** With no target at
  login the display was never built, so the first attempt landed mid-fight - the one
  moment it cannot be. It is built while you are idle instead.
- **Fixed: a group could hide itself mid-pull.** Hide-when-empty asked whether your
  spells were up, could not get a truthful answer during a fight, and took "no" for
  an answer. It never hides in combat now.
- **Removed a leftover development tool.** An undocumented command built a hidden
  aura container and left a timer running five times a second for the rest of the
  session. It existed to diagnose one problem, that problem is solved, and it had
  no business being in anybody's client.
- **The font setting is a list you scroll, not a button you click through.** It was
  cycling one font per press, which is fine for four options and unusable for the
  hundred a LibSharedMedia user has - there was no way to see what was available.
  Every name is drawn in its own face, and one that will not load says so rather
  than being offered and then not drawing.

## 0.7.7

**New spell-list mode: "Always show these".**

Every listed spell keeps its own position, permanently. While it is not on the unit
it shows as a tinted placeholder; the moment it lands the game draws it properly,
with swipe, timer and stacks like any other group. Point one at your target, list
your dots, and what is dull is what you still owe - the row never moves, so you read
it by brightness rather than by counting icons.

- Placeholder greying, tint and border are all per group. It wants to be obviously
  different from the live icon that replaces it, since that contrast is the feature.
- Categories are ignored in this mode, as they are in "Only these" - the list is the
  whole filter.

This started out trying to make an icon *disappear* once its aura landed, which is
not something an addon can do during a fight. Knowing whether the game has drawn
something means asking it, and every route to that answer is refused in combat: the
engine's own button, and a widget of ours the engine has marked, both raise
"attempt to access forbidden object". Covering one icon with another is the only
inversion that survives - so the mode was rebuilt around it rather than against it,
and is better for it.

## 0.6.34

- `/na diag` reports whether a named spell can be READ off the group's unit right
  now, and whether you are in combat. Groundwork for a "missing auras" display:
  absence cannot come from the aura engine, only from a read coming back empty, and
  whether that read is served on a target mid-fight has never been measured.

## 0.6.33

- **New: "Swipe the other way".** The cooldown swipe ran only one way round - the
  dark wedge covering what was left and shrinking away, so the icon got brighter as
  the aura expired. It can now be inverted, so the icon starts clear and darkens as
  time is spent, which is how most cooldown displays read. Per group, off by default
  so nothing already set up changes.

## 0.6.32

- Grouped under a **nugsAddons** category in the game's AddOns list, so the whole
  set folds up together instead of scattering through the alphabet.

## 0.6.31

**Rebuilt on patch 12.1's aura engine. This version requires 12.1.**

12.1 refuses to **enumerate** auras while an addon is tainted — which every addon is,
always — in ordinary open-world combat, not just in raids and Mythic+. Every way of
asking "what is on this unit" throws. An addon that wrapped those reads in `pcall`
would not error; it would quietly draw nothing, which looks exactly like having no
auras up.

That is precisely how this addon worked. Category and token groups have no list of
spells to ask about, so they can only be built by enumerating, and enumerating is
gone.

So nugsAuras stopped reading auras. It now hands Blizzard's `AuraContainer` a filter
and a list of allowed spells and supplies the widgets the engine pushes data into. The
aura never enters Lua, so secrecy no longer applies — **and the icons keep updating
through a pull**, which is the entire point.

(Asking about **one spell you name** does still work in combat, and this release uses
that in exactly one place: deciding whether a spell-list group is empty. It is not
used to draw anything.)

- **Ordered spell lists keep their fixed positions.** Each listed spell gets its own
  slot, so an inactive one leaves a gap instead of shuffling the rest along.
- **Unordered groups are laid out by the engine** and compact themselves as auras come
  and go.
- **Removed: estimate-from-casts, and the `~` marker that went with it.** Dead
  reckoning from your own casts existed only because auras could not be read in a
  fight. That problem is properly solved, and a guess running alongside real data is
  worse than no guess at all.
- **Removed: "if nothing can read them, show the categories instead".** There is no
  blind state left to fall back from.
- **Removed: "colour it by dispel type".** The engine draws the icon now and offers
  bindings for icon, cooldown, timer, stacks and name - dispel type is not among them.
  Removed outright rather than left as a switch that does nothing.
- **Growth direction and per-row do not currently apply to unordered groups**, which
  the engine lays out itself. They still work exactly as before on ordered spell
  lists, where every icon is placed by the addon. The engine's layout does expose
  wrapping and element dimensions, so this is a gap to close rather than a permanent
  loss — it just is not wired up yet.
- **Hide-when-empty now works on spell lists**, and is shown as unavailable elsewhere
  rather than quietly doing nothing. The icons belong to the game and cannot be
  counted — asking an engine-owned button whether it is shown is an error rather than
  an answer — so emptiness is established the other way round, by asking the game
  about the spells you listed. A category group has no listed spells to ask about,
  which is exactly why the option is offered for `Only these` and not for the rest.
  If the question cannot be answered the group stays visible: an empty anchor is a
  cosmetic annoyance, a hidden group that actually has auras in it looks broken.

## 0.5.6

- **Groups can no longer be placed during combat**, which matches the rule that a pull
  locks them in the first place. Unlocking puts every drag box and its sample icons on
  screen at once, and sample icons during a real pull cannot be told apart from the
  real thing. It is now refused with a line of chat rather than half-entered.

## 0.5.5

- **Fixed: "action blocked" errors during combat.** `SetPropagateKeyboardInput` - used
  so that Escape closes a dropdown or the placement bar rather than the window behind
  it - is protected during a fight. Calling it then raises ADDON_ACTION_BLOCKED naming
  this addon, and unlike a Lua error it cannot be caught: it taints the addon for the
  rest of the session. 4 call sites now skip themselves in combat.
- The worst of them was the key handler: it guarded the Escape branch but not the
  branch every *other* key took, so with a list open in combat any keypress would have
  thrown it - movement keys included.

## 0.5.4

- Internal hardening, no visible change. The scroll helper's fallback width guard could
  copy a zero width onto a list's content frame during the first layout pass, and once
  copied nothing would correct it - rows would draw but not be clickable. Every list here
  sets its own content width afterwards, so this was never reachable; the guard now waits
  for the scroll frame to have a real width, so it stays a safe backstop.

## 0.5.3

- **The settings window gets out of the way while you place your aura groups.** Unlocking
  hides it and puts up a small bar instead - Lock groups and Sample icons - and locking brings the
  window back exactly where it was. Placing things meant dragging boxes the window was
  usually sitting on top of, so it had to be shoved aside and dragged back every time.
- The bar can be dragged if it is in the way, and Escape locks rather than just
  dismissing it - hiding it while things were still unlocked would have left nothing on
  screen to end that state.
- `/na unlock` puts the bar up too. If the settings window was not open when you
  unlocked, locking does not conjure one.
- **The settings window closes when a fight starts, and the anchors lock.** Not because
  anything here would be blocked - none of these windows touch a secure frame, so
  nothing throws "action blocked" the way an addon driving action bars does. The
  reason is that both states put fake data on screen: with the window open, every group fills with sample icons, and sample
  data during a real pull cannot be told apart from the real thing. Nothing reopens
  when combat drops.

## 0.5.2

- **The scroll bar can be grabbed and dragged.** It was drawn as a texture, and a
  texture cannot take mouse input at all - so it showed you where you were in a list
  and gave you no way to act on it, leaving the wheel as the only way down a long one.
  It is a real bar now: drag the thumb, or click the track to page toward the click.

## 0.5.1

**"Only these" reverted to showing everything a few seconds after it started
working.** One counter, wrong.

The spell list tracked how many lookups *found something* and treated zero as
"this group could not be resolved, fall back to the categories". So the moment the
last tracked aura expired — five to ten seconds in, which is how long the dots
last — the group stopped meaning "only these" and started meaning "everything".

An empty result is a real answer. It means none of your spells are up, and the
right thing to draw is nothing. The counter now measures whether any route was
*able to answer*, not whether it happened to find one.

Falling back to the categories is now **off by default**, and a per-group toggle.

That reverses the choice made when this was designed, where the reasoning was that
showing something beats showing nothing. Watching it in practice says otherwise: a
group set to "only these" that silently fills with every debuff reads as the addon
ignoring its own settings, and there is no way to tell it apart from being broken.
An empty group is at least honest. The old behaviour is one checkbox away, and it
now only applies when a group is genuinely blind — auras secret, no Cooldown
Manager, and estimates off.

## 0.5.0

Add spells by name, and stop caring which of the two ids you happened to have.

**The bug that kept "only these" broken.** Estimates were keyed on the id in your
list, but casting an ability reports the *ability's* id. If the id you listed was
the debuff's — which is what a tooltip shows you — the cast never matched it and no
estimate ever started. Casts are now matched **by name** as well as by id, so a list
holding either number works.

- **Type a name into the add box.** `Execution Sentence` is a thing people know;
  `1260251` is not. An id still works, and a name matching several spells shows them
  rather than guessing.
- **Every match is by name as well as id**, in one shared function so the two
  cannot drift apart: whether a listed spell is on the unit, which aura instance to
  draw, and which cast starts an estimate.
- **The addon learns which aura an ability applies.** Names bridge most of them,
  but not all — Wake of Ashes applies Truth's Wake and nothing but observation
  connects those. When you cast a tracked spell while auras are readable, the
  unit's auras are compared before and after and anything new is recorded as the
  pairing. It happens by itself while you are on a dummy, and holds after that.

### On ElvUI

For the record, since it came up: ElvUI's aura whitelist and blacklist **also stop
filtering in combat** — `Auras.lua:763` skips the list entirely when the spell id is
secret. Its by-name UI is backed by hand-curated spell-id lists its authors
maintain (ClassDebuffs, ImportantCC, CCDebuffs, TurtleBuffs), with names resolved
out of combat. It is a maintained dataset, not a capability this addon was missing.

## 0.4.0

Spell lists that just work, without the Cooldown Manager and without hunting for
the right id.

Two things were making this hard, and both are gone.

- **The id you have is almost never the id of the aura.** 343527 casts Execution
  Sentence; the debuff on the target is something else. Every list built from the
  spellbook, the Cooldown Manager or a website hits this, and the failure looks
  exactly like "the aura is not up".
  Listed ids are now **resolved to the aura automatically**: the addon looks for a
  recorded aura with the same name and tracks that instead. Paste the ability's id
  and it starts working on its own. The Spells tab shows what an id resolved to
  when the two differ.
- **Nothing could see a secret aura in combat unless Blizzard's Cooldown Manager
  was switched on and visible** — which is a poor thing to demand.
  Your own casts are never secret: the rule is that cast data goes secret only "if
  the unit being queried is not the player or their pet". So when nothing can read
  the aura, the icon is now **estimated from the fact that we watched you cast it**,
  counted down against a length learned out of combat. No Cooldown Manager, no aura
  read, works in combat, in raids and in keys.
  - Marked with a `~` on the timer, the way the cast bars mark a remembered length.
    It is dead reckoning: it cannot know about a dispel, an early death, or the
    target dying. It is dropped when you swap targets rather than following you,
    because an icon that follows would read as "still up".
  - A length is learned the first time the aura is seen while readable — which the
    catalog does by itself in the seconds after combat drops. Until then the icon
    shows with no countdown rather than a made-up one.
  - Per group, on by default, under the spell list.

Also:

- Durations are recorded into the seen-aura catalog, which is what the estimates
  count down against.
- `/na diag` breaks down how each group's icons were obtained, estimates included.

## 0.3.1

Three fixes for "the spell list is set and it is still showing everything".

- **The spell list now matches against what is actually on the unit.** Previously
  it only asked the client about each id in turn, which answers about the id you
  passed in — so an id that is *nearly* right, a cast spell where the aura carries
  a different one, came back nil and looked identical to "the aura is not up".
  When auras are readable the list is now resolved by reading the unit's auras and
  comparing, which cannot make that mistake and is what makes the mismatch
  visible.
- **`/na diag` says when it is showing sample icons.** The display fills every
  group with placeholders while the options window is open or `/na test` is on, and
  five placeholders look exactly like five real debuffs. The diagnostic reported
  the count without ever mentioning it was demo data. It now says so first and in
  red, and reports which of the three routes produced each group's icons.
- **Listed spells are marked against reality.** Both the Spells tab and `/na diag`
  now show *on target now* or *not on target* per id. If none of a group's ids
  match anything while the unit visibly has auras, the diagnostic says outright
  that they are probably cast ids and points at `/na scan`.

Also: `/na diag` lists whether each aura API is present, including the by-spell-id
lookup that the spell path depends on.

## 0.3.0

Getting a spell id without needing the aura to be up.

Scanning a live unit had a hole that could not be closed: the debuff you want
exists in combat, and auras can only be read out of combat. Wait for the aura and
you cannot read it; wait until you can read it and it has fallen off. So finding a
spell id no longer goes through auras at all.

- **Search by name** in the Spells tab, and `/na search <name or id>`. Reads
  *spell* data rather than aura data — never secret — so it works in combat and
  whether or not the aura is anywhere near you. Draws on three sources, best first:
  - **the Cooldown Manager's tracked set** for your spec, which is both the most
    useful shortlist and exactly the spells the bridge can follow in combat;
  - **everything this character has seen before** (below);
  - **your spellbook**, minus passives and off-spec.
  Results are tagged with where they came from, and carry the same combat-readable
  mark as the list itself.
- **A seen-aura catalog that fills in by itself.** Whenever the client is willing
  to name auras, whatever is on you, your target and your focus is recorded to a
  per-character list. This is aimed squarely at the case scanning could not reach:
  your dots keep ticking for a few seconds after combat drops, and the recorder
  catches them in that window without anybody having to time a button press.
  Browse it with **Seen before**. It is excluded from suite profile strings, being
  machine-written and class-specific.
- **Scan** is still there — search needs you to know roughly what the thing is
  called, and a scan tells you what is on that boss right now.

Fixes found while building the above:

- `NAU.TrackedSpells` closed over `trackedSpells` and `BuildTrackedSet` before
  either was declared, so both resolved to nil globals and the tracked source
  would have come back empty. Forward-declared.
- The edit box helper owned `OnTextChanged` for its placeholder, so the search
  box's own handler silently replaced it. Changed handling is now a parameter,
  and the two are chained rather than racing.

## 0.2.0

Finding a spell id, and tracking one in combat.

- **`/na scan [unit]`, and Scan buttons in the Spells tab.** Lists every aura on the
  unit with its real spell id, icon and whether it will work in combat, and adds it
  to the group with one click. Out of combat nothing is secret, so this is the
  reliable way to get an id — the number shown for an ability on a website or in a
  tooltip addon is often the *cast*, and the aura it applies carries a different one.
- **The Cooldown Manager bridge.** Blizzard's Cooldown Manager is not an addon, so
  it may read the aura data we may not, and it leaves a plain `cooldownID` and a
  plain `auraInstanceID` on its item frames. Reading those recovers the
  spell-to-aura mapping the secret system withholds, **without calling a restricted
  API at all** — so a spell the manager tracks can now be followed in combat even
  though its own lookup goes quiet. Such spells are marked *via Cooldown Manager*.
  - Only covers spells the manager tracks for your current spec.
  - `CooldownViewerMixin:OnHide` unregisters `UNIT_AURA`, so a **hidden** Cooldown
    Manager stops updating and the bridge goes stale. `/na diag` reports whether it
    is visible, because a silently-asleep bridge looks exactly like a spell that is
    simply not up.
- Listed spells are now resolved one at a time rather than all-or-nothing, so a
  list that is part declassified and part Cooldown-Manager-tracked works throughout
  instead of falling back wholesale.
- `/na diag` reports how many icons each group is getting from each path.
- The tracked-spell set is cached and invalidated on spec, talent and hotfix
  events. Rebuilding it per row per refresh was the slowest thing in the addon.

## 0.1.1

- A single line in the options window - "Part of the nugs suite" - shown only when
  nugsSuite is not installed. A note, not a warning, and not a dependency: this
  addon works exactly the same on its own, and the suite is only worth having once
  you run more than one of them.
- Listed in nugsSuite's roster, so it can be launched from the suite's minimap
  button and its settings travel in a suite profile string.

## 0.1.0

First build.

- **Groups are the unit of everything.** Each one owns its anchor, growth
  direction, size, filter and look, so two groups can be completely different. A
  group of one is a single icon placed anywhere on screen.
- **Nine units** — you, target, focus, pet and boss 1-5.
- **Category filters** built on the client's own aura filter tokens, so they keep
  working in combat, in raids and in keys: crowd control, major and external
  defensives, raid-frame relevance, dispellable-by-me, and cancellable.
- **Spell lists** drive a group directly, one lookup per spell, in the order you
  set. Each entry is marked with whether the client will actually let it be read,
  and a group whose spells are all unreadable falls back to its categories.
- **Sorting is done by the client** — mine first, time remaining, name — because
  comparing two expiry times is an operation addons are no longer allowed to
  perform.
- Icons carry a cooldown swipe, timer text, stack count and an optional border
  coloured by dispel type.
- `/na diag` reports what the client is currently willing to tell the addon, per
  group and per listed spell.
- Registers with nugsSuite for settings export and minimap consolidation.

Written against retail 12.0.7 (build 68887). Two notes on that, since both cost
time to discover and neither is guessable from older documentation:

- The `AuraContainer` frame type, which draws floating aura icons for you, does
  **not** exist on 12.0.7 — it arrives in 12.1. The display here is hand-rolled and
  probes for the engine, so a later version can hand over rather than be rewritten.
- The `IMPORTANT` and `STEALABLE` filters and the `!` negation prefix are all
  absent on this build. `IMPORTANT` existed in 12.0.1 and returns in 12.1;
  `STEALABLE` was never a filter. Only the thirteen tokens the client actually
  ships are offered, and exclusion appears only for `CANCELABLE`, which is the one
  with a `NOT_` partner.
