-- Run from src with the headless runtime. No live bridge or clipboard.
dofile("HeadlessWrapper.lua")
local guide = LoadModule("Modules/AssistantGuide")
local copied
Copy = function(text) copied = text end
local function verifyPopup()
	local c = main.popups[1].controls
	assert(c.rules.readOnly and c.rules.buf == guide.text)
	c.copy.onClick()
	assert(copied == guide.text)
	c.close.onClick()
end
main:OpenAboutPopup()
main.popups[1].controls.agentGuide.onClick()
verifyPopup()
main:ClosePopup()
launch.assistantConnection = { directory = ".", session = "mock-session" }
local bridge = LoadModule("Modules/AssistantBridge")
local function request(command)
	return bridge:Dispatch(main, {command=command, id="test", session="mock-session", expires=os.time()+30})
end
local rules = request("guide")
assert(rules.text == guide.text and rules.version == guide.version and not rules.build)
for _, rule in ipairs({"Mind Over Matter", "keepCurrentTicks", "coverage per skill", "zero matches", "generated items"}) do
	assert(rules.text:find(rule, 1, true), "Missing global guidance for " .. rule)
end
newBuild()
for i=1,5 do runCallback("OnFrame") end
local before = request("state")
build.controls.more:Click()
main.popups[1].controls.action3:Click()
verifyPopup()
local after = request("state")
assert(before.build and after.revision == before.revision)
assert(after.agentGuide.text == rules.text and not rules.text:find("mock-session",1,true))
assert(request("guide").text == rules.text)
print("Global agent guide passed")
