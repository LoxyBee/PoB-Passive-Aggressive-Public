-- Run from src in a fresh headless Lua process.
dofile("HeadlessWrapper.lua")
newBuild()
local function frames()
	for _=1,5 do runCallback("OnFrame") assert(not launch.promptMsg,launch.promptMsg) end
end
frames()
local sim=LoadModule("Modules/AssistantSimulation")
local levels=LoadModule("Modules/AssistantLevel")
local stat
for _,s in ipairs(data.powerStatList) do if s.stat=="Life" then stat=s end end
for _,bad in ipairs({0,101,2.5}) do assert(not pcall(levels.budget,build,bad)) end
assert(levels.budget(build,100)==123)
assert(levels.budget(build,1)==0)
assert(levels.used({CountAllocNodes=function() return 19,0,0,0,4,3,2 end})==14)
local base=build:SaveDB("test")
local originalLevel,auto=build.characterLevel,build.characterLevelAutoMode
local function scan(target)
	local before=build:SaveDB("test")
	local r=sim.start(build,nil,false,stat,{targetLevel=target,ehpPercent=0,jewelMode="Off"},4,false)
	while build.simJob do sim.step(build) end
	assert(r.status=="complete",r.error)
	assert(before==build:SaveDB("test"))
	local row=assert(r.results[1],"No candidate for level "..target)
	for _,v in ipairs(r.results) do assert(#v.add-#v.remove<=r.pointDelta) end
	sim.apply(build,r,row)
	frames()
	assert(build.characterLevel==target and not build.characterLevelAutoMode)
	assert(levels.used(build.spec)<=r.pointBudget)
	assert(build.calcsTab.mainOutput.Life==row.stats.Life)
end
scan(5)
assert(levels.used(build.spec)>0)
assert(sim.undoWhole(build))
frames()
assert(originalLevel==build.characterLevel and auto==build.characterLevelAutoMode)
assert(base==build:SaveDB("test"))
scan(5)
scan(1)
assert(levels.used(build.spec)==0)
print("Target level, point budget, preview isolation, apply and undo passed")
