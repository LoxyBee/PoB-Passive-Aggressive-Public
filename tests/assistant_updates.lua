dofile("HeadlessWrapper.lua")
local u=launch.assistantUpdates
assert(launch.devMode and not main.controls.devMode)
assert(u.label()=="Check for Update")
u.state={phase="available",latest="0.28.1",count=698}
main.controls.checkUpdate:Click()
local c=main.popups[1].controls
assert(c.download.shown() and c.download.enabled() and not c.copy.shown())
assert(c.versions.label():find("698"))
runCallback("OnFrame")
assert(not launch.promptMsg,launch.promptMsg)
local copied
Copy=function(text) copied=text end
u.state={phase="ready",latest="0.28.1",count=698,review="REVIEW.md"}
assert(c.copy.shown() and not c.download.shown())
c.copy:Click()
assert(copied:find("UPDATE_POLICY.md",1,true))
c.close:Click()
assert(not main.popups[1])
for _,s in ipairs(main.toastMessages) do assert(not s:find("Developer Mode")) end
print("Review handoff, check button and startup passed")
