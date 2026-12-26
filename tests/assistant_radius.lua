-- Integration fixture: level 90 Knight snapshot with ten eligible sockets at depth 5.
-- Run from src. POB_RADIUS_BUILD can point to a copy of that snapshot.
dofile('HeadlessWrapper.lua')
local function read(path)
 local f=assert(io.open(path)) local s=f:read('*a') f:close() return s
end
local function update()
 build.configTab:BuildModList() build.buildFlag=true
 for i=1,5 do runCallback('OnFrame') assert(not launch.promptMsg,launch.promptMsg) end
end
loadBuildFromXML(read(os.getenv("POB_RADIUS_BUILD") or "Builds/my build.xml"),"Test")
update()



local function add(raw)
 local item=new("Item"):Item(raw)
 assert(item.jewelRadiusIndex)
 build.itemsTab:AddItem(item,true)
end
add("Rarity: Rare\nTrial Stone\nTime-Lost Diamond\nRadius: Small\n--------\n20% increased Effect of Notable Passive Skills in Radius\nSmall Passive Skills in Radius also grant 3% increased Armour")
add("Rarity: Unique\nFrom Nothing\nDiamond\nLimited to: 1\nRadius: Small\n--------\nPassives in radius of Chaos Inoculation can be Allocated without being connected to your tree")
update()
local stat
for _,v in ipairs(data.powerStatList) do if v.stat=="TotalEHP" then stat=v break end end
assert(stat)
local jewels=LoadModule("Modules/AssistantJewels")
local calc=build.calcsTab:GetMiscCalculator()
local function editable(_,n) return n and not n.ascendancyName and (n.type=="Normal" or n.type=="Notable") end
for _,mode in ipairs({"Fast","Balanced","Exhaustive"}) do
 local report={}
 local co=coroutine.create(function()
  local choices=jewels.placements(build,stat,"Owned",5,calc,{["Jewel 7960"]=true},mode,{},report,editable)
  local families={}
  for _,choice in ipairs(choices) do
   local j=choice.placement.info
   assert(j.slot~="Jewel 7960" and j.from~="Jewel 7960")
   if j.family then families[j.family]=true end
  end
  assert(families["From Nothing"] and families["Time-Lost"])
 end)
 repeat local ok,err=coroutine.resume(co) assert(ok,err) until coroutine.status(co)=="dead"
 local a=report.radiusSearch
 print(mode,a.tested,a.skipped,a.unallocated)
 assert(a.tested+a.skipped==18)
 assert(a.tested==({Fast=4,Balanced=10,Exhaustive=18})[mode])
end
