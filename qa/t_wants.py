# Open invites on the Sync tab, both ways: who wants to sync with you, and who hasn't answered yours. Run: py -3.12 qa/t_wants.py
import sim, re
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
ME, HIM = "Kaelith Emberfall", "Tovak Stoneroot"
clean = lambda c: re.sub(r"\|c\w{8}|\|r|\|T.-\|t ?", "", str(c))
def call(P, code, *a):
    if "return" not in code: code = "return (function() %s end)()" % code
    return P.L.eval("function(S, a, b) %s end" % code)(P.S, *a)
listed = lambda P, who: bool(call(P, "return S.FindPartner(a) ~= nil", who))
live = lambda P, who: bool(call(P, 'local s = S.snaps[a]; return s ~= nil and s.source == "live"', who))
prompt = lambda P: bool(P.ev('QuestiesBestiesInvite ~= nil and QuestiesBestiesInvite:IsShown() == true'))
said = lambda P: [clean(c) for c in P.chat()]
def sync(P): call(P, 'S.UI_Toggle(true); S.UI_Tab("sync"); S.UI_Update()')
def wants(P):
    sync(P); t = call(P, 'local out = {} for _, r in ipairs(S.UI_Page("sync").wants) do if r:IsShown() then out[#out + 1] = r.name:GetText() end end return table.concat(out, ",")')
    return [n for n in str(t).split(",") if n]
def press(P, who, button): call(P, 'for _, r in ipairs(S.UI_Page("sync").wants) do if r:IsShown() and r.who == a then r[b]:Click() return end end error("no row for " .. a)', who, button)
def state(P, who): sync(P); return clean(call(P, 'for _, r in ipairs(S.UI_Page("sync").rows) do if r:IsShown() and r.p.name == a then return r.last:GetText() end end return ""', who))
def pair(mine=""):
    sim.reset(); a = sim.Player(ME, [(200, "Raptor")], [185, 186], account=ACC, sv="QuestiesBestiesDB = { %s }" % mine); b = sim.Player(HIM, [(200, "Raptor")], [185], account=ACC); sim.pump(40); return a, b
REMOVED = 'removed = { ["%s"] = true }' % HIM

# An ordinary invite: the prompt, and a row that stays when the prompt is closed
a, b = pair(); check("nobody waiting: no rows", wants(a) == [])
call(b, "S.AddAndInvite(a)", ME); sim.pump(3)
check("the prompt, and a row on the Sync tab", prompt(a) and wants(a) == [HIM], wants(a))
check("on their side: invited, no answer yet", state(b, ME) == "Invited, no answer yet", state(b, ME))
a.lua("QuestiesBestiesInvite:Hide()"); check("prompt closed: the row stays", wants(a) == [HIM])
press(a, HIM, "yes"); sim.pump(60)
check("Accept in the row links them", live(a, HIM) and live(b, ME) and wants(a) == [], said(a))
check("...and the state goes on", state(b, ME).endswith("Up to date"), state(b, ME))

# The prompt goes when the row is used, and the other way round
a, b = pair(); call(b, "S.AddAndInvite(a)", ME); sim.pump(3); sync(a); press(a, HIM, "yes")
check("accepted in the row: the prompt goes", not prompt(a) and listed(a, HIM))
a, b = pair(); call(b, "S.AddAndInvite(a)", ME); sim.pump(3); a.lua("QuestiesBestiesInvite.yes:Click()"); check("accepted in the prompt: the row goes", wants(a) == [] and listed(a, HIM))

# Not now
a, b = pair(); call(b, "S.AddAndInvite(a)", ME); sim.pump(3); sync(a); press(a, HIM, "no"); sim.pump(5)
check("Not now in the row: row and prompt go", wants(a) == [] and not prompt(a) and not listed(a, HIM))
check("they're told, and their row says so", state(b, ME) == "Said not now", state(b, ME)); sim.pump(700)
check("their add-on trying by itself brings no row back", wants(a) == [], wants(a))
call(b, "S.Invite(a)", ME); sim.pump(3); check("a new invite by hand does, without a prompt", wants(a) == [HIM] and not prompt(a), wants(a))

# Somebody you once took off your list: no prompt, but you can see it and accept (what went wrong in the game)
a, b = pair(REMOVED); call(b, "S.AddAndInvite(a)", ME); sim.pump(3)
check("removed once: a row and one chat line, no prompt", wants(a) == [HIM] and not prompt(a) and sum("You can accept on the Sync tab" in c for c in said(a)) == 1, said(a))
call(b, "S.Invite(a)", ME); sim.pump(3); check("Resend: still one row", wants(a) == [HIM])
press(a, HIM, "yes"); sim.pump(60); check("Accept links them", live(a, HIM) and live(b, ME) and call(a, "return #S.KeptOut()") == 0, said(a))
a, b = pair(REMOVED); call(b, "S.AddAndInvite(a)", ME); sim.pump(3); call(a, "S.AddAndInvite(a)", HIM); sim.pump(60)
check("Invite in the Add window is a yes to theirs", live(a, HIM) and live(b, ME), said(a))
a, b = pair('blocked = { ["%s"] = true }' % HIM); call(b, "S.AddAndInvite(a)", ME); sim.pump(3)
check("hidden with x: nothing at all", wants(a) == [] and not prompt(a) and not any(HIM in c for c in said(a)), said(a))

# Inviting shows on your own side
a, b = pair(); b.alive = False; call(a, "S.AddAndInvite(a)", HIM); sim.pump(2)
check("invited: they're in your list, waiting", listed(a, HIM) and state(a, HIM) == "Invited, no answer yet", state(a, HIM))
def menu(P): call(P, "S.UI_PartnerMenu(a)", HIM); return str(call(P, 'local out = {} for _, m in ipairs({ QuestiesBestiesMenu1 }) do for _, r in ipairs(m.rows) do if r:IsShown() then out[#out + 1] = r.text:GetText() end end end return table.concat(out, ",")'))
check("Invite again is in their menu", "Invite again" in menu(a), menu(a))

# It's kept for a day, at most three rows, and your partners keep their place
a, b = pair(); call(a, 'for i = 1, 5 do S.Wants()["Person " .. i] = { at = time() - i } end S.Wants()["Old One"] = { at = time() - 90000 }')
check("three rows, the newest first; a day old is gone", wants(a) == ["Person 1", "Person 2", "Person 3"] and not call(a, 'return S.Wants()["Old One"] ~= nil'), wants(a))
call(a, 'for i = 1, 8 do S.AddPartner("Friend " .. i, true) end'); sync(a)
rows = call(a, 'local n = 0 for _, r in ipairs(S.UI_Page("sync").rows) do if r:IsShown() then n = n + 1 end end return n')
check("your partners fill what's left of the list", rows == call(a, 'return S.UI_Page("sync").VISIBLE') - 3, rows)
check("...and the rest is a scroll away", "more v" in str(call(a, 'return S.UI_Page("sync").more:GetText()')))
check("no Lua errors", a.errors() == 0 and b.errors() == 0)
print("ALL OK" if ok else "FAILED")
