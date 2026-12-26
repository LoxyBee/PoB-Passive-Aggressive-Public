-- Additional floors are resolved against the same baseline as the objective.
local targets = {}
local catalog = {
	{"EnemyCurseLimit","Curse limit"}, {"EnemyMarkLimit","Mark limit"},
	{"PresenceRadiusMetres","Presence radius","m"}, {"BannerAllyMagnitude","Banner aura (allies)","%"},
	{"TotalEHP","Effective hit pool"}, {"Life","Life"}, {"EnergyShield","Energy shield"},
	{"Armour","Armour"}, {"Evasion","Evasion"}, {"LifeRegenRecovery","Life regen / s"},
	{"EnergyShieldRegenRecovery","ES regen / s"},
	{"ManaCost","Mana cost"}, {"ManaPerSecondCost","Mana cost / s"}, {"LifeCost","Life cost"},
	{"Spirit","Spirit"}, {"SpiritUnreserved","Free spirit"}, {"Mana","Mana"},
	{"Damage","Damage (Full DPS)"}, {"RagePerMeleeHit","Rage per melee hit"},
	{"PhysicalMaximumHitTaken","Physical max hit"}, {"ElementalMinHit","Lowest elemental hit"},
	{"FireMaximumHitTaken","Fire max hit"}, {"ColdMaximumHitTaken","Cold max hit"},
	{"LightningMaximumHitTaken","Lightning max hit"}, {"ChaosMaximumHitTaken","Chaos max hit"},
	{"FireResist","Fire resistance","%"}, {"ColdResist","Cold resistance","%"},
	{"LightningResist","Lightning resistance","%"}, {"ChaosResist","Chaos resistance","%"},
	{"Str","Strength"}, {"Dex","Dexterity"}, {"Int","Intelligence"},
	{"EffectiveBlockChance","Block chance","%"}, {"EffectiveMovementSpeedMod","Movement speed","x"},
	{"BannerGloryTotal","Glory per 2s"}, {"AreaOfEffectRadiusMetres","Skill radius","m"},
}
-- Only counters present on this build appear in Add stat.
local tags={}
for _,def in pairs(require("Modules.Affinity").definitions) do tags[def.tag]=true end
for tag in pairsSortByKey(tags) do
	local label=tag:gsub("_"," "):gsub("^%l",string.upper)
	catalog[#catalog+1]={"AffinityItems_"..tag,label.." tag items"}
end
local byKey = {}
for _, field in ipairs(catalog) do byKey[field[1]] = field end

function targets.supports(key)
	return byKey[key] ~= nil
end

function targets.metrics(out, values)
	for _, field in ipairs(catalog) do
		local key = field[1]
		if type(out[key]) == "number" and values[key] == nil then values[key] = out[key] end
	end
	if out.FireMaximumHitTaken and out.ColdMaximumHitTaken and out.LightningMaximumHitTaken then
		values.ElementalMinHit = math.min(out.FireMaximumHitTaken, out.ColdMaximumHitTaken, out.LightningMaximumHitTaken)
	end
end

local function display(key, value)
	return string.format("%.6g", value) .. (byKey[key][3] or "")
end

local function minimum(base, row)
	local key, amount = row.key, tonumber(row.value)
	assert(byKey[key] and base[key] ~= nil, "Stat unavailable: "..tostring(key))
	assert(amount and amount >= 0 and amount < math.huge, "Enter a non-negative target for "..byKey[key][2])
	if row.percent then
		assert(base[key] > 0, "Use an absolute minimum for "..byKey[key][2])
		return base[key] * (amount / 100)
	end
	return amount
end

local modes={"Minimum","Maximum","Maintain","Maximise","Minimise","Prefer"}
local function weighted(mode)
	return mode=="Maximise" or mode=="Minimise" or mode=="Prefer"
end

function targets.resolve(base, limits, rows, report)
	if not rows or #rows == 0 then return end
	local keys, rules, ceilings = {}, {}, {}
	for _, row in ipairs(rows) do
		local key,mode = row.key,row.mode or "Minimum"
		assert(byKey[key] and base[key] and math.abs(base[key])<math.huge,"Stat unavailable: "..tostring(key))
		assert(not rules[key], "Duplicate stat: "..byKey[key][2])
		local rule={mode=mode}
		if mode=="Minimum" or mode=="Maximum" or mode=="Prefer" then rule.value=minimum(base,row) end
		if mode=="Minimum" or mode=="Maintain" then
			limits[key]=math.max(limits[key] or -math.huge,rule.value or base[key])
		elseif mode=="Maximum" then
			assert(not limits[key] or limits[key]<=rule.value,"Conflicting limits for "..byKey[key][2])
			ceilings[key]=rule.value
		elseif weighted(mode) then
			rule.weight=tonumber(row.weight or 100)
			assert(rule.weight and rule.weight>=1 and rule.weight<=1000,"Weight must be between 1 and 1000")
			if report then report.weighted=true end
		else error("Unknown target mode: "..tostring(mode)) end
		keys[#keys+1],rules[key]=key,rule
	end
	if report then report.rules,report.ceilings=rules,ceilings end
	return keys
end

-- The primary objective has weight 100. Legacy floors retain their loss penalty.
function targets.loss(report, stats)
	local loss = 0
	for _,key in ipairs(report.targetKeys) do
		local start,after = report.baseline[key],stats[key] or 0
		local rule=report.rules and report.rules[key]
		if rule and rule.weight then
			local scale=math.max(math.abs(start),1)
			local delta=(after-start)/scale
			if rule.mode=="Minimise" then delta=-delta end
			if rule.mode=="Prefer" then
				local function penalty(x)
					local gap=math.max(0,rule.value-x)/math.max(scale,rule.value)
					return gap*gap
				end
				delta=penalty(start)-penalty(after)
			end
			loss=loss-rule.weight/100*delta
		elseif (not rule or rule.mode=="Minimum") and start>0 and key~=report.targetStat and not (key=="Damage" and report.targetStat=="FullDPS") then
			loss=loss+math.max(0,1-after/start)
		end
	end
	return loss
end

function targets.score(report,row)
	return row.gain/math.max(math.abs(report.baseline.Objective),1) - (report.targetKeys and targets.loss(report,row.stats) or 0)
end

function targets.describe(report, row, lines)
	if not report.targetKeys then return end
	if report.weighted then lines[#lines+1]=string.format("Weighted score  %+.2f points   |   Primary weight 100",100*row.score) end
	for _, key in ipairs(report.targetKeys) do
		local before, after = report.baseline[key], row.stats[key]
		local rule=report.rules[key]
		local diff = before > 0 and string.format("  (%+.1f%%)", 100*(after/before-1)) or ""
		local value=rule.mode=="Minimum" and report.limits[key] or rule.value
		local suffix=rule.mode..(value and " "..display(key,value) or "")..(rule.weight and "  weight "..rule.weight or "")
		lines[#lines+1] = byKey[key][2].."    "..display(key,before).." -> "..display(key,after)..diff.."    "..suffix
	end
end

-- Fixed controls are rebound on page changes, so the list can cover the full catalog.
function targets.editor(controls, base, settings, bannerBuild, setObjective)
	local anchor = {"TOPLEFT",nil,"TOPLEFT"}
	local function label(x,y,text)
		local c = new("LabelControl"):LabelControl(anchor,{x,y,0,15},text)
		table.insert(controls,c)
		return c
	end
	local function button(x,y,w,text,fn)
		return new("ButtonControl"):ButtonControl(anchor,{x,y,w,23},text,fn)
	end
	local rows, cells, page, size = {}, {}, 1, 7
	local previous = settings.targets
	local choices = {}
	settings.targets = rows
	local function add(key, percent)
		if not base[key] or base[key]<0 or base[key]==math.huge then return end
		for i,row in ipairs(rows) do if row.key==key then return i end end
		local relative = base[key]>0
		table.insert(rows,{key=key,percent=relative,value=relative and tostring(percent or 100) or "0"})
		return #rows
	end
	local function refresh()
		local selected = {}
		for _,row in ipairs(rows) do selected[row.key]=true end
		local available = {}
		for _,choice in ipairs(choices) do
			if not selected[choice.key] then table.insert(available,choice) end
		end
		controls.addTarget.enabled = #available>0
		controls.addStat.enabled = #available>0
		controls.addStat.list = #available>0 and available or {{label="All available stats added"}}
		controls.addStat.selIndex = 1
		local pages = math.max(1,math.ceil(#rows/size))
		page = math.min(page,pages)
		controls.targetPage.label = page.." / "..pages
		controls.prevTargets.enabled = page>1
		controls.nextTargets.enabled = page<pages
		for i,c in ipairs(cells) do
			local row = rows[(page-1)*size+i]
			for _,v in pairs(c) do v.shown = row ~= nil end
			if row then
				c.name.label = byKey[row.key][2]
				c.current.label = display(row.key,base[row.key])
				for j,name in ipairs(modes) do if name==(row.mode or "Minimum") then c.goal.selIndex=j end end
				local valueNeeded=not row.mode or row.mode=="Minimum" or row.mode=="Maximum" or row.mode=="Prefer"
				c.mode.shown,c.value.shown,c.weight.shown=valueNeeded,valueNeeded,weighted(row.mode)
				c.weight:SetText(tostring(row.weight or 100))
				c.mode.selIndex = row.percent and 1 or 2
				c.mode.enabled = base[row.key]>0
				c.value:SetText(row.value)
			end
		end
	end
	label(20,93,"^xE0C080Stat")
	label(180,93,"^xE0C080Current")
	label(253,93,"^xE0C080Goal")
	label(358,93,"^xE0C080Target")
	label(425,93,"^xE0C080Unit")
	label(490,93,"^xE0C080Weight")
	for i=1,size do
		local y=118+(i-1)*33
		local function row() return rows[(page-1)*size+i] end
		local c={}
		cells[i]=c
		c.name=label(20,y+3,"")
		c.current=label(180,y+3,"")
		c.goal=new("DropDownControl"):DropDownControl(anchor,{251,y,101,22},modes,function(_,mode)
			if row() then row().mode=mode refresh() end
		end)
		c.goal.tooltipText="Minimum keeps a floor and penalises losses. Maximum sets a ceiling. Maintain keeps at least today's value. Maximise and Minimise reward changes. Prefer rewards progress up to a target."
		c.weight=new("EditControl"):EditControl(anchor,{490,y,50,22},"100",nil,"%D",4,function(buf)
			if row() then row().weight=buf end
		end)
		c.weight.tooltipText="Relative importance from 1 to 1000. The main objective has weight 100."
		c.value=new("EditControl"):EditControl(anchor,{356,y,65,22},"",nil,"[^%d%.]",12,function(buf)
			if row() then row().value=buf end
		end)
		c.mode=new("DropDownControl"):DropDownControl(anchor,{425,y,61,22},{"%","Flat"},function(index)
			local item=row()
			if not item then return end
			local ok,floor=pcall(minimum,base,item)
			item.percent=index==1
			if ok then
				local amount=item.percent and 100*floor/base[item.key] or floor
				item.value=string.format("%.12g",amount)
				c.value:SetText(item.value)
			end
		end)
		c.value.tooltipText=function()
			if not row() then return "" end
			local ok,v=pcall(minimum,base,row())
			return ok and "Target in current units: "..display(row().key,v) or "Invalid target"
		end
		c.remove=button(544,y,24,"-",function()
			table.remove(rows,(page-1)*size+i)
			refresh()
		end)
		c.remove.tooltipText="Remove this limit"
		for k,v in pairs(c) do controls["target"..i..k]=v end
	end
	controls.prevTargets=button(444,355,36,"<",function() page=page-1 refresh() end)
	controls.nextTargets=button(532,355,36,">",function() page=page+1 refresh() end)
	controls.targetPage=label(490,359,"")
	for _,field in ipairs(catalog) do
		local key=field[1]
		if base[key] and base[key]>=0 and base[key]<math.huge then
			table.insert(choices,{key=key,label=field[2].."  ("..display(key,base[key])..")"})
		end
	end
	controls.addStat=new("DropDownControl"):DropDownControl(anchor,{20,355,292,23},choices)
	controls.addTarget=button(320,355,102,"+ Add stat",function()
		local choice=controls.addStat.list[controls.addStat.selIndex]
		if choice then page=math.ceil(add(choice.key)/size) refresh() end
	end)
	-- Sidebar actions can also focus a goal already supplied by a preset.
	function controls.addTarget:FocusStat(key)
		if not byKey[key] then return false end
		local index = add(key)
		if not index then return false end
		page = math.ceil(index/size)
		refresh()
		return true
	end
	local function preset(index, explicit)
		for i=#rows,1,-1 do rows[i]=nil end
		if index~=4 then add("TotalEHP") end
		if index==1 then
			add("PresenceRadiusMetres",95)
			if base.BannerAllyMagnitude then add("BannerAllyMagnitude") end
			if (base.SpiritUnreserved or 0)>=0 then add("SpiritUnreserved") end
		elseif index==2 then
			for _,key in ipairs({"Life","EnergyShield","PhysicalMaximumHitTaken","ElementalMinHit","ChaosMaximumHitTaken"}) do
				if (base[key] or 0)>0 then add(key,95) end
			end
		end
		if explicit and index<=2 then setObjective("TotalEHP") end
		settings.preset=index
		page=1
		refresh()
	end
	label(20,58,"Preset")
	controls.preset=new("DropDownControl"):DropDownControl(anchor,{150,53,260,23},{"EHP + banner support","EHP + defences","Keep EHP only","Empty list"})
	controls.loadPreset=button(420,53,148,"Load preset",function() preset(controls.preset.selIndex,true) end)
	controls.loadPreset.tooltipText="Replace the stat list with limits based on this build. Locks and separate requirements stay active."
	controls.preset.selIndex=settings.preset or (bannerBuild and 1 or 3)
	if previous then
		for _,row in ipairs(previous) do
			if byKey[row.key] and base[row.key] and base[row.key]>=0 and base[row.key]<math.huge then
				if row.percent and base[row.key]==0 then row.percent=false row.value="0" end
				table.insert(rows,row)
			end
		end
		refresh()
	else
		preset(controls.preset.selIndex,false)
	end
	label(20,397,"% uses current stats. Flat uses native units. Main objective weight is 100.")
end
return targets
