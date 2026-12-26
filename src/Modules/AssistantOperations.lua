-- Typed operations against the same objects used by the visible editor.
local operations = {}
local integer
-- Find distinct equal or near-equal routes without modifying the current build.
-- Reuses PoB's allocation path for the first route; later routes exclude an
-- internal node from each earlier route and ask PoB to path again.
function operations.routes(build, targetId, limit)
	local spec = build.spec
	assert((spec.allocMode or 0) == 0, "Route search currently supports normal passives only")
	local target = assert(spec.nodes[targetId], "Unknown target node")
	assert(not target.alloc, "Target is already allocated")
	limit = integer(limit or 5, 1, 12)
	local original = spec:GetAllocationPath(target, spec.allocMode or 0)
	assert(original, "No valid path to target")
	local results, seen = {}, {}
	local function add(path)
		if not path then return end
		local ids, stats = {}, {}
		for i = #path, 1, -1 do
			local node = path[i]
			if not node.alloc then
				table.insert(ids, node.id)
				for _, stat in ipairs(node.stats or {}) do table.insert(stats, stat) end
			end
		end
		local key = table.concat(ids, ",")
		if #ids > 0 and not seen[key] then
			seen[key] = true
			table.insert(results, { nodes = ids, cost = #ids, root = path.root and path.root.id, stats = stats })
		end
	end
	add(original)
	-- Temporary graph exclusion happens only in the local BFS. PoB itself is
	-- never mutated by this search; path constraints mirror GetAllocationPath.
	local function alternate(blocked)
		local queue, previous, visited, head = {}, {}, {}, 1
		for _, node in pairs(spec.allocNodes) do
			if node ~= blocked and spec:CanPathThroughAllocMode(spec.allocMode or 0, node) then
				queue[#queue + 1], visited[node] = node, true
			end
		end
		while queue[head] do
			local node = queue[head]; head = head + 1
			if node == target then
				local path, cursor = {}, target
				while previous[cursor] do table.insert(path, cursor); cursor = previous[cursor] end
				path.root = cursor
				return path
			end
			local allowed = true
			if node.unlockConstraint then
				for _, id in ipairs(node.unlockConstraint.nodes) do if not spec.nodes[id].alloc then allowed = false end end
			end
			if allowed then
				for _, other in ipairs(node.linked) do
					local open = true
					if other.unlockConstraint then
						for _, id in ipairs(other.unlockConstraint.nodes) do if not spec.nodes[id].alloc then open = false end end
					end
					if open and other ~= blocked and not visited[other] and not other.alloc and
						node.type ~= "Mastery" and other.type ~= "ClassStart" and other.type ~= "AscendClassStart" and
						(node.ascendancyName == other.ascendancyName or (not previous[node] and not other.ascendancyName)) and
						spec:CanPathThroughAllocMode(spec.allocMode or 0, other) then
						visited[other], previous[other] = true, node
						queue[#queue + 1] = other
					end
				end
			end
		end
	end
	for _, node in ipairs(original) do
		if node ~= target then add(alternate(node)) end
	end
	table.sort(results, function(a, b) return a.cost < b.cost end)
	while #results > limit do table.remove(results) end
	return results
end
integer = function(value, low, high)
	assert(type(value) == "number" and value == math.floor(value) and value >= low and value <= high, "Invalid integer")
	return value
end

function operations.capture(build)
	return { tree = build.spec:CreateUndoState(), skills = build.skillsTab:CreateUndoState(),
		items = build.itemsTab:CreateUndoState(), config = build.configTab:CreateUndoState(),
		level = build.characterLevel, auto = build.characterLevelAutoMode,
		flags = { build.modFlag, build.treeTab.modFlag, build.skillsTab.modFlag, build.itemsTab.modFlag, build.configTab.modFlag } }
end

function operations.restore(build, state)
	build.itemsTab:RestoreUndoState(state.items)
	build.spec:RestoreUndoState(state.tree)
	build.skillsTab:RestoreUndoState(state.skills)
	build.configTab:RestoreUndoState(state.config)
	build.characterLevel, build.characterLevelAutoMode = state.level, state.auto
	build.controls.characterLevel:SetText(state.level)
	build.controls.levelScalingButton.label = state.auto and "Auto" or "Manual"
	build.modFlag, build.treeTab.modFlag, build.skillsTab.modFlag, build.itemsTab.modFlag, build.configTab.modFlag = unpack(state.flags, 1, 5)
	build.configTab:BuildModList()
	build.buildFlag = true
end

function operations.inspect(build, request)
	local result = {}
	local query = string.lower(request.query or "")
	local function matches(name) return string.find(string.lower(name or ""), query, 1, true) end
	if request.kind == "classes" then
		for id, class in pairs(build.spec.tree.classes) do
			local entry = { id = id, name = class.name, ascendancies = {} }
			for ascendId, ascend in pairs(class.classes) do
				table.insert(entry.ascendancies, { id = ascendId, name = ascend.name })
			end
			table.insert(result, entry)
		end
	elseif request.kind == "gems" then
		for id, gem in pairs(build.data.gems) do
			if matches(gem.name) then table.insert(result, { id = id, name = gem.name, maxLevel = gem.naturalMaxLevel }) end
		end
	elseif request.kind == "nodes" then
		for id, node in pairs(build.spec.nodes) do
			if (not request.allocatedOnly or node.alloc) and
				(matches(node.dn or node.name) or matches(table.concat(node.sd or {}," "))) then
				local links = {}
				for _, other in ipairs(node.linked or {}) do links[#links+1] = other.id end
				table.insert(result, { id = id, name = node.dn or node.name, type = node.type, allocated = not not node.alloc,
					links = links, allocMode = node.allocMode or 0, ascendancy = node.ascendancyName,
					stats = node.sd or node.stats, path = node.path and #node.path, attribute = node.isAttribute })
			end
		end
	elseif request.kind == "skills" then
		for index, group in ipairs(build.skillsTab.socketGroupList) do
			local entry = { index = index, label = group.label, enabled = group.enabled, gems = {} }
			for gemIndex, gem in ipairs(group.gemList) do
				table.insert(entry.gems, { index = gemIndex, id = gem.gemId, name = gem.nameSpec, level = gem.level,
					quality = gem.quality, enabled = gem.enabled, error = gem.errMsg })
			end
			table.insert(result, entry)
		end
	elseif request.kind == "items" then
		for name, slot in pairs(build.itemsTab.slots) do
			local item = build.itemsTab.items[slot.selItemId]
			table.insert(result, { slot = name, nodeId = slot.nodeId, allocated = not slot.nodeId or not not build.spec.allocNodes[slot.nodeId], id = slot.selItemId, name = item and item.name, raw = item and item.raw })
		end
	elseif request.kind == "config" then
		for _, option in ipairs(require("Modules.ConfigOptions")) do
			if option.var and matches(option.var) then
				table.insert(result, { name = option.var, type = option.type, label = option.label, value = build.configTab.input[option.var], list = option.list })
			end
		end
	else error("Unknown inspection kind") end
	return result
end

function operations.apply(build, edit)
	assert(type(edit) == "table", "Expected an edit object")
	local spec = build.spec
	if edit.op == "set_class" then
		assert(spec.tree.classes[edit.id], "Unknown class id")
		for _, node in pairs(spec.allocNodes) do assert(node.type == "ClassStart" or node.type == "AscendClassStart", "Change class only on an empty tree") end
		spec:SelectClass(edit.id)
		build.treeTab.modFlag = true
	elseif edit.op == "set_ascendancy" then
		assert(spec.curClass.classes[edit.id], "Unknown ascendancy id")
		for _, node in pairs(spec.allocNodes) do assert(not node.ascendancyName or node.type == "AscendClassStart", "Remove ascendancy points before changing ascendancy") end
		spec:SelectAscendClass(edit.id)
		build.treeTab.modFlag = true
	elseif edit.op == "allocate_node" or edit.op == "deallocate_node" then
		local node = assert(spec.nodes[edit.id], "Unknown node id")
		assert(node.type ~= "ClassStart" and node.type ~= "AscendClassStart", "Cannot edit a starting node")
		if edit.op == "allocate_node" then
			assert(node.path, "No path to this node")
			spec:AllocNode(node)
			assert(spec.allocNodes[edit.id], "Node allocation failed")
		else spec:DeallocNode(node) end
		build.treeTab.modFlag = true
	elseif edit.op == "set_attribute" then
		local node = assert(spec.nodes[edit.id], "Unknown node id")
		assert(node.isAttribute and node.alloc, "Select an allocated attribute node")
		assert(spec:IsUnlockedAttributeForNodeId(edit.id, edit.attribute), "Attribute unavailable")
		local index = assert(spec:GetAttributeIndexForNodeId(edit.id, edit.attribute), "Unknown attribute")
		spec:SwitchAttributeNode(edit.id, index)
		spec:BuildAllDependsAndPaths()
		build.treeTab.modFlag = true
	elseif edit.op == "allocate_route" then
		assert(type(edit.nodes) == "table" and #edit.nodes > 0 and #edit.nodes <= 100, "Provide a route of 1 to 100 nodes")
		assert((spec.allocMode or 0) == 0, "Route allocation currently supports normal passives only")
		local targetId = edit.nodes[#edit.nodes]
		local candidates = operations.routes(build, targetId, 12)
		local found
		for _, route in ipairs(candidates) do
			if #route.nodes == #edit.nodes then
				local same = true
				for i, id in ipairs(edit.nodes) do if route.nodes[i] ~= id then same = false end end
				if same then found = true; break end
			end
		end
		assert(found, "Route is no longer valid; inspect routes again")
		for _, id in ipairs(edit.nodes) do
			local node = assert(spec.nodes[id], "Unknown route node")
			spec:AllocNode(node)
			assert(spec.allocNodes[id], "Route allocation failed")
		end
		build.treeTab.modFlag = true
	elseif edit.op == "set_skill_group" then
		assert(type(edit.gems) == "table" and #edit.gems >= 1 and #edit.gems <= 8, "Provide 1 to 8 gems")
		local group = { label = edit.label or "Assistant skill", enabled = true, includeInFullDPS = true,
			set1 = true, set2 = true, set3 = true, mainActiveSkill = 1, mainActiveSkillCalcs = 1, groupCount = 1, gemList = {} }
		for _, gem in ipairs(edit.gems) do
			assert(build.data.gems[gem.id], "Unknown gem id")
			table.insert(group.gemList, { gemId = gem.id, level = integer(gem.level or 1, 1, 40), quality = integer(gem.quality or 0, 0, 100),
				enabled = true, enableGlobal1 = true, enableGlobal2 = true, count = 1, corruptLevel = 0 })
		end
		local index = edit.index or #build.skillsTab.socketGroupList + 1
		integer(index, 1, #build.skillsTab.socketGroupList + 1)
		assert(not build.skillsTab.socketGroupList[index] or not build.skillsTab.socketGroupList[index].source, "Cannot replace an item-granted skill group")
		build.skillsTab:ProcessSocketGroup(group)
		for _, gem in ipairs(group.gemList) do assert(not gem.errMsg, gem.errMsg) end
		build.skillsTab.socketGroupList[index] = group
		build.skillsTab:SetDisplayGroup(group)
		build.skillsTab.controls.groupList.selIndex = index
		build.skillsTab.controls.groupList.selValue = group
		if edit.main ~= false then build.mainSocketGroup = index end
		build.skillsTab.modFlag = true
	elseif edit.op == "equip_item" then
		assert(type(edit.raw) == "string" and #edit.raw <= 16000, "Provide item text")
		local slot = assert(build.itemsTab.slots[edit.slot], "Unknown equipment slot")
		assert(not slot.nodeId or build.spec.allocNodes[slot.nodeId], "Allocate the jewel socket first")
		local item = new("Item"):Item(edit.raw)
		assert(item.base, "Item base could not be parsed")
		assert(build.itemsTab:IsItemValidForSlot(item, edit.slot), "Item is not valid for this slot")
		build.itemsTab:AddItem(item, true)
		slot:SetSelItemId(item.id)
		build.itemsTab:PopulateSlots()
		build.itemsTab.modFlag = true
	elseif edit.op == "set_config" then
		local found
		for _, option in ipairs(require("Modules.ConfigOptions")) do if option.var == edit.name then found = option; break end end
		assert(found, "Unknown configuration option")
		if found.type == "check" then assert(type(edit.value) == "boolean", "Expected a boolean")
		elseif found.type == "count" or found.type == "integer" then integer(edit.value, 0, 100000)
		elseif found.type == "list" then
			local valid
			for _, choice in ipairs(found.list or {}) do if choice.val == edit.value then valid = true end end
			assert(valid, "Unknown configuration choice")
		else error("This configuration type is not supported yet") end
		build.configTab.input[edit.name] = edit.value
		build.configTab:UpdateControls()
		build.configTab.modFlag = true
	else error("Unsupported edit: " .. tostring(edit.op)) end
	build.configTab:BuildModList()
	build.modFlag, build.buildFlag = true, true
end

return operations
