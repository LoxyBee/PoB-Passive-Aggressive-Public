-- Resolve against the final candidate equipment set, never the live item tab.
local affinity = { definitions = {} }
for key, tiers in pairs(data.affinities) do
	local name = key:gsub("(%a)([%a']*)", function(first, rest) return first:upper() .. rest end)
	affinity.definitions[name] = { tag = tiers.tag, tiers = tiers }
end
local aliases = {
	["Regenerate 1% of maximum Life per second while an Ally is in your Presence"] = "Regenerate 1% of Life per second while you have an Ally in your Presence",
	["12% increased Impale Magnitude"] = "12% increased Impale Effect",
	["+1 to maximum number of Summoned Totems which use Attacks"] = "Attack Skills can have 1 additional Totem summoned at a time",
	["Allies in your Presence have 50% reduced duration of Ailments on them"] = "Allies in your Presence have 50% reduced Duration of Ailments on you",
	["Allies in your Presence have 50% increased Stun and Ailment Threshold"] = "Allies in your Presence have 50% increased Ailment and Stun Threshold",
	["Allies in your Presence have +2% to maximum Elemental Resistances"] = "Allies in your Presence have +2% to all maximum Elemental Resistances",
	["Allies in your Presence Regenerate 1% of their Maximum Life per second"] = "Allies in your Presence Regenerate 1% of Life per second",
	["50% increased Mana Regeneration Rate while an Ally is in your Presence"] = "50% increased Mana Regeneration Rate while you have an Ally in your Presence",
	["Curse Skills have +1 to Limit"] = "You can apply an additional Curse",
}
-- These conditions must stay on the modifier when the caller rebuilds the skill.
local function special(line)
	local mod = modLib.createMod
	local function skill(name) return {type="SkillType", skillType=SkillType[name]} end
	local function condition(name, neg) return {type="Condition", var=name, neg=neg} end
	if line == "Defend with 150% of Armour while on Low Life" then
		return {mod("ArmourDefense","MAX",50,condition("LowLife"))}
	elseif line == "Critical Strikes have Culling Strike" then
		return {mod("CritCanCull","FLAG",true)}
	elseif line == "Curses have no Activation Delay while you are on Low Mana" then
		return {mod("CurseDelay","MORE",-100,condition("LowMana"))}
	elseif line == "You count as on Full Life while you are on Low Life" then
		return {mod("Condition:FullLife","FLAG",true,condition("LowLife"))}
	elseif line == "You count as on Full Mana while you are on Low Mana" then
		return {mod("Condition:FullMana","FLAG",true,condition("LowMana"))}
	elseif line == "12% faster Dodge Roll if you haven't Dodge Rolled Recently" then
		return {mod("DodgeRollSpeed","INC",12,condition("DodgeRolledRecently",true))}
	elseif line == "10% of Physical Damage taken Recouped as Energy Shield" then
		return {mod("PhysicalEnergyShieldRecoup","BASE",10)}
	elseif line == "12% increased Damage with Bone Skills" then
		return {mod("Damage","INC",12,skill("Bone"))}
	elseif line == "12% increased Skill Effect Duration for Plant Skills" then
		return {mod("Duration","INC",12,skill("Plant"))}
	elseif line == "Spells have 30% increased Area of Effect if you haven't Cast a Spell Recently" then
		return {mod("AreaOfEffect","INC",30,skill("Spell"),condition("CastSpellRecently",true))}
	elseif line == "Projectiles from Spells Chain +1 times" then
		return {mod("ChainCountMax","BASE",1,skill("Spell"),skill("Projectile"))}
	elseif line == "+1 to maximum number of Summoned Totems which cast Spells" then
		return {mod("ActiveTotemLimit","BASE",1,skill("Spell"))}
	elseif line == "5% of Fire and Cold Damage taken as Lightning" then
		return {mod("FireDamageTakenAsLightning","BASE",5),mod("ColdDamageTakenAsLightning","BASE",5)}
	elseif line == "5% of Fire and Lightning Damage taken as Cold" then
		return {mod("FireDamageTakenAsCold","BASE",5),mod("LightningDamageTakenAsCold","BASE",5)}
	end
end
local parsed = {}
function affinity.mods(line)
	if parsed[line] == nil then
		local list, extra = special(line)
		if not list then list, extra = modLib.parseMod(aliases[line] or line) end
		-- A partial parse can silently turn a conditional modifier into a permanent one.
		parsed[line] = list and not extra and #list > 0 and list or false
	end
	return parsed[line]
end

function affinity.name(line)
	local name = line:match("^Grants (.- Affinity)$")
	return affinity.definitions[name] and name
end

function affinity.isJewel(item)
	return item and item.type == "Jewel" and item.title == "Pale Sovereign's Demand"
