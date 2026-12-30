# Sync by mail: the buttons at the mailbox. A post office in Python carries letters between the players; nothing goes over the wire.
import re, sim
def clean(c): return re.sub(r"\|c\w{8}|\|r|\|T.-\|t ?", "", str(c))
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
A, B, C = "Anna Oakes", "Bea Stone", "Cara Finch"
post, sent, refused = {}, [], set()     # who -> letters, the newest first; every letter that went; names the game won't take
def deliver(sender, to, subject, body):
    if to in refused or to not in post: return False
    sent.append((sender, to, subject, body)); post[to].insert(0, dict(sender=sender, subject=subject, body=body, asked=False)); return True
BOX = '''
MailFrame = CreateFrame("Frame", "MailFrame", UIParent); MailFrame:SetSize(338, 424); MailFrame:SetPoint("LEFT", 20, 0); MailFrame:Hide()
PENDING, DROPPED, MONEY, ATTACHED, DEAF, ONEPERCLICK = false, 0, 100000, false, false, false
ATTACHMENTS_MAX_SEND, SendMailBodyEditBox, MailEditBox = 12, false, false
GetMoney = function() return MONEY end
GetSendMailMoney = function() return 0 end
GetSendMailCOD = function() return 0 end
GetSendMailPrice = function() return 30 end
HasSendMailItem = function(i) return ATTACHED and i == 3 end
SendMail = function(to, subject, body)
    if PENDING then DROPPED = DROPPED + 1 return end
    if DEAF then return end
    if ONEPERCLICK then DEAF = true end
    PENDING = true
    C_Timer.After(.4, function() PENDING = false; FIRE(PY_POST(ME, to, subject, body) and "MAIL_SEND_SUCCESS" or "MAIL_FAILED") end)
end
GetInboxNumItems = function() return PY_COUNT(ME), PY_COUNT(ME) end
GetInboxHeaderInfo = function(i) local from, subject, items = PY_HEAD(ME, i); return nil, nil, from, subject, 0, 0, 30, items, false, false end
GetInboxText = function(i) local text = PY_TEXT(ME, i); if text == false then C_Timer.After(.5, function() FIRE("MAIL_INBOX_UPDATE") end) return nil end return text end
DeleteInboxItem = function(i) C_Timer.After(.3, function() PY_DROP(ME, i); FIRE("MAIL_INBOX_UPDATE") end) end
SEND = function() return 0 end
'''
def text(me, i):
    one = post[me][int(i) - 1]
    if not one["asked"]: one["asked"] = True; return False      # the first time the game still has to get it
    return one["body"]
def player(name, log, done, **more):
    p = sim.Player(name, log, done, account=ACC, **more); post[name] = []; g = p.L.globals()
    g.PY_POST, g.PY_TEXT = deliver, text
    g.PY_COUNT = lambda me: len(post[me]); g.PY_DROP = lambda me, i: post[me].pop(int(i) - 1)
    g.PY_HEAD = lambda me, i: (post[me][int(i) - 1]["sender"], post[me][int(i) - 1]["subject"], post[me][int(i) - 1].get("items"))
    p.lua(BOX); return p
a = player(A, [(188, "Tiger Mastery")], list(range(1000, 1300)))
b = player(B, [(200, "Raptor Mastery")], [185]); c = player(C, [], [185])
def visit(p): p.lua('MailFrame:Show()'); p.fire("MAIL_SHOW"); sim.pump(1)
def leave(p): p.fire("MAIL_CLOSED"); p.lua('MailFrame:Hide()'); sim.pump(1)
def buttons(p): return { str(r["t"]): bool(r["on"]) for r in p.L.eval('function() local out = {}; for _, f in ipairs({ MailFrame:GetChildren() }) do if f:IsShown() and f.GetText and f:GetText() then out[#out + 1] = { t = f:GetText(), on = f:IsEnabled() } end end return out end')().values() }
def click(p, what, wait=20): r = p.L.eval('function(w) for _, f in ipairs({ MailFrame:GetChildren() }) do if f:IsShown() and (f:GetText() or ""):find(w, 1, true) then f:Click(); return true end end end')(what); sim.pump(wait); return r
def hover(p, what): return [clean(t) for t in p.L.eval('function(w) for _, f in ipairs({ MailFrame:GetChildren() }) do if f:IsShown() and (f:GetText() or ""):find(w, 1, true) then GameTooltip._lines = {}; f:GetScript("OnEnter")(f); return GameTooltip._lines end end end')(what).values()]
def said(p): return " / ".join(clean(x) for x in p.chat())
def finish(p, *quests):
    for q in quests: p.lua("QDONE[%d] = true" % q); p.fire("QUEST_TURNED_IN", q)
    p.S.Refresh()
knows = lambda p, who, q: p.L.eval("function(S, w, q) return S.snaps[w] ~= nil and S.snaps[w].completed[q] == true end")(p.S, who, q)

