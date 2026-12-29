import os as _os; QA = _os.path.dirname(_os.path.abspath(__file__)); ROOT = _os.path.dirname(QA)
import sim, sys, re
quiet = "-q" in sys.argv
SV = '''
QuestiesBestiesDB = { opts = { cb = %s } }
QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }
''' % ("true" if "cb" in sys.argv else "false")
p = sim.Player("Kaelith Emberfall", [(2, "Fishy Business"), (188, "Tiger Mastery")], [6, 185, 186], level=38, sv=SV, questie=True, tomtom=True)
L, S = p.L, p.S
L.execute(open(_os.path.join(QA, "audit.lua")).read())
p.lua('''
local S = ...
S.ReadCompleted = function() return { [6] = true } end
QuestiesBestiesDB.partners = { { name = "Brannoc Ashvale", on = true, k1 = "aa", k2 = "bb" }, { name = "Tovak", on = true, k1 = "cc" }, { name = "Branthepaladin", on = true, k1 = "dd" }, { name = "Grukk", on = false, k1 = "ee" } }
local function snap(name, lvl) S.snaps[name] = { log = { [2] = { title = "Fishy Business", complete = false, objs = { "Fish 3/8" } } }, completed = { [1] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true }, rank = {}, seq = 3, at = time() - 100, level = lvl, source = "live", name = name } end
snap("Brannoc Ashvale", 39); snap("Tovak", 30); snap("Branthepaladin", 41)
S.snaps["Tovak"].at = time() - 3 * 86400
S.addonVers = { ["Brannoc Ashvale"] = S.ADDON_VER, Tovak = "1.1.29", Branthepaladin = "1.3.99", Grukk = "0.3.22.21" }
S.sync.vers = { ["Brannoc Ashvale"] = 6, Tovak = 6, Branthepaladin = 6, Grukk = 5 }
S.profiles["Brannoc Ashvale"] = { name = "Bran", race = "Troll", color = "gold" }
''' if False else "")
L.eval('''function(S)
S.ADDON_VER = "1.2.30"
S.ReadCompleted = function() return { [6] = true } end
QuestiesBestiesDB.partners = { { name = "Brannoc Ashvale", on = true, k1 = "aa", k2 = "bb" }, { name = "Tovak", on = true, k1 = "cc" }, { name = "Branthepaladin", on = true, k1 = "dd" }, { name = "Grukk", on = false, k1 = "ee" } }
local function snap(name, lvl) S.snaps[name] = { log = { [2] = { title = "Fishy Business", complete = false, objs = { "Fish 3/8" } } }, completed = { [1] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true }, rank = {}, seq = 3, at = time() - 100, level = lvl, source = "live", name = name } end
snap("Brannoc Ashvale", 39); snap("Tovak", 30); snap("Branthepaladin", 41)
S.snaps["Tovak"].at = time() - 3 * 86400
S.addonVers = { ["Brannoc Ashvale"] = S.ADDON_VER, Tovak = "1.1.29", Branthepaladin = "1.3.99", Grukk = "0.3.22.21" }
S.sync.vers = { ["Brannoc Ashvale"] = 6, Tovak = 6, Branthepaladin = 6, Grukk = 5 }
S.profiles["Brannoc Ashvale"] = { name = "Bran", race = "Troll", color = "gold" }
QuestiesBestiesDB.partners[1].guid = "Player-6800-0A1B2C3D"; QuestiesBestiesDB.partners[3].guid = "Player-6800-0000BEEF"
end''')(S)
sim.pump(12)
findings = []
def audit(win, name):
    res = L.eval('function(w, n) local out = AUDIT(_G[w], n); return table.concat(out, "\\n"), PADS(_G[w], n) end')(win, name)
    out, pads = res
    for line in str(out).split("\n"):
        if line: findings.append(line)
    if not quiet: print(pads)
    # the frame's own art lies 2 levels above the window: what's in the title bar has to be above that, or it's covered
    for hidden in L.eval("""function(w) w = _G[w]; if not rawget(w, "titleTile") then return {} end; local out, top = {}, GEOM.rect(w)[4]
        local function walk(o, up) for _, c in ipairs(o._children) do if c._shown then
            local frame = c._kind ~= "FontString" and c._kind ~= "Texture"; local at = frame and (c._level and c._level - (w._level or 0) or up + 1) or up
            local r = GEOM.rect(c)
            if r and r[4] > top - 24 * GEOM.eff(w) and r[2] < top and (c._kind == "Button" or c._kind == "FontString" and c._text and c._text ~= "") and at <= 2 then out[#out + 1] = tostring(c._text or c._template) end
            walk(c, at) end end end
        walk(w, 0); return out end""")(win).values(): findings.append(f"{name}: OUTSIDE its layer, behind the frame: {hidden}")
    # a title is cut short when it doesn't fit; only a quest's own name may be that long
    cut = L.eval('function(w) local t = _G[w].title; local r = t and GEOM.rect(t); return r and t:GetStringWidth() * GEOM.eff(t) > r[3] - r[1] + .5 and t:GetText() or nil end')(win)
    if cut and win != "QuestiesBestiesDetails": findings.append(f"{name}: TITLE CUT OFF: {cut}")
