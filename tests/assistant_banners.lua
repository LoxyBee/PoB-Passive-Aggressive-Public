-- Run from src using HeadlessWrapper. Set POB_TEST_KNIGHT=1 for the local
-- level 73 Knight XML and its matching 1.0 API response. Neither is modified.
dofile("HeadlessWrapper.lua")

local function recalculate()
	build.configTab:BuildModList()
	build.buildFlag = true
	for _ = 1, 5 do
		runCallback("OnFrame")
		assert(not launch.promptMsg, launch.promptMsg)
	end
	return build.calcsTab.mainOutput, build.calcsTab.mainEnv.modDB
end

local function near(actual, expected)
	assert(actual and math.abs(actual - expected) < 0.0001, tostring(actual) .. " expected " .. expected)
end

local function sourceTotal(db, name, source)
	local total = 0
	for _, mod in ipairs(db.mods[name] or {}) do
		if mod.source == source then total = total + mod.value end
	end
	return total
end

newBuild()
local config = build.configTab
config.input.customMods = [[
Banners also grant +25% to all Elemental Resistances for affected targets
Banners also grant 2% of Life Regenerated per second to affected targets
Aura Skills have 20% increased Magnitudes
Banner Skills have 30% increased Aura Magnitudes
]]
build.skillsTab:PasteSocketGroup("War Banner 10/0  1")
build.skillsTab:PasteSocketGroup("Defiance Banner 10/0  1\nRefraction II 1/0  1")
build.skillsTab:PasteSocketGroup("Dread Banner 14/0  1")
assert(config.input.bannerPlanted == true)
near(recalculate().BannerAllyMagnitude, 150)
config.input.bannerPlanted = false
local off, db = recalculate()
near(off.BannerAllyMagnitude, 150)
local calc, base = build.calcsTab:GetMiscCalculator()
local boosted = calc({addNodes={[build.spec.nodes[65439]]=true}})
near(boosted.BannerAllyMagnitude, 162)
local lines = {}
build:AddStatComparesToTooltip({AddLine=function(_,size,line) table.insert(lines,line) end},base,boosted,"test")
assert(table.concat(lines):find("+12.0% Banner aura (allies)",1,true))
assert(table.concat(lines):find("150.0% -> 162.0%",1,true))
near(calc({addNodes={[build.spec.nodes[12964]]=true}}).BannerAllyMagnitude,0)
local savedOff = build:SaveDB("test")
assert(savedOff:find('name="bannerPlanted"',1,true))
local fire = off.FireResistTotal
near(db:Sum("BASE", nil, "LifeRegenPercent"), 0)
assert(not db.conditions.AffectedByWarBanner)
config.input.bannerPlanted = true
local on, db = recalculate()
near(on.AuraEffectMod, 1.5)
near(on.FireResistTotal - fire, 3 * 37)
near(db:Sum("BASE", nil, "LifeRegenPercent"), 9)
near(sourceTotal(db, "Speed", "Skill:WarBannerPlayer"), 37)
near(sourceTotal(db, "Accuracy", "Skill:WarBannerPlayer"), 75)
near(sourceTotal(db, "ElementalResistMax", "Skill:DreadBannerPlayer"), 6)
near(sourceTotal(db, "AilmentThreshold", "Skill:DreadBannerPlayer"), 90)
near(sourceTotal(db, "StunThreshold", "Skill:DreadBannerPlayer"), 0)
near(sourceTotal(db, "FlaskChargesGenerated", "Skill:DreadBannerPlayer"), 0.75)
near(sourceTotal(db, "Armour", "Skill:DefianceBannerPlayer"), 45)
near(sourceTotal(db, "MovementSpeed", "Skill:DefianceBannerPlayer"), 45)
near(sourceTotal(db, "ArmourAppliesToFireDamageTaken", "Skill:SupportRefractionPlayerTwo"), 30)
build.skillsTab.socketGroupList[2].enabled = false
build.skillsTab.socketGroupList[3].enabled = false
local one, db = recalculate()
near(one.FireResistTotal - fire, 37)
near(sourceTotal(db, "ArmourAppliesToFireDamageTaken", "Skill:SupportRefractionPlayerTwo"), 0)
build.skillsTab:PasteSocketGroup("War Banner 10/0  1")
near(recalculate().FireResistTotal - fire, 37)
config.input.bannerPlanted = false
near(recalculate().FireResistTotal, fire)
print("Banner magnitude, conditions, stacking and support checks passed")

