-- Run headlessly from src. All edits are in memory.
dofile("HeadlessWrapper.lua")
newBuild()
local function frames()
	for i=1,5 do runCallback("OnFrame") assert(not launch.promptMsg,launch.promptMsg) end
end
frames()
local ring=new("Item"):Item("Rarity: UNIQUE\nDoedre's Damning\nLazuli Ring\n--------\nYou can apply an additional Curse")
build.itemsTab:AddItem(ring,true)
build.itemsTab.slots["Ring 2"]:SetSelItemId(ring.id)
build.buildFlag=true
frames()
launch.assistantConnection={directory=".",session="test"}
local bridge=LoadModule("Modules/AssistantBridge")
local sim=LoadModule("Modules/AssistantSimulation")
local revision
local function call(command,args)
	args=args or {}
	args.command,args.expectedRevision,args.id,args.session,args.expires=command,revision,"test","test",os.time()+30
	local r=bridge:Dispatch(main,args)
	assert(require("dkjson").encode(r))
	return r
end
local function finish()
	while build.simJob do sim.step(build) end
	local r=call("simulation_status")
	assert(r.status=="complete",r.error or r.status)
	return r
end
revision=call("state").revision
local xml=build:SaveDB("test")
local d=call("dependencies",{query="Life"})
assert(#d.sources.Life>0 and d.dependencies[1].slot=="Ring 2")
call("diagnose")
local audit=finish()
local checked=false
for _,slot in ipairs(audit.slotChecks) do
	if slot.slot=="Ring 2" then checked=slot.losses.EnemyCurseLimit.after==1 end
end
assert(checked)
call("discover_clusters",{query="Whispers of Doom"})
local r=finish()
local route=assert(r.results[1])
assert(#route.passives[1].stats>=2)
assert(route.replaces["Ring 2"] and route.delta.EnemyCurseLimit==1 and route.cost==#route.add)
local items={{slot="Ring 2",raw="Rarity: Rare\nTest Ring\nTopaz Ring\n--------\n+80 to maximum Life"}}
call("simulate_batch",{edits={{items=items},{items=items,add=route.add},{add={-1}},{add={},remove={}}}})
local b=finish()
assert(b.results[1].violations.EnemyCurseLimit.actual==1)
assert(b.results[2].pointsNeeded==route.cost)
assert(b.results[2].meetsTargets and b.results[2].stats.EnemyCurseLimit==2)
assert(b.results[3].error and b.results[4].gain==0)
assert(not pcall(sim.apply,build,b,b.results[2]))
assert(build:SaveDB("test")==xml)
call("discover_clusters",{query="Whispers of Doom"})
build.outputRevision=build.outputRevision+1
sim.step(build)
assert(build.simReport.status=="cancelled" and call("simulation_status").status=="stale")
print("Discovery, source tracing, combined swaps, isolated errors and cancellation passed")