def do(code): L.eval("function(S) " + code + " end")(S)
do('S.UI_Toggle(true); QuestiesBestiesFrame.notice._outsideOK = true')
for tab in ["catchup", "path", "sync"]:
    do(f'S.UI_Tab("{tab}"); S.UI_Update()')
    audit("QuestiesBestiesFrame", "main/" + tab)
# the same tabs in a window dragged as big and as narrow as it goes
for name, w, h in (("big", 760, 768), ("narrow", 380, 560)):
    do(f'QuestiesBestiesDB.opts.size = {{ {w}, {h} }}')
    for tab in ["catchup", "path", "map", "sync"]:
        do(f'S.UI_Tab("{tab}"); S.UI_Update(); S.UI_Update()'); sim.pump(1)
        audit("QuestiesBestiesFrame", f"{name} main/{tab}")
do('QuestiesBestiesDB.opts.size = nil; S.UI_Update()')
# catch-up with a path started, then the Path tab in both views
do('S.UI_Tab("catchup"); S.UI_Update(); S.CatchupStart("Brannoc Ashvale", 500); S.UI_Update()')
audit("QuestiesBestiesFrame", "main/catchup+path")
# the Map tab with the Catch-up list on it
do('S.UI_ShowMap({ what = "list", who = "Brannoc Ashvale", zone = 500 })'); sim.pump(1); audit("QuestiesBestiesFrame", "main/map (list)")
do('S.UI_ShowMap({ what = "path" })'); sim.pump(1); audit("QuestiesBestiesFrame", "main/map (path)")
do('S.UI_Tab("catchup")')
# the quest details window, with a short and a very long quest name
do('S.UI_QuestDetails(1)'); audit("QuestiesBestiesDetails", "quest details")
do('S.UI_QuestDetails(8)'); audit("QuestiesBestiesDetails", "quest details (long name)")
do('''S.QuestSummary = function() return "Bring five Tamed Kodos and the Kodo Kombobulator back to Smeed Scrabblescrew at Scrabblescrew's Camp, and tell nobody about what you saw there." end
local it = function(n) return { id = n, name = "Reinforced Something of the Eagle " .. n, count = n, quality = 2 } end
S.QuestRewards = function() return { xp = 12500, money = 123456, items = { it(1) }, choices = { it(2), it(3), it(4) }, rep = { { name = "Stormwind", value = 250 }, { name = "Magram Clan Centaur", value = -125 } } } end''')
do('S.UI_QuestDetails(8); QuestiesBestiesDetails:Hide(); S.UI_QuestDetails(8)'); audit("QuestiesBestiesDetails", "quest details (everything)")
do('S.QuestText = function() return ("The kodos have gone and Smeed is beside himself. "):rep(60) end; S.UI_Update(); local b = QuestiesBestiesDetails.more; b:GetScript("OnClick")(b)'); audit("QuestiesBestiesDetails", "quest details (full text open)")
do('QuestiesBestiesDetails:Hide()')
do('S.UI_Tab("path"); S.UI_Update()'); audit("QuestiesBestiesFrame", "main/path steps")
# every zone in one path: being worked out, then the zones in path order
do('C_Map.GetBestMapForUnit = function() return 1500 end; S.UI_Tab("catchup"); local page = S.UI_Page("catchup"); page.zoneRows[1]:GetScript("OnClick")(page.zoneRows[1])')
audit("QuestiesBestiesFrame", "main/catchup all zones, busy")
sim.pump(2); do('S.UI_Update()'); audit("QuestiesBestiesFrame", "main/catchup all zones")
do('local page = S.UI_Page("catchup"); for _, leg in ipairs(S.CatchupOverview("Brannoc Ashvale").legs) do page.unfolded[leg.map .. ":1"] = true end; S.UI_Update()'); audit("QuestiesBestiesFrame", "main/catchup all zones, unfolded")
do('S.CatchupPick(S.CatchupJoin({ "Brannoc Ashvale", "Mirelle Duskwhisper", "Tovak Stoneroot" })); S.UI_Update()'); sim.pump(2); do('S.UI_Update()'); audit("QuestiesBestiesFrame", "main/catchup all zones, three partners")
do('local page = S.UI_Page("catchup"); page.zone = page.firstZone; S.UI_Update(); page.who:GetScript("OnClick")(page.who)'); audit("QuestiesBestiesFrame", "main/catchup one zone, three partners"); audit("QuestiesBestiesMenu1", "menu/partners")
do('QuestiesBestiesMenu1:Hide(); local page = S.UI_Page("catchup"); page.zone = 500; page.offset = 0; for _, group in ipairs(S.CatchupPlan(S.catchupWho, 500).groups) do for _, item in ipairs(group.items) do page.openChains[item.qid] = true end end; S.UI_Update()'); audit("QuestiesBestiesFrame", "main/catchup chains open, three partners")
do('for i = 1, 7 do local name = "Longername" .. ("abcdefg"):sub(i, i) .. " Person"; table.insert(QuestiesBestiesDB.partners, { name = name, on = true, k1 = "z" .. i, class = "SHAMAN" }); S.snaps[name] = S.snaps["Brannoc Ashvale"] end; local all = {}; for _, one in ipairs(QuestiesBestiesDB.partners) do if S.snaps[one.name] then all[#all + 1] = one.name end end; S.CatchupPick(S.CatchupJoin(all)); S.UI_Update()'); audit("QuestiesBestiesFrame", "main/catchup ten partners"); do('for i = 1, 7 do table.remove(QuestiesBestiesDB.partners) end')
do('S.CatchupPick("Brannoc Ashvale"); S.UI_Update()'); audit("QuestiesBestiesFrame", "main/catchup chains open, one partner"); do('S.UI_Page("catchup").openChains = {}; S.UI_Update()')
do('QuestiesBestiesMenu1:Hide(); S.CatchupPick("Brannoc Ashvale"); S.UI_Page("catchup").zone = "all"; S.UI_Update()')
do('S.CatchupStart("Brannoc Ashvale", "all"); S.UI_Tab("path"); S.UI_Update()'); audit("QuestiesBestiesFrame", "main/path all zones, busy")
sim.pump(2); do('S.UI_Update()'); audit("QuestiesBestiesFrame", "main/path all zones")
do('S.CatchupStart("Brannoc Ashvale", 500); S.UI_Update()')
do('QuestiesBestiesDB.opts.expanded = false; S.UI_Update()'); audit("QuestiesBestiesFrame", "main/path small")
do('QuestiesBestiesDB.opts.expanded = true; S.UI_Update()')
do('S.UI_Tab("sync"); S.UI_Update()')
do('S.UI_Options()')
for t in ["general", "sync", "status"]:
    do(f'for _, f in ipairs(FRAMES) do if rawget(f, "ShowTab") and rawget(f, "sections") and f:IsVisible() then f.ShowTab("{t}") end end')
    audit("QuestiesBestiesOptions", "options/" + t)
