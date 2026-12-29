# The Catch-up tab's list as it shows, for the tests. A quest takes more than one line with several partners, so this scrolls
# through all of it, and puts the chips under a quest with the quest.
READ = '''
local page, out = S.UI_Page("catchup"), {}
local function mark(c) return ({ done = "ok", ready = "?", can = "!" })[c.icon:IsShown() and c.state] or c.mark:GetText() or "" end
local last
page.offset = 0
repeat
    S.UI_Update()
    last = page.offset
    for i, r in ipairs(page.planRows) do
        if r:IsShown() then
            local row = { text = r.text:GetText() or "", step = r.step:GetText() or "", meta = r.meta:GetText() or "", quest = r.it and r.it.name, qid = r.it and r.it.qid,
                          line = r.chipLine ~= nil, chain = r.chainStep, left = r.text:GetLeft(), fold = r.fold:IsShown() and r.fold.icon:GetAtlas() or nil, chips = {} }
            for _, c in ipairs(r.chips) do
                if c:IsShown() then row.chips[#row.chips + 1] = { you = c.who == nil, name = c.name:GetText(), mark = mark(c), state = c.state, left = c:GetLeft(), right = c:GetRight(), over = c:GetRight() - r:GetRight(), color = c.name._tc, fill = c._bg } end
            end
            out[last + i] = row
        end
    end
    page.offset = last + 5
    S.UI_Update()
until page.offset == last or next(out) == nil
page.offset = 0
S.UI_Update()
return out
'''

# Opens every stop and group on the tab, once the path is worked out. pump = sim.pump.
def open_all(do, pump):
    do('S.UI_Toggle(true); S.UI_Tab("catchup"); S.UI_Page("catchup").unfolded = setmetatable({}, { __index = function() return true end }); S.UI_Update()')
    pump(2); do('S.UI_Update()')

def plain(v):
    if v is None or isinstance(v, (str, int, float, bool)): return v
    d = { k: plain(x) for k, x in v.items() }
    return [d[i] for i in range(1, len(d) + 1)] if d and set(d) == set(range(1, len(d) + 1)) else d

# Every row as a dict: "you" is your own chip, "mine" what it says, "chips" the partners', "lines" how many lines of chips there are under it. do = the test's own way to run Lua with S.
def rows(do):
    out = []
    for _, r in sorted(do(READ).items()):
        r = { "quest": None, "qid": None, "chain": None, "fold": None, "lines": 0, **plain(r) }; r["chips"] = r["chips"] or []     # Lua leaves out what's nil
        if r["line"]: out[-1]["chips"] += r["chips"]; out[-1]["lines"] += 1
        else: out.append(r)
    for r in out: r["you"] = next((c for c in r["chips"] if c["you"]), None); r["mine"] = r["you"]["mark"] if r["you"] else ""; r["chips"] = [c for c in r["chips"] if not c["you"]]
    return out

# Your mark for a quest and then every partner's: "ok" for a tick
def marks(row): return [row["mine"]] + [c["mark"] for c in row["chips"]]
