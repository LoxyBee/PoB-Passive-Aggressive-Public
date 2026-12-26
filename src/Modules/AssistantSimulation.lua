local sim = {}
local levels=LoadModule("Modules/AssistantLevel")
sim.levelBudget=levels.budget
local targets=LoadModule("Modules/AssistantTargets")
local operations=LoadModule("Modules/AssistantOperations")
local requirements=LoadModule("Modules/AssistantRequirements")
sim.openRequirements=requirements.open
sim.tickSummary=requirements.tickSummary
local fields = {"BannerAllyMagnitude","DefianceBannerPlayerAllyMagnitude","WarBannerPlayerAllyMagnitude","DreadBannerPlayerAllyMagnitude","RagePerMeleeHit","SpiritUnreserved","FullDPS","CombinedDPS","TotalDPS","TotalDot","TotalEHP","Life","EnergyShield",
	"Str","Dex","Int","FireResist","ColdResist","LightningResist","ChaosResist",
	"PhysicalMaximumHitTaken","FireMaximumHitTaken","ColdMaximumHitTaken","LightningMaximumHitTaken","ChaosMaximumHitTaken"}

local attrNames={Str="Strength",Dex="Dexterity",Int="Intelligence"}
local function metrics(out)
	local values = {}
	for _, key in ipairs(fields) do
		if type(out[key]) == "number" then values[key] = out[key] end
	end
	for key,value in pairs(out) do
		if type(key)=="string" and key:match("^Affinity") and type(value)=="number" then values[key]=value end
	end
	values.AttributeMargin=0
	for key in pairs(attrNames) do
		values["Req"..key]=out["Req"..key] or 0
		values.AttributeMargin=math.min(values.AttributeMargin,(out[key] or 0)-values["Req"..key])
	end
	values.Damage = data.powerStatList.GetFromOutput(out, {stat="FullDPS"})
	requirements.metrics(out,values)
	targets.metrics(out,values)
	return values
end

function sim.targetEditor(controls,build,settings,bannerBuild,setObjective)
	local _,base=build.calcsTab:GetMiscCalculator()
	targets.editor(controls,metrics(base),settings,bannerBuild,setObjective)
end

local function editable(build, n)
	return n and (n.type == "Normal" or n.type == "Notable" or n.type == "Keystone")
		and not n.ascendancyName and (n.allocMode or 0) == 0 and n.isFreeAllocate == nil
		and not n.unlockConstraint and not n.isMultipleChoiceOption and not n.containJewelSocket
		and not build.calcsTab.mainEnv.grantedPassives[n.id]
end

