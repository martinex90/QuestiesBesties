# Under a quest's title in the game's quest log and the NPC quest window: the chips of the Catch-up tab, for you and each partner with the eye on.
import os, sim, re
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
SETUP = '''
QuestiesBestiesDB.partners = { { name = "Brannoc Ashvale", on = true, k1 = "aa", k2 = "bb", class = "HUNTER" }, { name = "Tovak Stoneroot", on = true, k1 = "cc", k2 = "dd", class = "MAGE" }, { name = "Mirelle Duskwhisper", on = true, k1 = "ee", k2 = "ff", class = "PRIEST" } }
local function snap(name, level, log, done) S.snaps[name] = { log = log, completed = done, rank = {}, seq = 3, at = time(), level = level, source = "live", name = name } end
snap("Brannoc Ashvale", 40, {}, { [305] = true })
snap("Tovak Stoneroot", 40, { [305] = { title = "In My Log", complete = false, objs = { "Wolves: 3/8" } } }, {})
snap("Mirelle Duskwhisper", 20, {}, {})
PANEL = CreateFrame("Frame", "QBTestPage", UIParent); PANEL:SetPoint("TOPLEFT", 100, -100); PANEL:SetSize(300, 300)
local h = PANEL:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); h:SetPoint("TOPLEFT", PANEL, "TOPLEFT", 10, -10); h:SetWidth(285); h:SetText("Brother Anton")
local t = PANEL:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); t:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -5); t:SetWidth(280); t:SetText("Speak with Brother Anton in Desolace."); TEXT = t
QuestInfoTitleHeader = h
QUEST = 305; C_QuestLog = C_QuestLog or {}; C_QuestLog.GetSelectedQuest = function() return QUEST end
S.UpdateQuestLogStatus()'''
def make(questie):
    P = sim.Player("Kaelith Emberfall", [(305, "In My Log"), (306, "Other One")], [], level=38, account=ACC, questie=questie, tomtom=True)
    P.L.execute(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "audit.lua"), encoding="utf-8").read())
    do = lambda code: P.L.eval("function(S) " + code + " end")(P.S)
    if questie: do('for id, name in pairs({ [305] = "In My Log", [306] = "Other One", [307] = "Offered" }) do QUESTIE_Q[id] = { name = name, zoneOrSort = 500, requiredLevel = 30, questLevel = 34, startedBy = { { 12 } }, finishedBy = { { 12 } } } end')
    do(SETUP); sim.pump(3); do('S.UpdateQuestLogStatus()')
    return P, do
P, do = make(True)
def block(do=do):
    r = do('''for _, b in pairs(S.QuestLogBlocks) do if b:IsShown() then local out = {}
        for i, c in ipairs(b.chips or {}) do if c:IsShown() then local r = GEOM.rect(c); out[#out + 1] = { name = c.name:GetText(), state = c.state, mark = c.mark.text:IsShown() and c.mark.text:GetText() or "", top = r[4], left = r[1], right = r[3] } end end
        local r = GEOM.rect(b); return { chips = out, text = b.fs:GetText() or "", left = r[1], right = r[3], bottom = r[2], top = r[4], wide = r[3] - r[1] } end end''')
    if not r: return None
    return dict(chips=[dict(c.items()) for c in r["chips"].values()], text=r["text"], left=r["left"], right=r["right"], bottom=r["bottom"], top=r["top"])
said = lambda do=do: [(c["name"], c["state"]) for c in block(do)["chips"]]

b = block()
check("chips for you and each partner, no words", b and said() == [("You", "log"), ("Brannoc", "done"), ("Mirelle", "cannot"), ("Tovak", "log")] and b["text"] == "", b)
check("with a partner's progress", b["chips"][3]["mark"] == "3/8", b)
check("inside the page, on more lines when they don't fit on one", b["right"] - b["left"] <= 285 and all(c["right"] <= b["right"] + .1 for c in b["chips"]) and b["bottom"] <= min(c["top"] for c in b["chips"]) - 15.9, b)
text_top = lambda: do('return GEOM.rect(TEXT)[4]')
check("the quest's text moved down to under them", text_top() < b["bottom"], (text_top(), b))
found = [str(x) for x in do('return (AUDIT(PANEL, "quest page"))').values()]
check("nothing overlaps", not found, found)
def hover():
    return do('GameTooltip._lines = {}; for _, b in pairs(S.QuestLogBlocks) do if b:IsShown() then b:GetScript("OnEnter")(b) end end; local t = {}; for _, l in ipairs(GameTooltip._lines or {}) do t[#t + 1] = tostring(l) end; return table.concat(t, " | ")')
