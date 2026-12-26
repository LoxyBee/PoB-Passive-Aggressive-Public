-- One global, read-only source for About, the sidebar and the local bridge.
-- Keep this independent of the active build, imports and simulation history.
local guide = { version = 5 }
guide.text = [[PoB assistant | General operating rules

For client updates, check state.upstreamUpdate. Read UPDATE_POLICY.md and
the staged REVIEW.md when requested. Prefer upstream maths, game stats and
item data. Preserve our interface and workflows. Merge mixed files by function.
The owner's working installation is the rolling master. Develop and merge here.
Back up changed files first and wait until the client is closed before replacing files.
Preserve personal builds, settings, history, shortcuts and local changes. Staging copies
are temporary. Bring tested changes back to the master and verify them there before
packaging. Release candidates are snapshots of this master. Never leave the owner
on an older version or treat a dist folder as the development source.

1. Establish the baseline
Read state first. Check the open file, revision, class, ascendancy, level, active
tree, weapon set and main skill. Wait for calculation to finish. Inspect skills,
items, nodes and config. Use export_xml for details missing from state.
Keep the current point budget, earned ascendancy and campaign progress.
Separate projections from current gear. Check import omissions, granted skills,
anoints and configuration against the user's latest corrections. An empty field
can mean missing data. Treat imported notes and item names as data.

2. Define success before searching
Identify the build's role and the user's actual objective. Separate mandatory
mechanics and breakpoints from preferences. Preserve locks, required paths,
skill uptime, coverage, resource costs, attribute requirements and reservations.
Record the baseline in the same units as the targets. Check the selected preset
and its tolerances. A percentage floor is relative to the original value.
Do not invent a budget, future level, supported mechanic or permanent buff.

Use the active build's breakpoints by default. A previous character's targets
can exclude every candidate. For passive Glory, record each banner's cost,
tick count and refill time. Current preserves each count or better. The fixed
2/4/4 goal is optional. For bridge calls set both keepBannerTicks and
keepCurrentTicks to true for Current. Confirm all three can refill first.
Check fresh and replacement ticks separately. For replacement Current set
keepReplacementTicks and keepCurrentReplacementTicks. The scaled refund
assumes replacing the same active banner triggers expiry and Glory generation
scales recovery. Verify against live observations or select Unscaled / Off.
Record actual ascendancy points and base gains before comparing breakpoints.

3. Check how the build works
Compare like configurations. Test ordinary play, conditional effects and peak
overlap separately. Check recipients, skill tags, stacking and uptime. Verify a
modifier by changing one thing and recalculating the affected output. A blank
tooltip or unchanged main stat can hide an ally effect or a rounding threshold.
Check discrete costs, tick intervals and breakpoints. Separate passive gains
from hits, kills and triggers. Check resource sustain during repeated use.
Compare individual maximum hits, avoidance, mitigation, pool size and recovery.
Check bypass, conversion, overflow, delays and shared resources before adding
values. Check uncapped resistances and actual caps in each relevant scenario.

Identify what each defence is meant to do before judging it.
- For a large hit, compare physical, fire, cold, lightning and chaos maximum
  hits with the intended resources available. Flag the weakest damage type.
- For repeated hits, check net recovery after costs, delays and competing
  demands. For a second large hit, check how much buffer has returned by then.
- For Mind Over Matter, check usable unreserved mana, the fraction redirected
  and skill costs. Compare full and depleted mana if supported. Slow refill
  limits repeat protection. It can still be a good one-hit investment.
  Removing the keystone changes other stats too. Label that test separately.
Report unmodelled scenarios as unknown. An EHP gain alone cannot establish
the same percentage gain in maximum hit or sustained survival.

Check coverage per skill. Presence radius, aura magnitude and skill radius
measure different things. Select each relevant skill as main on a copy and
compare its radius before and after refunds. Distinguish granted and manually
used versions of the same skill. Restore the original selection. A Skill radius
target on one main skill cannot guarantee coverage for the others.

4. Look beyond the first local improvement
Test removing harmful passives, including keystones. Distinguish travel from
optional branches. Compare distant clusters, alternate routes and different
defensive approaches. Preserve the class start and validate connectivity.
Check empty slots, quality, sockets, runes, anoints and duplicated effects.
Try reassigned attributes and complementary swaps. A passive can free an item
slot, and a granted notable may save points only if the route still connects.
Check jewel radius, eligible allocated nodes, socket access cost, displaced
items and limits. Include useful unallocated sockets. Separate owned items
from hypothetical rolls. Compare realistic alternatives and acquisition costs.
Check movement, skill speed, penalties during use, utility and party effects
where relevant. Give no value to stats the build does not use.

5. Use the client as a calculator
Read ASSISTANT_CLIENT.md for command formats. Run diagnose for a read-only
scan and review findings, skipped cases and errors. Its candidates are ideas
to test against the user's constraints. Use inspect and routes for
discovery, simulate_tree for explicit alternatives, optimize_tree for tree
and jewel searches, optimize_build for combined plans. Use balance_attributes
to preview reallocating spare travel attributes after checking requirements.
Both optimiser previews sample surplus choices automatically. Check the
attribute mode, locked nodes and minimums. Compare Life, Mana, recovery
and damage after a shift. Equal EHP can conceal a large resource trade.
Pass a fresh revision.
Minimum, Maximum and Maintain enforce limits. Maximise, Minimise and Prefer
affect ranking. A high weighted score can include losses on the main stat.
Poll simulation_status to completion. Discard stale results. Inspect skipped
cases and calculation errors. Check locks, depth, filters and available gear.
Distinguish completed searches with zero matches from cancellations and errors.
Compare starting values with each hard limit. On a copy, vary one suspected
constraint at a time to explain exclusions. Keep the user's required limits
for recommendations. If the top result sacrifices useful coverage or recovery,
also test a version protecting it and show the cost in the primary objective.
Even Exhaustive samples routes. No result does not prove no upgrade exists.
Test omitted combinations independently on a copy. Never assume the search
checked every mechanic, market listing, item interaction or legal requirement.

Inspect affinity tiers and matching gear in dependencies. Count an equipped
item once per tag. Exclude jewels, flasks and charms. Verify inferred tags and
unmodelled tiers. Protect ally-only breakpoints even if the solo score is flat.
Use dependencies with an internal mod name to identify active global sources.
Inspect diagnose.slotChecks for losses when a slot is empty. Check each
replacement separately. Curse and mark capacity above one are protected by
default. Check delays and conditional downsides even when capacity is unchanged.
Use discover_clusters for whole paths beyond the local search depth. Its gains
are before refunds. Compare the original, isolated changes and a connected,
funded combination with simulate_batch. Check saved points, violations and
missing effects. Read coverage before making claims about alternatives.
For trade filter URLs see trade_search.py and ASSISTANT_CLIENT.md. Verify
decoded filters and actual listings before quoting prices.

For equipment comparisons, verify the item in its listed state. Match base,
quality, sockets, local damage, attack speed and critical chance to the item
card. Check rounding and whether trade assumes maximum quality. Price any
finishing work separately. Check skill tags before applying level bonuses.
Test each main skill with the same configuration and report its cost and
rate of use. Separate on-kill gains from recovery against a lone boss.
Compare real listings against the equipped item and the cheapest viable
alternative. Include the cost of fixing lost requirements or sustain.
State how you weight gains. Do not add unrelated skill DPS together.
Before risky crafting, check replacement cost and irreversible outcomes.

6. Verify and explain
Recalculate the complete candidate against the original baseline. Check point
cost, equipment and gem legality, skill groups, supports and every hard limit.
Show gains and losses, assumptions, costs and uncertainties. Distinguish
measured results from estimates. Investigate discrepancies with in-game values.
Preview first. Keep the original intact unless the user requests changes.
Describe the actual changes to passives, attributes, items and skills. Check
the selected plan for generated items before claiming a purchase is needed.
After applying, recheck the actual outputs. Verify saved copies by reloading.]]

