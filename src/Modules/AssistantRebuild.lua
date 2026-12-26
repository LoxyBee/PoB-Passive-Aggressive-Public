-- Build connected alternatives from the class start. Distances here are
-- independent of the current allocation, unlike PassiveSpec's node.path.
local function search(build,root,locks,scores,editable,report,submit)
	local spec=build.spec
	local graph,required,optional,original={},{},{},{}
	local budget=locks.pointDelta or 0
	local seed=17
	local function random()
		seed=seed*16807%2147483647
		return seed/2147483647
	end
	local function byId(a,b) return a.id<b.id end
	for _,n in pairs(spec.nodes) do
		if not n.ascendancyName and not n.isQuestReward and (n.allocMode or 0)==0 then
			local can=editable(build,n) and not n.isMultipleChoiceVariant
			if n.alloc or (can and n.type~="Mastery") then graph[n]={} end
			if n.alloc then
				original[#original+1]=n
				budget=budget+1
				if not can or locks.nodes[n.id] then required[n]=true
				else optional[#optional+1]=n end
			end
		end
	end
	for id in pairs(locks.nodes) do
		if spec.nodes[id] and not spec.nodes[id].isQuestReward then required[spec.nodes[id]]=true end
	end
	for n,links in pairs(graph) do
		for _,v in ipairs(n.linked) do
			if graph[v] and n.type~="Mastery" then links[#links+1]=v end
			if n.alloc and v.alloc and (v.allocMode or 0)~=0 then required[n]=true end
		end
		table.sort(links,byId)
	end
	table.sort(optional,byId)
	table.sort(original,byId)
	local cores,seen={},{}
	-- Connect the nearest outstanding anchor at each step. Vary the anchors
	-- and temporarily close corridors to expose longer alternative routes.
	local function connect(round,release)
		local goals,blocked={},{}
		for n in pairs(required) do goals[n]=true end
		for _,n in ipairs(optional) do
			local power=scores[n]
			if release and not release[n] then goals[n]=true end
			local endpoint=round<=3 and #(n.depends or {})==1 and not n.isAttribute
			if not release and power and (power.support or endpoint and (round==1 or n.type=="Notable" and round==2)
				or n.type=="Keystone" and power.singleStat<0
				or round>3 and n.type=="Notable" and power.singleStat<0 and random()<0.55
				or round%4==0 and power.singleStat<0 and random()<0.25) then goals[n]=true end
			if round>3 and not goals[n] and #graph[n]>1 and random()<0.035 then blocked[n]=true end
		end
		if round%3==0 then
			for _,n in ipairs(optional) do
				if not goals[n] and n.type=="Normal" and not n.isAttribute then blocked[n]=nil end
			end
		end
		local list,taken={root},{[root]=true}
		goals[root]=nil
		while next(goals) do
			local parent,q={},{}
			for _,n in ipairs(list) do parent[n]=n q[#q+1]=n end
			local found
			for i,n in ipairs(q) do
				if goals[n] then found=n break end
				for _,v in ipairs(graph[n]) do
					if not parent[v] and not blocked[v] then parent[v]=n q[#q+1]=v end
				end
				if i%512==0 then coroutine.yield() end
			end
			if not found then return end
			while not taken[found] do
				taken[found]=true
				list[#list+1]=found
				goals[found]=nil
				found=parent[found]
			end
			if #list>budget then return end
		end
		table.sort(list,byId)
		local ids={}
		for i,n in ipairs(list) do ids[i]=n.id end
		local key=table.concat(ids,",")
		if not seen[key] then
			seen[key]=true
			cores[#cores+1]={list=list,taken=taken}
		end
	end
	-- Reconnect the class start separately as well. A full rebuild can
	-- change several distant wheels at once and miss a useful starting route.
	for _,first in ipairs(graph[root]) do
		if first.alloc then
			local prev,cur=root,first
			local release={}
			while cur and not required[cur] and not release[cur] do
				local nextNode
				for _,v in ipairs(graph[cur]) do
					if v.alloc and v~=prev then
						if nextNode then nextNode=nil break end
						nextNode=v
					end
				end
				if not nextNode then break end
				release[cur]=true
				prev,cur=cur,nextNode
			end
			if next(release) then
				connect(1,release)
				for _,leaf in ipairs(optional) do
					if #(leaf.depends or {})==1 and not release[leaf] and not scores[leaf].support then
						release[leaf]=true
						connect(1,release)
						release[leaf]=nil
						coroutine.yield()
						if #cores>=10 then break end
					end
				end
			end
		end
	end
	for round=1,96 do
		connect(round)
		coroutine.yield()
		if #cores>=36 then break end
	end
	report.rebuildCores=#cores
	-- Price whole paths and count shared connectors only once. The actual
	-- calculator, not these estimates, decides eligibility and final ranking.
	for _,core in ipairs(cores) do
		local parent,q,paths,dist={},{},{},{}
		for _,n in ipairs(core.list) do parent[n]=n q[#q+1]=n dist[n]=0 end
		for index,n in ipairs(q) do
			if index%512==0 then coroutine.yield() end
			if dist[n]<budget-#core.list then
				for _,v in ipairs(graph[n]) do
					if not parent[v] then
						parent[v]=n dist[v]=dist[n]+1 q[#q+1]=v
						local power=scores[v]
						if power and (power.singleStat*(v.alloc and -1 or 1)>0 or (power.utility or 0)>0 or power.recovery) then
							local path,cur={},v
							while not core.taken[cur] do path[#path+1]=cur cur=parent[cur] end
							paths[#paths+1]=path
						end
					end
				end
			end
		end
		local function fill(first,trial)
			local taken,extra={},{}
			local remaining=budget-#core.list
			local function add(path)
				for _,v in ipairs(path) do
					if not taken[v] then
						taken[v]=true extra[#extra+1]=v remaining=remaining-1
					end
				end
			end
			if first then add(first) end
			local weights={}
			local function value(v)
				if weights[v] then return weights[v] end
				local power=scores[v]
				local gain=power and power.singleStat*(v.alloc and -1 or 1) or 0
				if trial%3==1 and power and power.support then gain=gain+math.abs(report.baseline.Objective)*0.05 end
				weights[v]=gain*(trial==0 and 1 or 0.4+random()*1.2)
				return weights[v]
			end
			while remaining>0 do
				local best,score=nil,-math.huge
				for _,path in ipairs(paths) do
					if not taken[path[1]] then
						local cost,gain=0,0
						for _,v in ipairs(path) do
							if not taken[v] then cost=cost+1 gain=gain+value(v) end
						end
						if cost<=remaining and gain/cost>score then best,score=path,gain/cost end
					end
				end
				if not best then return end
				add(best)
				if #extra%8==0 then coroutine.yield() end
			end
			local plan={add={},remove={},rebuild=true}
			for _,n in ipairs(core.list) do if not n.alloc then table.insert(plan.add,n.id) end end
			for _,n in ipairs(extra) do if not n.alloc then table.insert(plan.add,n.id) end end
			for _,n in ipairs(original) do
				if not core.taken[n] and not taken[n] then table.insert(plan.remove,n.id) end
			end
			if #plan.add+#plan.remove>0 then submit(plan) end
		end
		for trial=0,math.min(180,#paths*2+10) do
			fill(trial>0 and paths[trial] or nil,trial)
			if report.rebuildCount>=4096 then return end
			if trial%4==0 then coroutine.yield() end
		end
	end
end
return {search=search}
