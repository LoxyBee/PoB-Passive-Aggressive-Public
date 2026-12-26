-- Run from src in a fresh headless process.
dofile("HeadlessWrapper.lua")
newBuild()
local function frames()
	for i=1,5 do runCallback("OnFrame") assert(not launch.promptMsg,launch.promptMsg) end
end
frames()
local sim=LoadModule("Modules/AssistantSimulation")
local spec=build.spec
for _,id in ipairs({1140,38143,6772,50469}) do
	if not spec.allocNodes[id] then spec:AllocNode(spec.nodes[id]) end
end
for id,n in pairs(spec.allocNodes) do
	if n.isAttribute then spec:SwitchAttributeNode(id,spec:GetAttributeIndexForNodeId(id,"Strength")) end
end
spec:BuildAllDependsAndPaths()
build.buildFlag=true
frames()
sim.toggleNodeLock(build,spec.nodes[1140])
frames()
local before=build:SaveDB("attrs")
local function scan(key,limits)
	local r=sim.balanceAttributes(build,key,limits,false)
	while build.simJob do sim.step(build) end
	assert(r.status=="complete",r.error)
	assert(require("dkjson").encode(r))
	assert(build:SaveDB("attrs")==before)
	return r,r.results[1]
end
local same,none=scan("Str")
assert(not none and same.message:find("Already"))
local blocked,empty=scan("Int",{Dex=99999})
assert(not empty and blocked.message:find("No tested"))
for _,key in ipairs({"Dex","Int"}) do
	local r,row=scan(key,{Str=same.baseline.Str-10})
	assert(row and #row.attributes==2 and row.stats[key]>r.baseline[key])
	assert(row.stats.Str>=same.baseline.Str-10 and row.stats.AttributeMargin>=0)
	for _,edit in ipairs(row.attributes) do assert(edit.id~=1140) end
	sim.apply(build,r,row)
	frames()
	assert(build.calcsTab.mainOutput[key]==row.stats[key])
	assert(sim.undoWhole(build))
	frames()
	assert(build:SaveDB("attrs")==before)
end
build.treeTab.controls.optimize:Click()
main.popups[1].controls.searchTab:Click()
main.popups[1].controls.diagnose:Click()
while build.simJob do sim.step(build) end
main.popups[1].controls.attributes:Click()
local popup=main.popups[1].controls
popup.surplus:SetSel(2)
popup.preview:Click()
while build.simJob do sim.step(build) end
assert(build.simReport.attributeKey=="Dex")
assert(#main.popups[1].controls.stats.list>0)
main.popups[1].controls.detailTab:Click()
assert(main.popups[1].controls.details.buf:find("Dexterity"))
assert(build:SaveDB("attrs")==before)
print("Attribute balancing, locks, infeasible minima, Analyse, Apply and Undo passed")
main:ClosePopup()
local attrs=LoadModule("Modules/AssistantAttributes")
local mom={sharedMindOverMatter=100}
assert(attrs.preference(mom,"TotalEHP","Auto")=="Int")
assert(attrs.preference(mom,"Life","Auto")=="Str")
assert(attrs.preference(mom,"Dex","Auto")=="Dex")
assert(attrs.preference(mom,"Life","Int")=="Int")
assert(attrs.preference({sharedMindOverMatter=0},"PhysicalMaximumHitTaken","Auto")=="Str")
local function optimise(stat,mode,whole)
	local selected
	for _,v in ipairs(data.powerStatList) do if v.stat==stat then selected=v break end end
	local r=sim.start(build,nil,false,assert(selected),{ehpPercent=0,jewelMode="Off",attributeMode=mode,
		targets={{key="Str",value=same.baseline.Str-10}}},1,whole)
	while build.simJob do sim.step(build) end
	assert(r.status=="complete",r.error)
	assert(before==build:SaveDB("attrs"))
	for _,row in ipairs(r.results) do
		assert(row.stats.Str>=same.baseline.Str-10)
		for _,edit in ipairs(row.attributes or {}) do assert(edit.id~=1140) end
		if #row.add+#row.remove==0 and not row.equipment and not row.changes then return r,row end
	end
	return r
end
for _,whole in ipairs({false,true}) do
	local r,row=optimise("Mana",nil,whole)
	assert(r.attributeMode=="Auto" and row and row.surplus=="Int")
	assert(#row.attributes==2 and row.stats.Mana>r.baseline.Mana)
	sim.apply(build,r,row)
	frames()
	assert(build.calcsTab.mainOutput.Int==row.stats.Int)
	assert(sim.undoWhole(build))
	frames()
	assert(build:SaveDB("attrs")==before)
end
local _,dex=optimise("Dex","Dex",false)
assert(dex and dex.surplus=="Dex")
local _,repair=optimise("Mana","Repair",false)
assert(not repair)
print("Integrated attribute scoring, floors, locks, tree and whole-build Apply and Undo passed")
