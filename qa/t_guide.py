import sim, re
def clean(c): return re.sub(r"\|c\w{8}|\|r|\|T.-\|t ?", "", str(c))
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
# ---------- a brand new install: nothing saved at all
P = sim.Player("Newbie", [(188, "Tiger Mastery")], [1, 2, 3])
L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
check("nothing pops up in the first seconds", not P.ev('QuestiesBestiesWelcome ~= nil and QuestiesBestiesWelcome:IsShown()'))
sim.pump(12)
lines = [clean(c) for c in P.chat()]
check("welcome page appears once, a few seconds in", P.ev('QuestiesBestiesWelcome:IsShown()'))
check("first login is quiet: only the two works-with notes", len(lines) == 2 and all("isn't installed" in l for l in lines), lines)
check("no tip while the welcome page is up", not P.ev('QuestiesBestiesCoach ~= nil and QuestiesBestiesCoach:IsShown()'))
do('QuestiesBestiesWelcome.go:Click()')
check("Take the tour: welcome closes, tour opens on step 1", (not P.ev('QuestiesBestiesWelcome:IsShown()')) and P.ev('QuestiesBestiesCoach:IsShown()') and "Step 1 of 3" in P.ev('QuestiesBestiesCoach.step:GetText()'))
check("step 1 is the Sync tab with the spotlight on + Add", do('return S.UI_CurrentTab()') == "sync" and "Add a friend" in P.ev('QuestiesBestiesCoach.headline:GetText()'))
check("Back is hidden on the first step", not P.ev('QuestiesBestiesCoach.back:IsShown()'))
do('QuestiesBestiesCoach.next:Click()')
check("step 2: Catch-up, and it says Questie is missing", do('return S.UI_CurrentTab()') == "catchup" and "needs Questie" in clean(P.ev('QuestiesBestiesCoach.body:GetText()')))
do('QuestiesBestiesCoach.back:Click()'); check("Back returns to step 1", do('return S.UI_CurrentTab()') == "sync")
do('S.UI_Tab("path")'); check("clicking a tab mid-tour jumps to that tab's step", "Step 3 of 3" in P.ev('QuestiesBestiesCoach.step:GetText()'))
check("last step says Finish", P.ev('QuestiesBestiesCoach.next:GetText()') == "Finish")
do('QuestiesBestiesCoach.next:Click()')
check("Finish closes the tour and remembers it", (not P.ev('QuestiesBestiesCoach:IsShown()')) and P.ev('QuestiesBestiesAccountDB.tour == true'))
check("toured tabs get no tip afterwards", do('S.UI_Tab("sync"); S.UI_Tab("catchup"); S.UI_Tab("path"); return QuestiesBestiesCoach:IsShown()') == False)
check("welcome doesn't come back on the next entering-world", (P.fire("PLAYER_ENTERING_WORLD", False, True), sim.pump(12), not P.ev('QuestiesBestiesWelcome:IsShown()'))[2])
lines = [clean(c) for c in P.chat()]
check("works-with notes are said once, not at every loading screen", not any("isn't installed" in l for l in lines), lines)
# ---------- help window
do('QuestiesBestiesFrame.helpBtn:Click()')
check("? opens Help on Getting started", P.ev('QuestiesBestiesHelp:IsShown()') and P.ev('QuestiesBestiesHelp.key') == "start")
n = 0
for k in ["sync", "offline", "catchup", "path", "status", "trouble", "credits"]:
    do(f'for _, b in ipairs(QuestiesBestiesHelp.nav) do if b.key == "{k}" then b:Click() end end')
    if P.ev('QuestiesBestiesHelp.key') == k: n += 1
check("all eight Help sections open", n == 7)
txt = do('local t = {}; for _, l in ipairs(QuestiesBestiesHelp.lines) do if l:IsShown() then t[#t + 1] = l:GetText() end end; return table.concat(t, " ")')
check("Credits names Questie, TomTom, ChatThrottleLib, LibDeflate", all(w in txt for w in ["Questie", "TomTom", "ChatThrottleLib", "LibDeflate"]))
alltext = ""
for k in ["start", "sync", "offline", "catchup", "path", "status", "trouble", "credits"]:
    do(f'S.UI_Help("{k}")')
    alltext += do('local t = {}; for _, l in ipairs(QuestiesBestiesHelp.lines) do if l:IsShown() then t[#t + 1] = l:GetText() end end; return table.concat(t, " ")')
