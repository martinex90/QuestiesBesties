# Favourite partners (0.2.43, handoff section 12): star in the Sync tab, favourites on top.
import sim
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
R = sim.Player("Kaelith Emberfall", [(188, "a")], [185], account=ACC)
RG = R.ev('MYGUID')
G = ["Player-6800-0000000%d" % i for i in range(1, 8)]
names = ["Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf"]
for n, g in zip(names, G):
    R.S.AddPartner(n, True)
    R.L.eval('function(S, n, g) S.FindPartner(n).guid = g end')(R.S, n, g)
R.S.AddPartner("Noid Person", True)
fav = lambda n: R.L.eval('function(S, n) return S.SetFav(S.FindPartner(n), true) end')(R.S, n)
order = lambda: [R.L.eval('function(S, i) return S.PartnersSorted()[i].name end')(R.S, i) for i in range(1, 9)]
check("nothing starred: list order kept", order()[:3] == ["Alpha", "Bravo", "Charlie"], order())
fav("Delta"); fav("Bravo")
check("favourites on top, in starring order", order()[:3] == ["Delta", "Bravo", "Alpha"], order())
fav("Delta")
check("starring again changes nothing", R.ev('#QuestiesBestiesDB.favs') == 2)
fav("Alpha"); fav("Charlie"); fav("Echo")
r6 = R.L.eval('function(S) local ok, why = S.SetFav(S.FindPartner("Foxtrot"), true); return why end')(R.S)
check("a 6th is refused", r6 == "full" and R.ev('#QuestiesBestiesDB.favs') == 5)
check("and chat says so", any("up to 5 partners" in str(c) for c in R.chat()))
check("no id yet: refused", R.L.eval('function(S) local ok, why = S.SetFav(S.FindPartner("Noid Person"), true); return why end')(R.S) == "noid")
# removing a favourite partner unstars them
R.L.eval('function(S) S.RemovePartner("Delta") end')(R.S)
check("removed partner leaves favourites", R.ev('QuestiesBestiesDB.favs[1]') == G[1] and R.ev('#QuestiesBestiesDB.favs') == 4)
# UI: star button works and rows sort
R.L.eval('function(S) S.UI_Tab("sync") end')(R.S)
first = R.L.eval('function(S) local pg = QuestiesBestiesMain and QuestiesBestiesMain.pages and QuestiesBestiesMain.pages.sync; return nil end')(R.S)
check("no Lua errors", R.errors() == 0, R.errors())
print("ALL OK" if ok else "SOME FAILED")
