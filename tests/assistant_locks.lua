-- Run from src in a fresh headless PoB process.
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
spec:AllocNode(spec.nodes[41646])
build.buildFlag=true
frames()
sim.openLocks(build)
local controls=main.popups[1].controls
for _,id in ipairs({41646,55746}) do
	controls.search:SetText(tostring(id),true)
	controls[1]:Click()
end
assert(sim.lockCount(spec)==2)
controls.done:Click()
local settings={ehpPercent=0,jewelMode="Off",locks={nodes={61935}}}
local function scan(whole)
	local r=sim.start(build,nil,false,stat,settings,2,whole)
	while build.simJob do sim.step(build) end
	return r
end
local blocked=scan(false)
assert(blocked.status=="failed" and blocked.error:match("refund"),blocked.error)
spec:AllocNode(spec.nodes[17825])
build.buildFlag=true
frames()
local before=build:SaveDB("test")
for _,whole in ipairs({false,true}) do
	local r=scan(whole)
	assert(r.status=="complete" and #r.results>0,r.error)
	assert(r.requiredCost==3 and #r.required==2)
	for _,row in ipairs(r.results) do
		local add={}
		for _,id in ipairs(row.add) do add[id]=true end
		assert(add[55746] and add[61935] and #row.add==#row.remove)
		for _,id in ipairs(row.remove) do assert(id~=41646) end
	end
	assert(before==build:SaveDB("test"))
	if whole then
		sim.apply(build,r,r.results[1])
		frames()
		assert(spec.nodes[55746].alloc and spec.nodes[61935].alloc and spec.nodes[41646].alloc)
		assert(sim.undoWhole(build))
		frames()
		assert(before==build:SaveDB("test"))
	end
end
print("Required Rage nodes, shared travel, protected refunds, Apply and Undo passed")

-- Locks belong to the tree, and toggling one must never allocate or refund it.
loadBuildFromXML(before, "Lock round trip")
frames()
local loaded = build.spec
assert(loaded.assistantLocks.nodes[41646] and loaded.assistantLocks.nodes[55746])
assert(sim.lockCount(loaded) == 2)
build.viewMode = "TREE"
build.controls.more:Click()
main.popups[1].controls.action7:Click()
assert(build.treeTab.lockMode)
for _, id in ipairs({41646, 55746}) do
	local node = loaded.nodes[id]
	local wasAllocated = node.alloc
	build.treeTab:ToggleOptimizerLock(node)
	assert(not loaded.assistantLocks.nodes[id] and node.alloc == wasAllocated)
	build.treeTab:ToggleOptimizerLock(node)
	assert(loaded.assistantLocks.nodes[id] and node.alloc == wasAllocated)
end
build.treeTab.controls.finishLocks:Click()
assert(not build.treeTab.lockMode)
assert(build.treeTab.controls.optimize:IsShown() and not build.treeTab.viewer.showHeatMap)
build.treeTab.controls.optimize:Click()
local popup = main.popups[1]
assert(popup.controls.keepNotables.state)
popup.controls.addStat:SelByValue("Damage","key")
popup.controls.addTarget:Click()
assert(popup.controls.target2name.label == "Damage (Full DPS)")
popup.controls.target2mode:SetSel(2)
popup.controls.target2value:SetText("12345", true)
popup.controls.restrictionsTab:Click()
popup.controls.pickNodes:Click()
assert(main.popups[1] ~= popup and build.treeTab.lockMode)
local viewer = build.treeTab.viewer
local node = loaded.nodes[41646]
local viewport = { x=0, y=0, width=1000, height=900 }
local oldCursor = GetCursorPos
viewer.zoom, viewer.zoomX, viewer.zoomY = 1, 0, 0
GetCursorPos = function()
	return 500 + node.x * 900 / loaded.tree.size, 450 + node.y * 900 / loaded.tree.size
end
for _, expected in ipairs({false, true}) do
	viewer:Draw(build, viewport, {{type="KeyDown", key="LEFTBUTTON"}, {type="KeyUp", key="LEFTBUTTON"}})
	assert((loaded.assistantLocks.nodes[node.id] or false) == expected and node.alloc)
end
frames()
build.treeTab.controls.finishLocks:Click()
assert(main.popups[1] == popup and not build.treeTab.lockMode)
assert(popup.controls.target2value.buf == "12345")
main:ClosePopup()
local oldKey = IsKeyDown
IsKeyDown = function(key) return key=="CTRL" end
for _, expected in ipairs({false,true}) do
	viewer:Draw(build, viewport, {{type="KeyDown", key="LEFTBUTTON"}, {type="KeyUp", key="LEFTBUTTON"}})
	assert((loaded.assistantLocks.nodes[node.id] or false) == expected and node.alloc and viewer.zoom==1)
end
IsKeyDown = oldKey
GetCursorPos = oldCursor
print("Passive lock persistence and optimizer defaults passed")

local depth = build.treeTab.controls.nodePowerMaxDepthSelect
depth:SetSel(5)
assert(build.treeTab.controls.treeHeatMapStatSelect.anchor.other == build.treeTab.controls.nodePowerMaxDepthCustom)
depth:SetSel(2)
assert(build.treeTab.controls.treeHeatMapStatSelect.anchor.other == depth)
build.treeTab.controls.optimize:Click()
local c = main.popups[1].controls
assert(c.treeSearch:GetSelValue()=="Balanced")
c.searchTab:Click()
c.treeSearch:SetSel(2)
c.goalsTab:Click()
assert(c.treeSearch:GetSelValue()=="Exhaustive" and c.radiusSearch:GetSelValue()=="Balanced")
c.preset:SetSel(1)
c.loadPreset:Click()
assert(c.target2name.label=="Presence radius" and c.target2value.buf=="95")
local radius=build.calcsTab.mainOutput.PresenceRadiusMetres
c.target2mode:SetSel(2)
assert(math.abs(tonumber(c.target2value.buf)-radius*0.95)<1e-6)
c.target2value:SetText("4",true)
for i=1,7 do c.addTarget:Click() end
assert(c.targetPage.label=="2 / 2")
c.prevTargets:Click()
assert(c.target2value.buf=="4")
c.target2remove:Click()
assert(c.target2name.label~="Presence radius")
c.run:Click()
assert(build.simJob and build.simReport.treeSearch=="Exhaustive")
build.treeTab.controls.pathing:Click()
assert(not build.simJob and build.simReport.status=="cancelled")
build.treeTab.controls.optimize:Click()
assert(main.popups[1].controls.treeSearch:GetSelValue()=="Exhaustive")
main:ClosePopup()
print("Toolbar placement, presets, mode conversion, search cancellation and pagination passed")
