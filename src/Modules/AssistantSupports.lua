local supports={}

local function finite(value)
	return type(value)=="number" and math.abs(value)<math.huge
end

local function clean(stats)
	for k,v in pairs(stats) do if not finite(v) then stats[k]=nil end end
	return stats
end

local function instance(tab,id)
	local gem=tab.build.data.gems[id]
	return {gemId=id,gemData=gem,nameSpec=gem.name,skillId=gem.grantedEffectId,
		level=tab:ProcessGemLevel(gem),quality=0,count=1,enabled=true,
		enableGlobal1=true,enableGlobal2=true,corruptLevel=0}
end

local function valid(list)
	local ids,families={},{}
	for _,gem in ipairs(list) do
		local effect=gem.gemData and gem.gemData.grantedEffect
		if gem.enabled and effect and effect.support then
			if ids[effect] then return false end
			ids[effect]=true
			for _,family in ipairs(effect.gemFamily or {}) do
				if families[family] then return false end
				families[family]=true
			end
		end
	end
	return true
end

local function better(a,b)
	if a.gap~=b.gap then return a.gap<b.gap end
	if a.score and b.score and a.score~=b.score then return a.score>b.score end
	if a.gain~=b.gain then return a.gain>b.gain end
	return a.key<b.key
end

function supports.start(build,stat,index,limit,interactive,metrics,parent)
	assert(not build.buildFlag and build.simJob==parent and not build.assistantTreeAnalysis,"Wait for the current calculation")
	local tab=build.skillsTab
	index=index and index>0 and index or build.mainSocketGroup
	assert(not (build.spec.assistantLocks and build.spec.assistantLocks.groups[index]),"Skill group locked in Power Report.")
	local group=tab.socketGroupList[index]
	assert(group and group.enabled and not group.source and group.displaySkillList and group.displaySkillList[1],
		"Select an enabled skill group with an active gem.")
	stat=stat or {stat="FullDPS",label="Full DPS"}
	limit=math.min(6,math.max(0,math.floor(limit or 4)))
	local slots,used,choices={},{},{}
	for _,other in ipairs(tab.socketGroupList) do
		for i,gem in ipairs(other.gemList) do
			local effect=gem.gemData and gem.gemData.grantedEffect
			if effect and effect.support and gem.enabled then
				if other==group then slots[#slots+1]=i
				elseif other.enabled and effect.isLineage then used[gem.gemId]=true end
			end
		end
	end
	if #slots==0 then slots[1]=#group.gemList+1 end
	for id,gem in pairs(build.data.gems) do
		local e=gem.grantedEffect
		if e.support and not (e.fromItem or e.fromTree or e.legacy or used[id]) then
			for _,skill in ipairs(group.displaySkillList) do
				if calcLib.canGrantedEffectSupportActiveSkill(e,skill) then
					choices[#choices+1]=id
					break
				end
			end
		end
	end
	table.sort(choices)
	local calc,base=build.calcsTab:GetMiscCalculator()
	local function score(out) return data.powerStatList.GetFromOutput(out,stat) end
	local r={supports=true,group=index,objective=stat.label,status="calculating",baseline=clean(metrics(base)),
		results={},completed=0,total=#slots*#choices,outputRevision=build.outputRevision}
	r.baseline.Objective=score(base)
	assert(finite(r.baseline.Objective),"The current objective has no finite value.")
	local job={revision=build.outputRevision,spec=build.spec,interactive=interactive}
	job.co=coroutine.create(function()
		local best,seen={},{}
		local function test(changes)
			r.completed=r.completed+1
			local original=group.gemList
			local list=copyTable(original,true)
			local key={}
			for _,change in ipairs(changes) do
				list[change.slot]=instance(tab,change.id)
				key[#key+1]=change.id
			end
			if not valid(list) then return end
			table.sort(key)
			local signature=changes[1].slot.."/"..(#changes==2 and changes[2].slot or "")..table.concat(key,"|")
			if seen[signature] then return end
			seen[signature]=true
			group.gemList=list
			local ok,out=pcall(calc,nil,true,nil,false)
			group.gemList=original
			if not ok or not finite(score(out)) then
				r.errors=r.errors or {}
				table.insert(r.errors,{error=ok and "Invalid objective" or tostring(out),changes=changes})
				coroutine.yield()
				return
			end
			local stats,delta=clean(metrics(out)),{}
			stats.Objective=score(out)
			for k,v in pairs(stats) do if r.baseline[k] then delta[k]=v-r.baseline[k] end end
			local row={changes=changes,key=signature,stats=stats,delta=delta,gain=delta.Objective,add={},remove={}}
			if parent and parent.gap then row.gap=parent.gap(stats) end
			if (parent and parent.improves(row) or not parent and row.gain>0) or (row.gap and row.gap<parent.gap(r.baseline)) then table.insert(r.results,row) end
			coroutine.yield()
			return row
		end
		for i,slot in ipairs(slots) do
			best[i]={}
			local old=group.gemList[slot]
			for _,id in ipairs(choices) do
				if old and old.gemId==id then r.completed=r.completed+1
				else
					local row=test({{slot=slot,id=id,name=build.data.gems[id].name,previous=old and old.nameSpec}})
					if row then table.insert(best[i],row) end
				end
			end
			table.sort(best[i],better)
			while #best[i]>limit do table.remove(best[i]) end
			for j=1,i-1 do r.total=r.total+#best[j]*#best[i] end
		end
		for i,rows in ipairs(best) do
			for j=1,i-1 do
				for _,a in ipairs(best[j]) do
					for _,b in ipairs(rows) do test({a.changes[1],b.changes[1]}) end
				end
			end
		end
		table.sort(r.results,better)
		while #r.results>30 do table.remove(r.results) end
		r.status="complete"
	end)
	if parent then return job,r end
	build.simJob,build.simReport=job,r
	return r
end

function supports.withChanges(build,index,changes,calculate)
	local tab=build.skillsTab
	local group=tab.socketGroupList[index]
	local original=group.gemList
	local list=copyTable(original,true)
	for _,change in ipairs(changes) do list[change.slot]=instance(tab,change.id) end
	group.gemList=list
	local ok,out=pcall(calculate)
	group.gemList=original
	if not ok then error(out) end
	return out
end

function supports.apply(build,r,row,deferUndo)
	local tab=build.skillsTab
	local group=tab.socketGroupList[r.group]
	local old=group.gemList
	local list=copyTable(old,true)
	for _,change in ipairs(row.changes) do list[change.slot]=instance(tab,change.id) end
	group.gemList=list
	local ok,err=pcall(tab.ProcessSocketGroup,tab,group)
	if not ok then group.gemList=old error(err) end
	if tab.displayGroup==group then tab:SetDisplayGroup(group) end
	if not deferUndo then tab:AddUndoState() end
	tab.modFlag,build.buildFlag=true,true
end
return supports
