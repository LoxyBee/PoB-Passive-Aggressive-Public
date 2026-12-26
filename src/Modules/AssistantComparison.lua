-- Keep report order stable. Apply and History use the original row index.
local compare={}

function compare.markers(row)
	local marks={}
	for _,id in ipairs(row.remove or {}) do marks[id]="^1-" end
	for _,id in ipairs(row.add or {}) do marks[id]="^2+" end
	for _,edit in ipairs(row.attributes or {}) do marks[edit.id]="^3A" end
	if row.jewel then
		marks[row.jewel.id]="^xDB83FFJ"
		local source=tonumber((row.jewel.from or ""):match("(%d+)$"))
		if source then marks[source]="^xDB83FFJ" end
	end
	return marks
end

local function changes(row)
	return #row.add+#row.remove+#(row.attributes or {})+#(row.changes or {})
		+(row.equipment and 1 or 0)+(row.extraEquipment and 1 or 0)
		+(row.jewel and 1 or 0)+(row.otherSkill and #row.otherSkill.changes or 0)
end

function compare.open(entry,selectRow)
	local r,controls=entry.report,{}
	entry.pinned=entry.pinned or {}
	local pinned,order,page,size=entry.pinned,{},1,10
	local columns={
		{"Rank"},{"Primary","Objective"},{"EHP","TotalEHP"},{"Phys","PhysicalMaximumHitTaken"},
		{"Min ele","ElementalMinHit"},{"Chaos","ChaosMaximumHitTaken"},{"DPS","Damage"},
		{"Move","EffectiveMovementSpeedMod"},{"Edits"},
	}
	local anchor={"TOPLEFT",nil,"TOPLEFT"}
	local function button(x,y,w,label,action)
		return new("ButtonControl"):ButtonControl(anchor,{x,y,w,23},label,action)
	end
	local function label(x,y,text)
		return new("LabelControl"):LabelControl(anchor,{x,y,0,15},text)
	end
	local sort,ascending=1,true
	local function metric(row,key)
		if key=="Score" then return row.score and row.score*100 end
		return row.stats[key]
	end
	local function value(i)
		if sort==1 then return i end
		if sort==#columns then return changes(r.results[i]) end
		return metric(r.results[i],columns[sort][2])
	end
	local function refresh()
		order={}
		for i in ipairs(r.results) do order[i]=i end
		table.sort(order,function(a,b)
			if pinned[a]~=pinned[b] then return pinned[a]==true end
			local x,y=value(a),value(b)
			if x==y then return a<b end
			if not x or not y then return y==nil end
			if ascending then return x<y end
			return x>y
		end)
		for j,c in ipairs(columns) do
			controls["sort"..j].label=c[1]..(sort==j and (ascending and " +" or " -") or "")
		end
		for n=1,size do
			local i=order[(page-1)*size+n]
			local pin,open=controls["pin"..n],controls["open"..n]
			pin.shown,open.shown=i~=nil,i~=nil
			if i then
				local row=r.results[i]
				pin.label=pinned[i] and "Unpin" or "Pin"
				open.tooltipText="Open plan "..i..(row.jewel and " with "..(row.jewel.mode or "planned").." jewel" or "")
				for j,c in ipairs(columns) do
					local k=c[2]
					local delta=k and row.delta[k]
					local base=k and r.baseline[k]
					local text="-"
					if j==1 then text="#"..i
					elseif j==#columns then text=tostring(changes(row))
					elseif k=="Score" then text=string.format("%+.2f",metric(row,k))
					elseif delta and base then
						text=base>0 and string.format("%+.2f%%",delta/base*100) or string.format("%+.4g",delta)
					end
					controls[n..":"..j].label=text
				end
			end
			for j in ipairs(columns) do controls[n..":"..j].shown=i~=nil end
		end
		controls.page.label=page.." / "..math.ceil(#order/size)
		controls.prev.enabled=page>1
		controls.next.enabled=page*size<#order
	end
	controls.help=label(16,26,"Changes from search baseline. Click a header to sort. Pinned plans stay first. Rank follows the original search.")
	for j,c in ipairs(columns) do
		local x=75+(j-1)*80
		controls["sort"..j]=button(x,50,78,c[1],function()
			if sort==j then ascending=not ascending else ascending=j==1 or j==#columns end
			page,sort=1,j
			refresh()
		end)
		local start=c[2] and r.baseline[c[2]]
		controls["base"..j]=label(x+3,81,start and string.format("%.5g",start) or j==1 and "Current" or "")
	end
	for n=1,size do
		local y=105+(n-1)*27
		local function index() return order[(page-1)*size+n] end
		controls["pin"..n]=button(12,y,57,"Pin",function()
			local i=index()
			pinned[i]=not pinned[i] or nil
			page=1
			refresh()
		end)
		for j in ipairs(columns) do controls[n..":"..j]=label(78+(j-1)*80,y+4,"") end
		controls["open"..n]=button(796,y,68,"Details",function()
			local i=index()
			main:ClosePopup()
			selectRow(i)
		end)
	end
	controls.prev=button(14,385,85,"Previous",function() page=page-1 refresh() end)
	controls.page=label(111,389,"")
	controls.next=button(188,385,72,"Next",function() page=page+1 refresh() end)
	local options={{label="Movement speed",key="EffectiveMovementSpeedMod"}}
	if r.weighted then table.insert(options,{label="Weighted score (points)",key="Score"}) end
	for _,key in ipairs(r.targetKeys or {}) do
		if key~="EffectiveMovementSpeedMod" then table.insert(options,{key=key,label=key}) end
	end
	if #options>1 then
		controls.choose=label(289,389,"Custom column")
		controls.metric=new("DropDownControl"):DropDownControl(anchor,{410,385,306,23},options,function(_,choice)
			local k=choice.key
			columns[8]={k=="Score" and "Score" or k=="EffectiveMovementSpeedMod" and "Move" or "Custom",k}
			controls.base8.label=k=="Score" and "0" or string.format("%.5g",r.baseline[k] or 0)
			page,sort,ascending=1,8,false
			refresh()
		end)
	end
	controls.close=button(748,385,115,"Back",function() main:ClosePopup() end)
	refresh()
	main:OpenPopup(880,424,"Compare plans  |  "..r.objective,controls,nil,nil,"close")
end
return compare
