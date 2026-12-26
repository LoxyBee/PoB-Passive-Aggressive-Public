-- Local, opt-in live-app bridge. No network listener or arbitrary Lua execution.
local json = require("dkjson")
local guide = LoadModule("Modules/AssistantGuide")
local operations = LoadModule("Modules/AssistantOperations")
local simulation = LoadModule("Modules/AssistantSimulation")
local bridge = { revision = 0, lastPoll = -1000 }
local directory = assert(launch.assistantConnection.directory)
local session = assert(launch.assistantConnection.session)
local requestPath = directory .. "/request.json"
local responsePath = directory .. "/response.json"

local function writeFile(path, contents)
	local file = assert(io.open(path, "wb"))
	assert(file:write(contents))
	assert(file:close())
end

local function scalarMap(input)
	local output = {}
	for key, value in pairs(input or {}) do
		if type(value) == "string" or type(value) == "boolean" then
			output[tostring(key)] = value
		elseif type(value) == "number" and value == value and math.abs(value) < math.huge then
			output[tostring(key)] = value
		end
	end
	return output
end

function bridge:Snapshot(main)
	local build = main.mode == "BUILD" and main.modes.BUILD
	local xml = build and build.savers and build:SaveDB("assistant snapshot") or ""
	local identity = tostring(build and build.buildName) .. ":" .. tostring(build and build.dbFileName)
	if xml ~= self.lastXML or identity ~= self.lastIdentity or main.mode ~= self.lastMode then
		self.revision = self.revision + 1
		self.lastXML, self.lastIdentity, self.lastMode = xml, identity, main.mode
	end
	local state = { revision = self.revision, mode = main.mode, connected = true,
		protocol = 1, session = session, ready = not main.popups[1] and not main.newMode }
	if build and build.savers then
		state.build = { name = build.buildName, file = build.dbFileName,
			level = build.characterLevel, autoLevel = build.characterLevelAutoMode,
			view = build.viewMode, unsaved = not not build.unsaved,
			class = build.spec.curClassName, ascendancy = build.spec.curAscendClassName,
			stats = scalarMap(build.calcsTab.mainOutput), config = scalarMap(build.configTab.input),
			calculating = not not build.buildFlag }
	end
	state.canUndo = self.undo ~= nil and self.undo.afterXML == xml and self.undo.identity == identity
	return state, build, xml
end

local function setLevel(build, level, automatic)
	build.characterLevel = level
	build.characterLevelAutoMode = automatic
	build.controls.characterLevel:SetText(level)
	build.controls.levelScalingButton.label = automatic and "Auto" or "Manual"
	build.configTab:BuildModList()
	build.modFlag = true
	build.buildFlag = true
end

