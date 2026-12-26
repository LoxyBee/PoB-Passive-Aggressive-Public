-- Run from src with the PoB headless runtime in a fresh process.
-- Read the test mode before PoB processes its command line.
local multi=arg and arg[1]=="multi"
if multi then arg[1]=nil end
dofile("HeadlessWrapper.lua")
newBuild()
local function frames()
	for i=1,5 do
		runCallback("OnFrame")
		assert(not launch.promptMsg,launch.promptMsg)
	end
end
frames()
local sim=LoadModule("Modules/AssistantSimulation")
local ops=LoadModule("Modules/AssistantOperations")
local function gem(name)
	for k,v in pairs(build.data.gems) do
		if v.name==name and not v.grantedEffect.legacy then
			return {id=k,level=name=="Spark" and 10 or 1}
		end
	end
	error(name)
end
ops.apply(build,{op="set_skill_group",gems={gem("Spark"),gem("Pierce I")}})
-- Set arg[1] to "multi" to exercise both expansion stages.
if multi then
	ops.apply(build,{op="set_skill_group",main=false,gems={gem("Arc")}})
	build.itemsTab:AddItem(new("Item"):Item("Rarity: Rare\nOther Ring\nIron Ring\n--------\n25% increased Lightning Damage"),true)
end
-- The level-one fixture uses level-ten spells. Meet their requirements
-- so the default attribute check can evaluate equipment and supports.
build.configTab.input.customMods="+150 to all Attributes"
build.configTab:BuildModList()
build.spec:AllocNode(build.spec.nodes[31683])
local item=new("Item"):Item("Rarity: Rare\nTest Ring\nIron Ring\n--------\n30% increased Lightning Damage")
assert(item.base)
build.itemsTab:AddItem(item,true)
build.itemsTab:AddItem(new("Item"):Item("Rarity: Rare\nTest Stone\nEmerald\n--------\n15% increased Lightning Damage"),true)
build.buildFlag=true frames()
local stat
for _,v in ipairs(data.powerStatList) do
	if v.stat=="FullDPS" then stat=v break end
end
local before=build:SaveDB("test")
local function scan(settings)
	settings.jewelMode='Owned'
	local report=sim.start(build,nil,false,assert(stat),settings,4,true)
	while build.simJob do sim.step(build) end
	assert(report.status=="complete",report.error)
	assert(before==build:SaveDB("test"))
	assert(require("dkjson").encode(report))
	return report
