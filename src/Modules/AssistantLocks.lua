local locks={}
local kinds={"nodes","slots","groups"}

function locks.resolve(build,request,editable)
	local spec=build.spec
	local result={nodes={},slots={},groups={},path={},targets={}}
	local seen={}
	local function add(kind,id)
		if result[kind][id] then return end
		result[kind][id]=true
		if kind=="slots" then
			assert(build.itemsTab.slots[id],"Unknown slot "..tostring(id))
		elseif kind=="groups" then
			assert(build.skillsTab.socketGroupList[id],"Unknown skill group "..tostring(id))
		else
			local n=assert(spec.nodes[id],"Unknown passive "..tostring(id))
			if n.alloc then return end
			local path=spec:GetAllocationPath(n,0)
			assert(path and #path>0,"No shared path to "..n.dn)
			for _,v in ipairs(path) do
				assert(editable(build,v) and not v.isMultipleChoiceVariant,
					"Unsupported path to "..n.dn.." via "..(v.dn or tostring(v.id)))
				if not seen[v] then
					seen[v]=true
					table.insert(result.path,v)
				end
			end
			table.insert(result.targets,n.dn.." (#"..id..")")
		end
	end
	for _,kind in ipairs(kinds) do
		for id in pairs(spec.assistantLocks and spec.assistantLocks[kind] or {}) do add(kind,id) end
		local ids=request and request[kind] or {}
		assert(type(ids)=="table","Expected an array of locked "..kind)
		for i,id in pairs(ids) do
			assert(type(i)=="number" and i>=1 and i<=#ids,"Expected an array of locked "..kind)
			add(kind,id)
		end
	end
	assert(#result.path<=88,"Required paths exceed the search limit of 88 points.")
	return result
end

function locks.count(spec)
	local count=0
	for _,set in pairs(spec.assistantLocks or {}) do for _ in pairs(set) do count=count+1 end end
	return count
end

function locks.open(build,editable)
	local spec=build.spec
	local selected=spec.assistantLocks or {nodes={},slots={},groups={}}
	spec.assistantLocks=selected
	local entries,filtered,controls={},{},{}
	local function entry(kind,id,label,description)
		table.insert(entries,{kind=kind,id=id,label=label,description=description,
			search=(label.." "..(description or "")):lower()})
	end
	for id,n in pairs(spec.nodes) do
		if selected.nodes[id] or (editable(build,n) and not n.isMultipleChoiceVariant) then
			local path=n.alloc and "Keep" or (n.path and ("Require +"..#n.path.." pts") or "Require")
			entry("nodes",id,path.."  "..(n.dn or "Passive").."  #"..id,table.concat(n.sd or {},"\n"))
		end
	end
	for name,slot in pairs(build.itemsTab.slots) do
		local item=build.itemsTab.items[slot.selItemId]
		if item or selected.slots[name] or (not slot.nodeId and slot:IsShown()) then
			entry("slots",name,"Slot  "..name.."  "..(item and item.name or "Empty"))
		end
	end
	for i,group in ipairs(build.skillsTab.socketGroupList) do
		local names={}
		for _,gem in ipairs(group.gemList) do table.insert(names,gem.nameSpec or "?") end
		entry("groups",i,"Skill group "..i.."  "..(group.label or "").."  "..(names[1] or ""),table.concat(names,", "))
	end
	for _,kind in ipairs(kinds) do
		for id in pairs(selected[kind]) do
			local found=false
			for _,e in ipairs(entries) do if e.kind==kind and e.id==id then found=true break end end
			if not found then entry(kind,id,"Unavailable "..kind.." "..id) end
		end
	end
	table.sort(entries,function(a,b) return a.label<b.label end)
	local page,query,only=1,"",false
	local function refresh()
		filtered={}
		for _,e in ipairs(entries) do
			local match=not only or selected[e.kind][e.id]
			for word in query:gmatch("%S+") do
				if not e.search:find(word,1,true) then match=false break end
			end
			if match then table.insert(filtered,e) end
		end
		local pages=math.max(1,math.ceil(#filtered/10))
		page=math.min(page,pages)
		controls.status.label=string.format("%d locked    %d matches    Page %d / %d",locks.count(spec),#filtered,page,pages)
		for i=1,10 do
			local e=filtered[(page-1)*10+i]
			local button=controls[i]
			button.shown=e~=nil
			if e then
				button.label=(selected[e.kind][e.id] and "[Locked]  " or "")..e.label:sub(1,65)
				button.tooltipText=e.label.."\n"..(e.description or "")
			end
		end
	end
	local function button(x,y,w,label,click)
		return new("ButtonControl"):ButtonControl(nil,{x,y,w,22},label,click)
	end
	controls.tip=new("LabelControl"):LabelControl(nil,{0,28,0,15},"Search names, effects, slots or skill groups. Click to toggle. Hover for details.")
	controls.search=new("EditControl"):EditControl(nil,{-72,52,430,22},"",nil,"%Z",100,function(buf)
		query=buf:lower() page=1 refresh()
	end)
	controls.filter=button(220,52,132,"Locked only",function()
		only=not only controls.filter.label=only and "Show all" or "Locked only" page=1 refresh()
	end)
	controls.status=new("LabelControl"):LabelControl(nil,{0,84,0,15},"")
	for i=1,10 do
		controls[i]=button(0,105+(i-1)*26,574,"",function()
			local e=filtered[(page-1)*10+i]
			local set=selected[e.kind]
			set[e.id]=not set[e.id] or nil
			if e.kind=="nodes" then build.modFlag=true end
			refresh()
		end)
	end
	controls.prev=button(-186,374,110,"Previous",function() page=math.max(1,page-1) refresh() end)
	controls.next=button(-62,374,110,"Next",function() page=page+1 refresh() end)
	controls.clear=button(62,374,110,"Clear locks",function()
		if next(selected.nodes) then build.modFlag=true end
		for _,kind in ipairs(kinds) do selected[kind]={} end
		refresh()
	end)
	controls.done=button(186,374,110,"Done",function() main:ClosePopup() end)
	refresh()
	main:OpenPopup(620,414,"Build locks (passives save with this tree)",controls,nil,"search","done")
end
return locks