-- Traverse only shared allocations. Weapon-specific branches cannot serve as bridges.
local function component(root, removed, added)
	local queue, seen = {root}, {[root]=true}
	for _, n in ipairs(queue) do
		for _, v in ipairs(n.linked) do
			if not seen[v] and not removed[v] and (v.alloc or added[v]) and
				not v.ascendancyName and (v.allocMode or 0)==0 and n.type ~= "Mastery" then
				seen[v], queue[#queue+1] = true, v
			end
		end
	end
	return seen, queue
end

-- Grant access only after traversal. Remote allocations cannot bridge to neighbours.
local function connected(spec,root,removed,added,placement)
	local reached=component(root,removed,added)
	local function grant(n)
		if n.isQuestReward and n.alloc and not removed[n] then reached[n]=true return end
		if placement and placement.free and placement.free[n.id] and reached[spec.nodes[placement.info.id]] then reached[n]=true end
		for _,provider in ipairs(n.intuitiveLeapLikesAffecting or {}) do
			if reached[provider] then reached[n]=true end
		end
	end
	for n in pairs(added) do grant(n) end
	for _,n in pairs(spec.allocNodes) do grant(n) end
	return reached
end

local function neighbors(n)
	local result = {}
	for _, v in ipairs(n.linked) do
		if v.alloc and not v.ascendancyName then result[#result+1] = v end
	end
	return result
end

local function shortcuts(build, root, locked)
	local jobs, seen = {}, {}
	locked=locked or (build.spec.assistantLocks and build.spec.assistantLocks.nodes) or {}
	local function travel(n)
		return not locked[n.id] and n.type == "Normal" and editable(build,n) and #neighbors(n)==2
	end
	for _, start in pairs(build.spec.allocNodes) do
		if travel(start) then
			for _, direction in ipairs(neighbors(start)) do
				local removed, ids, current, nextNode = {}, {}, start, direction
				while current and nextNode and travel(current) and not removed[current] and #ids < 12 do
					removed[current], ids[#ids+1] = true, current.id
					local keyIds = {unpack(ids)}
					table.sort(keyIds)
					local key = table.concat(keyIds,",")
					if not seen[key] then
						seen[key] = true
						local reached, queue = component(root,removed,{})
						local other
						for _, v in pairs(build.spec.allocNodes) do
							if not v.ascendancyName and (v.allocMode or 0)==0 and not removed[v] and not reached[v] then
								other = v
								break
							end
						end
						local path = {}
						if other then
							path = nil
							local goal = component(other,removed,{})
							local parent, depth = {}, {}
							for _, n in ipairs(queue) do
								if path then break end
								local d = depth[n] or 0
								for _, v in ipairs(n.linked) do
									if goal[v] then
										path = {}
										local cursor = n
										while parent[cursor] do
											table.insert(path,1,cursor.id)
											cursor = parent[cursor]
										end
										break
									elseif d+1 < #ids and not v.alloc and not parent[v] and
										v.type=="Normal" and editable(build,v) then
										parent[v], depth[v], queue[#queue+1] = n, d+1, v
									end
								end
							end
						end
						if path then jobs[#jobs+1] = {add=path, remove=keyIds} end
					end
					local links = neighbors(nextNode)
					current, nextNode = nextNode, links[1]==current and links[2] or links[1]
				end
			end
		end
		if travel(start) then coroutine.yield() end
	end
	table.sort(jobs,function(a,b) return #a.remove-#a.add > #b.remove-#b.add end)
	return jobs
end

local rebuild=LoadModule("Modules/AssistantRebuild")
local jewels=LoadModule("Modules/AssistantJewels")
local function plannedNode(spec,n)
	if not n.isAttribute then return n end
	local shadow=setmetatable({hashOverrides={}},{__index=spec})
	shadow:SwitchAttributeNode(n.id,spec.attributeIndex or 1)
	return setmetatable(assert(shadow.hashOverrides[n.id]),{__index=n})
end

-- Swap existing travel choices at zero point cost. The final calculator pass
-- accounts for rounding, local jewel effects and changed equipment requirements.
local function repairAttributes(build,context,change,calc,out)
	local spec=build.spec
	local edits,used={},{}
	local function floor(key)
		return math.max(out["Req"..key] or 0,context.limits[key] or 0)
	end
	for attempt=1,4 do
		local changed=false
		local available={}
		for key in pairs(attrNames) do available[key]=(out[key] or 0)-floor(key) end
		for _,key in ipairs({"Dex","Int","Str"}) do
			if available[key]<0 then
				for _,node in ipairs(context.donors) do
					local from=node.key
					local n=node.n
					if not used[n] and not change.removeNodes[n] and available[from]>=5
						and spec:IsUnlockedAttributeForNodeId(n.id,attrNames[key]) then
						local index=spec:GetAttributeIndexForNodeId(n.id,attrNames[key])
						local shadow=setmetatable({hashOverrides={}},{__index=spec})
						shadow:SwitchAttributeNode(n.id,index)
						local v=shadow.hashOverrides[n.id]
						if v then
							change.removeNodes[n]=true
							change.addNodes[setmetatable(v,{__index=n})]=true
							edits[#edits+1]={id=n.id,from=n.dn,to=attrNames[key]}
							used[n],changed=true,true
							available[from]=available[from]-5
							available[key]=available[key]+5
							if available[key]>=0 then break end
						end
					end
				end
			end
		end
		if not changed then break end
		out=calc(change,true,nil,false)
	end
	return out,#edits>0 and edits or nil
end

local attributes=LoadModule("Modules/AssistantAttributes")
local function measure(build, root, calc, base, plan, stat,context)
	local placement=stat and plan.placement
	local add, remove = {}, {}
	local function resolve(ids, set, allocated)
		assert(type(ids)=="table" and #ids<=(stat and 200 or 100), "Too many node IDs")
		for _, id in ipairs(ids) do
			local n = build.spec.nodes[id]
			local socket=placement and not allocated and id==placement.info.id
			assert((socket or editable(build,n)) and not set[n] and (not not n.alloc)==allocated, "Invalid passive "..tostring(id))
			set[n] = true
		end
	end
	resolve(plan.add or {},add,false)
	resolve(plan.remove or {},remove,true)
	local reached = connected(build.spec,root,remove,add,placement)
	for n in pairs(add) do assert(reached[n],"Disconnected addition") end
	for _, n in pairs(build.spec.allocNodes) do
		if not remove[n] then
			if not n.ascendancyName and (n.allocMode or 0)==0 then assert(reached[n],"Disconnected branch") end
			for _, id in ipairs(n.unlockConstraint and n.unlockConstraint.nodes or {}) do
				assert(not remove[build.spec.nodes[id]],"Required passive")
			end
			if (n.allocMode or 0)~=0 then
				for _, v in ipairs(n.linked) do assert(not remove[v],"Weapon branch attachment") end
			end
		end
	end
	local overrides={}
	for n in pairs(add) do overrides[plannedNode(build.spec,n)]=true end
	local change={addNodes=overrides,removeNodes=remove,jewelSlots=placement and placement.slots}
	local output=calc(change,true,nil,false)
	local edits
	if context then output,edits=repairAttributes(build,context,change,calc,output) end
	local function makeRow(result,changes)
		local stats=metrics(result)
		if stat then stats.Objective=data.powerStatList.GetFromOutput(result,stat) end
		local delta={}
		for k,v in pairs(stats) do if base[k] then delta[k]=v-base[k] end end
		return {attributes=changes,jewel=placement and placement.info,add=plan.add or {},remove=plan.remove or {},
			saved=#(plan.remove or {})-#(plan.add or {}),stats=stats,delta=delta,gain=delta.Objective}
	end
	if context and context.mode~="Repair" then
		return attributes.sample(build.spec,context,change,output,edits,calc,makeRow)
	end
	return makeRow(output,edits)
end

local function rageValue(node)
	local total=0
	for _,mod in ipairs(node.modList or {}) do
		if mod.name=="RagePerMeleeHit" and mod.type=="BASE" then total=total+mod.value end
	end
	return total
end

-- Seed utility routes independently of the selected Power Report objective.
-- Count shared connectors and already required passives only once.
local function rageRoutes(build,locks)
	local need=locks.rageDeficit or 0
	if need<=0 then return {} end
	local taken,options,results={},{},{}
	for _,n in ipairs(locks.path) do taken[n]=true need=need-rageValue(n) end
	if need<=0 then return {} end
	for _,n in pairs(build.spec.nodes) do
		if not n.alloc and not taken[n] and rageValue(n)>0 and editable(build,n) then
			local path=build.spec:GetAllocationPath(n,0)
			local valid=path and #path>0
			for _,v in ipairs(path or {}) do
				if not editable(build,v) or v.isMultipleChoiceVariant then valid=false break end
			end
			if valid then table.insert(options,{node=n,path=path}) end
		end
	end
	table.sort(options,function(a,b) return a.node.id<b.node.id end)
	local path,seen={},{}
	local function visit(start,remaining)
		if remaining<=0 then
			local ids={}
			for _,v in ipairs(path) do table.insert(ids,v.id) end
			table.sort(ids)
			local key=table.concat(ids,",")
			if not seen[key] then
				seen[key]=true
				table.insert(results,{path={unpack(path)},key=key})
			end
			return
		end
		for i=start,#options do
			local option=options[i]
			if not taken[option.node] then
				local count,gain=#path,0
				for _,v in ipairs(option.path) do
					if not taken[v] then
						taken[v]=true
						table.insert(path,v)
						gain=gain+rageValue(v)
					end
				end
				if #path<=12 then visit(i+1,remaining-gain) end
				while #path>count do taken[table.remove(path)]=nil end
			end
		end
	end
	visit(1,need)
	table.sort(results,function(a,b)
		if #a.path==#b.path then return a.key<b.key end
		return #a.path<#b.path
	end)
	return results
end

-- Combine overlapping paths once, then fund each proposal with connected refunds.
local function redistribute(build, root, stat, scores, depth, choices,locks)
	local spec, seeds, refunds, recovery = build.spec, {}, {}, {}
	for _, n in pairs(spec.nodes) do
		local power=scores and scores[n] or (not scores and n.power)
		if editable(build,n) and power and power.singleStat and not n.isMultipleChoiceVariant then
			if n.alloc and (n.type~="Keystone" or power.singleStat>0) and not locks.nodes[n.id] and not (locks.rageDeficit and rageValue(n)>0) then
				refunds[#refunds+1]=n
			elseif not n.alloc and n.path and (power.singleStat>0 or (power.utility or 0)>0 or power.recovery) then
				local path=spec:GetAllocationPath(n,0)
				if path and #path>0 and #path<=math.min(12,depth or build.calcsTab.nodePowerMaxDepth or 12) then
					local valid=true
					for _,v in ipairs(path) do
						if not editable(build,v) or v.isMultipleChoiceVariant then valid=false end
					end
					if valid then
						local seed={path=path,score=(power.pathPower or power.singleStat)/#path,id=n.id,utility=(power.utility or 0)/#path}
						if power.recovery then recovery[#recovery+1]=seed end
						if power.singleStat>0 or seed.utility>0 then seeds[#seeds+1]=seed end
					end
				end
			end
		end
	end
	table.sort(seeds,function(a,b)
		if a.utility~=b.utility then return a.utility>b.utility end
		if a.score==b.score then return a.id<b.id end
		return a.score>b.score
	end)
	table.sort(refunds,function(a,b)
		if scores and scores[a].utility~=scores[b].utility then return scores[a].utility>scores[b].utility end
		local x,y=(scores and scores[a] or a.power).singleStat,(scores and scores[b] or b.power).singleStat
		if x==y then return a.id<b.id end
		return x>y
	end)
	local budget=locks.pointDelta or 0
	local jobs, seen = {}, {}
	local function propose(a,b,base)
		local placement=a.placement or (base and base.placement)
		local prefix=placement and placement.key.."|" or ""
		local added, ids = {}, {}
		for _,id in ipairs(base and base.remove or {}) do if locks.nodes[id] then return end end
		for _,id in ipairs(base and base.add or {}) do
			added[spec.nodes[id]]=true
			ids[#ids+1]=id
		end
		for _,s in ipairs({locks,a,b}) do
			for _,v in ipairs(s.path) do
				if not added[v] then added[v]=true ids[#ids+1]=v.id end
			end
		end
		-- Spend new level points on connected paths before funding any swaps.
		-- Count shared connectors once and keep unused points if no useful path fits.
		if #ids<budget then
			for _,seed in ipairs(seeds) do
				local cost=0
				for _,v in ipairs(seed.path) do if not added[v] then cost=cost+1 end end
				if cost>0 and #ids+cost<=budget then
					for _,v in ipairs(seed.path) do
						if not added[v] then added[v]=true ids[#ids+1]=v.id end
					end
				end
				if #ids==budget then break end
			end
		end
		local refundCount=math.max(0,#ids-budget)
		table.sort(ids)
		local key=prefix..table.concat(ids,",")..":"..table.concat(base and base.remove or {},",")
		if seen[key] or #ids>200 or (not a.cluster and #ids>12+#locks.path+math.max(0,budget)) then return end
		seen[key]=true
		for skip=0,base and 0 or 2 do
			local removed, drop = {}, {}
			for _,id in ipairs(base and base.remove or {}) do
				removed[spec.nodes[id]]=true
				drop[#drop+1]=id
			end
			for step=#drop+1,refundCount do
				local found=false
				for i=1+skip,#refunds do
					local n=refunds[i]
					if not removed[n] then
						removed[n]=true
						local reached=connected(spec,root,removed,added,placement)
						local valid=true
						for v in pairs(added) do if not reached[v] then valid=false end end
						for _,v in pairs(spec.allocNodes) do
							if not removed[v] and not v.ascendancyName and (v.allocMode or 0)==0 and not reached[v] then valid=false break end
						end
						if valid then drop[#drop+1]=n.id found=true break end
						removed[n]=nil
					end
				end
				if not found then break end
			end
			table.sort(drop)
			local signature=prefix..table.concat(ids,",").."/"..table.concat(drop,",")
			if #drop==refundCount and not seen[signature] then
				-- A partial plan can already fund all additions, so the refund loop
				-- may never have checked the new path against remote jewel access.
				local reached=connected(spec,root,removed,added,placement)
				local valid=true
				for node in pairs(added) do if not reached[node] then valid=false break end end
				if valid then
					seen[signature]=true
					jobs[#jobs+1]={add=ids,remove=drop,placement=placement,cluster=a.cluster}
				end
			end
		end
		coroutine.yield()
	end
	local function extend(base)
		for i=1,math.min(16,#seeds) do propose(seeds[i],nil,base) end
	end
	for _,route in ipairs(locks.globalSeeds or {}) do propose(route) end
	if budget~=0 or #locks.path>0 or locks.repair or locks.balance then propose({path={}}) end
	-- Try direct refunds before the bounded swap search. Walk back only
	-- along a dangling chain, stopping at a junction or protected node.
	if budget>=0 and #locks.path==0 then
		for _,n in ipairs(refunds) do
			if scores[n].singleStat>0 and (n.type=="Keystone" or n.type=="Notable") then
				local drop,removed={},{}
				local current=n
				while current and #drop<12 do
					local parent
					for _,v in ipairs(neighbors(current)) do
						if not removed[v] then
							if parent then parent=nil break end
							parent=v
						end
					end
					if not parent then break end
					removed[current]=true
					drop[#drop+1]=current.id
					jobs[#jobs+1]={add={},remove=copyTable(drop)}
					if not editable(build,parent) or parent.type~="Normal" or locks.nodes[parent.id] then break end
					current=parent
				end
			end
		end
	end
	if locks.needsUtility then
		for i=1,math.min(10,#seeds) do
			propose(seeds[i])
			for j=i+1,math.min(6,#seeds) do propose(seeds[i],seeds[j]) end
		end
	end
	local routes=rageRoutes(build,locks)
	for i=1,math.min(12,#routes) do propose(routes[i]) end
	-- A spare item may cover the remainder of a partial passive route.
	if locks.combined and locks.rageDeficit and locks.rageDeficit>1 then
		for amount=1,math.min(12,math.ceil(locks.rageDeficit)-1) do
			local partial=rageRoutes(build,{path=locks.path,rageDeficit=amount})
			for i=1,math.min(3,#partial) do propose(partial[i]) end
		end
	end
	for i=1,math.min(4,#routes) do
		for j=1,math.min(4,#seeds) do propose(routes[i],seeds[j]) end
		for j=1,math.min(4,#choices) do propose(choices[j],routes[i]) end
	end
	-- Leave room for ordinary passives even with many radius candidates.
	local radiusCount=0
	for _,choice in ipairs(choices) do
		if not choice.placement.info.family then propose(choice)
		elseif radiusCount<48 then
			propose(choice)
			radiusCount=radiusCount+1
		end
	end
	for i=1,math.min(6,#choices) do
		for j=1,math.min(3,#seeds) do propose(choices[i],seeds[j]) end
	end
	-- Price complete branches, including low-value connectors that the greedy
	-- refund order can never reach without first sacrificing a good endpoint.
	if budget==0 and #locks.path==0 then
		local eligible={}
		for _,n in ipairs(refunds) do eligible[n]=true end
		local start=#jobs
		for _,cut in ipairs(refunds) do
			local size=#(cut.depends or {})
			if size>=2 and size<=12 then
				local drop,removed={},{}
				for _,v in ipairs(cut.depends) do
					if not eligible[v] then break end
					removed[v]=true
					drop[#drop+1]=v.id
				end
				if #drop==size then
					table.sort(drop)
					local before=#jobs
					local function exchange(a,b)
						if #jobs-before>=8 or #jobs-start>=72 then return end
						local added,count={},0
						for _,part in ipairs({a,b}) do
							for _,v in ipairs(part.path) do
								if not added[v] then added[v]=true count=count+1 end
							end
						end
						if count~=size then return end
						local reached=connected(spec,root,removed,added,a.placement)
						for v in pairs(added) do if not reached[v] then return end end
						propose(a,b,{remove=drop})
					end
					-- Give plain paths, recovery jewels and radius plans a turn each.
					for i=1,math.min(32,#seeds) do
						exchange(seeds[i])
						if #jobs-before>=2 then break end
					end
					for i=#choices,1,-1 do
						local choice=choices[i]
						if choice.regen and #choice.path==size-1 then
							exchange(choice,seeds[1])
							if #jobs-before>=4 then break end
						end
					end
					for _,choice in ipairs(choices) do
						if choice.placement.info.family then
							if #choice.path==size then exchange(choice)
							elseif #choice.path==size-1 then exchange(choice,seeds[1]) end
							if #jobs-before>=6 then break end
						end
					end
					for i=1,math.min(12,#seeds) do
						for j=i+1,math.min(16,#seeds) do exchange(seeds[i],seeds[j]) end
					end
				end
			end
			if #jobs-start>=72 then break end
		end
		locks.branchPlans=#jobs-start
	end
	local paths=shortcuts(build,root,locks.nodes)
	for i=1,math.min(4,#paths) do
		local function reinvest(a,b)
			local joined={}
			for _,id in ipairs(paths[i].add) do joined[spec.nodes[id]]=true end
			for _,seed in ipairs({a,b}) do
				for _,v in ipairs(seed.path) do joined[v]=true end
			end
			local count=0
			for _ in pairs(joined) do count=count+1 end
			if count==#paths[i].remove then propose(a,b,paths[i]) end
		end
		for j=1,math.min(16,#seeds) do
			reinvest(seeds[j])
			for k=j+1,math.min(8,#seeds) do reinvest(seeds[j],seeds[k]) end
		end
	end
	-- Include replacement paths for protected stats even if they add no EHP.
	table.sort(recovery,function(a,b)
		if #a.path~=#b.path then return #a.path<#b.path end
		return a.id<b.id
	end)
	for i=1,math.min(6,#seeds) do
		for j=1,math.min(5,#recovery) do propose(seeds[i],recovery[j]) end
	end
	for i=1,math.min(24,#seeds) do
		propose(seeds[i])
		if i<=10 then
			for _,route in ipairs(operations.routes(build,seeds[i].id,3)) do
				local path={}
				for _,id in ipairs(route.nodes) do
					local v=spec.nodes[id]
					if editable(build,v) and not v.isMultipleChoiceVariant then path[#path+1]=v end
				end
				if #path==route.cost then propose({path=path}) end
			end
		end
	end
	for i=1,math.min(11,#seeds) do
		for j=i+1,math.min(11,#seeds) do propose(seeds[i],seeds[j]) end
	end
	return jobs,extend
end

local function constraints(base,p)
	if type(p)=="boolean" or p==nil then p={ehpPercent=p and 100 or 0} end
	assert(type(p)=="table","Expected optimisation settings")
	local limits={}
	local function floor(key,value)
		assert(type(value)=="number" and value>=0 and value<math.huge,"Invalid minimum for "..key)
		if value>0 then limits[key]=value end
	end
	local percent=p.ehpPercent
	if percent==nil then percent=100 end
	assert(type(percent)=="number" and percent>=0 and percent<=100,"EHP percentage must be 0 to 100")
	if percent>0 then limits.TotalEHP=assert(base.TotalEHP,"EHP unavailable")*(percent/100) end
	floor("Damage",p.minDps or 0)
	floor("RagePerMeleeHit",p.minRage or 0)
	requirements.limits(p,limits,base)
	floor("PhysicalMaximumHitTaken",p.minPhysical or 0)
	floor("ChaosMaximumHitTaken",p.minChaos or 0)
	for _,element in ipairs({"Fire","Cold","Lightning"}) do floor(element.."MaximumHitTaken",p.minElemental or 0) end
	local function keep(keys)
		for _,key in ipairs(keys) do limits[key]=assert(base[key],key.." unavailable") end
	end
	local explicit={}
	for _,target in ipairs(p.targets or {}) do
		if not target.mode or target.mode=="Minimum" or target.mode=="Maintain" then explicit[target.key]=true end
	end
	if p.keepAffinities~=false then
		for key,value in pairs(base) do
			if key:match("^Affinity") and not key:match("^AffinityItems_") and value>0 then limits[key]=value end
		end
	end
	if p.keepCapacity~=false then
		for _,key in ipairs({"EnemyCurseLimit","EnemyMarkLimit"}) do
			if not explicit[key] and (base[key] or 0)>1 then limits[key]=base[key] end
		end
	end
	if p.keepAura then
		for _,name in ipairs({"Defiance","War","Dread"}) do
			local key=name.."BannerPlayerAllyMagnitude"
			if base[key] then limits[key]=base[key] end
		end
	end
	if p.attributes then keep({"Str","Dex","Int"}) end
	if p.resists then keep({"FireResist","ColdResist","LightningResist","ChaosResist"}) end
	if p.spirit then keep({"SpiritUnreserved"}) end
	return limits
end

local function qualifies(stats,limits,report)
	if report then
		for key in pairs(report.rules or {}) do
			if not stats[key] or not (math.abs(stats[key])<math.huge) then return false end
			local cap=report.ceilings[key]
			if cap and stats[key]>cap+1e-12*math.max(1,cap) then return false end
		end
	end
	for key,value in pairs(limits) do
		-- A displayed 255% magnitude can be 254.99999999999997 internally.
		local margin=math.abs(value)<math.huge and 1e-12*math.max(1,math.abs(value)) or 0
		if not stats[key] or not (stats[key]>=value-margin) then return false end
	end
	return true
end

local supports=LoadModule("Modules/AssistantSupports")
function sim.supports(build,stat,index,limit,interactive)
	return supports.start(build,stat,index,limit,interactive,metrics)
end

local function checkpoint(build)
	local state={spec=build.spec,level=build.characterLevel,auto=build.characterLevelAutoMode,slots={},history={},dirty=build.modFlag,treeDirty=build.treeTab.modFlag}
	for name,slot in pairs(build.itemsTab.slots) do state.slots[name]=slot.selItemId or 0 end
	for _,tab in ipairs({build.spec,build.itemsTab,build.skillsTab}) do
		state.history[tab]={data=tab:CreateUndoState(),undo=copyTable(tab.undo,true),
			redo=copyTable(tab.redo,true),dirty=tab.modFlag}
	end
	return state
end

local function restore(build,state)
	local spec,items,skills=build.spec,build.itemsTab,build.skillsTab
	if state.level~=build.characterLevel or state.auto~=build.characterLevelAutoMode then
		levels.set(build,state.level,state.auto)
	end
	items:RestoreUndoState(state.history[items].data)
	for name,id in pairs(state.slots) do
		local slot=items.slots[name]
		if slot and (slot.selItemId or 0)~=id then slot:SetSelItemId(id) end
	end
	spec:RestoreUndoState(state.history[spec].data)
	skills:RestoreUndoState(state.history[skills].data)
	for tab,h in pairs(state.history) do tab.undo,tab.redo,tab.modFlag=h.undo,h.redo,h.dirty end
	build.modFlag,build.treeTab.modFlag=state.dirty,state.treeDirty
	build.buildFlag=true
end

-- PoB can reorder derived skill damage rows during the next frame.
local function buildSnapshot(build)
	local xml=assert(build:SaveDB("whole"))
	return (xml:gsub("<FullDPSSkill [^>]*%s*/>",""))
end

function sim.undoWhole(build)
	local state=build.wholeUndo
	if not state or state.spec~=build.spec or build.simJob or build.buildFlag
		or state.revision~=build.outputRevision or state.xml~=buildSnapshot(build) then return false end
	restore(build,state)
	build.wholeUndo=nil
	build.modFlag=true
	return true
end

local function equip(build,row,jewelInstalled)
	local tab=build.itemsTab
	local function put(name,id)
		local slot=assert(tab.slots[name],"Missing slot")
		if id and id~=0 then
			local item=assert(tab.items[id],"Item no longer available")
			assert(tab:IsItemValidForSlot(item,name),"Incompatible item")
		end
		slot:SetSelItemId(id or 0)
	end
	local gear,j=row.equipment,not jewelInstalled and row.jewel
	if gear then put(gear.slot,gear.id) end
	if row.extraEquipment then
		local extra=row.extraEquipment
		assert(gear and gear.slot~=extra.slot and gear.id~=extra.id,"Duplicate equipment")
		put(extra.slot,extra.id)
	end
	if j then
		assert(build.spec.allocNodes[j.id],"Socket was not allocated")
		local locked=build.spec.assistantLocks and build.spec.assistantLocks.slots or {}
		assert(not locked[j.slot] and not locked[j.from],"Jewel slot is now locked. Scan again.")
		assert((tab.slots[j.slot].selItemId or 0)==j.previousId,"Destination jewel changed. Scan again.")
		if j.from then
			assert(tab.slots[j.from].selItemId==j.itemId,"Jewel moved since scan")
			put(j.from,tab.slots[j.slot].selItemId)
		end
		local id=j.itemId
		if j.mode~="Owned" then
			local item=new("Item"):Item(j.raw)
			assert(item.type=="Jewel" and item.rarity=="RARE" and item.title=="Planned Stone","Invalid planned jewel")
			tab:AddItem(item,true)
			id=item.id
		end
		put(j.slot,id)
	end
	if gear or j then tab:PopulateSlots() end
	if row.changes then supports.apply(build,row,row,row.otherSkill~=nil) end
	if row.otherSkill then supports.apply(build,row.otherSkill,row.otherSkill) end
	wipeGlobalCache()
	build.calcsTab:BuildOutput()
end

local function canApply(row,allowPlanned)
	local j=row.jewel
	return not j or (j.mode=="Owned" and j.itemId~=nil) or
		(allowPlanned==true and jewels.tiers[j.mode]~=nil
		and not j.from and not j.itemId and type(j.raw)=="string")
end

local function checkApply(build, report, row, allowPlanned)
	assert(not report.readOnly,"Read-only analysis")
	assert(canApply(row,allowPlanned),"Use Apply plan for generated jewels")
	local spec=build.spec
	assert(build.simReport==report and report.status=="complete" and report.outputRevision==build.outputRevision
		and not build.buildFlag and (spec.allocMode or 0)==0,"Build changed. Scan again.")
	for _,id in ipairs(row.remove or {}) do
		assert(not (spec.assistantLocks and spec.assistantLocks.nodes[id]),"A passive is now locked. Scan again.")
	end
end

local function applyChecked(build,report,row)
	local spec=build.spec
	if report.supports then return supports.apply(build,report,row) end
	local combined=report.whole or row.jewel~=nil or report.targetLevel~=nil or row.attributes~=nil
	local before=combined and checkpoint(build) or spec:CreateUndoState()
	local expected={}
	for id in pairs(spec.allocNodes) do expected[id]=true end
	local ok,err=pcall(function()
		local pending={}
		local early=row.jewel and row.jewel.family=="From Nothing"
		local function install()
			if early and spec.allocNodes[row.jewel.id] then
				equip(build,{jewel=row.jewel})
				spec:BuildAllDependsAndPaths()
				early=false
			end
		end
		install()
		for _,id in ipairs(row.add) do pending[id]=true expected[id]=true end
		while next(pending) do
			local progress=false
			for id in pairs(pending) do
				local n=spec.nodes[id]
				if (n.path and #n.path==1) or #(n.intuitiveLeapLikesAffecting or {})>0 then
					spec:AllocNode(n,{n})
					install()
					pending[id]=nil
					progress=true
				end
			end
			assert(progress,"Could not connect this path")
		end
		for _,id in ipairs(row.remove) do
			expected[id]=nil
			if spec.allocNodes[id] then spec:DeallocNode(spec.nodes[id]) end
		end
		for _,edit in ipairs(row.attributes or {}) do
			assert(spec.allocNodes[edit.id] and not (spec.assistantLocks and spec.assistantLocks.nodes[edit.id]),"Attribute now locked or missing")
			assert(spec:IsUnlockedAttributeForNodeId(edit.id,edit.to),"Unavailable attribute")
			spec:SwitchAttributeNode(edit.id,spec:GetAttributeIndexForNodeId(edit.id,edit.to))
		end
		if row.attributes then spec:BuildAllDependsAndPaths() end
		for id in pairs(expected) do assert(spec.allocNodes[id],"Lost a required passive") end
		for id in pairs(spec.allocNodes) do assert(expected[id],"Unexpected allocation") end
		if report.targetLevel then
			assert(levels.used(spec)<=report.pointBudget,"Target level point budget exceeded")
			levels.set(build,report.targetLevel,false)
			build.modFlag=true
		end
		if combined then equip(build,row,row.jewel and row.jewel.family=="From Nothing") end
		local calc=build.calcsTab:GetMiscCalculator()
		local output=calc({},true,nil,false)
		local actual=metrics(output)
		if combined and not report.attributeKey then
			actual.Objective=data.powerStatList.GetFromOutput(output,build.wholeStat)
		end
		assert(qualifies(actual,report.limits or {},report),"Allocation violates a target")
		for key,value in pairs(row.stats) do
			if (combined or key~="Objective") and actual[key]~=value then
				assert(actual[key] and math.abs(actual[key]-value)<=1e-6*math.max(1,math.abs(value)),
					"Result differed from the preview for "..key..". Changes rolled back.")
			end
		end
		if combined then
			if row.equipment or row.jewel then build.itemsTab:AddUndoState() end
			if row.attributes or #row.add+#row.remove>0 then spec:AddUndoState() end
			before.xml=buildSnapshot(build)
			before.revision=build.outputRevision+1
		end
	end)
	build.buildFlag=true
	if not ok then
		if combined then restore(build,before) else spec:RestoreUndoState(before) end
		error(err)
	end
	if combined then build.wholeUndo=before else spec:AddUndoState() end
end

function sim.apply(build,report,row,allowPlanned)
	checkApply(build,report,row,allowPlanned)
	return applyChecked(build,report,row)
end

local function treeRestriction(build,r,row)
	if r.targetLevel and r.targetLevel~=build.characterLevel then return "Level changes affect every tree. Use Apply on a separate build." end
	if row.equipment or row.extraEquipment or row.changes or row.otherSkill or r.gear or r.supports or r.jewels then
		return "Gear and skill changes are shared across trees. Use Apply on a separate build."
	end
	if not row.add or not row.remove then return "This preview has no passive tree." end
end

function sim.saveTree(build,r,row,name)
	local reason=treeRestriction(build,r,row)
	assert(not reason,reason)
	assert(not build.simJob,"Wait for the search to finish.")
	checkApply(build,r,row,true)
	local tab,source=build.treeTab,build.spec
	local original=tab.activeSpec
	name=name:match("^%s*(.-)%s*$")
	assert(name~="","Enter a tree name.")
	for _,spec in ipairs(tab.specList) do
		assert((spec.title or "Default"):lower()~=name:lower(),"That tree name is already in use.")
	end
	local clone=tab:CopyTree(original,name)
	local ok,err=pcall(function()
		clone.assistantLocks=source.assistantLocks and copyTable(source.assistantLocks)
		clone.optimizerSettings=source.optimizerSettings and copyTable(source.optimizerSettings)
		tab:SetActiveSpec(#tab.specList,true)
		-- Level is global, including the automatic level setting.
		local plan=copyTable(r,true)
		plan.targetLevel=nil
		applyChecked(build,plan,row)
	end)
	if not ok then
		tab:SetActiveSpec(original,true)
		table.remove(tab.specList)
		error(err)
	end
	clone:ResetUndo()
	build.wholeUndo=nil
	build.modFlag,tab.modFlag=true,true
	build:SyncLoadouts()
	return clone
end

local gear=LoadModule("Modules/AssistantGear")
local whole=LoadModule("Modules/AssistantWhole")
local locksModule=LoadModule("Modules/AssistantLocks")
function sim.openLocks(build) locksModule.open(build,editable) end
sim.lockCount=locksModule.count
function sim.toggleNodeLock(build,node)
	local spec=build.spec
	local locks=spec.assistantLocks or {nodes={},slots={},groups={}}
	if build.simJob then return end
	if locks.nodes[node.id] then
		locks.nodes[node.id]=nil
	elseif editable(build,node) and not node.isMultipleChoiceVariant then
		locks.nodes[node.id]=true
	else
		main:OpenMessagePopup("Passive locks","Choose a shared passive. For jewels use Review all locks in Optimise.")
		return
	end
	spec.assistantLocks=locks
	build.modFlag=true
end
local diagnostics=LoadModule("Modules/AssistantDiagnostics")
function sim.balanceAttributes(build,key,floors,interactive)
	return attributes.start(build,key,floors,interactive,editable,metrics)
end
function sim.openAttributes(build)
	attributes.open(build,sim.balanceAttributes)
end
local discovery=LoadModule("Modules/AssistantDiscovery")
sim.inspectDependencies=discovery.inspect

-- Read-only scans share the normal revision checks and cancellation path.
function sim.explore(build,stat,query,limit,interactive,plans,protect)
	assert(not build.buildFlag and not build.simJob and not build.assistantTreeAnalysis,"Wait for calculations")
	assert((build.spec.allocMode or 0)==0,"Choose the shared passive tree")
	assert(stat and stat.stat,"Choose an objective")
	if plans then assert(type(plans)=="table" and #plans>0 and #plans<=100,"Provide 1 to 100 plans") end
	local calc,out=build.calcsTab:GetMiscCalculator()
	local root=assert(build.spec.nodes[build.spec.curClass.startNodeId])
	local r={status="calculating",readOnly=true,clusters=not plans,batch=plans~=nil,baseline=metrics(out),
		objective=stat.label,completed=0,outputRevision=build.outputRevision,results={},dependencies=discovery.inspect(build).dependencies}
	r.baseline.Objective=data.powerStatList.GetFromOutput(out,stat)
	r.limits=constraints(r.baseline,protect or false)
	targets.resolve(r.baseline,r.limits,protect and protect.targets,r)
	local job={revision=build.outputRevision,spec=build.spec,interactive=interactive}
	local function test(plan)
		assert(type(plan)=="table","Expected plan")
		for key in pairs(plan) do assert(key=="add" or key=="remove" or key=="items" or key=="label","Unsupported plan field") end
		local gear,tab={},build.itemsTab
		if plan.items then
			assert(type(plan.items)=="table" and #plan.items>=1 and #plan.items<=2,"Expected one or two items")
			for _,item in ipairs(plan.items) do
				local slot=assert(tab.slots[item.slot],"Unknown slot")
				assert(not slot.nodeId and not slot.inactive and slot:IsShown() and not item.slot:match("^Charm"),"Inactive or unsupported slot")
				assert(not gear[1] or gear[1].slot~=item.slot,"Duplicate slot")
				local candidate
				if item.id then
					assert(not item.raw and (not gear[1] or gear[1].id~=item.id),"Duplicate or ambiguous item")
					for _,s in pairs(tab.slots) do assert(s.selItemId~=item.id,"Use a spare item") end
					candidate=tab.items[item.id]
				else
					assert(type(item.raw)=="string" and #item.raw<=16000,"Expected item text")
					candidate=new("Item"):Item(item.raw)
				end
				assert(candidate and candidate.base and candidate.type~="Flask" and tab:IsItemValidForSlot(candidate,item.slot),"Incompatible item")
				table.insert(gear,item.slot:match("^Weapon") and 1 or #gear+1,{slot=item.slot,item=candidate,id=item.id})
			end
			assert(not gear[2] or not gear[2].slot:match("^Weapon"),"Only one weapon replacement supported")
		end
		local function calculate(change)
			if gear[1] then change.repSlotName,change.repItem=gear[1].slot,gear[1].item end
			if gear[2] then change.extraGear={[gear[2].slot]=gear[2].item} end
			return calc(change,true,nil,false)
		end
		local row=measure(build,root,calculate,r.baseline,plan,stat)
		row.attributeDeficit=math.max(0,-row.stats.AttributeMargin)
		row.pointsNeeded=math.max(0,-row.saved)
		row.violations={}
		for key,v in pairs(r.limits) do
			if not qualifies(row.stats,{[key]=v}) then row.violations[key]={min=v,actual=row.stats[key]} end
		end
		for key,v in pairs(r.ceilings or {}) do
			if not row.stats[key] or row.stats[key]>v+1e-12*math.max(1,v) then row.violations[key]={max=v,actual=row.stats[key]} end
		end
		row.meetsTargets=qualifies(row.stats,r.limits,r)
		return row
	end
	job.co=coroutine.create(function()
		if plans then
			r.total=#plans
			for i,plan in ipairs(plans) do
				local ok,row=pcall(test,plan)
				if not ok then row={error=tostring(row)} end
				row.index=i
				if type(plan)=="table" and type(plan.label)=="string" then row.label=plan.label end
				r.results[i],r.completed=row,i
				coroutine.yield()
			end
		else
			local ranked=discovery.scan(build,r,editable,function(plan) return measure(build,root,calc,r.baseline,plan,stat) end,query)
			for i=1,math.min(limit or 50,#ranked) do
				local row=ranked[i].summary
				row.passives={}
				for _,id in ipairs(row.endpoints) do
					local node=build.spec.nodes[id]
					table.insert(row.passives,{id=id,name=node.dn,stats=node.sd})
				end
				r.results[i]=row
			end
			r.completed,r.total=#ranked,#ranked
		end
		r.status="complete"
	end)
	build.simJob,build.simReport=job,r
	return r
end

function sim.diagnose(build,interactive,objective)
	assert(not build.buildFlag and not build.simJob and not build.assistantTreeAnalysis,"Wait for calculations to finish")
	local spec=build.spec
	assert((spec.allocMode or 0)==0,"Choose the shared passive tree")
	local root=assert(spec.nodes[spec.curClass.startNodeId])
	local calc,out=build.calcsTab:GetMiscCalculator()
	local report={status="searching",diagnostics=true,baseline=metrics(out),completed=0,outputRevision=build.outputRevision,results={}}
	local job={revision=build.outputRevision,spec=spec,interactive=interactive,objective=objective}
	job.co=coroutine.create(function()
		report.dependencies=discovery.inspect(build).dependencies
		report.affinities=build.calcsTab.mainEnv.affinities
		discovery.audit(build,report,calc,metrics)
		diagnostics.run(build,report,out,editable,shortcuts(build,root),function(plan)
			return measure(build,root,calc,report.baseline,plan)
		end,function(slot,item)
			local stats=metrics(calc({repSlotName=slot,repItem=item},true,nil,false))
			local delta={}
			for key,value in pairs(stats) do if report.baseline[key] then delta[key]=value-report.baseline[key] end end
			return {add={},remove={},saved=0,stats=stats,delta=delta}
		end)
		report.status="complete"
	end)
	build.simJob,build.simReport=job,report
	return report
end

function sim.start(build, plans, interactive, stat, protect, depth, combined)
	assert(not build.buildFlag and not build.assistantTreeAnalysis and not build.simJob,"Wait for calculation to finish")
	assert((build.spec.allocMode or 0)==0,"Choose the shared passive tree")
	if plans then assert(type(plans)=="table" and #plans>0 and #plans<=250,"Provide 1 to 250 plans") end
	local calc, output = build.calcsTab:GetMiscCalculator()
	local root = assert(build.spec.nodes[build.spec.curClass.startNodeId],"Missing class start")
	local job = {revision=build.outputRevision, spec=build.spec, interactive=interactive}
	if stat then job.locks=locksModule.resolve(build,type(protect)=="table" and protect.locks,editable) end
	if stat and type(protect)=="table" and protect.keepNotables then
		for id,node in pairs(build.spec.allocNodes) do
			if node.type=="Notable" then job.locks.nodes[id]=true end
		end
	end
	local report = {status="searching",baseline=metrics(output),results={},completed=0,outputRevision=build.outputRevision}
	if job.locks then
		report.lockCounts={}
		for _,kind in ipairs({"nodes","slots","groups"}) do
			local count=0
			for _ in pairs(job.locks[kind]) do count=count+1 end
			report.lockCounts[kind]=count
		end
		report.lockCounts.nodes=report.lockCounts.nodes-#job.locks.targets
	end
	local exhaustive=stat and type(protect)=="table" and protect.treeSearch=="Exhaustive"
	if stat then report.treeSearch=exhaustive and "Exhaustive" or "Balanced" end
	local candidateBuild, projectedOutput = build, output
	if stat and type(protect)=="table" and protect.targetLevel~=nil then
		report.currentLevel,report.targetLevel=build.characterLevel,protect.targetLevel
		report.pointBudget,report.pointDelta=levels.budget(build,report.targetLevel)
		job.locks.pointDelta=report.pointDelta
		candidateBuild,calc,projectedOutput=levels.project(build,report.targetLevel)
	end
	if stat and #job.locks.path>0 then
		report.required=job.locks.targets
		report.requiredCost=#job.locks.path
	end
	if stat then build.wholeStat=stat end
	if combined then report.shortlist={} report.phase="Tree" end
	if stat then report.baseline.Objective=data.powerStatList.GetFromOutput(output,stat) end
	if stat then
		report.limits=constraints(report.baseline,protect)
		report.targetStat=stat.stat
		report.targetKeys=targets.resolve(report.baseline,report.limits,type(protect)=="table" and protect.targets,report)
		if report.targetKeys then
			job.loss=function(stats) return targets.loss(report,stats) end
		end
		job.score=function(row) return targets.score(report,row) end
		job.improves=function(row)
			-- Mana before Life can exchange equal amounts of Life and Mana.
			-- Surface a useful zero-cost reassignment even when EHP is flat.
			if row.surplus and not row.jewel and #row.add==0 and #row.remove==0
				and row.stats[row.surplus]>report.baseline[row.surplus] then
				local score=job.score(row)
				if report.weighted then row.score=score end
				if math.abs(score)<=1e-10 then return true end
			end
			if not report.weighted then return row.gain>0 end
			row.score=job.score(row)
			return row.score>1e-12
		end
		job.better=function(a,b)
			local x,y=a.gain,b.gain
			if report.weighted then
				x,y=job.score(a),job.score(b)
			elseif job.loss then
				local scale=math.abs(report.baseline.Objective)
				x=x-scale*job.loss(a.stats)
				y=y-scale*job.loss(b.stats)
			end
			if x~=y then return x>y end
			if a.gain~=b.gain then return a.gain>b.gain end
			return (a.stats.TotalEHP or 0)>(b.stats.TotalEHP or 0)
		end
	end
	if stat then
		if type(protect)~="table" or protect.fixAttributes~=false then
			report.limits.AttributeMargin=0
			local mode=type(protect)=="table" and protect.attributeMode or "Auto"
			assert(mode=="Auto" or mode=="Repair" or attrNames[mode],"Invalid attribute mode")
			report.attributeMode=mode
			job.repair={limits=report.limits,ceilings=report.ceilings or {},donors={},stat=stat.stat,
				mode=mode,cache={},locked=job.locks.nodes,score=job.score,
				valid=function(stats) return qualifies(stats,report.limits,report) end}
			for id,n in pairs(build.spec.allocNodes) do
				if editable(build,n) and n.isAttribute and not job.locks.nodes[id] then
					for key,name in pairs(attrNames) do
						if n.dn==name then table.insert(job.repair.donors,{key=key,n=n}) end
					end
				end
			end
			table.sort(job.repair.donors,function(a,b)
				if a.key==b.key then return a.n.id<b.n.id end
				if stat.stat=="TotalEHP" and (a.key=="Str" or b.key=="Str") then return b.key=="Str" end
				return a.key<b.key
			end)
			job.locks.repair=report.baseline.AttributeMargin<0
			job.locks.balance=mode~="Repair" and #job.repair.donors>0
		end
		job.gap=requirements.scorer(report.baseline,report.limits,report.targetKeys)
		if report.targetKeys then
			local floors=job.gap
			job.gap=function(stats)
				local gap=floors and floors(stats) or 0
				for key,cap in pairs(report.ceilings) do
					gap=gap+math.max(0,(stats[key] or 0)-cap)/math.max(1,cap)
				end
				return gap
			end
		end
		if job.gap then
			report.needsUtility=job.gap(report.baseline)>0
			job.locks.needsUtility=report.needsUtility
			depth=depth or math.min(12,build.calcsTab.nodePowerMaxDepth or 12)
		end
	end
	if stat and job.locks.repair then report.needsUtility=true end
	if stat and report.limits.RagePerMeleeHit then
		job.locks.combined=combined
		job.locks.rageDeficit=report.limits.RagePerMeleeHit-report.baseline.RagePerMeleeHit
		report.needsRage=job.locks.rageDeficit>0
	end
	job.co = coroutine.create(function()
		local scores
		if stat then
			depth=depth or math.min(12,build.calcsTab.nodePowerMaxDepth or 12)
			scores={}
			for _,n in pairs(build.spec.nodes) do
				if editable(build,n) and (n.alloc or (n.path and #n.path<=(exhaustive and 12 or depth))) then
					local candidate=(report.targetLevel or exhaustive) and not n.alloc and plannedNode(build.spec,n) or n
					local change=n.alloc and {removeNodes={[n]=true}} or {addNodes={[candidate]=true}}
					local out=calc(change,stat.stat=="FullDPS" or (report.rules and report.rules.Damage~=nil) or false,nil,not stat.requiresEHP and not job.gap)
					scores[n]={singleStat=build.calcsTab:CalculatePowerStat(stat,out,projectedOutput)}
					if exhaustive then report.scanning=(report.scanning or 0)+1 end
					if exhaustive and n.alloc and not n.isAttribute then
						for _,key in ipairs({"BannerAllyMagnitude","BannerGloryTotal","PresenceRadiusMetres","SpiritUnreserved","EnergyShieldRegenRecovery","LifeRegenRecovery"}) do
							if (report.limits[key] or key=="BannerGloryTotal" and (report.limits.DefianceBannerPlayerUsesPerTick or report.limits.DefianceBannerPlayerReplacementUsesPerTick)
								or key=="BannerAllyMagnitude" and report.limits.DefianceBannerPlayerAllyMagnitude)
								and (out[key] or 0)<(projectedOutput[key] or 0) then scores[n].support=true end
						end
					end
					if job.gap then
						local values=metrics(out)
						scores[n].utility=job.gap(report.baseline)-job.gap(values)
						-- An expiry refund can protect replacement ticks without changing passive gain.
						if exhaustive and n.alloc and report.limits.DefianceBannerPlayerReplacementUsesPerTick then
							for _,name in ipairs({"Defiance","War","Dread"}) do
								local key=name.."BannerPlayerReplacementUsesPerTick"
								if values[key]<report.limits[key] then scores[n].support=true end
							end
						end
						if job.loss then
							local loss=job.loss(values)
							if report.weighted then
								scores[n].singleStat=scores[n].singleStat-math.max(1,math.abs(report.baseline.Objective))*loss
							else
								scores[n].utility=scores[n].utility-loss
							end
							if not n.alloc then
								for _,key in ipairs(report.targetKeys) do
									if key~=stat.stat and (values[key] or 0)>report.baseline[key] then
										scores[n].recovery=true
									end
								end
							end
						end
					end
					coroutine.yield()
				end
			end
		end
		report.scanning=nil
		if stat and (combined or exhaustive) then
			report.dependencies=discovery.inspect(build).dependencies
			if exhaustive or #report.dependencies>0 then
				local base=metrics(projectedOutput)
				base.Objective=data.powerStatList.GetFromOutput(projectedOutput,stat)
				local ranked=discovery.scan(build,report,editable,function(plan)
					return measure(build,root,calc,base,plan,stat)
				end,nil,not exhaustive)
				job.locks.globalSeeds=discovery.seeds(ranked,report)
			end
		end
		local work,extend
		if stat then
			local mode=type(protect)=="table" and protect.jewelMode or "Realistic"
			assert(mode=="Owned" or jewels.tiers[mode] or mode=="Off","Unknown jewel mode")
			local choices=mode~="Off" and jewels.placements(build,stat,mode,math.min(12,depth or build.calcsTab.nodePowerMaxDepth or 12),calc,job.locks.slots,type(protect)=="table" and protect.radiusSearch or "Balanced",scores,report,editable) or {}
			report.jewelMode=mode
			report.jewelChoices=#choices
			work,extend=redistribute(build,root,stat,scores,depth,choices,job.locks)
			report.branchPlans=job.locks.branchPlans or 0
			if report.required and #work==0 and not exhaustive then
				error("Required paths need "..report.requiredCost.." points. No connected, equal-cost refund found. Unlock more passives or reduce requirements.")
			end
		else work=plans or shortcuts(build,root) end
		report.objective=stat and stat.label
		local partial={}
		local function evaluate(i)
			local ok, row = pcall(measure,build,root,calc,report.baseline,work[i],stat,job.repair)
			if ok then
				row.index=i
				row.rebuild=work[i].rebuild
				row.cluster=work[i].cluster
				if stat then
					row.gain=row.delta.Objective
				end
				row.round=report.round
				if job.gap and report.needsUtility and math.abs(row.gain)<math.huge then
					local gap=job.gap(row.stats)
					if gap>0 and gap<job.gap(report.baseline) then
						partial[#partial+1]={gap=gap,index=i,gain=row.gain}
					end
				end
				if combined and math.abs(row.gain)<math.huge then table.insert(report.shortlist,row) end
				if not stat or ((job.improves(row) or report.targetLevel or report.required or report.needsRage or report.needsUtility) and math.abs(row.gain)<math.huge and qualifies(row.stats,report.limits,report)) then
					table.insert(report.results,row)
				end
			else
				report.errors = report.errors or {}
				table.insert(report.errors,{index=i,error=tostring(row)})
			end
			report.completed=i
			coroutine.yield()
		end
		for round=1,3 do
			report.round=round
			report.total,report.status=math.min(#work,stat and 400 or 250),"calculating"
			for i=report.completed+1,report.total do evaluate(i) end
			if not stat then break end
			table.sort(report.results,job.better)
			if round==3 or #work>=400 then break end
			local count=0
			if #partial>0 then
				table.sort(partial,function(a,b)
					if a.gap~=b.gap then return a.gap<b.gap end
					return a.gain>b.gain
				end)
				for i=1,math.min(3,#partial) do extend(work[partial[i].index]) end
				partial={}
			end
			for _,row in ipairs(report.results) do
				if row.round==round then
					extend(work[row.index])
					count=count+1
					if count==5 then break end
				end
			end
			if #work==report.completed then break end
		end
		if exhaustive then
			-- Keep the normal three rounds intact, including the jewel search.
			for i=#work,report.completed+1,-1 do work[i]=nil end
			local seen={}
			local function signature(plan)
				table.sort(plan.add)
				table.sort(plan.remove)
				return table.concat(plan.add,",").."/"..table.concat(plan.remove,",")
			end
			for _,plan in ipairs(work) do if not plan.placement then seen[signature(plan)]=true end end
			report.rebuildCount=0
			report.status,report.total="rebuilding",nil
			rebuild.search(build,root,job.locks,scores,editable,report,function(plan)
				local key=signature(plan)
				if seen[key] then return end
				seen[key]=true
				work[#work+1]=plan
				report.rebuildCount=report.rebuildCount+1
			end)
			report.status,report.total,report.round="calculating",#work,4
			for i=report.completed+1,#work do evaluate(i) end
			table.sort(report.results,job.better)
		end
		if combined then
			whole.search(candidateBuild,job,report,stat,work,gear,supports,metrics,qualifies,function(plan,calculator)
				return measure(build,root,calculator,report.baseline,plan,stat,job.repair)
			end)
		end
		if stat and #report.results==0 then
			report.message=requirements.tickWarning(report.baseline,report.limits)
		end
		report.status="complete"
	end)
	build.simJob, build.simReport = job, report
	return report
end

function sim.jewels(build,stat,inputs,depth,interactive)
	return jewels.start(build,stat,inputs,depth,interactive,metrics)
end

function sim.gear(build,stat,inputs,interactive)
	return gear.start(build,stat,inputs,interactive,metrics)
end
function sim.openGear(build)
	gear.open(build,sim.gear)
end

local comparison=LoadModule("Modules/AssistantComparison")
local resultsView=LoadModule("Modules/AssistantResults")
local function preview(build,r,entry)
	local controls,index={},entry and entry.index or 1
	local detailPage=false
	local function stale()
		return build.simReport~=r or r.outputRevision~=build.outputRevision or build.buildFlag
			or build.simJob~=nil or (build.spec.allocMode or 0)~=0
	end
	local function page()
		if entry then entry.index=index end
		local row=r.results[index]
		local points=row.saved and (row.saved<0 and (-row.saved).." points spent" or row.saved.." points saved")
		local planType=r.whole and "Whole build" or r.supports and ("Skill group "..r.group) or r.gear and row.slot
			or r.jewels and (row.slot.."  |  "..row.cost.." extra points") or "Passive tree"
		if r.targetLevel then
			local used=r.pointBudget-r.pointDelta-row.saved
			points=string.format("Level %d -> %d  |  %d / %d points",r.currentLevel,r.targetLevel,used,r.pointBudget)
		elseif r.attributeKey then
			points=string.format("%d travel attribute changes  |  %d splits checked",#row.attributes,r.completed)
		end
		controls.title.label=string.format("^xE0C080Option %d of %d^7    |    %s%s",index,#r.results,planType,points and ("    |    "..points) or "")
		local list,summary=resultsView.compare(r,row,controls.unchanged.state)
		controls.summary.label=resultsView.summary(r,summary)
		controls.stats.list=list
		controls.stats.selIndex,controls.stats.selValue=nil,nil
		controls.stats.controls.scrollBarV.offset=0
		if detailPage then
			controls.details:SetText(resultsView.details(build,r,row,requirements.describe))
			controls.details.controls.scrollBarV.offset=0
			controls.details.controls.scrollBarH.offset=0
		end
	end
	controls.title=new("LabelControl"):LabelControl(nil,{0,29,0,17},"")
	controls.summary=new("LabelControl"):LabelControl(nil,{0,54,0,15},"")
	local anchor={"TOPLEFT",nil,"TOPLEFT"}
	controls.statTab=new("ButtonControl"):ButtonControl(anchor,{16,81,132,24},"Stat comparison",function() detailPage=false page() end)
	controls.statTab.locked=function() return not detailPage end
	controls.detailTab=new("ButtonControl"):ButtonControl(anchor,{155,81,110,24},"Plan details",function() detailPage=true page() end)
	controls.detailTab.locked=function() return detailPage end
	controls.unchanged=new("CheckBoxControl"):CheckBoxControl(anchor,{654,84,18},"Show unchanged",page)
	controls.unchanged.labelRight=true
	controls.unchanged.shown=function() return not detailPage end
	controls.stats=new("ListControl"):ListControl(nil,{0,115,788,305},20,"VERTICAL",false)
	controls.stats.colLabels=true
	controls.stats.colList={
		{label="Stat",width=252}, {label="Before",width=96}, {label="After",width=96},
		{label="Change",width=102}, {label="Protection or target",width=222},
	}
	controls.stats.shown=function() return not detailPage end
	controls.noStats=new("LabelControl"):LabelControl(nil,{0,155,0,16},"No changed stats to display.")
	controls.noStats.shown=function() return not detailPage and #controls.stats.list==0 end
	function controls.stats:GetRowValue(column,_,value)
		return value.cells[column]
	end
	function controls.stats:AddValueTooltip(tooltip,_,value)
		tooltip:Clear(true)
		tooltip:AddLine(16,value.label)
		tooltip:AddLine(14,"Before "..value.cells[2].."  |  After "..value.cells[3].."  |  Change "..value.cells[4])
		if value.protection~="" then tooltip:AddLine(14,value.protection) end
	end
	controls.details=new("EditControl"):EditControl(nil,{0,115,788,305},"",nil,"%Z",nil,nil,16)
	controls.details.readOnly=true
	controls.details.inactiveCol="^7"
	controls.details.shown=function() return detailPage end
	controls.note=new("LabelControl"):LabelControl(nil,{0,433,0,14},"Fixed-level estimate. Check attributes and equipment after applying. Ctrl+Z undoes the swap.")
	local function button(x,label,action)
		return new("ButtonControl"):ButtonControl(nil,{x,460,105,22},label,action)
	end
	if entry then
		controls.compare=button(-242,"Compare",function()
			comparison.open(entry,function(i) index=i page() end)
		end)
		controls.map=button(242,"Show tree",function()
			local marks=comparison.markers(r.results[index])
			main:ClosePopup()
			build.viewMode="TREE"
			build.treeTab.planOverlay={spec=build.spec,revision=build.outputRevision,marks=marks,
				back=function() preview(build,r,entry) end}
			local n=build.spec.nodes[next(marks)]
			if n then build.treeTab.jumpToNode,build.treeTab.jumpToX,build.treeTab.jumpToY=true,n.x,n.y end
		end)
		controls.map.enabled=function() return not stale() and next(comparison.markers(r.results[index]))~=nil end
		controls.compare.width,controls.map.width=99,99
	end
	controls.prev=button(entry and -144 or -177,"Previous",function() index=index-1 page() end)
	controls.prev.enabled=function() return index>1 end
	controls.next=button(entry and -48 or -59,"Next",function() index=index+1 page() end)
	controls.next.enabled=function() return index<#r.results end
	controls.apply=button(entry and 48 or 59,"Apply",function()
		main:ClosePopup()
		local ok,err=pcall(sim.apply,build,r,r.results[index],true)
		if not ok then main:OpenMessagePopup("Build change",tostring(err))
		elseif r.whole or r.results[index].jewel or r.results[index].attributes or r.targetLevel then
			local actions={}
			actions.note=new("LabelControl"):LabelControl(nil,{0,32,0,15},"PoB verified the preview. Ctrl+Z in Tree undoes the plan before further edits.")
			actions.undo=new("ButtonControl"):ButtonControl(nil,{-60,65,105,22},"Undo plan",function()
				main:ClosePopup()
				if not sim.undoWhole(build) then main:OpenMessagePopup("Undo","Build changed since applying the plan.") end
			end)
			actions.keep=new("ButtonControl"):ButtonControl(nil,{60,65,105,22},"Keep",function() main:ClosePopup() end)
			main:OpenPopup(550,105,r.attributeKey and "Attributes applied" or r.targetLevel and "Level and plan applied" or r.whole and "Whole build applied" or "Tree and jewel applied",actions,nil,"keep","keep")
		end
	end)
	controls.close=button(entry and 144 or 177,"Close",function() main:ClosePopup() end)
	if entry then
		for _,key in ipairs({"prev","next","apply","close"}) do controls[key].width=92 end
	end
	controls.apply.enabled=function() return not r.readOnly and not stale() and canApply(r.results[index],true) end
	if r.whole or (not r.jewels and not r.supports and not r.gear) then
		local function planned()
			local j=r.results[index].jewel
			return j and j.mode~="Owned"
		end
		controls.apply.label=function() return planned() and "Apply plan" or "Apply" end
		controls.note.label=function()
			if stale() then return "History only. The build changed. Run a new search to apply changes." end
			if planned() then
				return (r.targetLevel and "Level "..r.targetLevel..". " or "").."Creates and equips a simulated jewel in PoB. Ctrl+Z undoes the plan."
			end
			if r.targetLevel and controls.apply.enabled() then return "Apply sets level "..r.targetLevel.." (Manual). Check gear and gem levels. Ctrl+Z undoes the plan." end
			return controls.apply.enabled() and "Check requirements and costs. Ctrl+Z in Tree undoes the entire plan."
				or "Missing jewel data. Run the search again."
		end
	elseif r.supports then
		controls.note.label="Check socket availability, attributes and mana costs. Ctrl+Z in Skills undoes the change."
	elseif r.gear then
		controls.note.label="Preview only. Modifier effects can overlap. Check requirements before equipping."
		controls.apply.label="View item"
		controls.apply.enabled=function() return not build.itemsTab.displayItem end
		controls.apply.onClick=function()
			local row=r.results[index]
			main:ClosePopup()
			build.viewMode="ITEMS"
			build.itemsTab:SetDisplayItem(row.itemId and build.itemsTab.items[row.itemId] or new("Item"):Item(row.raw))
		end
	elseif r.jewels then
		controls.note.label="Preview only. Each comparison assumes a spare copy. Modifier effects can overlap."
		controls.apply.label="Find socket"
		controls.apply.onClick=function()
			local n=build.spec.nodes[r.results[index].targetId]
			main:ClosePopup()
			build.treeTab.jumpToNode,build.treeTab.jumpToX,build.treeTab.jumpToY=true,n.x,n.y
		end
	end
	if not (r.gear or r.supports or r.jewels or r.readOnly) then
		controls.saveTree=new("ButtonControl"):ButtonControl(nil,{0,489,190,23},"Save as new tree",function()
			local row=r.results[index]
			local dialog={}
			local name=(r.objective or "Optimised").." - Option "..index
			local used={}
			for _,spec in ipairs(build.treeTab.specList) do used[(spec.title or "Default"):lower()]=true end
			local base,n=name,2
			while used[name:lower()] do name=base.." ("..n..")" n=n+1 end
			dialog.name=new("EditControl"):EditControl(nil,{0,32,410,22},name,nil,"[%c{}]",80)
			dialog.note=new("LabelControl"):LabelControl(nil,{0,65,0,14},
				row.jewel and row.jewel.mode~="Owned" and "Adds a simulated jewel to your items. The original tree keeps its jewels."
				or "Switches to the new tree. Save the build to keep both trees.")
			dialog.save=new("ButtonControl"):ButtonControl(nil,{-65,91,120,22},"Create tree",function()
				local ok,err=pcall(sim.saveTree,build,r,row,dialog.name.buf)
				if not ok then return main:OpenMessagePopup("Save as new tree",tostring(err)) end
				main:ClosePopup()
				main:ClosePopup()
				build.viewMode="TREE"
			end)
			dialog.cancel=new("ButtonControl"):ButtonControl(nil,{65,91,120,22},"Cancel",function() main:ClosePopup() end)
			main:OpenPopup(500,128,"Save as new tree",dialog,"save","name","cancel")
		end)
		controls.saveTree.enabled=function()
			return not stale() and canApply(r.results[index],true) and not treeRestriction(build,r,r.results[index])
		end
		controls.saveTree.tooltipText=function()
			return treeRestriction(build,r,r.results[index]) or "Keep the original and open a named copy with these passives and jewels."
		end
	end
	page()
	main:OpenPopup(820,controls.saveTree and 525 or 496,r.objective or "Check Pathing",controls,nil,nil,"close")
end

function sim.history(build)
	local controls={}
	local history=build.spec.optimisationHistory or {}
	for i,entry in ipairs(history) do
		local r=entry.report
		local label=string.format("%s   %s   |   %s   |   %d options   |   %s",entry.time,
			(r.rebuildCount and "Exhaustive " or "")..(r.whole and "Whole build" or "Tree"),r.objective,#r.results,
			entry.revision==build.outputRevision and "Current" or "Review only")
		controls[i]=new("ButtonControl"):ButtonControl(nil,{0,30+(i-1)*30,560,24},label,function()
			main:ClosePopup()
			main:ClosePopup()
			if entry.revision==build.outputRevision then
				build.simReport,build.wholeStat=r,entry.stat
			end
			preview(build,r,entry)
		end)
	end
	controls.close=new("ButtonControl"):ButtonControl(nil,{0,36+#history*30,110,22},"Back",function() main:ClosePopup() end)
	main:OpenPopup(592,72+#history*30,"Recent optimisations",controls,nil,nil,"close")
end

function sim.step(build)
	local job, r = build.simJob, build.simReport
	if not job then return end
	if job.spec~=build.spec or job.revision~=build.outputRevision or (build.spec.allocMode or 0)~=0 then
		r.status="cancelled"
		r.message=job.spec~=build.spec and "The active tree changed."
			or (build.spec.allocMode or 0)~=0 and "The tree switched to weapon-set allocation."
			or "The build recalculated during the search."
	else
		local ok, msg = coroutine.resume(job.co)
		if ok and coroutine.status(job.co)~="dead" then return end
		if not ok then r.status,r.error="failed",tostring(msg) end
	end
	build.simJob=nil
	if not job.interactive then return end
	if r.status=="complete" and r.clusters then return discovery.open(build,r) end
	if r.status=="complete" and r.diagnostics then return diagnostics.open(build,r,sim.openAttributes,function()
		local stat=job.objective
		if not stat then for _,s in ipairs(data.powerStatList) do if s.stat=="TotalEHP" then stat=s break end end end
		sim.explore(build,stat,nil,100,true)
	end) end
	if r.status=="complete" and r.attributeKey and r.message then return main:OpenMessagePopup("Attributes",r.message) end
	if r.status=="complete" and #r.results>0 then
		if not job.locks then return preview(build,r) end
		local history=build.spec.optimisationHistory or {}
		build.spec.optimisationHistory=history
		local entry={report=r,stat=build.wholeStat,revision=r.outputRevision,index=1,time=os.date("%H:%M:%S")}
		table.insert(history,1,entry)
		history[11]=nil
		return preview(build,r,entry)
	end
	local lines = {}
	if r.status~="complete" then lines={r.error or ("Search cancelled. "..(r.message or "").." Run the search again.")}
	elseif r.targetLevel then lines[1]="No tested plan fits level "..r.targetLevel.." and your limits. Check locks and current-stat minimums."
	elseif r.limits and r.limits.AttributeMargin and r.baseline.AttributeMargin<0 and #r.results==0 then
		lines[1]="No tested plan met the attribute requirements and all other limits."
		for _,key in ipairs({"Str","Dex","Int"}) do
			local needed=r.baseline["Req"..key]
			if needed>r.baseline[key] then lines[#lines+1]=attrNames[key].." required "..needed..", current "..r.baseline[key] end
		end
		lines[#lines+1]="Check locked travel nodes and Keep current attributes."
	elseif r.message and #r.results==0 then lines[1]="That's an interesting allocation. No tested plan met every limit."
	elseif r.needsUtility and #r.results==0 then lines[1]="No tested plan met all mechanical requirements. Check the main skill, search depth and available refunds."
	elseif r.needsRage and #r.results==0 then lines[1]="No tested plan met the Rage minimum and other limits. Check available refunds and the 12-point search range."
	elseif r.required and #r.results==0 then lines[1]="No tested plan met all required passives and minimums."
	elseif #r.results==0 then lines[#lines+1]=r.objective and "No improving swap found within these limits." or "No supported shorter route found." end
	if r.status=="complete" and r.message then lines[#lines+1]=r.message end
	for _,note in ipairs(r.notes or {}) do lines[#lines+1]=note end
	if r.radiusSearch and r.radiusSearch.tested>0 then lines[#lines+1]=r.radiusSearch.mode.." radius placements checked "..r.radiusSearch.tested..", skipped "..r.radiusSearch.skipped end
	if r.rebuildCount then lines[#lines+1]="Exhaustive search tested "..r.rebuildCount.." additional tree allocations." end
	if r.errors and #r.errors>0 then lines[#lines+1]=#r.errors.." candidates skipped. "..r.errors[1].error end
	main:OpenMessagePopup(r.objective or "Check Pathing",table.concat(lines,"\n"))
end
return sim