end

-- Plain clipboard copies can lack tags. Only infer a tag when every matching
-- affix template carries it. Never guess from a word such as "Aura".
local index
local function signature(line)
	return line:lower():gsub("%([%d%.]+%-[%d%.]+%)", "#"):gsub("[%d%.]+", "#")
end
local function infer(line)
	if not index then
		index = {}
		for _, affix in pairs(data.itemMods.Item) do
			local tags = {}
			for _, tag in ipairs(affix.modTags or {}) do tags[tag] = true end
			for _, text in ipairs(affix) do
				local key = signature(text)
				if index[key] then
					for tag in pairs(index[key]) do if not tags[tag] then index[key][tag] = nil end end
				else
					index[key] = copyTable(tags)
				end
			end
		end
	end
	return index[signature(line)]
end

local function equipmentTags(item, bonded)
	local tags = {}
	for _, lines in ipairs({item.implicitModLines, item.explicitModLines, item.enchantModLines, item.runeModLines}) do
		for _, line in ipairs(lines) do
			if not line.disabled and item:CheckModLineVariant(line) and (not line.bonded or bonded or
				(item.socketedIdolsUseBondedModifiers and line.augmentType == "Idol")) then
				if line.modTags and #line.modTags > 0 then
					for _, tag in ipairs(line.modTags) do tags[tag:lower():gsub("energyshield","energy_shield")] = "tagged" end
				elseif lines == item.explicitModLines or lines == item.implicitModLines then
					for tag in pairs(infer(line.line) or {}) do tags[tag] = tags[tag] or "inferred" end
				end
			end
		end
	end
	return tags
end

function affinity.resolve(items, bonded, preview)
	local rows, seen = {}, {}
	local function read(item)
		if not affinity.isJewel(item) then return end
		for _, line in ipairs(item.explicitModLines) do
			local name = affinity.name(line.line)
			if name and not seen[name] and not line.disabled and item:CheckModLineVariant(line) then
				seen[name] = true
				local def = affinity.definitions[name]
				rows[#rows+1] = {name=name, tag=def.tag, slots={}, inferred={}, source=item.modSource,
					key="Affinity"..name:gsub(" Affinity$", ""):gsub(" ", ""), unsupported={}}
			end
		end
	end
	if preview then read(preview) else
		for _, item in pairs(items) do if affinity.isJewel(item) then read(item) break end end
	end
	if #rows == 0 then return end
	for slot, item in pairs(items) do
		if item.type ~= "Jewel" and item.type ~= "Charm" and item.type ~= "Flask" then
			local tags = equipmentTags(item, bonded)
			for _, row in ipairs(rows) do
				if tags[row.tag] then
					table.insert(row.slots, slot)
					if tags[row.tag] == "inferred" then table.insert(row.inferred, slot) end
				end
			end
		end
	end
	for _, row in ipairs(rows) do
		table.sort(row.slots)
		table.sort(row.inferred)
		local tiers = affinity.definitions[row.name].tiers
		row.count = #row.slots
		row.active = math.min(row.count, #tiers)
		row.nextBonus = tiers[row.active+1]
		for i=1,row.active do
			if not affinity.mods(tiers[i]) then table.insert(row.unsupported, tiers[i]) end
		end
	end
	return rows
end

function affinity.apply(env, bonded)
	env.affinities = affinity.resolve(env.player.itemList, bonded)
	for _, row in ipairs(env.affinities or {}) do
		local tiers = affinity.definitions[row.name].tiers
		for i=1,row.active do
			for _, mod in ipairs(affinity.mods(tiers[i]) or {}) do
				env.itemModDB:AddMod(modLib.setSource(copyTable(mod, true), row.source))
			end
		end
	end
end

function affinity.tooltip(tooltip, size, item, env)
	if not env or not affinity.isJewel(item) then return end
	for _, row in ipairs(affinity.resolve(env.player.itemList, env.modDB:Flag(nil,"CanUseBonded"), item) or {}) do
		tooltip:AddLine(size, "^xE0C080"..row.name.."   "..row.count.." matching items")
		if row.count > 0 then tooltip:AddLine(size, "^7"..table.concat(row.slots,", ")) end
		if #row.inferred > 0 then tooltip:AddLine(size, "^xE0C080Inferred tags on "..table.concat(row.inferred,", ")) end
		for i, line in ipairs(affinity.definitions[row.name].tiers) do
			local active = i <= row.active
			local supported = affinity.mods(line)
			local colour = not active and "^x888888" or supported and "^x77DD99" or "^xFF8888"
			tooltip:AddLine(size, colour..i.."  "..line..(not supported and " (unmodelled)" or ""))
		end
	end
end
return affinity
