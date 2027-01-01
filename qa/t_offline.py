import sim, re
def clean(c): return re.sub(r"\|c\w{8}|\|r|\|T.-\|t ?", "", str(c))
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
A = sim.Player("Kaelith Emberfall", [(188, "Tiger Mastery"), (200, "Raptor Mastery")], [185, 186, 187], account=ACC)
B = sim.Player("Brannoc Ashvale", [(200, "Raptor Mastery")], [185, 186, 187, 188] + list(range(1000, 1700)) + list(range(3000, 9000, 7)), account=ACC, level=39)
C = sim.Player("Mallory", [], [1], account=ACC)
# nothing travels on the wire in this test, but for the live sync that has to come first
def nowire(): sim.wire.clear()
A.S.AddPartner("Brannoc Ashvale", True); B.S.AddPartner("Kaelith Emberfall", True)
exp = lambda P, who, full=False: P.L.eval('function(S, who, full) local parts, info = S.OfflineExport(who, full); if not parts then return nil, info end; local t = {}; for i, p in ipairs(parts) do t[i] = p end; return table.concat(t, "\\n"), info end')(P.S, who, full)
def imp(P, text, confirm=True):
    r = P.L.eval('''function(S, text, confirm)
      local packed, got, need = S.OfflineCollect(text)
      if not packed then return "partial " .. got .. "/" .. need end
      local d, err = S.OfflineRead(packed)
      if not d then return "unreadable: " .. tostring(err) end
      local verdict, why = S.OfflineCheck(d)
      if not verdict then return "refused: " .. tostring(why) end
      if verdict == "confirm" and not confirm then return "needs confirm: " .. tostring(why) end
      local ok, line = S.OfflineApply(d, verdict)
      return (ok and (verdict .. ": ") or "failed: ") .. tostring(line)
    end''')(P.S, text, confirm)
    return clean(r)
# --- nothing before a live sync, whichever way
check("key state starts as half (ours only)", A.S.KeyState("Brannoc Ashvale") == "half" and not A.S.HasSynced("Brannoc Ashvale"))
for full in (False, True):
    s, why = exp(A, "Brannoc Ashvale", full); check("no string before a live sync" + (", nor a full copy" if full else ""), s is None and "haven't synced yet" in str(why), why)
