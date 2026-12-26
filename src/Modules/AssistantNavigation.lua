-- Shared command catalogue for the compact toolbar, More and Ctrl+K.
local nav={}
local function commands(build)
	local c,t=build.controls,build.treeTab
	local tc=t.controls
	local sim=LoadModule("Modules/AssistantSimulation")
	local list={}
	local function add(group,label,run,busy)
		list[#list+1]={group=group,label=label,run=run,busy=busy}
	end
	local function tree(fn)
		return function() build.viewMode="TREE" fn() end
	end
	local function objective()
		local stat=build.calcsTab.powerStat
		if stat and stat.stat then return stat end
		for _,s in ipairs(data.powerStatList) do if s.stat=="TotalEHP" then return s end end
	end
	add("Build","Import / export build    Ctrl+I",c.modeImport.onClick)
	add("Build","Notes    Ctrl+6",c.modeNotes.onClick)
	add("Build","Agent guide",c.agentGuide.onClick)
	add("Build","Review warnings",function() nav.warnings(build) end)
	add("Build","Save as...",c.saveAs.onClick)
	add("Build","Manage passive trees    Ctrl+M",tree(function() t:OpenSpecManagePopup() end))
	add("Build","Lock or unlock passives    Ctrl+click",tree(c.lockNodes.onClick),true)
	add("Build","Tree version",tree(function()
		local controls={}
		for i,v in ipairs(t.treeVersions) do
			controls[i]=new("ButtonControl"):ButtonControl(nil,{0,28+(i-1)*25,230,22},v.label,function()
				main:ClosePopup()
				if v.value~=build.spec.treeVersion then t:OpenVersionConvertPopup(v.value,true) end
			end)
		end
		controls.close=new("ButtonControl"):ButtonControl(nil,{0,34+#t.treeVersions*25,100,22},"Cancel",function() main:ClosePopup() end)
		main:OpenPopup(280,70+#t.treeVersions*25,"Tree version",controls,nil,nil,"close")
	end),true)
	add("Build","Reset tree...",tree(tc.reset.onClick),true)
	add("Sidebar","Restore hidden stats",function()
		wipeTable(build.sidebarState.hidden)
		build.modFlag=true
		build:RefreshStatList()
	end)
	add("Analyse","Check pathing",tree(tc.pathing.onClick),true)
	add("Analyse",t.viewer.showHeatMap and "Hide node power" or "Show node power",tree(function()
		tc.treeHeatMap.state=not t.viewer.showHeatMap
		tc.treeHeatMap.changeFunc(tc.treeHeatMap.state)
	end),true)
	add("Analyse","Power report",tree(function()
		t.viewer.showHeatMap=true
		tc.powerReportList.shown=true
	end),true)
	add("Analyse","Build diagnostics",tree(function() sim.diagnose(build,true,objective()) end),true)
	add("Analyse","Balance attributes",tree(function() sim.openAttributes(build) end),true)
	add("Analyse","Discover clusters",tree(function() sim.explore(build,objective(),nil,100,true) end),true)
	add("Analyse","Manage build locks",tree(function() sim.openLocks(build) end),true)
	add("Analyse","Optimise tree and jewels",tree(tc.optimize.onClick),true)
	for i,p in ipairs({"Tree","Skills","Items","Calcs","Config","Notes","Party","Compare"}) do
		add("Go to",p..(i<8 and "    Ctrl+"..i or ""),c["mode"..p].onClick)
	end
	return list
end

function nav.open(build,group)
	local all,rows,controls,page=commands(build),{},{},1
	local function refresh(text)
		page,rows=1,{}
		for _,cmd in ipairs(all) do
			if (not group or group==cmd.group) and cmd.label:lower():find(text:lower(),1,true) then
				rows[#rows+1]=cmd
			end
		end
	end
	refresh("")
	controls.search=new("EditControl"):EditControl(nil,{0,28,382,24},"","Find an action","%c",80,refresh)
	local function run(index)
		local cmd=rows[(page-1)*9+index]
		if not cmd or cmd.busy and (build.simJob or build.buildFlag or build.assistantTreeAnalysis or build.calcsTab.powerBuilder) then return end
		main:ClosePopup()
		local ok,err=pcall(cmd.run)
		if not ok then main:OpenMessagePopup("Action unavailable",tostring(err)) end
	end
	for i=1,9 do
		local function current() return rows[(page-1)*9+i] end
		local button=new("ButtonControl"):ButtonControl(nil,{0,59+(i-1)*26,382,24},
			function() local cmd=current() return cmd and cmd.label or "" end,function() run(i) end)
		button.shown=function() return current()~=nil end
		button.enabled=function() local cmd=current() return cmd and (not cmd.busy or not (build.simJob or build.buildFlag or build.assistantTreeAnalysis or build.calcsTab.powerBuilder)) end
		controls["action"..i]=button
	end
	controls.prev=new("ButtonControl"):ButtonControl(nil,{-154,302,74,22},"Prev",function() page=page-1 end)
	controls.prev.enabled=function() return page>1 end
	controls.next=new("ButtonControl"):ButtonControl(nil,{-70,302,74,22},"Next",function() page=page+1 end)
	controls.next.enabled=function() return page*9<#rows end
	controls.count=new("LabelControl"):LabelControl(nil,{25,305,0,15},function() return #rows==0 and "No matches" or page.." / "..math.ceil(#rows/9) end)
	controls.close=new("ButtonControl"):ButtonControl(nil,{139,302,104,22},"Close",function() main:ClosePopup() end)
	main:OpenPopup(414,338,group or "Commands    Ctrl+K",controls,"action1","search","close")
end

function nav.warnings(build)
	local controls={}
	local lines=build.controls.warnings.lines
	controls.text=new("EditControl"):EditControl(nil,{0,29,520,170},#lines>0 and table.concat(lines,"\n\n") or "No current warnings.",nil,"%Z",nil,nil,15)
	controls.text.readOnly=true
	local function action(i,label,fn)
		controls[i]=new("ButtonControl"):ButtonControl(nil,{(i-2.5)*130,214,124,23},label,function() main:ClosePopup() fn() end)
	end
	action(1,"Attributes",function() build.viewMode="TREE" LoadModule("Modules/AssistantSimulation").openAttributes(build) end)
	action(2,"Skills",build.controls.modeSkills.onClick)
	action(3,"Items",build.controls.modeItems.onClick)
	action(4,"Tree",build.controls.modeTree.onClick)
	controls.close=new("ButtonControl"):ButtonControl(nil,{0,247,100,22},"Close",function() main:ClosePopup() end)
	main:OpenPopup(550,282,"Build warnings",controls,nil,nil,"close")
end

-- Use the same alternate-spec calculator as the tree dropdown tooltip.
function nav.compare(build)
	local tab=build.treeTab
	if not tab or not tab.isComparing or build.buildFlag then return end
	local other=tab.specList[tab.activeCompareSpec]
	if not other or other==build.spec then return end
	local box=build.controls.statBox
	local calc,base=build.calcsTab:GetMiscCalculator()
	if not calc or not base then return end
	local cache=box.compareCache
	if not cache or cache.revision~=build.outputRevision or cache.other~=other or cache.spec~=build.spec then
		local ok,out=pcall(calc,{spec=other})
		cache={revision=build.outputRevision,other=other,spec=build.spec,out=ok and out or nil}
		box.compareCache=cache
	end
	local list=box.list
	local label="vs "..(other.title or "Default")
	table.insert(list,1,{height=16,x=5,align="LEFT",cache.out and ("^xD8B678Active tree "..label:sub(1,30)) or "^1Tree comparison unavailable"})
	if not cache.out then return end
	for i=#list,2,-1 do
		local line=list[i]
		local d=line.statData
		if d and line.actorName=="player" and line[2] then
			local a,b=base[d.stat],cache.out[d.stat]
			if d.childStat and type(a)=="table" and type(b)=="table" then a,b=a[d.childStat],b[d.childStat] end
			if type(a)=="number" and type(b)=="number" and a~=b and math.abs(a-b)>1e-7 and math.abs(a)+math.abs(b)<math.huge then
				local change=a-b
				local percent=d.compPercent and b~=0 and not d.mod and not d.pc
				local value=percent and change/math.abs(b)*100 or (d.pc or d.mod) and change*100 or change
				local suffix=percent and "%" or (d.pc or d.mod or (d.fmt or ""):find("%%",1,true)) and " pp" or ""
				local good=(change>0) ~= (d.lowerIsBetter == true)
				local delta=(good and "^x68D883" or "^xFF8888")..string.format(math.abs(value)<0.1 and "%+.2g" or "%+.1f",value)..suffix
				if DrawStringWidth(16,"VAR",StripEscapes(line[2].."  "..delta))<=103 then
					line[2]=line[2].."  "..delta
				else
					table.insert(list,i+1,{height=14,x=174,align="LEFT",delta})
				end
			end
		end
	end
end

return nav
