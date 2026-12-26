-- Run in a fresh headless client from src. No imported character required.
dofile("HeadlessWrapper.lua")
newBuild()
local function refresh()
	build.buildFlag=true
	for i=1,5 do runCallback("OnFrame") assert(not launch.promptMsg,launch.promptMsg) end
end
refresh()
local a=require("Modules.Affinity")
local count,total,modelled=0,0,0
for name,def in pairs(a.definitions) do
	count=count+1
	assert(#def.tiers==({Lesser=3,Moderate=5,Greater=7})[name:match("^%w+")])
	for _,line in ipairs(def.tiers) do
		total=total+1
		if a.mods(line) then modelled=modelled+1
		elseif def.tag=="aura" then error(line) end
	end
end
print("Definitions",count,total,"Parsed tiers",modelled)
assert(count==97 and total==485)
local generated
for _,raw in ipairs(data.uniques.jewel) do
	if raw:find("Pale Sovereign's Demand",1,true) then generated=new("Item"):Item("Rarity: UNIQUE\n"..raw) end
end
assert(generated and generated.limit==1 and #generated.variantList==98)
assert(#a.resolve({},false,generated)==2)
for i,name in ipairs(generated.variantList) do
	if name:match("Influence Affinity") then
		generated.variantGroupSelections[({Lesser=1,Moderate=2,Greater=3})[name:match("^%w+")]]=i
	end
end
generated:BuildModList()
local function item(raw) return new("Item"):Item("Rarity: RARE\nTest Item\n"..raw) end
local tagged=item("Topaz Ring\n--------\n{tags:aura}15% increased Presence Area of Effect\n{tags:aura}20% increased Presence Area of Effect")
local excluded=item("Ruby\n--------\n{tags:aura}15% increased Presence Area of Effect")
local items={["Jewel 1"]=generated,["Gloves Jewel Socket 1"]=excluded}
local env={player={itemList=items}}
for i=0,7 do
	if i>0 then items["Ring "..i]=tagged end
	env.itemModDB=new("ModDB"):ModDB()
	a.apply(env,false)
	assert(#env.affinities==3)
	for _,row in ipairs(env.affinities) do
		assert(row.count==i and row.active==math.min(i,#a.definitions[row.name].tiers))
	end
	local cfg={skillTypes={[SkillType.Aura]=true}}
	local db=env.itemModDB
	assert(db:Sum("INC",cfg,"Magnitude")==((i>=2 and 12 or 0)+(i>=3 and 8 or 0)+(i>=6 and 16 or 0)))
	assert(db:Sum("INC",cfg,"ReservationEfficiency")==((i>=1 and 6 or 0)+(i>=2 and 4 or 0)+(i>=4 and 8 or 0)))
	assert(db:Sum("INC",cfg,"PresenceArea")==((i>=1 and 12 or 0)+(i>=2 and 20 or 0)+(i>=4 and 16 or 0)))
	assert(db:Sum("INC",{skillTypes={}},"Magnitude")==0)
	assert(db:Sum("BASE",nil,"ElementalResistMax")==0)
	assert(#db:List(nil,"GemProperty")==(i>=7 and 1 or 0))
	local max,ele=0,0
	for _,v in ipairs(db:List(nil,"ExtraAura")) do
		assert(v.onlyAllies)
		if v.mod.name=="ElementalResistMax" then max=v.mod.value end
		if v.mod.name=="ElementalResist" then ele=v.mod.value end
	end
	assert(max==(i>=5 and 2 or 0) and ele==(i>=5 and 12 or 0))
end
local raw="Rarity: UNIQUE\nPale Sovereign's Demand\nDiamond\nLimited to: 1\n--------\nGrants Lesser Influence Affinity\nGrants Moderate Influence Affinity\nGrants Greater Influence Affinity"
local demand=new("Item"):Item(raw)
local tab=build.itemsTab
local function equip(slot,it)
	tab:AddItem(it,true)
	tab.slots[slot]:SetSelItemId(it.id)
end
build.spec:AllocNode(build.spec.nodes[31683])
equip("Jewel 31683",demand)
equip("Ring 1",tagged)
equip("Ring 2",item("Topaz Ring\n--------\n{tags:aura}15% increased Presence Area of Effect"))
tab:PopulateSlots()
refresh()
local calc,base=build.calcsTab:GetMiscCalculator()
assert(base.AffinityItems_aura==2 and base.AffinityModerateInfluence==2)
assert(calc({repSlotName="Ring 1"}).AffinityItems_aura==1)
assert(not calc({jewelSlots={["Jewel 31683"]=false}}).AffinityItems_aura)
assert(calc({}).AffinityItems_aura==2)
local tip=new("Tooltip"):Tooltip()
tab:AddItemTooltip(tip,demand,tab.slots["Jewel 31683"])
local sim=LoadModule("Modules/AssistantSimulation")
local function batch(keep)
	local r=sim.explore(build,{stat="TotalEHP",label="EHP"},nil,nil,false,{
		{items={{slot="Ring 1",raw="Rarity: RARE\nTrial Ring\nTopaz Ring\n--------\n+100 to maximum Life"}}}
	},{keepAffinities=keep,ehpPercent=0})
	while build.simJob do sim.step(build) end
	assert(r.status=="complete",r.error)
	return r.results[1]
end
assert(batch().violations.AffinityModerateInfluence.actual==1)
assert(batch(false).meetsTargets)
print("Affinity tags, variants, thresholds, ally bonuses, item and jewel overrides, protection and tooltip passed")