A.lua('QuestiesBestiesDB.offline = { ["Brannoc Ashvale"] = { base = { seq = 1, entries = {}, done = {} } } }'); early = exp(A, "Brannoc Ashvale", True)[0]; A.lua("QuestiesBestiesDB.offline = nil")
r = imp(B, early); check("nor is one taken in", r.startswith("refused") and "haven't synced yet" in r and B.L.eval('function(S) return S.snaps["Kaelith Emberfall"] == nil end')(B.S), r)
WIN = lambda P, who: P.L.eval('function(S, who) S.UI_Offline(who); local on = {}; for _, f in ipairs({ QuestiesBestiesOffline:GetChildren() }) do if f.GetText and (f:GetText() == "Make string" or f:GetText() == "Full copy") then on[#on + 1] = f:IsEnabled() and "on" or "off" end end; local line = QuestiesBestiesOffline.keyLine:GetText(); QuestiesBestiesOffline:Hide(); return table.concat(on, " ") .. "|" .. line end')(P.S, who)
r = clean(WIN(A, "Brannoc Ashvale")); check("the window says so, its buttons are off", r.startswith("off off|") and "Sync live with Brannoc" in r, r)
A.S.SyncWith("Brannoc Ashvale", "full"); sim.pump(60); nowire()
check("after one: both can", A.S.HasSynced("Brannoc Ashvale") and B.S.HasSynced("Kaelith Emberfall") and A.S.KeyState("Brannoc Ashvale") == "signed" and B.S.KeyState("Kaelith Emberfall") == "signed")
r = clean(WIN(A, "Brannoc Ashvale")); check("and the window too", r.startswith("on on|") and "Signed." in r, r)
# a full copy, in parts
s1, i1 = exp(A, "Brannoc Ashvale", True)
check("string format QBO1:i/n:id:data", bool(re.match(r"^QBO1:1/\d+:[0-9a-f]{4}:[A-Za-z0-9()]+$", s1.split("\n")[0])), s1[:60])
r = imp(B, s1, confirm=False); check("signed full copy: B imports it with no question", r.startswith("ok: Imported") and "2 quests in log, 3 done" in r, r)
check("B's copy of A is right", B.L.eval('function(S) local s = S.snaps["Kaelith Emberfall"]; return s and s.log[188] ~= nil and s.completed[186] == true and s.source == "offline" end')(B.S))
s2, i2 = exp(B, "Kaelith Emberfall", True)
big = len(s2)
print("   B's full copy (1562 finished quests): %d characters in %d part(s); raw %d bytes" % (big, len(s2.split("\n")), i2.raw))
check("long string is split under Discord's 2000 limit", all(len(p) <= 2000 for p in s2.split("\n")) and len(s2.split("\n")) >= 2, [len(p) for p in s2.split("\n")])
parts = s2.split("\n")
r = imp(A, parts[0])
check("one part alone: says which are missing", r.startswith("partial 1/"), r)
r = imp(A, parts[0] + parts[1][:-40])
check("a part with its end cut off is caught, not half-imported", r.startswith("partial") or r.startswith("unreadable"), r)
r = imp(A, parts[0] + parts[1][:-40] + parts[2])
check("  ...even when every part is present", r.startswith("unreadable") and "damaged" in r, r)
r = imp(A, " some chat junk " + parts[-1] + "   " + "".join(reversed(parts[:-1])) + " trailing")
check("parts in any order, glued together with junk: imports", r.startswith("ok: Imported") and "1562 done" in r, r)
check("A's string was confirmed by B's ack", A.ev('QuestiesBestiesDB.offline["Brannoc Ashvale"].base ~= nil and QuestiesBestiesDB.offline["Brannoc Ashvale"].pend == nil'))
# one side lost its key: a full copy still goes, unsigned
key = A.L.eval('function(S) local p = S.FindPartner("Brannoc Ashvale"); local k = p.k2; p.k2 = nil; return k end')(A.S)
s, i = exp(A, "Brannoc Ashvale"); r = imp(B, s, confirm=False); check("without the key: a full copy, and the player is asked", i.kind == "F" and not i.signed and r.startswith("needs confirm") and "isn't signed" in r, r)
A.L.eval('function(S, k) S.FindPartner("Brannoc Ashvale").k2 = k end')(A.S, key)
# from here on: signed changes only
A.lua('QLOG = { { id = 200, title = "Raptor Mastery" } }; QDONE[188] = true')
s3, i3 = exp(A, "Brannoc Ashvale")
check("next string is signed changes since the confirmed copy", i3.kind == "D" and i3.signed and i3.changes == 2, (i3.kind, i3.signed, i3.changes))
check("changes string is short", len(s3) < 200, len(s3))
r = imp(B, s3, confirm=False)
check("signed changes import with no question", r.startswith("ok: Imported 2 changes"), r)
check("B sees A's turn-in", B.L.eval('function(S) local s = S.snaps["Kaelith Emberfall"]; return s.completed[188] == true and s.log[188] == nil end')(B.S))
r = imp(B, s3, confirm=False)
check("the same string twice: already have it", "already have this update" in r, r)
# not confirmed yet, more changes: the next string still starts from the last CONFIRMED copy
A.lua('QDONE[200] = true; QLOG = {}')
s4, i4 = exp(A, "Brannoc Ashvale")
check("unconfirmed: next string still builds on the confirmed copy", i4.kind == "D" and i4.base == i3.base, (i4.base, i3.base))
r = imp(B, s4, confirm=False)
check("B, who took the middle one, can take it in all the same", r.startswith("ok: Imported 4 changes") or r.startswith("ok: Imported 3 changes"), r)
check("  ...and has it right", B.L.eval('function(S) local s = S.snaps["Kaelith Emberfall"]; return s.completed[188] and s.completed[200] and next(s.log) == nil end')(B.S))
B.L.eval('function(S) local s = S.snaps["Kaelith Emberfall"]; s.seq = s.seq - 7; QuestiesBestiesDB.offline["Kaelith Emberfall"].from = nil end')(B.S); r = imp(B, s4, confirm=False)
check("when B never had the copy it starts from: told to ask for a full one, with the update numbers", "continues from" in r and "full copy" in r, r)
check("  ...and B's copy stays as it was", B.L.eval('function(S) local s = S.snaps["Kaelith Emberfall"]; return s.completed[200] and next(s.log) == nil end')(B.S))
s5, i5 = exp(A, "Brannoc Ashvale", True)
check("Full copy button gives a signed full copy", i5.kind == "F" and i5.signed)
r = imp(B, s5, confirm=False)
check("signed full copy imports with no question", r.startswith("ok: Imported"), r)
# tampering and misuse
bad = s3[:-6] + ("A" if s3[-6] != "A" else "B") + s3[-5:]
r = imp(B, bad, confirm=False)
check("a damaged string is refused", r.startswith("unreadable") or r.startswith("refused"), r)
r = imp(C, s5)
check("someone else's string: made for another character", "made for Brannoc Ashvale" in r, r)
r = imp(A, s5)
check("your own string pasted back: says so", "your own string" in r, r)
# forged: Mallory pretends to be Kaelith Emberfall with changes (no key)
forged = C.L.eval('''function(S)
  local lib = S.LibDeflate()
  local header = table.concat({ "O1", S.VERSION, "Kaelith Emberfall", "Brannoc Ashvale", "D", 0, "", "0.2.30" }, "^")
  local body = "1^999^60^^^1,2,3^x"
  return "QBO1:1/1:beef:" .. lib:EncodeForPrint(lib:CompressDeflate("0123456789abcdef" .. "\\n" .. S.Sign("QB", header .. "\\n" .. body) .. "\\n" .. header .. "\\n" .. body))
end''')(C.S)
r = imp(B, forged)
check("forged changes with a made-up signature are refused", r.startswith("refused") and "signature" in r, r)
forgedFull = C.L.eval('''function(S)
  local lib = S.LibDeflate()
  local header = table.concat({ "O1", S.VERSION, "Kaelith Emberfall", "Brannoc Ashvale", "F", 0, "deadbeefdeadbeef", "0.2.30" }, "^")
  local body = "QBQ1^Kaelith Emberfall^R^60^^1,2,3^1^=^5^x^o"
  return "QBO1:1/1:beef:" .. lib:EncodeForPrint(lib:CompressDeflate("" .. "\\n" .. S.Sign("QB", header .. "\\n" .. body) .. "\\n" .. header .. "\\n" .. body))
end''')(C.S)
r = imp(B, forgedFull, confirm=False)
check("forged unsigned full copy can't slip in: the player is asked", r.startswith("needs confirm"), r)
# a string from someone not on the list
C.S.AddPartner("Brannoc Ashvale", True); C.lua('QuestiesBestiesDB.offline = { ["Brannoc Ashvale"] = { base = { seq = 1, entries = {}, done = {} } } }')
s6, i6 = exp(C, "Brannoc Ashvale")
r = imp(B, s6)
check("string from a stranger: refused, nobody's added", r.startswith("refused") and "haven't synced yet" in r and B.L.eval('function(S) return S.FindPartner("Mallory") == nil end')(B.S), r)
# protocol mismatch
C.L.eval('function(S) S.VERSION = 7 end')(C.S)
s7, _ = exp(C, "Brannoc Ashvale", True)
r = imp(B, s7)
check("string from a different sync version: Can't sync, update needed", "Can't sync: update needed" in r, r)
C.L.eval('function(S) S.VERSION = 1 end')(C.S)
# live sync afterwards carries on
nowire(); sim.pump(3); nowire()
A.lua('QuestiesBestiesDB.opts.chat_sync = 1'); A.chat()
A.S.SyncWith("Brannoc Ashvale", "quick"); sim.pump(20)
ac = [clean(c) for c in A.chat()]
check("a live sync after offline strings completes", any("Sync complete" in c for c in ac), ac)
check("no Lua errors", A.errors() + B.errors() + C.errors() == 0)
# Export and Import on the Sync tab: your quest log as text, for anyone
press = lambda P, key: P.L.eval('function(S, key) S.UI_Toggle(true); S.UI_Tab("sync"); S.UI_Update(); S.UI_Page("sync")[key]:Click() end')(P.S, key)
press(A, "export"); text = str(A.ev('QuestiesBestiesBoxFrame.eb:GetText()'))
check("Export shows your quest log as text", A.ev('QuestiesBestiesBoxFrame:IsShown()') and text.startswith("QBQ1^Kaelith Emberfall"), text[:60])
press(C, "import"); C.L.eval('function(text) QuestiesBestiesBoxFrame.eb:SetText(text); QuestiesBestiesBoxFrame.ok:Click() end')(text)
ids = lambda P, what: P.L.eval('function(S) local out = {}; for id in pairs(' + what + ') do out[#out + 1] = id end; table.sort(out); return #out .. ":" .. table.concat(out, ",") end')(P.S)
theirs, yours = ([ids(P, base + one) for one in ("log", "completed")] for P, base in ((C, 'S.snaps["Kaelith Emberfall"].'), (A, "S.")))
check("Import takes it in: a partner with their quests", C.L.eval('function(S) return S.FindPartner("Kaelith Emberfall") ~= nil end')(C.S) and theirs == yours and yours[1] != "0:", (theirs, yours))
check("and they count for Catch-up", C.L.eval('function(S) for _, name in ipairs(S.ShownPartners()) do if name == "Kaelith Emberfall" or type(name) == "table" and name.name == "Kaelith Emberfall" then return true end end return false end')(C.S))
# removing a partner clears their offline state
A.S.RemovePartner("Brannoc Ashvale")
check("removing a partner clears offline state", A.ev('QuestiesBestiesDB.offline["Brannoc Ashvale"] == nil'))
print("ALL OK" if ok else "SOME FAILED")