check("hovering them says it in words, with the objectives and why not", "Wolves: 3/8" in hover() and "Can't pick it up: " in hover() and "30" in hover(), hover())
check("a chip in the quest details window looks the same", do('S.UI_QuestDetails(305); local d = QuestiesBestiesDetails; local a, b; for _, x in pairs(S.QuestLogBlocks) do a = x.chips end; b = d.chips; return a[1].name:GetText() == b[1].name:GetText() and a[1]:GetHeight() == b[1]:GetHeight() and a[1]:GetWidth() == b[1]:GetWidth()'))
do('QuestiesBestiesDetails:Hide()')

# --- a quest somebody offers you: not in your log
do('QUEST = 307; S.UpdateQuestLogStatus()'); check("a quest an NPC offers: you can take it", said() == [("You", "can"), ("Brannoc", "can"), ("Mirelle", "cannot"), ("Tovak", "can")], said())

# --- the options
do('QUEST = 305; QuestiesBestiesDB.opts.logNone = false; S.UpdateQuestLogStatus()'); check("without the ones who haven't started it", said() == [("You", "log"), ("Brannoc", "done"), ("Tovak", "log")], said())
do('QUEST = 307; S.UpdateQuestLogStatus()'); check("nobody left: nothing, and the text is back up", block() is None and abs(text_top() - do('return GEOM.rect(QuestInfoTitleHeader)[2]') + 5) < .1, block())
do('QUEST = 305; QuestiesBestiesDB.opts.logNone = nil; S.FindPartner("Tovak Stoneroot").show = false; S.UpdateQuestLogStatus()'); check("the eye off: not there", [n for n, _ in said()] == ["You", "Brannoc", "Mirelle"], said())
do('S.FindPartner("Tovak Stoneroot").show = nil; QuestiesBestiesDB.opts.logStyle = "frame"; S.UpdateQuestLogStatus()'); b = block(); check("an older look: words, no chips", b["chips"] == [] and "Done: Brannoc" in re.sub(r"\|c\w{8}|\|r", "", b["text"]), b)
do('QuestiesBestiesDB.opts.logStyle = "tooltip"; S.UpdateQuestLogStatus()'); check("the look that was the standard one before: chips", len(block()["chips"]) == 4 and block()["text"] == "", block())
do('QuestiesBestiesDB.opts.logStatus = false; S.UpdateQuestLogStatus()'); check("turned off: nothing", block() is None); do('QuestiesBestiesDB.opts.logStatus = nil')
sample = do('local f = S.StatusSample(UIParent); f:SetPoint("CENTER"); f.Render(300); local t = {}; for _, c in ipairs(f.chips) do t[#t + 1] = c.name:GetText() .. ":" .. c.state end; return table.concat(t, " ")')
check("the sample in Options shows them", sample == "You:log Bran:done Tovak:ready Grukk:log Zal:can", sample)

# --- without Questie nobody knows who can pick it up
P2, do2 = make(False)
check("without Questie: a dash for who hasn't started it", said(do2) == [("You", "log"), ("Brannoc", "done"), ("Mirelle", "cannot"), ("Tovak", "log")], said(do2))
do2('QUEST = 307; S.UpdateQuestLogStatus()'); check("and you can take what an NPC offers", said(do2)[0] == ("You", "can"), said(do2))
check("no errors", P.errors() == 0 and P2.errors() == 0 and not [c for c in P.chat() + P2.chat() if "snag" in str(c)], (P.chat(), P2.chat()))
print("ALL OK" if ok else "SOME FAILED")
