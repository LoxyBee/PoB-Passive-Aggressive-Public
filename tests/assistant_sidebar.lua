dofile("HeadlessWrapper.lua")
newBuild()
for i=1,5 do runCallback("OnFrame") assert(not launch.promptMsg,launch.promptMsg) end
local box=build.controls.statBox
local function findSection(key)
 for _,line in ipairs(box.list) do if line.section==key then return line end end
end
local function check()
 local n=#box.list
 local before=build:SaveDB("test")
 local warn=table.concat(build.controls.warnings.lines)
 local keys={}
 for _,line in ipairs(box.list) do if line.section then keys[#keys+1]=line.section end end
 assert(#keys>=4)
 for _,key in ipairs(keys) do
  box.hoveredLine={line=assert(findSection(key))}
  box:OnKeyDown("LEFTBUTTON")
  build:RefreshStatList()
  assert(#box.list<n and box.collapsed[key])
  assert(warn==table.concat(build.controls.warnings.lines))
  box.onClick({line=assert(findSection(key))})
  assert(#box.list==n)
 end
 local oldKey=IsKeyDown
 IsKeyDown=function(k) return k=="SHIFT" or oldKey(k) end
 local oldHeight=box.height
 box.height=130
 box:Draw(main.viewPort)
 local bar=box.controls.scrollBar
 bar:SetOffset(bar.offsetMax)
 local maximum=bar.offset
 box.onClick({line=findSection(keys[1])})
 box:Draw(main.viewPort)
 assert(#box.list<=#keys+3 and bar.offset<maximum and bar.offset<=bar.offsetMax)
 box.onClick({line=findSection(keys[1])})
 IsKeyDown=oldKey
 box.height=oldHeight
 assert(#box.list==n and before==build:SaveDB("test"))
 print("Sidebar passed",n,table.concat(keys,", "))
end
check()

local function row(key)
 for _,v in ipairs(build.controls.statBox.list) do if v.statData and v.statData.stat==key then return v end end
end
local function action(key,name)
 local control=build.controls.statBox
 control.hoveredLine={line=assert(row(key),key)}
 control:OnKeyDown("RIGHTBUTTON")
 local entry=assert(main.popups[1].controls[name],name)
 assert(entry:IsEnabled())
 entry:Click()
end
action("Life","pin")
action("Str","pin")
action("Str","up")
assert(box.list[2]==row("Str") and box.list[3]==row("Life"))
action("Dex","hide")
assert(not row("Dex"))
box.onClick({line=findSection("player/Attributes")})
assert(row("Str") and not row("Int"))
local saved=build:SaveDB("test")
build.modFlag=false
loadBuildFromXML(saved,"Sidebar")
for i=1,5 do runCallback("OnFrame") assert(not launch.promptMsg,launch.promptMsg) end
box=build.controls.statBox
assert(box.list[2]==row("Str") and box.list[3]==row("Life"))
assert(not row("Dex") and not row("Int"))
box.onClick({line=findSection("player/Attributes")})
assert(row("Int") and not row("Dex"))
action("Life","restore")
assert(row("Dex"))
action("Str","target")
local menu=main.popups[1].controls
assert(menu.target2name.label=="Strength")
menu.cancel:Click()
local nav=LoadModule("Modules/AssistantNavigation")
nav.open(build)
local palette=main.popups[1].controls
palette.search:SetText("notes",true)
palette.action1:Click()
assert(build.viewMode=="NOTES")
build.viewMode="TREE"
build.controls.warnings.lines={"Test issue"}
build.controls.warnings:OnKeyDown("LEFTBUTTON")
assert(main.popups[1].controls.text.buf=="Test issue")
main.popups[1].controls.close:Click()
print("Pin order, hide, restore, XML, targets, commands and warnings passed")