# --- the button
visit(a); check("no friends on the list: no buttons", buttons(a) == {}, buttons(a)); leave(a)
a.S.AddPartner(B, True); a.S.AddPartner(C, True); b.S.AddPartner(A, True)
visit(a); check("two friends who lack something", buttons(a) == { "Send sync (2)": True }, buttons(a))
tip = hover(a, "Send sync"); n = len(tip)
check("hovering says who, how much and the postage", any("Bea" in t and "everything, " in t for t in tip) and any("Cara" in t for t in tip) and any("Postage" in t for t in tip), tip)

# --- what mustn't go along
a.chat(); a.lua("ATTACHED = true"); click(a, "Send sync"); check("an item on the Send Mail tab: nothing goes", sent == [] and "Send Mail tab" in said(a)); a.lua("ATTACHED = false")
a.lua('SendMailBodyEditBox = CreateFrame("EditBox"); SendMailBodyEditBox:SetText("Dear Bea")'); click(a, "Send sync"); check("nor while you're writing one yourself", sent == [] and "Send Mail tab" in said(a)); a.lua('SendMailBodyEditBox:SetText("")')
a.lua("MONEY = 10"); click(a, "Send sync"); check("nor when you can't pay the postage", sent == [] and "postage" in said(a)); a.lua("MONEY = 100000")

# --- one click, all letters
click(a, "Send sync"); toB, toC = [s for s in sent if s[1] == B], [s for s in sent if s[1] == C]
check("one click sends everything to both, more than one letter each", len(toB) > 1 and len(toC) == len(toB), [(s[1], s[2]) for s in sent])
check("never two at a time: the game would drop the second", a.ev("DROPPED") == 0)
check("each letter fits", max(len(s[3]) for s in sent) <= 500 and max(len(s[2]) for s in sent) <= 64, [(len(s[2]), len(s[3])) for s in sent])
check("the tooltip had the number right", any("Bea" in t and "%d letters" % len(toB) in t for t in tip), (tip, len(toB)))
check("it says so, and there's nothing left to send", "Mailed your quests to" in said(a) and buttons(a) == { "Send sync": False }, buttons(a))
check("hovering then: nobody", any("Nobody's missing" in t for t in hover(a, "Send sync"))); leave(a)
visit(a); check("nor the next time at the mailbox", buttons(a) == { "Send sync": False }, buttons(a)); leave(a)

# --- taking it in
post[B].insert(1, dict(sender="Somebody Else", subject="Hello", body="How are you?", asked=False, items=0))
visit(b); check("a button for what came, from one friend", buttons(b).get("Read sync (1)") is True, buttons(b)); check("hovering says from who", "Anna" in hover(b, "Read sync"), hover(b, "Read sync"))
click(b, "Read sync"); check("one click takes it in, without a question: the game says who it's from", knows(b, A, 1100) and "300 done" in said(b))
check("the letters are gone, and only those", [x["subject"] for x in post[B]] == ["Hello"], [x["subject"] for x in post[B]])
check("and so is the button", not any("Read" in t for t in buttons(b)), buttons(b))
visit(c); click(c, "Read sync"); check("from somebody who isn't on your list: it asks", not knows(c, A, 1100) and c.ev('QuestiesBestiesSaveFrame:IsShown()') and len(post[C]) == len(toC))
c.lua('for _, f in ipairs({ QuestiesBestiesSaveFrame:GetChildren() }) do if f.GetText and f:GetText() == "Add" then f:Click() end end'); sim.pump(20)
check("yes: they're added, and it's taken in", knows(c, A, 1100) and post[C] == [] and c.S.FindPartner(A) is not None, said(c)); leave(c)

# --- back again, and then only what changed
check("she can answer", buttons(b) == { "Send sync (1)": True }, buttons(b)); click(b, "Send sync"); leave(b)
visit(a); click(a, "Read sync"); check("her quests are in", knows(a, B, 185) and post[A] == [], said(a)); leave(a)
finish(a, 188, 501); before = len(sent); visit(a); tip = hover(a, "Send sync"); click(a, "Send sync"); new = sent[before:]; leave(a)
check("from now on only the changes: one short letter", any("Bea  2 changes, 1 letter" in t or "Bea  3 changes, 1 letter" in t for t in tip) and len([s for s in new if s[1] == B]) == 1 and len(next(s for s in new if s[1] == B)[3]) < 260, (tip, [(s[1], len(s[3])) for s in new]))
finish(a, 502); visit(a); click(a, "Send sync"); leave(a)
check("two of them wait at her mailbox", len(post[B]) == 3)
visit(b); b.chat(); click(b, "Read sync"); s = said(b); check("the newest has it all, the older one goes with it", knows(b, A, 501) and knows(b, A, 502) and len(post[B]) == 1 and s.count("Imported") == 1 and "full copy" not in s, s); leave(b)

