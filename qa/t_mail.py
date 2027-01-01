# Sync by mail: letters read when you open a mailbox, and the button that sends them, or the option that does. A post office in
# Python carries letters between the players; nothing goes over the wire, but for the live sync that has to come first.
import random, re, sim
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
PENDING, DROPPED, MONEY, ATTACHED, DEAF, ONEPERCLICK, NOTEXT, KEEPS, DELETED = false, 0, 100000, false, false, false, false, false, 0
ATTACHMENTS_MAX_SEND, SendMailBodyEditBox, MailEditBox, SendMailFrame, OpenMailFrame = 12, false, false, false, false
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
GetInboxText = function(i) if NOTEXT then return nil end local text = PY_TEXT(ME, i); if text == false then C_Timer.After(.5, function() FIRE("MAIL_INBOX_UPDATE") end) return nil end return text end
DeleteInboxItem = function(i) DELETED = DELETED + 1; if KEEPS then return end C_Timer.After(.3, function() PY_DROP(ME, i); FIRE("MAIL_INBOX_UPDATE") end) end
LIVE, ONLINE, WIRE = false, false, SEND
SEND = function(...) if LIVE then return WIRE(...) end return 0 end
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
    p.lua(BOX); p.S.PartnerOnline = p.L.eval("function() return LIVE or ONLINE end"); return p
a = player(A, [(188, "Tiger Mastery")], list(range(1000, 1300)))
b = player(B, [(200, "Raptor Mastery")], [185]); c = player(C, [], [185])
def live(p, q):
    for one in (p, q): one.lua("LIVE = true")
    p.S.SyncWith(q.name, "full"); sim.pump(25)
    for one in (p, q): one.lua("LIVE = false"); one.chat()
    sim.wire.clear()
def visit(p, wait=8): p.lua('MailFrame:Show()'); p.fire("MAIL_SHOW"); sim.pump(wait)
def leave(p): p.fire("MAIL_CLOSED"); p.lua('MailFrame:Hide()'); sim.pump(1)
def buttons(p): return { str(r["t"]): bool(r["on"]) for r in p.L.eval('function() local out = {}; for _, f in ipairs({ MailFrame:GetChildren() }) do if f:IsShown() and f.GetText and (f:GetText() or "") ~= "" then out[#out + 1] = { t = f:GetText(), on = f:IsEnabled() } end end return out end')().values() }
def click(p, what, wait=20): r = p.L.eval('function(w) for _, f in ipairs({ MailFrame:GetChildren() }) do if f:IsShown() and (f:GetText() or ""):find(w, 1, true) then f:Click(); return true end end end')(what); sim.pump(wait); return r
def hover(p, what): return [clean(t) for t in p.L.eval('function(w) for _, f in ipairs({ MailFrame:GetChildren() }) do if f:IsShown() and (f:GetText() or ""):find(w, 1, true) then GameTooltip._lines = {}; f:GetScript("OnEnter")(f); return GameTooltip._lines end end end')(what).values()]
def note(p): return clean(p.L.eval('function() for _, f in ipairs({ MailFrame:GetChildren() }) do if f.back and f:IsShown() then return f.text:GetText() end end return "" end')()).removeprefix("QuestiesBesties: ")
def said(p): return " / ".join(clean(x) for x in p.chat())
def finish(p, *quests):
    for q in quests: p.lua("QDONE[%d] = true" % q); p.fire("QUEST_TURNED_IN", q)
    p.S.Refresh()
