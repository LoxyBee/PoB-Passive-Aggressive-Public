-- Only redistribute already allocated, unlocked, shared attribute choices.
local attributes={}
local keys={"Str","Dex","Int"}
local names={Str="Strength",Dex="Dexterity",Int="Intelligence"}
local byName={Strength="Str",Dexterity="Dex",Intelligence="Int"}

-- Use the calculated candidate, including gear, conditional keystones and
-- projected level. The primary stat wins over a generic defensive preference.
function attributes.preference(out,stat,mode)
	if mode~="Auto" then return mode,"Selected surplus" end
	if stat=="Life" or stat=="LifeUnreserved" or stat=="LifeRegen" or stat=="LifeRegenRecovery" or stat=="Str" then return "Str","Life / Strength" end
	if stat=="Mana" or stat=="ManaUnreserved" or stat=="ManaRegen" or stat=="ManaRegenRecovery" or stat=="Int" then return "Int","Mana / Intelligence" end
	if stat=="Dex" or stat=="AccuracyHitChance" or stat=="MainHandAccuracy" then return "Dex","Accuracy / Dexterity" end
	if (out.sharedMindOverMatter or 0)>0 then return "Int","Mana before Life" end
	if stat=="TotalEHP" or stat:find("MaximumHitTaken",1,true) then return "Str","Life defence" end
end

