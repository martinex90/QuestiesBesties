# Minimap button follows round and square minimaps (0.3.08).
import sim, math
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
R = sim.Player("Kaelith Emberfall", [(188, "a")], [185], account=ACC)
# as big as the others: their ring is 25.6 wide in a button of 31 (measured in a screenshot), and ours is all ring
big = R.L.eval('function() local out = {} for _, r in ipairs(QuestiesBestiesMinimapButton._children) do out[#out + 1] = math.floor(r:GetWidth() + .5) .. "x" .. math.floor(r:GetHeight() + .5) end return table.concat(out, " ") end')()
check("the picture is as big as the other buttons'", big == "26x26 26x26", big)
check("the part you click stays 31", R.L.eval('QuestiesBestiesMinimapButton:GetWidth()') == 31)
def at(ang):
    R.L.eval('function(S, ang) QuestiesBestiesDB.minimapAngle = ang; S.MinimapPlace() end')(R.S, ang)
    return R.L.eval('function() local _, _, _, x, y = QuestiesBestiesMinimapButton:GetPoint(1); return x end')(), R.L.eval('function() local _, _, _, x, y = QuestiesBestiesMinimapButton:GetPoint(1); return y end')()
x, y = at(45)
check("round: on the circle the other addons' buttons are on (radius 75)", abs(math.hypot(x, y) - 75) < 0.5, (x, y))
R.lua('function GetMinimapShape() return "SQUARE" end')
x, y = at(45)
check("square: corner goes well past the circle", x > 65 and y > 65, (x, y))
x, y = at(20)
check("square: side stays on the edge", abs(x - 75) < 0.5 and y > 0, (x, y))
R.lua('function GetMinimapShape() return "CORNER-TOPRIGHT" end')
x, y = at(45)
check("corner shape: round quarter stays round", abs(math.hypot(x, y) - 75) < 0.5, (x, y))
R.lua('function GetMinimapShape() error("bad") end')
x, y = at(45)
check("a broken shape addon falls back to round", abs(math.hypot(x, y) - 75) < 0.5, (x, y))
print("ALL OK" if ok else "SOME FAILED")