def pickup(p, q): p.lua('QLOG[#QLOG + 1] = { id = %d, title = "Quest %d" }' % (q, q)); p.S.Refresh()
def auto(p, on): p.lua("QuestiesBestiesDB.opts.mailAuto = %s" % ("true" if on else "false"))
def mail(p): visit(p); r = click(p, "Send sync"); leave(p); return r
def answer(q): finish(b, q); mail(b); visit(a); leave(a)      # her letter says what she has by now, so the next one to her is short again
knows = lambda p, who, q: p.L.eval("function(S, w, q) return S.snaps[w] ~= nil and S.snaps[w].completed[q] == true end")(p.S, who, q)
inlog = lambda p, who, q: p.L.eval("function(S, w, q) return S.snaps[w] ~= nil and S.snaps[w].log[q] ~= nil end")(p.S, who, q)
random.seed(4); MANY = random.sample(range(2000, 9000), 420)

# --- not before a live sync
visit(a); check("no friends on the list: no buttons", buttons(a) == {} and note(a) == "", buttons(a)); leave(a)
a.S.AddPartner(B, True); a.S.AddPartner(C, True); b.S.AddPartner(A, True)
visit(a); check("friends you've never synced with: nothing to send", buttons(a) == { "Send sync": False }, buttons(a)); tip = hover(a, "Send sync")
check("hovering says what has to come first", any("Sync once while you're both online first: Bea and Cara." in t for t in tip), tip); leave(a)
auto(a, True); finish(a, 1500); visit(a); check("nor does it go by itself", sent == []); leave(a); auto(a, False)
r = [a.L.eval("function(S, w, full) local p, why = S.OfflineExport(w, full); return p == nil and why end")(a.S, B, f) for f in (False, True)]
check("no string to paste either, changes or a full copy", all("haven't synced yet" in str(x) for x in r), r)

# --- the button
c.S.AddPartner(A, True); live(a, b); live(a, c); check("setup: synced live, all three", all(p.S.HasSynced(x) for p, x in ((a, B), (a, C), (b, A), (c, A))) and knows(b, A, 1500))
visit(a); check("they have it all: nothing to send", buttons(a) == { "Send sync": False } and any("Nobody's missing" in t for t in hover(a, "Send sync")), buttons(a)); leave(a)
finish(a, *MANY); visit(a); check("two friends who lack something", buttons(a) == { "Send sync (2)": True } and sent == [], buttons(a))
tip = hover(a, "Send sync"); check("hovering says who, how much and the postage", any("Bea" in t and "420 changes, " in t for t in tip) and any("Cara" in t for t in tip) and any("Postage" in t for t in tip) and not any("first" in t for t in tip), tip)

# --- what mustn't go along
a.chat(); a.lua("ATTACHED = true"); click(a, "Send sync"); check("an item on the Send Mail tab: nothing goes", sent == [] and "Send Mail tab" in said(a) and "Send Mail tab" in note(a)); a.lua("ATTACHED = false")
a.lua('SendMailBodyEditBox = CreateFrame("EditBox"); SendMailBodyEditBox:SetText("Dear Bea")'); click(a, "Send sync"); check("nor while you're writing one yourself", sent == [] and "Send Mail tab" in said(a)); a.lua('SendMailBodyEditBox:SetText("")')
a.lua("MONEY = 10"); click(a, "Send sync"); check("nor when you can't pay the postage", sent == [] and "postage" in said(a) and "postage" in note(a) and "Send Mail tab" not in note(a), note(a)); a.lua("MONEY = 100000")

# --- one click, all letters
click(a, "Send sync"); toB, toC = [s for s in sent if s[1] == B], [s for s in sent if s[1] == C]
check("one click sends everything to both, more than one letter each", len(toB) > 1 and len(toC) == len(toB), [(s[1], s[2]) for s in sent])
check("never two at a time: the game would drop the second", a.ev("DROPPED") == 0)
check("each letter fits", max(len(s[3]) for s in sent) <= 500 and max(len(s[2]) for s in sent) <= 64, [(len(s[2]), len(s[3])) for s in sent])
check("and says what it is to whoever opens it", all(s[3].startswith("Quest sync from QuestiesBesties. Nothing to do: ") for s in sent), sent[0][3][:120])
check("the tooltip had the number right", any("Bea" in t and "%d letters" % len(toB) in t for t in tip), (tip, len(toB)))
check("it says so in chat and under the window, and there's nothing left to send", "Mailed your quests to Bea and Cara." in said(a) and note(a) == "Mailed your quests to Bea and Cara." and buttons(a) == { "Send sync": False }, (buttons(a), note(a)))
check("hovering then: nobody", any("Nobody's missing" in t for t in hover(a, "Send sync"))); leave(a)
visit(a); check("nor the next time at the mailbox, and the line is gone", buttons(a) == { "Send sync": False } and note(a) == "", (buttons(a), note(a))); leave(a)

