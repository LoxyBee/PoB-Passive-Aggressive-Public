-- The upstream installer cannot safely write over a customised client.
-- A separate, non-interactive helper owns downloads and publishes status atomically.
local json = require("dkjson")
local updates = { state = { phase = "idle" } }
local active = { checking = true, downloading = true, verifying = true }
local function read(path)
    local f = io.open(path, "rb")
    if not f then return end
    local s = f:read(16384)
    f:close()
    return s
end

function updates.busy()
    return active[updates.state.phase] or false
end

function updates.start(stage)
    if updates.busy() or GetScriptPath() == "" then return end
    local exe = GetRuntimePath() .. "/AssistantUpdates.exe"
    local f = io.open(exe, "rb")
    if not f then
        updates.state = {phase="error",message="Missing update helper. Extract the full client ZIP."}
        return
    end
    f:close()
    updates.path = GetScriptPath() .. "/../.assistant-updates/status.json"
    updates.old = read(updates.path)
    updates.state = {phase="checking",message="Checking official releases..."}
    updates.changed = GetTime()
    updates.nextPoll = 0
    launch.lastUpdateCheck = GetTime()
    local ok = pcall(SpawnProcess, exe, stage and "stage" or "check")
    if not ok then updates.state = {phase="error",message="Could not start update helper."} end
end

function updates.poll()
    if not updates.busy() or GetTime() < updates.nextPoll then return end
    updates.nextPoll = GetTime() + 500
    local raw = read(updates.path)
    if raw and raw ~= updates.old then
        local value = json.decode(raw)
        if type(value) == "table" and type(value.phase) == "string" then
            updates.old, updates.state, updates.changed = raw, value, GetTime()
        end
    end
    if updates.busy() and GetTime() - updates.changed > 180000 then
        updates.state = {phase="error",message="No update progress for three minutes. Check your connection and retry."}
    end
end

function updates.label()
    local phase = updates.state.phase
    if phase == "available" then return "^x80D0FFUpdate available" end
    if phase == "ready" then return "^x70E090Review update" end
    if phase == "checking" then return "Checking..." end
    if phase == "downloading" then return "Downloading..." end
    if phase == "verifying" then return "Verifying..." end
    return "Check for Update"
end

function updates.handoff()
    local s = updates.state
    if s.phase ~= "ready" or not s.review then return end
    return "Review the PoB update in " .. s.review ..
        ". Follow UPDATE_POLICY.md from the custom client. Prefer upstream maths, stats and items, preserve our UI and workflows, and merge mixed files by function. Work in a separate candidate, test it and report conflicts. Do not overwrite or publish the live client."
end

function updates.open()
    local c = {}
    local function line(id, y, label)
        c[id] = new("LabelControl"):LabelControl(nil, {0,y,0,18}, label)
    end
    line("versions",22,function()
        local s=updates.state
        return "Installed base " .. launch.versionNumber .. (s.latest and "     Upstream "..s.latest.."     "..s.count.." changed paths" or "")
    end)
    line("status",49,function()
        return (updates.state.message or "Check for official PoB updates."):gsub("[\r\n%^]"," "):sub(1,68)
    end)
    line("notice",84,"Downloads go into .assistant-updates for local review.")
    line("size",106,"Allow about 1 GB free. Your installed client stays unchanged.")
    line("policy",128,"Prefer upstream calculations and data. Keep the custom interface.")
    line("detail",151,function()
        return updates.state.phase=="ready" and "Paste the copied request into your local coding agent." or "No builds or account details are sent to an AI service."
    end)
    c.check = new("ButtonControl"):ButtonControl(nil, {-194,188,116,24}, "Check again", function() updates.start(false) end)
    c.check.enabled = function() return not updates.busy() end
    c.download = new("ButtonControl"):ButtonControl(nil, {-36,188,182,24}, "Download for review", function() updates.start(true) end)
    c.download.enabled = function() return updates.state.phase=="available" end
    c.copy = new("ButtonControl"):ButtonControl(nil, {-36,188,182,24}, "Copy for agent", function()
        local prompt = updates.handoff()
        if prompt then Copy(prompt) c.copy.label = "Copied" end
    end)
    c.copy.shown = function() return updates.state.phase=="ready" end
    c.download.shown = function() return not c.copy.shown() end
    c.close = new("ButtonControl"):ButtonControl(nil, {181,188,134,24}, "Close", function() main:ClosePopup() end)
    main:OpenPopup(546,232,"PoB: Passive Aggressive  |  Upstream updates",c,nil,nil,"close")
end

return updates
