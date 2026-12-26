-- Keep graph objects private. Reports cross the JSON bridge.
local discovery={}
local capacities={"EnemyCurseLimit","EnemyMarkLimit"}
local function sources(build,key)
	local rows={}
	for _,entry in ipairs(build.calcsTab.mainEnv.modDB:Tabulate(nil,nil,key)) do
		local m=entry.mod
		local v=entry.value
		if type(v)=="number" or type(v)=="boolean" or type(v)=="string" then
			rows[#rows+1]={source=m.source or "Unknown",kind=m.type,value=v}
		end
	end
	return rows
end

function discovery.inspect(build,query)
	local result={sources={},dependencies={},margins={},affinities=build.calcsTab.mainEnv.affinities}
	local out=build.calcsTab.mainOutput
	for _,key in ipairs({"Str","Dex","Int"}) do result.margins[key]=(out[key] or 0)-(out["Req"..key] or 0) end
	result.margins.Spirit=out.SpiritUnreserved
	for _,key in ipairs({"Fire","Cold","Lightning","Chaos"}) do
		if out[key.."ResistTotal"] then
			result.margins[key.."Resist"]=out[key.."ResistTotal"]-(out[key.."Resist"] or 0)-(out["Missing"..key.."Resist"] or 0)
		end
	end
	if query and query~="" then
		assert(#query<=100 and query:match("^[%w_]+$"),"Use one internal modifier name")
		result.sources[query]=sources(build,query)
	end
	local slots={}
	for _,s in ipairs(build.itemsTab.orderedSlots) do
		if s.selItemId and not s.nodeId and not s.inactive and s:IsShown() then slots[s.selItemId]=s.slotName end
	end
	for _,key in ipairs(capacities) do
		result.sources[key]=sources(build,key)
		for _,m in ipairs(result.sources[key]) do
			local slot=slots[tonumber(m.source:match("^Item:(%d+):"))]
			if m.kind=="BASE" and type(m.value)=="number" and m.value>0 and (slot or m.source:match("^Tree:")) then
				local dep={key=key,current=out[key],source=m.source,slot=slot,value=m.value,alternatives={}}
				for _,n in pairs(build.spec.nodes) do
					if not n.alloc and not n.ascendancyName and n.path then
						for _,mod in ipairs(n.modList or {}) do
							if mod.name==key and mod.type=="BASE" and type(mod.value)=="number" and mod.value>0 then
								dep.alternatives[#dep.alternatives+1]={id=n.id,name=n.dn,cost=#n.path,stats=n.sd}
								break
							end
						end
					end
				end
				result.dependencies[#result.dependencies+1]=dep
			end
		end
	end
	return result
end

-- Remove one active gear slot at a time. These are sensitivity tests, not replacement predictions.
function discovery.audit(build,r,calc,metrics)
	r.slotChecks={}
	r.phase="Slot dependencies"
	for _,slot in ipairs(build.itemsTab.orderedSlots) do
		local name=slot.slotName
		if not slot.nodeId and not slot.inactive and slot:IsShown() and build.itemsTab.items[slot.selItemId]
			and not name:match("^Charm") and not name:match("^Flask") then
			local check={slot=name,itemId=slot.selItemId,losses={}}
			r.slotChecks[#r.slotChecks+1]=check
			local ok,after=pcall(function() return metrics(calc({repSlotName=name},true,nil,false)) end)
			if ok then
				local function compare(key,before,value)
					if before and value and value<before-1e-8 then
						check.losses[key]={before=before,after=value}
					end
				end
				for _,key in ipairs({"Str","Dex","Int"}) do
					compare(key.."Margin",r.baseline[key]-r.baseline["Req"..key],after[key]-after["Req"..key])
				end
				for _,key in ipairs({"EnemyCurseLimit","EnemyMarkLimit","SpiritUnreserved","FireResist","ColdResist",
					"LightningResist","ChaosResist","ManaBalance","BannerAllyMagnitude","PresenceRadiusMetres"}) do
					compare(key,r.baseline[key],after[key])
				end
				for key,value in pairs(r.baseline) do
					if key:match("UsesPerTick$") or (key:match("^Affinity") and not key:match("^AffinityItems_")) then
						compare(key,value,after[key] or 0)
					end
				end
			else check.error=tostring(after) end
			coroutine.yield()
		end
	end
	r.phase="Diagnostics"
end

function discovery.scan(build,r,editable,measure,query,onlyDependencies)
	local routes,groups,seen,byNode={},{},{},{}
	r.phase="Mapping clusters"
	local c={endpoints=0,skipped=0,duplicates=0,measured=0,invalid=0,combined=0}
	r.coverage=c
	for _,dep in ipairs(r.dependencies) do
		for _,alt in ipairs(dep.alternatives) do byNode[alt.id]=true end
	end
	local function enqueue(nodes)
		local path,ids,used,names,ends={}, {}, {}, {}, {}
		for _,node in ipairs(nodes) do
			names[#names+1]=node.dn
			ends[#ends+1]=node.id
			for _,v in ipairs(node.path) do
				if not used[v] then
					used[v]=true
					path[#path+1]=v
					ids[#ids+1]=v.id
				end
			end
		end
		table.sort(ids)
		local key=table.concat(ids,",")
		if seen[key] then c.duplicates=c.duplicates+1 return end
		seen[key]=true
		if #nodes>1 then c.combined=c.combined+1 end
		routes[#routes+1]={path=path,add=ids,name=table.concat(names," + "),endpoints=ends}
	end
	for _,n in pairs(build.spec.nodes) do
		if not n.alloc and (n.type=="Notable" or n.type=="Keystone") and not n.ascendancyName
			and (not onlyDependencies or byNode[n.id]) and (not query or n.dn:lower():find(query:lower(),1,true)) then
			c.endpoints=c.endpoints+1
			if c.endpoints%16==0 then coroutine.yield() end
			local path=n.path and build.spec:GetAllocationPath(n,0)
			local valid=path and #path>0 and #path<=200
			for _,v in ipairs(path or {}) do if not editable(build,v) or v.isMultipleChoiceVariant then valid=false break end end
			if valid then
				local endpoint={id=n.id,dn=n.dn,path=path}
				enqueue({endpoint})
				local group=n.group or n
				groups[group]=groups[group] or {}
				table.insert(groups[group],endpoint)
			else c.skipped=c.skipped+1 end
		end
	end
	for _,group in pairs(groups) do
		if #group>1 then
			table.sort(group,function(a,b) return a.id<b.id end)
			enqueue(group)
		end
	end
	r.phase,r.total,r.completed="Global clusters",#routes,0
	local ranked={}
	for i,route in ipairs(routes) do
		local ok,row=pcall(measure,{add=route.add})
		if ok and math.abs(row.gain)<math.huge then
			c.measured=c.measured+1
			local slots={}
			for _,dep in ipairs(r.dependencies) do
				if dep.slot and (row.delta[dep.key] or 0)>0 then slots[dep.slot]=true end
			end
			route.summary={name=route.name,endpoints=route.endpoints,add=route.add,cost=#route.add,gain=row.gain,
				perPoint=row.gain/#route.add,delta=row.delta,replaces=next(slots) and slots or nil}
			ranked[#ranked+1]=route
		else
			c.invalid=c.invalid+1
			c.firstError=c.firstError or (ok and "Non-finite gain" or tostring(row))
		end
		r.completed=i
		coroutine.yield()
	end
	table.sort(ranked,function(a,b)
		local x,y=a.summary,b.summary
		if x.perPoint~=y.perPoint then return x.perPoint>y.perPoint end
		if x.cost~=y.cost then return x.cost<y.cost end
		return x.name<y.name
	end)
	r.completed,r.total,r.phase=0,nil,"Tree"
	return ranked
end

function discovery.seeds(routes,r)
	local result,groups={},{}
	local function take(route)
		local s=route.summary
		result[#result+1]={path=route.path,cluster=s}
	end
	for _,route in ipairs(routes) do if route.summary.replaces then take(route) end end
	-- Reserve space for distant routes and combined clusters even when cheap nodes dominate.
	for _,route in ipairs(routes) do
		local s=route.summary
		local bucket=#s.endpoints>1 and "combined" or s.cost>12 and "far" or "local"
		if not s.replaces and s.gain>0 and (groups[bucket] or 0)<8 then
			take(route)
			groups[bucket]=(groups[bucket] or 0)+1
		end
	end
	r.coverage.seeded=#result
	return result
end

function discovery.open(build,r)
	local controls,index={},1
	local c=r.coverage
	local function show()
		local lines={string.format("%d routes measured including %d combined attempts. %d endpoints skipped, %d errors.",
			c.measured,c.combined,c.skipped,c.invalid),"Preview before refunds. Ranked by "..r.objective.." gained per point."}
		local row=r.results[index]
		if row then
			lines[#lines+1]=string.format("\n%d / %d    %s",index,#r.results,row.name)
			lines[#lines+1]=string.format("%d points    %+.5g total    %+.5g per point",row.cost,row.gain,row.perPoint)
			for slot in pairs(row.replaces or {}) do lines[#lines+1]="Check capacity after replacing "..slot end
			for _,id in ipairs(row.endpoints) do
				local n=build.spec.nodes[id]
				lines[#lines+1]="\n"..n.dn
				for _,line in ipairs(n.sd or {}) do lines[#lines+1]=line end
			end
			local changes={}
			for key,v in pairs(row.delta) do
				if key~="Objective" and math.abs(v)>0.000001 then changes[#changes+1]=string.format("%s   %+.5g",key,v) end
			end
			table.sort(changes)
			lines[#lines+1]="\n"..table.concat(changes,"\n")
		else lines[#lines+1]="No eligible paths found." end
		controls.body:SetText(table.concat(lines,"\n"))
		controls.body.caret=1
		controls.body.controls.scrollBarV.offset=0
	end
	controls.body=new("EditControl"):EditControl(nil,{0,30,665,370},"",nil,"%Z",nil,nil,16)
	controls.body.readOnly=true
	controls.prev=new("ButtonControl"):ButtonControl(nil,{-180,413,110,24},"Previous",function() index=index-1 show() end)
	controls.next=new("ButtonControl"):ButtonControl(nil,{-60,413,110,24},"Next",function() index=index+1 show() end)
	controls.prev.enabled=function() return index>1 end
	controls.next.enabled=function() return index<#r.results end
	controls.find=new("ButtonControl"):ButtonControl(nil,{60,413,110,24},"Find node",function()
		local n=build.spec.nodes[r.results[index].endpoints[1]]
		build.treeTab.jumpToNode,build.treeTab.jumpToX,build.treeTab.jumpToY=true,n.x,n.y
		main:ClosePopup()
	end)
	controls.find.enabled=#r.results>0
	controls.close=new("ButtonControl"):ButtonControl(nil,{180,413,110,24},"Close",function() main:ClosePopup() end)
	show()
	main:OpenPopup(700,450,"Global clusters",controls,nil,nil,"close")
end

return discovery
