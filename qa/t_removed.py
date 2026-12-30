# Somebody you took off your list yourself doesn't get a pop-up on your screen any more, until you allow them again
import re
import sim
ok = True
def clean(c): return re.sub(r"\|c\w{8}|\|r", "", str(c))
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
FRIEND = 'C_FriendList = { GetNumFriends = function() return 1 end, GetFriendInfoByIndex = function() return { name = "%s", connected = true } end }'
ME, HIM = "Kaelith Emberfall", "Tovak Stoneroot"
def call(P, code, *a): return P.L.eval("function(S, a, b) %s end" % code)(P.S, *a)
def prompt(P): return P.ev('QuestiesBestiesInvite ~= nil and QuestiesBestiesInvite:IsShown() == true')
def listed(P, who): return call(P, "return S.FindPartner(a) ~= nil", who)
def live(P, who): return call(P, "return S.snaps[a] ~= nil and S.snaps[a].source == 'live'", who)
def said(P): P.lines = getattr(P, "lines", []) + [clean(c) for c in P.chat()]; return P.lines
def count(P, text): return sum(text in c for c in said(P))
def menu(P, row):   # clicks a row of the open menu, and says whether it was there
    return P.L.eval('function(t) for _, r in ipairs(QuestiesBestiesMenu1.rows) do if r:IsShown() and r.text:GetText():find(t, 1, true) then r:GetScript("OnClick")(r) return true end end return false end')(row)
def rows(P): return [clean(t) for t in P.L.eval('function() local out = {} for _, r in ipairs(QuestiesBestiesMenu1.rows) do if r:IsShown() then out[#out + 1] = r.text:GetText() end end return out end')().values()]
def linked(sv=None):
    sim.reset()
    a = sim.Player(ME, [(200, "Raptor")], [185], account=ACC, pre=FRIEND % HIM); b = sim.Player(HIM, [(200, "Raptor")], [185, 186], account=ACC, pre=FRIEND % ME)
    sim.pump(40); call(a, "S.Invite(a)", HIM); sim.pump(3); b.lua('QuestiesBestiesInvite.yes:Click()'); sim.pump(90)
    return a, b
def remove(a): call(a, "S.UI_PartnerMenu(a)", HIM); return menu(a, "Remove partner")
def turnin(p, q): p.lua("QDONE[%d] = true" % q); p.fire("QUEST_TURNED_IN", q)
def options(a): call(a, 'S.UI_Options(); S.UI_Page("options").ShowTab("sync")')
def label(a): return str(call(a, 'return S.UI_Page("options").kept.label:GetText()'))
def allow(a): call(a, 'S.UI_Page("options").kept:Click()')

# Removed from the menu: their add-on asks to be added back, and nothing pops up
a, b = linked()
check("linked first", live(a, HIM) and live(b, ME))
check("removed from the menu", remove(a) and not listed(a, HIM))
turnin(b, 200); sim.pump(60)
check("their add-on sent an invite by itself", count(b, "it's been sent an invite") == 1, said(b))
check("no pop-up", not prompt(a))
call(b, "S.Invite(a)", ME); sim.pump(300)
check("invited by hand and sent again: no pop-up either", not prompt(a) and not listed(a, HIM))
check("one chat line says they want to, and where to accept", count(a, "wants to sync with you. You can accept on the Sync tab.") == 1, said(a))

# It's remembered: after a reload it's still so
sv = a.L.eval("function() local out = {} for n in pairs(QuestiesBestiesDB.removed or {}) do out[#out + 1] = n end return table.concat(out, ',') end")()
check("kept with the saved settings", sv == HIM, sv)

# Options: allow them again, by name
options(a)
check("Options counts them", label(a).endswith(": 1"), label(a))
allow(a); check("...and names them", any(HIM in r and "removed" in r for r in rows(a)), rows(a))
check("a click allows them", menu(a, HIM) and label(a).endswith(": 0") and count(a, HIM + " can invite you again") == 1, (label(a), said(a)))
check("not added by that", not listed(a, HIM))
check("their invite was still open: the prompt comes right away", prompt(a)); a.lua('QuestiesBestiesInvite:Hide()'); sim.pump(400)
check("nobody left: the button is off", not call(a, 'return S.UI_Page("options").kept:IsEnabled()'))
call(b, "S.Invite(a)", ME); sim.pump(3)
check("their next invite pops up", prompt(a))
a.lua('QuestiesBestiesInvite.yes:Click()'); sim.pump(60)
check("accepted: linked again", live(a, HIM) and live(b, ME))

# Adding or inviting them yourself allows them too
a, b = linked(); remove(a); sim.pump(5); call(a, 'S.UI_AddPartner(); QuestiesBestiesAddPartner.eb:SetText(a); QuestiesBestiesAddPartner.go:Click()', HIM); sim.pump(60)
check("typed in + Add: linked again", live(a, HIM) and call(a, "return #S.KeptOut()") == 0, said(a))
a, b = linked(); remove(a); call(a, "S.AllowAgain(a)", HIM.lower()); check("whatever the case", call(a, "return #S.KeptOut()") == 0)
a, b = linked(); remove(a); sim.pump(5); call(a, "S.Invite(a)", HIM); sim.pump(60)
check("Invite in the list: linked again", live(a, HIM) and call(a, "return #S.KeptOut()") == 0, said(a))

# Hidden people are in the same list, and it keeps up while Options is open
a, b = linked(); options(a); check("nobody yet", label(a).endswith(": 0"), label(a)); remove(a); call(a, "S.Block('Mira Vale')")
check("hidden and removed together", label(a).endswith(": 2"), label(a))
allow(a); check("...each with what you did", any("Mira Vale" in r and "hidden" in r for r in rows(a)) and any(HIM in r and "removed" in r for r in rows(a)), rows(a))
menu(a, "Mira Vale"); check("one allowed, the other not", not call(a, "return S.IsBlocked('Mira Vale')") and label(a).endswith(": 1"))

# The commands
a, b = linked(); a.lua('SlashCmdList.QUESTIESBESTIES("partner remove %s")' % HIM); turnin(b, 200); sim.pump(60)
check("/qb partner remove: no pop-up", not listed(a, HIM) and not prompt(a))
a, b = linked(); a.lua('SlashCmdList.QUESTIESBESTIES("partner clear")'); turnin(b, 200); sim.pump(60)
check("/qb partner clear: no pop-up", not listed(a, HIM) and not prompt(a))

# Nobody else is affected: a friend on a new PC, and somebody you never had
sim.reset(); a = sim.Player(ME, [(200, "Raptor")], [185], account=ACC, pre=FRIEND % HIM); b = sim.Player(HIM, [(200, "Raptor")], [185], account=ACC, pre=FRIEND % ME); sim.pump(40)
call(b, "S.Invite(a)", ME); sim.pump(3); check("a first invite pops up as always", prompt(a))
check("no Lua errors", a.errors() == 0 and b.errors() == 0)
print("ALL OK" if ok else "FAILED")