local glory = require("Modules.CalcGlory")
do
	local req = LoadModule("Modules/AssistantRequirements")
	local settings = {keepBannerTicks=true, keepCurrentTicks=true}
	for _, rates in ipairs({{3,5,5}, {2,3,3}, {2,4,4}}) do
		local base, limits, fixed = {}, {}, {}
		for i, name in ipairs({"Defiance","War","Dread"}) do
			base[name.."BannerPlayerUsesPerTick"] = 1/rates[i]
		end
		req.limits(settings, limits, base)
		assert(req.tickSummary(limits) == table.concat(rates, "/"))
		assert(not req.tickWarning(base, limits))
		local gap = req.scorer(base, limits)
		near(gap(base), 0)
		req.limits({keepBannerTicks=true}, fixed, base)
		assert(req.tickSummary(fixed) == "2/4/4")
		assert((req.tickWarning(base, fixed) ~= nil) == (rates[1] == 3))
		base.WarBannerPlayerUsesPerTick = 1/(rates[2]+1)
		assert(gap(base) > 0)
	end
	local both, candidate = {}, {}
	req.limits({keepBannerTicks=true,keepReplacementTicks=true}, both)
	assert(req.tickSummary(both,true)=="1/2/2")
	for k,v in pairs(both) do candidate[k]=v end
	local score=req.scorer(both,both)
	candidate.WarBannerPlayerReplacementUsesPerTick=1/3
	assert(score(candidate)>0 and req.tickWarning(candidate,both):find("Replacement"))
	local fast={}
	req.limits({keepBannerTicks=true,keepReplacementTicks=true,fastFresh=true,fastReplacement=true},fast)
	assert(req.tickSummary(fast)=="2/3/3" and req.tickSummary(fast,true)=="1/1/1")
	local _, available = req.tickSummary({})
	assert(not available and not pcall(req.limits, settings, {}, {}))
end
local partial = { activeEffect = { grantedEffect = { id = "WarBannerPlayer" } } }
local player = { activeSkillList = { partial }, output = {} }
glory.bannerRates(player)
near(player.output.WarBannerPlayerUsesPerTick, 0)
newBuild()
build.skillsTab:PasteSocketGroup("War Banner 10/0  1")
build.skillsTab:PasteSocketGroup("Ancestral Cry 14/0  1")
local empty = recalculate()
near(empty.GloryRegen, 0)
assert(empty.GloryRegenTime == nil)
local input = build.configTab.input
input.customMods = [[
Skills which require Glory generate 5 Glory every 2 seconds
20% increased Glory generation
30% increased Glory generation for Banner Skills
Banners gain 1 Glory per second
Skills can store up to double their maximum Glory
Skills gain 1 Glory every 2 seconds for each Rare or Unique monster in your Presence
Skills which require Glory generate 10 Glory every second if you have used a Life Flask Recently
]]
local mixed = recalculate()
local details = build.calcsTab.mainEnv.player.breakdown.BannerGloryTotal
assert(details[1]:find("1.50 x 2 = 3.00",1,true))
assert(details[2]:find("7.50",1,true))
assert(details[4]:find("second tick 9.00",1,true))
near(mixed.BannerGloryOne, 1.5)
near(mixed.BannerGloryPulse, 7.5)
near(mixed.BannerGloryTotal, 10.5)
near(mixed.BannerGloryAverage, 5.25)
near(mixed.WarBannerPlayerGloryCost, 100)
near(mixed.WarBannerPlayerRefillSeconds, 20)
near(mixed.GloryCapacity, 200)
near(mixed.GloryRequired, 100)
near(mixed.GloryPerTwoSeconds, 7.5)
near(mixed.GloryRegen, 5.25)
near(mixed.GloryRegenTime, 20)
local originalMods=input.customMods
near(mixed.WarBannerPlayerReplacementRefillSeconds,20)
input.customMods=input.customMods.."\nWhen a Banner expires, recover 15% of the Glory required for that Banner"
local scaled=recalculate()
near(scaled.WarBannerPlayerRefundPercent,22.5)
near(scaled.WarBannerPlayerReplacementRefillSeconds,16)
near(scaled.WarBannerPlayerRefillSeconds,20)
input.bannerReplacementRefund="RAW"
near(recalculate().WarBannerPlayerReplacementRefillSeconds,17)
input.bannerReplacementRefund="OFF"
near(recalculate().WarBannerPlayerReplacementRefillSeconds,20)
input.bannerReplacementRefund="SCALED"
for _,base in ipairs({7,9}) do
	input.customMods=string.format([[Skills which require Glory generate %d Glory every 2 seconds
283%% increased Glory generation for Banner Skills
When a Banner expires, recover 15%% of the Glory required for that Banner]],base)
	local o=recalculate()
	near(o.WarBannerPlayerRefundPercent,57.45)
	near(o.WarBannerPlayerRefillSeconds,base==7 and 8 or 6)
	near(o.WarBannerPlayerReplacementRefillSeconds,4)
