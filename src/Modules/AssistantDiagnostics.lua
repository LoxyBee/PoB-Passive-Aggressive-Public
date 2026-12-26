-- Observations only. A gain in one output is not permission to remove a node.
local diagnostics={}

function diagnostics.run(build,r,out,editable,paths,measure,compareItem)
	local runeWork={}
	local findings,locked={},build.spec.assistantLocks and build.spec.assistantLocks.nodes or {}
	r.findings=findings
	local function note(text) findings[#findings+1]=text end
	for _,key in ipairs({"Str","Dex","Int"}) do
		local margin=(out[key] or 0)-(out["Req"..key] or 0)
		note(string.format("%s  %+.0f relative to requirements",key,margin))
	end
	for _,key in ipairs({"Fire","Cold","Lightning","Chaos"}) do
		local total,cap=out[key.."ResistTotal"],out[key.."Resist"] and out[key.."Resist"]+(out["Missing"..key.."Resist"] or 0)
		if total and cap then note(string.format("%s  %g%% uncapped, %g%% cap  (%+g)",key,total,cap,total-cap)) end
	end
	if (out.SpiritUnreserved or 0)<0 then note("Spirit shortfall  "..-out.SpiritUnreserved) end
	if (out.BannerCount or 0)>1 then note("Several banners active. Check coverage individually before relying on overlap.") end
	for i,group in ipairs(build.skillsTab.socketGroupList) do
		if group.enabled and not group.source and group.displaySkillList and group.displaySkillList[1] then
			for _,gem in ipairs(group.gemList) do
				local effect=gem.gemData and gem.gemData.grantedEffect
				if effect and gem.enabled and effect.support then
					local compatible=false
					for _,skill in ipairs(group.displaySkillList) do
						if calcLib.canGrantedEffectSupportActiveSkill(effect,skill) then compatible=true break end
					end
					if not compatible then note("Group "..i.." has no compatible skill for "..(gem.nameSpec or effect.name or "support")) end
				end
			end
		end
	end
	for _,name in ipairs({"Helmet","Body Armour","Gloves","Boots","Amulet","Ring 1","Ring 2","Belt"}) do
		local slot=build.itemsTab.slots[name]
		local item=slot and build.itemsTab.items[slot.selItemId]
		if slot and not item then note(name.." is empty. Check slot availability.")
		elseif item then
			local slots=build.spec.assistantLocks and build.spec.assistantLocks.slots
			if item.armourData and (item.itemSocketCount or 0)>0 and not (slots and slots[name]) then
				local valid={}
				for _,v in ipairs(build.itemsTab:GetValidRunesForItem(item)) do valid[v.name or "None"]=true end
				local seen={}
				for index,old in ipairs(item.runes) do
					if not seen[old] and (old=="None" or old:match("Iron Rune$") or old:match("Body Rune$") or old:match("Mind Rune$")) then
						seen[old]=true
						for _,rune in ipairs({"Greater Body Rune","Greater Iron Rune","Greater Mind Rune","Greater Storm Rune","Greater Desert Rune","Greater Glacial Rune"}) do
							local info=data.itemMods.Runes[rune] and data.itemMods.Runes[rune].armour
							if valid[rune] and rune~=old and info and (info.levelReq or 0)<=build.characterLevel and (not item.corrupted or info.canSocketInCorruptedSanctified) then
								runeWork[#runeWork+1]={slot=name,item=item,index=index,old=old,rune=rune}
							end
						end
					end
				end
			end
			if name=="Amulet" and not item.raw:find("Allocates ",1,true) then note("Amulet has no visible allocation. Verify the anoint and import.") end
			if item.armourData and not item.corrupted and (item.quality or 0)<20 then note(name.." quality is below 20%. Check upgrade eligibility.") end
			if #(item.sockets or {})>0 and #(item.runeModLines or {})==0 and not item.raw:find("{rune}",1,true) then
				note(name.." has sockets but no visible rune modifiers. Verify in game.")
			end
		end
	end
	local work={}
	for id,n in pairs(build.spec.allocNodes) do
		if editable(build,n) and not locked[id] then work[#work+1]={remove={id}} end
	end
	table.sort(work,function(a,b) return a.remove[1]<b.remove[1] end)
	for i=1,math.min(40,#paths) do
		local plan=paths[i]
		if #plan.add>0 or #plan.remove>1 then work[#work+1]=plan end
	end
	r.total,r.skipped,r.errors=#work+#runeWork,0,{}
	r.runeTests=#runeWork
	r.omittedPaths=math.max(0,#paths-40)
	for i,plan in ipairs(work) do
		local ok,row=pcall(measure,plan)
		if not ok then
			r.skipped=r.skipped+1
			if not tostring(row):find("Disconnected") then r.errors[#r.errors+1]={index=i,error=tostring(row)} end
		elseif plan.add or (row.delta.TotalEHP or 0)>0.01 or (row.delta.Damage or 0)>0.01 then
			row.reason=plan.add and (#plan.add>0 and "Shorter route" or "Branch refund") or "Removal improves EHP or damage"
			r.results[#r.results+1]=row
		end
		r.completed=i
		coroutine.yield()
	end
	for _,trial in ipairs(runeWork) do
		local ok,row=pcall(function()
			local item=new("Item"):Item(trial.item.raw)
			assert(item.runes[trial.index]==trial.old,"Rune changed while parsing")
			item.runes[trial.index]=trial.rune
			item:UpdateRunes()
			item:BuildAndParseRaw()
			return compareItem(trial.slot,item)
		end)
		r.completed=r.completed+1
		if not ok then
			r.skipped=r.skipped+1
			r.errors[#r.errors+1]={index=r.completed,error=tostring(row)}
		elseif (row.delta.TotalEHP or 0)>0.01 and row.stats.AttributeMargin>=r.baseline.AttributeMargin then
			row.reason=trial.slot.."  "..trial.old.." -> "..trial.rune
			row.rune=trial.rune
			r.results[#r.results+1]=row
		end
		coroutine.yield()
	end
end

function diagnostics.open(build,r,openAttributes,explore)
	local controls,index={},1
	local function names(ids)
		local list={}
		for _,id in ipairs(ids) do list[#list+1]=build.spec.nodes[id].dn.." (#"..id..")" end
		return table.concat(list,", ")
	end
	local function show()
		local lines={unpack(r.findings)}
		for _,row in ipairs(r.affinities or {}) do
			lines[#lines+1]=row.name.."   "..row.active.." active   "..table.concat(row.slots,", ")
			if row.nextBonus then lines[#lines+1]="    Next at "..(row.active+1).." items   "..row.nextBonus end
			for _,line in ipairs(row.unsupported) do lines[#lines+1]="    Unmodelled   "..line end
		end
		for _,check in ipairs(r.slotChecks or {}) do
			local issues={}
			for key,loss in pairs(check.losses) do
				if key:match("^Affinity") or key:match("Resist$") or key:match("Limit$") or key:match("UsesPerTick$") or loss.after<0 then
					issues[#issues+1]=string.format("%s %.4g -> %.4g",key,loss.before,loss.after)
				end
			end
			table.sort(issues)
			if #issues>0 then lines[#lines+1]="Without "..check.slot.."    "..table.concat(issues,", ") end
			if check.error then lines[#lines+1]="Unable to check "..check.slot end
		end
		for _,dep in ipairs(r.dependencies or {}) do
			lines[#lines+1]=string.format("%s  +%g from %s",dep.key,dep.value,dep.slot or dep.source)
			for _,alt in ipairs(dep.alternatives) do
				lines[#lines+1]=string.format("    Check %s (%d points)",alt.name,alt.cost)
				for _,line in ipairs(alt.stats or {}) do lines[#lines+1]="    "..line end
			end
		end
		lines[#lines+1]=string.format("\n%d trials, %d skipped including %d errors, %d extra paths omitted.",r.total,r.skipped,#r.errors,r.omittedPaths)
		lines[#lines+1]="Read only. Inspect trade-offs and locks before changing the tree."
		local row=r.results[index]
		if row then
			lines[#lines+1]=string.format("\n%d / %d    %s    %d point(s) saved",index,#r.results,row.reason,row.saved)
			if row.rune then lines[#lines+1]="Hypothetical rune swap. Check availability and lost effects."
			else lines[#lines+1]="Remove  "..names(row.remove) end
			if #row.add>0 then lines[#lines+1]="Add  "..names(row.add) end
			local keys={}
			for k,v in pairs(row.delta) do if math.abs(v)>0.000001 then keys[#keys+1]=k end end
			table.sort(keys)
			for _,k in ipairs(keys) do lines[#lines+1]=string.format("%s    %.6g -> %.6g   (%+.4g)",k,r.baseline[k],row.stats[k],row.delta[k]) end
		else lines[#lines+1]="No candidate found in this sample." end
		controls.locate.enabled=row and #row.remove>0 or false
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
	controls.locate=new("ButtonControl"):ButtonControl(nil,{60,413,110,24},"Find node",function()
		local n=build.spec.nodes[r.results[index].remove[1]]
		build.treeTab.jumpToNode,build.treeTab.jumpToX,build.treeTab.jumpToY=true,n.x,n.y
		main:ClosePopup()
	end)
	controls.locate.enabled=#r.results>0
	controls.clusters=new("ButtonControl"):ButtonControl(nil,{-291,413,96,24},"Clusters",function()
		main:ClosePopup()
		explore()
	end)
	controls.clusters.tooltipText="Measure global paths for the selected objective before refunds. Show the top 100."
	controls.attributes=new("ButtonControl"):ButtonControl(nil,{180,413,110,24},"Attributes",function() openAttributes(build) end)
	controls.close=new("ButtonControl"):ButtonControl(nil,{286,413,85,24},"Close",function() main:ClosePopup() end)
	show()
	main:OpenPopup(700,450,"Analyse build",controls,nil,nil,"close")
end

return diagnostics