do('QuestiesBestiesOptions:Hide(); S.UI_Compare("Brannoc Ashvale")'); audit("QuestiesBestiesCompare", "compare")
do('QuestiesBestiesCompare:Hide(); S.UI_PartnerInfo("Brannoc Ashvale")'); audit("QuestiesBestiesPartnerInfo", "partner info")
do('QuestiesBestiesPartnerInfo:Hide(); S.UI_Profile()'); audit("QuestiesBestiesProfile", "profile"); do('S.Profile().picked = true; S.UI_Update()'); audit("QuestiesBestiesProfile", "profile, a drawn picture")
do('QuestiesBestiesProfile:Hide(); S.UI_AddPartner()'); audit("QuestiesBestiesAddPartner", "add partner (empty)")
do('S.found = { Zal = { ver = "1.2.30", class = "MAGE", level = 40, src = "party" }, Verylongnameperson = { ver = "1.1.29", class = "WARRIOR", level = 12, src = "guild" }, Bob = { ver = "0.2.30", class = "PRIEST", level = 60, src = "friend" } }; QuestiesBestiesAddPartner.refresh()'); audit("QuestiesBestiesAddPartner", "add partner (found)")
do('S.Invites().Zal = { code = "123456", at = time() - 90 }; S.Invites().Bob = { code = "123456", at = time() }; QuestiesBestiesAddPartner.refresh()'); audit("QuestiesBestiesAddPartner", "add partner (Resend and Sent)")
do('QuestiesBestiesDB.invites = nil')
do('QuestiesBestiesAddPartner:Hide(); S.UI_Everyone()'); audit("QuestiesBestiesEveryone", "everyone")
do('QuestiesBestiesEveryone:Hide(); S.UI_Offline("Brannoc Ashvale")'); audit("QuestiesBestiesOffline", "offline (signed)")
do('for _, f in ipairs(FRAMES) do if f._text == "Make string" then f:Click() end end'); audit("QuestiesBestiesOffline", "offline (made)")
do('S.UI_Offline("Tovak")'); audit("QuestiesBestiesOffline", "offline (no key)")
do('QuestiesBestiesOffline:Hide(); S.UI_Help("start")'); audit("QuestiesBestiesHelp", "help/start")
for k in ["sync", "offline", "catchup", "path", "status", "trouble", "credits"]:
    do(f'S.UI_Help("{k}")'); audit("QuestiesBestiesHelp", "help/" + k)
