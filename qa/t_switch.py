# The one switch per partner, the tick on the Sync tab: on is synced and shown, off is neither, and on again catches up
import re
import sim
def clean(c): return re.sub(r"\|c\w{8}|\|r", "", str(c))
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
A, B = "Anna Oakes", "Bea Stone"
def friends(names): return 'C_FriendList = { GetNumFriends = function() return %d end, GetFriendInfoByIndex = function(i) return { name = ({ %s })[i], connected = true } end }' % (len(names), ", ".join('"%s"' % n for n in names))
def world(names, done=(185,), log=((188, "a"), (200, "b")), **more):
    # the first one has all the others as partners; each of them has only the first
    sim.reset(); out = []
    for me in names:
        others = names[1:] if me == names[0] else names[:1]
        out.append(sim.Player(me, list(log), list(done), account=ACC, pre=friends(others), sv='QuestiesBestiesDB = { opts = { chat_sync = 1 }, partners = { %s } }' % ", ".join('{ name = "%s", on = true }' % o for o in others), **more))
    sim.pump(400); [p.chat() for p in out]
    return out
def turnin(p, q): p.lua("QDONE[%d] = true" % q); p.fire("QUEST_TURNED_IN", q)
knows = lambda p, who, q: p.L.eval("function(S, w, q) return S.snaps[w] ~= nil and S.snaps[w].completed[q] == true end")(p.S, who, q)
menu = lambda p, name: [str(t) for t in p.L.eval('function(S, n) S.UI_PartnerMenu(n); local out = {}; for _, r in ipairs(QuestiesBestiesMenu1.rows) do if r:IsShown() then out[#out + 1] = r.text:GetText() end end return out end')(p.S, name).values()]


def tick(p, name): return p.L.eval('function(S, n) S.UI_Toggle(true); S.UI_Tab("sync"); S.UI_Update(); for _, r in ipairs(S.UI_Page("sync").rows) do if r:IsShown() and r.p and r.p.name == n then r.on:SetChecked(not r.on:GetChecked()); r.on:Click(); return r.on:GetChecked() end end end')(p.S, name)
shown = lambda p: [str(x["name"]) for x in p.L.eval("function(S) return S.ShownPartners() end")(p.S).values()]
state = lambda p, n: str(p.L.eval("function(S, n) local _, t = S.PartnerSyncState(n); return t end")(p.S, n))

a, b = world([A, B])
check("setup: they sync, and she's shown", knows(a, B, 185) and shown(a) == [B], shown(a))
check("one line about it in the menu", [t for t in menu(a, B) if "Sync with" in t or "Show in" in t] == ["Sync with Bea"], menu(a, B))

# --- off
check("the tick goes off", tick(a, B) is False); sim.pump(5)
check("not shown any more", shown(a) == [] and state(a, B) == "Switched off", (shown(a), state(a, B)))
turnin(a, 188); sim.pump(60); check("and she's sent nothing", not knows(b, A, 188))
turnin(b, 200); sim.pump(60)
check("her quests are kept", knows(a, B, 185))

# --- and on again
check("the tick goes on", tick(a, B) is True); sim.pump(60)
check("shown again", shown(a) == [B] and "Up to date" in state(a, B), (shown(a), state(a, B)))
check("both have what they missed", knows(b, A, 188) and knows(a, B, 200))
a.L.eval('function(S, n) S.UI_PartnerMenu(n); for _, r in ipairs(QuestiesBestiesMenu1.rows) do if r:IsShown() and r.text:GetText():find("Sync with", 1, true) then r:GetScript("OnClick")(r, "LeftButton") return end end end')(a.S, B)
check("the menu's line does the same", shown(a) == [])
a.lua('SlashCmdList.QUESTIESBESTIES("partner on %s")' % B); check("so does the command", shown(a) == [B], a.chat())

# --- saved by 1.1.0: being shown was a switch of its own there
sim.reset(); c = sim.Player(A, [], [], account=ACC, sv='QuestiesBestiesDB = { partners = { { name = "%s", on = true, show = false }, { name = "Cara Finch", on = false, show = true } } }' % B)
check("an old save: the sync switch decides", c.L.eval('function(S) local p, q = S.FindPartner("Bea Stone"), S.FindPartner("Cara Finch"); return p.on == true and p.show == nil and q.on == false and q.show == nil end')(c.S))

# --- a quest log pasted in shows too
text = str(b.L.eval("function(S) return S.MakeSnapshot() end")(b.S)); c.S.ImportString(text); check("a pasted quest log: switched on, so it shows", shown(c) == [B], (shown(c), c.chat()))
check("no errors", a.errors() + b.errors() + c.errors() == 0 and not any("snag" in clean(x) for p in (a, b, c) for x in p.chat()))
print("ALL OK" if ok else "SOME FAILED")
