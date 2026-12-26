-- In-app tree search seeded by PoB's existing Power Report candidates.
local operations = LoadModule("Modules/AssistantOperations")
local json = require("dkjson")
local analysis = {}

local function lowerIsBetter(build, powerStat)
	for _, displayStat in ipairs(build.displayStats or {}) do
		if displayStat.stat == powerStat.stat then return not not displayStat.lowerIsBetter end
	end
	return false
end

local function startTargets(build, targets, powerStat, routesPerTarget, title)
	assert(not build.assistantTreeAnalysis and not build.simJob, "A tree analysis is already running")
	assert(not build.buildFlag, "Wait for the current build calculation to finish")
	assert(powerStat and powerStat.stat, "Choose a specific stat in the Tree Power Report first")
	assert((build.spec.allocMode or 0) == 0, "Tree analysis currently supports the normal passive tree only")
	local routeJobs, routeableTargets = {}, 0
	for _, target in ipairs(targets) do
		local ok, routes = pcall(operations.routes, build, target.id, routesPerTarget)
		if ok and #routes > 0 then
			routeableTargets = routeableTargets + 1
			for _, route in ipairs(routes) do
				table.insert(routeJobs, { target = target.name, targetId = target.id,
					cluster = target.cluster, route = route })
			end
		end
	end
	assert(#routeJobs > 0, "No reachable candidate routes were found")
	local calcFunc, calcBase = build.calcsTab:GetMiscCalculator()
	assert(calcFunc and calcBase, "PoB's calculator is not ready")
	local isLowerBetter = lowerIsBetter(build, powerStat)
	local metricFields = { "FullDPS", "TotalDPS", "TotalDot", "Life", "EnergyShield", "TotalEHP",
		"PhysicalMaximumHitTaken", "FireMaximumHitTaken", "ColdMaximumHitTaken",
		"LightningMaximumHitTaken", "ChaosMaximumHitTaken" }
	local baselineMetrics = {}
	for _, key in ipairs(metricFields) do baselineMetrics[key] = calcBase[key] or 0 end
	local list = build.treeTab.controls.powerReportList
	list.label = "Analysing relevant tree routes with PoB's calculator..."
	local job = { title = title, outputRevision = build.outputRevision, list = list,
		routeCount = #routeJobs, completed = 0, candidates = routeableTargets, baseline = baselineMetrics }
	job.co = coroutine.create(function()
		local results = {}
		local useFullDPS = calcBase.FullDPS ~= nil
		for _, routeJob in ipairs(routeJobs) do
			local addNodes = {}
			for _, id in ipairs(routeJob.route.nodes) do
				addNodes[assert(build.spec.nodes[id], "Route node no longer exists")] = true
			end
			local output = calcFunc({ addNodes = addNodes }, useFullDPS, nil, false)
			local delta = build.calcsTab:CalculatePowerStat(powerStat, output, calcBase)
			local gain = isLowerBetter and -delta or delta
			local stats, statDeltas = {}, {}
			for _, key in ipairs(metricFields) do
				stats[key] = output[key] or 0
				statDeltas[key] = stats[key] - baselineMetrics[key]
			end
			table.insert(results, { target = routeJob.target, targetId = routeJob.targetId,
				cluster = routeJob.cluster, cost = routeJob.route.cost, nodes = routeJob.route.nodes,
				delta = delta, gain = gain, perPoint = gain / routeJob.route.cost,
				stats = stats, statDeltas = statDeltas })
			coroutine.yield()
		end
		table.sort(results, function(a, b)
			if a.perPoint == b.perPoint then
				if a.gain == b.gain then return a.cost < b.cost end
				return a.gain > b.gain
			end
			return a.perPoint > b.perPoint
		end)
		return results, powerStat.label
	end)
	build.assistantTreeAnalysis = job
end

function analysis.Start(build, targetId, powerStat)
	local node = assert(build.spec.nodes[targetId], "The selected node is no longer in this tree")
	assert(not node.alloc, "Choose an unallocated node from the Power Report")
	startTargets(build, { { id = targetId, name = node.dn } }, powerStat, 8, "Paths to " .. node.dn)
end

function analysis.StartRelevant(build, powerStat, maxTargets, routesPerTarget)
	maxTargets = maxTargets or 16
	routesPerTarget = routesPerTarget or 3
	assert(powerStat and powerStat.stat, "Choose a specific stat in the Tree Power Report first")
	local list = build.treeTab.controls.powerReportList
	local isLowerBetter = lowerIsBetter(build, powerStat)
	local candidates, seen = {}, {}
	for _, entry in ipairs(list.originalList or {}) do
		local node = build.spec.nodes[entry.id]
		if node and not node.alloc and node.path and not seen[entry.id] then
			local value = entry.pathDist == "Cluster" and entry.power or entry.pathPower
			value = tonumber(value) or entry.power or 0
			local relevance = isLowerBetter and -value or value
			if relevance > 0 then
				seen[entry.id] = true
				table.insert(candidates, { id = entry.id, name = entry.name,
					cluster = entry.pathDist == "Cluster" or node.id >= 65536, relevance = relevance })
			end
		end
	end
	table.sort(candidates, function(a, b) return a.relevance > b.relevance end)
	while #candidates > maxTargets do table.remove(candidates) end
	assert(#candidates > 0, "The Power Report has no reachable candidates with positive power for this stat")
	startTargets(build, candidates, powerStat, routesPerTarget, "Relevant tree routes")
end

function analysis.Step(build)
	local job = build.assistantTreeAnalysis
	if not job then return end
	if build.outputRevision ~= job.outputRevision then
		job.list.label = "Tree analysis stopped because the build changed."
		build.assistantTreeAnalysis = nil
		return
	end
	local ok, results, statLabel = coroutine.resume(job.co)
	if not ok then
		job.list.label = "Tree analysis failed; refresh the Power Report and try again."
		build.assistantTreeAnalysis = nil
		main:OpenMessagePopup("Tree Analysis", tostring(results))
		return
	end
	if coroutine.status(job.co) ~= "dead" then
		job.completed = job.completed + 1
		job.list.label = string.format("Analysing routes... %d/%d", job.completed, job.routeCount)
		return
	end
	job.list.label = "Tree analysis complete. Results are ranked by gain per point."
	build.assistantTreeAnalysis = nil
	local savedPath
	local connection = launch.assistantConnection
	if connection and connection.directory then
		local path = connection.directory .. "/tree-analysis.json"
		local file = io.open(path .. ".tmp", "wb")
		if file then
			local encoded = json.encode({ title = job.title, outputRevision = job.outputRevision,
				stat = statLabel, baseline = job.baseline, candidateCount = job.candidates,
				routeCount = job.routeCount, routes = results })
			local wrote = encoded and file:write(encoded)
			local closed = file:close()
			if wrote and closed then
				os.remove(path)
				if os.rename(path .. ".tmp", path) then savedPath = path end
			end
		end
	end
	local lines = { "Ranked by gain per point for " .. statLabel .. ".", "Top candidate paths:" }
	local shown = math.min(8, #results)
	for index = 1, shown do
		local result = results[index]
		local sign = result.gain >= 0 and "+" or ""
		local kind = result.cluster and " [cluster]" or ""
		lines[#lines + 1] = string.format("%d. %s%s | %d points | %s%.2f total | %s%.2f/point",
			index, result.target, kind, result.cost, sign, result.gain, sign, result.perPoint)
	end
	if shown == 0 then lines[#lines + 1] = "No candidate routes were available." end
	lines[#lines + 1] = string.format("Scanned %d relevant targets across %d route candidates.", job.candidates, job.routeCount)
	lines[#lines + 1] = "Each route is evaluated separately; combinations across targets are not searched yet."
	if savedPath then lines[#lines + 1] = "Structured results saved for follow-up analysis." end
	main:OpenMessagePopup(job.title, table.concat(lines, "\n"))
end

return analysis
