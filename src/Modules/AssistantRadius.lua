-- Rank radius opportunities before running full build calculations.
local limits={Fast=2,Balanced=5,Exhaustive=math.huge}
local function kind(item)
	if not (item and item.jewelRadiusIndex and item.base) then return end
	if item.jewelData and item.jewelData.fromNothingKeystone then return "From Nothing" end
	if item.base.subType=="Radius" and item.rarity~="UNIQUE" and item.rarity~="RELIC" then return "Time-Lost" end
end

local function special(build,sockets,pool,mode,search,scores,report,calc,stat,generate,tier,editable)
	local spec,tab=build.spec,build.itemsTab
	local cap=assert(limits[search],"Unknown radius search")
	local stats={mode=search,tested=0,skipped=0,details={},unallocated=0}
	report.radiusSearch=stats
	local choices={}
	local function rank(item,source)
		local list={}
		local remote={}
		if kind(item)=="From Nothing" then
			for name in pairs(item.jewelData.fromNothingKeystones) do
				local k=spec.tree.keystoneMap[name]
				for id in pairs(k and k.nodesInRadius and k.nodesInRadius[item.jewelRadiusIndex] or {}) do
					local n=spec.nodes[id]
					if editable(build,n) and not n.isMultipleChoiceVariant then remote[id]=true end
				end
			end
		end
		for _,s in ipairs(sockets) do
			if s~=source and item~=s.old and tab:IsItemValidForSlot(item,s.name)
				and (not source or not s.old or tab:IsItemValidForSlot(s.old,source.name)) then
				local area=kind(item)=="From Nothing" and remote or (s.node.nodesInRadius or {})[spec:GetJewelRadiusIndex(item)] or {}
				local value=0
				for id in pairs(area) do
					local n=spec.nodes[id]
					if n and (n.type=="Normal" or n.type=="Notable") then
						local power=scores[n]
						local useful=power and (power.recovery or (power.utility or 0)>0 or (n.alloc and -1 or 1)*power.singleStat>0)
						if n.alloc or s.added[n] then
							value=value+(n.type=="Notable" and 3 or 1)+(useful and 2 or 0)
						elseif useful then value=value+1/math.max(1,#(n.path or {})) end
					end
				end
				if kind(item)=="From Nothing" then value=next(remote) and 1 or 0 end
				list[#list+1]={s=s,area=area,priority=value>0 and (value+(s.old and 0 or 0.25))/(1+#s.path) or 0}
			end
		end
		table.sort(list,function(a,b)
			if a.priority==b.priority then return a.s.node.id<b.s.node.id end
			return a.priority>b.priority
		end)
		return list
	end
	if tier then
		local base="Time-Lost Diamond"
		local blank=new("Item"):Item("Rarity: Rare\nPlanned Stone\n"..base.."\nRadius: Small\n--------\n")
		local ref=rank(blank)[1]
		if ref then
			local s=ref.s
			for _,item in ipairs(generate(base,tier,function(candidate)
				local out=calc({addNodes=s.added,jewelSlots={[s.name]=candidate}},true,nil,false)
				return data.powerStatList.GetFromOutput(out,stat), (out.EnergyShieldRegenRecovery or 0)+(out.LifeRegenRecovery or 0)
			end,true)) do
				pool[#pool+1]={item=item,hypothetical=true}
			end
		end
	end
	for _,candidate in ipairs(pool) do
		local item,src=candidate.item,candidate.source
		local family=kind(item)
		if family then
			for i,entry in ipairs(rank(item,src)) do
				local s=entry.s
				if i>cap or (cap<math.huge and entry.priority==0) then
					stats.skipped=stats.skipped+1
					stats.details[#stats.details+1]=family.." "..s.name.." | "..(entry.priority==0 and "No relevant passives" or "Lower coverage or higher travel cost")
				else
					local slots={[s.name]=item}
					if src then slots[src.name]=s.old or false end
					local info={slot=s.name,id=s.node.id,from=src and src.name,previous=s.old and s.old.name,
						previousId=s.old and s.old.id or 0,name=item.name,raw=item.raw,mode=candidate.hypothetical and mode or "Owned",
						itemId=item.id,family=family,travel=#s.path}
					local p={slots=slots,key=s.name.."/"..(src and src.name or item.id or item.raw),info=info,
						free=family=="From Nothing" and entry.area or nil}
					local function trial(path,added)
						local out=calc({addNodes=added,jewelSlots=slots},true,nil,false)
						coroutine.yield()
						local gap=0
						for key,floor in pairs(report.limits or {}) do
							if floor>0 and type(out[key])=="number" then
								gap=gap+math.max(0,1-out[key]/floor)
							end
						end
						return {path=path,placement=p,score=data.powerStatList.GetFromOutput(out,stat),gap=gap}
					end
					local plain=trial(s.path,s.added)
					choices[#choices+1]=plain
					stats.tested=stats.tested+1
					if #s.path>0 then stats.unallocated=stats.unallocated+1 end
					local extra={}
					for id in pairs(entry.area) do
						local n=spec.nodes[id]
						if editable(build,n) and not n.alloc and not n.isMultipleChoiceVariant and not n.isAttribute and not s.added[n] then
							local path=p.free and {n} or (n.path and #n.path<=2 and spec:GetAllocationPath(n,0))
							if path and (p.free or #path<=2) then
								local add,route={},{}
								for k in pairs(s.added) do add[k]=true end
								for _,v in ipairs(s.path) do route[#route+1]=v end
								local valid=true
								for _,v in ipairs(path) do
									if not editable(build,v) or v.isMultipleChoiceVariant then valid=false break end
									if not add[v] then add[v]=true route[#route+1]=v end
								end
								if valid then
									local row=trial(route,add)
									if row.score>plain.score or (scores[n] and scores[n].recovery) then extra[#extra+1]=row end
								end
							end
						end
					end
					table.sort(extra,function(a,b) return a.score>b.score end)
					for j=1,math.min(search=="Fast" and 1 or 3,#extra) do choices[#choices+1]=extra[j] end
				end
			end
		end
	end
	table.sort(choices,function(a,b)
		if a.gap~=b.gap then return a.gap<b.gap end
		-- Test direct swaps before speculative extra passives consume the shortlist.
		if (#a.path==0)~=(#b.path==0) then return #a.path==0 end
		if a.score==b.score then return #a.path<#b.path end
		return a.score>b.score
	end)
	return choices
end
return {kind=kind,search=special}
