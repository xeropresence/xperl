# X-Perl UnitFrames

A complete replacement for Blizzard's unit frames: player, pet, target, focus, the
target-of frames, party, raid, raid pets, boss and arena. Portraits, cast bars, heal
prediction, range fading, HoT and aggro highlights, all configurable from one options
window and from Edit Mode.

X-Perl began as Zek's extended version of Nymbia's Perl UnitFrames. The original project
stopped in 2016 on the Legion client. This version runs on **Retail 12.1** and
**WoW: Forever**. It ships as a single add-on, its frames work with Edit Mode, and
health, auras and casts keep updating in combat under the add-on restrictions
introduced in 12.0.

## Supported clients

| Client | Patch | Interface | TOC |
| --- | --- | --- | --- |
| Retail | 12.1 | 120100 | `XPerl.toc` |
| WoW: Forever | 1.60.1 | 16001 | `XPerl_Camelot.toc` |

One download covers both clients; each client loads its own TOC.

## Features

### Frames

- **Every unit:** player, pet, target, focus, target's target and its target, focus
  target, pet target, party (with party targets and party pets, and yourself first with
  Options → Party → "Show Player"), raid (up to 40), raid pets, boss 1-5 (Retail only) and
  arena 1-5 (arena opponents, and the battleground flag carriers, which is all they show
  on WoW: Forever).
- **Pick what you use:** Options → All → "X-Perl Frames" switches each frame type on or
  off. A frame type that is switched off leaves Blizzard's own frame in place.
- **Portraits:** 2D or 3D, with hit indicators over the portrait and a red or green
  flash on the frame border when the unit takes damage or healing. Creatures in instances
  (and units seen through them, like their target) show the 2D portrait: the game hides
  their identity there, and a 3D model needs it.
- **Cast bars on every frame:** cast time and latency, and a shield icon when the
  cast can't be interrupted.
- **Class resources** (Retail) under the player frame, with Options → Player → Class
  Resources → "Show special bar": X-Perl's death knight runes (coloured for your
  specialization), or the game's own Soul Shards, Holy Power, Chi, Arcane Charges,
  Essence or Devourer Soul Fragments bar, in the specializations that use them. Death
  knights can tick "Blizzard Runes" for the game's rune bar instead. Untick "Docked with
  Player" to place the bar in Edit Mode. The same box can move the game's totem frame
  under the player frame.
- **Heal prediction:** your incoming heals, other players' incoming heals, absorb
  shields and heal absorbs, in and out of combat. A glow marks absorbs that don't fit on
  the bar.
- **Full numbers:** health, power and experience texts abbreviate large values (12.3K);
  Options → Global → "Full Numbers" shows them in full (12345).
- **Status icons:** raid target marker, group leader, raid assistant, master looter,
  main tank, main assist, assigned role, and in combat (or resting, on the player frame).
  By default the group icons and the role icon line up from the left end of the name bar,
  closing up over the ones not shown, and the combat icon keeps the top right (on raid
  frames with the role icon beside it). You can put each icon on one of nine spots on the
  frame, or hide it. On the player and pet frames the top row starts at the name bar,
  past the portrait (the raid target keeps the top left corner over the portrait); on party
  frames all spots are the name bar's, apart from the raid target's top left, which is the
  portrait's. A main tank's tank role and a main assist's damage role show only the main
  tank or main assist icon.
- **Threat** on the pet, target, focus and party frames; **level, class icon,
  classification** (elite, rare, boss) and reaction colours.
- **Pings:** pinging a frame pings the unit it shows (a party member, their target or
  pet, an NPC), as on Blizzard's frames.
- **Pet happiness** (WoW: Forever): the hunter pet's happiness icon below the pet frame's level
  box. Hover it for the pet's damage, loyalty and diet.
- **Pet experience** (WoW: Forever): the hunter pet's experience bar below its mana bar.
  Options → Pet → "Pet XP Bar" switches it off.
- **Surnames** (WoW: Forever): frames show players' full names. Your own shows only your
  first name while "My Secondary Name" is off in the game's Options → Nameplates, and
  follows that option as soon as you change it.

### Raid

- Sort by group (8 groups) or class (13 columns) or by role, and filter by group
  or class.
- **Linked groups:** dragging group 1 moves the whole raid and keeps the arrangement.
  Moving any other group on its own breaks the link. "Link Raid Groups" restores it.
