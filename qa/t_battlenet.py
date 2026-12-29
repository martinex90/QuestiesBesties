# Battle.net friends show up under + Add with the character they're playing, when a whisper can reach it.
import sim
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
SEEN = "QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }"
US, FRIEND = "Kaelith Emberfall", "Brånnøc Æshvåle"
def account(name, project=16, faction="Alliance", client="WoW", online="true", realm=7):
    return '{ clientProgram = "%s", isOnline = %s, wowProjectID = %s, factionName = "%s", realmID = %s, characterName = %s }' % (client, online, project, faction, realm, '"%s"' % name if name else "nil")
# one entry per Battle.net friend, each with the games they're in right now
FRIENDS = [
    [account("Hearthy", client="WTCG", project="nil"), account(FRIEND, realm=9)],   # in two games at once; another realm, which is fine while names are one of a kind
    [account("Retail Guy", project=1)],
    [account("Wrong Side", faction="Horde")],
    [account("Asleep Now", online="false")],
    [account(None)],
    [],
    ["false"],                                                                       # the game gives nothing for this one
    [account(US)],
]
def world(unique="true", friends=FRIENDS):
    return SEEN + '''
WOW_PROJECT_ID = 16; UnitFactionGroup = function() return "Alliance" end; GetRealmID = function() return 7 end; UNIQUE = %s; RegionalUniqueNamesEnabled = function() return UNIQUE end
BN = { %s }; ASKED = 0; BNGetNumFriends = function() ASKED = ASKED + 1; return #BN, #BN end
C_BattleNet = { GetFriendNumGameAccounts = function(i) return #BN[i] end, GetFriendGameAccountInfo = function(i, j) return BN[i][j] or nil end }
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%%s' is currently playing."
FILTERS = {}; ChatFrame_AddMessageEventFilter = function(ev, fn) FILTERS[#FILTERS + 1] = fn end
hidden = function(text) for _, fn in ipairs(FILTERS) do if fn(nil, "CHAT_MSG_SYSTEM", text) then return true end end return false end
''' % (unique, ", ".join("{ " + ", ".join(f) + " }" for f in friends))
def hellos(p):
    p.L.execute("SENT = {}; local real = SEND; SEND = function(prefix, text, chan, target) if chan == 'WHISPER' and text:sub(1, 5) == 'HELLO' then SENT[#SENT + 1] = target end return real(prefix, text, chan, target) end")
def sent(p): return list(p.L.globals().SENT.values())
def found(p): return p.L.eval("function(S) local o = {} for _, f in ipairs(S.FoundList()) do o[#o + 1] = f.name .. '/' .. f.src end return table.concat(o, ' ') end")(p.S)

us = sim.Player(US, [(200, "Raptor")], [185], pre=world())
them = sim.Player(FRIEND, [(200, "Raptor")], [185, 186], account=SEEN)
hellos(us); sim.pump(40)
check("a hello only to who can be reached: this game, this faction, online, not ourselves", sent(us) == [FRIEND], sent(us))
check("they show up under + Add as a friend", found(us) == FRIEND + "/friend", found(us))
check("and we show up there for them", US in found(them), found(them))
check("their row has an Invite button that works", us.L.eval("function(S) S.UI_AddPartner(); for _, r in ipairs(QuestiesBestiesAddPartner.rows) do if r.who then local t = r.inv:GetText(); r.inv:Click(); return r.who .. ':' .. t end end end")(us.S) == FRIEND + ":Invite")
sim.pump(3); them.lua("QuestiesBestiesInvite.yes:Click()"); sim.pump(60)
check("they accept, and both have the other's quests", us.L.eval("function(S, w) return S.snaps[w].completed[186] end")(us.S, FRIEND) is True and them.L.eval("function(S, w) return S.snaps[w].completed[185] end")(them.S, US) is True)

# online or not, for a partner who is only a Battle.net friend
del sim.players[FRIEND]; sim.pump(130)
status = "function(S, w) local on, how = S.PartnerStatus(w); return tostring(on) .. ' ' .. tostring(how) end"
check("the light is green while they play, also when their add-on is quiet", us.L.eval(status)(us.S, FRIEND) == "true friend", us.L.eval(status)(us.S, FRIEND))
us.lua("BN[1][2].isOnline = false"); sim.pump(15)
check("gone from Battle.net: can't tell (they may be on another character)", us.L.eval(status)(us.S, FRIEND) == "false nil", us.L.eval(status)(us.S, FRIEND))
us.L.eval("function(S, w) ASKED = 0; for i = 1, 50 do S.PartnerStatus(w) end end")(us.S, FRIEND)
check("the list isn't read again for every question", us.ev("ASKED") <= 1, us.ev("ASKED"))

# the game's answer to a hello that found nobody
msg = "No player named '%s' is currently playing."
sim.reset(); a = sim.Player(US, [], [], pre=world(friends=[[account("Just Left")]])); sim.pump(20)
check("nobody there: the game's line about it stays out of the chat", a.L.eval("hidden")(msg % "Just Left") is True)
check("a line about somebody else is shown", a.L.eval("hidden")(msg % "Somebody Else") is False)
sim.pump(120); check("later it's shown again: that's your own whisper", a.L.eval("hidden")(msg % "Just Left") is False)

# without names that are one of a kind, somebody else can have that name on our realm
sim.reset(); b = sim.Player(US, [], [], pre=world("false", [[account("Same Realm")], [account("Other Realm", realm=9)]])); hellos(b); sim.pump(40)
check("names not one of a kind: only friends on our realm", sent(b) == ["Same Realm"], sent(b))

# a client without any of this
sim.reset(); c = sim.Player(US, [], [], pre=SEEN + "\nC_BattleNet = nil; BNGetNumFriends = nil; RegionalUniqueNamesEnabled = nil"); hellos(c); sim.pump(40)
check("no Battle.net there: nothing happens", sent(c) == [], sent(c))
sim.reset(); d = sim.Player(US, [], [], pre=world() + "\nC_BattleNet.GetFriendGameAccountInfo = function() error('no') end"); hellos(d); sim.pump(40)
check("the game refuses to answer: nothing happens", sent(d) == [], sent(d))
check("no Lua errors", all(p.errors() == 0 for p in (us, them, a, b, c, d)), [p.errors() for p in (us, them, a, b, c, d)])
print("ALL OK" if ok else "SOME FAILED")
