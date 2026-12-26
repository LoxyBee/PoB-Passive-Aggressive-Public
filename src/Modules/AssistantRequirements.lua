local req={}
local glory=require("Modules.CalcGlory")
local banners=glory.targets
local modes={
	{label="Fresh",suffix="UsesPerTick",keep="keepBannerTicks",current="keepCurrentTicks",targets=banners},
	{label="Replacement",suffix="ReplacementUsesPerTick",keep="keepReplacementTicks",current="keepCurrentReplacementTicks",targets=glory.replacementTargets},
}
local function ticks(rate)
	return rate and rate>1 and "0" or rate and rate>0 and string.format("%.0f",1/rate) or "-"
end
local fields={
	{"minLifeLeech","LifeLeechRateTotal","Life leech / s"},
	{"minManaLeech","ManaLeechRateTotal","Mana leech / s"},
	{"minAccuracy","MainHandAccuracy","Main hand accuracy"},
	{"minHitChance","AccuracyHitChance","Chance to hit (%)",100},
	{"minAttackSpeed","AttacksPerSecond","Attacks / s"},
	{"minCritChance","CritChance","Effective critical chance (%)",100},
	{"minManaBalance","ManaBalance","Mana balance / s"},
	{"minPowerOnInfusion","PowerOnInfusion","Power per elemental infusion consumed"},
	{"minEnduranceOnStun","EnduranceOnHeavyStun","Endurance per rare or unique heavy stun"},
	{"minPowerOnShadeDeath","PowerOnShadeDeath","Power on Shade death (%)",100},
	{"minExtraPower","ExtraPowerChargeChance","Extra Power on gain (%)",100},
	{"minExtraFrenzy","ExtraFrenzyChargeChance","Extra Frenzy on gain (%)",100},
	{"minExtraEndurance","ExtraEnduranceChargeChance","Extra Endurance on gain (%)",100},
}

function req.metrics(out,values)
	for _,field in ipairs(fields) do
		local value=out[field[2]]
		values[field[2]]=type(value)=="number" and value or 0
	end
	for id in pairs(banners) do
		for _,mode in ipairs(modes) do
			local key=id..mode.suffix
			values[key]=out[key] or 0
		end
	end
	values.MainHandAccuracy=out.MainHand and out.MainHand.Accuracy or 0
	if values.AttacksPerSecond==0 then values.AccuracyHitChance=0 end
	values.ManaBalance=(out.NetManaRegen or out.ManaRegenRecovery or 0)
		+(out.ManaLeechRateTotal or 0)+(out.ManaOnHitRate or 0)-(out.ManaPerSecondCost or 0)
end