check("no em dashes anywhere in Help", "—" not in alltext and "–" not in alltext)
do('S.UI_Help("trouble")')
check("Troubleshooting has the two print buttons, other sections don't", P.ev('QuestiesBestiesHelp.state:IsShown()') and (do('S.UI_Help("path"); return QuestiesBestiesHelp.state:IsShown()') == False))
do('S.UI_Help("trouble"); QuestiesBestiesHelp.state:Click(); QuestiesBestiesHelp.traffic:Click()')
check("print buttons work", any("QB state" in c for c in P.chat()))
do('QuestiesBestiesHelp.tour:Click()')
check("Replay the tour starts it again", P.ev('QuestiesBestiesCoach:IsShown()') and "Step 1" in P.ev('QuestiesBestiesCoach.step:GetText()'))
do('QuestiesBestiesCoach.close:Click()')
check("closing the tour with X ends it cleanly", (not P.ev('QuestiesBestiesCoach:IsShown()')) and do('return S.TourRunning()') == False and P.ev('QuestiesBestiesAccountDB.tour == true'))
do('QuestiesBestiesHelp.welcome:Click()'); check("Welcome page reopens from Help", P.ev('QuestiesBestiesWelcome:IsShown()'))
do('QuestiesBestiesWelcome.later:Click()')
# ---------- slash commands reach the same things
for c in ["help", "tour", "welcome", "offline", "add", "options", "bogus"]:
    okc = L.eval('function(c) return pcall(SlashCmdList.QUESTIESBESTIES, c) end')(c)
    if not (okc if isinstance(okc, bool) else okc[0]): check("/qb " + c, False)
check("slash commands for help, tour, welcome, offline work", True)
check("/qb tabs, mapinfo, raceinfo are gone (dev tools)", all(any("Commands:" in clean(x) for x in (P.chat(), L.eval('function(c) SlashCmdList.QUESTIESBESTIES(c) end')(c), P.chat())[2]) for c in ["tabs", "mapinfo", "raceinfo"]))
do('for _, w in ipairs(S.windows) do w:Hide() end')
# ---------- skipping the tour: every tab gets its tip once
Q = sim.Player("Skipper", [], [])
sim.pump(12)
def qdo(code): return Q.L.eval("function(S) " + code + " end")(Q.S)
qdo('QuestiesBestiesWelcome.later:Click()')
check("Skip for now: the tab you're on gives its tip straight away", Q.ev('QuestiesBestiesCoach:IsShown()') and Q.ev('QuestiesBestiesCoach.tipFor') == qdo('return S.UI_CurrentTab()'))
check("the tip offers the tour", Q.ev('QuestiesBestiesCoach.skip:IsShown()') and Q.ev('QuestiesBestiesCoach.skip:GetText()') == "Tour")
seen = 0
for t in ["path", "sync", "catchup"]:
    qdo(f'S.UI_Tab("{t}")')
    if Q.ev('QuestiesBestiesCoach:IsShown()') and Q.ev('QuestiesBestiesCoach.tipFor') == t: seen += 1
check("the other two tabs each tip once", seen == 2, seen)
qdo('QuestiesBestiesCoach.next:Click()')
again = 0
for t in ["path", "sync", "catchup"]:
    qdo(f'S.UI_Tab("{t}")')
    if Q.ev('QuestiesBestiesCoach:IsShown()'): again += 1
check("and never again", again == 0)
# ---------- account-wide: a second character on the same account sees none of it
acc = Q.L.eval('''function() local function lua(v) if type(v) ~= "table" then return type(v) == "string" and ("%q"):format(v) or tostring(v) end
    local t = {}; for k, x in pairs(v) do t[#t + 1] = "[" .. lua(k) .. "] = " .. lua(x) end return "{ " .. table.concat(t, ", ") .. " }" end
    return lua(QuestiesBestiesAccountDB) end''')()