do('QuestiesBestiesHelp:Hide(); S.UI_Welcome()'); audit("QuestiesBestiesWelcome", "welcome")
do('S.TourStart()'); audit("QuestiesBestiesCoach", "tour 1"); audit("QuestiesBestiesFrame", "main/tour1")
do('QuestiesBestiesCoach.next:Click()'); audit("QuestiesBestiesCoach", "tour 2")
do('QuestiesBestiesCoach.next:Click()'); audit("QuestiesBestiesCoach", "tour 3")
do('QuestiesBestiesCoach.next:Click()')
do('QuestiesBestiesAccountDB.hints = {}; S.UI_Tab("catchup"); S.UI_Tab("path")'); audit("QuestiesBestiesCoach", "tip path")
do('QuestiesBestiesCoach:Hide()')
do('S.UI_ShowExport("log")'); audit("QuestiesBestiesBoxFrame", "export")
do('S.UI_ShowImport()'); audit("QuestiesBestiesBoxFrame", "import")
do('QuestiesBestiesBoxFrame:Hide(); S.UI_Confirm("Clear the path?", "Stops following and removes the arrow. You can start it again any time.", "Clear", function() end)'); audit("QuestiesBestiesSaveFrame", "confirm")
do('S.UI_Confirm("Reset all settings?", "Every option goes back to its default.", "Reset", function() end)'); audit("QuestiesBestiesSaveFrame", "confirm reset")
do('S.UI_Confirm("Import an unsigned string?", "This full copy is not signed, so there is no proof of who made it.", "Import", function() end)'); audit("QuestiesBestiesSaveFrame", "confirm import")
do('local has = S.HasAddon; S.HasAddon = function() return true end; S.SterlingToo(); S.HasAddon = has'); audit("QuestiesBestiesSaveFrame", "Sterling is on too")
do('S.UI_Prompt("Nickname for Branthepaladin Stormhammer", "Only you see this.", "", "Save", function() end)'); audit("QuestiesBestiesSaveFrame", "prompt, long name")
do('S.UI_Prompt("Nickname for Brannoc Ashvale", "Only you see this. It replaces their name everywhere in Sterling on your screen.", "", "Save", function() end)'); audit("QuestiesBestiesSaveFrame", "prompt")
do('QuestiesBestiesSaveFrame:Hide(); S.UI_InvitePrompt("Verylongnameperson", "123456")'); audit("QuestiesBestiesInvite", "invite")
do('QuestiesBestiesInvite.no:Click(); S.UI_ShareAsk("Brannoc Ashvale", 188)'); audit("QuestiesBestiesShareAsk", "share ask")
print("--- findings ---")
for f in findings: print(f)
print("errors:", p.errors(), " chat with snag:", [re.sub(r"\|c\w{8}|\|r", "", c) for c in p.chat() if "snag" in c or "Couldn" in c][:6])
