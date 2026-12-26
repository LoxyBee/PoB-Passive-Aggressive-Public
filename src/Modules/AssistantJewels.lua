-- Independent jewel and passive previews, all measured against one build.
local jewels={}
local affinity=require('Modules.Affinity')
local radius=LoadModule('Modules/AssistantRadius')

local function route(spec,node)
	if node.alloc then return {},{} end
	local path=spec:GetAllocationPath(node,0)
	if not path then return end
	local ids,added={},{}
	for i=#path,1,-1 do
		local v=path[i]
		if v.ascendancyName or v.isFreeAllocate~=nil or v.isMultipleChoiceVariant
			or (v.type=="Socket" and v~=node) then return end
		ids[#ids+1]=v.id
		if v.isAttribute then
			local shadow=setmetatable({hashOverrides={}},{__index=spec})
			shadow:SwitchAttributeNode(v.id,spec.attributeIndex or 1)
			local override=shadow.hashOverrides[v.id]
			if not override then return end
			added[setmetatable(override,{__index=v})]=true
		else
			added[v]=true
		end
	end
	return ids,added
end

function jewels.start(build,stat,inputs,depth,interactive,metrics)
	assert(not build.simJob and not build.assistantTreeAnalysis and not build.buildFlag,"Wait for the current scan")
	assert((build.spec.allocMode or 0)==0,"Select the shared passive tree")
	assert(stat and stat.stat,"Select a Power Report stat")
	assert(type(inputs)=="table" and #inputs>0 and #inputs<=20,"Provide 1 to 20 copied jewels")
	assert(type(depth)=="number" and depth>=0 and depth<=30,"Choose a depth from 0 to 30")
	local spec,tab=build.spec,build.itemsTab
	local items,sockets={},{}
	local installed
	for name,item in pairs(build.calcsTab.mainEnv.player.itemList) do
		if affinity.isJewel(item) then installed=name end
	end
	for i,input in ipairs(inputs) do
		assert(type(input.raw)=="string" and #input.raw<=16000,"Copy a jewel first")
		local item=new("Item"):Item(input.raw)
		assert(item.base and item.type=="Jewel" and (affinity.isJewel(item) or not item.base.subType or radius.kind(item)=="Time-Lost"),"Use a basic or Time-Lost jewel with a radius")
		assert(affinity.isJewel(item) or (not item.limit and item.rarity~="UNIQUE" and item.rarity~="RELIC"),"Use a non-unique jewel or Pale Sovereign's Demand")
		items[i]=item
	end
	for name,slot in pairs(tab.slots) do
		local n=spec.nodes[slot.nodeId]
		local old=tab.items[slot.selItemId]
		if n and n.type=="Socket" and not n.ascendancyName and not n.charmSocket
			and (not old or affinity.isJewel(old) or (not old.base.subType and old.rarity~="UNIQUE" and old.rarity~="RELIC")) then
			local ids,added=route(spec,n)
			if ids and #ids<=depth then
				sockets[#sockets+1]={name=name,id=n.id,ids=ids,added=added,old=old and old.name}
			end
		end
	end
	assert(#sockets>0,"No eligible socket within this depth. Increase Node Power depth or allocate a socket.")
	table.sort(sockets,function(a,b) if #a.ids==#b.ids then return a.id<b.id end return #a.ids<#b.ids end)
	local calc,base=build.calcsTab:GetMiscCalculator()
	local function value(o) return data.powerStatList.GetFromOutput(o,stat) end
	local r={jewels=true,objective=stat.label,baseline=metrics(base),status="searching",results={},
		outputRevision=build.outputRevision,completed=0,alternatives={}}
	r.baseline.Objective=value(base)
	local job={revision=build.outputRevision,spec=spec,interactive=interactive}
	job.co=coroutine.create(function()
		local costs={}
		for _,socket in ipairs(sockets) do
			local cost=#socket.ids
			if cost>0 then costs[cost]=true end
			local empty=calc({addNodes=socket.added,repSlotName=socket.name},true,nil,false)
			local pathGain=value(empty)-value(base)
			for i,item in ipairs(items) do
				if (not affinity.isJewel(item) or not installed or installed==socket.name) and tab:IsItemValidForSlot(item,socket.name) then
					local function withItem(candidate)
						return calc({addNodes=socket.added,repSlotName=socket.name,repItem=candidate},true,nil,false)
					end
					local out=withItem(item)
					local stats,delta=metrics(out),{}
					stats.Objective=value(out)
					for k,v in pairs(stats) do if r.baseline[k] then delta[k]=v-r.baseline[k] end end
					local row={slot=socket.name,targetId=socket.id,previous=socket.old,candidate=item.name,index=i,
						add=socket.ids,remove={},cost=cost,stats=stats,delta=delta,gain=delta.Objective,
						pathGain=pathGain,jewelGain=value(out)-value(empty),mods={}}
					if cost>0 then row.perPoint=row.gain/cost end
					for j,line in ipairs(item.explicitModLines) do
						local copy=new("Item"):Item(inputs[i].raw)
						table.remove(copy.explicitModLines,j)
						copy:BuildModList()
						row.mods[j]={line=line.line,gain=value(out)-value(withItem(copy))}
						coroutine.yield()
					end
					r.results[#r.results+1]=row
					r.completed=r.completed+1
					coroutine.yield()
				end
			end
		end
		-- Use report scores when available. Agent scans compute their own seed scores.
		local groups={}
		for id,n in pairs(spec.nodes) do
			if not n.alloc and n.path and costs[#n.path] and build.treeTab:IsPowerReportNode(n)
				and not build.calcsTab.mainEnv.grantedPassives[id] then
				local score
				if interactive then score=n.power.pathPower or n.power.singleStat
				else
					score=value(calc({addNodes={[n]=true}},true,nil,false))-value(base)
					coroutine.yield()
				end
				if score and score>0 then
					local bucket=groups[#n.path] or {}
					groups[#n.path]=bucket
					bucket[#bucket+1]={node=n,score=score}
				end
			end
		end
		for cost,bucket in pairs(groups) do
			table.sort(bucket,function(a,b) return a.score>b.score end)
			local key=tostring(cost)
			for i=1,math.min(12,#bucket) do
				local n=bucket[i].node
				local ids,added=route(spec,n)
				if ids and #ids==cost then
					local gain=value(calc({addNodes=added},true,nil,false))-value(base)
					if not r.alternatives[key] or gain>r.alternatives[key].gain then
						r.alternatives[key]={name=n.dn,nodes=ids,gain=gain}
					end
					coroutine.yield()
				end
			end
		end
		for _,row in ipairs(r.results) do
			local alt=r.alternatives[tostring(row.cost)]
			if alt then row.advantage=row.gain-alt.gain end
		end
		table.sort(r.results,function(a,b)
			if (a.cost==0)~=(b.cost==0) then return a.cost==0 end
			return (a.perPoint or a.gain)>(b.perPoint or b.gain)
		end)
		r.status="complete"
	end)
	build.simJob,build.simReport=job,r
	return r
end
local tiers={Budget={1,0.5},Realistic={2,0.5},["High-end"]={3,0.85},Theoretical={4,1}}
jewels.tiers=tiers

local function generate(base,tier,score,isRadius)
	local header="Rarity: Rare\nPlanned Stone\n"..base..(isRadius and "\nRadius: Small" or "").."\n--------\n"
	local function make(lines) return new("Item"):Item(header..table.concat(lines,"\n")) end
	local blank=make({})
	local options,alternates={},{}
	if isRadius then
		for _,name in ipairs({"Time-Lost Ruby","Time-Lost Emerald","Time-Lost Sapphire"}) do
			alternates[#alternates+1]=new("Item"):Item((header:gsub("Time%-Lost Diamond",name,1)))
		end
	end
	for id,mod in pairs(blank.affixes) do
		if (mod.type=="Prefix" or mod.type=="Suffix") and mod.group and blank:GetModSpawnWeight(mod,{})>0 then
			local lines={}
			for _,line in ipairs(mod) do lines[#lines+1]=itemLib.applyRange(line,tier[2]) end
			local item=make(lines)
			if #item.explicitModLines>0 then
				local value,recovery=score(item)
				options[#options+1]={id=id,mod=mod,lines=lines,value=value,recovery=recovery}
				coroutine.yield()
			end
		end
	end
	table.sort(options,function(a,b) if a.value==b.value then return a.id<b.id end return a.value>b.value end)
	local result,seen={},{}
	-- Include a recovery-led combination even when the objective is EHP.
	local regen
	for _,entry in ipairs(options) do
		if entry.recovery and entry.recovery>0 and (not regen or entry.recovery>regen.recovery) then regen=entry end
	end
	-- A reference socket rich in small passives can hide the best affix
	-- for a second socket with one strong notable (or vice versa).
	local variants={}
	if regen and isRadius and tier[1]>=2 then
		for _,kind in ipairs({"Notable","Small"}) do
			for _,entry in ipairs(options) do
				if entry.lines[1]:find("increased Effect of "..kind.." Passive Skills",1,true) then
					variants[#variants+1]=entry
					break
				end
			end
		end
	end
	for skip=regen and -1-#variants or 0,2 do
		local lines,groups,count,mods={}, {}, {Prefix=0,Suffix=0}, {}
		for i=math.max(-1,1+skip),#options do
			local entry=i==-1 and variants[-1-skip] or i==0 and regen or options[i]
			local m=entry.mod
			if not groups[m.group] and count[m.type]<2 then
				groups[m.group]=true
				mods[#mods+1]=entry.id
				count[m.type]=count[m.type]+1
				for _,line in ipairs(entry.lines) do lines[#lines+1]=line end
				if count.Prefix+count.Suffix==tier[1] then
					table.sort(mods)
					local key=table.concat(mods,"|")
					if not seen[key] then
						seen[key]=true
						local candidate=make(lines)
						-- Prefer a single-colour base if every selected affix can roll there.
						for _,alt in ipairs(alternates) do
							local valid=true
							for _,id in ipairs(mods) do
								if not alt.affixes[id] or alt:GetModSpawnWeight(alt.affixes[id],{})<=0 then valid=false break end
							end
							if valid then
								candidate=new("Item"):Item((candidate.raw:gsub("Time%-Lost Diamond",alt.baseName,1)))
								break
							end
						end
						result[#result+1]=candidate
					end
					break
				end
			end
		end
	end
	return result
end

function jewels.placements(build,stat,mode,depth,calc,locked,search,scores,report,editable)
	local tab,spec=build.itemsTab,build.spec
	local sockets,assigned,pool,choices={},{},{},{}
	local special,hasFrom={},false
	local installed
	for name,item in pairs(build.calcsTab.mainEnv.player.itemList) do
		if affinity.isJewel(item) then installed=name end
	end
	local function basic(item)
		return item and item.type=="Jewel" and not item.base.subType and not item.limit
			and item.rarity~="UNIQUE" and item.rarity~="RELIC"
	end
	for name,slot in pairs(tab.slots) do
		local old=tab.items[slot.selItemId]
		if old then assigned[old]=true end
		if radius.kind(old)=="From Nothing" then hasFrom=true end
		local n=spec.nodes[slot.nodeId]
		if not (locked and locked[name]) and n and n.type=="Socket" and not n.ascendancyName and not n.charmSocket and (not old or basic(old) or affinity.isJewel(old) or radius.kind(old)=="Time-Lost") then
			local ids,added=route(spec,n)
			if ids and #ids<=depth then
				local s={name=name,node=n,old=old,added=added,path={}}
				for _,id in ipairs(ids) do s.path[#s.path+1]=spec.nodes[id] end
				sockets[#sockets+1]=s
				if old and n.alloc and not affinity.isJewel(old) then
					local dest=radius.kind(old) and special or pool
					dest[#dest+1]={item=old,source=s}
				end
			end
		end
	end
	table.sort(sockets,function(a,b) if #a.path==#b.path then return a.name<b.name end return #a.path<#b.path end)
	if #sockets==0 then return choices end
	for _,item in pairs(tab.items) do
		if radius.kind(item) and not assigned[item] and not (hasFrom and radius.kind(item)=="From Nothing") then special[#special+1]={item=item} end
		if (basic(item) or affinity.isJewel(item)) and not assigned[item] then pool[#pool+1]={item=item} end
	end
	choices=radius.search(build,sockets,special,mode,search or "Balanced",scores,report,calc,stat,generate,tiers[mode],editable)
	local function score(s,slots)
		local out=calc({addNodes=s.added,jewelSlots=slots},stat.stat=="FullDPS",nil,not stat.requiresEHP)
		return data.powerStatList.GetFromOutput(out,stat), (out.EnergyShieldRegenRecovery or 0)+(out.LifeRegenRecovery or 0)
	end
	if tiers[mode] then
		local first=sockets[1]
		for _,base in ipairs({"Ruby","Emerald","Sapphire"}) do
			for _,item in ipairs(generate(base,tiers[mode],function(item) return score(first,{[first.name]=item}) end)) do
				pool[#pool+1]={item=item,hypothetical=true}
			end
		end
	end
	local seen={}
	for _,s in ipairs(sockets) do
		local ranked={}
		for _,candidate in ipairs(pool) do
			local item,src=candidate.item,candidate.source
			-- PoB can reference one item in several sockets. Moving that same
			-- item onto itself leaves every slot unchanged.
			if src~=s and item~=s.old and tab:IsItemValidForSlot(item,s.name) and
				(not affinity.isJewel(item) or not installed or installed==s.name) and
				(not src or not s.old or tab:IsItemValidForSlot(s.old,src.name)) then
				local slots={[s.name]=item}
				if src then slots[src.name]=s.old or false end
				local key=s.name.."/"..(src and src.name or item.id or item.raw)
				if not seen[key] then
					seen[key]=true
					local info={slot=s.name,id=s.node.id,from=src and src.name,previous=s.old and s.old.name,previousId=s.old and s.old.id or 0,
						name=item.name,raw=item.raw,mode=candidate.hypothetical and mode or "Owned",itemId=item.id}
					local value,regen=score(s,slots)
					local choice={path=s.path,placement={slots=slots,key=key,info=info},score=value,regen=regen}
					-- Party bonuses can have zero solo gain. Preserve the best affinity
					-- candidate per socket even if it misses the generic top three.
					choice.affinity=affinity.isJewel(item)
					ranked[#ranked+1]=choice
					coroutine.yield()
				end
			end
		end
		table.sort(ranked,function(a,b) return a.score>b.score end)
		local bestRegen=0
		for i,choice in ipairs(ranked) do
			if choice.affinity then
				if i>3 then choices[#choices+1]=choice end
				break
			end
		end
		for i=1,math.min(3,#ranked) do
			choices[#choices+1]=ranked[i]
			bestRegen=math.max(bestRegen,ranked[i].regen)
		end
		local extra
		for i=4,#ranked do
			if ranked[i].regen>bestRegen then extra,bestRegen=ranked[i],ranked[i].regen end
		end
		if extra then choices[#choices+1]=extra end
	end
	return choices
end
return jewels