R = sim.Player("Altchar", [], [], account="QuestiesBestiesAccountDB = " + acc)
sim.pump(12)
check("flags are account-wide (welcomed, hints carry to another character)", R.ev('QuestiesBestiesAccountDB.welcomed == true and QuestiesBestiesAccountDB.hints.path == true'))
# ---------- combat: nothing pops up mid-fight
C = sim.Player("Fighter", [], [], pre='INCOMBAT = true')
sim.pump(12)
check("in combat at login: no welcome page yet", not C.ev('QuestiesBestiesWelcome ~= nil and QuestiesBestiesWelcome:IsShown()'))
C.lua('INCOMBAT = false'); C.fire("PLAYER_REGEN_ENABLED")
check("it appears when the fight ends", C.ev('QuestiesBestiesWelcome:IsShown()'))
C.L.eval('function(S) QuestiesBestiesWelcome.later:Click(); QuestiesBestiesCoach:Hide(); INCOMBAT = true; S.TourStart() end')(C.S)
check("tour asked for in combat waits", not C.ev('QuestiesBestiesCoach:IsShown()'))
C.lua('INCOMBAT = false'); C.fire("PLAYER_REGEN_ENABLED")
check("and starts after", C.ev('QuestiesBestiesCoach:IsShown()'))
C.L.eval('function(S) S.TourEnd(false); INCOMBAT = true; S.UI_InvitePrompt("Someone", "123456") end')(C.S)
check("an invite during combat doesn't pop up", not C.ev('QuestiesBestiesInvite ~= nil and QuestiesBestiesInvite:IsShown()'))
C.lua('INCOMBAT = false'); C.fire("PLAYER_REGEN_ENABLED")
check("it shows when combat ends", C.ev('QuestiesBestiesInvite:IsShown()'))
# ---------- Reset all settings rebuilds the guide windows too
do('S.UI_Help("start"); S.ResetSettings(); S.UI_Help("sync"); S.TourStart()')
check("after a reset, Help and the tour still work", P.ev('QuestiesBestiesHelp:IsShown()') and P.ev('QuestiesBestiesCoach:IsShown()'))
do('S.TourEnd(false)')
# Sterling Quest Sync still installed: asked at login, before the welcome page; one click turns it off and reloads
BOTH = 'C_AddOns = C_AddOns or {}; C_AddOns.IsAddOnLoaded = function(n) return n == "Sterling" end; C_AddOns.DisableAddOn = function(n) TURNEDOFF = n end; ReloadUI = function() if QuestiesBestiesSaveFrame.ok:IsVisible() then RELOADED = true else REFUSED = true end end'
D = sim.Player("Switcher", [], [], pre=BOTH)
sim.pump(12)
check("both installed: asks to turn Sterling Quest Sync off, no welcome page yet", D.ev('QuestiesBestiesSaveFrame:IsShown()') and D.ev('QuestiesBestiesSaveFrame.title:GetText()') == "Sterling Quest Sync is on too" and not D.ev('QuestiesBestiesWelcome ~= nil and QuestiesBestiesWelcome:IsShown()') and D.ev('QuestiesBestiesAccountDB.welcomed') is None)
D.lua('QuestiesBestiesSaveFrame.ok:Click()')
check("Turn off: that one add-on off, then a reload while the button is still there", D.ev('TURNEDOFF') == "Sterling" and D.ev('RELOADED') is True and D.ev('REFUSED') is not True)
sim.pump(2)
check("a reload the game refuses: chat says to type /reload", any("Type /reload" in c for c in D.L.globals().CHAT.values()))
# the Map tab and the window's X, in a fight
C.L.eval('function(S) INCOMBAT = true; S.UI_ShowMap() end')(C.S)
check("the Map tab opens in combat, also with nothing to show", C.ev('QuestiesBestiesFrame:IsShown()') and C.L.eval('function(S) return S.UI_Page("map"):IsVisible() end')(C.S))
C.lua('QuestiesBestiesFrame.close:Click()')
check("the X closes it in combat too", not C.ev('QuestiesBestiesFrame:IsShown()'))
C.lua('INCOMBAT = false')
tot = P.errors() + Q.errors() + R.errors() + C.errors() + D.errors()
check("no Lua errors", tot == 0, tot)
snags = [clean(c) for p in (P, Q, R, C) for c in p.L.globals().CHAT.values() if "snag" in c]
check("no snags", not snags, snags[:3])
print("ALL OK" if ok else "SOME FAILED")