# --- opening the mailbox takes it in
post[B].insert(1, dict(sender="Somebody Else", subject="Hello", body="How are you?", asked=False, items=0))
b.chat(); visit(b, 15); check("it's in without a click", all(knows(b, A, q) for q in MANY) and "Imported 420 changes from Anna" in said(b))
check("the letters are gone, and only those", [x["subject"] for x in post[B]] == ["Hello"] and not post[B][0]["asked"], [x["subject"] for x in post[B]])
check("it says so under the window, and there's no button for it", note(b) == "The quests Anna mailed you are in." and not any("Read" in t for t in buttons(b)), (note(b), buttons(b))); leave(b)
visit(b); check("nothing came: not a word", note(b) == "" and "mailed" not in said(b), note(b)); leave(b)
visit(c, 15); c.S.RemovePartner(A); leave(c); post[C][:] = []

# --- letter after letter, with nothing back from her
answer(299); check("setup: she answered once", knows(a, B, 299) and post[A] == [], said(a))
pickup(a, 700); finish(a, 501); before = len(sent); visit(a); tip = hover(a, "Send sync"); click(a, "Send sync"); leave(a); new = [s for s in sent[before:] if s[1] == B]
check("only the changes: one short letter", any("Bea" in t and "changes, 1 letter" in t for t in tip) and len(new) == 1, (tip, [(s[1], len(s[3])) for s in new]))
b.chat(); visit(b); check("read", knows(b, A, 501) and inlog(b, A, 700) and len(post[B]) == 1, said(b)); leave(b)
a.lua("QLOG[#QLOG] = nil"); finish(a, 502); mail(a); b.chat(); visit(b); s = said(b)
check("the next one starts from the same copy, and is read too", knows(b, A, 501) and knows(b, A, 502) and len(post[B]) == 1, s)
check("what was in the one before and isn't so any more, is gone", not inlog(b, A, 700) and all(knows(b, A, q) for q in MANY)); leave(b)
b.L.eval('function(S) S.snaps = {}; for name, str in pairs(QuestiesBestiesDB.snaps) do local s = S.ParseSnapshot(str); s.source = "saved"; s.name = name; S.snaps[name] = s end end')(b.S)
finish(a, 507); mail(a); visit(b); check("and a third, after a /reload", knows(b, A, 507) and knows(b, A, 502) and len(post[B]) == 1, said(b)); leave(b)
finish(a, 508); mail(a); finish(a, 509); mail(a); check("two of them wait at her mailbox", len(post[B]) == 3)
b.chat(); visit(b); s = said(b); check("the newest has it all, the older one goes with it", knows(b, A, 508) and knows(b, A, 509) and len(post[B]) == 1 and s.count("Imported") == 1, s); leave(b)
finish(b, 300); visit(b); check("she can answer", buttons(b) == { "Send sync (1)": True }, buttons(b)); click(b, "Send sync"); leave(b); visit(a); check("her quests are in, and her letter says what she has", knows(a, B, 300) and post[A] == [], said(a)); leave(a)
finish(a, 510); visit(a); check("so the next one starts from there", any("Bea" in t and "1 change, 1 letter" in t for t in hover(a, "Send sync")), hover(a, "Send sync")); click(a, "Send sync"); leave(a); visit(b); check("and is read", knows(b, A, 510) and knows(b, A, 509)); leave(b)

