dofile("HeadlessWrapper.lua")
newBuild()
for i=1,5 do runCallback("OnFrame") assert(not launch.promptMsg,launch.promptMsg) end
local targets=LoadModule("Modules/AssistantTargets")
local base={Objective=1000,TotalEHP=1000,Life=100,Armour=200,Mana=40,Dex=30,Str=10}
local r={baseline=base,limits={},targetStat="TotalEHP"}
r.targetKeys=targets.resolve(base,r.limits,{
	{key="Life",mode="Maximise",weight=75},
	{key="Armour",mode="Prefer",value=120,percent=true,weight=25},
	{key="Mana",mode="Minimise",weight=20},
	{key="Dex",mode="Maintain"},
	{key="Str",mode="Maximum",value=15},
},r)
assert(r.weighted and r.limits.Dex==30 and r.ceilings.Str==15)
local row={gain=-50,stats={Life=110,Armour=200,Mana=40,Dex=30,Str=10}}
assert(math.abs(targets.score(r,row)-0.025)<1e-9)
row.stats.Mana=20
assert(math.abs(targets.score(r,row)-0.125)<1e-9)
row.stats.Armour=240
local capped=targets.score(r,row)
row.stats.Armour=400
assert(capped>0.125 and targets.score(r,row)==capped)
assert(not pcall(targets.resolve,base,{},{{key="Life",mode="Maximise",weight=0}},{}))
assert(not pcall(targets.resolve,base,{Life=120},{{key="Life",mode="Maximum",value=90}},{}))
local before=build:SaveDB("test")
build.treeTab.controls.optimize:Click()
local menu=main.popups[1].controls
menu.help:Click()
local help=main.popups[1].controls
assert(help.body.readOnly and help.body.buf:find("Save as new tree",1,true))
help.close:Click()
assert(main.popups[1].controls==menu and before==build:SaveDB("test"))
menu.guide:Click()
main.popups[1].controls.close:Click()
menu.preset:SetSel(3)
menu.loadPreset:Click()
menu.target1goal:SetSel(4)
assert(menu.target1weight.shown and not menu.target1value.shown)
menu.target1weight:SetText("45",true)
menu.target1goal:SetSel(6)
assert(menu.target1weight.buf=="45" and menu.target1value.shown)
menu.searchTab:Click()
menu.diagnose:Click()
local sim=LoadModule("Modules/AssistantSimulation")
while build.simJob do sim.step(build) end
assert(build.simReport.status=="complete",build.simReport.error)
assert(main.popups[1].controls.body.readOnly)
main:ClosePopup()
assert(before==build:SaveDB("test"))
print("Weighted objectives, guide, editor and diagnostic isolation passed")
