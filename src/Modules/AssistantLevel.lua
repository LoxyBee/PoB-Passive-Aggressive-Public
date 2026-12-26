-- Project a level without editing the live character between coroutine yields.
local levels = {}

function levels.used(spec)
	local spent, _, _, _, a, b, c = spec:CountAllocNodes()
	return spent - a - b - c + math.max(a,b,c)
end

function levels.budget(build, level)
	assert(type(level)=="number" and level>=1 and level<=100 and level%1==0,"Target level must be a whole number from 1 to 100.")
	local points=level-1+(build.calcsTab.mainOutput.ExtraPoints or 0)
	for i = #build.acts, 1, -1 do
		if build.acts[i].level <= level then points=points+build.acts[i].questPoints break end
	end
	return points, points-levels.used(build.spec)
end

function levels.project(build,level)
	local projected=setmetatable({characterLevel=level,characterLevelAutoMode=false},{__index=build})
	local config=build.configTab
	local tab=setmetatable({build=projected,configSets=copyTable(config.configSets,true),varControls={}},{__index=config})
	projected.configTab=tab
	local id=config.activeConfigSetId
	tab.configSets[id]=copyTable(config.configSets[id])
	tab.input,tab.placeholder=tab.configSets[id].input,tab.configSets[id].placeholder
	-- Boss presets normally write defaults via controls tied to the live build.
	for key,control in pairs(config.varControls) do
		if control.SetPlaceholder then
			tab.varControls[key]=setmetatable({SetPlaceholder=function(_,value)
				tab.placeholder[key]=tonumber(value)
			end},{__index=control})
		else tab.varControls[key]=control end
	end
	tab:BuildModList()
	local calc,base=build.calcsTab.calcs.getMiscCalculator(projected)
	projected.calcsTab=setmetatable({build=projected,GetMiscCalculator=function() return calc,base end},{__index=build.calcsTab})
	return projected,calc,base
end

function levels.set(build,level,auto)
	build.characterLevel=level
	build.characterLevelAutoMode=auto
	build.controls.characterLevel:SetText(level)
	build.controls.levelScalingButton.label=auto and "Auto" or "Manual"
	build.configTab:BuildModList()
end

return levels