- "4 Wide" arranges the groups in rows of four.
- "Show in Party" shows the raid frames when you are in a party, with the party in them
  (yourself included, and the party's pets with the raid pets); "Hide Party Frames" below
  it hides the party frames meanwhile.
- Ready check, role icons, and status texts (dead, ghost, offline, AFK, feigning death,
  being resurrected).
- Raid pets, filtered to hunter pets, warlock pets or both.

### Buffs, debuffs and highlights

- Buffs and debuffs are drawn by the game's own aura containers, so they stay
  visible in combat, encounters, keystones and PvP.
- A frame's buffs and its debuffs are two separate rows with the same settings each:
  on or off, icon size, wrapping and row limit, above the frame or below it (so one row
  can sit above and the other below), "Castable Only" or "Curable Only", "Only Mine" and
  "Big Own". Party frames can put either row beside the frame, raid frames either row
  beside or below the bars, and the player frame hides Blizzard's buff frame and its debuff
  frame separately. Set them up side by side in Options → Auras, where a dropdown picks the
  frame type ("Aura Options" on a frame's own tab opens it for that frame), or in the
  "Buffs" and "Debuffs" groups of a frame's Edit Mode dialog.
  Settings from older versions, where the debuffs followed most of the buff row's
  settings, are carried over so the frames look as before.
- "Only Mine" limits a row to the auras you cast, whoever the unit is: on the player, pet,
  party and raid frames too, and on a friend or an enemy alike.
- An enemy's buffs that you or someone in your group can purge or steal (Purge, Dispel
  Magic, Spellsteal and the like) come right after your own. "Purgeable Glow" (Options →
  Auras → "All Frames") gives them a turning glow. "Big Purgeable Buffs"
  (target, boss and arena frames) draws them double size. A friendly unit's buffs get none
  of this.
- The cooldown indicator and the countdown are set for buffs and for debuffs separately,
  for every frame (Options → Auras → "All Frames").
- "Countdown" shows bare seconds on aura icons, with tenths in the final second;
  "Countdown Start" controls how early the number appears. "Timer Add-on"
  leaves the countdown to a cooldown text add-on such as
  [tullaCTC](https://www.curseforge.com/wow/addons/tullactc) or
  [OmniCC GODMODE](https://www.curseforge.com/wow/addons/omnicc-godmode-midnight-forever):
  the icons then show the game's own cooldown numbers, styled by that add-on. With OmniCC
  GODMODE on Retail, `/reload` after switching "Timer Add-on" off, or the game's numbers
  stay on beside X-Perl's. The original OmniCC doesn't work on Retail since 12.0.
- The stack count and countdown text grow with the icon: the row's icon size sets them,
  and icons drawn double size ("Big Own", "Big Purgeable Buffs") get double size text.
- For a unit out of sight (in another zone, or beyond your view range) the game can't
  tell who cast an aura, so its auras aren't split into yours and everybody else's: each
  shows once at normal size, and a row set to show only your own auras stays empty.
- "Castable Only" also shows the armour buffs critical heals leave: Inspiration for
  priests and Ancestral Fortitude for shamans, from your heals and other priests' or
  shamans' alike ("Only Mine" still limits them to yours).
- A party row shown beside the frame keeps its icon size; "Wrap" wraps it at the frame's
  width.
- Raid frames that show both buffs and debuffs in the same place share its icon limit:
  debuffs first, buffs after them.
- Status highlighting outlines a friendly unit's frame in red while it has aggro, marks
  your target, and highlights it in a debuff type's colour while it has a Magic, Curse,
  Disease or Poison debuff ("Debuffs", with "Only Curable" for debuffs you can cure;
  Options → Global). The debuff highlight is an outline (Border), a tint of the frame's
  background (Background, as older X-Perl versions did; the portrait isn't tinted), or
  both (the default). The outline's colour adds to the aggro and target colours.
  `/xperl debuffs` previews it on every frame.
- HoT highlights (Options → Global → Status Highlighting): your own HoTs give a unit a
  timer bar along the top of its health bar ("Sparkles"), or a blue outline without
  Sparkles. Only heal over time spells count (Rejuvenation, Renew, Riptide, Renewing Mist,
  Reversion, Eternal Flame and the like), not shields, Atonement or Prayer of Mending. The
  bar times your HoT with the most time left, and the bar, or the outline, fades in and out
  for that HoT's last 5 seconds. "Extra Sparkles" adds a burst of sparkles on the health bar
  when you put a new HoT on a unit. "HOT Counter" shows how many HoTs a unit has from
  anyone, up to 9: green when one of them is yours, red otherwise. All of it works in
  combat; HoTs and Sparkles are on by default, the counter only for healing classes.
- **Aggro warning:** in a group, "- AGGRO -" shows in the middle of the screen while a mob
  is attacking you, and "- PET AGGRO -" while one is attacking your pet. Move and resize it
  in Edit Mode ("X-Perl Aggro Warning"); switch it off in its Edit Mode dialog or with
  Options → Helpers → "Aggro Warning".
- Player buff row with weapon enchants first; right-click a buff to cancel it.

### Range finder

Fades units that are out of range, using a class spell (or one you drop on the range
finder's spell button) or a fixed 40 yard check. Classes without a range spell get the
40 yard check. The whole frame, the name or the bars can fade separately. The optional
debuff check also fades units that have nothing to cure, so only units in range that
need curing stay clear.

### Targeting counters

The player frame counts the group members targeting you (healers only by default).
The target frame counts the group members targeting your target, you and pets
included. Click a counter to list them in the "X-Perl Targeting" window. Options →
Helpers switches the counters; untick "Count Only Healers" there to count everyone in
the group who is targeting you, pets included. They are also in the player and target
frames' Edit Mode settings.

In instances the game hides whom group members target unless it's a player or a pet,
so the target frame's counter shows "?" for other targets there.

## Installation

1. Download the latest release and extract it into the client's `Interface\AddOns`
   folder:
   - Retail: `World of Warcraft\_retail_\Interface\AddOns\XPerl`
   - WoW: Forever: `World of Warcraft\_forever_\Interface\AddOns\XPerl`
2. The folder must be named `XPerl`. If you install from a clone of this repository,
   rename the folder to `XPerl`.
3. **Upgrading from an older X-Perl:** older versions came as separate add-ons. Delete
   every `XPerl_*` folder (`XPerl_Player`, `XPerl_RaidFrames`, `XPerl_Options`, ...)
   from `Interface\AddOns` before starting the game. Your settings carry over.

## Getting started

- **Options:** left-click the minimap button or type `/xperl`. While the options window
  is open, all frames are unlocked and empty frames show placeholders so you can see and
  drag them. Each frame type has a tab, boss and arena frames included; the Player,
  Party and Raid alignment section on the left shows on the tabs of those frames, and on
  the Boss and Arena tabs it has their scale, width and spacing. The
  button above Frame Layout opens the game's settings on the selected tab's page. The
  window opens in the middle of the screen, and on a screen too small for it, as at a
  high UI scale, it shrinks to fit.
  Right-click the minimap button for quick raid toggles. If you use a
  LibDataBroker display, X-Perl also adds a launcher to it.
- **Game settings:** Esc → Options → AddOns → X-Perl UnitFrames has the global settings
  and the frame switches, with a page per frame type below it holding that frame's
  settings. The panel's search box finds them by name. Colours, bar textures, frame
  layouts and the other pickers are only in the options window; "Options Window" at
  the top of the page opens it.
- **Edit Mode:** open Edit Mode (Esc → Edit Mode). Every X-Perl frame is listed as
  "X-Perl Player", "X-Perl Target", "X-Perl Raid Group 1" and so on. Drag a frame to
  move it, or click it to open its settings dialog.

## Edit Mode layouts

Frame positions are saved per Edit Mode layout. Modern, Classic, your own layouts and
character-specific layouts can each arrange the frames differently, and switching
layouts, including through a specialization change, moves the frames with them.
Whether raid groups 2-13 follow group 1 is part of a layout's positions. Copying a
layout copies its X-Perl positions, and renaming or deleting a layout carries over.

Frames you haven't moved in a layout sit where that layout puts Blizzard's own frames.
The player, target and focus frames, with their pet, pet target, target-of-target and
focus-target frames, are at the top left in Classic and above the action bars in
Modern and Gamepad (and in layouts copied from those). Party, raid, boss and arena
frames keep the same default spot in every layout, as Blizzard's do. Edit Mode's
"Reset Position" puts a frame back on its default for the active layout.

Frame settings (scale, portrait, texts, buffs, cast bar, status icons, ...) and the
global options (colours, bar textures, tooltips, ...) are the same in every layout,
whether you change them in the options window or in a frame's Edit Mode dialog. With
"Save Settings Per Character" ticked, a character keeps its own settings; without it,
it uses the settings shared by every character that has it off. Each character has its
own tick, and switching it overwrites neither set: ticking it again brings back that
character's own settings. Up to 4.9.2 the tick applied to all characters at once, and
switching it copied one set over the other; each character starts with the tick it
had then.

Versions before 4.4.0 kept frame settings per layout as well. On the first login after
updating, the frames keep the settings of the layout you were using; each other
character's own settings (with "Save Settings Per Character") take those of the layout
that character last used. Other layouts' frame settings are dropped.

The first time X-Perl sees a layout, it gives it the frame positions in use, so an
upgrade keeps your setup.

On WoW: Forever, X-Perl files a character's settings under its ruleset and full name
(`Forever-PvE` / `First-Surname`), not under the server name the client reports
(`CAMWOW US1 Realm 5 PvE`), which is not tied to the character. Each character's
existing settings move over the first time it logs in.

## Commands

| Command | |
| --- | --- |
| `/xperl` | Open the options window |
| `/xperl lock`, `/xperl unlock` | Lock or unlock the frames (unlocked shows placeholders) |
| `/xperl export` | Show your settings and the active layout's frame positions as a profile string |
| `/xperl import` | Paste a profile string: it replaces your settings and the active layout's frame positions |
| `/xperl config list` | List saved per-character settings and the Edit Mode layouts X-Perl has data for |
| `/xperl config delete <realm> <name>` | Delete another character's saved settings and its "Save Settings Per Character" choice (WoW: Forever: `<ruleset> <First-Surname>`, as `config list` shows them) |
| `/xperl version` | Show the add-on version, client, build and interface |
| `/xperl debuffs [magic \| curse \| disease \| poison]` | Preview the debuff highlight on every frame: the four colours in turn, or the one named. Run `/xperl debuffs` again to stop |

Profile strings are plain text. They are an easy way to share a setup or to keep a
backup outside the game.

## Key bindings

Under Options → Key Bindings → X-Perl:

| Binding | |
| --- | --- |
| Toggle Options Window | Open or close the options window |
| Toggle Raid Windows | Show or hide the raid frames |
| Toggle Raid Sort by Class/Group | Switch the raid sort |
| Toggle Raid Pets | Cycle all pets → hunter pets → warlock pets → off |
| Toggle Buffs/Debuffs/none | Switch what the raid frames show |
| Toggle Castable/Curable | Show only buffs you can cast and debuffs you can cure on the raid frames |
| Toggle Range Finder | Switch range fading on or off |

## Click casting

Every X-Perl unit button is registered in the `ClickCastFrames` table, so Clique and
other click-cast add-ons that use it work without extra setup.

Frame names, for add-ons and macros that need them:

| Frame | Name |
| --- | --- |
| Player, pet | `XPerl_Player`, `XPerl_Player_Pet` |
| Target, focus | `XPerl_Target`, `XPerl_Focus` |
| Target-of frames | `XPerl_TargetTarget`, `XPerl_TargetTargetTarget`, `XPerl_FocusTarget`, `XPerl_PetTarget` |
| Party | `XPerl_party1` - `XPerl_party5`, pets `XPerl_partypet1` - `XPerl_partypet5` (the fifth is used while "Show Player" puts you in `XPerl_party1`) |
| Raid | group headers `XPerl_Raid_Grp1` - `XPerl_Raid_Grp13`, raid pets `XPerl_Raid_GrpPets` |
| Boss, arena | `XPerl_Boss1` - `XPerl_Boss5`, `XPerl_Arena1` - `XPerl_Arena5` |

Raid buttons are children of their group header, e.g.
`XPerl_Raid_Grp1:GetAttribute("child1")`.

## Not included

Some modules from older X-Perl versions are gone, because the game no longer gives add-ons the
information they need:

- **Raid Helper** (main tank list). Its target counters live on as the player and target
  frames' targeting counters, and its "- AGGRO -" warning as the aggro warning.
- **Raid Monitor** (cast monitor, mana and health totals).
- **Raid Admin** (roster save/load, item check, roster text).
- **Custom raid highlight** (per-zone debuff icons).
- Features that read the combat log: shield absorb tracking, HoT cast detection,
  "own damage only" hit indicators.
- Shield, Prayer of Mending and incoming-heal highlights: in combat the game hides which
  spell an aura is and how much healing is incoming. Absorbs and incoming heals show on
  the health bar with heal prediction instead.
- Voice-chat speaking indicators.
- Features that stopped working in combat, encounters or instances once the game started
  hiding unit health, auras, ranges and add-on messages:
  - fading bars
  - the range finder's health check, its 10 and 30 yard modes and item (bandage) range
    checks
  - the 30 yard indicator on party frames
  - the low-health screen flash (the out-of-control flash stays)
  - threat on boss frames
  - the death knight rune energize flash
  - Spirit of Redemption shown as dead
  - counting enemies that target you
  - the Tooltip Buff Helper and caster names in aura tooltips
  - CT_RaidAssist soulstone, resurrection-accepted and cooldown statuses

## Reporting problems

Install [BugGrabber](https://www.curseforge.com/wow/addons/bug-grabber) and
[BugSack](https://www.curseforge.com/wow/addons/bugsack) so errors are captured instead of popping up. When you
report a problem, include:

- the output of `/xperl version`
- the full error text from BugSack
- what you were doing (solo, party, raid, instance, combat) and which frame was affected

## Languages

English, German, Spanish, French, Italian, Korean, Russian, Simplified Chinese and
Traditional Chinese.

## Development

| Path | Contents |
| --- | --- |
| `XPerl.toc`, `XPerl_Camelot.toc` | The two TOCs; identical apart from the interface number |
| `XPerl*.lua`, `XPerl*.xml`, `localization*.lua` | Core: settings, templates, minimap button, highlights, slash commands, profiles |
| `XPerl_EditMode.lua`, `XPerl_EditModeSettings.lua` | Edit Mode frames, per-layout data and the settings definitions shared by the Edit Mode dialogs and the game's Settings panel |
| `XPerl_SettingsPanel.lua` | X-Perl's pages in the game's Settings panel (Options → AddOns) |
| `Units/` | Shared unit frame framework (`UnitFrame.lua`, `CastBar.lua`, `Templates.xml`) and one Lua/XML pair per frame type |
| `XPerl_Options/` | Options window and its localizations |
| `Libs/` | LibStub and LibEditMode, bundled unmodified |
| `Images/` | Textures |

To run a checkout in the game, `dev-link.bat` (Windows; not in the release zips) links
it in through two junctions:

```
<client>\Interface\AddOns\XPerl  ->  <main checkout>\.addon-link  ->  <active worktree>
```

- `dev-link install "<client>\Interface\AddOns"`: once per client (Retail, WoW: Forever).
  An installed `XPerl` folder there is kept as `XPerl.installed`.
- `dev-link` from a worktree: makes that worktree the one every installed client loads.
  `/reload` picks it up, unless a TOC changed (restart the game then).
- `dev-link status ["<AddOns folder>"]` shows where the links point;
  `dev-link uninstall "<AddOns folder>"` removes the client's link and restores
  `XPerl.installed`.

Checks (CI runs all three on every push):

- `python3 .github/scripts/check_tocs.py`: both TOCs agree and every listed file
  exists with the exact case.
- `luac5.1 -p` on every Lua file.
- `luacheck .`: `.luacheckrc` declares the client API as read-only globals, so a call to
  a function the client no longer has shows up as an undefined global. `Libs/` is
  excluded.

## Releases

Pushing a tag to GitHub publishes the release in two places:

- **CurseForge** builds its file through a repository webhook (see CurseForge's
  [automatic packaging](https://support.curseforge.com/support/solutions/articles/9000197281-automatic-packaging)).
- **GitHub**: `.github/workflows/release.yml` builds the same zip and publishes it as a
  GitHub release named after the tag, with the commits since the previous tag as
  release notes.

Both read `.pkgmeta`: the zip holds one `XPerl` folder with both TOCs, so one file
covers Retail and WoW: Forever. Dotfiles and `.github/` are left out.

The version comes from the tag: both TOCs say `## Version: @project-version@`, which the
packager replaces with the tag name, and `XPerl_VersionNumber` reads it back from the TOC.
A git checkout, where the token is still in the TOCs, calls itself `dev`.

1. Tag the commit to release and push the tag:

   ```sh
   git tag -a 4.0.2 -m "4.0.2"
   git push origin 4.0.2
   ```

2. A tag containing `alpha` or `beta` (e.g. `4.1.0-beta1`) becomes an alpha or beta
   file on CurseForge and a pre-release on GitHub; any other tag is a release.

If the GitHub release is missing for a tag (its run failed, or the tag predates the
workflow), run the Release workflow from the Actions tab with that tag; this doesn't
touch CurseForge.

## Credits

- **Nymbia**: Perl UnitFrames, the original.
- **Zek**: X-Perl.
- **Resike, Asixandur, playerlin, tharai** and the translators: maintenance from
  2013 to 2016.
- **p3lim**: LibEditMode.

## License

GNU General Public License v3; see [LICENSE.txt](LICENSE.txt).
