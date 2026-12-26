local gear={}

function gear.start(build,stat,inputs,interactive,metrics,parent)
	assert(not build.buildFlag and build.simJob==parent and not build.assistantTreeAnalysis,"Wait for the current calculation")
	assert(stat and stat.stat,"Choose a stat")
	local tab=build.itemsTab
	local candidates,work={},{}
	local function add(item,index,id)
		assert(item.base and item.type~="Jewel" and item.type~="Flask","Provide equipment text")
		candidates[#candidates+1]={item=item,index=index,id=id}
	end
	if inputs then
		assert(type(inputs)=="table" and #inputs>0 and #inputs<=40,"Provide 1 to 40 items")
		for i,input in ipairs(inputs) do
			assert(type(input.raw)=="string" and #input.raw<=16000,"Invalid item text")
			add(new("Item"):Item(input.raw),i)
		end
	else
		local equipped={}
		for _,slot in pairs(tab.slots) do equipped[slot.selItemId or 0]=true end
		for id,item in pairs(tab.items) do
			if not equipped[id] and item.base and item.type~="Jewel" and item.type~="Flask" then
				add(item,#candidates+1,id)
			end
		end
	end
	local locked=parent and parent.locks.slots or (build.spec.assistantLocks and build.spec.assistantLocks.slots) or {}
	for _,slot in ipairs(tab.orderedSlots) do
		local name=slot.slotName
		local paired=name:match("^Weapon 1") and name:gsub("^Weapon 1","Weapon 2")
		if not locked[name] and not (paired and locked[paired]) and not slot.nodeId and not slot.inactive and slot:IsShown() and not name:match("^Charm") then
			for _,c in ipairs(candidates) do
				if tab:IsItemValidForSlot(c.item,name) then
					work[#work+1]={candidate=c,slot=name,old=tab.items[slot.selItemId]}
				end
			end
		end
	end
	assert(#work>0,"No compatible equipment found. Copy an item or add spare equipment to this build.")
	local calc,base=build.calcsTab:GetMiscCalculator()
	local function value(out) return data.powerStatList.GetFromOutput(out,stat) end
	local r={gear=true,objective=stat.label,status="calculating",baseline=metrics(base),results={},
		outputRevision=build.outputRevision,total=#work,completed=0}
	r.baseline.Objective=value(base)
	local job={revision=build.outputRevision,spec=build.spec,interactive=interactive}
	job.co=coroutine.create(function()
		for i,entry in ipairs(work) do
			local c=entry.candidate
			local function evaluate(item)
				return calc({repSlotName=entry.slot,repItem=item},true,nil,false)
			end
			local output=evaluate(c.item)
			local stats,delta=metrics(output),{}
			stats.Objective=value(output)
			for key,v in pairs(stats) do if r.baseline[key] then delta[key]=v-r.baseline[key] end end
			local row={candidate=c.item.name,slot=entry.slot,previous=entry.old and entry.old.name,
				index=c.index,itemId=c.id,raw=c.item.raw,stats=stats,delta=delta,gain=delta.Objective,
				mods={},add={},remove={}}
			for j,line in ipairs(not parent and c.item.explicitModLines or {}) do
				local copy=new("Item"):Item(c.item.raw)
				if copy.explicitModLines[j] and copy.explicitModLines[j].line==line.line then
					table.remove(copy.explicitModLines,j)
					copy:BuildModList()
					local without=evaluate(copy)
					row.mods[#row.mods+1]={line=line.line,gain=stats.Objective-value(without)}
				end
				coroutine.yield()
			end
			table.sort(row.mods,function(a,b) return a.gain>b.gain end)
			r.results[i]=row
			r.completed=i
			coroutine.yield()
		end
		table.sort(r.results,function(a,b)
			if a.gain==b.gain then return (a.stats.TotalEHP or 0)>(b.stats.TotalEHP or 0) end
			return a.gain>b.gain
		end)
		r.status="complete"
	end)
	if parent then return job,r end
	build.simJob,build.simReport=job,r
	return r
end

function gear.open(build,start)
	local controls={}
	local options={}
	for _,stat in ipairs(data.powerStatList) do
		if stat.stat and not stat.ignoreForItems then options[#options+1]=stat end
	end
	controls.stat=new("DropDownControl"):DropDownControl(nil,{0,35,260,22},options)
	controls.stat.selIndex=1
	controls.help=new("LabelControl"):LabelControl(nil,{0,70,0,15},"Rank compatible slots by the selected stat.")
	local function run(copied)
		local inputs=copied and {{raw=Paste()}} or nil
		local ok,err=pcall(start,build,controls.stat:GetSelValue(),inputs,true)
		if ok then main:ClosePopup() else main:OpenMessagePopup("Compare gear",tostring(err)) end
	end
	controls.copied=new("ButtonControl"):ButtonControl(nil,{-85,98,158,22},"Use copied item",function() run(true) end)
	controls.owned=new("ButtonControl"):ButtonControl(nil,{85,98,158,22},"Scan spare gear",function() run(false) end)
	controls.close=new("ButtonControl"):ButtonControl(nil,{0,135,90,22},"Cancel",function() main:ClosePopup() end)
	main:OpenPopup(390,175,"Compare gear",controls,nil,nil,"close")
end
return gear
