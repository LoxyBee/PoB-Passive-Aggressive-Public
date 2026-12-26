local results = {}

local gold, green, red, grey = "^xE0C080", "^x72D79D", "^xFF8D8D", "^xA8A8A8"
local attributeNames = {Str="Strength", Dex="Dexterity", Int="Intelligence"}
local fields = {
	{"Damage", "Damage (Full DPS)"}, {"TotalEHP", "Effective hit pool"},
	{"PhysicalMaximumHitTaken", "Physical max hit"}, {"ElementalMinHit", "Lowest elemental max hit"},
	{"FireMaximumHitTaken", "Fire max hit"}, {"ColdMaximumHitTaken", "Cold max hit"},
	{"LightningMaximumHitTaken", "Lightning max hit"}, {"ChaosMaximumHitTaken", "Chaos max hit"},
	{"Life", "Life"}, {"EnergyShield", "Energy shield"}, {"Mana", "Mana"},
	{"Armour", "Armour"}, {"Evasion", "Evasion"},
	{"FireResist", "Fire resistance", "%"}, {"ColdResist", "Cold resistance", "%"},
	{"LightningResist", "Lightning resistance", "%"}, {"ChaosResist", "Chaos resistance", "%"},
	{"EffectiveBlockChance", "Block chance", "%"},
	{"Str", "Strength"}, {"Dex", "Dexterity"}, {"Int", "Intelligence"},
	{"AttributeMargin", "Attribute requirement margin"},
	{"EffectiveMovementSpeedMod", "Movement speed", "x"},
	{"SpiritUnreserved", "Free spirit"}, {"Spirit", "Spirit"},
	{"LifeRegenRecovery", "Life regen / s"}, {"EnergyShieldRegenRecovery", "Energy shield regen / s"},
	{"ManaBalance", "Mana balance / s"}, {"LifeLeechRateTotal", "Life leech / s"},
	{"ManaLeechRateTotal", "Mana leech / s"}, {"ManaCost", "Mana cost"},
	{"ManaPerSecondCost", "Mana cost / s"}, {"LifeCost", "Life cost"},
	{"MainHandAccuracy", "Main hand accuracy"}, {"AccuracyHitChance", "Chance to hit", "%"},
	{"AttacksPerSecond", "Attacks / s"}, {"CritChance", "Effective crit chance", "%"},
	{"RagePerMeleeHit", "Rage per melee hit"}, {"EnemyCurseLimit", "Curse limit"}, {"EnemyMarkLimit", "Mark limit"},
	{"PresenceRadiusMetres", "Presence radius", " m"}, {"AreaOfEffectRadiusMetres", "Skill radius", " m"},
	{"BannerAllyMagnitude", "Banner aura magnitude for allies", "%"},
	{"BannerGloryTotal", "Glory per 2s"}, {"PowerOnInfusion", "Power per elemental infusion"},
	{"EnduranceOnHeavyStun", "Endurance per rare or unique heavy stun"},
	{"PowerOnShadeDeath", "Power on Shade death", "%"},
	{"ExtraPowerChargeChance", "Extra Power on gain", "%"}, {"ExtraFrenzyChargeChance", "Extra Frenzy on gain", "%"},
	{"ExtraEnduranceChargeChance", "Extra Endurance on gain", "%"},
	{"CombinedDPS", "Combined DPS"}, {"TotalDPS", "Total DPS"}, {"TotalDot", "Total damage over time"},
}
local lowerIsBetter = {LifeCost=true, ManaCost=true, ManaPerSecondCost=true, ReqStr=true, ReqDex=true, ReqInt=true}
local aliases = {FullDPS="Damage"}
local byKey = {}
for _, banner in ipairs({"Defiance", "War", "Dread"}) do
	fields[#fields+1] = {banner.."BannerPlayerAllyMagnitude", banner.." Banner aura magnitude", "%"}
	fields[#fields+1] = {banner.."BannerPlayerUsesPerTick", banner.." Banner fresh ticks"}
	fields[#fields+1] = {banner.."BannerPlayerReplacementUsesPerTick", banner.." Banner replacement ticks"}
end
for _, field in ipairs(fields) do byKey[field[1]] = field end

local function nameFor(key)
	local required = attributeNames[key:match("^Req(%u%l+)$")]
	if required then return required.." required" end
	if byKey[key] then return byKey[key][2] end
	return key:gsub("^AffinityItems_", "Matching items: "):gsub("^Affinity", "")
		:gsub("_", " "):gsub("(%u)(%u%l)", "%1 %2"):gsub("(%l)(%u)", "%1 %2")
end

local function number(value, signed)
	if value == nil then return "-" end
	if value == math.huge then return signed and "+Inf" or "Inf" end
	if value == -math.huge then return "-Inf" end
	return string.format(signed and "%+.5g" or "%.6g", value == 0 and 0 or value)
end

local function present(value, unit)
	return value == nil and "-" or number(value)..unit
end

local function different(before, after)
	if before == after then return false end
	if before == nil or after == nil or math.abs(before) == math.huge or math.abs(after) == math.huge then return true end
	return math.abs(after - before) > 1e-9 * math.max(1, math.abs(before), math.abs(after))
end

local function meets(value, minimum, maximum)
	if value == nil then return false end
	local function tolerance(limit) return math.abs(limit) < math.huge and 1e-12 * math.max(1, math.abs(limit)) or 0 end
	return (minimum == nil or value >= minimum - tolerance(minimum))
		and (maximum == nil or value <= maximum + tolerance(maximum))
end

function results.compare(report, row, showAll)
	local list, seen, summary = {}, {}, {gains=0, losses=0, unchanged=0, protections=0, missed=0}
	local baseline, stats = report.baseline, row.stats
	local limits, ceilings, rules = report.limits or {}, report.ceilings or {}, report.rules or {}
	local primaryKey = aliases[report.targetStat] or report.targetStat
	local function add(key, label, before, after, field, isPrimary)
		if seen[key] or (before == nil and after == nil) then return end
		seen[key] = true
		local unit = field and field[3] or ""
		local rule = rules[key]
		local minimum, maximum = limits[key], ceilings[key]
		local direction = lowerIsBetter[key] and -1 or 1
		if minimum ~= nil and maximum == nil then direction = 1 end
		if maximum ~= nil and minimum == nil then direction = -1 end
		local protection = {}
		if minimum ~= nil then protection[#protection+1] = "Min "..present(minimum, unit) end
		if maximum ~= nil then protection[#protection+1] = "Max "..present(maximum, unit) end
		if minimum ~= nil then
			summary.protections = summary.protections + 1
			if not meets(after, minimum) then summary.missed = summary.missed + 1 end
		end
		if maximum ~= nil then
			summary.protections = summary.protections + 1
			if not meets(after, nil, maximum) then summary.missed = summary.missed + 1 end
		end
		local unmet = #protection > 0 and not meets(after, minimum, maximum)
		if unmet then
			protection[#protection+1] = "unmet"
		end
		if attributeNames[key] and stats["Req"..key] and stats["Req"..key] > 0 then
			protection[#protection+1] = "Req "..number(stats["Req"..key])
		end
		if rule and rule.weight then
			local description = rule.mode
			if rule.value then description = description.." "..present(rule.value, unit) end
			protection[#protection+1] = description.." (weight "..rule.weight..")"
			if rule.mode == "Minimise" then direction = -1 end
			if rule.mode == "Maximise" then direction = 1 end
			if rule.mode == "Prefer" then direction = 1 end
		end

		local changed = different(before, after)
		local change = grey.."--"
		if not changed then
			summary.unchanged = summary.unchanged + 1
			if not showAll then return end
		elseif before ~= nil and after ~= nil then
			local delta = after - before
			local helpful = delta * direction
			if rule and rule.mode == "Prefer" and before >= rule.value and after >= rule.value then helpful = 0 end
			if key ~= "Score" and helpful > 0 then summary.gains = summary.gains + 1 end
			if key ~= "Score" and helpful < 0 then summary.losses = summary.losses + 1 end
			local suffix = unit == "%" and " pp" or unit
			change = (helpful > 0 and green or helpful < 0 and red or grey)..number(delta, true)..suffix
		else
			change = grey..(before == nil and "New" or "Unavailable")
		end

		-- Keep the reciprocal rate for validation, show the in-game tick count.
		if key:match("UsesPerTick$") then
			local function ticks(rate) return rate and rate > 1 and 0 or rate and rate > 0 and math.floor(1/rate + 0.5) or nil end
			before, after = ticks(before), ticks(after)
			if minimum and ticks(minimum) then protection[1] = "Max "..ticks(minimum).." ticks" end
			if changed then
				change = before and after and ((after < before and green or red)..number(after-before,true))
					or (after and green.."New" or red.."Unavailable")
			end
		end
		local protectedBy = table.concat(protection, " / ")
		list[#list+1] = {key=key, label=label, protection=protectedBy, cells={
			(isPrimary and gold or "^7")..label, present(before, unit), present(after, unit), change,
			(unmet and red or grey)..protectedBy,
		}}
	end

	local function stat(key)
		local before, after = baseline[key], stats[key]
		if (before or after) and key:match("^Affinity") then before, after = before or 0, after or 0 end
		add(key, nameFor(key), before, after, byKey[key])
	end
	if not primaryKey and report.objective then
		for _, objective in ipairs(data.powerStatList) do
			if objective.label == report.objective then
				primaryKey = aliases[objective.stat] or objective.stat
				break
			end
		end
	end
	if baseline.Objective and stats.Objective then
		if primaryKey then
			-- Preserve a target on the original stat if its value uses a different scale.
			local sameValue = baseline[primaryKey] == baseline.Objective and stats[primaryKey] == stats.Objective
			if sameValue and (limits[primaryKey] or ceilings[primaryKey] or rules[primaryKey]) then
				add(primaryKey, report.objective or nameFor(primaryKey), baseline.Objective, stats.Objective, byKey[primaryKey], true)
				seen.Objective = true
			elseif sameValue then
				seen[primaryKey] = true
			end
		end
		add("Objective", report.objective or "Primary objective", baseline.Objective, stats.Objective, byKey[primaryKey], true)
	end
	if row.score and report.weighted then add("Score", "Weighted score (points)", 0, row.score * 100) end
	for _, key in ipairs(report.targetKeys or {}) do stat(key) end
	for _, field in ipairs(fields) do stat(field[1]) end
	local other = {}
	for key in pairs(baseline) do other[key] = true end
	for key in pairs(stats) do other[key] = true end
	-- FullDPS is already represented by Damage, including its fallback calculation.
	seen.FullDPS = true
	for key in pairsSortByKey(other) do stat(key) end
	return list, summary
end

local function section(lines, title)
	if #lines > 0 then lines[#lines+1] = "" end
	lines[#lines+1] = gold..title
end

function results.details(build, report, row, describeRequirements)
	local lines = {}
	if #(row.add or {}) + #(row.remove or {}) > 0 then
		section(lines, "Passive changes")
		for _, kind in ipairs({"remove", "add"}) do
			for _, id in ipairs(row[kind] or {}) do
				local node = build.spec.nodes[id]
				local action = kind == "add" and green.."+ Take" or red.."- Refund"
				lines[#lines+1] = string.format("%s^7  %s (#%d)", action, node and node.dn or "Passive", id)
				for _, mod in ipairs(node and node.sd or {}) do lines[#lines+1] = "     "..mod end
			end
		end
	end
	if row.attributes and #row.attributes > 0 then
		section(lines, "Travel attributes")
		if row.surplus then
			lines[#lines+1] = "Surplus to "..attributeNames[row.surplus].."  |  "..row.attributeReason
		end
		for _, edit in ipairs(row.attributes) do
			lines[#lines+1] = "Node #"..edit.id.."   "..edit.from.." -> "..edit.to
		end
	end
	if row.jewel or report.jewels then
		section(lines, "Jewel placement")
		local jewel = row.jewel
		if jewel then
			lines[#lines+1] = (jewel.previous or "Empty").." -> "..jewel.name.."  |  "..jewel.slot
			lines[#lines+1] = jewel.mode..(jewel.from and "  |  From "..jewel.from or "")
			if jewel.family then lines[#lines+1] = jewel.family.."  |  "..jewel.travel.." points to socket" end
			if jewel.raw then lines[#lines+1] = jewel.raw:gsub("\nUnique ID:[^\n]*", "") end
		else
			lines[#lines+1] = (row.previous or "Empty").." -> "..row.candidate.."  |  "..row.slot
			lines[#lines+1] = string.format("Empty socket vs current %+.3f  |  Jewel alone %+.3f", row.pathGain, row.jewelGain)
			if row.perPoint then
				lines[#lines+1] = string.format("Net gain per point %+.3f", row.perPoint)
				local alternative = report.alternatives[tostring(row.cost)]
				lines[#lines+1] = alternative and string.format("Best sampled path %s %+.3f  |  Difference %+.3f",
					alternative.name, alternative.gain, row.advantage) or "No matching passive route sampled at this cost."
			end
		end
	end
	if row.equipment or row.extraEquipment or report.gear then
		section(lines, "Equipment")
		if report.gear then
			lines[#lines+1] = row.slot.."   "..(row.previous or "Empty").." -> "..row.candidate
			lines[#lines+1] = row.raw
		end
		for _, key in ipairs({"equipment", "extraEquipment"}) do
			local item = row[key]
			if item then lines[#lines+1] = item.slot.."   "..(item.previous or "Empty").." -> "..item.name.." (#"..item.id..")" end
		end
	end
	if row.changes or row.otherSkill then
		section(lines, "Skill changes")
		for _, change in ipairs(row.changes or {}) do
			lines[#lines+1] = "Gem "..change.slot.."   "..(change.previous or "Empty").." -> "..change.name
		end
		if row.otherSkill then
			local group = build.skillsTab.socketGroupList[row.otherSkill.group]
			local name = group and (group.label or group.gemList[1] and group.gemList[1].nameSpec)
			lines[#lines+1] = "Skill group "..row.otherSkill.group..(name and " ("..name..")" or "")
			for _, change in ipairs(row.otherSkill.changes) do
				lines[#lines+1] = "Gem "..change.slot.."   "..(change.previous or "Empty").." -> "..change.name
			end
		end
	end
	if row.mods and #row.mods > 0 then
		section(lines, "Effect of each explicit modifier")
		for _, mod in ipairs(row.mods) do lines[#lines+1] = string.format("%+.3f   %s", mod.gain, mod.line) end
	end
	local protection = {}
	describeRequirements(report, row, protection)
	if report.required then
		protection[#protection+1] = "Required paths ("..report.requiredCost.." points)   "..table.concat(report.required, ", ")
	end
	local locks = report.lockCounts
	if locks and locks.nodes+locks.slots+locks.groups > 0 then
		protection[#protection+1] = string.format("Locks kept   %d passives  |  %d gear slots  |  %d skill groups", locks.nodes, locks.slots, locks.groups)
	end
	if #protection > 0 then
		section(lines, "Protections")
		for _, line in ipairs(protection) do lines[#lines+1] = line end
	end
	local search = {}
	if report.coverage then
		search[#search+1] = string.format("%d routes measured  |  %d shortlisted  |  %d paired gear tests",
			report.coverage.measured, report.coverage.seeded, report.dependencyAttempts or 0)
	end
	if row.cluster then
		search[#search+1] = "Route   "..row.cluster.name
		for _, id in ipairs(row.cluster.endpoints) do
			local node = build.spec.nodes[id]
			for _, line in ipairs(node and node.sd or {}) do search[#search+1] = line end
		end
	end
	if report.rebuildCount then
		search[#search+1] = string.format("%d rebuilt trees tested%s", report.rebuildCount, row.rebuild and "  |  Rebuilt route" or "")
	end
	if report.pool then
		local pool = report.pool
		search[#search+1] = string.format("Shortlist   %d tree plans  |  %d jewel plans  |  %d gear swaps  |  %d support options",
			pool.passives, pool.jewels, pool.gear, pool.supports)
	end
	if report.radiusSearch and report.radiusSearch.tested+report.radiusSearch.skipped > 0 then
		local radius = report.radiusSearch
		search[#search+1] = string.format("%s  |  %d radius placements checked  |  %d skipped", radius.mode, radius.tested, radius.skipped)
		for _, detail in ipairs(radius.details or {}) do search[#search+1] = detail end
	end
	if report.errors then search[#search+1] = #report.errors.." candidates skipped due to calculation errors." end
	for _, note in ipairs(report.notes or {}) do search[#search+1] = note end
	if #search > 0 then
		section(lines, "Search details")
		for _, line in ipairs(search) do lines[#lines+1] = line end
	end
	return #lines > 0 and table.concat(lines, "\n") or "This option has no passive, item or skill edits to list."
end

function results.summary(report, summary)
	local changes = string.format("%s%d improved^7    %s%d tradeoffs^7", green, summary.gains, red, summary.losses)
	local protections = summary.protections == 0 and "No stat limits set"
		or summary.missed == 0 and (green..summary.protections.." stat limits met^7")
		or (red..summary.missed.." of "..summary.protections.." stat limits unmet^7")
	local counts = report.lockCounts
	if counts then
		local locked = counts.nodes+counts.slots+counts.groups
		if locked > 0 then protections = protections.."    |    "..locked.." build locks" end
	end
	if report.required then protections = protections.."    |    "..#report.required.." required passives" end
	return changes.."    |    "..protections
end

return results