function bridge:Dispatch(main, request)
	assert(type(request) == "table", "Expected a JSON object")
	assert(request.session == session, "Wrong client session; reconnect")
	assert(type(request.id) == "string" and #request.id <= 100, "Missing request id")
	assert(type(request.expires) == "number" and request.expires >= os.time(), "Request expired")
	if request.command == "guide" then
		return { version = guide.version, text = guide.text }
	end
	local state, build, xml = self:Snapshot(main)
	if request.command == "state" then
		state.upstreamUpdate = launch.assistantUpdates.state
		state.agentGuide = { version = guide.version, command = "guide", text = guide.text }
		return state
	elseif request.command == "simulation_status" then
		assert(build and build.savers, "Open a build first")
		local report = build.simReport
		if not report then return {status="idle"} end
		if build.buildFlag or report.outputRevision ~= build.outputRevision or
			(report.revision and report.revision ~= state.revision) then return {status="stale"} end
		if build.simJob then
			return {status=report.status,phase=report.phase,coverage=report.coverage,completed=report.completed,total=report.total,revision=state.revision}
		end
		return report
	elseif request.command == "export_xml" then
		assert(build and build.savers, "Open a build first")
		return { state = state, xml = xml }
	elseif request.command == "inspect" then
		assert(build and build.savers, "Open a build first")
		return { revision = state.revision, entries = operations.inspect(build, request) }
	elseif request.command == "routes" then
		assert(build and build.savers, "Open a build first")
		return { revision = state.revision, routes = operations.routes(build, request.targetId, request.limit) }
	end
	assert(state.ready, "Close the dialog or wait for the build to finish opening")
	assert(request.expectedRevision == state.revision, "Build changed; read state again before editing")
	if request.command=="dependencies" then
		assert(build and build.savers and not build.simJob and not build.buildFlag,"Open a build and wait for calculations")
		local result=simulation.inspectDependencies(build,request.query)
		result.revision=state.revision
		return result
	elseif request.command=="discover_clusters" or request.command=="simulate_batch" then
		assert(build and build.savers,"Open a build first")
		local stat
		local key=request.kind and request.kind~="" and request.kind or "TotalEHP"
		for _,s in ipairs(data.powerStatList) do if s.stat==key and not s.ignoreForNodes then stat=s break end end
		local limit=request.limit or 20
		assert(limit>=1 and limit<=100,"Limit must be 1 to 100")
		local plans
		if request.command=="simulate_batch" then plans=assert(request.edits,"Provide batch plans") end
		local report=simulation.explore(build,stat,request.query,limit,false,plans,request.constraints)
		report.revision=state.revision
		return {status=report.status,revision=state.revision}
	elseif request.command == "compare_jewels" or request.command=="compare_gear" or request.command=="compare_supports" then
		assert(build and build.savers,"Open a build first")
		local stat
		for _,entry in ipairs(data.powerStatList) do
			if entry.stat and entry.stat==request.kind and not entry.ignoreForNodes then stat=entry break end
		end
		local report
		if request.command=="compare_supports" then
			assert(stat or not request.kind or request.kind=="","Unknown objective")
			report=simulation.supports(build,stat,request.targetId,request.limit,false)
		elseif request.command=="compare_gear" then
			report=simulation.gear(build,stat,request.edits,false)
		else
			report=simulation.jewels(build,stat,request.edits,request.limit,false)
		end
		report.revision=state.revision
		return {status=report.status,revision=state.revision}
	elseif request.command == "optimize_tree" or request.command=="optimize_build" then
		assert(build and build.savers,"Open a build first")
		local stat
		for _,entry in ipairs(data.powerStatList) do
			if entry.stat and entry.stat==request.kind and not entry.ignoreForNodes then stat=entry break end
		end
		assert(stat,"Choose a Power Report stat such as FullDPS or TotalEHP")
		assert(type(request.limit)=="number" and request.limit>=1 and request.limit<=12,"Depth must be 1 to 12")
		local report=simulation.start(build,nil,false,stat,request.constraints or {},request.limit,request.command=="optimize_build")
		report.revision=state.revision
		return {status=report.status,revision=state.revision}
	elseif request.command == "balance_attributes" then
		assert(build and build.savers,"Open a build first")
		local report=simulation.balanceAttributes(build,request.kind,request.constraints,false)
		report.revision=state.revision
		return {status=report.status,revision=state.revision}
	elseif request.command == "diagnose" then
		assert(build and build.savers,"Open a build first")
		local report=simulation.diagnose(build,false)
		report.revision=state.revision
		return {status=report.status,revision=state.revision}
	elseif request.command == "simulate_tree" or request.command == "check_pathing" then
		assert(build and build.savers, "Open a build first")
		local plans
		if request.command == "simulate_tree" then plans = assert(request.edits,"Missing plans") end
		local report = simulation.start(build,plans,false)
		report.revision=state.revision
		return {status=report.status,revision=state.revision}
	elseif request.command == "new_build" then
		assert(main.mode == "LIST", "Return to the build list first; an open build will never be replaced")
		assert(type(request.name) == "string" and #request.name > 0 and #request.name <= 100, "Invalid build name")
		main:SetMode("BUILD", false, request.name)
		self.undo = nil
	elseif request.command == "set_level" then
		assert(build and build.savers and not build.buildFlag, "Open a calculated build first")
		local level = request.level
		assert(type(level) == "number" and level == math.floor(level) and level >= 1 and level <= 100, "Level must be an integer from 1 to 100")
		writeFile(directory .. "/before-edit.xml", xml)
		self.undo = { level = build.characterLevel, auto = build.characterLevelAutoMode,
			modFlag = build.modFlag, identity = self.lastIdentity }
		setLevel(build, level, false)
	elseif request.command == "edit" then
		assert(build and build.savers and not build.buildFlag, "Open a calculated build first")
		assert(type(request.edits) == "table" and #request.edits > 0 and #request.edits <= 30, "Provide 1 to 30 edits")
		local saved = operations.capture(build)
		writeFile(directory .. "/before-edit.xml", xml)
		local ok, message = pcall(function()
			for _, edit in ipairs(request.edits) do operations.apply(build, edit) end
		end)
		if not ok then
			operations.restore(build, saved)
			self.pending = { request = request, frames = 0, failure = message }
			self.undo = nil
			return nil
		end
		self.undo = { saved = saved, identity = self.lastIdentity }
	elseif request.command == "save_draft" then
		assert(build and build.savers and not build.buildFlag, "Open a calculated build first")
		assert(type(request.name) == "string" and request.name:match("^[%w_-]+$") and #request.name <= 80, "Use a draft name containing only letters, digits, underscores and hyphens")
		local path = main.buildPath .. "Assistant-" .. request.name .. ".xml"
		local existing = io.open(path, "rb")
		if existing then existing:close(); error("Draft already exists; choose another name") end
		writeFile(path, xml)
		return { path = path, revision = state.revision }
	elseif request.command == "undo" then
		assert(state.canUndo, "Cannot undo: no bridge edit, or the build was changed afterwards")
		local previous = self.undo
		if previous.saved then
			operations.restore(build, previous.saved)
		else
			setLevel(build, previous.level, previous.auto)
			build.modFlag = previous.modFlag
		end
		self.undo = nil
	else
		error("Unsupported command: " .. tostring(request.command))
	end
	self.pending = { request = request, frames = 0 }
	return nil
end

function bridge:Reply(request, ok, result)
	local response = { id = type(request) == "table" and request.id or "invalid", ok = ok }
	if ok then response.result = result else response.error = tostring(result) end
	writeFile(responsePath .. ".tmp", json.encode(response))
	os.remove(responsePath)
	assert(os.rename(responsePath .. ".tmp", responsePath))
end

function bridge:OnFrame(main)
	if not self.lastHeartbeat or GetTime() - self.lastHeartbeat > 1000 then
		writeFile(directory .. "/heartbeat.json", json.encode({ session = session, time = os.time(), mode = main.mode }))
		self.lastHeartbeat = GetTime()
	end
	if self.pending then
		self.pending.frames = self.pending.frames + 1
		local build = main.mode == "BUILD" and main.modes.BUILD
		if not main.newMode and build and not build.buildFlag and self.pending.frames >= 2 then
			local state, _, xml = self:Snapshot(main)
			if self.undo and (self.pending.request.command == "set_level" or self.pending.request.command == "edit") then
				self.undo.afterXML = xml
				state.canUndo = true
			end
			table.insert(main.toastMessages, "Assistant: " .. self.pending.request.command .. "\nLive build updated; changes are not saved automatically.")
			self:Reply(self.pending.request, not self.pending.failure, self.pending.failure or state)
			self.pending = nil
		end
		if self.pending and os.time() > self.pending.request.expires then
			self:Reply(self.pending.request, false, "Recalculation did not finish; inspect state before proceeding")
			self.pending = nil
		end
		return
	end
	if GetTime() - self.lastPoll < 100 then return end
	self.lastPoll = GetTime()
	local file = io.open(requestPath, "rb")
	if not file then return end
	local text = file:read(65537)
	file:close()
	os.remove(requestPath)
	local request, _, decodeError = json.decode(text)
	if #text > 65536 or decodeError then
		self:Reply({}, false, decodeError or "Request exceeds 64 KiB")
		return
	end
	local ok, result = pcall(self.Dispatch, self, main, request)
	if not ok or result then self:Reply(request, ok, result) end
end

SetWindowTitle("Path of Building (PoE2) - Assistant Client")
return bridge