# --- a letter that's older than what you have by now
finish(a, 503); mail(a); b.L.eval('function(S, w) local s = S.snaps[w]; s.seq = s.seq + 100000; s.completed[600] = true end')(b.S, A)
visit(b); check("a letter overtaken by a live sync: thrown away, nothing lost", knows(b, A, 600) and not knows(b, A, 503) and len(post[B]) == 1 and note(b) == "You already had what Anna mailed you.", (said(b), note(b))); leave(b)
b.L.eval('function(S, w) local s = S.snaps[w]; s.seq = s.seq - 100000 end')(b.S, A)

# --- the game doesn't take one
refused.add(C); finish(a, 504); a.chat(); before = len(sent); visit(a); click(a, "Send sync"); s = said(a)
check("one friend can't be mailed: the others still are, and it says who", { x[1] for x in sent[before:] } == { B } and "Mailed your quests to Bea" in s and "didn't take the letter to Cara" in s and "Cara" in note(a), s)
check("she's still waiting for hers", buttons(a) == { "Send sync (1)": True }, buttons(a)); refused.clear(); leave(a)
visit(b); leave(b); a.L.eval('function(S, w) S.FindPartner(w).on = false end')(a.S, C)

# --- one letter for each click, if the game wants that
MORE = random.sample(range(10000, 19000), 420); finish(a, *MORE); n = None
a.lua("ONEPERCLICK = true"); before = len(sent); visit(a); click(a, "Send sync", 5); n = max(int(m.group(1)) for m in (re.search(r"/(\d+)", t) for t in buttons(a)) if m)
check("the game took one and went quiet", n > 1 and len(sent) - before == 1 and "Sending 2/%d" % n in buttons(a), buttons(a))
sim.pump(12); check("then the button waits for a click", buttons(a) == { "Send letter 2/%d" % n: True }, buttons(a))
for _ in range(9): a.lua("DEAF = false"); click(a, "Send letter", 14)
check("and goes on where it was", len(sent) - before == n and buttons(a) == { "Send sync": False }, (len(sent) - before, buttons(a))); a.lua("ONEPERCLICK = false; DEAF = false"); leave(a)
post[B][:] = []

# --- you walk away halfway
a.lua('QuestiesBestiesDB.offline["%s"].mailed = nil' % B); visit(a); click(a, "Send sync", .5); leave(a); half = len(post[B]); sim.pump(15)
check("setup: half of it is there", 0 < half < n, half)
b.chat(); visit(b); check("half a text: it says how much is here, and keeps it, with a button to try again", "%d of the %d letters from Anna" % (half, n) in note(b) and len(post[B]) == half and buttons(b).get("Read sync (1)") is True, (note(b), buttons(b)))
check("hovering that says from who", "Anna" in hover(b, "Read sync"), hover(b, "Read sync"))
s = said(b); sim.pump(5); b.fire("MAIL_INBOX_UPDATE"); sim.pump(5); check("and it doesn't keep saying so", s.count("letters from Anna") == 1 and said(b) == ""); leave(b)
visit(a); click(a, "Send sync"); leave(a); visit(b, 20); check("sent again: in, and the half one is gone too", all(knows(b, A, q) for q in MORE) and post[B] == [], (said(b), len(post[B]))); leave(b)

# --- a game that wants a click for it
answer(298)
finish(a, 520); mail(a); b.lua("KEEPS = true"); visit(b, 30); check("it won't throw letters away by itself: they're in, and a button is there", knows(b, A, 520) and len(post[B]) == 1 and buttons(b).get("Read sync (1)") is True and "are in" in note(b), (note(b), buttons(b)))
b.lua("KEEPS = false"); click(b, "Read sync"); check("a click on that does it", post[B] == [] and not any("Read" in t for t in buttons(b)), buttons(b)); leave(b)
finish(a, 521); mail(a); b.lua("NOTEXT = true"); visit(b, 30); check("nor give their text: the button", not knows(b, A, 521) and buttons(b).get("Read sync (1)") is True, buttons(b))
b.lua("NOTEXT = false"); click(b, "Read sync"); check("and with a click it's in", knows(b, A, 521) and post[B] == [], said(b)); leave(b)