# --- a letter that's older than what you have by now
finish(a, 503); visit(a); click(a, "Send sync"); leave(a)
b.L.eval('function(S, w) local s = S.snaps[w]; s.seq = s.seq + 100000; s.completed[600] = true end')(b.S, A)
visit(b); click(b, "Read sync"); check("a letter overtaken by a live sync: thrown away, nothing lost", knows(b, A, 600) and not knows(b, A, 503) and len(post[B]) == 1, said(b)); leave(b)
b.L.eval('function(S, w) local s = S.snaps[w]; s.seq = s.seq - 100000 end')(b.S, A)

# --- the game doesn't take one
refused.add(C); finish(a, 504); a.chat(); before = len(sent); visit(a); click(a, "Send sync"); s = said(a)
check("one friend can't be mailed: the others still are, and it says who", { x[1] for x in sent[before:] } == { B } and "Mailed your quests to Bea" in s and "didn't take the letter to Cara" in s, s)
check("she's still waiting for hers", buttons(a) == { "Send sync (1)": True }, buttons(a)); refused.clear(); leave(a)

# --- one letter for each click, if the game wants that
a.S.RemovePartner(B, True); a.S.AddPartner(B, True); a.L.eval('function(S, w) S.FindPartner(w).on = false end')(a.S, C); post[B][:] = []
a.lua("ONEPERCLICK = true"); before = len(sent); visit(a); click(a, "Send sync", 5); check("the game took one and went quiet", len(sent) - before == 1 and "Sending 2/%d" % len(toB) in buttons(a), buttons(a))
sim.pump(12); check("then the button waits for a click", buttons(a) == { "Send letter 2/%d" % len(toB): True }, buttons(a))
for _ in range(9): a.lua("DEAF = false"); click(a, "Send letter", 14)
check("and goes on where it was", len(sent) - before == len(toB) and buttons(a) == { "Send sync": False }, (len(sent) - before, buttons(a))); a.lua("ONEPERCLICK = false; DEAF = false"); leave(a)

# --- you walk away halfway
finish(a, 505); a.L.eval('function(S, w) S.OfflineExport(w, true); QuestiesBestiesDB.offline[w] = nil; S.FindPartner(w).k2 = nil end')(a.S, B); post[B][:] = []
visit(a); click(a, "Send sync", .5); leave(a); half = len(post[B]); sim.pump(15)
check("setup: half of it is there", 0 < half < len(toB), half)
visit(b); b.chat(); click(b, "Read sync"); check("half a text: it says how much is here, and keeps it", "%d of the %d letters" % (half, len(toB)) in said(b) and len(post[B]) == half); leave(b)
visit(a); click(a, "Send sync"); leave(a); visit(b); click(b, "Read sync"); check("sent again: in, and the half one is gone too", knows(b, A, 505) and post[B] == [], (said(b), len(post[B]))); leave(b)

# --- letters that aren't right
post[B].insert(0, dict(sender=A, subject="QuestiesBesties sync", body="QBO1:1/1:abcd:x", asked=False, items=1)); visit(b); check("one with an item in it isn't touched", not any("Read" in t for t in buttons(b)), buttons(b)); post[B][:] = []; leave(b)
post[B].insert(0, dict(sender=A, subject="QuestiesBesties sync", body="QBO1:1/1:abcd:QUJDREVGrubbish", asked=False)); visit(b); b.chat(); click(b, "Read sync"); check("a damaged one: it says so and leaves it", "damaged" in said(b) and len(post[B]) == 1); post[B][:] = []
body = str(a.L.eval('function(S, w) return S.OfflineExport(w, true, 9999)[1] end')(a.S, B)); a.L.eval('function(S, w) S.FindPartner(w).k2 = "ffff" end')(a.S, B)
forged = str(a.L.eval('function(S, w) return S.OfflineExport(w, true, 9999)[1] end')(a.S, B)); post[B].insert(0, dict(sender="Mallory Vane", subject="QuestiesBesties sync", body=forged, asked=False)); click(b, "Read sync")
check("one from somebody else that says it's from Anna: left alone", "says it's from Anna" in said(b) and len(post[B]) == 1); post[B][:] = []; leave(b)

# --- who's online gets it by itself
finish(a, 506); a.lua('PARTNER_ON = true'); a.S.PartnerOnline = a.L.eval("function() return true end"); visit(a); check("a friend who's online isn't mailed", buttons(a) == { "Send sync": False }, buttons(a)); leave(a)
check("no errors", a.errors() + b.errors() + c.errors() == 0 and not any("snag" in clean(x) for p in (a, b, c) for x in p.chat()), [x for p in (a, b, c) for x in p.chat()])
print("ALL OK" if ok else "SOME FAILED")