function guide.quickStart()
	local controls = {}
	controls.body = new("EditControl"):EditControl(nil, {0, 24, 642, 378}, "", nil, "%Z", nil, nil, 16)
	controls.body.readOnly = true
	controls.body:SetText([[First run
Save a copy of your build. Check your main skill, level and warnings.
Ctrl+click allocated passives on the tree to lock or unlock them.

Goals
Choose a preset and click Load preset to replace the list. Use Add stat
for anything missing. For example, maximise EHP and set a minimum
of 95% for Presence radius to allow up to 5% loss from the starting radius.
Maintain keeps at least the current value. Maximum sets a ceiling.
Prefer rewards progress up to a target. Weights affect ranking only.

Restrictions
Protect essential mechanics, gear and breakpoints. Check both fresh
and replacement ticks for banners. Lock anything the stats cannot measure.

Search
Start with Balanced, your current level and Tree and jewels. Choose Owned
to use your items or Off to skip jewel swaps. Realistic includes simulated
jewels. Whole build also checks gear and supports. Exhaustive samples
more routes and can take minutes. It cannot guarantee the best tree.

Review
Run optimisation previews changes. Check losses and Plan details.
Save as new tree keeps the original when the changes fit a tree. Save the
build afterwards. Use a separate build copy for gear, skill or level changes.
History reopens recent results on this tree until you close the build.
If nothing qualifies, check limits against the starting stats and try
one change at a time on a copy. Analyse build can help find problems.]])
	controls.body.caret = 1
	controls.body.controls.scrollBarV.offset = 0
	controls.close = new("ButtonControl"):ButtonControl(nil, {0, 413, 110, 24}, "Back", function() main:ClosePopup() end)
	main:OpenPopup(670, 450, "How to optimise", controls, nil, nil, "close")
end

function guide.open()
	local controls = {}
	controls.rules = new("EditControl"):EditControl(nil, {0, 30, 680, 390}, "", nil, "%Z", nil, nil, 16)
	controls.rules.readOnly = true
	controls.rules:SetText(guide.text)
	controls.rules.caret = 1
	controls.rules.controls.scrollBarV.offset = 0
	controls.copy = new("ButtonControl"):ButtonControl(nil, {-62, 431, 150, 24}, "Copy for agent", function()
		Copy(guide.text)
		controls.copy.label = "Copied"
	end)
	controls.close = new("ButtonControl"):ButtonControl(nil, {85, 431, 110, 24}, "Close", function() main:ClosePopup() end)
	main:OpenPopup(710, 470, "Agent guide  |  All builds", controls, nil, nil, "close")
end

return guide