# --- while you have a letter open, none goes: the list would move up under it
finish(a, 522); mail(a); b.lua('OpenMailFrame = CreateFrame("Frame"); OpenMailFrame:Show(); DELETED = 0'); visit(b, 15); check("a letter open: taken in, and not thrown away yet", knows(b, A, 522) and len(post[B]) == 1 and b.ev("DELETED") == 0, (knows(b, A, 522), len(post[B]), b.ev("DELETED"), note(b)))
b.lua("OpenMailFrame:Hide()"); sim.pump(5); check("closed: now it goes", post[B] == []); leave(b)
finish(a, 523); mail(a); b.lua('OpenMailFrame:Show()'); visit(b); leave(b); b.lua('OpenMailFrame:Hide()'); sim.pump(5); visit(b); check("or the next time", post[B] == [] and "already had" in note(b), note(b)); leave(b)

# --- letters that aren't right
def bad(**more): post[B].insert(0, dict(dict(sender=A, subject="QuestiesBesties sync", asked=False), **more)); b.chat(); visit(b); s = note(b); left = len(post[B]); r = buttons(b); leave(b); post[B][:] = []; return s, left, r
s, n, r = bad(body="QBO1:1/1:abcd:x", items=1); check("one with an item in it isn't touched", s == "" and n == 1 and not any("Read" in t for t in r), (s, r))
s, n, r = bad(body="QBO1:1/1:abcd:QUJDREVGrubbish"); check("a damaged one: it says so and leaves it", "damaged" in s and n == 1, s)
export = lambda p, who, full=True: str(p.L.eval('function(S, w, full) return S.OfflineExport(w, full, 9999)[1] end')(p.S, who, full))
a.L.eval('function(S, w) KEPT = S.FindPartner(w).k2; S.FindPartner(w).k2 = "ffff" end')(a.S, B); forged = export(a, B)
s, n, r = bad(sender="Mallory Vane", body=forged); check("one from somebody else that says it's from Anna: left alone", "says it's from Anna" in s and n == 1, s)
a.L.eval('function(S, w) S.FindPartner(w).k2 = KEPT end')(a.S, B)
finish(c, 900); c.S.AddPartner(B, True); c.lua('QuestiesBestiesDB.offline["%s"] = { base = { seq = 1, entries = {}, done = {} } }' % B); s, n, r = bad(sender=C, body=export(c, B))
check("one from somebody you've never synced with: left alone, and it says what to do first", "haven't synced yet" in s and n == 1 and b.S.FindPartner(C) is None and not b.ev('QuestiesBestiesSaveFrame and QuestiesBestiesSaveFrame:IsShown()'), s)
finish(a, 524); text = export(a, B, False); b.S.TestModeOn(); post[B].insert(0, dict(sender=A, subject="QuestiesBesties sync", body=text, asked=False)); visit(b); check("in test mode your letters are left alone", len(post[B]) == 1); leave(b); b.S.TestModeOff(); visit(b); check("and read after it", knows(b, A, 524) and post[B] == []); leave(b)

