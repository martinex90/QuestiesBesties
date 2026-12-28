# The status word per partner on the Sync tab, and words that don't belong in visible text
import sim
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'SterlingQuestAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
FRIEND = 'C_FriendList = { GetNumFriends = function() return 1 end, GetFriendInfoByIndex = function() return { name = "%s", connected = true } end }'
SV = 'SterlingQuestDB = { opts = { chat_sync = 3 } }'
R = sim.Player("Kaelith Emberfall", [(188, "Tiger Mastery")], [185], account=ACC, sv=SV, pre=FRIEND % "Brannoc Ashvale")
L = sim.Player("Brannoc Ashvale", [(200, "Raptor Mastery")], [185], account=ACC, sv=SV, pre=FRIEND % "Kaelith Emberfall")
R.S.AddPartner("Brannoc Ashvale", True); L.S.AddPartner("Kaelith Emberfall", True)
sim.pump(60)
state = lambda P, n: P.L.eval('function(S) local k, t = S.PartnerSyncState("%s"); return k, t end' % n)(P.S)
k, t = state(R, "Brannoc Ashvale")
check("synced partner: Up to date", k == "current" and t.endswith("Up to date"), (k, t))
check("Up to date is green", R.L.eval('function(S) local _, _, r, g, b = S.PartnerSyncState("Brannoc Ashvale"); return g > r and g > b end')(R.S))
R.L.eval('function(S) S.pending["Brannoc Ashvale"] = { mode = "quick", at = GetTime() } end')(R.S)
k, t = state(R, "Brannoc Ashvale")
check("live sync running: Syncing...", k == "syncing" and t == "Syncing...", (k, t))
R.L.eval('function(S) S.pending["Brannoc Ashvale"] = nil end')(R.S)
check("sync over: back to Up to date", state(R, "Brannoc Ashvale")[0] == "current")
R.L.eval('function(S) S.AddPartner("Mirelle Duskwhisper", true) end')(R.S)
check("never synced: Not synced yet", state(R, "Mirelle Duskwhisper")[1] == "Not synced yet", state(R, "Mirelle Duskwhisper"))
R.L.eval('function(S) S.FindPartner("Mirelle Duskwhisper").on = false end')(R.S)
check("sync switched off", state(R, "Mirelle Duskwhisper")[1] == "Sync disabled")
# the Sync tab row shows it
R.L.eval('function(S) S.UI_Toggle(true); S.UI_Tab("sync"); S.UI_Update() end')(R.S)
rows = R.L.eval('''function(S) local t = {}
  for _, r in ipairs(S.UI_Page("sync").rows or {}) do if r:IsShown() and r.p then t[#t + 1] = r.p.name .. "=" .. (r.last:GetText() or "") end end
  return table.concat(t, ";") end''')(R.S)
check("rows show it", "Up to date" in rows and "Sync disabled" in rows, rows)
check("no 'synced ... ago' on the rows any more", "synced " not in rows, rows)
# no player-facing jargon in the add-on's own text
import re, glob, os
bad = []
for f in glob.glob(os.path.join(sim.SRC, "*.lua")):
    for i, line in enumerate(open(f, encoding="utf-8"), 1):
        code = line.split("--")[0]
        for m in re.finditer(r'"((?:[^"\\]|\\.)*)"', code):
            txt = m.group(1)
            if " " in txt.strip() and re.search(r"(?i)\b(inbox|outbox|packets?|guids?|proto|wtf)\b", txt):
                bad.append(os.path.basename(f) + ":" + str(i) + " " + txt[:60])
check("no inbox/outbox/packet/GUID/proto/WTF in visible text", not bad, bad)
old = []
for f in glob.glob(os.path.join(sim.SRC, "*.lua")):
    for i, line in enumerate(open(f, encoding="utf-8"), 1):
        code = line.split("--")[0]
        for m in re.finditer(r'"((?:[^"\\]|\\.)*)"', code):
            if re.search(r"Sterling Sync|Sterling Quest Sync app|helper add-on|Quest Tracker", m.group(1)): old.append(os.path.basename(f) + ":" + str(i))
check("no old app names in visible text", not old, old)
# ---------- live sync has no switch in Options any more: partners are ticked on the Sync tab, /sterling sync pauses everyone
TEXT = '''function(want) local function walk(o) if o._shown == false then return end if o._kind == "FontString" and tostring(o._text or ""):find(want, 1, true) then return true end
    for _, c in ipairs(o._children or {}) do if walk(c) then return true end end end return walk(SterlingQuestFrame) or false end'''
seen = lambda P, want: P.L.eval(TEXT)(want)
login = lambda sv: sim.Player("Kaelith Emberfall", [(188, "Tiger Mastery")], [185], account=ACC, sv=sv, pre=FRIEND % "Brannoc Ashvale")
sim.reset()
O = login('SterlingQuestDB = { sync = false, opts = {}, partners = { { name = "Brannoc Ashvale", on = true } } }')
check("paused with /sterling sync: stays paused", O.ev('SterlingQuestDB.sync == false'))
O.L.eval('function(S) S.UI_Toggle(true); S.UI_Tab("sync"); S.UI_Update() end')(O.S)
check("the Sync tab says how to turn it on", seen(O, "Live sync is off. /sterling sync turns it on."))
O.L.eval('function(S) SlashCmdList.STERLINGQUEST("sync"); S.UI_Update() end')(O.S)
check("and that does it", O.ev('SterlingQuestDB.sync == true') and not seen(O, "Live sync is off"))
src = open(os.path.join(sim.SRC, "UI.lua"), encoding="utf-8").read()
check("no live sync row in Options", '"syncopt"' not in src)
print("ALL OK" if ok else "SOME FAILED")
