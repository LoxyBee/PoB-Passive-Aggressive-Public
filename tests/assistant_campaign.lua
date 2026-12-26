dofile("HeadlessWrapper.lua")
newBuild()
local function reload(xml)
	loadBuildFromXML(xml, "campaign")
	for i=1,3 do runCallback("OnFrame") assert(not launch.promptMsg,launch.promptMsg) end
end
local empty = build:SaveDB("campaign")
reload(empty)
assert(not build.spec.allocNodes[34570], "New save received free rewards")
local old = empty:gsub(' campaignNodes="1"', ''):gsub('<Spec ', '<Spec optimizerLocks="1" ',1)
reload(old)
assert(build.spec.allocNodes[34570], "Legacy defaults missing")
local points = build.spec:CountAllocNodes()
reload(build:SaveDB("campaign"))
assert(build.spec.allocNodes[34570] and build.spec:CountAllocNodes()==points)
local excluded, count = old:gsub('(<ConfigSet [^>]*>)','%1<Input name="questAct 1ClearfellBeira" boolean="false"/>',1)
assert(count==1)
reload(excluded)
assert(not build.spec.allocNodes[34570], "Exclusion lost")
local option = build.spec.tree.nodes[64768].options[2]
build.importTab:ImportPassiveTreeAndJewels({name="test",class="Ranger",league="Test",level=75,
	passives={hashes={64768},skill_overrides={["64768"]={name=option.dn, stats=option.sd}}}})
assert(build.spec.hashOverrides[64768].variantEffectId==option.effectId, "Wrong campaign choice")
reload(build:SaveDB("campaign"))
assert(build.spec.hashOverrides[64768].variantEffectId==option.effectId and not build.spec.allocNodes[34570])
print("Campaign migration and variant import passed")

