-- Run from src with a fresh headless PoB runtime.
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
local calc=build.calcsTab:GetMiscCalculator()
for _,id in ipairs({10201,5524,53440,11656}) do
	assert(calc({addNodes={[spec.nodes[id]]=true}},true,nil,false).RagePerMeleeHit==0)
end
for _,id in ipairs({41646,17825}) do
	spec:AllocNode(spec.nodes[id])
	build.buildFlag=true
	frames()
end
local function scan(target,whole)
	local before=build:SaveDB("test")
	local r=sim.start(build,nil,false,assert(stat),{ehpPercent=0,jewelMode="Off",minRage=target},2,whole)
	while build.simJob do sim.step(build) end
	assert(r.status=="complete",r.error)
	assert(before==build:SaveDB("test"))
	for _,row in ipairs(r.results) do
		assert(row.stats.RagePerMeleeHit>=target and #row.add==#row.remove)
	end
	return r
end
assert(#scan(50,false).results==0)
assert(#scan(3,false).results>0)
local function verify(mixed)
	local before=build:SaveDB("test")
	local r=scan(3,true)
	local row=assert(r.results[1])
	if mixed then
		assert(row.equipment and #row.add<4)
	else
		assert(#row.add==4 and row.gain<0)
	end
	sim.apply(build,r,row)
	frames()
	assert(build.calcsTab.mainOutput.RagePerMeleeHit==row.stats.RagePerMeleeHit)
	assert(sim.undoWhole(build))
	frames()
	assert(build:SaveDB("test")==before)
end
verify(false)
-- Synthetic modifier to exercise mixed funding, not an item availability claim.
build.itemsTab:AddItem(new("Item"):Item("Rarity: Rare\nTest Ring\nIron Ring\n--------\nGain 2 Rage on Melee Hit"),true)
build.buildFlag=true
frames()
verify(true)
print("Rage minimum, exclusions, passive and mixed plans, Apply and Undo passed")
