# PoB live assistant client

For a player walkthrough see [START HERE](START%20HERE.txt) or Tree > Optimise > Help.

## Rolling master and releases

The owner's working installation is the rolling master. Develop and merge here.
Back up changed files first and wait until the client is closed before replacing files.
Preserve personal builds, settings, history, shortcuts and local changes. Staging copies
are temporary. Bring tested changes back to the master and verify them there before
packaging. Release candidates are snapshots of this master. Never leave the owner
on an older version or treat a dist folder as the development source.

## Start here for a new agent

Read the global operating rules in [AssistantGuide.lua](src/Modules/AssistantGuide.lua)
before evaluating a build. The same text appears in **About > Agent guide**,
**Tree > Optimise > Agent guide**, **More > Agent guide** on all
build tabs and the bridge's `state.agentGuide.text`.
Run `./Send-AssistantCommand.ps1 guide` for the rules alone, even at build
selection. The guide has no build state, history, personal defaults or session
details. Copy for agent copies only the rules. Keep this source general.

## Reviewing upstream changes

Use Ctrl+U to check the official stable branch. The Windows helper in runtime
reads the upstream manifest and downloads a pinned archive only on request.
The bridge state includes upstreamUpdate.phase, latest, installed, count and
the absolute review path when ready. Read UPDATE_POLICY.md before processing
the local handoff. A review can be cached while offline. Do not infer freshness
from the presence of a folder. Verify the baseline and local changes again.

The bundled manifest records the last integrated upstream version. Keep it
unchanged during partial merges. Rebuild the worker from the developer tree
with launcher/Build-Updates.ps1. Use launcher/package_client.py to assemble
a separate release. Neither the staging area nor local builds are distributed.

## Tree variants and sidebar

Choose **Save as new tree** in a current optimiser preview to open a named
copy with its own passive allocations, locks and socket assignments. Save the
build normally to persist the trees. A generated jewel joins the shared item
list. Plans changing equipment, skills or level require a separate build to
keep the original setup intact. The tree dropdown switches between variants.

Click a sidebar heading to collapse or expand it. Shift-click acts on all
visible groups. Right-click a stat to pin it, reorder pins, hide it, or add a
supported stat to Goals. Right-click a heading to restore hidden stats.
Preferences save with the build. Warnings and calculations still include
hidden rows. Tree Compare shows the active tree's changes against the selected
tree. Values marked pp are percentage point differences.

Use Ctrl+K to find commands. More includes Import/Export, Notes, the guide,
tree management, lock mode, version conversion and reset. Analyse includes
Node Power, diagnostics, pathing, attribute balancing and cluster discovery.
Click the issue count to review warnings and jump to the relevant tools.

**Optimise** opens Goals, Restrictions and Search. Select the scope and
choose Run optimisation. The comparison table hides unchanged stats by
default. Use Plan details for passive changes, item text and diagnostics.

## Affinity jewels