# --- by itself
finish(a, 530); before = len(sent); visit(a, 15); check("off, as it is to begin with: nothing goes", len(sent) == before and buttons(a) == { "Send sync (1)": True }, buttons(a)); click(a, "Send sync"); leave(a); visit(b); leave(b)
auto(a, True); before = len(sent); visit(a, 15); check("on, and she has it all: nothing", len(sent) == before and note(a) == ""); leave(a)
pickup(a, 701); visit(a, 15); check("a quest you picked up isn't worth a letter; the button is there", len(sent) == before and buttons(a) == { "Send sync (1)": True }, buttons(a)); leave(a)
finish(a, 531); a.lua("ONLINE = true"); visit(a, 15); check("nor is anybody who's online", len(sent) == before); leave(a); a.lua("ONLINE = false")
a.lua("MONEY = 10"); a.chat(); visit(a, 15); check("no money for it: not a word", len(sent) == before and said(a) == "" and note(a) == ""); leave(a); a.lua("MONEY = 100000")
a.lua('SendMailFrame = CreateFrame("Frame"); SendMailFrame:Show()'); visit(a, 15); check("nor while you're on the Send Mail tab", len(sent) == before and said(a) == ""); leave(a); a.lua("SendMailFrame:Hide()")
visit(a, 1); check("it lets you look first", len(sent) == before); sim.pump(14); check("a quest you handed in: it goes, with the rest", len(sent) == before + 1 and note(a) == "Mailed your quests to Bea." and "Mailed your quests to Bea." in said(a), note(a)); sim.pump(20); check("once", len(sent) == before + 1); leave(a)
visit(a, 15); check("and not again the next time", len(sent) == before + 1); leave(a)
auto(b, True); finish(b, 301); before = len(post[A]); visit(b, 15); check("what came is read first, and then hers goes", knows(b, A, 531) and inlog(b, A, 701) and len(post[A]) == before + 1 and note(b).split("\n") == ["The quests Anna mailed you are in.", "Mailed your quests to Anna."], note(b)); leave(b)
visit(a, 15); check("so Anna knows she has it", knows(a, B, 301) and a.S.OfflineMissing(B)[0] == 0 and a.ev('QuestiesBestiesDB.offline["%s"].pend == nil' % B)); leave(a)
LOT = random.sample(range(20000, 29000), 420); finish(a, *LOT); before = len(sent); visit(a, 2.75); a.lua("SendMailFrame:Show()"); sim.pump(15); some = len(sent) - before; check("you go to the Send Mail tab meanwhile: it stops, without a word", 0 < some < 3 and note(a) == "" and buttons(a) == { "Send sync (1)": True }, (some, note(a), buttons(a))); leave(a); a.lua("SendMailFrame:Hide()")
visit(a, 20); check("and goes out the next time", a.S.OfflineMissing(B)[0] == 0 and "Mailed" in note(a), note(a)); leave(a); visit(b, 20); check("all of it", all(knows(b, A, q) for q in LOT) and post[B] == [], note(b)); leave(b)
visit(a, 1); leave(a); finish(a, 532); before = len(sent); sim.pump(5); check("the mailbox closed before that: nothing goes", len(sent) == before)

# --- it all fits under the window
a.lua('for _, f in ipairs({ MailFrame:GetChildren() }) do if f.back then NOTE = f end end'); finish(a, 533); auto(a, False); visit(a); a.lua("ATTACHED = true"); click(a, "Send sync"); a.lua("ATTACHED = false")
check("the lines are under the tabs, as wide as the window, and their box is high enough", a.ev("NOTE:GetTop() <= MailFrame:GetBottom() - 34 and NOTE:GetLeft() == MailFrame:GetLeft() and NOTE:GetRight() == MailFrame:GetRight() and NOTE:GetHeight() >= NOTE.text:GetStringHeight() + 10 and NOTE.text:GetStringHeight() > 15"), a.ev('("%s %s %s %s"):format(NOTE:GetTop(), MailFrame:GetBottom(), NOTE:GetHeight(), NOTE.text:GetStringHeight())')); leave(a)
check("no errors", a.errors() + b.errors() + c.errors() == 0 and not any("snag" in clean(x) for p in (a, b, c) for x in p.chat()), [x for p in (a, b, c) for x in p.chat()])
print("ALL OK" if ok else "SOME FAILED")
