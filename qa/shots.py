# Draws the windows as rough pictures, to look at a layout without the game: python3 qa/shots.py [folder]   (qa/shots without one)
# Thick white edges are the game's own frame art, which isn't drawn. For pictures in the README, take real ones in the game.
import os, sys

QA = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.join(QA, "shots")
os.chdir(QA)
sys.path.insert(0, QA)
sys.argv = ["t_layout.py", "-q"]
import render, sim

# the same made-up player, partners and quests as the layout test
exec(open("t_layout.py", encoding="utf-8").read().split("findings = []")[0].replace("__file__", repr(os.path.join(QA, "t_layout.py"))))
L.execute(open("render.lua", encoding="utf-8").read())
os.makedirs(OUT, exist_ok=True)


def do(lua): L.eval("function(S) " + lua + " end")(S)


def shot(window, name):
    render.render(L, "QuestiesBesties" + window, os.path.join(OUT, name + ".png"))
    print(name)


do('S.UI_Toggle(true); S.UI_Tab("sync"); S.UI_Update()'); shot("Frame", "sync")
do('S.UI_Tab("catchup"); S.UI_Update()'); shot("Frame", "catchup")
do('S.UI_Tab("path"); S.UI_Update()'); shot("Frame", "path-empty")
do('S.CatchupStart("Brannoc Ashvale", 500); S.UI_Update()'); sim.pump(1); do("S.UI_Update()"); shot("Frame", "path")
do("S.UI_PathMap()"); sim.pump(1); shot("MapViewer", "map")
do('S.UI_Compare("Brannoc Ashvale")'); shot("Compare", "compare")
do('S.UI_Offline("Brannoc Ashvale")'); shot("Offline", "offline")
do("S.UI_Options()"); shot("Options", "options")
do('S.UI_Help("sync")'); shot("Help", "help")
do("S.UI_Welcome()"); shot("Welcome", "welcome"); do("QuestiesBestiesWelcome:Hide()")
do("S.HasAddon = function() return true end; S.SterlingToo()"); shot("SaveFrame", "sterling-too")
do("QuestiesBestiesSaveFrame:Hide(); S.TourStart()"); shot("Coach", "tour")
