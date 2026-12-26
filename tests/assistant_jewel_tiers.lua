-- Exercise actual spawn weights and item parsing with deterministic scoring.
dofile("HeadlessWrapper.lua")
newBuild()
build.spec:AllocNode(build.spec.nodes[31683])
build.buildFlag=true
for i=1,5 do runCallback("OnFrame") end
local jewels=LoadModule("Modules/AssistantJewels")
local function calc(change)
	local _,item=next(change.jewelSlots)
	local raw=item.raw
	return {TotalEHP=raw:find("Small Passive Skills") and 100 or 1,
		LifeRegenRecovery=raw:find("Life Regeneration rate") and 10 or 0}
end
for mode,count in pairs({Budget=1,Realistic=2,["High-end"]=3,Theoretical=4}) do
	local co=coroutine.create(function()
		local rows=jewels.placements(build,{stat="TotalEHP"},mode,0,calc,{},"Balanced",{},{},function() return false end)
		local basic,radius,pair,basicRecovery=false,false,false,false
		for _,row in ipairs(rows) do
			local info=row.placement.info
			local item=row.placement.slots[info.slot]
			assert(info.mode==mode)
			if info.family then
				radius=true
				assert(#item.explicitModLines==count)
				if info.raw:find("Effect of Notable") and info.raw:find("Life Regeneration rate") then
					pair=true
					if mode=="Realistic" then assert(item.baseName=="Time-Lost Ruby") end
				end
			else
				basic=true
				if info.raw:find("Life Regeneration rate") then basicRecovery=true end
				assert(#item.explicitModLines>=count)
			end
		end
		assert(basic and radius)
		if mode=="Realistic" then assert(pair and basicRecovery) end
	end)
	repeat local ok,err=coroutine.resume(co) assert(ok,err) until coroutine.status(co)=="dead"
	print(mode,count,"passed")
end