end
if not multi then
	local slots={"Ring 1","Ring 2","Ring 3"}
	for name,slot in pairs(build.itemsTab.slots) do
		if slot.nodeId then table.insert(slots,name) end
	end
	local locked=scan({ehpPercent=0,locks={slots=slots,groups={1}}})
	assert(locked.pool.gear==0 and locked.pool.supports==0 and locked.pool.jewels==0)
	assert(#scan({minDps=99999999}).results==0)
end
local r=scan({ehpPercent=0})
local a=assert(r.results[1])
assert(a.changes and a.jewel and a.equipment and #a.add==0)
if multi then
	assert(a.extraEquipment and a.otherSkill and a.otherSkill.group==2)
	assert(a.equipment.id~=a.extraEquipment.id and a.equipment.slot~=a.extraEquipment.slot)
else
	for _,plan in ipairs(r.results) do assert(not plan.extraEquipment and not plan.otherSkill) end
end
assert(not pcall(sim.saveTree,build,r,a,"Mixed plan"))
assert(#build.treeTab.specList==1 and before==build:SaveDB("test"))
sim.apply(build,r,a)
frames()
local _,out=build.calcsTab:GetMiscCalculator()
print("actual",data.powerStatList.GetFromOutput(out,stat),"expected",a.stats.Objective)
assert(math.abs(data.powerStatList.GetFromOutput(out,stat)-a.stats.Objective)<0.0001)
assert(not pcall(sim.apply,build,r,a))
assert(sim.undoWhole(build),"undo failed")
frames()
assert(before==build:SaveDB("test"),"undo changed build")
assert(not sim.undoWhole(build))
local retry=scan({ehpPercent=0})
local row=retry.results[1]
row.stats.Objective=row.stats.Objective+10
local ok,err=pcall(sim.apply,build,retry,row)
assert(not ok and tostring(err):match("Objective"),tostring(err))
frames()
assert(before==build:SaveDB("test"),"rollback changed build")
print("Undo and rollback passed")

if not multi then
	local tree=sim.start(build,nil,true,stat,{ehpPercent=0,jewelMode="Owned"},4,false)
	while build.simJob do sim.step(build) end
	assert(tree.status=="complete",tree.error)
	local preview=main.popups[1].controls
	preview.compare:Click()
	local dashboard=main.popups[1].controls
	dashboard.sort3:Click()
	dashboard["pin"..math.min(2,#tree.results)]:Click()
	assert(dashboard.pin1.label=="Unpin")
	local pinned=dashboard["1:1"].label:sub(2)
	dashboard.open1:Click()
	assert(preview.title.label:find("Option "..pinned.." of ",1,true))
	preview.compare:Click()
	dashboard=main.popups[1].controls
	dashboard.pin1:Click()
	dashboard.open1:Click()
	preview.next:Click()
	local title=preview.title.label
	preview.close:Click()
	build.treeTab.controls.optimize:Click()
	main.popups[1].controls.history:Click()
	main.popups[1].controls[1]:Click()
	assert(main.popups[1].controls.title.label==title)
	main.popups[1].controls.close:Click()
	local owned
	for _,choice in ipairs(tree.results) do
		if choice.jewel then
			assert(choice.jewel.itemId~=choice.jewel.previousId)
			owned=choice
			if #choice.add>0 then break end
		end
	end
	assert(owned and owned.jewel.mode=="Owned")
	owned.jewel.mode="Theoretical"
	assert(not pcall(sim.apply,build,tree,owned))
	owned.jewel.mode="Owned"
	sim.apply(build,tree,owned)
	frames()
	assert(build.itemsTab.slots[owned.jewel.slot].selItemId==owned.jewel.itemId)
	assert(sim.undoWhole(build))
	frames()
	assert(before==build:SaveDB("test"),"tree and jewel undo changed build")
	-- Reuse the measured stats with an identical, generated Emerald.
	tree.outputRevision=build.outputRevision
	owned.jewel.mode="Realistic"
	owned.jewel.itemId=nil
	owned.jewel.raw="Rarity: Rare\nPlanned Stone\nEmerald\n--------\n15% increased Lightning Damage"
	assert(not pcall(sim.apply,build,tree,owned))
	sim.apply(build,tree,owned,true)
	frames()
	local id=build.itemsTab.slots[owned.jewel.slot].selItemId
	assert(build.itemsTab.items[id].title=="Planned Stone")
	assert(sim.undoWhole(build))
	frames()
	assert(before==build:SaveDB("test"),"planned jewel undo changed build")
	print("Owned and planned jewel apply, opt-in and undo passed")
	tree.outputRevision=build.outputRevision
	local original=build.spec
	local slot=owned.jewel.slot
	local previous=build.itemsTab.slots[slot].selItemId or 0
	assert(not pcall(sim.saveTree,build,tree,owned,"Default"))
	local expected=owned.stats.TotalEHP
	owned.stats.TotalEHP=-1
	assert(not pcall(sim.saveTree,build,tree,owned,"Invalid plan"))
	frames()
	assert(build.spec==original and #build.treeTab.specList==1 and before==build:SaveDB("test"))
	owned.stats.TotalEHP=expected
	tree.outputRevision=build.outputRevision
	original.assistantLocks={nodes={},slots={},groups={}}
	original.optimizerSettings={targets={{key="Life"}}}
	local newTree=sim.saveTree(build,tree,owned,"Jewel test")
	newTree.assistantLocks.nodes[31683]=true
	newTree.optimizerSettings.targets[1].key="Mana"
	assert(not original.assistantLocks.nodes[31683] and original.optimizerSettings.targets[1].key=="Life")
	frames()
	assert(build.spec==newTree and newTree~=original)
	local planned=build.itemsTab.slots[slot].selItemId
	assert(build.itemsTab.items[planned].title=="Planned Stone")
	local xml=build:SaveDB("test")
	build.modFlag,build.treeTab.modFlag,build.itemsTab.modFlag=false,false,false
	loadBuildFromXML(xml,"Tree test")
	frames()
	assert(build.spec.title=="Jewel test" and #build.treeTab.specList==2)
	for _,index in ipairs({1,2}) do
		build.treeTab:SetActiveSpec(index)
		frames()
		assert((build.itemsTab.slots[slot].selItemId or 0)==(index==1 and previous or planned))
	end
	print("Additional tree rollback, planned jewel and reload passed")
end