-- The standalone planner can afford every count distribution. During a tree
-- search, sample the three surplus directions and keep the original as a
-- fallback. Never reuse a calculated output across equipment or skill changes.
function attributes.sample(spec,ctx,change,out,edits,calc,makeRow)
	local preferred,reason=attributes.preference(out,ctx.stat,ctx.mode)
	local best=makeRow(out,edits)
	local bestValid=ctx.valid(best.stats)
	local function better(row,valid)
		if valid~=bestValid then return valid end
		if not valid then return false end
		if preferred and ctx.mode~="Auto" and row.stats[preferred]~=best.stats[preferred] then
			return row.stats[preferred]>best.stats[preferred]
		end
		local a,b=ctx.score(row),ctx.score(best)
		if math.abs(a-b)>1e-10 then return a>b end
		if preferred and row.stats[preferred]~=best.stats[preferred] then return row.stats[preferred]>best.stats[preferred] end
		return #(row.attributes or {})<#(best.attributes or {})
	end
	local available={}
	for _,d in ipairs(ctx.donors) do
		if not change.removeNodes[d.n] then available[#available+1]=d end
	end
	local added={}
	for n in pairs(change.addNodes) do
		if n.isAttribute and not spec.allocNodes[n.id] and not ctx.locked[n.id] and byName[n.dn] then
			added[#added+1]={n=n,key=byName[n.dn],added=true}
		end
	end
	table.sort(added,function(a,b) return a.n.id<b.n.id end)
	for _,d in ipairs(added) do available[#available+1]=d end
	for _,key in ipairs(keys) do
		if ctx.mode=="Auto" or key==preferred then
			local spare,moves={},{}
			for _,k in ipairs(keys) do
				spare[k]=(out[k] or 0)-math.max(out["Req"..k] or 0,ctx.limits[k] or 0)
			end
			local room=(ctx.ceilings[key] or math.huge)-out[key]
			for _,d in ipairs(available) do
				local n=d.n
				if d.key~=key and spare[d.key]>=5 and room>=5 and spec:IsUnlockedAttributeForNodeId(n.id,names[key]) then
					moves[#moves+1]=d
					spare[d.key]=spare[d.key]-5
					room=room-5
				end
			end
			local count,low,high=#moves,0,#moves
			while count>0 do
				local trial={addNodes={},removeNodes={},jewelSlots=change.jewelSlots}
				for n in pairs(change.addNodes) do trial.addNodes[n]=true end
				for n in pairs(change.removeNodes) do trial.removeNodes[n]=true end
				local list={unpack(edits or {})}
				for i=1,count do
					local d=moves[i]
					local n=d.n
					if d.added then trial.addNodes[n]=nil else trial.removeNodes[n]=true end
					local cacheKey=n.id..key
					if not ctx.cache[cacheKey] then
						local shadow=setmetatable({hashOverrides={}},{__index=spec})
						shadow:SwitchAttributeNode(n.id,spec:GetAttributeIndexForNodeId(n.id,names[key]))
						ctx.cache[cacheKey]=assert(shadow.hashOverrides[n.id],"Unavailable attribute")
					end
					trial.addNodes[setmetatable(ctx.cache[cacheKey],{__index=spec.nodes[n.id]})]=true
					list[#list+1]={id=n.id,from=n.dn,to=names[key]}
				end
				local row=makeRow(calc(trial,true,nil,false),list)
				local valid=ctx.valid(row.stats)
				if better(row,valid) then
					best,bestValid=row,valid
					row.surplus=key
					row.attributeReason=key==preferred and reason or "Higher calculated score"
				end
				-- Search the boundary when shifting every donor crosses a limit.
				if valid then low=count else high=count-1 end
				if low>=high then break end
				count=math.ceil((low+high)/2)
			end
		end
	end
	return best
end

local function choices(build,editable)
	local spec=build.spec
	local locks=spec.assistantLocks and spec.assistantLocks.nodes or {}
	local list={}
	for id,n in pairs(spec.allocNodes) do
		if n.isAttribute and editable(build,n) and not locks[id] and
			(n.dn=="Strength" or n.dn=="Dexterity" or n.dn=="Intelligence") then
			local options={}
			for _,key in ipairs(keys) do
				if spec:IsUnlockedAttributeForNodeId(id,names[key]) then options[#options+1]=key end
			end
			if #options>1 then list[#list+1]={node=n,options=options} end
		end
	end
	table.sort(list,function(a,b) return a.node.id<b.node.id end)
	return list
end

-- One minimum-edit assignment per reachable (Str, Dex, Int) node count.
-- The actual calculator, rather than a fixed five-per-node estimate, checks
-- requirements and chooses the winner. Preserve special attribute options.
local function distributions(nodes)
	local states={{Str=0,Dex=0,Int=0,cost=0}}
	for _,entry in ipairs(nodes) do
		local nextStates,lookup={},{}
		for _,prev in ipairs(states) do
			for _,key in ipairs(entry.options) do
				local state={Str=prev.Str,Dex=prev.Dex,Int=prev.Int,prev=prev,key=key,
					cost=prev.cost+(entry.node.dn==names[key] and 0 or 1)}
				state[key]=state[key]+1
				local id=state.Str*(#nodes+1)+state.Dex
				local index=lookup[id] or #nextStates+1
				if not nextStates[index] or state.cost<nextStates[index].cost then
					nextStates[index],lookup[id]=state,index
				end
			end
		end
		states=nextStates
	end
	return states
end

function attributes.start(build,key,floors,interactive,editable,metrics)
	assert(names[key],"Choose Strength, Dexterity or Intelligence")
	assert(not build.buildFlag and not build.simJob and not build.assistantTreeAnalysis,"Wait for calculations to finish")
	local spec=build.spec
	assert((spec.allocMode or 0)==0,"Choose the shared passive tree")
	local nodes=choices(build,editable)
	assert(#nodes>0,"No unlocked shared attribute nodes to change.")
	local calc,out=build.calcsTab:GetMiscCalculator()
	local limits={AttributeMargin=0}
	for _,k in ipairs(keys) do
		local value=tonumber(floors and floors[k] or 0)
		assert(value and value>=0 and value<math.huge and value%1==0,"Invalid minimum for "..names[k])
		limits[k]=value
	end
	local r={attributeKey=key,objective="Surplus to "..names[key],baseline=metrics(out),limits=limits,
		status="calculating",completed=0,results={},outputRevision=build.outputRevision,flexible=#nodes}
	local job={revision=build.outputRevision,spec=spec,interactive=interactive}
	job.co=coroutine.create(function()
		local states=distributions(nodes)
		r.total=#states
		local best
		local shadow=setmetatable({hashOverrides={}},{__index=spec})
		for i,state in ipairs(states) do
			local edits,change={}, {removeNodes={},addNodes={}}
			for j=#nodes,1,-1 do
				local n,to=nodes[j].node,names[state.key]
				if n.dn~=to then
					local entry=nodes[j]
					if not entry[to] then
						shadow.hashOverrides[n.id]=nil
						shadow:SwitchAttributeNode(n.id,spec:GetAttributeIndexForNodeId(n.id,to))
						entry[to]=setmetatable(assert(shadow.hashOverrides[n.id],"Unavailable attribute"),{__index=n})
					end
					change.removeNodes[n]=true
					change.addNodes[entry[to]]=true
					edits[#edits+1]={id=n.id,from=n.dn,to=to}
				end
				state=state.prev
			end
			-- Skip damage roll-up and EHP until we know which split won.
			local stats=#edits==0 and r.baseline or metrics(calc(change,false,nil,true))
			if stats.AttributeMargin>=0 and stats.Str>=limits.Str and stats.Dex>=limits.Dex and stats.Int>=limits.Int
				and (not best or stats[key]>best.stats[key] or (stats[key]==best.stats[key] and #edits<#best.attributes)) then
				best={stats=stats,attributes=edits,add={},remove={},saved=0,delta={},change=change}
			end
			r.completed=i
			if i%4==0 then coroutine.yield() end
		end
		if best and #best.attributes>0 then
			best.stats=metrics(calc(best.change,true,nil,false))
			best.change=nil
			assert(best.stats.AttributeMargin>=0,"Requirements changed during verification")
			for _,k in ipairs(keys) do assert(best.stats[k]>=limits[k],"Minimum failed verification for "..names[k]) end
			for k,v in pairs(best.stats) do if r.baseline[k] then best.delta[k]=v-r.baseline[k] end end
			r.results[1]=best
		else
			r.message=best and "Already at the best tested "..names[key].." allocation." or
				"No tested split meets all requirements. Check the minimums and locked nodes."
		end
		r.status="complete"
	end)
	build.simJob,build.simReport=job,r
	return r
end

function attributes.open(build,start)
	local controls={}
	local anchor={"TOPLEFT",nil,"TOPLEFT"}
	local function label(x,y,text)
		controls[#controls+1]=new("LabelControl"):LabelControl(anchor,{x,y,0,15},text)
	end
	local _,out=build.calcsTab:GetMiscCalculator()
	label(20,30,"Meet current item and gem requirements, then put the rest into")
	controls.surplus=new("DropDownControl"):DropDownControl(anchor,{20,54,200,23},{"Strength","Dexterity","Intelligence"})
	controls.surplus.selIndex=build.spec.surplusIndex or 1
	label(20,96,"Attribute")
	label(163,96,"Current")
	label(258,96,"Required")
	label(364,96,"My minimum")
	for i,k in ipairs(keys) do
		local y=121+(i-1)*30
		label(20,y+3,names[k])
		label(165,y+3,tostring(out[k]))
		label(260,y+3,tostring(out["Req"..k] or 0))
		controls[k]=new("EditControl"):EditControl(anchor,{365,y,100,22},"","Auto","%D",6)
	end
	label(20,222,"Blank uses requirements. Only unlocked shared nodes change.")
	label(20,244,"Uses the current build. Other optimiser goals do not apply.")
	controls.preview=new("ButtonControl"):ButtonControl(nil,{-70,277,170,25},"Preview changes",function()
		local floors={}
		for _,k in ipairs(keys) do floors[k]=tonumber(controls[k].buf) end
		local index=controls.surplus.selIndex
		local ok,err=pcall(start,build,keys[index],floors,true)
		if not ok then main:OpenMessagePopup("Attributes",tostring(err)) return end
		build.spec.surplusIndex=index
		main:ClosePopup()
		main:ClosePopup()
	end)
	controls.cancel=new("ButtonControl"):ButtonControl(nil,{90,277,120,25},"Cancel",function() main:ClosePopup() end)
	main:OpenPopup(525,320,"Balance attributes",controls,nil,nil,"cancel")
end
return attributes
