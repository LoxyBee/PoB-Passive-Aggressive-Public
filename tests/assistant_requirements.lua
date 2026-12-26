-- Run from src in a fresh headless process.
dofile("HeadlessWrapper.lua")
newBuild()
local function frames()
	for i=1,5 do runCallback("OnFrame") assert(not launch.promptMsg,launch.promptMsg) end
end
frames()
local sim=LoadModule("Modules/AssistantSimulation")
local spec=build.spec
local stat
for _,v in ipairs(data.powerStatList) do if v.stat=="Life" then stat=v break end end
local function scan(settings,whole)
	settings.ehpPercent=0
	settings.jewelMode="Off"
	local before=build:SaveDB("test")
	local r=sim.start(build,nil,false,assert(stat),settings,4,whole)
	while build.simJob do sim.step(build) end
	assert(r.status=="complete",r.error)
	assert(before==build:SaveDB("test"))
	for _,row in ipairs(r.results) do
		for key,target in pairs(r.limits) do assert(row.stats[key]>=target,key) end
	end
	return r
end
local calc=build.calcsTab:GetMiscCalculator()
for _,case in ipairs({
	{1104,"ExtraPowerChargeChance",20},{63255,"ExtraFrenzyChargeChance",20},
	{20416,"ExtraEnduranceChargeChance",20},{59387,"PowerOnInfusion",1},
	{63451,"EnduranceOnHeavyStun",1},{14559,"PowerOnShadeDeath",20},
}) do
	local out=calc({addNodes={[spec.nodes[case[1]]]=true}},true,nil,false)
	assert(out[case[2]]==case[3],case[2])
	if case[1]==1104 then assert(out.PowerOnInfusion==0 and out.PowerOnShadeDeath==0) end
end
assert(not pcall(sim.start,build,nil,false,stat,{minHitChance=101},2,true))
-- Synthetic item for a multi-limit test.
local item=new("Item"):Item("Rarity: Rare\nTest Ring\nIron Ring\n--------\nLeech 5% of Physical Damage as Life\nLeech 5% of Physical Damage as Mana\n+150 to Accuracy Rating\n40% increased Critical Hit Chance")
build.itemsTab:AddItem(item,true)
build.buildFlag=true
frames()
local r=scan({minLifeLeech=0.001,minManaLeech=0.001,minAccuracy=150,minCritChance=2,minHitChance=30},true)
local row=assert(r.results[1])
assert(row.equipment.id==item.id)
sim.apply(build,r,row)
frames()
assert(sim.undoWhole(build))
frames()
for _,id in ipairs({41646,17825}) do
	spec:AllocNode(spec.nodes[id])
	build.buildFlag=true
	frames()
end
local settings={}
sim.openRequirements(build,settings)
frames()
local controls=main.popups[1].controls
controls.minAttackSpeed:SetText("1.7")
controls.minManaBalance:SetText("0")
controls.save:Click()
assert(settings.minManaBalance==0 and settings.minAttackSpeed==1.7)
assert(#scan(settings,false).results>0)
assert(#scan({minExtraFrenzy=20},false).results>0)
local ops=LoadModule("Modules/AssistantOperations")
for id,gem in pairs(build.data.gems) do
	if gem.name=="Spark" and not gem.grantedEffect.legacy then
		ops.apply(build,{op="set_skill_group",gems={{id=id,level=10}}})
		break
	end
end
build.buildFlag=true
frames()
local spell=scan({minAttackSpeed=0.1,minManaBalance=0},false)
assert(spell.baseline.AttacksPerSecond==0 and spell.baseline.ManaBalance<0)
assert(#spell.results==0)
print("Mechanical requirements passed")

-- Relative floors follow the current build. Absolute floors use native units.
local targets = LoadModule("Modules/AssistantTargets")
local base = {PresenceRadiusMetres=12.3, TotalEHP=50000, Armour=40000}
local limits = {}
local keys = targets.resolve(base, limits, {
	{key="PresenceRadiusMetres",value="95",percent=true},
	{key="Armour",value="38000"},
})
assert(math.abs(limits.PresenceRadiusMetres - 11.685)<1e-6 and limits.Armour==38000)
local report={baseline=base,targetKeys=keys,targetStat="TotalEHP"}
assert(targets.loss(report,base)==0)
assert(targets.loss(report,{PresenceRadiusMetres=11.8,Armour=40000})>0)
assert(not pcall(targets.resolve,base,{},{{key="Armour",value="."}}))
assert(not pcall(targets.resolve,base,{},{{key="NoSuchStat",value=10}}))
print("Absolute and relative optimizer targets passed")