end
near(glory.refill(0,0,0),0)
assert(glory.refill(10,0,0)==nil)
near(glory.refill(100,0,100/3),6)
input.customMods=originalMods
input.conditionUsedLifeFlaskRecently = true
input.multiplierNearbyRareOrUniqueEnemies = 2
local conditional = recalculate()
near(conditional.GloryRegen, 21.75)
near(conditional.GloryRegenTime, 5)
build.mainSocketGroup = 2
local cry = recalculate()
near(cry.GloryPerTwoSeconds, 8.4)
near(cry.GloryRegen, 16.2)
near(cry.GloryRegenTime, 7)
print("Passive Glory timing, scaling and conditional sources passed")

if not os.getenv("POB_TEST_KNIGHT") then return end

local function read(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

local xml = read("Builds/my build.xml")
local json = read("poe_api_response.json")
local character = require("dkjson").decode(json).character
loadBuildFromXML(xml, "Knight regression")
local original = recalculate()
-- The local build may have been saved again since the legacy import.
if xml:find("Lythara", 1, true) then
	near(original.Spirit, tonumber(xml:match('stat="Spirit" value="(%d+)"')))
	assert(build.configTab.input["questAct 5Blighted CryptGemcrust Skull"] == false)
	assert(build.configTab.input["questAct 5The CisternsMysterious Vial"] == false)
end
build.importTab:ImportPassiveTreeAndJewels(character)
recalculate()
build.importTab:ImportItemsAndSkills(character)
local function verifyKnight()
	build.configTab.input.bannerPlanted = false
	local out, db = recalculate()
	near(out.Life, 1470)
	near(out.BannerAllyMagnitude, 232)
	near(out.BannerGloryPulse, 27.2)
	near(out.BannerGloryTotal, 27.2)
	near(out.BannerGloryAverage, 13.6)
	near(out.DefianceBannerPlayerGloryCost, 50)
	near(out.DefianceBannerPlayerRefillSeconds, 4)
	near(out.WarBannerPlayerRefillSeconds, 8)
	for id in pairs(glory.targets) do near(out[id .. "GloryRegen"], 13.6) end
	near(out.Spirit, 185)
	near(out.SpiritUnreserved, 2)
	near(out.FireResistTotal, 21)
	near(out.ColdResistTotal, 95)
	near(out.LightningResistTotal, 26)
	near(sourceTotal(db, "CooldownRecovery", "Skill:TransiencePlayer"), 28)
	near(sourceTotal(db, "Speed", "Skill:TransiencePlayer"), 12)
	near(build.configTab.placeholder.configBossFaceBroken, 64)
	assert(build.spec.hashOverrides[36189].variantEffectId == 55212)
	assert(build.spec.hashOverrides[52121].variantEffectId == 996)
	local counts = {}
	for _, group in ipairs(build.skillsTab.socketGroupList) do
		local name = group.gemList[1].nameSpec
		counts[name] = (counts[name] or 0) + 1
		if name == "Ezomyte Standard" then
			assert(group.source == "Tree:36189" and #group.gemList == 5)
		end
	end
	assert(counts["Ezomyte Standard"] == 1 and counts.Transience == 1 and counts["Werewolf Pack"] == 1)
	build.configTab.input.bannerPlanted = true
	local active, db = recalculate()
	near(sourceTotal(db, "ElementalResist", "Tree:4661"), 174)
	near(active.FireResistTotal, 195)
	near(active.ColdResistTotal, 269)
	near(active.LightningResistTotal, 200)
	near(active.FireResist, 78)
	near(active.ColdResist, 78)
	near(active.LightningResist, 78)
	near(active.ChaosResist, 57)
	near(build.calcsTab.calcsOutput.FlaskChargeGen, 1.48)
	local before = build:SaveDB("test")
	local seen = {}
	for _, skill in ipairs(build.calcsTab.mainEnv.player.activeSkillList) do
		local r = glory.calculate(skill)
		if r then
			local name = skill.activeEffect.grantedEffect.name
			assert(not seen[name])
			seen[name] = true
			local defiance = name == "Defiance Banner"
			near(r.baseTwo, 8)
			near(r.generation, 3.4)
			near(r.two, 27.2)
			near(r.passive, 13.6)
			near(r.required, defiance and 50 or 100)
			near(r.ticks, defiance and 2 or 4)
			near(r.seconds, defiance and 4 or 8)
		end
	end
	assert(seen["War Banner"] and seen["Defiance Banner"] and seen["Dread Banner"])
	local req = LoadModule("Modules/AssistantRequirements")
	local limits, base, slower = {}, {}, {}
	req.limits({ keepBannerTicks = true }, limits)
	local calc, output = build.calcsTab:GetMiscCalculator()
	req.metrics(output, base)
	local gap = req.scorer(base, limits)
	near(gap(base), 0)
	local node = build.spec.nodes[52121]
	req.metrics(calc({ removeNodes = { [node] = true } }, true, nil, false), slower)
	assert(gap(slower) > 0)
	for id, ticks in pairs(glory.targets) do
		local key = id .. "UsesPerTick"
		near(base[key], 1 / ticks)
		assert(slower[key] < limits[key])
	end
	local popup = glory.open(build)
	assert(popup.title == "Passive Glory regeneration")
	runCallback("OnFrame")
	assert(not launch.promptMsg, launch.promptMsg)
	main:ClosePopup()
	assert(before == build:SaveDB("test"))
	local sim = LoadModule("Modules/AssistantSimulation")
	local report = sim.start(build, { { remove = { 4661 } }, { remove = { 65439 } } }, false)
	while build.simJob do sim.step(build) end
	assert(report.status == "complete" and not report.errors and #report.results == 2)
	near(report.baseline.TotalEHP, active.TotalEHP)
	for _, row in ipairs(report.results) do
		near(row.stats.FireResist, row.index == 1 and 21 or 77)
	end
	assert(before == build:SaveDB("test"))
	build.configTab.input.bannerPlanted = false
	recalculate()
end
verifyKnight()
loadBuildFromXML(build:SaveDB("test"), "Knight reloaded")
verifyKnight()
loadBuildFromJSON(json)
verifyKnight()
assert(read("Builds/my build.xml") == xml and read("poe_api_response.json") == json)
print("Knight XML, character import, reload and optimizer checks passed")