function req.tickSummary(values,replacement)
	local suffix=modes[replacement and 2 or 1].suffix
	local rates={}
	for _,name in ipairs({"Defiance","War","Dread"}) do
		local rate=values[name.."BannerPlayer"..suffix]
		rates[#rates+1]=ticks(rate)
	end
	local summary=table.concat(rates,"/")
	return summary,not summary:find("-",1,true)
end

function req.tickWarning(base,limits)
	for i,mode in ipairs(modes) do
		for id in pairs(banners) do
			local key=id..mode.suffix
			if limits[key] and (base[key] or 0)<limits[key] then
				return mode.label.." Glory ticks (Defiance/War/Dread) start at "..req.tickSummary(base,i==2)
					..". Target is "..req.tickSummary(limits,i==2)..".\nChoose Current to preserve existing refill times."
			end
		end
	end
end

function req.limits(settings,limits,base)
	for _,mode in ipairs(modes) do
		if settings[mode.keep] then
			for id,target in pairs(mode.targets) do
				local key=id..mode.suffix
				if settings[mode.current] then
					assert(base and (base[key] or 0)>0,"Current Glory ticks require passive refill on all three banners.")
					limits[key]=base[key]
				else
					if mode.targets==banners and settings.fastFresh then target=math.min(target,3)
					elseif mode.targets==glory.replacementTargets and settings.fastReplacement then target=1 end
					limits[key]=1/target
				end
			end
		end
	end
	for _,field in ipairs(fields) do
		local value=settings[field[1]]
		if value~=nil then
			assert(type(value)=="number" and value>=0 and value<math.huge and (not field[4] or value<=field[4]),
				"Invalid minimum for "..field[3])
			if value>0 or field[1]=="minManaBalance" then limits[field[2]]=value end
		end
	end
end

-- Compare reductions in unmet requirements on a common scale. The final
-- filter still checks every individual minimum against the full calculation.
function req.scorer(base,limits,keys)
	local targets={}
	for _,key in ipairs(keys or {}) do targets[key]=limits[key] end
	for id in pairs(banners) do
		for _,mode in ipairs(modes) do
			local key=id..mode.suffix
			targets[key]=limits[key]
		end
		local magnitude=id.."AllyMagnitude"
		targets[magnitude]=limits[magnitude]
	end
	for _,field in ipairs(fields) do
		local key=field[2]
		if limits[key] then targets[key]=limits[key] end
	end
	if not next(targets) then return end
	return function(stats)
		local gap=0
		for key,target in pairs(targets) do
			gap=gap+math.max(0,target-(stats[key] or 0))/math.max(1,math.abs(target-base[key]),target)
		end
		return gap
	end
end

function req.describe(r,row,text)
	for _,mode in ipairs(modes) do
		for _,name in ipairs({"Defiance","War","Dread"}) do
			local key=name.."BannerPlayer"..mode.suffix
			if r.limits and r.limits[key] then
				table.insert(text,name.." Banner "..mode.label.." ticks    "..ticks(r.baseline[key]).." -> "..ticks(row.stats[key]).."    Maximum "..ticks(r.limits[key]))
			end
		end
	end
	for _,field in ipairs(fields) do
		local key=field[2]
		if r.limits and r.limits[key] then
			table.insert(text,string.format("%s    %.5g -> %.5g    Minimum %g",field[3],r.baseline[key],row.stats[key],r.limits[key]))
		end
	end
end

function req.open(build,settings,bannerControl)
	local _,out=build.calcsTab:GetMiscCalculator()
	local current,controls={},{}
	req.metrics(out,current)
	controls.tip=new("LabelControl"):LabelControl(nil,{0,27,0,15},"Current main skill values shown. Leave blank to disable. Zero mana balance requires break-even.")
	for i,field in ipairs(fields) do
		local y=54+(i-1)*26
		controls[i]=new("LabelControl"):LabelControl({"TOPLEFT",nil,"TOPLEFT"},{22,y,0,16},field[3])
		controls[field[2]]=new("LabelControl"):LabelControl({"TOPLEFT",nil,"TOPLEFT"},{362,y,0,16},string.format("%.5g",current[field[2]]))
		controls[field[1]]=new("EditControl"):EditControl({"TOPLEFT",nil,"TOPLEFT"},{465,y,122,20},tostring(settings[field[1]] or ""),nil,"[^%d%.]",12)
	end
	controls.note=new("LabelControl"):LabelControl(nil,{0,401,0,14},"Extra charges need an existing source. Event triggers depend on your gameplay.")
	controls.mana=new("LabelControl"):LabelControl(nil,{0,422,0,14},"Mana balance estimates regeneration, leech and mana on hit minus main skill costs.")
	controls.keepBannerTicks=new("CheckBoxControl"):CheckBoxControl({"TOPLEFT",nil,"TOPLEFT"},{22,450,18},
		"Fresh ticks (Defiance/War/Dread) "..(settings.keepCurrentTicks and req.tickSummary(current) or settings.fastFresh and "2/3/3" or "2/4/4"),nil,nil,settings.keepBannerTicks or false)
	controls.keepBannerTicks.labelRight=true
	controls.keepBannerTicks.tooltipText="Requires all three banners in the active weapon set. Uses passive Glory only, including configured conditions."
	controls.bannerTicks=new("LabelControl"):LabelControl({"TOPLEFT",nil,"TOPLEFT"},{397,451,0,15},
		"Current: "..ticks(current.DefianceBannerPlayerUsesPerTick).." / "..ticks(current.WarBannerPlayerUsesPerTick).." / "..ticks(current.DreadBannerPlayerUsesPerTick))
	controls.save=new("ButtonControl"):ButtonControl(nil,{-62,486,110,22},"Use limits",function()
		local nextValues={keepBannerTicks=controls.keepBannerTicks.state,keepCurrentTicks=settings.keepCurrentTicks,fastFresh=settings.fastFresh}
		for _,f in ipairs(fields) do
			local buf=controls[f[1]].buf
			if buf~="" then nextValues[f[1]]=tonumber(buf) or -1 end
		end
		local ok,err=pcall(req.limits,nextValues,{},current)
		if not ok then main:OpenMessagePopup("Requirements",tostring(err)) return end
		settings.keepBannerTicks=nextValues.keepBannerTicks
		if bannerControl then bannerControl.state=settings.keepBannerTicks end
		for _,f in ipairs(fields) do settings[f[1]]=nextValues[f[1]] end
		main:ClosePopup()
	end)
	controls.cancel=new("ButtonControl"):ButtonControl(nil,{62,486,110,22},"Cancel",function() main:ClosePopup() end)
	main:OpenPopup(620,528,"Mechanical requirements",controls,nil,nil,"cancel")
end
return req
