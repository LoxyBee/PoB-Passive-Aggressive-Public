-- Sidebar presentation state.  This is deliberately UI independent so builds can
-- persist preferences without coupling the XML format to TextListControl.
local sidebar = {}

function sidebar.new()
	return { collapsed = {}, hidden = {}, order = {}, pinned = {} }
end

local function bool(value)
	return value == true or value == "true" or value == "1"
end

function sidebar.load(state, xml)
	state = state or sidebar.new()
	for _, child in ipairs(xml or {}) do
		if child.elem == "SidebarSection" and child.attrib and child.attrib.key then
			state.collapsed[child.attrib.key] = bool(child.attrib.collapsed)
		elseif child.elem == "SidebarStat" and child.attrib and child.attrib.id then
			local id = child.attrib.id
			state.hidden[id] = bool(child.attrib.hidden)
			state.pinned[id] = bool(child.attrib.pinned)
			state.order[id] = tonumber(child.attrib.order) or state.order[id]
		end
	end
	return state
end

function sidebar.save(state, xml)
	for key, collapsed in pairs(state and state.collapsed or {}) do
		if collapsed then
			table.insert(xml, { elem = "SidebarSection", attrib = { key = key, collapsed = "true" } })
		end
	end
	local ids = {}
	for id in pairs(state and state.hidden or {}) do ids[id] = true end
	for id in pairs(state and state.pinned or {}) do ids[id] = true end
	for id in pairs(state and state.order or {}) do ids[id] = true end
	for id in pairs(ids) do
		local order = state.order[id]
		local hidden = state.hidden[id]
		local pinned = state.pinned[id]
		if hidden or pinned or order then
			table.insert(xml, { elem = "SidebarStat", attrib = {
				id = id, hidden = hidden and "true" or nil, pinned = pinned and "true" or nil,
				order = order and tostring(order) or nil,
			} })
		end
	end
	return xml
end

function sidebar.id(stat, index, actorName)
	if stat.sidebarId then return stat.sidebarId end
	return (actorName or "player") .. ":" .. (stat.stat or stat.label or "separator") .. ":" .. tostring(stat.childStat or "") .. ":" .. tostring(index or 0)
end

function sidebar.pins(state)
	local result = {}
	for id, pinned in pairs(state.pinned) do
		if pinned then table.insert(result,id) end
	end
	table.sort(result,function(a,b)
		local i,j = state.order[a] or 0,state.order[b] or 0
		if i == j then return a < b end
		return i < j
	end)
	return result
end

return sidebar
