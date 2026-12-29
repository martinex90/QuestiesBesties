# Sterling Quest Sync, which this add-on grew out of, has a sync of its own and so have we: the two don't hear each other, on two computers
# or on one with both add-ons on. By default with the old copy in fixtures; with a real one: python3 qa/t_apart.py <folder with Sterling.toc>
import os, re, sys
import sim
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
def clean(t): return re.sub(r"\|c\w{8}|\|r|\|T.-\|t ?", "", str(t))
QA = os.path.dirname(os.path.abspath(__file__))
OLD = (sys.argv[1] if len(sys.argv) > 1 else os.path.join(QA, "fixtures", "sterling-6.29")).replace("\\", "/")
SEEN = "{ welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }"
ACC = "QuestiesBestiesAccountDB = " + SEEN + "; SterlingQuestAccountDB = " + SEEN
ME, HIM, STER = "Kaelith Emberfall", "Brannoc Ashvale", "Tovak"
FRIENDS = 'C_FriendList = { GetNumFriends = function() return %d end, GetFriendInfoByIndex = function(i) return { name = ({ %s })[i], connected = true } end }'
def friends(*names): return FRIENDS % (len(names), ", ".join('"%s"' % n for n in names))
def known(player, S, other): return player.L.eval("function(S, w) local s, n = S.snaps[w], 0; for _ in pairs(s and s.completed or {}) do n = n + 1 end return n end")(S, other)
# Puts Sterling Quest Sync into the same game as ours; returns its own table
def also(player):
    S = player.L.eval("{}"); load = player.L.eval("function(src, name) local f, e = loadstring(src, name); if not f then error(e) end return f end")
    for f in sim.toc(OLD)[1]:
        if not f.lower().endswith(".xml"): load(open(OLD + "/" + f, encoding="utf-8").read(), "@Sterling/" + f)("Sterling", S)
    player.fire("ADDON_LOADED", "Sterling"); player.fire("PLAYER_LOGIN"); player.fire("PLAYER_ENTERING_WORLD", True, False)
    return S
heard = []   # every message that went out: (who sent it, prefix)
class Wire(list):
    def append(self, one): heard.append((one[4], one[1])); super().append(one)
sim.wire = Wire()

# --- two computers, one add-on each
me = sim.Player(ME, [(188, "Tiger Mastery")], [185, 186], account=ACC, pre=friends(STER))
old = sim.Player(STER, [(200, "Raptor")], list(range(1000, 1200)), src=OLD, account=ACC, pre=friends(ME))
me.S.AddPartner(STER, True); old.S.AddPartner(ME, True)
sim.pump(15); me.S.SyncWith(STER, "full"); old.S.SyncWith(ME, "full"); sim.pump(90)
sent = lambda who: {p for w, p in heard if w == who}
check("each has its own name on its messages, short enough for the game", sent(ME) == {"QuestiesBesties"} and "QuestiesBesties" not in sent(STER) and sent(STER) and len(me.S.PREFIX) <= 16, (sent(ME), sent(STER)))
check("neither gets the other's quests", known(me, me.S, STER) == 0 and known(old, old.S, ME) == 0, (known(me, me.S, STER), known(old, old.S, ME)))
me.chat(); me.S.Invite(STER); sim.pump(5)
check("an invite doesn't reach them", not old.ev("rawget(_G, 'SterlingQuestInvite') ~= nil and SterlingQuestInvite:IsShown()"))
text = old.L.eval('function(S, w) if not S.OfflineExport then return nil end local p = S.OfflineExport(w, true); return p and table.concat(p, "\\n") end')(old.S, ME)
check("text they made to paste isn't ours", text is None or me.L.eval("function(S, t) return S.OfflineCollect(t) == nil end")(me.S, text), text and text[:60])
errors = me.errors() + old.errors()

# --- one computer with both on, and a friend with ours
sim.reset(); heard.clear()
me = sim.Player(ME, [(188, "Tiger Mastery")], [185, 186], account=ACC, pre=friends(HIM))
theirs = also(me)
him = sim.Player(HIM, [(200, "Raptor")], [185] + list(range(1000, 1100)), account=ACC, pre=friends(ME))
me.S.AddPartner(HIM, True); him.S.AddPartner(ME, True)
sim.pump(15); me.S.SyncWith(HIM, "full"); sim.pump(60)
said = [clean(c) for c in me.chat()]
check("both on: ours syncs as always", known(me, me.S, HIM) == 101 and known(him, him.S, ME) == 2, (known(me, me.S, HIM), known(him, him.S, ME)))
check("both on: Sterling's gets nothing of it", known(me, theirs, HIM) == 0)
check("both on: nobody is asked to turn one off", not me.ev("rawget(_G, 'QuestiesBestiesSaveFrame') ~= nil and QuestiesBestiesSaveFrame:IsShown()") and not [c for c in said if "Sterling Quest Sync" in c], said)
me.lua('QDONE[188] = true; QLOG = {}'); me.fire("QUEST_TURNED_IN", 188); sim.pump(12)
check("both on: a change arrives", him.L.eval("function(S, w) return S.snaps[w].completed[188] == true end")(him.S, ME))
me.L.eval('function(a, b) a.UI_Toggle(true); b.UI_Toggle(true); a.UI_Update(); b.UI_Update() end')(me.S, theirs); sim.pump(1)
check("both on: each opens its own window", me.ev("QuestiesBestiesFrame:IsShown() and SterlingQuestFrame:IsShown() and QuestiesBestiesFrame ~= SterlingQuestFrame"))
both = me.L.eval('''function() local mine, clash = {}, {}
for name, command in pairs(_G) do if type(name) == "string" and name:find("^SLASH_") and type(command) == "string" then if mine[command] then clash[#clash + 1] = command end; mine[command] = name end end
return table.concat(clash, " ") end''')()
check("both on: no command belongs to both", both == "", both)
errors += me.errors() + him.errors()

# --- what 1.0.0 saved, from when the two still synced
sim.reset()
me = sim.Player(ME, [], [], account=ACC, sv='QuestiesBestiesDB = { partners = { { name = "%s", on = true, k1 = "aa", k2 = "bb", ver = "1.0.0" }, { name = "%s", on = true, ver = "0.3.22" } }, snaps = { ["%s"] = "STR3^%s^R^40^200.a.Raptor.Raptors slain: 1/8^185,186,187^1794600000^=^7^^o" } }' % (HIM, STER, HIM, HIM))
sim.pump(2)
check("their quests are still there, in the order they did them", known(me, me.S, HIM) == 3 and me.L.eval("function(S, w) local s = S.snaps[w]; return s.ordered and s.rank[187] == 3 and s.log[200].objs[1] end")(me.S, HIM) == "Raptors slain: 1/8")
state = lambda who: me.L.eval('function(S, w) local a, b, c = S.VersionState(w); return tostring(a) .. "," .. tostring(b) .. "," .. tostring(c) end')(me.S, who)
check("whoever was last on 1.0.0 or on Sterling needs the newest one", (state(HIM), state(STER)) == ("nosync,they,1.0.0", "nosync,they,0.3.22"), (state(HIM), state(STER)))
me.L.eval('function(S) S.UI_Toggle(true); S.UI_Tab("sync"); S.UI_Update() end')(me.S)
row = clean(me.L.eval('function(S) return S.UI_Page("sync").rows[1].ver:GetText() end')(me.S)); check("and their row says so", "Update needed" in row, row)
errors += me.errors()
check("no Lua errors", errors == 0, errors)
print("ALL OK" if ok else "SOME FAILED")
