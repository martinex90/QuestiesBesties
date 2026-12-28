# Do we still sync with a real Sterling Quest Sync? Not part of run.py, because it needs a copy of that add-on:
#     git clone --depth 1 https://github.com/SterlingAddons/SterlingQuest <somewhere>
#     python3 qa/against_sterling.py <somewhere>/Sterling
# Two players, one with each add-on: invite, first sync, a change each way, a full sync, and the pasted text each way.
import os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sim

if len(sys.argv) != 2 or not os.path.exists(os.path.join(sys.argv[1], "Sterling.toc")): sys.exit("Give the folder with Sterling.toc in it.")

ONLINE = 'C_FriendList = { GetNumFriends = function() return 1 end, GetFriendInfoByIndex = function() return { name = "%s", connected = true } end }'
SEEN = "{ welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }"
US, THEM = "Kaelith Emberfall", "Brannoc Ashvale"
us = sim.Player(US, [(188, "Tiger Mastery"), (200, "Raptor")], [185, 186] + list(range(2000, 2300)), account="QuestiesBestiesAccountDB = " + SEEN, pre=ONLINE % THEM)
them = sim.Player(THEM, [(200, "Raptor")], [185] + list(range(1000, 1400)), src=os.path.abspath(sys.argv[1]).replace("\\", "/"), account="SterlingQuestAccountDB = " + SEEN, pre=ONLINE % US)
failed = 0


def check(what, fine):
    global failed
    failed += not fine
    print("PASS" if fine else "FAIL", what)


# How many finished quests this player knows of the other, and whether one quest is among them.
def known(player, other):
    return player.L.eval("function(S, w) local s, n = S.snaps[w], 0; for _ in pairs(s and s.completed or {}) do n = n + 1 end return n end")(player.S, other)


def has(player, other, quest):
    return player.L.eval("function(S, w, q) return S.snaps[w] ~= nil and S.snaps[w].completed[q] == true end")(player.S, other, quest)


# Makes the text for the other player and pastes it there.
def paste(sender, reader, to):
    text = sender.L.eval('function(S, w) local p = S.OfflineExport(w, true); return p and table.concat(p, "\\n") end')(sender.S, to)

    return reader.L.eval('function(S, t) local d = S.OfflineRead((S.OfflineCollect(t))); if not d then return false end; local v = S.OfflineCheck(d); return v == "ok" and (S.OfflineApply(d, v)) == true end')(reader.S, text)


print("ours", us.S.ADDON_VER, "with Sterling", them.S.ADDON_VER)
sim.pump(15)
us.S.Invite(THEM)
sim.pump(3)
them.lua("SterlingQuestInvite.yes:Click()")
sim.pump(60)
check("invite and first sync", (known(us, THEM), known(them, US)) == (401, 302))

us.lua('QDONE[188] = true; QLOG = { { id = 200, title = "Raptor" } }')
us.fire("QUEST_TURNED_IN", 188)
them.lua("QDONE[200] = true; QLOG = {}")
them.fire("QUEST_TURNED_IN", 200)
sim.pump(20)
check("a change from us", has(them, US, 188))
check("a change from them", has(us, THEM, 200))

them.L.eval('function(S, w) if S.SyncNow then S.SyncNow(w) else S.SyncWith(w, "full") end end')(them.S, US)
sim.pump(70)
us.S.SyncNow(THEM)
sim.pump(70)
check("a full sync from both sides", (known(us, THEM), known(them, US)) == (402, 303))
check("the pasted text from us", paste(us, them, THEM))
check("the pasted text from them", paste(them, us, US))
check("they show as Sterling, not as outdated", us.L.eval("function(S, w) return (S.VersionState(w)) end")(us.S, THEM) == "sterling")
check("no errors", us.errors() == them.errors() == 0)

said = [re.sub(r"\|c\w{8}|\|r", "", str(c)) for p in (us, them) for c in p.L.globals().CHAT.values()]
check("no snags in chat", not [c for c in said if "snag" in c])
print("SOME FAILED" if failed else "ALL OK")
sys.exit(1 if failed else 0)
