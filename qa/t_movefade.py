# See-through while you move: the windows fade to "Opacity while you move" when your character starts moving and come back when it
# stops, except the one under the cursor, the small step card and pop-ups that ask something. Dragging the slider shows it.
import sim
ok = True
def check(name, cond, extra=""):
    global ok
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if extra != "" and not cond else ""))
    if not cond: ok = False
ACC = 'QuestiesBestiesAccountDB = { welcomed = true, tour = true, hints = { catchup = true, path = true, sync = true }, told = { Questie = true, TomTom = true } }'
P = sim.Player("Kaelith Emberfall", [], [6], level=38, account=ACC, questie=True, tomtom=True)
L, S = P.L, P.S
def do(code): return L.eval("function(S) " + code + " end")(S)
def alpha(name="QuestiesBestiesFrame"): return round(float(do('return %s:GetAlpha()' % name)), 2)
OVER = 'for _, w in ipairs(S.windows) do w.IsMouseOver = function(self) return OVER == self:GetName() end end'
def move(on, seconds=1):
    do('MOVING = %s; IsPlayerMoving = function() return MOVING end; %s' % ("true" if on else "false", OVER))
    if on: P.fire("PLAYER_STARTED_MOVING")
    sim.pump(seconds)

do('S.UI_Toggle(true); S.UI_Tab("catchup"); S.UI_QuestDetails(1); S.UI_Options()'); sim.pump(1)
check("standing still: solid", alpha() == 1 and alpha("QuestiesBestiesDetails") == 1, alpha())
move(True); check("you start moving: half see-through", alpha() == .5 and alpha("QuestiesBestiesDetails") == .5, (alpha(), alpha("QuestiesBestiesDetails")))
do('OVER = "QuestiesBestiesFrame"'); sim.pump(1); check("the one under the cursor is solid", alpha() == 1 and alpha("QuestiesBestiesDetails") == .5, alpha())
do('OVER = nil'); sim.pump(1); check("the cursor leaves: see-through again", alpha() == .5, alpha())
move(False); check("you stop: solid", alpha() == 1 and alpha("QuestiesBestiesDetails") == 1, alpha())
do('MOVING = true'); sim.pump(1); check("nothing keeps looking until you start moving again", alpha() == 1, alpha())
move(True); do('QuestiesBestiesDetails:Hide()'); move(False); do('QuestiesBestiesDetails:Show()'); check("closed on the way and opened again: solid", alpha("QuestiesBestiesDetails") == 1, alpha("QuestiesBestiesDetails"))

# the slider
slider = lambda v: do('QuestiesBestiesMoveAlphaSlider._scripts.OnValueChanged(QuestiesBestiesMoveAlphaSlider, %s)' % v)
slider(.3); check("the slider sets it", do('return QuestiesBestiesDB.opts.moveAlpha') == .3 and alpha() == 1, alpha())
do('local s = QuestiesBestiesMoveAlphaSlider; s:GetScript("OnMouseDown")(s)'); sim.pump(1)
check("while you drag it you see what it does, Options itself stays solid", alpha() == .3 and alpha("QuestiesBestiesOptions") == 1, (alpha(), alpha("QuestiesBestiesOptions")))
do('local s = QuestiesBestiesMoveAlphaSlider; s:GetScript("OnMouseUp")(s)'); sim.pump(1); check("let go: solid", alpha() == 1, alpha())
move(True); check("and that's what you get on the way", alpha() == .3, alpha()); move(False)
slider(1); move(True); check("100%: it doesn't fade", alpha() == 1, alpha()); move(False)
slider(.5); do('QuestiesBestiesDB.opts.alpha = .4; S.UI_ApplyOptions()'); move(True)
check("a lower Window opacity stays the lowest", alpha() == .4, alpha()); move(False)
do('QuestiesBestiesDB.opts.alpha = nil; S.UI_ApplyOptions()')

# what you need on the way doesn't fade
do('QuestiesBestiesDB.opts.expanded = false; S.UI_Tab("path")'); move(True); check("the small step card stays solid", alpha() == 1, alpha()); move(False)
do('QuestiesBestiesDB.opts.expanded = true; S.UI_Tab("sync"); S.UI_Confirm("Sure?", "Really?", "Yes", function() end)'); move(True)
check("the Sync tab fades, a question doesn't", alpha() == .5 and alpha("QuestiesBestiesSaveFrame") == 1, (alpha(), alpha("QuestiesBestiesSaveFrame"))); move(False)
do('S.ResetSettings()'); sim.pump(1); move(True); check("after a reset it works on the new windows", alpha() == .5, alpha()); move(False); check("both ways", alpha() == 1, alpha())
check("no errors", P.errors() == 0, P.errors())
print("ALL OK" if ok else "SOME FAILED")
