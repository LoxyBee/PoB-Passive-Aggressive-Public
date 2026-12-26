local whole={}


function whole.search(build,job,r,stat,work,gear,supports,metrics,qualifies,measure)
	r.whole=true
	r.notes={}
	local function note(text) table.insert(r.notes,text) end
	-- Run child searches under the same cancellation and revision checks.
	local function scan(label,start)
		r.phase,r.completed,r.total=label,0,nil
		local ok,child,report=pcall(start)
		if not ok then note(label.." skipped. "..tostring(child)) return {} end
		while coroutine.status(child.co)~="dead" do
			local success,err=coroutine.resume(child.co)
			if not success then note(label.." skipped. "..tostring(err)) return {} end
			r.completed,r.total=report.completed,report.total
			coroutine.yield()
		end
		if report.errors then note(label.." skipped "..#report.errors.." invalid candidates.") end
		return report.results
	end
	local items=scan("Gear",function() return gear.start(build,stat,nil,false,metrics,job) end)
	local function preservesTiers(stats)
		for key,value in pairs(r.limits) do
			if key:match("^Affinity") and (stats[key] or 0)<value then return false end
		end
		return true
	end
	local function rank(a,b)
		local keepA,keepB=preservesTiers(a.stats),preservesTiers(b.stats)
		if keepA~=keepB then return keepA end
		if job.gap then
			local x,y=job.gap(a.stats),job.gap(b.stats)
			if x~=y then return x<y end
		end
		local target=r.limits.RagePerMeleeHit
		if target then
			local x=math.min(target,a.stats.RagePerMeleeHit)
			local y=math.min(target,b.stats.RagePerMeleeHit)
			if x~=y then return x>y end
		end
		return job.better(a,b)
	end
	if r.needsRage or job.gap or build.calcsTab.mainEnv.affinities then table.sort(items,rank) end
	local mainGroup=build.mainSocketGroup
	local gems=not job.locks.groups[mainGroup] and scan("Supports",function() return supports.start(build,stat,mainGroup,4,false,metrics,job) end) or {}
	local secondary={}
	local scanned=0
	for index,group in ipairs(build.skillsTab.socketGroupList) do
		if index~=mainGroup and not job.locks.groups[index] and group.includeInFullDPS and group.enabled and not group.source
			and group.displaySkillList and group.displaySkillList[1] then
			local options=scan("Supports "..index,function() return supports.start(build,stat,index,3,false,metrics,job) end)
			for i=1,math.min(3,#options) do
				table.insert(secondary,{group=index,changes=options[i].changes})
			end
			scanned=scanned+1
			if scanned==2 then break end
		end
	end
	local trees=r.shortlist
	r.shortlist=nil
	table.sort(trees,rank)
	local plans=(r.required or r.targetLevel) and {} or {{}}
	local counts={plain=0,jewel=0}
	local partial=0
	for _,row in ipairs(trees) do
		local kind=row.jewel and "jewel" or "plain"
		local mixed=r.needsRage and #items>0 and not row.jewel and row.stats.RagePerMeleeHit<r.limits.RagePerMeleeHit
		if mixed and partial<4 then
			table.insert(plans,work[row.index])
			partial=partial+1
		elseif not mixed and counts[kind]<4 and (r.required or r.targetLevel or row.jewel or #row.add+#row.remove>0) then
			table.insert(plans,work[row.index])
			counts[kind]=counts[kind]+1
		end
	end
	local nItems,nGems=math.min(4,#items),math.min(5,#gems)
	r.pool={passives=counts.plain+partial,jewels=counts.jewel,gear=nItems,supports=nGems,secondary=#secondary}
	r.results,r.phase,r.completed,r.total={},"Combinations",0,#plans*(1+nItems)*(1+nGems)
	local calc=build.calcsTab:GetMiscCalculator()
	local function describe(item)
		if item then return {slot=item.slot,id=item.itemId,name=item.candidate,previous=item.previous} end
	end
	local frontier={}
	local function evaluate(plan,item,gem,extra,other)
		local function calculate(overrides)
			-- Keep weapon handling on PoB's normal replacement path.
			local first,second=item,extra
			if second and second.slot:match("^Weapon") then first,second=second,first end
			if first then
				overrides.repSlotName=first.slot
				overrides.repItem=assert(build.itemsTab.items[first.itemId])
			end
			if second then overrides.extraGear={[second.slot]=assert(build.itemsTab.items[second.itemId])} end
			local function run()
				return calc(overrides,true,nil,false)
			end
			local function withOther()
				if other then return supports.withChanges(build,other.group,other.changes,run) end
				return run()
			end
			if gem then return supports.withChanges(build,mainGroup,gem.changes,withOther) end
			return withOther()
		end
		local row=measure(plan,calculate)
		row.rebuild=plan.rebuild
		row.cluster=plan.cluster
		row.gain=row.delta.Objective
		assert(math.abs(row.gain)<math.huge,"Invalid objective")
		-- Retain partial plans even if the next stage must recover a minimum.
		table.insert(frontier,{plan=plan,item=item,gem=gem,extra=extra,gain=row.gain,stats=row.stats})
		if (not job.improves(row) and not r.targetLevel and not r.required and not r.needsRage and not r.needsUtility) or not qualifies(row.stats,r.limits,r) then return end
		row.equipment,row.extraEquipment=describe(item),describe(extra)
		if gem then row.changes,row.group=gem.changes,mainGroup end
		row.otherSkill=other
		table.insert(r.results,row)
	end
	local function attempt(...)
		local ok,err=pcall(evaluate,...)
		r.completed=r.completed+1
		if not ok then
			r.errors=r.errors or {}
			table.insert(r.errors,{index=r.completed,error=tostring(err)})
		end
		coroutine.yield()
	end
	-- A capacity replacement can be worthless by itself. Pair it before pruning by solo gain.
	r.dependencyAttempts=0
	local paired={}
	for _,row in ipairs(trees) do
		if row.cluster and row.cluster.replaces then
			for _,item in ipairs(items) do
				if row.cluster.replaces[item.slot] and r.dependencyAttempts<64 then
					r.total=r.total+1
					r.dependencyAttempts=r.dependencyAttempts+1
					local plan=work[row.index]
					paired[plan]=paired[plan] or {}
					paired[plan][item]=true
					attempt(plan,item)
				end
			end
		end
	end
	for _,plan in ipairs(plans) do
		for i=0,nItems do
			for j=0,nGems do
				if j==0 and paired[plan] and paired[plan][items[i]] then
					r.total=r.total-1
				else attempt(plan,items[i],gems[j]) end
			end
		end
	end
	-- Pair a threshold-breaking upgrade with a compensating tag in another slot.
	-- Keep these trials outside the single-item shortlist, which favours safe swaps.
	r.affinityAttempts=0
	if build.calcsTab.mainEnv.affinities and not r.targetLevel and not r.required then
		for _,a in ipairs(items) do
			if not preservesTiers(a.stats) and r.affinityAttempts<48 then
				for _,b in ipairs(items) do
					if a.slot~=b.slot and a.itemId~=b.itemId and not (a.slot:match("^Weapon") and b.slot:match("^Weapon")) then
						local repairs=false
						for _,tier in ipairs(build.calcsTab.mainEnv.affinities) do
							local key="AffinityItems_"..tier.tag
							if (a.stats[tier.key] or 0)<tier.active and (b.stats[key] or 0)>tier.count then repairs=true end
						end
						if repairs then
							r.total=r.total+1
							r.affinityAttempts=r.affinityAttempts+1
							attempt({},a,nil,b)
							if r.affinityAttempts>=48 then break end
						end
					end
				end
			end
		end
	end
	local function leaders()
		table.sort(frontier,rank)
		local top={}
		for i=1,math.min(12,#frontier) do top[i]=frontier[i] end
		return top
	end
	local pairsToTest,seen={},{}
	for _,seed in ipairs(leaders()) do
		local a=seed.item
		if a then
			for i=1,math.min(12,#items) do
				local b=items[i]
				if a.slot~=b.slot and a.itemId~=b.itemId and not (a.slot:match("^Weapon") and b.slot:match("^Weapon")) then
					local x,y=a.slot.."/"..a.itemId,b.slot.."/"..b.itemId
					if x>y then x,y=y,x end
					local key=table.concat({tostring(seed.plan),tostring(seed.gem),x,y},"|")
					if not seen[key] then
						seen[key]=true
						table.insert(pairsToTest,{seed,b})
					end
				end
			end
		end
	end
	if #pairsToTest>0 then r.phase,r.completed,r.total="Second equipment slot",0,#pairsToTest end
	for _,pair in ipairs(pairsToTest) do
		local seed=pair[1]
		attempt(seed.plan,seed.item,seed.gem,pair[2])
	end
	local top=leaders()
	if #secondary>0 then
		r.phase,r.completed,r.total="Second skill group",0,#top*#secondary
		for _,seed in ipairs(top) do
			local blocked={}
			for _,change in ipairs(seed.gem and seed.gem.changes or {}) do
				if build.data.gems[change.id].grantedEffect.isLineage then blocked[change.id]=true end
			end
			for _,other in ipairs(secondary) do
				local valid=true
				for _,change in ipairs(other.changes) do if blocked[change.id] then valid=false end end
				if valid then attempt(seed.plan,seed.item,seed.gem,seed.extra,other)
				else r.completed=r.completed+1 end
			end
		end
	end
	table.sort(r.results,job.better)
	while #r.results>30 do table.remove(r.results) end
end
return whole
