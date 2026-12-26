-- Run from src using the headless runtime.
dofile("HeadlessWrapper.lua")
newBuild()
for i=1,5 do runCallback("OnFrame") end
build.spec:AllocNode(build.spec.nodes[31683])
local tab=build.itemsTab
local item=new("Item"):Item([[Rarity: Unique
Heroic Tragedy
Timeless Jewel
Limited to: 1 Historic
Radius: Very Large
--------
Remembrancing 4050 songworthy deeds by the line of Olroth
Passives in radius are Conquered by the Kalguur
Historic]])
tab:AddItem(item,true)
tab.slots["Jewel 31683"]:SetSelItemId(item.id)
tab:PopulateSlots()
print(item.jewelData.conqueredBy.conqueror.type,item.jewelRadiusLabel)
local tree=build.spec.tree
local viewer=tab.socketViewer
local original=viewer.DrawImageRotated
local rings=0
function viewer:DrawImageRotated(handle,...)
 if handle==self.jewelShadedOuterRing then rings=rings+1 end
 return original(self,handle,...)
end
local lookup=tree.GetAssetByName
function tree:GetAssetByName(name,...)
 if name:find("kalguuranjewelcircle") then return nil end
 return lookup(self,name,...)
end
LoadModule("Modules/ItemSlotHelper").DrawViewer(tab,31683,0,0,250,250)
assert(rings>0,"Missing fallback ring")
print("Heroic Tragedy preview passed")
