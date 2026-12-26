-- Run from src. Replace a 17-node corridor while retaining its locked end.
local rebuild=dofile("Modules/AssistantRebuild.lua")
local nodes,scores={},{}
local function node(id,alloc,score)
	local n={id=id,type="Normal",linked={},alloc=alloc}
	nodes[id]=n
	scores[n]={singleStat=score or 0}
	return n
end
local function link(a,b)
	table.insert(a.linked,b)
	table.insert(b.linked,a)
end
local root=node(1,true)
for id=2,19 do link(nodes[id-1],node(id,true)) end
local bridge=node(20,false)
link(root,bridge)
link(bridge,nodes[19])
for id=21,38 do link(nodes[id-1],node(id,false,1)) end
local weapon=node(39,true)
weapon.allocMode=1
link(nodes[19],weapon)
local build={spec={nodes=nodes}}
for _,delta in ipairs({0,-1,1}) do
	local locks={nodes={[19]=true,[21]=true},pointDelta=delta}
	local report={baseline={Objective=1},rebuildCount=0}
	local co=coroutine.create(function()
		rebuild.search(build,root,locks,scores,function() return true end,report,function(plan)
			assert(plan.rebuild and #plan.remove==17 and #plan.add==17+delta)
			local retained={[19]=true,[39]=true}
			for _,id in ipairs(plan.remove) do assert(not retained[id]) end
			local added={}
			for _,id in ipairs(plan.add) do added[id]=true end
			assert(added[20] and added[21])
			report.rebuildCount=report.rebuildCount+1
		end)
	end)
	repeat local ok,err=coroutine.resume(co) assert(ok,err) until coroutine.status(co)=="dead"
	assert(report.rebuildCount>0 and nodes[2].alloc and not bridge.alloc)
end
print("Large reroutes, mandatory nodes, weapon attachment and point deltas passed")