Use the unique list to configure Pale Sovereign's Demand. Pick one Lesser,
one Moderate and optionally one Greater variant. Hover over the jewel for
matching slots and tier effects. Check Analyse or the bridge's dependencies
response for active thresholds, inferred tags and unsupported effects.
The rule table is in [Affinities.lua](src/Data/Affinities.lua), based on
[PoE2DB's tier data](https://poe2db.tw/us/Pale_Sovereigns_Demand).

Count an active equipped item once per matching modifier tag. Exclude jewels
(including gear sockets), charms and flasks. Prefer advanced item text with
tags. For untagged affixes the client infers only tags shared by all matching
local templates. A plain import can be incomplete. Keep active affinity tiers
is enabled by default, including ally-only bonuses and unmodelled tiers.
Set keepAffinities=$false to explore losses. Under Add stat, pick the tag
count for a higher threshold, e.g. AffinityItems_aura with an absolute
minimum of 6. Counts and unlocked tiers are distinct. The latter are capped
at 3, 5 or 7 for each rolled affinity.

Compare copied jewel supports a spare or a replacement in the current socket.
Owned jewels participate in the normal placement search. The whole-build pass
also samples up to 48 gear pairs to restore lost tags at the current level
without mandatory path changes. Review the final count and each affected
tier. Unsupported conditional mechanics are shown as unmodelled and do not
contribute numerical bonuses. Never add a manual duplicate for supported tiers.

## Optimiser 2.1 discovery and agent tools

**Analyse > Discover clusters** scans the current shared tree for the selected
objective. Find node centres the first endpoint. The top 100 are ranked by gain per
point before refunds. Each route measures a shortest eligible path to a notable
or keystone, or the union of those paths within a passive group. Shared connectors
count once. The scan excludes unsupported paths, ascendancies, sockets and weapon
branches. It does not enumerate all subsets or alternate connectors.

**Exhaustive** feeds up to eight positive routes each from local, distant (over
12 points) and combined groups into the normal connected refund search. This
is additional to the local search and rebuild. Balanced whole-build searches
also try relevant capacity paths. The combination pass tests up to 64 pairings
of funded paths with compatible spare items for the affected slot, including
items outside the usual shortlist. Inspect coverage, dependencyAttempts and
errors. A route can fail funding, locks or minimums. Both curse and mark capacity
above one are preserved by default. An explicit Minimum or Maintain row for
that stat replaces the default, or use keepCapacity=$false in bridge constraints.
Review the full passive text for trade-offs such as curse delay.

Run these commands from the repository with a ready bridge. Read state again
after any edit. Poll simulation_status until complete for every asynchronous
command before starting another. A new job replaces the current report.

```powershell
$rev = (./Send-AssistantCommand.ps1 state | ConvertFrom-Json).revision
./Send-AssistantCommand.ps1 dependencies -ExpectedRevision $rev -Query Life
./Send-AssistantCommand.ps1 discover_clusters -ExpectedRevision $rev -Kind TotalEHP -Limit 20
./Send-AssistantCommand.ps1 simulation_status
```

* `dependencies` immediately returns attribute, resistance and spirit margins,
  active curse/mark sources and candidate passive alternatives. Query accepts
  one internal global modifier name, e.g. Life or EnemyCurseLimit. A missing
  source can be skill-specific. Values are modifier contributions, not final gains.
* `diagnose` also returns slotChecks. Each isolates removal of one active equipment
  slot and reports selected losses including attribute margins, resistance,
  spirit, mana balance, capacity, aura magnitude, presence and passive tick rates.
  Check errors and test the actual replacement before drawing conclusions.
* `discover_clusters` accepts an optional literal node name substring via -Query.
  Limit caps returned results from 1 to 100. Read coverage for skipped endpoints,
  duplicate paths and failed measurements. Use the returned add IDs as a starting
  point. The standalone scan uses the current level and does not spend or refund points.
* `simulate_batch` measures 1 to 100 independent plans against one baseline.
  Use -EditsFile with a JSON array. Each plan accepts label, add, remove and
  items. Items take a slot and either a spare item id or raw item text. Up to
  two equipment changes and one weapon change per plan. No jewels or flasks.
  Example input for a build with a second ring slot

```json
[
  {"label":"original"},
  {"label":"ring only","items":[{"slot":"Ring 2","raw":"Rarity: Rare\nTest Ring\nTopaz Ring\n--------\n+80 to maximum Life"}]}
]
```

```powershell
./Send-AssistantCommand.ps1 simulate_batch -ExpectedRevision $rev -Kind TotalEHP -EditsFile plans.json -Constraints @{ehpPercent=0}
./Send-AssistantCommand.ps1 simulation_status
```

Compare original, path alone, item alone and both together. Read each row's
error, saved (negative means extra points needed), stats, delta, meetsTargets
and violations. No constraints means no EHP floor. Passing a constraints object
uses normal optimiser floors including the default 100% EHP unless overridden.
Batch previews check connectivity and requested numerical targets. They do not
enforce locks, repair attributes or certify budget, equipment or gem legality.
Use the optimiser for funded plans. Discovery and batch reports cannot be applied.

### Generate a trade search URL offline

For Portal navigation, worked searches, crafting checks and pricing against
buyer alternatives, read [the PoE2 trade handoff](POE2_TRADE_HANDOFF.md).

Use Python 3.9+ and a long PoE2 trade URL with a token starting with H4sI.
Short search IDs require the trade service. No login data is needed for conversion.

```powershell
python trade_search.py --decode $longUrl | Set-Content -Encoding utf8 filters.json
# Edit the JSON file, preserving filter IDs, groups, minimums and status.
python trade_search.py --league "Conquerors of Wraeclast" filters.json
```

The helper accepts a filter object on stdin or from a file. Encode the inner
object directly without a query/sort envelope. Compact UTF-8 JSON, gzip it,
encode URL-safe Base64 and strip trailing equals signs. Append the token to
`https://www.pathofexile.com/trade2/search/poe2/<percent-encoded league>/`.
Decode the resulting URL to verify the filters. This is a client URL format,
which may change. The helper does not validate current stat IDs, fetch listings
or estimate prices. Verify the search on trade before relying on it.

## Analyse and compare

**Analyse > Balance attributes** also appears under Optimise > Restrictions
as Attributes. Choose the surplus attribute. Leave each minimum
blank for automatic equipment and gem requirements or enter a higher total.
This separate preview uses the current shared tree and its locks. It ignores
other search settings, keeps special choices and spends no new points.
It checks one minimum-edit assignment per reachable distribution of normal
attribute nodes. Location-sensitive effects can distinguish permutations of
the same counts. Review resource changes before applying. Ctrl+Z undoes it.

For a read-only preview with the bridge, use
`./Send-AssistantCommand.ps1 balance_attributes -Kind Str -ExpectedRevision $revision -Constraints @{Int=120}`.
Choose Str, Dex or Int and optionally supply total floors under the same
keys. Poll simulation_status. An empty result includes an explanatory message.

**Optimise > Search > Analyse build** checks the current configuration independently
of the search settings. The equivalent read-only scan is
`./Send-AssistantCommand.ps1 diagnose -ExpectedRevision $revision`. Poll
`simulation_status` for `findings`, candidate `results`, `errors`, `skipped`,
`omittedPaths` and `runeTests`. Inspect the deltas before acting. These
observations do not meet a user-defined search profile automatically.

The scan checks attribute margins, resistances, Spirit, banner overlap,
support compatibility and selected equipment slots. It samples individual
unlocked refunds, up to 40 shortcut candidates and single armour rune swaps.
Rune trials cover recognised empty, Iron, Body and Mind sockets against
greater defensive and elemental runes. They show EHP improvements and may
reduce other stats. Verify ownership, socket restrictions and effects that
PoB does not model. The scan does not enumerate crafts or change the build.

After either optimiser preview, **Compare** sorts the plans by column.
Pin plans to keep them first. Open **Details > Show tree** for passive,
attribute and jewel markers. **Back to plans** returns to the selected row.
Pins belong to the session history entry. Stale entries are review only.

This prototype connects local commands to the build currently open in the real
PoE2 PoB application. It uses the application's own build objects and calculation
cycle. It does not control the desktop, mouse, keyboard or foreground window.
There is no network listener, tunnel, arbitrary Lua evaluation, or embedded chat.
Conversation takes place in Codex; commands pass through a local JSON mailbox.

## Start and connect

Double-click **PoB - Passive Aggressive.exe** to open the custom client and start the
assistant connection without a terminal. Keep the executable beside the
src and runtime folders. A Windows shortcut can live anywhere.

For development or a background session, the existing scripts still work.

```powershell
./Start-AssistantPoB.ps1
./Send-AssistantCommand.ps1 state
```

The PowerShell script starts in the background by default and waits for PoB's heartbeat.
Use `-Visible` when you yourself want to launch the window normally. A healthy
existing connection is reused; this does not bring its window to the foreground.
For an agent shell that owns child-process lifetime, use `-KeepAlive` and leave
that command session running. No administrator privileges or API key is needed.
Do not launch several copies of the executable against one connection file.

This source checkout is separate from your normal installed PoB. Its development
mode saves builds under `src/Builds` and disables upstream automatic updates.
Open/import your intended build in this custom client before asking for changes.

## PoE2 1.0 characters and banners

Import the passive tree and jewels before importing items and skills. This lets
the client check equipment against passives such as Lord of the Wilds. The tree
import restores permanent rewards from free campaign passives and their choices
from skill overrides. Check the free campaign nodes on the passive tree after import.
RC3 migrates recognised legacy choices once and respects explicit exclusions.
Reimport the character if an older import turned everything off. The client
cannot reconstruct those choices from the XML alone.

**Configuration → Banner Skills → Inside placed Banners?** starts on.
Uncheck it to model time outside them. An explicit off setting survives reload.
Older XML with no saved value uses the new default.
Disable individual banner groups in Skills to compare partial coverage.
Each distinct banner applies Inspiring Leader separately. Increased aura and
banner magnitudes add together before the game rounds each grant. Bonded rune
bonuses still require a source that enables them. This setting also applies to
optimizer previews, so choose the coverage you want before locking resistances.

**Banner aura (allies)** shows the average outgoing multiplier of the active
banner types, with 100% as the unmodified value. Hover comparisons show both
values even outside banners. Auras that cannot affect allies score zero.
Select **Banner aura magnitude (allies)** to rank by aura strength. **Keep each banner's ally magnitude**
protects each banner separately, including when targeting another stat.
The objective measures magnitude only. Check area, duration and gear needs
separately and lock any passives or equipment you depend on.

Open **Skills → Glory regen** to compare passive generation for enabled skills
in the active weapon set. The popup separates one-second and two-second gains,
then shows the average per second, estimated refund and seconds / ticks.
The sidebar shows **Glory per 2s** and each banner’s fresh / replacement ticks.
Hover the refill row for times and refund amounts. Fresh starts empty.
Replacement assumes replacing the same active banner triggers its expiry
refund once. **Configuration → Banner Skills → Replacement Glory refund**
defaults to Scaled (estimate), which multiplies the expiry percentage by
Glory generation and caps it at 100%. Unscaled uses the printed percentage.
Off or losing the refund source makes replacement timing equal fresh timing.
Always check the actual ascendancy and base gain before comparing builds.
Hover over the total to see how the one-second and two-second sources combine. A tick counts one instant with any gain, so
compare elapsed seconds across builds with different tick intervals. Calcs includes the base values and
scaling. Conditional periodic sources use the nearby Rare or Unique enemy
count and recent Life Flask setting in Configuration. Estimates assume steady
conditions, aligned ticks and no rounding between gains. They exclude hits,
kills and any stored surplus. On the level 73 Knight, 8 base Glory every two seconds
scales to 27.2 per tick. Daresso's Passion brings Defiance Banner to 50 Glory
(two ticks). War and Dread each need 100 (four ticks).

Under **Tree → Optimise → Restrictions**, Fresh ticks and Replace protect
Defiance / War / Dread independently. Current preserves each tick count or
better. Fresh defaults on with three refilling banners, replacement also
defaults on with an active refund. A dash means unavailable. For scripts,
enable `keepBannerTicks` (2/4/4) or `keepReplacementTicks` (1/2/2).
Use `keepCurrentTicks` and `keepCurrentReplacementTicks` respectively for
Current, or `fastFresh` (2/3/3) and `fastReplacement` (1/1/1) for tighter
fixed limits. Current takes precedence. If a search has no results, compare
the starting ticks and selected limits before changing locks or search depth.

Run `tests/assistant_banners.lua` from the `src` working directory with the
headless runtime. Set `POB_TEST_KNIGHT=1` for the optional fixture checks
against the original local level 73 Knight and its saved API response. Those
checks read both files without saving over them.

## Commands

**Tree → Optimise → Glory and other requirements** shows
the current main skill values. Enter decimal minimums, select **Use limits**
and run **Find swaps** or **Whole build**. Blank fields disable limits.
If the current build misses a minimum, a qualifying plan may lower the
selected objective. All active minimums must pass together.

Agents pass the same options in `constraints` on `optimize_tree` or
`optimize_build`.

| Minimum | Agent option | Meaning |
|---|---|---|
| Leech | `minLifeLeech`, `minManaLeech` | PoB life and mana leeched per second, excluding gain on hit |
| Accuracy | `minAccuracy`, `minHitChance` | Main-hand rating and attack hit chance (%) |
| Speed | `minAttackSpeed` | Attacks per second, excluding casts |
| Critical chance | `minCritChance` | Effective critical chance (%) |
| Mana | `minManaBalance` | Estimated regeneration + leech + on-hit recovery − main skill cost per second. Zero requires break-even |
| Charge sources | `minPowerOnInfusion`, `minEnduranceOnStun`, `minPowerOnShadeDeath` | Power per elemental infusion consumed, Endurance per rare/unique heavy stun, chance (%) of Power on Shade death |
| Bonus charges | `minExtraPower`, `minExtraFrenzy`, `minExtraEndurance` | Chance (%) of an extra charge when one is gained |

Mana balance assumes sustained contact and excludes other skill spending.
Charge checks count the listed modifiers. They do not simulate trigger
frequency, conversions, party redirection or charge uptime. An extra-charge
chance does not establish a generation source.

**Tree → Optimise → Add stat → Rage per melee hit** sets a floor
without specifying which nodes to take. Enter 3 to require at least 3 Rage
per qualifying melee attack hit. Zero disables the floor. Agents use
`constraints.minRage` with `optimize_tree` or `optimize_build`.

The metric sums unconditional "Gain N Rage on Melee Hit" and "Gain N Rage
on Attack Hit" modifiers in PoB's player modifier database. It excludes
weapon-specific, conditional, chance-based and incoming-hit modifiers.
It measures gain per eligible hit, not attack frequency, sustained Rage
or whether your selected skill hits in melee. Check that your skill qualifies.

The optimiser searches utility routes of up to 12 new points beyond
required paths even if those nodes have no Power Report gain. Whole build
also tries up to four additional partial routes with spare gear. When the
baseline misses the floor, results can trade away the objective to meet it.
The preview shows the original, proposed and minimum values.

**Meet item and gem requirements** defaults on (bridge setting
`constraints.fixAttributes`). The optimiser can switch unlocked shared
attribute travel nodes at no additional point cost. It checks the resulting
Strength, Dexterity and Intelligence against the final setup's requirements.
Keeping current attributes or setting higher stat floors can limit these swaps.

**Surplus: Auto** is the default for both optimiser previews. After requirement
repair the search compares the existing choices with shifts toward Strength,
Dexterity and Intelligence on each measured plan. The configured score
decides. On a tie, Auto favours Intelligence when damage goes to mana before
life, Strength for Life and Dexterity for accuracy. An explicit Life objective
takes precedence over the mana preference. A pure attribute swap can appear
when it raises the preferred attribute with unchanged score. Check the
resource and recovery deltas, especially when using Mind over Matter.

Set `constraints.attributeMode` to `Auto`, `Str`, `Dex`, `Int` or `Repair`.
The last option is **Requirements only**. Turning off `fixAttributes` disables
both repair and surplus shifts. The optimiser estimates spare points in
five-stat steps and checks intermediate allocations when a limit is crossed.
It recalculates proposals with the candidate's equipment, skills and passives.
For a wider search of individual splits on a fixed tree use **Attributes**.
The standalone dialog's minimums are independent of the optimiser's stat list.

The search also tests refunding unlocked keystones that hurt the objective,
including any removable travel chain up to a junction or protected node.
Review the listed refunds and attribute changes before applying.

Choose **Optimise → Pick nodes on tree**. The window hides until you choose
**Done** at the top of the tree, then resumes with your settings intact.
You can also use **Lock nodes** beside **Optimise**. Click a passive
to toggle its padlock, then click **Done**. Gold protects an allocated passive.
Blue requires an unallocated passive in the search. Save the build to retain
those locks. **Keep allocated notables** starts checked in the optimiser.
Review the list of removals at the top of each preview before applying.

**Tree → Optimise → Review all locks** lets you search by name,
effect text or ID. Try `gain rage melee hit` and hover over each result to
check its conditions. Click every passive you need, then choose **Done**.
**Keep** protects an existing allocation. **Require** adds a missing passive
to every Find swaps or Whole build result, even if the objective decreases.
Individual travel estimates may overlap. The optimiser counts shared nodes
once, funds the path with connected refunds and still enforces your minimums.
It uses the current point total and shared tree. Special paths and more than
88 required new points are unsupported. A failed search means no tested
route fit, not that every possible route has been ruled out.

Lock a slot to keep its current equipment or jewel in place. Lock a skill
group to exclude it from support replacement. Slot and group locks follow
their positions. Review them after reordering groups or switching item sets.
Slot and group locks reset when the build reloads. Passive locks save with each tree.
Check Pathing protects allocated locks but does not add missing nodes.
Locks do not prevent manual editing.

Agents can add per-scan locks to `optimize_tree` and `optimize_build`
through `constraints.locks`. These combine with the in-app locks. Use
`inspect` to confirm node IDs, exact slot names and one-based group numbers.
For example, on the tested tree the following requires two Rage on Hit
passives and protects the first ring slot and first skill group.

```json
{"locks":{"nodes":[55746,61935],"slots":["Ring 1"],"groups":[1]}}
```

**Tree → Optimise → Whole build → Run optimisation** previews combined
changes for the selected stat. Choose a specific stat and let the Power
Report finish first. The shortlist includes up to four passive plans,
four jewel plans (including their path costs), four spare equipment swaps
and five main-skill support options. The optimiser takes the 12 strongest
combinations and tests a second gear slot against up to 12 spare gear
options. It never uses the same item twice or pairs two weapon swaps.
It then takes the best 12 plans so far and tries up to three support
options from each of the first two other eligible groups included in
Full DPS. Each plan can change up to two gems per group in two groups.
PoB recalculates each combination and checks the minimums on the final
stats. The best 30 improvements across all stages are shown.
The shortlist can miss synergies. Verify item requirements and skill costs.
Scanning leaves the build unchanged. Use **Apply** on a whole-build result
to make all changes together. For simulated jewels, **Apply plan** creates and equips a Planned Stone in PoB. Undo removes it and restores the previous setup.
PoB recalculates the result and rolls back if the tracked stats or minimums
fail verification. Choose **Undo plan** immediately or press **Ctrl+Z** in
Tree before editing again. This restores the previous tree, gear, jewels
and skills together. The combined undo is session-only.

Agents can use `optimize_build` with the same revision, stat, depth and
constraints as `optimize_tree`. Poll `simulation_status` for the current
phase and its progress. The final report includes shortlist counts in
`pool`, skipped searches in `notes` and ranked plans in `results`.

**Skills → Compare supports** scans the selected active gem group. Include
the skill in Full DPS or make it the main skill when using the fallback.
It tests enabled support replacements, then pairs from the four best
singles per slot. With no enabled supports it assumes one spare socket.
The top 30 improvements use PoB's default gem levels and zero quality.
Check resource costs, requirements and trigger conditions before applying.
Use Ctrl+Z in Skills to undo. Calculation failures are skipped and counted.

Agents can send `compare_supports` with a fresh expected revision, optional
`targetId` (one-based group index, zero for main), `kind` (default FullDPS)
and `limit` (shortlist per slot, 0 to 6). Poll `simulation_status` for
ranked results. Each change identifies a gem slot and replacement gem ID.
The scan is read-only. Pair testing can miss combinations that only become
compatible after another gem changes.

**Items → Compare gear** appears beside Create custom when the item editor
is closed. Pick a stat and compare one copied item or scan spare gear in
the build item list. Each result replaces one compatible visible active slot.
Both rings are evaluated separately. The list includes downgrades and sorts
by change in the chosen stat, then by EHP. Each explicit modifier's effect
is measured by removing that line alone. Interactions and rounding mean
these values need not sum to the upgrade. View item opens PoB's item editor.
Check level, attributes and skill requirements before equipping. Jewels,
flasks and charms are excluded.

Agents can request `compare_gear` with a fresh expected revision and
`kind` such as FullDPS, Life or TotalEHP. Omit EditsFile to scan spare gear
or supply an array of up to 40 objects with copied text in `raw`, subject
to the mailbox size limit. Poll `simulation_status` for results.

**Optimise → History** reopens the last ten successful tree and whole-build
searches for this passive tree in the current session. It remembers the last
option viewed in each search. Results become read-only after recalculation.
Closing the build or restarting the client clears this history.

**Optimise → Search → Jewel pool** with Tree and jewels scope compares passive swaps and jewel
placements together. The bridge takes the same choice in constraints.jewelMode.
Realistic is the default for new searches. Owned uses basic non-unique jewels, Time-Lost jewels and spare
From Nothing variants from the build item list. An active From Nothing
stays in place to protect disconnected allocations. An
equipped jewel leaves its original socket and any displaced jewel goes
back there. Off searches passives alone. The other modes also simulate
Ruby, Emerald, Sapphire and Small Time-Lost candidates from
PoB's spawnable affixes. Copy a particular trade listing into Compare
copied jewel to check a specific non-unique Time-Lost roll and radius.

**Radius search** (constraints.radiusSearch) defaults to Balanced. Fast
checks up to two sockets per special jewel, Balanced up to five, and
Exhaustive checks every eligible socket within depth. Unallocated sockets
pay the route cost, including the socket itself. Time-Lost ranking considers
allocated passives, notables, nearby measured gains and travel. From Nothing
uses its rolled keystone for access, so cheap sockets rank first. Each
covered passive can be taken independently. Remote nodes cannot extend paths.
The results include skipped placements. The Radius search dropdown controls socket scoring only.
The optimiser samples nearby passive changes and sends up to 48 ranked radius
plans into the existing bounded refund and tree search.

| Mode | Affixes | Position within roll range |
| --- | --- | --- |
| Budget | 1 | 50% |
| Realistic (default) | 2 | 50% |
| High-end | 3 | 85% |
| Theoretical | 4 | 100% |

These are modelling assumptions. They do not estimate market availability
or prices. The search scores individual affixes at one reference socket,
then tries up to three objective combinations plus recovery options for both
ordinary and Time-Lost jewels. For Time-Lost jewels it also pairs regeneration
with notable or small passive effect where the tier and affix groups allow it. Generated jewels have distinct groups and at
most two prefixes and two suffixes. A compatible single-colour Time-Lost
base is preferred to Diamond. Counts apply only to generated items. Owned
items keep all their modifiers. To protect Zealot’s Oath overflow, enable
Full Life and set an ES regen / s floor. It keeps the top three basic placements per
socket plus a fourth if that improves regeneration. Each plan moves, swaps or inserts one jewel, can include passive
changes, and pays for the socket and route within the same point budget.
Both tree and whole-build previews can apply owned jewels. Ctrl+Z in Tree
undoes the jewel and passive changes together. For simulated jewels, **Apply plan** creates and equips a Planned Stone in PoB. Undo removes it and restores the previous setup.

**Tree → Optimise → Compare copied jewel** previews one spare basic or Time-Lost
non-unique jewel from the clipboard. Choose a specific stat and increase
Node Power depth to reach more sockets (All is capped at 30 points here).
Existing sockets are listed first by net change, then new sockets by net
gain per point. Find socket centres the tree. No items or points are committed.

Each result includes a shortest shared route through the cluster, charged
through the socket itself. The empty-socket comparison includes losing any
previous jewel. Each explicit modifier is valued by removing it in isolation.
The same-cost reference uses up to 12 positive passive paths per cost.
Missing references mean no comparison was available. The scan uses the
current level and ignores the separate swap constraints. It assumes a spare
copy and does not model moving an equipped jewel or unique jewel effects.

Agents can send `compare_jewels` with a fresh revision, `kind` such as
FullDPS, `limit` from 0 to 30 and an EditsFile array of 1–20 objects with
copied item text in `raw`. Poll `simulation_status`. The agent shortlist
uses individual node power and the UI uses report path power.

Open **Optimise** at the bottom of Tree. The Search tab has an independent
depth setting for ordinary new passive paths of 1 to 12 points, default 5.
Required paths and the separate copied-jewel comparison have their own limits.
Ctrl + left-click a shared passive to toggle its lock. Ctrl + click on empty
space still zooms. Ctrl + Shift retains the weapon-set shortcuts.

**Target level** accepts an integer from 1 to 100. Leave it blank to keep
the current level and allocated point count. The preview estimates available
points from level, act milestones, extra points and the largest weapon
set allocation. It recalculates stats at the requested level. Limits still
refer to the current build, so lower levels may need a lower EHP minimum.
The search can leave points unspent if it finds no beneficial path within
the depth limit. The current ascendancy and campaign reward selections stay
in effect. Check item and gem requirements for levelling builds.

Apply sets Manual level and applies the plan in one step. Ctrl+Z in Tree
restores the previous level, Auto setting and allocation. Scripts can pass
`constraints.targetLevel` to either optimizer. Run `tests/assistant_level.lua`
from `src` to check budget calculations, preview isolation and Undo.

Select an objective or use **Load preset**. For a build with several banners,
the starting list keeps EHP, banner aura magnitude and free Spirit at 100%
and Presence radius at 95%. Set Presence to 100% for no loss or switch to
Absolute to enter metres. **Add stat** adds the selected stat at its current
value. The minus button removes one row. Loading a preset replaces the list
and keeps separate protections. When protections overlap, the stricter floor
wins. The last submitted list stays with that tree for the session.

Both previews enforce the floors and compare secondary losses. For example,
losing 2% of Presence offsets two percentage points of EHP gain in the
ranking for a Minimum row. Growth above the original secondary value earns
no extra credit in that mode. The editor uses % for percent of baseline and
Flat for absolute units. Hover over a value for the resolved amount.

Each target accepts a `mode`. **Minimum** is the legacy default. **Maximum**
sets a ceiling. **Maintain** requires at least the baseline. **Maximise**
and **Minimise** score relative changes in either direction. **Prefer**
rewards reducing the squared shortfall to a goal and stops at the target.
The main objective has weight 100. Weighted rows accept `weight` from
1 to 1000 and default to 100. Relative gains use a denominator of at least
one native unit. Score is a ranking measure. Check each underlying delta.
Separate protections still apply, including the bridge's default 100% EHP
floor. Set `ehpPercent` explicitly when allowing an EHP loss.

```json
{"ehpPercent":95,"targets":[
  {"key":"PhysicalMaximumHitTaken","mode":"Maximise","weight":80},
  {"key":"LifeRegenRecovery","mode":"Prefer","percent":true,"value":110,"weight":40},
  {"key":"SpiritUnreserved","mode":"Maintain"}
]}
```
For an API request, use a constraints entry like
`"targets":[{"key":"PresenceRadiusMetres","percent":true,"value":95},{"key":"Armour","value":30000}]`.
The original flat limits still work. Choose **Tree and jewels** to search
the tree and jewel pool or **Whole build** to include gear and supports.
**Tree search** defaults to **Balanced**. **Exhaustive** adds a second pass
after the usual swaps for both preview buttons. It reconnects locked nodes,
existing sockets and other fixed allocations from the class start, varies
which useful endpoints it keeps and tries different ways of spending the
remaining points. Clear **Keep allocated notables** to let it replace
unlocked notables. Individual locks and minimums still apply. Use Physical
Max Hit as the objective and lower the EHP minimum below 100% if a small
EHP loss is acceptable. A strict 100% EHP floor rejects those trade-offs.

The rebuild pass scores endpoints within 12 steps of the original tree.
It can replace much longer paths. It samples up to 36 distinct starting
layouts and checks up to 4,096 extra allocations. This can take several
minutes. The tree toolbar Stop button cancels the search. Exhaustive is a
bounded search and can miss better trees. The separate **Radius search**
setting controls Time-Lost and From Nothing placement. New jewel placements
are tested in the ordinary pass. Rebuilt paths retain the existing sockets.
For the assistant bridge, set `"treeSearch":"Exhaustive"` in constraints.

The ordinary search uses up to 24 promising targets, alternate paths for the top ten,
and pairs from the top eleven. It counts shared nodes once and tries up to
three refund orders per proposal with at most 12 points moved. It tries to
reinvest savings from four shortcuts into one or two paths. At equal point
budget with no mandatory new route, the search also tries up to 72 swaps of
whole unlocked branches for paths, path pairs or a jewel and path. This lets
it price a strong endpoint together with the cost of reaching it. Up to five
qualifying swaps per round seed the next round, capped at three rounds
and 400 simulations. It can miss
better allocations. Compare the results with Previous and Next. Apply changes
the current tree as one undo step. Ctrl+Z on the Tree tab reverses it.

An agent can request `optimize_tree` using the current expected revision,
`kind` set to a Power Report key such as FullDPS and `limit` set to a search
depth from 1 to 12. This builds its own shortlist from individual power per
point without requiring an open Power Report. Optional `constraints` keys
are ehpPercent, minDps, minPhysical, minElemental, minChaos and the boolean
flags attributes, resists and spirit. The command reports via
`simulation_status`. The interactive search uses the report's path scores.

**Tree → Check Pathing** beside Search previews shorter connections without
spending points. It scans chains of up to 12 shared normal passives with two
allocated neighbours, including redundant loops. It tries one shortest normal
replacement per segment and calculates up to 250 plans at the current level.
The popup pages through independent options. Check attribute requirements
before refunding anything. DPS uses Full DPS or PoB's combined damage fallback.

Agents can use node inspection's links, then send `simulate_tree` with a fresh
expected revision and an EditsFile containing an array like
`[{"add":[123,456],"remove":[789]}]` (illustrative IDs), or `check_pathing`
for automatic discovery. Poll `simulation_status` until complete. Each plan
starts from the same build, with up to 100 IDs per side, 250 plans per batch
and the existing 64 KiB request limit. Results include input index, points
saved (negative means added cost), stats and deltas. Errors are indexed separately.
Only one scan runs at a time. A new scan replaces the previous report.
Shared tree connectivity is required. Special connections such as leap jewels
can cause valid plans to be skipped. These previews do not enforce gear or
skill requirements. Only the in-app Apply button commits a preview.

Read commands: `state`, `export_xml`, and `inspect -Kind classes|gems|nodes|skills|items|config`.
Inspection accepts `-Query` and nodes also accept `-AllocatedOnly`.

`routes -TargetId 28992` finds distinct connected routes, their point costs and
passive text. For an in-app comparison, enable **Show Node Power**, select the
stat you care about, open **Show Power Report**, select an unallocated normal
passive or a reachable cluster passive, then click **Compare Paths** above the
report. It evaluates up to eight
distinct routes with PoB's calculator, ranks them by the selected stat's gain
per point, and leaves the build untouched.

Click **Scan Relevant Tree** to evaluate up to 20 promising targets from the
current Power Report, with up to three routes per target. This includes
reachable cluster-jewel passives already present in the build. It compares
their paths and passive effects; it does not swap cluster-jewel items. Set the node
power depth to **All** to include distant candidates; the default depth limit
can leave them out. It calculates Full DPS, hit/DoT DPS, life, energy shield,
EHP and physical/elemental/chaos maximum hits for every route, then writes the
baseline and candidate data to `.assistant-bridge/tree-analysis.json` for
follow-up analysis. This first whole-tree pass ranks routes individually; it
does not yet search combinations of targets or respec currently allocated
nodes. To view cluster passives in the report, set its filter to **Show
Unallocated & Clusters**. `Compare-AssistantRoutes.ps1 -TargetId 28992` remains an
optional command-line comparison that temporarily allocates each route and
undoes it before trying the next. It checks the final XML against the baseline.
`allocate_route` applies a selected `nodes` array from route inspection as one
undoable edit. Currently this supports normal passives, not weapon-set branches.
Comparison briefly changes the live app. Avoid manual edits during a comparison.
It reports tradeoffs among cost, damage, EHP and maximum hit instead of ranking
by one number.
Optional `-MinPhysicalHit`, `-MinElementalHit` (minimum of fire/cold/lightning),
`-MinChaosHit`, `-MinTotalEhp`, and `-MinDps` filter candidates. Choose
`-Objective Dps|TotalEhp|PhysicalHit|ElementalHit|ChaosHit` to get up to three
qualified recommendations sorted by that goal, with DPS, EHP, and point cost as
tie-breakers. The `frontier` field keeps routes for which no other measured
route is at least as good in every reported damage/survival metric and point
cost. This is only among routes actually tested; it is not a global optimum or
a claim about gameplay uptime.

`Compare-AssistantJewels.ps1 -CandidatesFile .\jewels.json` compares up to 20
candidate jewels across allocated jewel sockets (up to 120 socket/candidate
recalculations). Each JSON entry has a descriptive `name` and the item's copied
PoB `raw` text. Pass `-Socket "Jewel 31683"` one or more times to limit which
sockets are tried. Results include absolute stats, deltas from the original
build, and a `frontier` of candidates that are not dominated across DPS and
survival metrics. Optional `-MinPhysicalHit`, `-MinElementalHit`, and `-MinDps`
filter the frontier. Each preview is undone through the bridge, and the script
checks that the final build XML exactly matches its starting state. As with
route comparison, avoid manual edits during a comparison; after an interrupted
run, read fresh state and export the build before continuing.

Double-click `Open-AssistantPoB.cmd` to start the visible client. The launcher
sets PowerShell's execution policy for that one process only, so it does not
change your Windows policy. If a healthy hidden client is already running,
the launcher reports that rather than opening another window.

Mutations require `-ExpectedRevision` from a fresh state response. A stale revision
is rejected. `set_level -Level 90` changes level; `undo` restores the last bridge
edit if the build has not subsequently changed. `new_build -Name ...` requires
the build-list screen, so it cannot replace an open build.

`edit -EditsFile path.json` accepts an array of at most 30 typed operations:

- `set_class`, `set_ascendancy`: `id` from class inspection. Switching is restricted
  to a tree without conflicting allocated nodes.
- `allocate_node`, `deallocate_node`: `id` from node inspection. Allocation uses
  PoB's path logic and can allocate intermediate nodes.
- `set_attribute`: allocated attribute node `id`, plus `attribute` from PoB.
- `set_skill_group`: `label`, optional replacement `index`, `gems` array of
  `{id, level, quality}`. IDs come from gem inspection. Selects it as main skill
  unless `main` is false. Item-granted groups cannot be replaced.
- `equip_item`: `slot` from item inspection and `raw` item text.
- `set_config`: `name` and typed `value`; supported types are checks, counts,
  integers and enumerated lists.

Each batch snapshots the build, applies changes in the application, waits for
recalculation, and returns calculated state. Synchronous operation failures
restore the snapshot. A timeout means the outcome is unknown: inspect state
before retrying. A backup XML is also stored in the connection's session folder.

`save_draft -Name MyDraft` writes `Assistant-MyDraft.xml` into this client's build
folder. Names are restricted to letters, digits, hyphens and underscores. Existing
files are never overwritten. This saves a copy and does not change the open
build's file association or automatically save it over your original.

## Verification and limits

Run `./Test-AssistantBridge.ps1` only on the fresh empty Ranger build. It refuses
populated builds. The integration test uses the actual running GUI application
without desktop automation. All six test groups passed on 2026-12-12:

1. Level change recalculates stats and undo restores them.
2. Sorceress/Stormweaver, Spark and configuration edits, followed by undo.
3. Passive allocation and equipment changes, followed by undo.
4. Stale-revision edits rejected.
5. Invalid batch rollback; final XML exactly equals the original baseline.
6. Saved draft equals live XML; duplicate draft save rejected.

The test intentionally leaves one clearly named empty integration draft. Its path
and results are recorded in `.assistant-bridge/integration-result.json`.

Route comparison was checked on a fresh Ranger build. Two distinct five-point
routes to Honed Instincts (28992) produced different PoB results: the attribute
route gave 160 life and 117.56 TotalEHP; the attack-speed route gave 128 life,
94.05 TotalEHP, and higher TotalDPS (0.6934 versus 0.6563). The XML matched
the starting build after both previews. These are empty level-one test figures,
not recommendations for a real build.

This is an initial integration, not an exhaustive optimizer or an embedded AI.
Allocated tree sockets accept jewel item text through `equip_item` with a slot
such as `Jewel 31683`; `inspect -Kind items` reports the socket ID and
allocation status. A single jewel equip/undo was checked in the live app with
exact XML restoration; batch comparison across candidate jewels and sockets is
now available through the script above. Manual jewel crafting remains separate. Weapon-set planning, support validity, gear legality,
budgets and actual gameplay still require explicit analysis.
Attribute edits and passive deallocation are implemented but not covered by the
current integration suite. Undo is one bridge operation/batch, not a full history.
Avoid simultaneous manual editing while a batch is processing.

Connection details, backups and diagnostics stay in `.assistant-bridge` (ignored
by Git). `startup.log`, `error.log` and `heartbeat.json` permit debugging without
desktop control. The live response is the authority for connection status.

## Development provenance

Source came from the user-provided PathOfBuilding-PoE2-dev ZIP. The `upstream`
remote identifies the official GitHub repository, but the ZIP has no upstream
Git history. Local commits track integration work; this is not yet a GitHub fork
or a branch that can simply be rebased onto upstream history.

Custom changes span the launcher, bridge, optimiser, build UI, calculations,
import and data modules. Preserve these changes when merging upstream work.
Use the source workspace for development and tests. The portable ZIP omits
local builds, settings, API responses, active sessions and developer fixtures.
Use source, scripts, diagnostic files and the local connection for analysis.
