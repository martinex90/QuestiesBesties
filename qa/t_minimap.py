# Minimap button follows round and square minimaps (0.3.08).
import sim, math
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
R = sim.Player("Kaelith Emberfall", [(188, "a")], [185], account=ACC)
# the game's own ring, as every other addon's button has it (LibDBIcon: file 136430, size 50, from the top left of a button of 31)
look = R.L.eval('function() local out = {} for _, r in ipairs(QuestiesBestiesMinimapButton._children) do out[#out + 1] = tostring(r._texture or r._tex or "?"):gsub("^.*[^%w]", "") .. " " .. math.floor(r:GetWidth() + .5) end table.sort(out) return table.concat(out, ", ") end')()
check("the game's ring, with our picture in it", "136430 50" in look and "icon 23" in look, look)
# our picture has a rim of its own (tools/icons.py: 62 of 64 wide, 52 inside it): the ring, 25 wide with a hole of 17, has to cover all of it
check("our own rim is behind the ring", 52 / 64 * 23 > 17.5 and 62 / 64 * 23 < 25)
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
