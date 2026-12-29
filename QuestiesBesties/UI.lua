-- QuestiesBesties UI: one tabbed window (Catch-up / Path / Sync), Compare, Options, the small pop-ups,
-- export/import box, minimap button.
local _, S = ...
local msg = S.msg

local KIND_COLOR = { turnin = { .49, .89, .64 }, pickup = { S.AR, S.AG, S.AB }, deliver = { .49, .89, .64 }, ["do"] = { .95, .77, .42 },
                     none = { .76, .66, 1 }, done = { .49, .89, .64 } }
local BD = BackdropTemplateMixin and "BackdropTemplate" or nil

-- A panel inside a window. flat: a plain one-pixel box (pills, tiny chips)
local function Box(parent, name, flat)
    local frame = CreateFrame("Frame", name, parent, BD)

    S.SkinBox(frame, flat)

    return frame
end

-- Lets a window be dragged, and remembers where it was put
local function Movable(frame, name)
    frame:SetMovable(true); frame:EnableMouse(true); frame:SetClampedToScreen(true); frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) if not S.Opt("lock", false) then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()

        local p, _, rp, x, y = self:GetPoint()

        QuestiesBestiesDB.pos = QuestiesBestiesDB.pos or {}; QuestiesBestiesDB.pos[name] = { p, rp, x, y }
    end)

    -- Puts the window back where it was last dragged to
    frame.Restore = function(self)
        local p = QuestiesBestiesDB.pos and QuestiesBestiesDB.pos[name]

        if p then self:ClearAllPoints(); self:SetPoint(p[1], UIParent, p[2], p[3], p[4]) end
    end
end

-- Window rectangles in UIParent units, for keeping side windows apart.
local function winRect(w)
    local ok, l, b, wd, ht = pcall(w.GetRect, w)

    if not ok or type(l) ~= "number" or type(wd) ~= "number" then return nil end

    local k = (w:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)

    return { l * k, b * k, (l + wd) * k, (b + ht) * k }
end

local function hits(a, b) return a and b and a[1] < b[3] - 2 and a[3] > b[1] + 2 and a[2] < b[4] - 2 and a[4] > b[2] + 2 end

-- Opens a side window next to the main window, or the game's map while our tab is open there, clear of other QuestiesBesties windows
-- (or where you dragged it)
function S.PlaceSide(self)
    local saved = QuestiesBestiesDB.pos and QuestiesBestiesDB.pos[self:GetName() or ""]

    if saved then self:Restore() end

    local m, beside = _G.QuestiesBestiesFrame, 8

    if S.GameMapOpen() and not (m and m:IsShown()) then m, beside = WorldMapFrame, 60 end     -- past its tabs
    if not (m and m ~= self and m:IsShown()) then return end

    local others = {}

    for _, window in ipairs(S.windows or {}) do
        if window ~= self and window:IsShown() and (window == m or window.bestiesSide) then others[#others + 1] = winRect(window) end
    end

    -- Is this spot free of other open windows?
    local function clear(r)
        if not r then return false end

        for _, other in ipairs(others) do if hits(r, other) then return false end end

        return true
    end

    local mine = winRect(self)

    -- a spot you dragged it to is always kept: windows layer properly now, so overlapping is your call
    if saved then return end
    if clear(mine) and not hits(mine, winRect(m)) then return end

    local mr = winRect(m)

    if not (mr and mine) then return end

    local w, h = mine[3] - mine[1], mine[4] - mine[2]
    local sw = UIParent:GetWidth() or 1920
    local k = (self:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)

    -- try left of the main window, then right, then a little lower on either side
    local tries =
    {
        { "TOPRIGHT", "TOPLEFT", -8, 0, mr[1] - 8 - w, mr[4] - h },
        { "TOPLEFT", "TOPRIGHT", beside, 0, mr[3] + beside, mr[4] - h },
        { "TOPRIGHT", "TOPLEFT", -8, -60, mr[1] - 8 - w, mr[4] - 60 - h },
        { "TOPLEFT", "TOPRIGHT", beside, -60, mr[3] + beside, mr[4] - 60 - h },
    }

    local pick

    for _, try in ipairs(tries) do
        local r = { try[5], try[6], try[5] + w, try[6] + h }

        if r[1] >= 0 and r[3] <= sw and clear(r) then pick = try break end
    end

    pick = pick or ((mr[1] > w + 8) and tries[1] or tries[2])

    self:ClearAllPoints()
    self:SetPoint(pick[1], m, pick[2], pick[3] / k, pick[4] / k)
end

-- A QuestiesBesties window: skinned, movable, closes with Escape, follows the size and opacity settings
local function Window(name, w, h, title)
    local frame = CreateFrame("Frame", name, UIParent, BD)

    frame:SetSize(w, h); frame:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    frame:SetFrameStrata("HIGH")   -- above raid frames like Grid, which sit in MEDIUM
    S.SkinWindow(frame, name == "QuestiesBestiesFrame")

    S.windows = S.windows or {}; S.windows[#S.windows + 1] = frame

    frame:SetAlpha(S.Opt("alpha", 1)); frame:SetScale(S.Opt("scale", 1))   -- every window follows Window size and opacity

    -- each window is its own layer: the one you click or open comes to the front, whole. Without this
    -- two windows share frame levels and their pieces draw through each other.
    pcall(frame.SetToplevel, frame, true)

    -- remember the window you last opened or clicked, so pop-ups can open over it
    local function front(self) pcall(self.Raise, self); if self.bestiesSide ~= nil then S.activeWin = self end end

    frame:HookScript("OnShow", front)
    frame:HookScript("OnMouseDown", front)

    -- side windows never sit on top of the main window or each other: each time one opens (or the
    -- main window opens) it keeps its saved spot if that is clear, else moves beside the main window
    if name ~= "QuestiesBestiesSaveFrame" and name ~= "QuestiesBestiesShareAsk" and name ~= "QuestiesBestiesInvite" then
        frame:HookScript("OnShow", function(self)
            if name == "QuestiesBestiesFrame" then
                for _, window in ipairs(S.windows or {}) do if window ~= self and window.bestiesSide and window:IsShown() then pcall(S.PlaceSide, window) end end
            else
                pcall(S.PlaceSide, self)
            end
        end)

        frame.bestiesSide = name ~= "QuestiesBestiesFrame"
    end

    Movable(frame, name)

    S.TitleBar(frame, title)

    frame:Hide()

    -- Escape closes it. The game looks the name up in _G when Escape is pressed, so after a reset rebuilds
    -- the windows the name must point at the new frame, not the old hidden one.
    _G[name] = frame

    local listed = false

    for _, n in ipairs(UISpecialFrames) do if n == name then listed = true break end end

    if not listed then tinsert(UISpecialFrames, name) end

    return frame
end

-- A standard game button
local function Button(parent, text, w)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")

    button:SetSize(w or 60, 21); button:SetText(text); return button
end

-- A dropdown: looks like a field with an arrow (not a red action button), opens a menu of choices.
-- textFn() gives the shown value, itemsFn() the menu items (S.ShowMenu format, use checked = for the current one).
local function Dropdown(parent, w, textFn, itemsFn)
    local button = CreateFrame("Button", nil, parent, BD)

    button:SetSize(w, 22)

    if button.SetBackdrop then button:SetBackdrop(S.BG_FLAT) end

    -- A dropdown's resting look
    local function idle()
        if button.SetBackdropColor then button:SetBackdropColor(.06, .05, .04, .9); button:SetBackdropBorderColor(.5, .42, .26, 1) end
    end

    idle()

    button.text = button:CreateFontString(nil, "OVERLAY", S.FONT); button.text:SetPoint("LEFT", 8, 0); button.text:SetPoint("RIGHT", -24, 0); button.text:SetJustifyH("LEFT"); button.text:SetWordWrap(false)
    button.arrow = button:CreateTexture(nil, "OVERLAY"); button.arrow:SetSize(20, 20); button.arrow:SetPoint("RIGHT", -1, 0)

    if not S.TexOK(button.arrow, "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up") then
        button.arrow:Hide()

        button.arrowText = button:CreateFontString(nil, "OVERLAY", "GameFontNormal"); button.arrowText:SetPoint("RIGHT", -7, 0); button.arrowText:SetText("v")
    end

    button:SetScript("OnEnter", function(self) if self:IsEnabled() and self.SetBackdropBorderColor then self:SetBackdropBorderColor(S.AR, S.AG, S.AB, 1) end end)
    button:SetScript("OnLeave", idle)

    button:SetScript("OnClick", function(self)
        local items = itemsFn() or {}

        if #items > 0 then S.ShowMenu(items, self) end
    end)

    -- Updates the dropdown's text and enabled look
    button.Refresh = function(self)
        self.text:SetText(textFn() or "")

        local enabled = self:IsEnabled()

        if enabled then self.text:SetTextColor(S.TR, S.TG, S.TB) else self.text:SetTextColor(.5, .5, .5) end

        self.arrow:SetDesaturated(not enabled)
    end

    button:Refresh()

    return button
end

S.UI_Dropdown = Dropdown
S.UI_Window, S.UI_Button, S.UI_Box = Window, Button, Box

-- The coloured kind label on a path step (PICK UP, TURN IN...)
local function Pill(parent)
    local box = Box(parent, nil, true)

    if box.SetBackdropColor then box:SetBackdropColor(0, 0, 0, 0); box:SetBackdropBorderColor(0, 0, 0, 0) end   -- nothing shows until Set gives it a kind

    box:SetSize(52, 15)

    box.text = box:CreateFontString(nil, "OVERLAY", "GameFontNormal"); box.text:SetPoint("CENTER")

    -- one small coloured pill: a box with a label, sized to the text
    local function mini(parent)
        local box = Box(parent, nil, true)

        box:SetHeight(15)

        box.text = box:CreateFontString(nil, "OVERLAY", "GameFontNormal"); box.text:SetPoint("CENTER")

        -- Colours one pill and sizes it to its label
        box.Paint = function(self, label, c)
            self:SetBackdropColor(c[1], c[2], c[3], .16); self:SetBackdropBorderColor(c[1], c[2], c[3], .35)
            self.text:SetText(label); self.text:SetTextColor(c[1], c[2], c[3])
            self:SetWidth(math.max(44, self.text:GetStringWidth() + 14))
        end

        return box
    end

    -- Shows a step kind; a pick-up and turn-in together get two pills
    box.Set = function(self, kind)
        if kind == "deliver" then
            -- pick up and turn in, back to back: both pills joined by an arrow (PICK UP > TURN IN)
            if not rawget(self, "a") then
                self.a = mini(self); self.a:SetPoint("LEFT", 0, 0)
                self.arrow = self:CreateFontString(nil, "OVERLAY", "GameFontNormal"); self.arrow:SetPoint("LEFT", self.a, "RIGHT", 3, 0); self.arrow:SetText(">"); self.arrow:SetTextColor(.55, .52, .45)
                self.b = mini(self); self.b:SetPoint("LEFT", self.arrow, "RIGHT", 3, 0)
            end

            self:SetBackdropColor(0, 0, 0, 0); self:SetBackdropBorderColor(0, 0, 0, 0); self.text:Hide()
            self.a:Paint("PICK UP", KIND_COLOR.pickup); self.b:Paint("TURN IN", KIND_COLOR.turnin)
            self.a:Show(); self.b:Show(); self.arrow:Show()
            self:SetWidth(self.a:GetWidth() + 6 + (self.arrow:GetStringWidth() or 6) + self.b:GetWidth())

            return
        end

        if rawget(self, "a") then self.a:Hide(); self.b:Hide(); self.arrow:Hide() end

        self.text:Show()

        local color = KIND_COLOR[kind] or { .8, .8, .8 }

        self:SetBackdropColor(color[1], color[2], color[3], .16); self:SetBackdropBorderColor(color[1], color[2], color[3], .35)
        self.text:SetText((S.KIND_LABEL[kind] or kind):upper()); self.text:SetTextColor(color[1], color[2], color[3])
        self:SetWidth(math.max(rawget(self, "minW") or 44, self.text:GetStringWidth() + 14))
    end

    return box
end

-- Slim scrollbar for the row lists: a track with a draggable thumb. onScroll(newOffset) is called while dragging.
local function MiniScroll(parent, onScroll)
    local frame = CreateFrame("Frame", nil, parent); frame:SetWidth(6)

    frame.track = frame:CreateTexture(nil, "BACKGROUND"); frame.track:SetAllPoints(); frame.track:SetColorTexture(1, 1, 1, .06)
    frame.thumb = CreateFrame("Button", nil, frame); frame.thumb:SetPoint("TOP", 0, 0); frame.thumb:SetWidth(6)
    frame.thumb.tex = frame.thumb:CreateTexture(nil, "ARTWORK"); frame.thumb.tex:SetAllPoints(); frame.thumb.tex:SetColorTexture(S.AR, S.AG, S.AB, .7)

    frame.thumb:SetScript("OnEnter", function(self) self.tex:SetColorTexture(.7, .84, 1, .9) end)
    frame.thumb:SetScript("OnLeave", function(self) if not frame.drag then self.tex:SetColorTexture(S.AR, S.AG, S.AB, .7) end end)
    frame.thumb:SetScript("OnMouseDown", function() frame.drag = true; frame.startY = select(2, GetCursorPosition()) / frame:GetEffectiveScale(); frame.startOff = frame.offset end)
    frame.thumb:SetScript("OnMouseUp", function(self) frame.drag = false; self.tex:SetColorTexture(S.AR, S.AG, S.AB, .7) end)
    frame:SetScript("OnUpdate", function()
        if not frame.drag then return end
        if not IsMouseButtonDown("LeftButton") then frame.drag = false return end

        local y = select(2, GetCursorPosition()) / frame:GetEffectiveScale()
        local range = frame.total - frame.visible

        if range <= 0 then return end

        local px = (frame:GetHeight() - frame.thumb:GetHeight())
        local off = math.floor(frame.startOff + (frame.startY - y) / math.max(1, px) * range + .5)

        off = math.max(0, math.min(range, off))

        if off ~= frame.offset then frame.offset = off; onScroll(off) end
    end)

    -- offset: first visible index (0-based); visible: rows on screen; total: rows overall
    frame.Set = function(self, offset, visible, total)
        self.offset, self.visible, self.total = offset, visible, total

        if total <= visible then self:Hide() return end

        self:Show()

        local height = self:GetHeight()
        local th = math.max(14, height * visible / total)

        self.thumb:SetHeight(th)
        self.thumb:ClearAllPoints(); self.thumb:SetPoint("TOP", 0, -((height - th) * offset / (total - visible)))
    end

    frame:Hide()

    return frame
end

---------------------------------------------------------------------------
-- Main window with tabs
---------------------------------------------------------------------------
local main, tabs, pages, builders = nil, {}, {}, {}
local save, box
local addWin, invWin, offWin   -- Add a partner window, sync invite prompt, offline sync window

-- How high a row in a list is, like in the game's own lists
local ROW = 20

-- In the full view, as many step rows as fit between the card and the bottom buttons (the window can be any size).
local function pathRowsFit(page)
    local top, bottom = page.listArea and page.listArea:GetTop(), page:GetBottom()

    if not (top and bottom) then page.rowGap = ROW; return 12 end

    local room = top - bottom - 26                      -- the button row (22) plus a little air
    local n = math.max(4, math.floor(room / ROW))

    -- spread the rows over the room that's left so there's no dead band above the buttons (up to 3 pixels more)
    page.rowGap = math.max(ROW, math.min(ROW + 3, room / n))

    return n
end

-- The standard window size, the same for every tab; only "Less" on Path collapses it, to SMALL_W wide. It's what the map with
-- its list needs. Dragging the corner makes it bigger or narrower (opts.size): from MIN_W to MAX_W wide, within the screen.
local STD_W, STD_H = 920, 560
local MIN_W, MAX_W, SMALL_W = 380, 1300, 380
local PAGES_TOP = -34   -- where a tab's page starts, under the title row
local SHOW_SMALL = 0     -- "Less" shows only the active step
local current = "catchup"

-- The screen's width and height, in a window's own units: the most it can be
local function screenSize(window)
    local k = (UIParent:GetEffectiveScale() or 1) / (window:GetEffectiveScale() or 1)

    return math.max(MIN_W, math.floor((UIParent:GetWidth() or STD_W) * k)), math.max(STD_H, math.floor((UIParent:GetHeight() or STD_H) * k))
end

-- Gives the window its size: yours, or the height a small view needs. Left alone while you're dragging the corner.
local function fitWindow(small)
    if not main.sizing then
        local size = S.Opt("size", { STD_W, STD_H })
        local most, tallest = screenSize(main)
        local width = math.max(MIN_W, math.min(MAX_W, most, size[1]))

        main.grip:SetShown(not small and not S.Opt("lock", false))

        main:SetWidth(small and math.min(SMALL_W, width) or width)
        main:SetHeight(small or math.max(STD_H, math.min(tallest, size[2])))
    end

    -- Blizzard's tabs run from corner to corner
    local width = main:GetWidth()

    if rawget(main, "Tabs") and main.tabsWidth ~= width then main.tabsWidth = width; S.LayoutTabs(main, main.Tabs) end
end

-- How much taller than standard the window is now
local function extraHeight() return math.max(0, (main:GetHeight() or STD_H) - STD_H) end

local tabOrder = {}   -- key -> index, for Blizzard's bottom tabs

-- A tab's page, built the first time it's needed
local function built(key)
    if builders[key] then local build = builders[key]; builders[key] = nil; build(pages[key]) end

    return pages[key]
end

-- The small view of "Less" on Path: no tabs, the page right under the title. The other tabs always have the full window.
local function setCompact(on)
    if (main.compact or false) == on then return end

    main.compact = on

    -- the top left corner stays where it is
    local left, top = main:GetLeft(), main:GetTop()

    if main:IsShown() and left and top then
        main:ClearAllPoints(); main:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)

        if QuestiesBestiesDB.pos and QuestiesBestiesDB.pos.QuestiesBestiesFrame then QuestiesBestiesDB.pos.QuestiesBestiesFrame = { "TOPLEFT", "BOTTOMLEFT", left, top } end
    end

    for _, tab in pairs(tabs) do tab:SetShown(not on) end

    if main.inset then main.inset:SetPoint("TOPLEFT", 6, on and -30 or PAGES_TOP + 2) end

    local page = pages.path

    page.tlline:SetShown(not on)
    page:ClearAllPoints(); page:SetPoint("TOPLEFT", 12, on and -38 or PAGES_TOP - 4); page:SetPoint("BOTTOMRIGHT", -12, 12)
end

-- Switches the main window to a tab (building it the first time)
function S.UI_Tab(key)
    current = key

    built(key)
    setCompact(key == "path" and not S.Opt("expanded", true))

    for k in pairs(tabs) do
        if pages[k] then if k == key then pages[k]:Show() else pages[k]:Hide() end end
    end

    if main and rawget(main, "Tabs") and tabOrder[key] then S.BlizzSelectTab(main, tabOrder[key]) end

    S.UI_Update()

    if S.GuideTab then S.Safe("tips", S.GuideTab, key) end
end

-- You walked into a new zone: the Catch-up tab and its list on the map follow, unless you picked a zone yourself.
function S.UI_ZoneChanged()
    local page = pages.catchup

    if page and not page.manual then page.follow = true; if (current == "catchup" or current == "map") and main and main:IsShown() then S.UI_Update() end end
end

-- For the tour and tips (Guide.lua): the main window, a tab's page, the tab showing now.
function S.UI_Main() return main end
function S.UI_Page(key) return pages[key] end
function S.UI_CurrentTab() return current end

-- The Path tab: what you're following, the next-step card, the step list
local function BuildPath(page)
    page.follow = page:CreateFontString(nil, "OVERLAY", S.FONT); page.follow:SetPoint("TOPLEFT", S.BESIDE_PORTRAIT, -2); page.follow:SetPoint("RIGHT", -4, 0); page.follow:SetTextColor(.56, .6, .7)

    page.follow:SetJustifyH("LEFT"); page.follow:SetWordWrap(false)

    local card = Box(page); card:SetPoint("TOPLEFT", 0, -20); card:SetPoint("TOPRIGHT", 0, -20); card:SetHeight(58)

    card:SetBackdropColor(.17, .21, .32, 1); card:SetBackdropBorderColor(.35, .5, .84, 1)

    card.accent = card:CreateTexture(nil, "ARTWORK"); card.accent:SetPoint("TOPLEFT", 1, -1); card.accent:SetPoint("BOTTOMLEFT", 1, 1); card.accent:SetWidth(3); card.accent:SetColorTexture(S.AR, S.AG, S.AB, 1)
    card.pill = Pill(card); card.pill:SetPoint("TOPLEFT", 12, -9)

    -- Done sits on the card (it acts on this step); Undo lives on the bottom row
    card.done = Button(card, "Done", 54); card.done:SetPoint("BOTTOMRIGHT", -8, 6)

    card.done:SetScript("OnClick", function() QuestiesBestiesDB.manual[S.CurrentIndex()] = true; S.Recalc(false) end)
    card.done:HookScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText("Mark this step done"); GameTooltip:AddLine("For steps the add-on can't see finish. Undo puts it back.", 1, 1, 1, true); GameTooltip:Show() end)
    card.done:HookScript("OnLeave", function() GameTooltip:Hide() end)

    card.way = card:CreateFontString(nil, "OVERLAY", S.FONT); card.way:SetPoint("RIGHT", card, "RIGHT", -10, 0); card.way:SetPoint("TOP", card.pill, "TOP", 0, -1); card.way:SetTextColor(.72, .8, .96)
    card.q = card:CreateFontString(nil, "OVERLAY", "GameFontNormal"); card.q:SetPoint("LEFT", card.pill, "RIGHT", 8, 0); card.q:SetPoint("RIGHT", card.way, "LEFT", -8, 0); card.q:SetTextColor(S.TR, S.TG, S.TB); card.q:SetJustifyH("LEFT"); card.q:SetWordWrap(false)
    card.npc = card:CreateFontString(nil, "OVERLAY", S.FONT); card.npc:SetPoint("TOPLEFT", card.pill, "BOTTOMLEFT", 0, -7); card.npc:SetPoint("RIGHT", card.done, "LEFT", -8, 0); card.npc:SetJustifyH("LEFT"); card.npc:SetTextColor(.72, .76, .85); card.npc:SetWordWrap(false)

    -- the quest's name on the card opens its details
    card.qBtn = CreateFrame("Button", nil, card); card.qBtn:SetAllPoints(card.q)
    card.qBtn.hl = card.qBtn:CreateTexture(nil, "HIGHLIGHT"); card.qBtn.hl:SetAllPoints(); card.qBtn.hl:SetColorTexture(S.AR, S.AG, S.AB, .12)

    card.qBtn:SetScript("OnClick", function() local step = S.steps[S.CurrentIndex()]; if step and step.qid then S.UI_QuestDetails(step.qid) end end)

    page.card = card

    page.prog = page:CreateTexture(nil, "ARTWORK"); page.prog:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -6); page.prog:SetHeight(2); page.prog:SetColorTexture(S.AR, S.AG, S.AB, 1); page.prog:SetWidth(1)

    local progbg = page:CreateTexture(nil, "BACKGROUND"); progbg:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -6); progbg:SetPoint("TOPRIGHT", card, "BOTTOMRIGHT", 0, -6); progbg:SetHeight(3); progbg:SetColorTexture(.2, .23, .3)

    page.rows = {}

    -- wheel over the list scrolls through the whole path (done steps above, upcoming below)
    page.listArea = CreateFrame("Frame", nil, page); page.listArea:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -14); page.listArea:SetPoint("RIGHT", page, "RIGHT", 0, 0); page.listArea:SetHeight(ROW)

    page.listArea:EnableMouseWheel(true)

    page.sb = MiniScroll(page, function(off) page.top = off + 1; page.scrolled = true; S.UI_Update() end)

    page.sb:SetPoint("TOPRIGHT", page.listArea, "TOPRIGHT", 0, 0); page.sb:SetPoint("BOTTOMRIGHT", page.listArea, "BOTTOMRIGHT", 0, 0)
    page.listArea:SetScript("OnMouseWheel", function(_, delta)
        local maxRows = S.Opt("expanded", true) and pathRowsFit(page) or SHOW_SMALL

        if maxRows == 0 then return end

        local i = S.CurrentIndex()

        page.top = (page.top or (i + 1)) - delta * 3
        page.top = math.max(1, math.min(page.top, math.max(1, #S.steps - maxRows + 1)))
        page.scrolled = true

        S.UI_Update()
    end)

    -- A step row, made when first needed
    page.Row = function(i)
        if page.rows[i] then return page.rows[i] end

        local frame = CreateFrame("Frame", nil, page); frame:SetHeight(ROW - 1)

        frame:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 14, -16 - (i - 1) * (page.lastGap or ROW)); frame:SetPoint("RIGHT", page, "RIGHT", -12, 0)

        frame.dotl = frame:CreateTexture(nil, "ARTWORK"); frame.dotl:SetSize(7, 7); frame.dotl:SetPoint("LEFT", -12, 0); frame.dotl:SetTexture("Interface\\Buttons\\WHITE8x8"); frame.dotl:SetVertexColor(.33, .38, .5, 1)
        frame.pill = Pill(frame); frame.pill:SetPoint("LEFT", 0, 0); frame.pill:SetScale(.85); frame.pill.minW = 62   -- PICK UP, TURN IN and DO, all one width
        frame.text = frame:CreateFontString(nil, "OVERLAY", S.FONT); frame.text:SetPoint("LEFT", frame.pill, "RIGHT", 8, 0); frame.text:SetPoint("RIGHT", frame, "RIGHT", -40, 0); frame.text:SetTextColor(.84, .86, .92); frame.text:SetWordWrap(false); frame.text:SetJustifyH("LEFT")   -- fills whatever the pill leaves (the joined PICK UP > TURN IN pill is wider)
        frame.time = frame:CreateFontString(nil, "OVERLAY", S.FONT); frame.time:SetPoint("RIGHT", -4, 0); frame.time:SetTextColor(.42, .46, .55)

        frame:EnableMouse(true)

        frame.hl = frame:CreateTexture(nil, "BACKGROUND"); frame.hl:SetAllPoints(); frame.hl:SetColorTexture(1, 1, 1, .06); frame.hl:Hide()
        frame.cur = frame:CreateTexture(nil, "BACKGROUND"); frame.cur:SetAllPoints(); frame.cur:SetColorTexture(S.AR, S.AG, S.AB, .14); frame.cur:Hide()

        frame:SetScript("OnEnter", function(self)
            self.hl:Show()

            if self.step then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(S.StepLabel(self.step))

                if self.done then GameTooltip:AddLine("Click: go back to this step (un-checks it and everything after).  Right-click: arrow here.", .5, .8, 1, true)
                elseif self.isCurrent then GameTooltip:AddLine("This is the current step.", .5, .8, 1, true)
                else GameTooltip:AddLine("Click: jump here (skips the steps before it).  Right-click: point the arrow here for a moment.", .5, .8, 1, true) end
                if self.step.qid then GameTooltip:AddLine("Shift-click: quest details.", .5, .8, 1, true) end

                GameTooltip:Show()
            end
        end)

        frame:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
        frame:SetScript("OnMouseUp", function(self, btn)
            if not self.step then return end
            if IsShiftKeyDown and IsShiftKeyDown() and self.step.qid then S.UI_QuestDetails(self.step.qid) return end
            if btn == "RightButton" then if self.step.x then S.SetWaypoint(self.step) end return end

            local target

            for k, step in ipairs(S.steps) do if step == self.step then target = k end end

            if not target then return end

            page.scrolled = false; page.top = nil

            if self.done then
                -- go back: forget check-offs from here on
                for k = target, #S.steps do QuestiesBestiesDB.manual[k] = nil end

                S.lastJump = nil

                S.Recalc(false)

                if S.CurrentIndex() ~= target then
                    msg("Step " .. target .. " is already complete in your quest log, so it stays done. Arrow set there for now.")

                    if self.step.x then S.SetWaypoint(self.step) end
                else msg("Back to step " .. target .. ".") end
                return
            end

            if self.isCurrent then return end

            -- jump: everything before this step counts as done
            S.lastJump = {}

            for k = 1, target - 1 do if not QuestiesBestiesDB.manual[k] and not S.StepSatisfied(S.steps[k]) then QuestiesBestiesDB.manual[k] = true; S.lastJump[#S.lastJump + 1] = k end end

            S.Recalc(false); msg("Jumped to step " .. target .. ". Undo puts the skipped steps back.")
        end)

        page.rows[i] = frame

        return frame
    end

    local line = page:CreateTexture(nil, "BACKGROUND"); line:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 6, -12); line:SetWidth(2); line:SetHeight(18); line:SetColorTexture(.25, .3, .42)

    page.tlline = line

    page.b1 = card.done   -- Done lives on the card now

    -- Auto arrow first, where Done and Undo used to be: the arrow follows each next step by itself
    page.auto = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate"); page.auto:SetSize(22, 22); page.auto:SetPoint("BOTTOMLEFT", -2, 0)
    page.auto.text = page.auto:CreateFontString(nil, "OVERLAY", S.FONT); page.auto.text:SetPoint("LEFT", page.auto, "RIGHT", 1, 0); page.auto.text:SetText("Auto arrow"); page.auto.text:SetTextColor(.84, .86, .92)

    page.auto.text:SetWidth(70); page.auto.text:SetJustifyH("LEFT"); page.auto.text:SetWordWrap(false)
    page.auto:SetScript("OnClick", function(self)
        QuestiesBestiesDB.path = self:GetChecked() and true or false

        if QuestiesBestiesDB.path then local step = S.steps[S.CurrentIndex()]; if step then S.SetWaypoint(step) end else S.ClearWaypoint() end

        S.Recalc(false)
    end)

    page.auto:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Auto arrow"); GameTooltip:AddLine("On: the arrow moves to each next step by itself. Off: no arrow; click the /way on the card to place one when you want it.", 1, 1, 1, true); GameTooltip:Show() end)
    page.auto:SetScript("OnLeave", function() GameTooltip:Hide() end)

    page.undo = Button(page, "Undo", 46); page.undo:SetPoint("BOTTOMLEFT", 94, 0)

    page.undo:SetScript("OnClick", function() SlashCmdList.QUESTIESBESTIES("undo") end)

    page.b2 = page.undo
    page.clear = Button(page, "Clear", 46); page.clear:SetPoint("LEFT", page.undo, "RIGHT", 4, 0)

    -- the /way on the card is a button too: one click puts the arrow on this step
    card.wayBtn = CreateFrame("Button", nil, card); card.wayBtn:SetAllPoints(card.way)

    card.wayBtn:SetScript("OnClick", function() local step = S.steps[S.CurrentIndex()]; if step and step.x then S.SetWaypoint(step); msg("Arrow set: " .. S.StepLabel(step)) end end)
    card.wayBtn:SetScript("OnEnter", function(self) card.way:SetTextColor(1, .93, .45); GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Click to put the arrow here"); GameTooltip:Show() end)
    card.wayBtn:SetScript("OnLeave", function() card.way:SetTextColor(.72, .8, .96); GameTooltip:Hide() end)
    page.clear:SetScript("OnClick", function()
        S.UI_Confirm("Clear the path?", "Stops " .. (S.catchupLabel or "this path") .. " and removes the arrow. You can start it again on the Catch-up tab.", "Clear",
            function() S.StopFollowing(); msg("Path cleared."); S.UI_Update() end)
    end)

    page.b3 = Button(page, "Map", 42); page.b3:SetPoint("BOTTOMRIGHT", 0, 0)

    page.b3:SetScript("OnClick", function() S.UI_ShowMap({ what = "path" }) end)

    page.more = Button(page, "More", 44); page.more:SetPoint("RIGHT", page.b3, "LEFT", -4, 0)
    page.scrollHint = page:CreateFontString(nil, "OVERLAY", S.FONT); page.scrollHint:SetPoint("BOTTOM", page.undo, "TOP", 0, 6); page.scrollHint:SetPoint("LEFT", 0, 0); page.scrollHint:SetJustifyH("LEFT"); page.scrollHint:SetTextColor(.42, .46, .55)

    page.more:SetScript("OnClick", function() QuestiesBestiesDB.opts.expanded = not S.Opt("expanded", true); S.UI_Update() end)

    page.empty = page:CreateFontString(nil, "OVERLAY", S.FONT); page.empty:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -16); page.empty:SetWidth(330); page.empty:SetJustifyH("LEFT"); page.empty:SetTextColor(.56, .6, .7)
end

-- The Compare tab: what differs between your log and a partner's
local function BuildCompare(page)
    local sf = CreateFrame("ScrollFrame", "QuestiesBestiesDiffScroll", page, "UIPanelScrollFrameTemplate")

    sf:SetPoint("TOPLEFT", 0, -28); sf:SetPoint("BOTTOMRIGHT", -22, 28)

    page.who = page:CreateFontString(nil, "OVERLAY", "GameFontNormal"); page.who:SetPoint("TOPLEFT", 4, -4); page.who:SetTextColor(.9, .92, 1)

    local content = CreateFrame("Frame", nil, sf); content:SetSize(300, 10); sf:SetScrollChild(content)

    page.content = content; page.lines = {}

    local button = Button(page, "Ask for update", 100); button:SetPoint("BOTTOMLEFT", 0, 0)

    button:SetScript("OnClick", function() S.RequestPartner(); S.Broadcast(true, true); msg("Asked your partners for a fresh snapshot.") end)

    local b2 = Button(page, "Export log", 76); b2:SetPoint("LEFT", button, "RIGHT", 4, 0)

    b2:SetScript("OnClick", function() S.UI_ShowExport() end)

    local b4 = Button(page, "Import", 54); b4:SetPoint("LEFT", b2, "RIGHT", 4, 0)

    b4:SetScript("OnClick", function() S.UI_ShowImport() end)

    local b3 = Button(page, "Everyone", 70); b3:SetPoint("LEFT", b4, "RIGHT", 4, 0)

    b3:SetScript("OnClick", function() S.UI_Everyone() end)

    -- who to compare against
    page.pick = Dropdown(page, 120, function() return S.partner and S.PartnerLabel(S.partner.name or "?") or "nobody yet" end, function()
        local items = {}

        for _, partner in ipairs(S.Partners()) do
            if S.snaps[partner.name] then items[#items + 1] = { text = S.PartnerLabel(partner.name), checked = S.partner and S.partner.name == partner.name, func = function() S.SelectPartner(partner.name); S.UI_Update() end } end
        end

        if #items == 0 then items[1] = { text = "Nobody synced yet", disabled = true } end

        return items
    end)

    page.pick:SetPoint("TOPRIGHT", 0, 0)
    page.who:SetPoint("RIGHT", page.pick, "LEFT", -8, 0); page.who:SetJustifyH("LEFT"); page.who:SetWordWrap(false)
end

-- A checkbox tied to an option
local function Check(parent, label, key, default, y, onchange, get)
    local checkbox = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")

    checkbox:SetPoint("TOPLEFT", 0, y); checkbox:SetSize(24, 24)

    checkbox.text = checkbox:CreateFontString(nil, "OVERLAY", S.FONT); checkbox.text:SetPoint("LEFT", checkbox, "RIGHT", 2, 0); checkbox.text:SetText(label); checkbox.text:SetTextColor(.84, .86, .92)

    -- Reads the value again: something else (a /qb command, the "hide" on Catch-up's Not available heading) may have changed it
    checkbox.Sync = function()
        local on = S.Opt(key, default)

        if get then on = get() end

        checkbox:SetChecked(on)
    end

    checkbox.Sync()
    checkbox:SetScript("OnClick", function(self) QuestiesBestiesDB.opts[key] = self:GetChecked() and true or false; if onchange then onchange() end end)

    return checkbox
end

-- "5 minutes ago", "3 days ago"
local function ago(t)
    if not t then return "never" end

    local d = time() - t

    if d < 60 then return d .. "s ago" elseif d < 3600 then return math.floor(d / 60) .. " min ago" else return math.floor(d / 3600) .. "h " .. math.floor(d % 3600 / 60) .. "m ago" end
end

-- "5m", "3d"
local function agoShort(t)
    if not t then return nil end

    local d = time() - t

    if d < 60 then return "just now" elseif d < 3600 then return math.floor(d / 60) .. "m ago" elseif d < 86400 then return math.floor(d / 3600) .. "h ago" else return math.floor(d / 86400) .. "d ago" end
end

-- Colour for a partner's face and name: their profile colour, else their class colour, else grey.
local function partnerRGB(name)
    local prof = S.profiles and S.profiles[name]

    if prof and prof.color then return S.ColorRGB(prof.color) end

    local classToken = S.PartnerClass and S.PartnerClass(name)
    local c = classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken]

    if c then return c.r, c.g, c.b end

    return .6, .64, .74
end

---------------------------------------------------------------------------
-- Your profile: how you look to partners. Opened from the "You" row on the Sync page.
---------------------------------------------------------------------------
local profWin

-- The Your profile window: display name, colour, face
local function buildProfile()
    profWin = Window("QuestiesBestiesProfile", 340, 274, "Your profile")

    local page = CreateFrame("Frame", nil, profWin); page:SetPoint("TOPLEFT", 12, -38); page:SetPoint("BOTTOMRIGHT", -12, 12)
    local inset = S.Inset(profWin); if inset then inset:SetPoint("TOPLEFT", 6, -30); inset:SetPoint("BOTTOMRIGHT", -6, 6); page:SetFrameLevel(inset:GetFrameLevel() + 2) end
    local ui = profWin
    local y = 0

    -- Profile: how you appear on everyone's map
    local prof = S.Profile()
    local pt = page:CreateFontString(nil, "OVERLAY", S.FONT); pt:SetPoint("TOPLEFT", 2, y); pt:SetWidth(310); pt:SetJustifyH("LEFT"); pt:SetTextColor(.6, .64, .74)

    pt:SetText("How you look to your partners: your name in their Sync list and status lines, and your face and colour on their map.")

    y = y - math.max(28, math.ceil(pt:GetStringHeight() or 28)) - 8

    -- preview + name
    ui.preview = CreateFrame("Frame", nil, page); ui.preview:SetSize(30, 30); ui.preview:SetPoint("TOPLEFT", 6, y)
    ui.preview.edge = ui.preview:CreateTexture(nil, "BORDER"); ui.preview.edge:SetPoint("TOPLEFT", -2, 2); ui.preview.edge:SetPoint("BOTTOMRIGHT", 2, -2)
    ui.preview.back = ui.preview:CreateTexture(nil, "BORDER", nil, 1); ui.preview.back:SetAllPoints(); ui.preview.back:SetColorTexture(.05, .05, .08, 1)
    ui.preview.face = ui.preview:CreateTexture(nil, "ARTWORK"); ui.preview.face:SetPoint("TOPLEFT", 1, -1); ui.preview.face:SetPoint("BOTTOMRIGHT", -1, 1)

    local nl = page:CreateFontString(nil, "OVERLAY", S.FONT); nl:SetPoint("LEFT", ui.preview, "RIGHT", 12, 6); nl:SetText("Display name"); nl:SetTextColor(.84, .86, .92)

    ui.nameBox = CreateFrame("EditBox", nil, page, "InputBoxTemplate"); ui.nameBox:SetSize(150, 20); ui.nameBox:SetPoint("TOPLEFT", nl, "BOTTOMLEFT", 6, -2); ui.nameBox:SetAutoFocus(false); ui.nameBox:SetMaxLetters(16)

    ui.nameBox:SetText(prof.name or "")

    local function saveName() local v = ui.nameBox:GetText(); if v == "" then v = S.MyName() end; S.Profile().name = v; ui.nameBox:ClearFocus(); S.SendProfile(); S.UI_Update() end

    ui.nameBox:SetScript("OnEnterPressed", saveName); ui.nameBox:SetScript("OnEditFocusLost", saveName); ui.nameBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    y = y - 40

    -- back to the game's picture of your character, after picking a drawn one below
    ui.own = Button(page, "My character", 100); ui.own:SetPoint("RIGHT", page, "TOPRIGHT", 0, y + 25)

    ui.own:SetScript("OnClick", function() local profile = S.Profile(); profile.picked, profile.race, profile.female = nil, nil, nil; S.SendProfile(); S.UI_Update() end)
    ui.own:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine("Show your real character", 1, 1, 1)
        GameTooltip:AddLine("As you look now, helm and all. Partners see it once you've been in their group, or they targeted you.", .56, .6, .7, true)
        GameTooltip:Show()
    end)

    ui.own:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- races: male faces on the first row, female on the second
    ui.raceBtns = {}

    for row, female in ipairs({ false, true }) do
        for i, race in ipairs(S.RACES) do
            local button = CreateFrame("Button", nil, page); button:SetSize(28, 28); button:SetPoint("TOPLEFT", 6 + (i - 1) * 34, y - (row - 1) * 34)

            button.sel = button:CreateTexture(nil, "BACKGROUND"); button.sel:SetPoint("TOPLEFT", -2, 2); button.sel:SetPoint("BOTTOMRIGHT", 2, -2); button.sel:SetColorTexture(S.AR, S.AG, S.AB, 1)
            button.back = button:CreateTexture(nil, "BORDER"); button.back:SetAllPoints(); button.back:SetColorTexture(.05, .05, .08, 1)
            button.face = button:CreateTexture(nil, "ARTWORK"); button.face:SetPoint("TOPLEFT", 1, -1); button.face:SetPoint("BOTTOMRIGHT", -1, 1); S.SetFace(button.face, race, female)
            button.race, button.female = race, female

            button:SetScript("OnClick", function() local profile = S.Profile(); profile.race = race; profile.female = female or nil; profile.picked = true; S.SendProfile(); S.UI_Update() end)
            button:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(S.RACE_NAME[race] .. (female and " (female)" or " (male)")); GameTooltip:Show() end)
            button:SetScript("OnLeave", function() GameTooltip:Hide() end)

            ui.raceBtns[#ui.raceBtns + 1] = button
        end
    end

    y = y - 68

    -- colours
    ui.colorBtns = {}

    for i, c in ipairs(S.COLORS) do
        local button = CreateFrame("Button", nil, page); button:SetSize(22, 18); button:SetPoint("TOPLEFT", 6 + (i - 1) * 30, y)

        button.sel = button:CreateTexture(nil, "BACKGROUND"); button.sel:SetPoint("TOPLEFT", -2, 2); button.sel:SetPoint("BOTTOMRIGHT", 2, -2); button.sel:SetColorTexture(1, 1, 1, 1)
        button.sw = button:CreateTexture(nil, "ARTWORK"); button.sw:SetAllPoints(); button.sw:SetColorTexture(c.rgb[1], c.rgb[2], c.rgb[3], 1)
        button.key = c.key

        button:SetScript("OnClick", function() S.Profile().color = c.key; S.SendProfile(); S.UI_Update() end)
        button:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(c.name); GameTooltip:Show() end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)

        ui.colorBtns[i] = button
    end

    y = y - 30

    local done = Button(page, "Done", 70); done:SetPoint("BOTTOMRIGHT", 0, 0); local win = profWin; done:SetScript("OnClick", function() win:Hide() end)

    profWin:HookScript("OnShow", function() S.UI_Update() end)
    profWin:SetScale(S.Opt("scale", 1))
end

-- Opens Your profile
function S.UI_Profile()
    if not profWin then buildProfile() end

    profWin:Show(); S.UI_Update()
end

-- Shows the current profile choices in the window
local function refreshProfile()
    if not (profWin and profWin:IsShown()) then return end

    local page = profWin
    local prof = S.Profile()
    local r, g, b = S.ColorRGB(prof.color)

    for _, bt in ipairs(page.raceBtns) do bt.sel:SetShown(prof.picked and bt.race == prof.race and bt.female == (prof.female and true or false) or false); bt.face:SetVertexColor(r, g, b) end
    for _, bt in ipairs(page.colorBtns) do bt.sel:SetShown(bt.key == prof.color) end

    if S.MyFace(page.preview.face) then page.preview.face:SetVertexColor(1, 1, 1) else page.preview.face:SetVertexColor(r, g, b) end

    page.own:SetShown(prof.picked or false); page.preview.edge:SetColorTexture(r, g, b, 1)

    if not page.nameBox:HasFocus() then page.nameBox:SetText(prof.name or "") end
end

-- Status light, Blizzard's friends-list icons: green online, grey offline, yellow "can't tell".
-- Falls back to a small flat dot if those files aren't on this client.
local STATUS = { online = { "Interface\\FriendsFrame\\StatusIcon-Online", .35, .8, .45 }, offline = { "Interface\\FriendsFrame\\StatusIcon-Offline", .45, .45, .48 },
                 unknown = { "Interface\\FriendsFrame\\StatusIcon-Away", .9, .75, .3 } }
-- Sets an online / offline status icon
local function SetStatus(tex, state)
    local d = STATUS[state] or STATUS.offline

    if S.TexOK(tex, d[1]) then tex:SetVertexColor(1, 1, 1, 1); tex:SetTexCoord(0, 1, 0, 1)
    else tex:SetTexture("Interface\\COMMON\\Indicator-Gray"); tex:SetVertexColor(d[2], d[3], d[4], .9) end
end

-- The Sync tab: you, your partners, the last sync
local function BuildSync(page)
    local y = -18     -- under the portrait

    -- status card
    local card = Box(page); card:SetPoint("TOPLEFT", 0, y); card:SetPoint("TOPRIGHT", 0, y); card:SetHeight(50)

    card:SetBackdropColor(1, 1, 1, .04); card:SetBackdropBorderColor(.23, .27, .37, 1)

    card.dot = card:CreateTexture(nil, "ARTWORK"); card.dot:SetSize(14, 14); card.dot:SetPoint("TOPLEFT", 10, -9); SetStatus(card.dot, "offline")
    card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal"); card.title:SetPoint("LEFT", card.dot, "RIGHT", 6, 0); card.title:SetTextColor(S.TR, S.TG, S.TB)
    card.refresh = Button(card, "Refresh", 64); card.refresh:SetPoint("TOPRIGHT", -8, -7)

    card.refresh:SetScript("OnClick", function() S.RefreshPartners() end)
    card.refresh:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine("Refresh", 1, 1, 1)
        GameTooltip:AddLine("Checks who's online and pings your partners. Their answers update this page.", .7, .74, .84, true)

        if S.lastRefresh then GameTooltip:AddLine("Last refresh: " .. date("%I:%M:%S %p", S.lastRefresh), .56, .6, .7) end

        GameTooltip:Show()
    end)

    card.refresh:SetScript("OnLeave", function() GameTooltip:Hide() end)

    card.sub = card:CreateFontString(nil, "OVERLAY", S.FONT); card.sub:SetPoint("TOPLEFT", 10, -30); card.sub:SetPoint("RIGHT", -8, 0); card.sub:SetJustifyH("LEFT"); card.sub:SetTextColor(.7, .74, .84); card.sub:SetWordWrap(false)
    page.card = card
    y = y - 56

    -- you: how you look to partners (no sync box or eye: you can't sync with yourself)
    local me = Box(page); me:SetPoint("TOPLEFT", 0, y); me:SetPoint("RIGHT", 0, 0); me:SetHeight(36)

    me:SetBackdropColor(1, 1, 1, .03); me:SetBackdropBorderColor(.23, .27, .37, 1)

    me.youTag = me:CreateFontString(nil, "OVERLAY", "GameFontNormal"); me.youTag:SetPoint("LEFT", 10, 0); me.youTag:SetText("You"); me.youTag:SetTextColor(S.LabelColor())
    me.faceBack = me:CreateTexture(nil, "BORDER"); me.faceBack:SetSize(20, 20); me.faceBack:SetPoint("LEFT", 52, 0); me.faceBack:SetColorTexture(.05, .05, .08, 1)
    me.faceEdge = me:CreateTexture(nil, "BACKGROUND", nil, 2); me.faceEdge:SetPoint("TOPLEFT", me.faceBack, -1, 1); me.faceEdge:SetPoint("BOTTOMRIGHT", me.faceBack, 1, -1)
    me.face = me:CreateTexture(nil, "ARTWORK"); me.face:SetPoint("TOPLEFT", me.faceBack, 1, -1); me.face:SetPoint("BOTTOMRIGHT", me.faceBack, -1, 1)
    me.name = me:CreateFontString(nil, "OVERLAY", S.FONT); me.name:SetPoint("TOPLEFT", 80, -4); me.name:SetPoint("RIGHT", -60, 0); me.name:SetJustifyH("LEFT"); me.name:SetWordWrap(false)
    me.st = me:CreateFontString(nil, "OVERLAY", S.FONT); me.st:SetPoint("TOPLEFT", 80, -19); me.st:SetPoint("RIGHT", -60, 0); me.st:SetJustifyH("LEFT"); me.st:SetTextColor(.6, .64, .74); me.st:SetWordWrap(false)
    me.edit = Button(me, "Edit", 48); me.edit:SetPoint("RIGHT", -6, 0); me.edit:SetScript("OnClick", function() S.UI_Profile() end)

    me:EnableMouse(true)
    me:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine("How partners see you", 1, 1, 1)
        GameTooltip:AddLine("Your name in their Sync list and status lines, and your face and colour on their map. Edit to change it.", .7, .74, .84, true)
        GameTooltip:Show()
    end)

    me:SetScript("OnLeave", function() GameTooltip:Hide() end)

    page.me = me
    y = y - 42

    -- partners header with the Add button on the right
    -- two lines: "Partners 2/10", then the hint under it
    local pl = page:CreateFontString(nil, "OVERLAY", S.FONT); pl:SetPoint("TOPLEFT", 4, y + 1); pl:SetTextColor(.84, .86, .92)

    pl:SetText("Partners")

    page.plabel = pl
    page.add = Button(page, "+ Add", 58); page.add:SetPoint("TOPRIGHT", 0, y - 1)

    pl:SetPoint("RIGHT", page.add, "LEFT", -6, 0); pl:SetJustifyH("LEFT"); pl:SetWordWrap(false)   -- never runs under the button

    local ph = page:CreateFontString(nil, "OVERLAY", S.FONT); ph:SetPoint("TOPLEFT", 4, y - 14); ph:SetPoint("RIGHT", page.add, "LEFT", -6, 0)

    ph:SetJustifyH("LEFT"); ph:SetWordWrap(false); ph:SetTextColor(.54, .58, .66)

    -- icons instead of words, so it fits beside + Add
    ph:SetText("|TInterface\\AddOns\\QuestiesBesties\\Media\\star:11:11:0:0:32:32:0:32:0:32:255:209:64|t favourite   |TInterface\\AddOns\\QuestiesBesties\\Media\\eye:11:11|t tooltips   right-click: more")

    page.phint = ph

    page.add:SetScript("OnClick", function() S.UI_AddPartner() end)

    y = y - 30

    -- partners list in a box; four rows show, wheel for the rest
    local ROWH = 34

    page.rows = {}; page.STD_ROWS = 6; page.VISIBLE = page.STD_ROWS; page.ROWH = ROWH; page.offset = 0
    page.listBox = Box(page); page.listBox:SetPoint("TOPLEFT", 0, y); page.listBox:SetPoint("RIGHT", 0, 0); page.listBox:SetHeight(page.VISIBLE * ROWH + 4)

    page.listBox:SetBackdropColor(1, 1, 1, .025); page.listBox:SetBackdropBorderColor(.23, .27, .37, 1)

    page.rowsTop = -2

    page.listBox:EnableMouseWheel(true)
    page.listBox:SetScript("OnMouseWheel", function(_, delta)
        page.offset = math.max(0, math.min(page.offset - delta, #S.Partners() - page.VISIBLE))

        S.UI_Update()
    end)

    page.empty = page.listBox:CreateFontString(nil, "OVERLAY", S.FONT); page.empty:SetPoint("CENTER"); page.empty:SetWidth(300); page.empty:SetTextColor(.5, .55, .65)

    page.empty:SetText("No partners yet. Click + Add and enter a friend's character name.")

    page.sb = MiniScroll(page.listBox, function(off) page.offset = off; S.UI_Update() end)

    page.sb:SetPoint("TOPRIGHT", page.listBox, "TOPRIGHT", -1, -2); page.sb:SetPoint("BOTTOMRIGHT", page.listBox, "BOTTOMRIGHT", -1, 2)

    page.more = page:CreateFontString(nil, "OVERLAY", S.FONT); page.more:SetPoint("TOPRIGHT", page.listBox, "BOTTOMRIGHT", -2, -1); page.more:SetTextColor(.5, .55, .65)   -- under the list, clear of + Add

    -- A partner row, made when first needed
    page.Row = function(i)
        local row = page.rows[i]

        if row then return row end

        row = CreateFrame("Frame", nil, page.listBox); row:SetHeight(ROWH); row:SetPoint("LEFT", 2, 0); row:SetPoint("RIGHT", -8, 0)
        row.sel = row:CreateTexture(nil, "BACKGROUND"); row.sel:SetAllPoints(); row.sel:SetColorTexture(S.AR, S.AG, S.AB, .1); row.sel:Hide()
        row.line = row:CreateTexture(nil, "BACKGROUND", nil, 1); row.line:SetPoint("BOTTOMLEFT", 4, 0); row.line:SetPoint("BOTTOMRIGHT", -4, 0); row.line:SetHeight(1); row.line:SetColorTexture(1, 1, 1, .06)

        -- eye: show in tooltips and the quest log (sync on/off lives in the right-click menu)
        row.eye = CreateFrame("Button", nil, row); row.eye:SetSize(18, 18); row.eye:SetPoint("LEFT", 6, 0)
        row.eye.tex = row.eye:CreateTexture(nil, "ARTWORK"); row.eye.tex:SetAllPoints()

        row.eye:SetScript("OnClick", function()
            if not row.p then return end

            row.p.show = (row.p.show == false) and true or false

            if S.UpdateQuestLogStatus then pcall(S.UpdateQuestLogStatus) end

            S.UI_Update()
        end)

        row.eye:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine("Show in tooltips and the quest log", 1, 1, 1); GameTooltip:AddLine((row.p and S.PartnerShown(row.p)) and "On. Click to hide their status lines." or "Off. Click to show their status lines.", .7, .74, .84, true); GameTooltip:Show() end)
        row.eye:SetScript("OnLeave", function() GameTooltip:Hide() end)

        -- face, softly tinted with their colour, with a thin outline in it
        row.faceBack = row:CreateTexture(nil, "BORDER"); row.faceBack:SetSize(22, 22); row.faceBack:SetPoint("LEFT", 30, 0); row.faceBack:SetColorTexture(.05, .05, .08, 1)
        row.face = row:CreateTexture(nil, "ARTWORK"); row.face:SetPoint("TOPLEFT", row.faceBack, 1, -1); row.face:SetPoint("BOTTOMRIGHT", row.faceBack, -1, 1)
        row.faceEdge = row:CreateTexture(nil, "BACKGROUND", nil, 2); row.faceEdge:SetPoint("TOPLEFT", row.faceBack, -1, 1); row.faceEdge:SetPoint("BOTTOMRIGHT", row.faceBack, 1, -1)

        -- star: favourite (up to 5; favourites sit on top)
        row.star = CreateFrame("Button", nil, row); row.star:SetSize(13, 13); row.star:SetFrameLevel(row:GetFrameLevel() + 3)

        row.star:SetPoint("CENTER", row.faceBack, "TOPLEFT", 1, -1)   -- a small badge on the face's corner

        row.star.tex = row.star:CreateTexture(nil, "ARTWORK"); row.star.tex:SetAllPoints()

        if not S.TexOK(row.star.tex, "Interface\\AddOns\\QuestiesBesties\\Media\\star") then pcall(row.star.tex.SetAtlas, row.star.tex, "PetJournal-FavoritesIcon") end

        row.star:SetScript("OnClick", function()
            if not row.p then return end

            local ok, why = S.ToggleFav(row.p)

            if not ok and why == "noid" then S.msg("Favourites need one live sync with " .. S.PartnerLabel(row.p.name) .. " first.") end

            S.UI_Update()
        end)

        row.star:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")

            local fav = row.p and S.IsFav(row.p)

            GameTooltip:AddLine(fav and "Favourite" or "Add to favourites", 1, 1, 1)

            if not (row.p and S.ValidGUID(row.p.guid)) then GameTooltip:AddLine("Needs one live sync with them first.", .95, .77, .42, true)
            elseif fav then GameTooltip:AddLine("Shown on top. Click to remove.", .7, .74, .84, true)
            elseif #S.Favs() >= S.MAX_FAVS then GameTooltip:AddLine("You can favourite up to " .. S.MAX_FAVS .. " partners.", .95, .77, .42, true)
            else GameTooltip:AddLine("Favourites show on top.", .7, .74, .84, true) end
            GameTooltip:Show()
        end)

        row.star:SetScript("OnLeave", function() GameTooltip:Hide(); row.paintStar() end)

        -- gold when a favourite; otherwise only shown (faint) while the row is under the mouse
        row.paintStar = function()
            local partner = row.p

            if not partner then row.star:Hide() return end

            local hover = row:IsMouseOver()
            local fav = S.IsFav(partner)

            -- a favourite's star sits in front of their name; otherwise it's a faint badge on the face, on hover
            row.star:ClearAllPoints()

            if fav then row.star:SetSize(11, 11); row.star:SetPoint("TOPLEFT", row, "TOPLEFT", 58, -3)
            else row.star:SetSize(13, 13); row.star:SetPoint("CENTER", row.faceBack, "TOPLEFT", 1, -1) end
            if row.name then row.name:SetPoint("TOPLEFT", fav and 72 or 58, -3) end
            if fav then row.star.tex:SetVertexColor(1, .82, .25, 1); row.star:Show()
            elseif hover then
                if S.ValidGUID(partner.guid) then row.star.tex:SetVertexColor(.8, .82, .88, .8) else row.star.tex:SetVertexColor(.5, .5, .55, .4) end

                row.star:Show()
            else row.star:Hide() end
        end

        -- right column: status word on top, sync age (or "Sync disabled") under it
        row.stat = row:CreateFontString(nil, "OVERLAY", S.FONT); row.stat:SetPoint("TOPRIGHT", -4, -3); row.stat:SetJustifyH("RIGHT"); row.stat:SetWordWrap(false)
        row.last = row:CreateFontString(nil, "OVERLAY", S.FONT); row.last:SetPoint("TOPRIGHT", -4, -18); row.last:SetJustifyH("RIGHT"); row.last:SetWordWrap(false)

        -- left column: name, then character · level · version
        -- their version, just left of the status word (amber "Outdated" / red when they can't sync)
        row.ver = row:CreateFontString(nil, "OVERLAY", S.FONT); row.ver:SetPoint("TOPRIGHT", row.stat, "TOPLEFT", -8, 0); row.ver:SetJustifyH("RIGHT"); row.ver:SetWordWrap(false)
        row.name = row:CreateFontString(nil, "OVERLAY", S.FONT); row.name:SetPoint("TOPLEFT", 58, -3); row.name:SetPoint("RIGHT", row.ver, "LEFT", -8, 0); row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
        row.st = row:CreateFontString(nil, "OVERLAY", S.FONT); row.st:SetPoint("TOPLEFT", 58, -18); row.st:SetPoint("RIGHT", row.last, "LEFT", -8, 0); row.st:SetJustifyH("LEFT"); row.st:SetTextColor(.6, .64, .74); row.st:SetWordWrap(false)

        -- click: select; right-click: menu (sync on/off, compare, details...)
        row.hit = CreateFrame("Button", nil, row); row.hit:SetPoint("TOPLEFT", 26, 0); row.hit:SetPoint("BOTTOMRIGHT", 0, 0)

        row.hit:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.hit:SetScript("OnClick", function(_, btn)
            if not row.p then return end
            if btn == "RightButton" then S.UI_PartnerMenu(row.p.name) return end

            page.selected = row.p.name; S.UI_Update()
        end)

        row.hit:SetScript("OnEnter", function(self) row.sel:SetAlpha(.6); row.sel:Show(); row.paintStar(); if row.p then S.UI_PartnerTooltip(self, row.p, row.cantTell) end end)
        row.hit:SetScript("OnLeave", function() row.sel:SetAlpha(1); if page.selected ~= (row.p and row.p.name) then row.sel:Hide() end; GameTooltip:Hide(); row.paintStar() end)

        page.rows[i] = row

        return row
    end

    -- this session, right under the list however tall that is
    local frame = CreateFrame("Frame", nil, page); frame:SetPoint("TOPLEFT", page.listBox, "BOTTOMLEFT", 0, -10); frame:SetPoint("RIGHT", 0, 0); frame:SetHeight(96)

    page.stats = frame
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal"); frame.title:SetPoint("TOPLEFT", 4, 0); frame.title:SetTextColor(.96, .97, 1)

    frame.title:SetText("This session  |cff8a93a8since login or reload|r")

    page.v = {}

    -- One label and value in the This session stats
    local function cell(label, col, row)
        local x = col == 1 and 4 or 196
        local yy = -20 - (row - 1) * 17
        local l = frame:CreateFontString(nil, "OVERLAY", S.FONT); l:SetPoint("TOPLEFT", x, yy); l:SetText(label); l:SetTextColor(S.LabelColor())
        local v = frame:CreateFontString(nil, "OVERLAY", S.FONT); v:SetPoint("TOPLEFT", x + 72, yy); v:SetPoint("RIGHT", frame, col == 1 and "LEFT" or "RIGHT", col == 1 and 190 or -4, 0); v:SetJustifyH("LEFT"); v:SetTextColor(.9, .92, 1); v:SetWordWrap(false)

        return v
    end

    page.v.syncs = cell("Syncs", 1, 1); page.v.changes = cell("Changes", 2, 1)
    page.v.resent = cell("Resent", 1, 2); page.v.msgs = cell("Messages", 2, 2)

    local ll = frame:CreateFontString(nil, "OVERLAY", S.FONT); ll:SetPoint("TOPLEFT", 4, -54); ll:SetText("Last"); ll:SetTextColor(S.LabelColor())

    page.v.last = frame:CreateFontString(nil, "OVERLAY", S.FONT); page.v.last:SetPoint("TOPLEFT", 76, -54); page.v.last:SetPoint("RIGHT", -4, 0); page.v.last:SetJustifyH("LEFT"); page.v.last:SetWordWrap(false)

    page.progBg = frame:CreateTexture(nil, "ARTWORK"); page.progBg:SetPoint("TOPLEFT", page.v.last, "BOTTOMLEFT", 0, -1); page.progBg:SetPoint("RIGHT", -4, 0); page.progBg:SetHeight(2); page.progBg:SetColorTexture(.2, .18, .14, 1); page.progBg:Hide()
    page.prog = frame:CreateTexture(nil, "OVERLAY"); page.prog:SetPoint("TOPLEFT", page.progBg, "TOPLEFT", 0, 0); page.prog:SetHeight(2); page.prog:SetColorTexture(.49, .89, .64, 1); page.prog:Hide()

    -- Sync all at the bottom
    page.syncAll = Button(page, "Sync all", 100); page.syncAll:SetPoint("BOTTOM", 0, 0)   -- same baseline as the other tabs' bottom buttons

    page.syncAll:SetScript("OnClick", function() S.SyncNow() end)
    page.syncAll:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine("Sync all", 1, 1, 1)
        GameTooltip:AddLine("Sends whole quest logs again, both ways, with every partner online. Changes already go out by themselves, so you only need this when something looks wrong.", .7, .74, .84, true)
        GameTooltip:Show()
    end)

    page.syncAll:SetScript("OnLeave", function() GameTooltip:Hide() end)

    page.autoNote = page:CreateFontString(nil, "OVERLAY", S.FONT); page.autoNote:SetPoint("BOTTOMLEFT", 4, 26); page.autoNote:SetPoint("RIGHT", -4, 0); page.autoNote:SetJustifyH("LEFT"); page.autoNote:SetJustifyV("BOTTOM"); page.autoNote:SetTextColor(.5, .55, .65); page.autoNote:SetWordWrap(true)
end

-- Hover card for a partner: every name they go by, plus their addon version.
function S.UI_PartnerTooltip(owner, partner, attention)
    local prof = S.profiles and S.profiles[partner.name]
    local nick = S.Nickname(partner.name)
    local snap = S.snaps[partner.name]

    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(S.PartnerLabel(partner.name), 1, 1, 1)
    GameTooltip:AddDoubleLine("Character", partner.name, .56, .6, .7, .9, .92, 1)

    do
        local online, how = S.PartnerStatus(partner.name)
        local txt = online and (({ addon = "online, add-on answering", group = "online, in your group", friend = "online (friends list)", guild = "online (guild)" })[how] or "online") or (how and "offline" or "can't tell (not a friend or guildmate)")

        GameTooltip:AddDoubleLine("Status", txt, .56, .6, .7, online and .49 or 1, online and .89 or .61, online and .64 or .57)
    end

    GameTooltip:AddDoubleLine("Their chosen name", (prof and prof.name and prof.name ~= "" and prof.name) or "none sent", .56, .6, .7, .9, .92, 1)
    GameTooltip:AddDoubleLine("Your nickname", nick or "none", .56, .6, .7, nick and .54 or .6, nick and .72 or .64, nick and 1 or .74)

    local vs, vwho, ver = S.VersionState(partner.name)
    local vr, vg, vb = .9, .92, 1

    if vs == "nosync" then vr, vg, vb = 1, .61, .57 elseif vs == "older" or vs == "newer" then vr, vg, vb = .95, .77, .42 end

    GameTooltip:AddDoubleLine("Version", (vs == "sterling" and ("Sterling Quest Sync v" .. ver)) or (ver and ("v" .. ver)) or "not known yet", .56, .6, .7, vr, vg, vb)

    if vs == "nosync" then
        GameTooltip:AddLine(S.Mark("bad") .. "Can't sync: update needed. " .. (vwho == "they" and "Their copy is too old to talk to yours (v" .. tostring(S.ADDON_VER) .. "). Have them update in WowUp, or send them your zip." or "Their copy is newer than yours. Update yours in WowUp, or get their zip."), 1, .61, .57, true)
    elseif vs == "older" then
        GameTooltip:AddLine(S.Mark("warn") .. "Outdated: they're on an older version than you (v" .. tostring(S.ADDON_VER) .. "). Sync still works; newer features may not until they update.", .95, .77, .42, true)
    elseif vs == "newer" then
        GameTooltip:AddLine(S.Mark("warn") .. "They're on a newer version than you. Sync still works; update yours to match.", .95, .77, .42, true)
    end

    do
        local ks = S.KeyState(partner.name)

        GameTooltip:AddDoubleLine("Offline sync", ks == "signed" and "ready (keys swapped)" or "needs one live sync", .56, .6, .7, ks == "signed" and .49 or .95, ks == "signed" and .89 or .77, ks == "signed" and .64 or .42)
    end

    if snap and snap.level then GameTooltip:AddDoubleLine("Level", tostring(snap.level), .56, .6, .7, .9, .92, 1) end

    local ls = S.LastSynced(partner.name)

    GameTooltip:AddDoubleLine("Last synced", ls and (agoShort(ls) .. "  (" .. date("%m/%d %I:%M %p", ls) .. ")") or "never", .56, .6, .7, .9, .92, 1)

    if attention then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Can't tell if " .. S.PartnerLabel(partner.name) .. " is online.", .95, .77, .42, true)
        GameTooltip:AddLine("They're not on your in-game friends list, in your guild or in your group, so the game won't say. Add them as a friend in game and the light turns green when they log in. Sync still works if they're online.", .7, .74, .84, true)
    end

    GameTooltip:AddLine("Right-click for sync, compare, details and more.", .42, .46, .55)
    GameTooltip:Show()
end

-- Asks for a nickname for a partner
function S.UI_SetNicknamePrompt(name)
    S.UI_Prompt("Nickname for " .. name, "Only you see this. It replaces their name everywhere in the add-on on your screen. Leave empty to use the name they chose.", S.Nickname(name) or "", "Save",
        function(text) S.SetNickname(name, text); S.UI_Update() end)
end

-- The right-click menu on a partner row
function S.UI_PartnerMenu(name)
    local partner = S.FindPartner(name)
    local label = S.PartnerLabel(name)
    local inGrp = (UnitInParty and UnitInParty(name)) or (UnitInRaid and UnitInRaid(name))
    local menu =
    {
        { text = label .. (label ~= name and ("  |cff8a93a8" .. name .. "|r") or ""), isTitle = true },
        { text = "Sync now", func = function() S.SyncNow(name) end },
        { text = "Offline sync...", func = function() S.UI_Offline(name) end },
        { text = "Compare", disabled = S.snaps[name] == nil, func = function() S.UI_Compare(name) end },
        { text = "Catch up to them", disabled = S.snaps[name] == nil, func = function() S.CatchupPick(name); S.UI_Tab("catchup") end },
        { text = "Quest sharing...", disabled = not inGrp, func = function() if S.UI_ShareWindow then S.UI_ShareWindow(name) end end },
        { text = "Show detailed info", func = function() S.UI_PartnerInfo(name) end },
        { text = "Show in tooltips and log", checked = partner and S.PartnerShown(partner), func = function() if partner then partner.show = (partner.show == false) and true or false; if S.UpdateQuestLogStatus then pcall(S.UpdateQuestLogStatus) end; S.UI_Update() end end },
        { text = "Sync with " .. label, checked = partner and partner.on, func = function() if partner then partner.on = not partner.on; if partner.on and S.PartnerOnline(partner.name) then S.RequestPartner(partner.name); S.ScheduleBroadcast() end; S.UI_Update() end end },
        { text = (partner and S.IsFav(partner)) and "Remove from favourites" or "Add to favourites", disabled = not (partner and S.ValidGUID(partner.guid)) or (not S.IsFav(partner) and #S.Favs() >= S.MAX_FAVS), func = function() if partner then S.ToggleFav(partner) end end },
        { text = "Set nickname...", func = function() S.UI_SetNicknamePrompt(name) end },
        { text = "Clear nickname", disabled = S.Nickname(name) == nil, func = function() S.SetNickname(name, nil); S.UI_Update() end },
        { text = "Remove partner", danger = true, func = function() S.RemovePartner(name, true); S.UI_Update() end },
    }

    S.ShowMenu(menu, "cursor")
end

-- Fills the Sync tab
local function UpdateSync(page)
    local sync = S.sync or {}

    do -- the You row
        local me, prof = page.me, S.Profile()
        local r, g, b = S.ColorRGB(prof.color)

        if S.MyFace(me.face) then me.face:SetVertexColor(1, 1, 1) else me.face:SetVertexColor(.55 + .45 * r, .55 + .45 * g, .55 + .45 * b) end

        me.faceEdge:SetColorTexture(r, g, b, .9)

        local nm = prof.name and prof.name ~= "" and prof.name or S.MyName()

        me.name:SetText(nm); me.name:SetTextColor(.35 + .65 * r, .35 + .65 * g, .35 + .65 * b)
        me.st:SetText(S.MyName() .. " · lvl " .. ((S.MyLevel and S.MyLevel()) or UnitLevel("player") or "?") .. " · v" .. tostring(S.ADDON_VER) .. " · " .. (S.RACE_NAME and S.RACE_NAME[prof.race] or prof.race or ""))
    end

    local partners = S.PartnersSorted()
    local c = page.card
    local online, enabled = 0, 0

    for _, partner in ipairs(partners) do if partner.on then enabled = enabled + 1; if S.PartnerOnline(partner.name) then online = online + 1 end end end

    if #partners == 0 then
        SetStatus(c.dot, "offline"); c.title:SetText("No partners yet")
        c.sub:SetText("Click + Add and enter a friend's character name.")
    elseif online > 0 then
        SetStatus(c.dot, "online"); c.title:SetText(online .. " of " .. enabled .. " online")
        c.sub:SetText(not QuestiesBestiesDB.sync and "Live sync is off. /qb sync turns it on." or "Live sync and auto sync are on.")
    else
        SetStatus(c.dot, "offline"); c.title:SetText("Everyone offline")
        c.sub:SetText(enabled > 0 and "Nothing is sent while they're away." or "All partners are switched off.")
    end

    -- rows: a window of VISIBLE partners starting at page.offset
    for _, row in ipairs(page.rows) do row:Hide() end

    fitWindow()

    local taller = extraHeight()

    page.VISIBLE = math.min(S.MAX_PARTNERS, page.STD_ROWS + math.floor(taller / page.ROWH))

    page.listBox:SetHeight(page.VISIBLE * page.ROWH + 4)

    page.offset = math.max(0, math.min(page.offset or 0, math.max(0, #partners - page.VISIBLE)))

    page.empty:SetShown(#partners == 0)

    local y = page.rowsTop
    local shownRows = 0

    for i = page.offset + 1, math.min(#partners, page.offset + page.VISIBLE) do
        local p = partners[i]

        shownRows = shownRows + 1

        local row = page.Row(shownRows); row.p = p

        row:ClearAllPoints(); row:SetPoint("TOPLEFT", page.listBox, "TOPLEFT", 2, y); row:SetPoint("RIGHT", page.listBox, "RIGHT", -8, 0)

        local shown = S.PartnerShown(p)

        row.eye.tex:SetTexture("Interface\\AddOns\\QuestiesBesties\\Media\\" .. (shown and "eye" or "eye-off"))
        row.eye.tex:SetVertexColor(shown and 1 or .5, shown and 1 or .55, shown and 1 or .65, 1)

        local online, how = S.PartnerStatus(p.name)
        local snap = S.snaps[p.name]
        local cr, cg, cb = partnerRGB(p.name)

        -- face: a soft tint (their colour mixed toward white) so the portrait still reads; dimmed and grey when offline
        S.SetFace(row.face, S.PartnerFace(p.name))

        local trail, tg, tb = .55 + .45 * cr, .55 + .45 * cg, .55 + .45 * cb

        row.face:SetVertexColor(trail, tg, tb); row.face:SetDesaturated(not online); row.face:SetAlpha(online and 1 or .55)
        row.faceEdge:SetColorTexture(cr, cg, cb, online and .9 or .35)

        -- the game's own picture of them instead, once it has seen them. It moves along when the partner is on another row.
        local picture = S.PartnerPicture(p.name)

        if row.picture and row.picture ~= picture and row.picture.row == row then row.picture:Hide() end

        row.picture = picture; row.face:SetShown(not picture)

        if picture then
            picture.row = row; picture:SetParent(row); picture:ClearAllPoints(); picture:SetAllPoints(row.face); picture:SetDrawLayer("ARTWORK")

            picture:SetDesaturated(not online); picture:SetAlpha(online and 1 or .55); picture:Show()
        end

        row.paintStar()
        row.name:SetText(S.PartnerLabel(p.name) .. (S.Nickname(p.name) and " |cff8a93a8*|r" or ""))

        if p.on then row.name:SetTextColor(.35 + .65 * cr, .35 + .65 * cg, .35 + .65 * cb) else row.name:SetTextColor(.6, .62, .7) end

        -- version beside the status word; second line: level, then character
        local vs, _, ver = S.VersionState(p.name)

        if vs == "nosync" then row.ver:SetText(S.Mark("bad") .. "Update needed"); row.ver:SetTextColor(1, .61, .57)
        elseif vs == "older" then row.ver:SetText(S.Mark("warn") .. "Outdated v" .. ver); row.ver:SetTextColor(.95, .77, .42)
        elseif vs == "newer" then row.ver:SetText("v" .. ver .. " (newer)"); row.ver:SetTextColor(.95, .77, .42)
        elseif ver then row.ver:SetText(vs == "sterling" and "Sterling" or "v" .. ver); row.ver:SetTextColor(.6, .64, .74)
        else row.ver:SetText("") end
        local bits = {}

        if snap and snap.level then bits[#bits + 1] = "lvl " .. snap.level end
        if S.PartnerLabel(p.name) ~= p.name then bits[#bits + 1] = p.name end

        row.st:SetText(table.concat(bits, " · "))

        -- status word
        row.cantTell = not online and not how

        if online then row.stat:SetText(S.Mark("good") .. "Online"); row.stat:SetTextColor(.44, .84, .54)
        elseif how then row.stat:SetText("Offline"); row.stat:SetTextColor(.55, .53, .48)
        else row.stat:SetText(S.Mark("warn") .. "Can't tell"); row.stat:SetTextColor(.91, .72, .35) end
        -- sync state (when they last synced is on the hover card)
        local _, stxt, sr, sg, sb2 = S.PartnerSyncState(p.name)

        row.last:SetText(stxt or ""); row.last:SetTextColor(sr or .55, sg or .53, sb2 or .48)
        row.sel:SetShown(page.selected == p.name); row.sel:SetAlpha(1)
        row.line:SetShown(shownRows < page.VISIBLE)
        row:Show()

        y = y - 30
    end

    local above, below = page.offset, #partners - (page.offset + shownRows)

    page.more:SetText((above > 0 and ("^ " .. above .. "  ") or "") .. (below > 0 and (below .. " more v") or ""))
    page.sb:Set(page.offset, page.VISIBLE, #partners)

    -- this session
    local v = page.v
    local sIn, sOut, cIn, cOut, mIn, mOut = 0, 0, 0, 0, sync.recv or 0, sync.sent or 0

    for _, partner in ipairs(partners) do
        local ss = S.SessionStat(partner.name)

        sIn = sIn + (ss.snapsIn or 0); sOut = sOut + (ss.snapsOut or 0); cIn = cIn + (ss.deltasIn or 0); cOut = cOut + (ss.deltasOut or 0)
    end

    v.syncs:SetText(sIn .. " in, " .. sOut .. " out")
    v.changes:SetText(cIn .. " in, " .. cOut .. " out")
    v.resent:SetText(tostring(sync.partsResent or 0) .. (sync.throttled and sync.throttled > 0 and ("  |cff8a93a8(" .. sync.throttled .. " refused)|r") or ""))
    v.msgs:SetText(mOut .. " out, " .. mIn .. " in")

    do
        local n = S.FoundNewCount and S.FoundNewCount() or 0

        page.add:SetText(n > 0 and ("+ Add  |cffffd100" .. n .. "|r") or "+ Add"); page.add:SetWidth(n > 0 and 72 or 58)
        page.plabel:SetText("Partners " .. #partners .. "/" .. S.MAX_PARTNERS)
    end

    local le = sync.lastEvent
    local waiting

    for name, pending in pairs(S.pending or {}) do waiting = (pending.auto and "Auto sync" or "Sync") .. " with " .. S.PartnerLabel(name) end

    -- live progress: parts of a log coming in or going out, as a percentage plus a thin bar
    local pr = sync.prog
    local live = pr and (GetTime() - pr.t) < 6 and pr.got < pr.n

    if live then
        local pct = math.floor(pr.got / pr.n * 100)
        local who = pr.who == "group" and "your group" or S.PartnerLabel(pr.who)

        v.last:SetText("|cfff3c56b" .. (pr.dir == "in" and ("Receiving " .. who .. "'s log") or ("Sending your log to " .. who)) .. "  " .. pct .. "%|r  |cff8a93a8(" .. pr.got .. " of " .. pr.n .. ")|r")
        page.progBg:Show(); page.prog:Show(); page.prog:SetWidth(math.max(1, (page.progBg:GetWidth() or 200) * pr.got / pr.n))
    else
        page.progBg:Hide(); page.prog:Hide()
    end

    if live then
    elseif waiting then v.last:SetText("|cfff3c56b" .. waiting .. " running...|r")
    elseif le then
        local good = le.text:find("complete") or le.text:find("up to date")

        v.last:SetText("|cff8a93a8" .. date("%I:%M", le.at) .. "|r  " .. (good and "|cff7ee2a2" or "|cffd6dbe8") .. le.text .. "|r")
    else v.last:SetText("|cff8a93a8nothing yet this session|r") end

    page.autoNote:SetText(QuestiesBestiesDB.sync and "Auto sync: at login, when partners come online, and every 5 min." or "")
    main.right:SetText("")
end

---------------------------------------------------------------------------
-- Detailed info window for one partner: this session next to all time
---------------------------------------------------------------------------
local info

-- The Detailed info window for one partner
function S.UI_PartnerInfo(name)
    if not info then
        info = Window("QuestiesBestiesPartnerInfo", 400, 250, "Detailed info")

        info:SetFrameStrata("HIGH")

        info.lines = {}
        info.refresh = Button(info, "Refresh", 64); info.refresh:SetPoint("BOTTOMRIGHT", -14, 10); info.refresh:SetScript("OnClick", function() S.UI_PartnerInfo(info.who) end)
        info.reset = Button(info, "Reset counters", 100); info.reset:SetPoint("BOTTOMLEFT", 14, 10)

        info.reset:SetScript("OnClick", function()
            if not info.who then return end

            QuestiesBestiesDB.syncStats = QuestiesBestiesDB.syncStats or {}; QuestiesBestiesDB.syncStats[info.who] = nil
            S.sync.per[info.who] = nil

            S.UI_PartnerInfo(info.who)
        end)
    end

    info.who = name

    for _, line in ipairs(info.lines) do line[1]:Hide(); line[2]:Hide(); line[3]:Hide() end

    info.title:SetText("Detailed info: " .. S.PartnerLabel(name))

    local ss, ps = S.SessionStat(name), S.PerStat(name)
    local conf, confAt, confLabel = S.Confirmed("W:" .. name)
    local snap = S.snaps[name]
    local prof = S.profiles and S.profiles[name]
    local rows =
    {
        { "", "|cff8a93a8This session|r", "|cff8a93a8All time|r" },
        { "Syncs out", ("%d full, %d changes"):format(ss.snapsOut or 0, ss.deltasOut or 0), ("%d full, %d changes"):format(ps.snapsOut or 0, ps.deltasOut or 0) },
        { "Syncs in", ("%d full, %d changes"):format(ss.snapsIn or 0, ss.deltasIn or 0), ("%d full, %d changes"):format(ps.snapsIn or 0, ps.deltasIn or 0) },
        { "Messages", ("%d out, %d in"):format(ss.sent or 0, ss.recv or 0), ("%d out, %d in"):format(ps.sent or 0, ps.recv or 0) },
        { "Data", ("%.1f KB out, %.1f KB in"):format((ss.bytesOut or 0) / 1024, (ss.bytesIn or 0) / 1024), ("%.0f KB out, %.0f KB in"):format((ps.bytesOut or 0) / 1024, (ps.bytesIn or 0) / 1024) },
        { "Confirmed", ("%d"):format(ss.acks or 0), ("%d"):format(ps.acks or 0) },
        { "Resyncs", ("%d"):format(ss.resyncs or 0), ("%d"):format(ps.resyncs or 0) },
        { "Their copy of mine", conf and ((confLabel or ("#" .. conf)) .. ", " .. ago(confAt)) or "nothing confirmed yet" },
        { "My copy of theirs", snap and (("#" .. tostring(snap.seq or 0)) .. (snap.label and snap.label ~= "" and (" " .. snap.label) or "") .. (snap.at and (", " .. ago(snap.at)) or "")) or "none" },
        { "Last heard", ps.lastIn and ago(ps.lastIn) or "nothing yet" },
        { "Character", name .. (prof and prof.name and prof.name ~= name and (" · chose \"" .. prof.name .. "\"") or "") .. (S.Nickname(name) and (" · your nickname \"" .. S.Nickname(name) .. "\"") or "") },
        { "Version", "v" .. tostring((S.addonVers and S.addonVers[name]) or (S.FindPartner(name) and S.FindPartner(name).ver) or "?") .. " · protocol " .. tostring(S.sync.vers and S.sync.vers[name] or "?") .. (snap and snap.level and (" · level " .. snap.level) or "") },
    }

    local y = -38

    for i, row in ipairs(rows) do
        local l = info.lines[i]

        if not l then
            l = {}
            l[1] = info:CreateFontString(nil, "OVERLAY", S.FONT); l[1]:SetPoint("TOPLEFT", 14, y); l[1]:SetTextColor(S.LabelColor()); l[1]:SetWidth(112); l[1]:SetJustifyH("LEFT"); l[1]:SetWordWrap(false)
            l[2] = info:CreateFontString(nil, "OVERLAY", S.FONT); l[2]:SetPoint("TOPLEFT", 130, y); l[2]:SetWidth(124); l[2]:SetJustifyH("LEFT"); l[2]:SetWordWrap(false)
            l[3] = info:CreateFontString(nil, "OVERLAY", S.FONT); l[3]:SetPoint("TOPLEFT", 260, y); l[3]:SetWidth(126); l[3]:SetJustifyH("LEFT"); l[3]:SetWordWrap(false)
            info.lines[i] = l
        end

        l[1]:SetText(row[1]); l[1]:Show()

        if row[3] then l[2]:SetWidth(124); l[2]:SetText(row[2]); l[3]:SetText(row[3]); l[2]:Show(); l[3]:Show()
        else l[2]:SetWidth(256); l[2]:SetText(row[2]); l[2]:Show() end
        y = y - 15
    end

    info:SetHeight(-y + 44)
    info:Show()
end

---------------------------------------------------------------------------
-- See-through while you move, like the game's own map (Options > General > Opacity while you move)
---------------------------------------------------------------------------
local fader, faded = CreateFrame("Frame"), {}   -- faded: each window's opacity now
local moving = false

-- The opacity a window should have. While you move it goes down, but not for the one under the cursor, for the small step card
-- (you follow that on the way) or for pop-ups that ask you something.
local function wantedAlpha(window)
    local full = S.Opt("alpha", 1)
    local fades = window.bestiesSide ~= nil and not (window == main and main.compact)

    if fader.preview then fades = fades and window ~= fader.preview elseif not moving or window:IsMouseOver() then fades = false end

    return fades and math.min(full, S.Opt("moveAlpha", .5)) or full
end

-- Moves every window towards the opacity it should have; stops when they're there and you stand still
local function fade(_, elapsed)
    moving = IsPlayerMoving() or false

    local busy = moving or fader.preview ~= nil

    for _, window in ipairs(S.windows or {}) do
        local now, want = faded[window] or S.Opt("alpha", 1), wantedAlpha(window)

        if now ~= want then
            local by = window:IsShown() and elapsed * 3 or 1

            now = now < want and math.min(want, now + by) or math.max(want, now - by)
            faded[window] = now; window:SetAlpha(now)

            if now ~= want then busy = true end
        end
    end

    if not busy then fader:SetScript("OnUpdate", nil) end
end

fader:RegisterEvent("PLAYER_STARTED_MOVING")
fader:SetScript("OnEvent", function() fader:SetScript("OnUpdate", fade) end)

-- Shows the windows as they are while you move, except the one with the slider you're dragging; nil: back to normal
local function previewFade(window) fader.preview = window; fader:SetScript("OnUpdate", fade) end

-- Options: three tabs (General, Sync, Quest status), each a scrolling page.
-- optTabs(outer) makes the tab buttons; BuildOptions fills the pages.
local OPT_TABS = { { "general", "General" }, { "sync", "Sync" }, { "status", "Quest status" } }

-- The Options window's pages
local function BuildOptions(outer)
    local OPT_W = 448

    outer.inner = {}          -- widgets UI_Update refreshes

    local ui = outer.inner

    outer.sections = {}

    local page, y

    -- one scrolling page per tab
    for _, t in ipairs(OPT_TABS) do
        local sf = CreateFrame("ScrollFrame", nil, outer); sf:SetPoint("TOPLEFT", 0, 0); sf:SetPoint("BOTTOMRIGHT", -8, 0)
        local child = CreateFrame("Frame", nil, sf); child:SetSize(OPT_W, 10); sf:SetScrollChild(child)
        local bar = outer:CreateTexture(nil, "ARTWORK"); bar:SetWidth(3); bar:SetColorTexture(S.AR, S.AG, S.AB, .45)

        -- Shows the scrollbar only when a page is taller than the window
        local function updBar()
            if not sf:IsShown() then bar:Hide() return end

            local max = sf:GetVerticalScrollRange() or 0

            if max <= 0 then bar:Hide() return end

            local height = sf:GetHeight() or 1
            local th = math.max(24, height * height / (height + max))

            bar:SetHeight(th); bar:ClearAllPoints(); bar:SetPoint("TOPRIGHT", outer, "TOPRIGHT", -1, -((height - th) * (sf:GetVerticalScroll() or 0) / max)); bar:Show()
        end

        sf:EnableMouseWheel(true)
        sf:SetScript("OnMouseWheel", function(self, d)
            local max = self:GetVerticalScrollRange() or 0

            self:SetVerticalScroll(math.min(max, math.max(0, (self:GetVerticalScroll() or 0) - d * 40))); updBar()
        end)

        sf:SetScript("OnScrollRangeChanged", updBar); sf:SetScript("OnShow", updBar); sf:SetScript("OnHide", function() bar:Hide() end)
        sf:Hide()

        outer.sections[t[1]] = { sf = sf, child = child, updBar = updBar }
    end

    local function use(key) page = outer.sections[key].child; y = 0 end
    local function done(key) outer.sections[key].child:SetHeight(-y + 10) end

    outer.Show = outer.Show   -- (keep)

    -- Shows one Options tab
    outer.ShowTab = function(key)
        outer.tab = key

        for k, sec in pairs(outer.sections) do sec.sf:SetShown(k == key) end

        local sec = outer.sections[key]; if sec then sec.updBar() end

        if rawget(outer, "Tabs") then S.BlizzSelectTab(outer, outer.tabIndex[key] or 1) end
    end

    use("general")

    -- A section heading
    local function Section(title)
        y = y - 8

        S.SectionBar(page, title, y, OPT_W - 6)

        y = y - 26
    end

    -- A grey note under an option
    local function Note(text)
        local n = page:CreateFontString(nil, "OVERLAY", S.FONT); n:SetPoint("TOPLEFT", 26, y + 3); n:SetWidth(OPT_W - 40); n:SetJustifyH("LEFT"); n:SetTextColor(.6, .64, .74); n:SetText(text)

        y = y - math.max(12, n:GetStringHeight() or 12) - 5

        return n
    end

    ui.checks = {}

    -- An option checkbox, with an optional note. get: how to read an option that's kept somewhere else
    local function Row(label, key, default, onchange, note, get)
        local checkbox = Check(page, label, key, default, y, onchange, get); y = y - 22

        ui.checks[#ui.checks + 1] = checkbox

        if note then Note(note) end

        return checkbox
    end

    -- a button that steps through choices; labelFn() gives its current text
    -- label on the left, dropdown on the right. list = { {value, text}, ... }
    local function Choice(label, list, get, set)
        local l = page:CreateFontString(nil, "OVERLAY", S.FONT); l:SetPoint("TOPLEFT", 4, y - 5); l:SetText(label); l:SetTextColor(.84, .86, .92)

        local function textOf(v) for _, c in ipairs(list) do if c[1] == v then return c[2] end end return tostring(v) end

        local d

        d = Dropdown(page, 230, function() return textOf(get()) end, function()
            local items = {}

            for _, c in ipairs(list) do items[#items + 1] = { text = c[2], checked = get() == c[1], func = function() set(c[1]); d:Refresh() end } end

            return items
        end)

        d:SetPoint("TOPLEFT", 196, y)

        y = y - 28

        return d
    end

    Section("Path")
    Row("Sound when the next step changes", "sound", true)
    Row("Chat line when the next step changes", "chat", true)

    Section("Map")
    Row("Show the minimap button", "mmbtn", true, function() QuestiesBestiesDB.hideMinimap = not S.Opt("mmbtn", true); if QuestiesBestiesMinimapButton then if QuestiesBestiesDB.hideMinimap then QuestiesBestiesMinimapButton:Hide() else QuestiesBestiesMinimapButton:Show() end end end, nil,
        function() return not QuestiesBestiesDB.hideMinimap end)

    Section("Window")
    Row("Lock the window in place", "lock", false, function() S.UI_Update() end)

    y = y - 6

    local lbl = page:CreateFontString(nil, "OVERLAY", S.FONT); lbl:SetPoint("TOPLEFT", 4, y); lbl:SetTextColor(.84, .86, .92)
    local sl = CreateFrame("Slider", "QuestiesBestiesScaleSlider", page, "OptionsSliderTemplate")

    sl:SetPoint("TOPLEFT", 4, y - 18); sl:SetWidth(200); sl:SetHeight(16)
    sl:SetMinMaxValues(0.6, 1.6); sl:SetValueStep(0.05); sl:SetObeyStepOnDrag(true); sl:SetValue(S.Opt("scale", 1))

    if QuestiesBestiesScaleSliderLow then QuestiesBestiesScaleSliderLow:SetText("60%"); QuestiesBestiesScaleSliderHigh:SetText("160%"); QuestiesBestiesScaleSliderText:SetText("") end

    local normal = Button(page, "100%", 48); normal:SetPoint("LEFT", sl, "RIGHT", 12, 0)

    normal:SetScript("OnClick", function() S.UI_SetScale(1) end)
    normal:HookScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Normal size"); GameTooltip:AddLine("Puts every QuestiesBesties window back to 100%. /qb scale 1 does the same.", 1, 1, 1, true); GameTooltip:Show() end)
    normal:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- Applies the size once the mouse button is up. Applying it while dragging rescaled the Options window,
    -- which moved the slider under the cursor and changed the value again, so the size ran away.
    local function settle(self)
        if IsMouseButtonDown and IsMouseButtonDown("LeftButton") then return end

        self:SetScript("OnUpdate", nil)

        if self.want and self.want ~= S.Opt("scale", 1) then S.UI_SetScale(self.want) end
    end

    sl:SetScript("OnValueChanged", function(self, v)
        if self.syncing then return end

        v = math.floor(v * 20 + .5) / 20; self.want = v

        lbl:SetText(("Window size  %d%%"):format(v * 100))
        self:SetScript("OnUpdate", v ~= S.Opt("scale", 1) and settle or nil)
    end)

    sl:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil); if self.want and self.want ~= S.Opt("scale", 1) then S.UI_SetScale(self.want) end end)

    -- Shows the size in use, however it was set (here, /qb scale, Reset all settings)
    sl.Sync = function()
        local v = S.Opt("scale", 1)

        sl.want = nil; sl:SetScript("OnUpdate", nil)
        sl.syncing = true; sl:SetValue(v); sl.syncing = nil

        lbl:SetText(("Window size  %d%%"):format(v * 100)); normal:SetEnabled(v ~= 1)
    end

    sl.Sync()

    y = y - 50

    -- A slider for an opacity, 20% to 100%: whole windows, with their frame, text and buttons
    local function Opacity(name, label, key, default)
        local head = page:CreateFontString(nil, "OVERLAY", S.FONT); head:SetPoint("TOPLEFT", 4, y); head:SetTextColor(.84, .86, .92)
        local slider = CreateFrame("Slider", name, page, "OptionsSliderTemplate")

        slider:SetPoint("TOPLEFT", 4, y - 18); slider:SetWidth(200); slider:SetHeight(16)
        slider:SetMinMaxValues(.2, 1); slider:SetValueStep(.05); slider:SetObeyStepOnDrag(true); slider:SetValue(S.Opt(key, default))

        if _G[name .. "Low"] then _G[name .. "Low"]:SetText("20%"); _G[name .. "High"]:SetText("100%"); _G[name .. "Text"]:SetText("") end

        head:SetText((label .. "  %d%%"):format(S.Opt(key, default) * 100 + .5))

        slider:SetScript("OnValueChanged", function(_, value)
            value = math.floor(value * 20 + .5) / 20
            QuestiesBestiesDB.opts[key] = value; head:SetText((label .. "  %d%%"):format(value * 100 + .5))

            S.UI_ApplyOptions()
        end)

        y = y - 50

        return slider
    end

    Opacity("QuestiesBestiesAlphaSlider", "Window opacity", "alpha", 1)

    -- you see what it does while you drag it
    local moveSlider = Opacity("QuestiesBestiesMoveAlphaSlider", "Opacity while you move", "moveAlpha", .5)

    moveSlider:HookScript("OnMouseDown", function() previewFade(QuestiesBestiesOptions) end)
    moveSlider:HookScript("OnMouseUp", function() previewFade(nil) end)
    moveSlider:HookScript("OnHide", function() previewFade(nil) end)

    Section("Accessibility")
    Row("Colour-blind mode", "cb", false, function()
        if S.UpdateQuestLogStatus then pcall(S.UpdateQuestLogStatus) end

        S.UI_Update()
    end, "Adds a symbol or a word wherever red and green carry meaning: who's online, version notices, stale syncs, finished steps and quest status lines (which always keep their labels).")

    Section("Reset")

    local resetAll = Button(page, "Reset all settings", 130); resetAll:SetPoint("TOPLEFT", 4, y)

    resetAll:SetScript("OnClick", function()
        S.UI_Confirm("Reset all settings?", "Every option goes back to its default and the windows return to where they started. Your partners and quest data are not touched.", "Reset", function() S.ResetSettings() end)
    end)

    y = y - 28

    done("general")

    use("sync")
    Section("Quest sharing")
    Row("Quest sharing hints in a group", "groupHints", true, nil, "When a partner joins your group: what each of you could share. Ask sends them a one-click Share prompt.")
    Section("Finding friends to sync with")
    Row("Let others see I have QuestiesBesties", "discoverable", true, nil, "Says a quiet hello to your party, guild and friends, and answers theirs. Off: you can still invite people, but nobody finds you.")
    Row("Chat line when someone in my party can sync", "partyNote", true, nil, "Once per person per session, with a link to invite them.")

    do
        local kept = Button(page, "Allow again", 90); outer.kept = kept

        kept.label = page:CreateFontString(nil, "OVERLAY", S.FONT); kept.label:SetPoint("TOPLEFT", 4, y - 5); kept.label:SetTextColor(.84, .86, .92); kept:SetPoint("LEFT", kept.label, "RIGHT", 12, 0)

        local function upd() local n = #S.KeptOut(); kept.label:SetText("Removed or hidden people: " .. n); kept:SetEnabled(n > 0) end

        -- Everyone who can't invite you: a click allows that one
        kept:SetScript("OnClick", function()
            local list, menu = S.KeptOut(), { { text = "Who can invite you again?", isTitle = true } }

            for i = 1, math.min(#list, 25) do
                local item = list[i]

                menu[#menu + 1] = { text = item.name .. "  |cff8a93a8" .. (item.hidden and "hidden" or "removed") .. "|r", func = function()
                    S.AllowAgain(item.name); S.msg(item.name .. " can invite you again. To invite them yourself, use + Add."); upd()
                end }
            end

            if #list > 25 then menu[#menu + 1] = { text = "+" .. (#list - 25) .. " more", disabled = true } end

            S.ShowMenu(menu, kept)
        end)

        kept:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText("Removed or hidden people"); GameTooltip:AddLine("People you took off your Sync list, or hid with x in the Add window. You get no pop-up when they invite you. Allow them again here; adding them with + Add does it too.", 1, 1, 1, true); GameTooltip:Show() end)
        kept:SetScript("OnLeave", function() GameTooltip:Hide() end)

        upd(); kept.Sync = upd

        page:HookScript("OnShow", upd)

        y = y - 28
    end

    Section("Catch-up")

    -- Rebuilds the catch-up path you're following after a Catch-up option changes
    local function catchupChanged()
        if QuestiesBestiesDB.catchup then local catchup = QuestiesBestiesDB.catchup; S.CatchupStart(catchup.who, catchup.zone, true) end

        S.UI_Update(); S.UI_ShareRefresh()
    end

    Row("Include quests they only picked up", "catchupLog", false, catchupChanged, "Off: Catch-up only lists quests your partner turned in. On: quests still sitting in their log are added too.")
    Row("Hide low-level (grey) quests", "catchupHideGrey", false, catchupChanged, "On: quests the game shows grey are left out, unless a later part of the chain your partner did isn't grey. Quests in your log always show. Quest sharing in a group leaves them out too: yours go by your partner's level.")
    Row("Hide unavailable quests", "catchupHideUnavailable", false, catchupChanged, "On: quests you can't take (another class or race, a profession, replaced by another quest...) are left out. Off: listed under Not available to you. Never in the path. Quest sharing in a group leaves out whatever can't be taken right now.")

    if S.HasAddon("ShortestPathForever") then
        Row("Shortest Path Forever leads to the next zone", "catchupTrips", true, function() S.Recalc(false) end, "When the next step of a Catch-up path is on another map, Shortest Path Forever shows the way there, with flights and boats. The usual arrow takes over again when you arrive. Turn off \"Follow TomTom's arrow\" in its own options, or it works out a new route at every step.")
    end

    Section("Chat detail")
    Note("Quiet prints only failures. Simple adds the syncs you start and partners logging in. Advanced adds auto syncs, resends and timeouts. Full prints everything, for debugging.")

    Choice("Sync", { { 0, "Quiet" }, { 1, "Simple" }, { 2, "Advanced" }, { 3, "Full" } }, function() return S.ChatLevel("sync") end,
        function(v) QuestiesBestiesDB.opts.chat_sync = v; QuestiesBestiesDB.opts.debug_sync = nil end)

    done("sync")

    use("status")
    Section("Partner quest status")

    local preview

    -- Updates the quest log and the preview after a change
    local function refresh()
        if S.UpdateQuestLogStatus then pcall(S.UpdateQuestLogStatus) end
        if preview and S.StatusPreview then preview:SetText("Tooltip preview:\n" .. S.StatusPreview()) end
    end

    Note("In tooltips one line per status: Done, Ready, In log. Only partners with the eye on in the Sync tab are shown.")
    Row("On quest givers and map pins", "tipStatus", true, refresh, "Hover a quest giver or turn-in NPC: their quests a partner has started or finished. On world map and minimap pins: under the quest's progress. Nothing is added for quests no one has started.")
    Row("Also on mobs and objects you need for quests", "tipMobs", false, refresh, "Off keeps mob tooltips clean. On adds the status under Questie's progress lines there too.")
    Choice("Tooltip style", { { "labels", "Labels (Done: Bran)" }, { "compact", "Colored names only" } }, function() return S.Opt("tipStyle", "labels") end,
        function(v) QuestiesBestiesDB.opts.tipStyle = v; refresh() end)
    Row("In the quest log and the NPC quest window", "logStatus", true, refresh)
    Row("Include partners who haven't started it", "logNone", true, refresh, "Quest log only.")
    Choice("Quest log style", S.LOG_STYLES, S.LogStyle, function(v) QuestiesBestiesDB.opts.logStyle = v; refresh() end)
    Note("Chips: for you and each partner, like on the Catch-up tab. Tooltip bar: the game's tooltip frame under the title, warm colours. Party progress section: its own heading under the objectives, like Required items. Plain lines: one line per partner under the title. The rest are the older looks. Changes show right away on an open quest.")
    Choice("Quest log text size", { { "small", "Small" }, { "normal", "Normal" } }, function() return S.Opt("logFont", "normal") end, function(v) QuestiesBestiesDB.opts.logFont = v; refresh() end)
    Row("Show progress like 3/8", "statusProgress", true, refresh)
    Row("Only people in my group right now", "statusGroupOnly", false, refresh, "Off: everyone with the eye on.")

    preview = page:CreateFontString(nil, "OVERLAY", S.FONT); preview:SetPoint("TOPLEFT", 4, y); preview:SetWidth(OPT_W - 14); preview:SetJustifyH("LEFT"); preview:SetTextColor(.6, .64, .74)
    y = y - 58

    -- Appearance: presets, colour swatches and a live preview of the quest log block
    Section("Quest log appearance")
    Note("For the Tooltip bar style. Pick a preset, or click any colour to make your own: the first change copies the preset into Custom.")

    local presetDD
    local swatches, checks = {}, {}

    local function isCustom() return S.Opt("tipLook", "warm") == "custom" end

    local list = {}

    for _, x in ipairs(S.TIP_LOOKS) do list[#list + 1] = { x[1], x[2] } end

    list[#list + 1] = { "custom", "Custom (your colours)" }
    presetDD = Choice("Preset", list, function() return S.Opt("tipLook", "warm") end, function(v)
        if v == "custom" then S.TipCustom() end

        QuestiesBestiesDB.opts.tipLook = v; refresh()
    end)

    -- the preview: a strip of quest page with a title and the block under it
    local preview = CreateFrame("Frame", nil, page, BackdropTemplateMixin and "BackdropTemplate" or nil)

    preview:SetPoint("TOPLEFT", 4, y - 2); preview:SetSize(OPT_W - 14, 150)

    local paper = preview:CreateTexture(nil, "BACKGROUND"); paper:SetAllPoints()

    if not (paper.SetAtlas and pcall(paper.SetAtlas, paper, "QuestBG-Parchment") and paper:GetAtlas()) then
        paper:SetTexture("Interface\\QuestFrame\\QuestBG"); paper:SetTexCoord(0, .6, 0, .3)
    end

    local tint = preview:CreateTexture(nil, "BORDER"); tint:SetAllPoints(); tint:SetColorTexture(.87, .78, .58, 0)

    if not paper:GetTexture() and not (paper.GetAtlas and paper:GetAtlas()) then tint:SetColorTexture(.87, .78, .58, 1) end

    local edge = CreateFrame("Frame", nil, preview, BackdropTemplateMixin and "BackdropTemplate" or nil); edge:SetAllPoints()

    if edge.SetBackdrop then edge:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 }); edge:SetBackdropBorderColor(.5, .4, .25, .9) end

    local ptitle = preview:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")

    pcall(ptitle.SetFontObject, ptitle, "QuestTitleFont"); ptitle:SetTextColor(.18, .11, .03); pcall(ptitle.SetShadowOffset, ptitle, 0, 0)
    ptitle:SetPoint("TOPLEFT", 12, -10); ptitle:SetText("Hate the Hatefury")

    local sample = S.StatusSample(preview); sample:SetPoint("TOPLEFT", ptitle, "BOTTOMLEFT", 0, -4)
    local pdesc = preview:CreateFontString(nil, "OVERLAY", "GameFontHighlight")

    pcall(pdesc.SetFontObject, pdesc, "QuestFont"); pdesc:SetTextColor(.18, .11, .03); pcall(pdesc.SetShadowOffset, pdesc, 0, 0)
    pdesc:SetPoint("TOPLEFT", sample, "BOTTOMLEFT", 0, -6); pdesc:SetWidth(OPT_W - 44); pdesc:SetJustifyH("LEFT")
    pdesc:SetText("Defeat a variety of Hatefury satyrs in Desolace.")

    y = y - 160

    -- colour helpers: text colours are kept as hex, the rest as r,g,b,a
    local function hex2rgb(h) h = h or "ffffff"; return (tonumber(h:sub(1, 2), 16) or 255) / 255, (tonumber(h:sub(3, 4), 16) or 255) / 255, (tonumber(h:sub(5, 6), 16) or 255) / 255 end
    local function rgb2hex(r, g, b) return ("%02x%02x%02x"):format(math.floor(r * 255 + .5), math.floor(g * 255 + .5), math.floor(b * 255 + .5)) end

    -- One colour of the quest log status look
    local function getColor(key)
        local look = S.TipLook()

        if key == "bg" or key == "edge" or key == "ruleColor" then
            local c = look[key] or { .5, .5, .5, 1 }

            return c[1], c[2], c[3], c[4] or 1
        end

        local r, g, b = hex2rgb(look.text and look.text[key]); return r, g, b, 1
    end

    -- Sets one colour (the first change copies the preset into your custom look)
    local function setColor(key, r, g, b, a)
        local c = S.TipCustom()

        if key == "bg" or key == "edge" or key == "ruleColor" then c[key] = { r, g, b, a or 1 }
        else c.text[key] = rgb2hex(r, g, b) end
    end

    -- Opens the colour picker for one colour
    local function pick(key, hasAlpha)
        local r, g, b, a = getColor(key)
        local CPF = _G.ColorPickerFrame

        if type(CPF) ~= "table" then return end

        -- Called by the colour picker as you drag
        local function now()
            local nr, ng, nb = CPF:GetColorRGB()
            local na = a

            if hasAlpha then
                if CPF.GetColorAlpha then na = CPF:GetColorAlpha()
                elseif _G.OpacitySliderFrame then na = 1 - OpacitySliderFrame:GetValue() end
            end

            return nr, ng, nb, na
        end

        local function changed() setColor(key, now()); refresh() end
        local function cancel() setColor(key, r, g, b, a); refresh() end

        if CPF.SetupColorPickerAndShow then
            CPF:SetupColorPickerAndShow({ r = r, g = g, b = b, opacity = a, hasOpacity = hasAlpha, swatchFunc = changed, opacityFunc = changed, cancelFunc = cancel })
        else
            CPF.hasOpacity = hasAlpha; CPF.opacity = 1 - (a or 1); CPF.previousValues = { r, g, b, a }
            CPF.func, CPF.opacityFunc, CPF.cancelFunc = changed, changed, cancel

            CPF:SetColorRGB(r, g, b); CPF:Hide(); ShowUIPanel(CPF)
        end
    end

    -- A colour swatch button
    local function Swatch(label, key, hasAlpha, col)
        local x = 4 + (col - 1) * 150
        local button = CreateFrame("Button", nil, page, BackdropTemplateMixin and "BackdropTemplate" or nil)

        button:SetPoint("TOPLEFT", x, y); button:SetSize(18, 18)

        if button.SetBackdrop then button:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 }); button:SetBackdropColor(0, 0, 0, 1); button:SetBackdropBorderColor(.8, .7, .5, 1) end

        button.fill = button:CreateTexture(nil, "ARTWORK"); button.fill:SetPoint("TOPLEFT", 2, -2); button.fill:SetPoint("BOTTOMRIGHT", -2, 2)
        button.label = button:CreateFontString(nil, "OVERLAY", S.FONT); button.label:SetPoint("LEFT", button, "RIGHT", 6, 0); button.label:SetText(label); button.label:SetTextColor(.84, .86, .92)

        button:SetScript("OnClick", function() pick(key, hasAlpha) end)
        button:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(label); GameTooltip:AddLine("Click to pick a colour.", 1, 1, 1, true); GameTooltip:Show() end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)

        button.key = key
        swatches[#swatches + 1] = button
    end

    Swatch("Background", "bg", true, 1); Swatch("Edge", "edge", true, 2); y = y - 24
    Swatch("Side line", "ruleColor", true, 1); Swatch("Done", "done", false, 2); y = y - 24
    Swatch("Ready to turn in", "ready", false, 1); Swatch("In log", "log", false, 2); y = y - 24
    Swatch("Not started", "none", false, 1); y = y - 28

    -- A checkbox for one part of the status look (box, side line, dark text)
    local function LookCheck(label, field, col, tip)
        local checkbox = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")

        checkbox:SetPoint("TOPLEFT", (col - 1) * 150, y); checkbox:SetSize(24, 24)

        checkbox.text = checkbox:CreateFontString(nil, "OVERLAY", S.FONT); checkbox.text:SetPoint("LEFT", checkbox, "RIGHT", 2, 0); checkbox.text:SetText(label); checkbox.text:SetTextColor(.84, .86, .92)

        checkbox:SetScript("OnClick", function(self)
            local c = S.TipCustom()

            if field == "box" then c.box = self:GetChecked() and true or false else c[field] = self:GetChecked() and true or false end

            refresh()
        end)

        if tip then
            checkbox:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(label); GameTooltip:AddLine(tip, 1, 1, 1, true); GameTooltip:Show() end)
            checkbox:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end

        checkbox.field = field
        checks[#checks + 1] = checkbox
    end

    LookCheck("Box behind the text", "box", 1, "Off: clear, the text sits right on the page.")
    LookCheck("Side line", "rule", 2, "A coloured line down the left edge that marks the space.")

    y = y - 24

    LookCheck("Dark text (no shadow)", "dark", 1, "Ink like the quest text. Off: light text with a shadow, for dark boxes.")

    y = y - 28

    local reset = Button(page, "Reset to preset", 120); reset:SetPoint("TOPLEFT", 4, y)

    reset:SetScript("OnClick", function()
        -- only Custom has anything to reset; a preset stays the preset it is
        if S.Opt("tipLook", "warm") == "custom" then
            local c = QuestiesBestiesDB.opts.tipCustom

            QuestiesBestiesDB.opts.tipLook = (c and c.base and c.base ~= "custom") and c.base or "warm"
            QuestiesBestiesDB.opts.tipCustom = nil
        end

        refresh()
    end)

    y = y - 30

    -- keep the swatches, checks and preview in step with the current look
    local baseRefresh = refresh

    -- Updates the swatches and checks to the current look
    refresh = function()
        baseRefresh()

        local look = S.TipLook()

        for _, swatch in ipairs(swatches) do local r, g, bb, a = getColor(swatch.key); swatch.fill:SetColorTexture(r, g, bb, a) end
        for _, check in ipairs(checks) do
            local v = look[check.field]

            if check.field == "box" then v = look.box ~= false and look.bg ~= nil end

            check:SetChecked(v and true or false)
        end

        if presetDD and presetDD.Refresh then presetDD:Refresh() end

        sample.Render(OPT_W - 44)
    end

    refresh()

    done("status")

    outer.ShowTab(outer.tab or "general")
end

-- Applies the window size and opacity settings to every window
function S.UI_ApplyOptions()
    local sc = S.Opt("scale", 1)

    for _, window in ipairs(S.windows or {}) do faded[window] = wantedAlpha(window); window:SetAlpha(faded[window]); window:SetScale(sc) end

    if QuestiesBestiesScaleSlider and QuestiesBestiesScaleSlider.Sync then QuestiesBestiesScaleSlider.Sync() end
    if main and main:IsShown() then S.UI_Update() end     -- a bigger scale leaves less room, and a locked window has no corner grip
end

-- Sets Window size. A window's position is counted in its own (scaled) units, so each open window is
-- pinned by its top-left corner and saved spots are converted: nothing jumps when the size changes.
function S.UI_SetScale(v)
    local old = S.Opt("scale", 1)

    if not (type(v) == "number" and v > 0 and old > 0) then return end

    local k = old / v
    local corners = {}

    for _, window in ipairs(S.windows or {}) do
        local _, rel = window:GetPoint()

        if window:IsShown() and window:GetLeft() and window:GetTop() and (rel == nil or rel == UIParent) then corners[window] = { window:GetLeft() * k, window:GetTop() * k } end
    end

    for _, spot in pairs(QuestiesBestiesDB.pos or {}) do if type(spot[3]) == "number" and type(spot[4]) == "number" then spot[3], spot[4] = spot[3] * k, spot[4] * k end end

    QuestiesBestiesDB.opts.scale = v

    S.UI_ApplyOptions()

    for window, corner in pairs(corners) do
        local name = window:GetName()

        window:ClearAllPoints(); window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", corner[1], corner[2])

        if name and QuestiesBestiesDB.pos and QuestiesBestiesDB.pos[name] then QuestiesBestiesDB.pos[name] = { "TOPLEFT", "BOTTOMLEFT", corner[1], corner[2] } end
    end
end

-- What a row keeps free at its end for the + or -, with some air in front of it
local FOLD_W = 34

-- Where the number of quests or steps behind a zone's name starts, in both lists: a column, unless the name is longer
local COUNT_X = 215

-- Where a row's text starts: clear of the edge of the bar behind a row that opens
local TEXT_X = 8

-- Gives a row or heading that opens what the game's own lists have: a framed bar behind it, and a + or - at the end (setFold
-- shows them). onClick: for the + or -.
local function addFold(row, height, onClick)
    row.bar = row:CreateTexture(nil, "BACKGROUND"); row.barGlow = row:CreateTexture(nil, "HIGHLIGHT"); row.barGlow:SetBlendMode("ADD"); row.barGlow:SetAlpha(.4)

    for _, texture in ipairs({ row.bar, row.barGlow }) do texture:SetPoint("TOPLEFT", 0, -1); texture:SetPoint("BOTTOMRIGHT", 0, 1); texture:Hide() end

    row.fold = CreateFrame("Button", nil, row); row.fold:SetPoint("RIGHT", 0, 0); row.fold:SetSize(FOLD_W - 4, height); row.fold:Hide()
    row.fold.icon = row.fold:CreateTexture(nil, "ARTWORK"); row.fold.icon:SetPoint("CENTER", 0, 0)
    row.fold.glow = row.fold:CreateTexture(nil, "HIGHLIGHT"); row.fold.glow:SetAllPoints(row.fold.icon); row.fold.glow:SetBlendMode("ADD"); row.fold.glow:SetAlpha(.4)

    row.fold:SetScript("OnClick", onClick)

    -- the bar stays lit while you're on its + or -
    row.fold:SetScript("OnEnter", function() row:LockHighlight() end)
    row.fold:SetScript("OnLeave", function() row:UnlockHighlight() end)
end

-- Where a line of chips under a quest starts, the space between two, and the least a quest's name keeps with chips on its line
local CHIP_X, CHIP_GAP, NAME_ROOM = 18, 3, 200

-- How far somebody is with a quest, in colours: what their chip is filled with, and its edge
local STATE_COLOR =
{
    done = { fill = { .06, .18, .1 }, edge = { .3, .7, .42 } },
    log = { fill = { .06, .14, .29 }, edge = { .36, .58, .95 } },
    can = { fill = { .23, .17, .02 }, edge = { .85, .66, .12 } },
    cannot = { fill = { .12, .13, .17 }, edge = { .36, .39, .47 } }
}

STATE_COLOR.ready = STATE_COLOR.log

-- What the marks mean
local LEGEND = { { "|TInterface\\Buttons\\UI-CheckBox-Check:14|t", "turned in", "done" }, { "3/8", "in the log, 3 of 8 done", "log" }, { "?", "in the log, ready to turn in", "ready" },
    { "!", "can be picked up", "can" }, { "-", "can't be picked up yet", "cannot" } }

-- The mark for a state (a tick for "done" is a picture)
local function markText(state, progress) return state == "ready" and "?" or state == "log" and (progress or "log") or state == "can" and "!" or state == "done" and "" or "-" end

-- How far a partner is: S.CatchupState, with "can" or "cannot" pick it up instead of "none". Second: their progress, or why they can't.
local function partnerState(name, qid)
    local state, progress = S.CatchupState(name, qid)

    if state ~= "none" then return state, progress end

    local ok, why = S.CatchupCan(name, qid)

    return ok and "can" or "cannot", why
end

-- Text in a partner's class colour
function S.InClassColor(name, text)
    local partner = S.FindPartner(name)

    if not (partner and partner.class) then return text end

    local r, g, b = S.ClassRGB(partner.class)

    return ("|cff%02x%02x%02x%s|r"):format(math.floor(r * 255 + .5), math.floor(g * 255 + .5), math.floor(b * 255 + .5), text)
end

-- How far a partner is with a quest, in words: "Bran: in their log, 3/8"
local function partnerLine(name, qid)
    local TEXT = { done = "turned in", ready = "ready to turn in", log = "in their log", can = "can pick it up", cannot = "can't pick it up" }
    local state, more = partnerState(name, qid)

    return S.InClassColor(name, S.PartnerLabel(name)) .. ": " .. TEXT[state] .. (more and (state == "cannot" and ": " or ", ") .. more or "")
end

-- The levels of a zone's quests, "10-18", in the difficulty colour of the one nearest your level. nil without any.
local function spanText(levels)
    local color = levels and S.QuestLevelColor(levels.near)

    return color and color .. (levels.low == levels.high and levels.low or levels.low .. "-" .. levels.high) .. "|r" or nil
end

-- A zone's name with those levels behind it, "Westfall (10-18)"
local function zoneLabel(zone)
    local span = spanText(zone.levels)

    if not span then return zone.name end

    local dungeon = zone.name:match("^(.-) %(dungeon%)$")

    return dungeon and (dungeon .. " (dungeon, " .. span .. ")") or (zone.name .. " (" .. span .. ")")
end

---------------------------------------------------------------------------
-- Catch-up tab: a partner, a zone, and the quests they did there that you haven't
---------------------------------------------------------------------------
-- Ticks a partner or takes the tick off; somebody stays ticked
local function tickPartner(name)
    local names, had = {}, false

    for _, one in ipairs(S.CatchupMembers(S.catchupWho)) do if one == name then had = true else names[#names + 1] = one end end

    if not had then names[#names + 1] = name end
    if #names > 0 then S.CatchupPick(S.CatchupJoin(names)); pages.catchup.offset = 0; pages.catchup.unfolded = {} end

    S.UI_Update()
end

-- The menu: a box for every partner whose quests are here
local function partnerItems()
    local items, ticked = {}, {}

    for _, one in ipairs(S.CatchupMembers(S.catchupWho)) do ticked[one] = true end
    for _, partner in ipairs(S.Partners()) do
        local name = partner.name

        if S.snaps[name] then items[#items + 1] = { text = S.InClassColor(name, S.PartnerLabel(name)), box = true, checked = ticked[name] == true, stay = partnerItems, func = function() tickPartner(name) end } end
    end

    if #items == 0 then items[1] = { text = "Nobody synced yet", disabled = true } end

    return items
end

-- The dropdown for who to catch up to
function S.UI_PartnerPick(parent) return Dropdown(parent, 112, function() return S.catchupWho and S.CatchupLabel(S.catchupWho) or "pick someone" end, partnerItems) end

-- Who to catch up to when nobody is picked: the ones from last time, else the first partner
local function whoToCatch()
    S.catchupWho = S.CatchupJoin(S.CatchupMembers(S.catchupWho)) or S.CatchupJoin(S.CatchupMembers(QuestiesBestiesDB.catchupWho))

    if not S.catchupWho then
        for _, partner in ipairs(S.Partners()) do if S.snaps[partner.name] and not S.catchupWho then S.catchupWho = partner.name end end
    end

    return S.catchupWho
end

local function BuildCatchup(page)
    local y = 0

    page.whoLabel = page:CreateFontString(nil, "OVERLAY", S.FONT); page.whoLabel:SetPoint("TOPLEFT", S.BESIDE_PORTRAIT, y - 5); page.whoLabel:SetText("Catch up to"); page.whoLabel:SetTextColor(S.LabelColor())

    page.who = S.UI_PartnerPick(page)

    page.who:SetPoint("LEFT", page.whoLabel, "RIGHT", 6, 0)

    page.search = CreateFrame("EditBox", nil, page, "InputBoxTemplate"); page.search:SetHeight(20); page.search:SetPoint("LEFT", page.who, "RIGHT", 14, 0); page.search:SetPoint("RIGHT", page, "RIGHT", -4, 0); page.search:SetPoint("TOP", page.who, "TOP", 0, -1); page.search:SetAutoFocus(false)

    page.search:SetScript("OnTextChanged", function(self, user) page.scrollToSel = true; if user then page.manual = true end; S.UI_Update() end)
    page.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    page.search:SetScript("OnEnterPressed", function(self) self:ClearFocus(); if page.firstZone then page.zone = page.firstZone; page.manual = true; S.UI_Update() end end)

    page.searchHint = page.search:CreateFontString(nil, "OVERLAY", S.FONT); page.searchHint:SetPoint("LEFT", 4, 0); page.searchHint:SetText("type to find a zone"); page.searchHint:SetTextColor(.42, .46, .55)
    y = y - 28

    -- Opening the tab starts on the zone you're standing in. A zone you pick yourself stays until you
    -- leave the tab; until then, walking into a new zone moves the choice with you.
    page.follow = true

    page:HookScript("OnShow", function() page.follow = true; page.manual = nil end)

    -- zone list: 5 rows (more in a taller window), wheel or scroll bar for the rest
    local ZH, ZN = ROW, 5

    page.ZH, page.ZN, page.zoneVisible = ZH, ZN, ZN

    page.zoneBox = Box(page); page.zoneBox:SetPoint("TOPLEFT", 0, y); page.zoneBox:SetPoint("RIGHT", 0, 0); page.zoneBox:SetHeight(ZN * ZH + 4)

    page.zoneBox:SetBackdropColor(1, 1, 1, .025); page.zoneBox:SetBackdropBorderColor(.23, .27, .37, 1)
    page.zoneBox:EnableMouseWheel(true)
    page.zoneBox:SetScript("OnMouseWheel", function(_, d) page.zoneOffset = math.max(0, (page.zoneOffset or 0) - d); S.UI_Update() end)

    page.zoneRows = {}; page.zoneOffset = 0
    page.zsb = MiniScroll(page.zoneBox, function(off) page.zoneOffset = off; S.UI_Update() end)

    page.zsb:SetPoint("TOPRIGHT", -3, -3); page.zsb:SetPoint("BOTTOMRIGHT", -3, 3)

    -- A zone row, made when first needed
    page.ZoneRow = function(i)
        if page.zoneRows[i] then return page.zoneRows[i] end

        local button = CreateFrame("Button", nil, page.zoneBox); button:SetHeight(ZH); button:SetPoint("TOPLEFT", 2, -2 - (i - 1) * ZH); button:SetPoint("RIGHT", -12, 0)

        button.hl = button:CreateTexture(nil, "HIGHLIGHT"); button.hl:SetAllPoints(); button.hl:SetColorTexture(S.AR, S.AG, S.AB, .15)
        button.sel = button:CreateTexture(nil, "BACKGROUND"); button.sel:SetAllPoints(); button.sel:SetColorTexture(S.AR, S.AG, S.AB, .18); button.sel:Hide()
        button.text = button:CreateFontString(nil, "OVERLAY", S.FONT); button.text:SetPoint("LEFT", 6, 0); button.text:SetJustifyH("LEFT")
        button.n = button:CreateFontString(nil, "OVERLAY", S.FONT); button.n:SetTextColor(.56, .6, .7)

        button:SetScript("OnClick", function() if button.key then page.zone = button.key; page.manual = true; page.offset = 0; S.UI_Update() end end)

        page.zoneRows[i] = button

        return button
    end

    page.zoneEmpty = page.zoneBox:CreateFontString(nil, "OVERLAY", S.FONT); page.zoneEmpty:SetPoint("CENTER"); page.zoneEmpty:SetWidth(310); page.zoneEmpty:SetTextColor(.5, .55, .65)

    -- without a synced partner: a link to the Sync tab under that text
    page.toSync = CreateFrame("Button", nil, page.zoneBox); page.toSync:SetPoint("TOP", page.zoneEmpty, "BOTTOM", 0, -4); page.toSync:SetHeight(18)
    page.toSync.label = page.toSync:CreateFontString(nil, "OVERLAY", S.FONT); page.toSync.label:SetPoint("CENTER"); page.toSync.label:SetText("Go to the Sync tab"); page.toSync.label:SetTextColor(1, .82, 0)

    page.toSync:SetWidth((page.toSync.label:GetStringWidth() or 100) + 12); page.toSync:Hide()
    page.toSync:SetScript("OnClick", function() S.UI_Tab("sync") end)
    page.toSync:SetScript("OnEnter", function(self) self.label:SetTextColor(1, 1, 1) end)
    page.toSync:SetScript("OnLeave", function(self) self.label:SetTextColor(1, .82, 0) end)

    -- everything under the zone list hangs off it, so it moves along when the list gets taller
    page.summary = page:CreateFontString(nil, "OVERLAY", S.FONT); page.summary:SetPoint("TOPLEFT", page.zoneBox, "BOTTOMLEFT", 4, -6); page.summary:SetPoint("RIGHT", -4, 0); page.summary:SetJustifyH("LEFT"); page.summary:SetTextColor(.7, .74, .84); page.summary:SetWordWrap(false)

    -- hovering it says what the marks and colours on the chips mean
    page.legend = CreateFrame("Frame", nil, page); page.legend:SetAllPoints(page.summary)

    page.legend:EnableMouse(true)
    page.legend:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine("How far everyone is", 1, 1, 1)

        for _, mark in ipairs(LEGEND) do local c = STATE_COLOR[mark[3]].edge; GameTooltip:AddDoubleLine(mark[1], mark[2], c[1], c[2], c[3], c[1], c[2], c[3]) end

        GameTooltip:Show()
    end)

    page.legend:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- plan list
    local PH = ROW

    page.plan = CreateFrame("Frame", nil, page); page.plan:SetPoint("TOPLEFT", page.zoneBox, "BOTTOMLEFT", 0, -26); page.plan:SetPoint("BOTTOMRIGHT", 0, 30)

    page.plan:EnableMouseWheel(true)
    page.plan:SetScript("OnMouseWheel", function(_, d) page.offset = math.max(0, (page.offset or 0) - d * 3); S.UI_Update() end)

    page.psb = MiniScroll(page.plan, function(off) page.offset = off; S.UI_Update() end)

    page.psb:SetPoint("TOPRIGHT", 0, 0); page.psb:SetPoint("BOTTOMRIGHT", 0, 0)

    page.planRows = {}; page.offset = 0; page.PH = PH

    -- All zones: the stops you've clicked open or shut
    page.unfolded = {}
    page.openChains = {}     -- the quests whose chain you've opened

    -- A Catch-up row, made when first needed
    page.PlanRow = function(i)
        local row = page.planRows[i]

        if row then return row end

        row = CreateFrame("Button", nil, page.plan); row:SetHeight(PH); row:SetPoint("TOPLEFT", 0, -(i - 1) * PH); row:SetPoint("RIGHT", -10, 0)
        row.hl = row:CreateTexture(nil, "HIGHLIGHT"); row.hl:SetAllPoints(); row.hl:SetColorTexture(S.AR, S.AG, S.AB, .1)

        -- the + opens a stop of the path, or the steps of a chain where a partner is ahead; the - closes it
        addFold(row, PH, function()
            if row.leg then page.unfolded[row.leg.key] = not row.leg.open
            elseif row.it then page.openChains[row.it.qid] = not page.openChains[row.it.qid] or nil end

            S.UI_Update()
        end)

        -- from the left: the quest or stop, its level, the step of its chain, and why you can't take it or how many steps a stop has
        row.text = row:CreateFontString(nil, "OVERLAY", S.FONT); row.text:SetPoint("LEFT", 4, 0)
        row.lvl = row:CreateFontString(nil, "OVERLAY", S.FONT); row.lvl:SetPoint("LEFT", row.text, "RIGHT", 5, 0)
        row.step = row:CreateFontString(nil, "OVERLAY", S.FONT); row.step:SetTextColor(.54, .58, .66)
        row.meta = row:CreateFontString(nil, "OVERLAY", S.FONT); row.meta:SetTextColor(.7, .74, .84)

        for _, text in ipairs({ row.text, row.lvl, row.step, row.meta }) do text:SetJustifyH("LEFT"); text:SetWordWrap(false) end

        row.chips = {}

        -- a small "(hide)" right after the "Not available to you (N)" heading: turns on Options > Sync > hide unavailable quests
        row.hide = CreateFrame("Button", nil, row); row.hide:SetPoint("LEFT", row.text, "RIGHT", 4, 0); row.hide:SetHeight(PH)
        row.hide.label = row.hide:CreateFontString(nil, "OVERLAY", S.FONT); row.hide.label:SetPoint("LEFT", 0, 0); row.hide.label:SetText("(hide)"); row.hide.label:SetTextColor(.54, .58, .66)

        row.hide:SetWidth((row.hide.label:GetStringWidth() or 22) + 4); row.hide:Hide()
        row.hide:SetScript("OnClick", function()
            QuestiesBestiesDB.opts.catchupHideUnavailable = true

            msg("Catch-up: unavailable quests are hidden. Options > Sync turns them back on.")

            if QuestiesBestiesDB.catchup then local catchup = QuestiesBestiesDB.catchup; S.CatchupStart(catchup.who, catchup.zone, true) end

            S.UI_Update()
        end)

        row.hide:SetScript("OnEnter", function(self)
            self.label:SetTextColor(.9, .92, 1)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine("Hide unavailable quests", 1, 1, 1)
            GameTooltip:AddLine("Leaves them out here and in the zone counts. Options > Sync turns them back on.", .56, .6, .7, true)
            GameTooltip:Show()
        end)

        row.hide:SetScript("OnLeave", function(self) self.label:SetTextColor(.54, .58, .66); GameTooltip:Hide() end)

        -- a click opens the quest's details beside the main window
        row:SetScript("OnClick", function() if row.it then S.UI_QuestDetails(row.it.qid, row.it) end end)
        row:SetScript("OnEnter", function(self)
            if not row.it then return end

            local item = row.it

            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")

            GameTooltip:AddLine(item.name, 1, 1, 1)
            GameTooltip:AddLine("Quest " .. item.qid .. (item.qlevel and item.qlevel > 0 and ("  ·  level " .. item.qlevel) or "") .. (item.level and item.level > 0 and ("  ·  needs " .. item.level) or ""), .56, .6, .7)

            -- where it starts and ends: the NPC, zone, town or cave and coordinates, or the item that starts it
            local places = not (item.giver and item.turnin) and S.QuestLocations(item.qid) or {}
            local pickup, turnin = item.giver or places.pickup, item.turnin or places.turnin

            if pickup and pickup.kind ~= "item" then GameTooltip:AddDoubleLine("Starts at", S.SpotText(pickup), .56, .6, .7, .9, .92, 1)
            elseif pickup and pickup.kind == "item" then GameTooltip:AddDoubleLine("Starts from an item", pickup.name, .56, .6, .7, .9, .92, 1) end

            if turnin then GameTooltip:AddDoubleLine("Ends at", S.SpotText(turnin), .56, .6, .7, .9, .92, 1) end
            if item.zone and page.zone == S.ALL_ZONES then GameTooltip:AddDoubleLine("Listed under", item.zone, .56, .6, .7, .9, .92, 1) end
            if item.why then GameTooltip:AddLine(item.why, .95, .77, .42, true) end
            if item.state == "locked" and item.afterId then
                local sp = S.PrereqSpot and S.PrereqSpot(item.afterId)

                if sp then GameTooltip:AddDoubleLine("Prerequisite starts at", S.SpotText(sp), .56, .6, .7, .9, .92, 1) end
            end

            local chain = item.state and item.state ~= "other" and S.CatchupChain(S.catchupWho, item.qid, item.chain)

            if chain then GameTooltip:AddLine(("Step %d of %d of its chain"):format(chain.at, #chain), .56, .6, .7) end

            for _, one in ipairs(S.CatchupMembers(S.catchupWho)) do GameTooltip:AddLine(partnerLine(one, item.qid), .7, .74, .84) end

            GameTooltip:Show()
        end)

        row:SetScript("OnLeave", function() GameTooltip:Hide() end)

        -- a click on a stop of the path through every zone shows its quests, or hides them again
        row:HookScript("OnClick", function() if row.leg then page.unfolded[row.leg.key] = not row.leg.open; S.UI_Update() end end)

        page.planRows[i] = row

        return row
    end

    page.planEmpty = page.plan:CreateFontString(nil, "OVERLAY", S.FONT); page.planEmpty:SetPoint("TOP", 0, -30); page.planEmpty:SetWidth(300); page.planEmpty:SetJustifyH("CENTER"); page.planEmpty:SetTextColor(.5, .55, .65)

    -- buttons
    page.start = Button(page, "Start path", 86); page.start:SetPoint("BOTTOMLEFT", 0, 0)   -- same spot and spacing as the Path row

    page.start:SetScript("OnClick", function() if S.catchupWho and page.zone then if S.CatchupStart(S.catchupWho, page.zone) then S.UI_Tab("path") end end end)

    page.map = Button(page, "Show on map", 92); page.map:SetPoint("LEFT", page.start, "RIGHT", 4, 0)

    page.map:SetScript("OnClick", function() if page.zoneInfo then S.UI_ShowMap({ what = "list", who = S.catchupWho, zone = page.zone }) end end)

    page.stop = Button(page, "Stop", 48); page.stop:SetPoint("LEFT", page.map, "RIGHT", 4, 0)

    -- path order: the order your partner did them, or the shortest walk
    page.order = Dropdown(page, 92, function() return S.CatchupOrder(S.catchupWho) == "theirs" and "Their order" or "Shortest" end, function()
        local many = #S.CatchupMembers(S.catchupWho) > 1

        local function pick(v) QuestiesBestiesDB.opts.catchupOrder = v; page.order:Refresh(); if S.catchupLabel and QuestiesBestiesDB.catchup then local catchup = QuestiesBestiesDB.catchup; S.CatchupStart(catchup.who, catchup.zone) end; S.UI_Update() end

        return { { text = "Path order", isTitle = true },
                 { text = many and "Their order (one partner at a time)" or "Their order (how " .. (S.catchupWho and S.PartnerLabel(S.catchupWho) or "they") .. " did it)", disabled = many, checked = S.CatchupOrder(S.catchupWho) == "theirs", func = function() pick("theirs") end },
                 { text = "Shortest route", checked = S.CatchupOrder(S.catchupWho) ~= "theirs", func = function() pick("route") end } }
    end)

    page.order:SetPoint("BOTTOMRIGHT", 0, 0); page.order:SetHeight(21)   -- same height as the buttons it shares the row with
    page.order:HookScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Path order"); GameTooltip:AddLine("Their order: the order your partner finished these quests (they need 6.20 or newer). Shortest route: the nearest next stop each time. Changing it rebuilds a running path.", 1, 1, 1, true); GameTooltip:Show() end)
    page.order:HookScript("OnLeave", function() GameTooltip:Hide() end)
    page.stop:SetScript("OnClick", function() S.StopFollowing(); S.UI_Update() end)
end

-- The room on a row for everything in front of its +
local function rowRoom(page) return page.plan:GetWidth() - 10 - FOLD_W end

-- What chips for these partners say and need: their names on them, how wide yours is ("12/20" fits), and theirs at least ("3/8" fits)
local function chipParts(parent, names)
    local measure = parent.chipMeasure or parent:CreateFontString(nil, "OVERLAY", S.FONT)
    local heads, count, widest = {}, {}, 0

    parent.chipMeasure = measure

    measure:Hide()

    -- How wide a text is
    local function wide(text) measure:SetText(text); return math.ceil(measure:GetStringWidth()) end

    -- first names; a letter of the second one where two have the same
    for i, one in ipairs(names) do local first = S.PartnerLabel(one):match("^%S+") or "?"; heads[i] = first; count[first] = (count[first] or 0) + 1 end
    for i, one in ipairs(names) do
        local more = count[heads[i]] > 1 and S.PartnerLabel(one):match("^%S+%s+([%z\1-\127\194-\244][\128-\191]*)")

        if more then heads[i] = heads[i] .. " " .. more end

        widest = math.max(widest, wide(heads[i]))
    end

    return heads, wide("You") + wide("12/20") + 12, math.min(widest, 74) + wide("3/8") + 12
end

-- Measures the chips that say how far everyone is with a quest: yours first, then the partners'. Theirs are all as wide, so a
-- partner is in the same place under every quest. They're on the quest's own line when that leaves enough room for its name,
-- else on lines of their own under it.
-- Returns { names = the partners, heads = their names on the chips, you =, chip = how wide yours and theirs are,
-- most = how many on a line of their own, or nil on the quest's line, width = what the quest's line loses to them }
local function chipSizes(page)
    local names = S.CatchupMembers(S.catchupWho)
    local heads, you, least = chipParts(page, names)
    local columns = { names = names, heads = heads, you = you }

    local spare = rowRoom(page) - TEXT_X - columns.you - 8 - #names * (least + CHIP_GAP) - NAME_ROOM

    if spare >= 0 then
        columns.chip = least + math.min(12, math.floor(spare / math.max(1, #names)))
        columns.width = columns.you + #names * (columns.chip + CHIP_GAP) + 8
    else
        local room = page.plan:GetWidth() - 10 - CHIP_X - 4 + CHIP_GAP

        columns.most = math.max(1, math.floor(room / (least + CHIP_GAP)))
        columns.chip = math.min(least + 12, math.floor(room / columns.most) - CHIP_GAP)
        columns.you, columns.width = columns.chip, 0
    end

    return columns
end

-- A tick or a short text for a state, as a pair of regions. Colour: { r, g, b }.
local function setMark(mark, state, progress, color)
    mark.text:SetText(markText(state, progress)); mark.text:SetTextColor(color[1], color[2], color[3])
    mark.tick:SetShown(state == "done"); mark.tick:SetVertexColor(color[1], color[2], color[3])
end

-- Makes those regions
local function newMark(parent)
    local mark = { text = parent:CreateFontString(nil, "OVERLAY", S.FONT), tick = parent:CreateTexture(nil, "OVERLAY") }

    mark.text:SetWordWrap(false); mark.tick:SetSize(14, 14); mark.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check"); mark.tick:SetDesaturated(true)

    return mark
end

-- A partner's class colour, or yours without a name; or this class's. A dark one (Shaman) lighter, so it reads on a chip.
local function chipColor(name, class)
    if name then local partner = S.FindPartner(name); class = class or partner and partner.class else class = select(2, UnitClass("player")) end
    if not class then return { .84, .86, .92 } end

    local r, g, b = S.ClassRGB(class)

    if .21 * r + .72 * g + .07 * b < .45 then r, g, b = r + (1 - r) * .3, g + (1 - g) * .3, b + (1 - b) * .3 end

    return { r, g, b }
end

-- How far you are with a quest on the list, like partnerState
local function myState(item)
    local state, progress = S.CatchupState(nil, item.qid)

    if state ~= "none" then return state, progress end

    return (item.canTake or item.state == "ready") and "can" or "cannot"
end

-- Makes a chip
local function newChip(parent)
    local chip = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)

    S.SkinBox(chip, true); chip:SetHeight(16)

    chip.name = chip:CreateFontString(nil, "OVERLAY", S.FONT); chip.name:SetPoint("LEFT", 4, 0); chip.name:SetJustifyH("LEFT"); chip.name:SetWordWrap(false)
    chip.mark = newMark(chip); chip.mark.text:SetPoint("RIGHT", -4, 0); chip.mark.text:SetJustifyH("RIGHT"); chip.mark.tick:SetPoint("RIGHT", -2, 0)

    return chip
end

-- Fills a chip in and shows it: the name on it and its colour, and how far they are
local function paintChip(chip, head, color, state, progress, width)
    local look = STATE_COLOR[state]

    chip:SetWidth(width)
    chip:SetBackdropColor(look.fill[1], look.fill[2], look.fill[3], 1); chip:SetBackdropBorderColor(look.edge[1], look.edge[2], look.edge[3], 1)
    setMark(chip.mark, state, state == "log" and progress or nil, color)

    chip.name:SetText(head); chip.name:SetTextColor(color[1], color[2], color[3])
    chip.name:SetWidth(width - 8 - (state == "done" and 12 or math.ceil(chip.mark.text:GetStringWidth()) + 2))

    chip.state = state; chip:Show()
end

-- The same for a partner and a quest, or for you without a name. head: the name on it.
local function setChip(chip, name, head, item, width)
    local state, progress

    if name then state, progress = partnerState(name, item.qid) else state, progress = myState(item) end

    paintChip(chip, head, chipColor(name), state, progress, width)

    chip.you = name == nil
end

-- Puts chips on a frame from x, y, yours and then the partners', as many on a line as fit in the room. chips: the ones the frame has.
-- paint(chip, name, head, width) fills one in. Returns how high and how wide they are together.
local function layChips(parent, chips, names, x, y, room, paint)
    local heads, you, least = chipParts(parent, names)
    local at, high, most = 0, 16, 0

    for _, chip in ipairs(chips) do chip:Hide() end

    for i = 1, #names + 1 do
        local name, width = names[i - 1], i == 1 and you or least + 12

        if at > 0 and at + width > room then at = 0; high = high + 17 end

        local chip = chips[i] or newChip(parent)

        chips[i] = chip

        chip:ClearAllPoints(); chip:SetPoint("TOPLEFT", x + at, y - high + 16)

        paint(chip, name, name and heads[i - 1] or "You", width)

        at = at + width + CHIP_GAP; most = math.max(most, at - CHIP_GAP)
    end

    return high, most
end

-- The chips under a quest's title in the quest log and the NPC quest window, and in the sample in Options (Status.lua): for you and
-- these partners (S.QuestPartnerStatus; without a quest they are as the list says). Returns how high and how wide they are together.
function S.UI_LogChips(frame, list, qid, room)
    local names, by = {}, {}

    for i, one in ipairs(list) do names[i] = one.who; by[one.who] = one end

    frame.chips = frame.chips or {}

    return layChips(frame, frame.chips, names, 0, 0, room, function(chip, name, head, width)
        local one, state, progress = by[name], nil, nil

        if not qid then state, progress = one and (one.state == "none" and "can" or one.state) or "log", one and one.extra or not one and "3/5" or nil
        elseif name then state, progress = partnerState(name, qid)
        else state, progress = myState({ qid = qid, canTake = true }) end     -- it's in your log, or somebody offers it to you

        -- whether they can pick it up is something only Questie knows
        if qid and one and one.state == "none" and not S.HasQuestie() then state = "cannot" end

        paintChip(chip, head, chipColor(name, one and one.class), state, S.Opt("statusProgress", true) and progress or nil, width)
    end)
end

-- Puts the chips for a quest in a row, from number `from` on: 1 is yours, then the partners. Without a quest they go away.
local function fillChips(r, columns, item, from)
    for _, chip in ipairs(r.chips) do chip:Hide() end

    local last = #columns.names + 1

    for n = from, item and math.min(last, from + (columns.most or last) - 1) or 0 do
        local i, name = n - from + 1, columns.names[n - 1]
        local x = i == 1 and 0 or columns.you + CHIP_GAP + (i - 2) * (columns.chip + CHIP_GAP)

        r.chips[i] = r.chips[i] or newChip(r)

        local chip = r.chips[i]

        chip:ClearAllPoints()

        if columns.most then chip:SetPoint("LEFT", CHIP_X + x, 0) else chip:SetPoint("LEFT", r, "RIGHT", x + 8 - columns.width - FOLD_W, 0) end

        setChip(chip, name, name and columns.heads[n - 1] or "You", item, name and columns.chip or columns.you)
    end
end

-- Chips in a list on a map (Viewer.lua), under a row's text and as many on a line as fit: { names = the partners, heads = their
-- names on the chips, per = how many on a line, wide = how wide one is }
function S.UI_ChipColumns(parent, room)
    local names = S.CatchupMembers(S.catchupWho)
    local heads, you, least = chipParts(parent, names)
    local per = math.max(1, math.min(#names + 1, math.floor((room + CHIP_GAP) / (math.max(you, least) + CHIP_GAP))))

    return { names = names, heads = heads, per = per, wide = math.min(math.max(you, least) + 24, math.floor((room + CHIP_GAP) / per) - CHIP_GAP) }
end

-- Puts a quest's chips in such a row, from x, y. Returns how high they are; nothing without a quest.
function S.UI_RowChips(r, columns, item, x, y)
    local count = item and #columns.names + 1 or 0

    r.chips = r.chips or {}

    for n = 1, count do
        local name = columns.names[n - 1]

        r.chips[n] = r.chips[n] or newChip(r)

        r.chips[n]:ClearAllPoints(); r.chips[n]:SetPoint("TOPLEFT", x + (n - 1) % columns.per * (columns.wide + CHIP_GAP), -y - math.floor((n - 1) / columns.per) * 18)

        setChip(r.chips[n], name, name and columns.heads[n - 1] or "You", item, columns.wide)
    end

    return math.ceil(count / columns.per) * 18 + (count > 0 and 2 or 0)
end

-- The steps of a quest's chain where a partner is ahead: they did it, or have it in their log, and you haven't done it.
-- Returns { { it = the step, step = its number }, ... }, or nil without any.
local function stepsAhead(names, chain)
    local ahead = {}

    for k, step in ipairs(chain or {}) do
        local theirs = false

        if k ~= chain.at and not S.IsFlaggedDone(step.qid) then for _, one in ipairs(names) do theirs = theirs or S.CatchupState(one, step.qid) ~= "none" end end
        if theirs then ahead[#ahead + 1] = { it = step, step = k } end
    end

    return #ahead > 0 and ahead or nil
end

-- Shows a row's + (closed) or - (open) and the bar behind it, or neither for nil
local function setFold(r, open)
    local atlas = C_Texture and C_Texture.GetAtlasInfo
    local framed = open ~= nil and (atlas and atlas("common-button-list-collapseExpand")) ~= nil

    r.fold:SetShown(open ~= nil)

    for _, texture in ipairs({ r.bar, r.barGlow }) do
        if framed then texture:SetAtlas("common-button-list-collapseExpand") end

        texture:SetShown(framed)
    end

    if framed then r.hl:SetAlpha(0) end
    if open == nil then return end

    local plus, own = atlas and atlas("common-button-list-plus"), atlas and atlas("common-button-list-" .. (open and "minus" or "plus"))

    for _, texture in ipairs({ r.fold.icon, r.fold.glow }) do
        if plus and own and texture:SetAtlas(open and "common-button-list-minus" or "common-button-list-plus") ~= false then
            -- both by the size of the +, so the - keeps its shape
            local scale = 14 / math.max(plus.width, plus.height)

            texture:SetSize(own.width * scale, own.height * scale)
        else texture:SetTexture("Interface\\Buttons\\UI-" .. (open and "Minus" or "Plus") .. "Button-Up"); texture:SetSize(14, 14) end
    end
end

-- Puts a row's texts behind each other: the name, its level, "step 2 of 4" and why you can't take the quest, or for a stop how
-- many steps it has, in a column. The step gets shorter, "2 of 4", or is left out when the others need the room (it's in the
-- tooltip too), then the name and the reason are cut. columns: what the chips take, or nil without them.
local function fitRow(page, r, columns, x, name, level, step, meta, column)
    local free = rowRoom(page) - x - (columns and columns.width or 0)

    r.text:SetPoint("LEFT", x, 0); r.text:SetText(name); r.text:SetWidth(0)
    r.lvl:SetText((level or "") ~= "" and "(" .. level .. ")" or ""); r.step:SetText(step or ""); r.meta:SetText(meta or "")

    -- How wide a text is with the space before it, or 0 without one
    local function wide(text, gap) return (text:GetText() or "") ~= "" and math.ceil(text:GetStringWidth()) + gap or 0 end

    local nameW, levelW, metaW, stepW = wide(r.text, 1), wide(r.lvl, 5), wide(r.meta, 9), 0

    for _, text in ipairs(step and { step, (step:gsub("^step ", "")), "" } or {}) do
        r.step:SetText(text); stepW = wide(r.step, 8)

        if nameW + levelW + stepW + metaW <= free then break end
    end

    nameW = math.max(20, math.min(nameW, free - levelW - stepW - math.min(metaW, free * .45)))

    local at = x + nameW + levelW

    r.text:SetWidth(nameW)
    r.step:SetPoint("LEFT", at + 8, 0)
    r.meta:SetPoint("LEFT", math.max(at + stepW + 8, column or 0), 0); r.meta:SetPoint("RIGHT", -FOLD_W - (columns and columns.width or 0), 0)
end

-- A quest's level in the game's difficulty colour, like the quest log; one that scales with you shows the level it needs, red
-- when that's above yours. Colour-blind mode puts a ! behind a quest you're too low for.
local function levelText(item)
    local color, level = S.QuestLevelColor(item.qlevel), item.level or 0
    local tooHigh = level > (UnitLevel("player") or 0)
    local mark = tooHigh and S.ColorBlind() and "!" or ""

    if color then return color .. item.qlevel .. mark .. "|r" end
    if level <= 0 then return "" end

    return tooHigh and "|cffff9b92" .. level .. mark .. "|r" or tostring(level)
end

-- Fills the Catch-up tab
local function UpdateCatchup(page)
    fitWindow(); main.right:SetText("")

    local who = whoToCatch()
    local columns = chipSizes(page)

    page.who:Refresh(); page.order:Refresh()
    page.searchHint:SetShown(page.search:GetText() == "" and not page.search:HasFocus())

    for _, r in ipairs(page.zoneRows) do r:Hide() end

    page.zsb:Hide()

    for _, r in ipairs(page.planRows) do r:Hide() end

    page.psb:Hide()

    page.zoneInfo = nil

    page.toSync:Hide()

    local zones = who and S.CatchupZones(who)
    local taller = extraHeight()

    -- a third of a taller window goes to the zone list, as long as there are zones to fill it
    page.zoneVisible = math.max(page.ZN, math.min(page.ZN + math.floor(taller / 3 / page.ZH), zones and #zones or 0))

    page.zoneBox:SetHeight(page.zoneVisible * page.ZH + 4)

    if not S.HasAddon("Questie") or (who and zones == nil) then
        page.zoneEmpty:SetText("|cffffd100Catch-up needs Questie|r\nIt reads Questie's quest database to work out what you're missing. Install or enable Questie, then /reload. Sync and Compare work without it."); page.zoneEmpty:Show()
        page.summary:SetText(""); page.planEmpty:SetText(""); page.start:SetEnabled(false); page.map:SetEnabled(false); page.stop:SetShown(S.catchupLabel ~= nil)

        return
    end

    if not who then
        page.zoneEmpty:SetText("Sync with a partner first. Their quests show up here."); page.zoneEmpty:Show(); page.toSync:Show()
        page.summary:SetText(""); page.planEmpty:SetText(""); page.start:SetEnabled(false); page.map:SetEnabled(false); page.stop:SetShown(S.catchupLabel ~= nil)

        return
    end

    -- filter
    local q = (page.search:GetText() or ""):lower():gsub("^%s+", "")
    local shown = {}

    for _, zone in ipairs(zones) do if q == "" or zone.name:lower():find(q, 1, true) then shown[#shown + 1] = zone end end

    page.firstZone = shown[1] and shown[1].key or nil

    -- the first row is "All zones", one path through every zone, and it stays there when the list scrolls
    local everywhere = q == "" and #zones > 1 and { key = S.ALL_ZONES, name = "All zones", count = 0 } or nil

    if everywhere then
        for _, zone in ipairs(zones) do everywhere.count = everywhere.count + zone.count end

        table.insert(shown, 1, everywhere)
    end

    -- keep the chosen zone if it's still in the list; only pick a new one when the search filtered it out
    if page.follow and q == "" then
        local catchup = QuestiesBestiesDB.catchup
        local here = S.CatchupHere(zones)

        -- on a path through every zone that's the one to show, whichever zone you're in
        if S.catchupLabel and catchup and catchup.who == who and catchup.zone == S.ALL_ZONES and everywhere then here = everywhere end
        if here and here.key ~= page.zone then page.zone = here.key; page.offset = 0 end
        if here then page.scrollToSel = true end
    end

    page.follow = nil

    local selIdx

    for k, zone in ipairs(shown) do if zone.key == page.zone then selIdx = k end end

    if not selIdx and q ~= "" and shown[1] then page.zone = shown[1].key; page.offset = 0; selIdx = 1 end
    if page.scrollToSel and selIdx then page.zoneOffset = selIdx - (everywhere and 2 or 1) end

    page.scrollToSel = nil
    page.zoneOffset = math.max(0, math.min(page.zoneOffset or 0, math.max(0, #shown - page.zoneVisible)))

    if #shown == 0 then
        page.zoneEmpty:SetText(#zones == 0 and ("You're caught up with " .. (#columns.names > 1 and "your " or "") .. S.CatchupLabel(who) .. " everywhere.") or "No zone matches that."); page.zoneEmpty:Show()
    else page.zoneEmpty:Hide() end
    local have = false

    for i = 1, page.zoneVisible do
        local zone = shown[page.zoneOffset + i]
        local r = page.ZoneRow(i)

        if i == 1 and everywhere then zone = everywhere end

        if zone then
            r.key = zone.key; r.text:SetText(zoneLabel(zone)); r.n:SetText(zone.count .. " to catch up")

            local left = math.max(COUNT_X, 6 + math.ceil(r.text:GetStringWidth()) + 10)

            r.n:SetPoint("LEFT", left, 0)

            -- a long name at a big font: only the number
            if r:GetWidth() > 0 and left + r.n:GetStringWidth() + 4 > r:GetWidth() then r.n:SetText(zone.count) end

            r.sel:SetShown(page.zone == zone.key)

            if page.zone == zone.key then have = true end

            r:Show()
        end
    end

    page.zsb:Set(page.zoneOffset, page.zoneVisible, #shown)

    -- nothing chosen and you're not standing in a listed zone: the first one
    if (not page.zone or not selIdx) and shown[1] then
        local pick = page.firstZone

        if pick ~= page.zone then page.zone = pick; page.offset = 0; for i = 1, #page.zoneRows do local r = page.zoneRows[i]; r.sel:SetShown(r:IsShown() and r.key == pick) end end
    end

    local plan = page.zone and S.CatchupPlan(who, page.zone)

    if not plan then
        page.summary:SetText(""); page.planEmpty:SetText(#zones == 0 and "" or "Pick a zone above."); page.start:SetEnabled(false); page.map:SetEnabled(false); page.stop:SetShown(S.catchupLabel ~= nil)

        return
    end

    page.zoneInfo = plan.zone

    if plan.zone.key == S.ALL_ZONES then
        local stops = plan.legs and #plan.legs or 0

        page.summary:SetText(("|cffd6dbe8All zones|r: %d quest%s to go.%s"):format(plan.total, plan.total == 1 and "" or "s", stops > 0 and ("  " .. S.TEXT_HEX .. "The path has %d stop%s:|r"):format(stops, stops == 1 and "" or "s") or ""))
    else page.summary:SetText(("|cffd6dbe8%s|r: %s finished %d here, you finished %d.  " .. S.TEXT_HEX .. "%d to go.|r"):format(plan.zone.name, #columns.names > 1 and "they" or S.PartnerLabel(who), plan.theirs, plan.mine, plan.total)) end

    -- flat rows
    local flat = {}
    local n = 0

    -- Adds a quest's row, its text x from the left, and lines for the chips under it when they don't fit on it
    local function put(row)
        flat[#flat + 1] = row

        if columns.most then for from = 1, #columns.names + 1, columns.most do flat[#flat + 1] = { it = row.it, chips = from } end end
    end

    for _, group in ipairs(plan.groups) do
        flat[#flat + 1] = { header = group }

        for _, item in ipairs(group.items) do
            local row = { it = item, n = n + 1, x = TEXT_X }

            n = n + 1; put(row)

            -- opened: the steps of its chain where a partner is ahead under it
            if group.key ~= "other" and page.openChains[item.qid] then
                row.open = stepsAhead(columns.names, S.CatchupChain(who, item.qid, item.chain))

                for _, step in ipairs(row.open or {}) do step.x = 20; put(step) end
            end
        end
    end

    -- all zones: the stops in the order the path takes them, each with its quests when it's open (the first one is, to begin with)
    local seen = {}

    for i, leg in ipairs(plan.legs or {}) do
        seen[leg.map] = (seen[leg.map] or 0) + 1

        local stop = { key = leg.map .. ":" .. seen[leg.map] }

        stop.open = page.unfolded[stop.key]

        if stop.open == nil then stop.open = i == 1 end

        flat[#flat + 1] = { leg = leg, n = i, stop = stop }

        if stop.open then for _, item in ipairs(leg.quests or {}) do put({ it = item, atStop = true, x = 20 }) end end
    end

    local visible = math.floor((page.plan:GetHeight() or 200) / page.PH)

    page.offset = math.max(0, math.min(page.offset or 0, math.max(0, #flat - visible)))

    for i = 1, visible do
        local row = flat[page.offset + i]

        if not row then break end

        local r = page.PlanRow(i)

        local item = row.it

        r.it, r.leg = item, row.stop
        r.chainStep, r.chipLine = row.step, row.chips

        r.hide:SetShown(row.header ~= nil and row.header.key == "other")
        r.hl:SetAlpha(row.header and 0 or 1)
        setFold(r, nil)

        if row.chips then fitRow(page, r, nil, 4, "")
        elseif row.header then
            fitRow(page, r, nil, 4, "|cffffd100" .. row.header.title .. " (" .. #row.header.items .. ")|r")
        elseif row.leg then
            local leg = row.leg

            fitRow(page, r, nil, TEXT_X, row.n .. ".  |cfff3c56b" .. leg.title .. "|r", spanText(leg.levels), nil, ("%d step%s"):format(#leg.steps, #leg.steps == 1 and "" or "s"), COUNT_X)
            setFold(r, row.stop.open)
        elseif row.step then
            -- a step of an open chain, with its zone when that's another one
            fitRow(page, r, columns, row.x, S.TEXT_HEX .. row.step .. ".  " .. item.name .. "|r", levelText(item), nil, item.zone and item.zone ~= plan.zone.name and item.zone or nil)
        elseif row.atStop then
            fitRow(page, r, columns, row.x, S.TEXT_HEX .. item.name .. "|r", levelText(item))
        else
            local chain = item.state ~= "other" and S.CatchupChain(who, item.qid, item.chain)
            local why = item.state ~= "ready" and item.state ~= "inlog" and item.why or nil

            fitRow(page, r, columns, row.x, S.TEXT_HEX .. row.n .. ".  " .. item.name .. "|r", levelText(item), chain and ("step %d of %d"):format(chain.at, #chain) or nil, why)

            if row.open or chain and stepsAhead(columns.names, chain) then setFold(r, row.open ~= nil) end
        end

        fillChips(r, columns, (row.chips or not columns.most) and item, row.chips or 1)

        r:Show()
    end

    page.psb:Set(page.offset, visible, #flat)
    page.planEmpty:SetText(#flat > 0 and "" or plan.zone.key ~= S.ALL_ZONES and "Nothing to catch up on here." or plan.legs and "Nothing you can do right now." or "Working out the path...")

    local active = QuestiesBestiesDB.catchup and QuestiesBestiesDB.catchup.who == who and QuestiesBestiesDB.catchup.zone == page.zone

    page.start:SetEnabled(plan.total > 0); page.start:SetText(active and "Restart" or "Start path")
    page.map:SetEnabled(plan.zone.map ~= nil or plan.legs ~= nil)
    page.stop:SetShown(S.catchupLabel ~= nil)
end

---------------------------------------------------------------------------
-- What the Map tab shows: the Catch-up list or the catch-up path you're on, as numbered pins, or one quest's places.
-- Its tag says which: { what = "list", who =, zone = }, { what = "path" }, { what = "quest" } or { what = "none" }, plus sig, to
-- spot changes.
---------------------------------------------------------------------------
-- The Catch-up list as places, with the numbers its rows have: where to pick a quest up, or hand it in once it's in your
-- log. Faded when it can't be done yet. "Not available to you" has numbers in the list but no places here.
local function listPlaces(plan)
    local here, elsewhere, n = {}, {}, 0

    for _, group in ipairs(plan.groups) do
        for _, item in ipairs(group.items) do
            n = n + 1

            if group.key ~= "other" then
                local quest = S.log[item.qid]
                local sp = item.giver

                if quest then sp = item.turnin elseif not sp then sp = S.QuestLocations(item.qid).pickup end

                local p = { kind = quest and "turnin" or "pickup", qid = item.qid, quest = item.name, n = n, item = item }

                p.npc = sp and (sp.kind == "item" and ("starts from an item: " .. sp.name) or sp.name) or "Questie doesn't know where"
                p.later = item.state ~= "ready" and not (quest and quest.complete)
                p.note = p.later and item.why or nil

                if sp and sp.map and sp.x then p.map, p.spawns = sp.map, { { x = sp.x, y = sp.y } } end

                local out = p.map == plan.zone.map and here or elsewhere

                out[#out + 1] = p
            end
        end
    end

    for _, p in ipairs(elsewhere) do here[#here + 1] = p end

    return here
end

-- The steps left on the path as places, with their step numbers and a line from each to the next in the same zone. With the
-- All zones list: the steps it would take, with the numbers of its stops.
local function pathPlaces(plan)
    local places, last, steps = {}, nil, {}

    for n, leg in ipairs(plan and plan.legs or {}) do for _, step in ipairs(leg.steps) do steps[#steps + 1] = { step = step, n = n } end end
    for i = S.CurrentIndex(), plan and 0 or #S.steps do if not QuestiesBestiesDB.manual[i] then steps[#steps + 1] = { step = S.steps[i], n = i } end end

    -- Adds a stop
    local function add(i, step, kind, npc, map, x, y)
        local p = { kind = kind, qid = step.qid, quest = step.quest, npc = npc, n = i }

        if map and x then
            p.map, p.spawns = map, { { x = x, y = y } }

            if last and last.map == map then p.paths = { { { x = last.x, y = last.y }, { x = x, y = y } } } end

            last = { map = map, x = x, y = y }
        end

        places[#places + 1] = p
    end

    for _, one in ipairs(steps) do
        local step, i = one.step, one.n

        if not S.StepSatisfied(step) then
            if step.kind == "deliver" then
                local from, to = (step.npc or ""):match("^(.-) >> (.*)$")

                if not S.log[step.qid] then add(i, step, "pickup", from, step.map, step.x, step.y) end

                add(i, step, "turnin", to, step.tmap, step.tx, step.ty)
            else add(i, step, step.kind, step.npc, step.map, step.x, step.y) end
        end
    end

    return places
end

-- What to show for a tag: title, places, the map to open on, and what to say when there are no places; nil when there's no such list or path any more
local function listMapContent(tag)
    local title, places, map
    local note = "Nothing left to show."

    if tag.what == "none" then return "Map", {}, nil, "Your path shows here, or the list of the Catch-up tab."
    elseif tag.what == "path" then
        if not S.catchupLabel then return nil end

        title, places = S.catchupLabel, pathPlaces()
    else
        local plan = S.CatchupPlan(tag.who, tag.zone)

        if not plan then return nil end

        title, map = "Catch up to " .. S.CatchupLabel(tag.who) .. ": " .. plan.zone.name, plan.zone.map

        if tag.zone == S.ALL_ZONES then places, note = pathPlaces(plan), not plan.legs and "Working out the path..." or nil else places = listPlaces(plan) end
    end

    -- open on the first zone that has something, the list's own zone if it does (its places come first)
    for _, p in ipairs(places) do if p.map then map = p.map break end end

    local bits = {}

    for _, p in ipairs(places) do
        bits[#bits + 1] = table.concat({ p.kind, p.qid or 0, p.n, p.later and "later" or "now", p.map or 0, p.spawns and p.spawns[1].x or 0, p.spawns and p.spawns[1].y or 0, p.note or "" }, ":")
    end

    tag.sig = title .. "|" .. table.concat(bits, "|")

    return title, places, map, note
end

-- What our tab on the game's map shows (Viewer.lua) while that map has this zone: your path, else what there is to catch up on there,
-- else the zones that have something. { title =, places = see S.ViewerShowPlaces; one with open = a map leads to that zone, note =,
-- start = the zone key Start path takes, chips = with everyone's chips }
function S.UI_GameMap(map, onPath)
    local who = whoToCatch()

    if onPath then return { title = S.catchupLabel, places = pathPlaces(), note = "Nothing left to do." } end

    local zones = who and S.CatchupZones(who)

    if not S.HasAddon("Questie") or who and not zones then return { places = {}, note = "Catch-up needs Questie." } end
    if not who then return { places = {}, note = "Sync with a partner first. Their quests show up here." } end

    local here

    for _, zone in ipairs(zones) do if zone.map == map and (not here or zone.count > here.count) then here = zone end end

    if here then
        return { title = zoneLabel(here) .. S.TEXT_HEX .. "  " .. here.count .. " to go|r", places = listPlaces(S.CatchupPlan(who, here.key)), note = "Nothing you can do here.", start = here.key, chips = true }
    end

    local places = {}

    for _, zone in ipairs(zones) do places[#places + 1] = { under = "Zones", quest = zoneLabel(zone) .. S.TEXT_HEX .. "  " .. zone.count .. " to catch up|r", open = zone.map } end

    return { title = #zones > 0 and "Nothing to catch up on here" or "", places = places, note = "You're caught up with " .. S.CatchupLabel(who) .. " everywhere.",
        start = #zones > 1 and S.ALL_ZONES or zones[1] and zones[1].key or nil }
end

-- Opens the main window on the Catch-up tab with this zone, or without one on your path
function S.UI_ShowCatchup(zone)
    main:Show(); S.UI_Tab(zone and "catchup" or "path")

    if zone then pages.catchup.zone, pages.catchup.manual, pages.catchup.scrollToSel = zone, true, true; S.UI_Update() end
end

-- The Catch-up list's tag: its partners and zone, also when that tab hasn't been open yet. nil without a zone to show.
local function listTag()
    local page = built("catchup")

    UpdateCatchup(page)

    return page.zoneInfo and (page.zoneInfo.map or page.zone == S.ALL_ZONES) and { what = "list", who = S.catchupWho, zone = page.zone } or nil
end

local function sameTag(a, b) return a and b and a.what == b.what and a.who == b.who and a.zone == b.zone end

-- Fills the Map tab: with what a tag says, else with the path you're on, else the Catch-up list. What it shows already keeps
-- its zone and zoom.
local function fillMap(tag)
    built("map")

    tag = tag or S.catchupLabel and { what = "path" } or listTag() or { what = "none" }

    local was = S.ViewerTag()
    local title, places, map, note = listMapContent(tag)

    if not title then tag = { what = "none" }; title, places, map, note = listMapContent(tag) end
    if sameTag(tag, was) and not was.empty then map = nil else map = map or C_Map.GetBestMapForUnit("player") end

    tag.empty = #places == 0

    S.ViewerShowPlaces(title, places, map, tag, note)
end

-- Opens the Map tab, on what a tag says if you give one
function S.UI_ShowMap(tag) fillMap(tag); main:Show(); S.UI_Tab("map") end

-- The minimap button's right-click, /qb map and the key binding: the Map tab, or closed again when it's open
function S.UI_PathMap() if main:IsShown() and current == "map" then main:Hide() else S.UI_ShowMap() end end

-- A click on the tab itself: it's about what you were looking at, the path or the Catch-up list
local function clickMapTab()
    local tag = S.ViewerTag()

    if current == "path" and S.catchupLabel then fillMap({ what = "path" })
    elseif current == "catchup" then fillMap(listTag())
    elseif not tag or current == "map" and tag.what == "quest" then fillMap() end
end

---------------------------------------------------------------------------
-- Quest details: a chip for you and each partner, levels, reason and chain, what the quest asks and gives, then where it starts
-- and ends, each with a small map (click it for the Map tab). The place line puts the arrow there.
---------------------------------------------------------------------------
local details
local DETAILS_W, MAP_W, MAP_H = 330, 306, 160
local MAP_MIN, BODY_MIN = 90, 60   -- the lowest the maps and the full text get when the window wouldn't fit the screen

-- A quest's places for the full map: pick-up and hand-in with every spawn and path
local function detailPlaces(qid, quest, locs)
    local out = {}

    for _, kind in ipairs({ "pickup", "turnin" }) do
        local loc = locs[kind]

        if loc and loc.map and loc.spawns and #loc.spawns > 0 then
            out[#out + 1] = { kind = kind, qid = qid, quest = quest, npc = loc.name, map = loc.map, spawns = loc.spawns, paths = loc.paths }
        end
    end

    return out
end

-- Builds the details window: the quest's name, chips, info lines, summary, full text, rewards, and two place blocks (place line and small map)
local function buildDetails()
    details = Window("QuestiesBestiesDetails", DETAILS_W, 480, "Quest details")
    details.name = details:CreateFontString(nil, "OVERLAY", "GameFontNormal"); details.name:SetPoint("TOPLEFT", 12, -38); details.name:SetWidth(DETAILS_W - 24); details.name:SetJustifyH("LEFT")

    -- A paragraph of the window
    local function text(r, g, b)
        local line = details:CreateFontString(nil, "OVERLAY", S.FONT)

        line:SetWidth(DETAILS_W - 24); line:SetJustifyH("LEFT"); line:SetTextColor(r, g, b)

        return line
    end

    details.info, details.summary = text(.7, .74, .84), text(.84, .86, .92)
    details.rewards, details.choose = text(.84, .86, .92), text(.7, .74, .84)

    details.choose:SetText("Choose one:")

    details.chips, details.items, details.blocks = {}, {}, {}

    -- the full text folds out under a bar, and scrolls when it's longer than there's room for
    -- Opens or closes it; it stays that way for the next quest
    local function toggle() details.open = not details.open; S.UI_Update() end

    local more = CreateFrame("Button", nil, details); more:SetSize(DETAILS_W - 24, ROW)

    more.hl = more:CreateTexture(nil, "HIGHLIGHT"); more.hl:SetAllPoints(); more.hl:SetColorTexture(S.AR, S.AG, S.AB, .1)

    addFold(more, ROW, toggle); more:SetScript("OnClick", toggle)

    more.text = more:CreateFontString(nil, "OVERLAY", S.FONT); more.text:SetPoint("LEFT", TEXT_X, 0); more.text:SetText("Full text"); more.text:SetTextColor(1, .82, 0)

    local body = CreateFrame("ScrollFrame", nil, details); body:SetWidth(DETAILS_W - 24)

    body.page = CreateFrame("Frame", nil, body); body.page:SetSize(DETAILS_W - 24, 10); body:SetScrollChild(body.page)
    body.text = body.page:CreateFontString(nil, "OVERLAY", S.FONT); body.text:SetPoint("TOPLEFT", TEXT_X, 0); body.text:SetWidth(DETAILS_W - 24 - TEXT_X - 12); body.text:SetJustifyH("LEFT"); body.text:SetTextColor(.84, .86, .92)
    body.offset = 0

    -- Scrolls the text to a spot, in pixels from its top
    function body:Go(offset)
        local high, total = self:GetHeight(), self.page:GetHeight()

        self.offset = math.max(0, math.min(offset, total - high))

        self:SetVerticalScroll(self.offset); self.scroll:Set(self.offset, high, total)
    end

    body.scroll = MiniScroll(details, function(offset) body:Go(offset) end)

    body.scroll:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0); body.scroll:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    body:EnableMouseWheel(true); body:SetScript("OnMouseWheel", function(self, delta) self:Go(self.offset - delta * 24) end)

    details.more, details.body = more, body

    for i = 1, 2 do
        local block = CreateFrame("Frame", nil, details); block:SetWidth(DETAILS_W - 24)

        block.head = CreateFrame("Button", nil, block); block.head:SetPoint("TOPLEFT", 0, 0); block.head:SetPoint("RIGHT", 0, 0); block.head:SetHeight(18)
        block.hl = block.head:CreateTexture(nil, "HIGHLIGHT"); block.hl:SetAllPoints(); block.hl:SetColorTexture(S.AR, S.AG, S.AB, .14)
        block.text = block.head:CreateFontString(nil, "OVERLAY", S.FONT); block.text:SetPoint("TOPLEFT", 2, -2); block.text:SetWidth(DETAILS_W - 28)

        block.text:SetJustifyH("LEFT"); block.text:SetTextColor(.84, .86, .92)

        block.map = S.ZoneMap(block, MAP_W, MAP_H)

        -- the place line puts the arrow on it: TomTom, else the game's own waypoint
        block.head:SetScript("OnClick", function()
            local loc = block.loc

            if not (loc and loc.map and loc.x) then return end

            S.SetWaypoint({ kind = block.kind, qid = details.qid, quest = details.quest, npc = loc.name, map = loc.map, x = loc.x, y = loc.y })
            msg("Arrow set: " .. block.label .. ", " .. loc.name .. ".")
        end)

        details.blocks[i] = block
    end

    details:Hide()
end

-- A reward's button in the details window, made when first needed: icon and name; hovering shows the item
local function rewardItem(i)
    local button = details.items[i]

    if button then return button end

    button = CreateFrame("Button", nil, details); button:SetSize((DETAILS_W - 30) / 2, 20)
    button.icon = button:CreateTexture(nil, "ARTWORK"); button.icon:SetSize(18, 18); button.icon:SetPoint("LEFT", 0, 0)
    button.text = button:CreateFontString(nil, "OVERLAY", S.FONT); button.text:SetPoint("LEFT", button.icon, "RIGHT", 5, 0); button.text:SetPoint("RIGHT", 0, 0); button.text:SetJustifyH("LEFT"); button.text:SetWordWrap(false)
    button.hl = button:CreateTexture(nil, "HIGHLIGHT"); button.hl:SetAllPoints(); button.hl:SetColorTexture(S.AR, S.AG, S.AB, .14)

    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")

        if not (self.item.id and pcall(GameTooltip.SetItemByID, GameTooltip, self.item.id)) then GameTooltip:AddLine(self.item.name) end

        GameTooltip:Show()
    end)

    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    details.items[i] = button

    return button
end

-- Reads the rewards again; true when something changed (the game gets the items from the server)
local function readRewards()
    local rewards = S.QuestRewards(details.qid)
    local bits = {}

    if rewards.xp > 0 then bits[1] = ("|cffd6dbe8%s|r XP"):format(BreakUpLargeNumbers and BreakUpLargeNumbers(rewards.xp) or rewards.xp) end
    if rewards.money > 0 then bits[#bits + 1] = GetMoneyString and GetMoneyString(rewards.money) or ("%dg %ds %dc"):format(rewards.money / 10000, rewards.money / 100 % 100, rewards.money % 100) end

    for _, rep in ipairs(rewards.rep) do bits[#bits + 1] = ("%s%d %s"):format(rep.value > 0 and "+" or "", rep.value, rep.name) end

    local line, sig = table.concat(bits, "  ·  "), {}

    for _, list in ipairs({ rewards.items, rewards.choices }) do for _, item in ipairs(list) do sig[#sig + 1] = item.name .. ":" .. (item.count or 1) end sig[#sig + 1] = "/" end

    sig = details.qid .. line .. table.concat(sig, ",")

    if sig == details.rewardSig then return false end

    details.rewardSig, details.gives = sig, rewards

    details.rewards:SetText((line ~= "" or #rewards.items + #rewards.choices > 0) and ("|cffffd100Rewards|r  " .. line) or "")

    return true
end

-- Fills in the chips for the quest in the details window, as many on a line as fit; how high they are together
local function fillDetailChips(y)
    local facts = S.QuestFacts(details.qid)

    return layChips(details, details.chips, S.CatchupMembers(details.who), 12, y, DETAILS_W - 24, function(chip, name, head, width)
        setChip(chip, name, head, { qid = details.qid, canTake = facts.canTake }, width)

        -- hovering a partner's says it in words, with why they can't pick it up
        chip:EnableMouse(name ~= nil)
        chip:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(partnerLine(name, details.qid), .7, .74, .84); GameTooltip:Show() end)
        chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end) - 2
end

-- Puts the parts of the details window under each other, each as high as what's in it, and gives the window its height. The
-- full text and the maps share what's left of the screen.
local function layoutDetails()
    local more, body = details.more, details.body
    local story = S.QuestText(details.qid)
    local y, rest, maps = 0, 0, 0

    more:SetShown(story ~= nil); body.text:SetText(story or "")
    setFold(more, details.open == true)

    -- Puts a paragraph there, if it says something
    local function put(text, gap)
        local filled = (text:GetText() or "") ~= ""

        text:SetShown(filled)

        if filled then text:ClearAllPoints(); text:SetPoint("TOPLEFT", 12, y); y = y - (text:GetStringHeight() or 12) - gap end
    end

    -- Puts a list of items there, two on a line, from button number `first` on
    local function putItems(list, first)
        for i, item in ipairs(list) do
            local button = rewardItem(first + i - 1)
            local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality or 1] or { r = 1, g = 1, b = 1 }

            button.item = item

            button.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark"); button.text:SetText(item.name .. (item.count > 1 and (" x" .. item.count) or "")); button.text:SetTextColor(color.r, color.g, color.b)
            button:ClearAllPoints(); button:SetPoint("TOPLEFT", 12 + (i - 1) % 2 * ((DETAILS_W - 30) / 2 + 6), y - math.floor((i - 1) / 2) * 21); button:Show()
        end

        y = y - math.ceil(#list / 2) * 21 - (#list > 0 and 4 or 0)
    end

    -- Puts everything above the places there, with so much height for the full text
    local function stack(high)
        local gives = details.gives

        y = -38 - (details.name:GetStringHeight() or 14) - 6
        y = y - fillDetailChips(y) - 7

        put(details.info, 8); put(details.summary, 8)

        if story then more:ClearAllPoints(); more:SetPoint("TOPLEFT", 12, y); y = y - 18 - (high > 0 and 4 or 8) end
        if high > 0 then body:ClearAllPoints(); body:SetPoint("TOPLEFT", 12, y); body:SetHeight(high); y = y - high - 8 end

        for _, button in ipairs(details.items) do button:Hide() end

        put(details.rewards, 6); putItems(gives.items, 1)
        details.choose:SetShown(#gives.choices > 0)

        if #gives.choices > 0 then put(details.choose, 4); putItems(gives.choices, #gives.items + 1) end

        y = y - 4
    end

    for _, block in ipairs(details.blocks) do
        if block:IsShown() then
            rest = rest + block.head:GetHeight() + 8

            if block.map:IsShown() then rest = rest + 6; maps = maps + 1 end
        end
    end

    local room = select(2, screenSize(details)) - 6 - rest
    local open = story ~= nil and details.open == true

    stack(0)
    body:SetShown(open)

    if open then
        local high = math.ceil(body.text:GetStringHeight() or 12) + 2

        -- lower maps first, then a text that scrolls
        stack(math.min(high, math.max(BODY_MIN, math.floor(room + y - maps * MAP_MIN) - 4)))
        body.page:SetHeight(high); body:Go(body.offset)
    else body.scroll:Hide() end

    local mapH = math.max(MAP_MIN, math.min(MAP_H, math.floor((room + y) / math.max(1, maps))))

    for _, block in ipairs(details.blocks) do
        if block:IsShown() then
            local h = block.head:GetHeight() + (block.map:IsShown() and mapH + 6 or 0)

            if block.map:IsShown() and block.mapH ~= mapH then block.mapH = mapH; block.map:SetMapHeight(mapH); block.show() end

            block:SetHeight(h); block:ClearAllPoints(); block:SetPoint("TOPLEFT", details, "TOPLEFT", 12, y)

            y = y - h - 8
        end
    end

    details:SetHeight(-y + 6)
end

-- Keeps the open details window in step: the chips, and the full text once the quest is in your log
local function refreshDetails() if details and details:IsShown() then layoutDetails() end end

-- Shows a quest in the details window, or closes it when it already shows that quest. item: its Catch-up row, if any.
function S.UI_QuestDetails(qid, item)
    if not qid then return end
    if not details then buildDetails() end
    if details:IsShown() and details.qid == qid then details:Hide() return end

    local quest = (item and item.name) or S.QuestName(qid) or ("Quest " .. qid)
    local facts = S.QuestFacts and S.QuestFacts(qid) or { level = 0, qlevel = 0 }
    local locs = S.QuestLocations and S.QuestLocations(qid) or {}
    local qlevel = (item and item.qlevel) or facts.qlevel or 0
    local need = (item and item.level) or facts.level or 0
    local color = S.QuestLevelColor and S.QuestLevelColor(qlevel)
    local levelText = qlevel > 0 and ("  ·  level " .. (color or "") .. qlevel .. (color and "|r" or "")) or ""
    local lines = { "Quest " .. qid .. levelText .. (need > 0 and ("  ·  needs " .. need) or "") }

    if item and item.state ~= "ready" and item.why and item.why ~= "" then lines[#lines + 1] = "|cfff3c56b" .. item.why .. "|r" end
    if facts.before and not (item and item.after == facts.before) then lines[#lines + 1] = "Needs first: " .. facts.before end

    -- its place in its chain
    local who = not item and QuestiesBestiesDB.catchup and QuestiesBestiesDB.catchup.who or S.catchupWho
    local chain = S.CatchupChain(who, qid, item and item.chain)

    if chain then lines[#lines + 1] = ("Step %d of %d of its chain"):format(chain.at, #chain) end

    details.name:SetText(quest); details.info:SetText(table.concat(lines, "\n")); details.summary:SetText(S.QuestSummary(qid) or "")

    details.qid, details.quest, details.who = qid, quest, who
    details.body.offset = 0

    readRewards()

    -- one block when the same NPC starts and ends it, else pick up and hand in
    local pickup, turnin = locs.pickup, locs.turnin
    local same = pickup and turnin and pickup.kind ~= "item" and pickup.kind == turnin.kind and pickup.id == turnin.id
    local specs = { { "Pick up", pickup, "pickup", "pickup" }, { "Hand in", turnin, "turnin", "turnin" } }

    if same then specs = { { "Pick up and hand in", pickup, "both", "pickup" } } end

    local places = detailPlaces(qid, quest, locs)

    for i, block in ipairs(details.blocks) do
        local spec = specs[i]

        block:SetShown(spec ~= nil)

        if spec then
            local label, loc, pinKind = spec[1], spec[2], spec[3]
            local where = "Questie doesn't know where."

            if loc then where = (loc.kind == "item" and ("starts from an item: " .. loc.name)) or S.SpotText(loc) or loc.name end

            local hasMap = loc and loc.map and loc.x and true or false

            block.label, block.loc, block.kind = label, loc, spec[4]

            block.text:SetText("|cffd6dbe8" .. label .. ":|r " .. where)
            block.head:SetHeight((block.text:GetStringHeight() or 14) + 6)
            block.map:SetShown(hasMap)

            if hasMap then
                local pins = {}

                for _, sp in ipairs(loc.spawns or {}) do
                    pins[#pins + 1] = { x = sp.x, y = sp.y, kind = pinKind, title = loc.name .. (" (%.0f, %.0f)"):format(sp.x, sp.y) }
                end

                block.map:ClearAllPoints(); block.map:SetPoint("TOPLEFT", block.head, "BOTTOMLEFT", 0, -4)

                block.show = function() block.map:SetPlace(loc.map, loc.x, loc.y, pins, loc.paths) end

                block.show()

                block.map.onClick = function(map)
                    built("map"); S.ViewerShowPlaces(quest, places, map, { what = "quest" })
                    main:Show(); S.UI_Tab("map")
                end
            end
        end
    end

    layoutDetails()
    details:Show()

    -- the game may still be fetching the rewards
    for _, after in ipairs({ .3, 1, 3 }) do C_Timer.After(after, function() if details:IsShown() and details.qid == qid and readRewards() then layoutDetails() end end) end
end

---------------------------------------------------------------------------
-- Quest sharing in a group: what a partner could share with you, and you with them
---------------------------------------------------------------------------
local share

-- Partners who are in your group right now
local function groupPartners()
    local out = {}

    for _, partner in ipairs(S.Partners()) do
        if partner.on and ((UnitInParty and UnitInParty(partner.name)) or (UnitInRaid and UnitInRaid(partner.name))) then out[#out + 1] = partner.name end
    end

    return out
end

-- The Quest sharing window
local function buildShare()
    share = Window("QuestiesBestiesShare", 320, 200, "Quest sharing")

    share:SetFrameStrata("HIGH")

    share.rows = {}
    share.whoLabel = share:CreateFontString(nil, "OVERLAY", S.FONT); share.whoLabel:SetPoint("TOPLEFT", 12, -41); share.whoLabel:SetText("With"); share.whoLabel:SetTextColor(S.LabelColor())
    share.who = Dropdown(share, 150, function() return share.name and S.PartnerLabel(share.name) or "nobody in your group" end, function()
        local items = {}

        for _, n in ipairs(groupPartners()) do items[#items + 1] = { text = S.PartnerLabel(n), checked = share.name == n, func = function() S.UI_ShareWindow(n) end } end

        return items
    end)

    share.who:SetPoint("LEFT", share.whoLabel, "RIGHT", 6, 0)

    share.refresh = Button(share, "Refresh", 64); share.refresh:SetPoint("TOPRIGHT", -10, -36)

    share.refresh:SetScript("OnClick", function() if share.name then S.RequestPartner(share.name) end; S.UI_ShareWindow(share.name) end)

    share.note = share:CreateFontString(nil, "OVERLAY", S.FONT); share.note:SetPoint("BOTTOMLEFT", 10, 8); share.note:SetPoint("RIGHT", -10, 0); share.note:SetJustifyH("LEFT"); share.note:SetTextColor(.5, .55, .65)

    -- A Quest sharing row, made when first needed
    share.Row = function(i)
        local row = share.rows[i]

        if row then return row end

        row = CreateFrame("Frame", nil, share); row:SetHeight(20); row:SetPoint("LEFT", 10, 0); row:SetPoint("RIGHT", -10, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", S.FONT); row.text:SetPoint("LEFT", 0, 0); row.text:SetPoint("RIGHT", -70, 0); row.text:SetJustifyH("LEFT"); row.text:SetWordWrap(false)
        row.btn = Button(row, "", 60); row.btn:SetPoint("RIGHT", 0, 0)
        row.hit = CreateFrame("Frame", nil, row); row.hit:SetPoint("TOPLEFT"); row.hit:SetPoint("BOTTOMRIGHT", -70, 0)

        row.hit:SetScript("OnEnter", function(self) if row.tip then GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(row.tip, 1, 1, 1, true); GameTooltip:Show() end end)
        row.hit:SetScript("OnLeave", function() GameTooltip:Hide() end)

        share.rows[i] = row

        return row
    end
end

-- Opens Quest sharing for a partner in your group
function S.UI_ShareWindow(name)
    if not share then buildShare() end

    local gp = groupPartners()

    if not name or not S.FindPartner(name) then name = gp[1] end

    share.name = name

    for _, row in ipairs(share.rows) do row:Hide() end

    if not name then
        share.title:SetText("Quest sharing"); share.who:SetEnabled(false); share.who:Refresh()
        share.note:SetText("Group up with a partner to see what you can share."); share:SetHeight(110); share:Show(); return
    end

    local label = S.PartnerLabel(name)

    share.title:SetText("Quest sharing with " .. label)
    share.who:SetEnabled(#gp > 1); share.who:Refresh()

    local candidates = S.ShareCandidates(name)
    local y, i = -62, 0

    -- A heading row
    local function header(text)
        i = i + 1; local row = share.Row(i)

        row:ClearAllPoints(); row:SetPoint("TOPLEFT", 10, y); row:SetPoint("RIGHT", -10, 0)

        row.text:SetText(text); row.text:SetTextColor(S.AR, S.AG, S.AB); row.btn:Hide(); row.tip = nil; row:Show(); y = y - 18
    end

    -- What a heading says when its list is empty
    local function none(list)
        if #candidates[list] > 0 then return "" end

        return "  |cff8a93a8(" .. (candidates.hidden[list] > 0 and candidates.hidden[list] .. " hidden" or "nothing") .. ")|r"
    end

    -- A quest row with a button
    local function item(item, btnText, onClick)
        i = i + 1; local row = share.Row(i)

        row:ClearAllPoints(); row:SetPoint("TOPLEFT", 10, y); row:SetPoint("RIGHT", -10, 0)
        row.text:SetText((item.ok and "" or "|cff8a93a8") .. item.name .. (item.ok and "" or ("|r  |cff8a93a8" .. (item.why or "") .. "|r")))
        row.text:SetTextColor(S.TR, S.TG, S.TB)

        row.tip = item.why

        row.btn:SetText(btnText); row.btn:SetEnabled(item.ok); row.btn:SetScript("OnClick", onClick); row.btn:Show()

        row:Show(); y = y - 20
    end

    local MAX = 7

    header(label .. " can share with you" .. none("theirs"))

    for k, their in ipairs(candidates.theirs) do
        if k > MAX then i = i + 1; local row = share.Row(i); row:ClearAllPoints(); row:SetPoint("TOPLEFT", 10, y); row.text:SetText("|cff8a93a8+" .. (#candidates.theirs - MAX) .. " more|r"); row.btn:Hide(); row:Show(); y = y - 18; break end

        item(their, "Ask", function() S.AskShare(name, their.qid) end)
    end

    y = y - 6

    header("You can share with " .. label .. none("mine"))

    for k, it in ipairs(candidates.mine) do
        if k > MAX then i = i + 1; local row = share.Row(i); row:ClearAllPoints(); row:SetPoint("TOPLEFT", 10, y); row.text:SetText("|cff8a93a8+" .. (#candidates.mine - MAX) .. " more|r"); row.btn:Hide(); row:Show(); y = y - 18; break end

        item(it, "Share", function() S.ShareQuest(it.qid) end)
    end

    share.note:SetText("Ask sends them a one-click Share prompt. The game decides if a quest can be shared, and you need to be near each other.")
    share:SetHeight(-y + 44)
    share:Show()
end

function S.UI_ShareRefresh() if share and share:IsShown() then S.UI_ShareWindow(share.name) end end

-- When a partner joins the group: open the sharing window (after combat if needed).
local pendingJoin

-- A partner joined your group: offer to share quests if either of you can
function S.OnPartnerJoined(name)
    if not S.Opt("groupHints", true) then return end

    -- Opens the sharing window if one of you can take a quest from the other right now (those come first in the lists)
    local function open()
        local candidates = S.ShareCandidates(name)
        local theirs, mine = candidates.theirs[1], candidates.mine[1]

        if (theirs and theirs.ok) or (mine and mine.ok) then S.UI_ShareWindow(name) end
    end

    if S.InCombat() then pendingJoin = name return end

    -- give their snapshot a moment to arrive
    C_Timer.After(3, open)
end

-- Fresh data from a partner: refresh whatever shows it
function S.OnPartnerData(name)
    S.UI_ShareRefresh()

    if S.UpdateQuestLogStatus then pcall(S.UpdateQuestLogStatus) end
end

-- "X would like you to share <quest>": one click to share
local ask
local askQueue = {}

-- Shows the next "can you share this quest?" prompt
local function showAsk()
    local item = table.remove(askQueue, 1)

    if not item then return end
    if not ask then
        ask = Window("QuestiesBestiesShareAsk", 300, 96, "Share request")

        ask:SetFrameStrata("DIALOG")

        ask.text = ask:CreateFontString(nil, "OVERLAY", S.FONT); ask.text:SetPoint("TOPLEFT", 14, -38); ask.text:SetPoint("RIGHT", -14, 0); ask.text:SetJustifyH("LEFT")
        ask.yes = Button(ask, "Share", 76); ask.no = Button(ask, "Not now", 76)

        ask.yes:SetPoint("BOTTOMRIGHT", ask, "BOTTOM", -3, 10); ask.no:SetPoint("BOTTOMLEFT", ask, "BOTTOM", 3, 10)   -- centred pair, same as the invite prompt
        ask:HookScript("OnHide", function() C_Timer.After(0.2, showAsk) end)
    end

    ask.text:SetText("|cff8ab8ff" .. S.PartnerLabel(item.from) .. "|r would like you to share\n" .. S.TEXT_HEX .. S.QuestName(item.qid) .. "|r")
    ask.yes:SetScript("OnClick", function() ask:Hide(); S.ShareQuest(item.qid) end)
    ask.no:SetScript("OnClick", function() ask:Hide() end)
    ask.yes:SetEnabled(S.log[item.qid] ~= nil)
    ask:SetHeight(70 + (ask.text:GetStringHeight() or 24))
    ask:Show()
end

-- A partner asked you to share a quest
function S.UI_ShareAsk(from, qid)
    for _, item in ipairs(askQueue) do if item.from == from and item.qid == qid then return end end

    askQueue[#askQueue + 1] = { from = from, qid = qid }

    if ask and ask:IsShown() then return end
    if S.InCombat() then return end

    showAsk()
end

local regen = CreateFrame("Frame"); regen:RegisterEvent("PLAYER_REGEN_ENABLED")

regen:SetScript("OnEvent", function()
    if pendingJoin then local n = pendingJoin; pendingJoin = nil; S.OnPartnerJoined(n) end
    if #askQueue > 0 and not (ask and ask:IsShown()) then showAsk() end
    if S.AfterCombat then S.Safe("after combat", S.AfterCombat) end
end)

-- Add a partner: type a name, or invite someone found in your party, guild or friends.
local SRC_LABEL = { party = "In your party", guild = "In your guild", friend = "On your friends list", other = "Found elsewhere" }

-- A class's colour
local function classRGB(classToken)
    local c = classToken and classToken ~= "" and ((type(C_ClassColor) == "table" and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(classToken)) or (type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[classToken]))

    if c and c.r then return c.r, c.g, c.b end

    return .6, .62, .7
end

S.ClassRGB = classRGB

-- The Add a partner window
function S.UI_AddPartner()
    if not addWin then
        addWin = Window("QuestiesBestiesAddPartner", 330, 400, "Add a partner")

        local frame = addWin

        frame.eb = CreateFrame("EditBox", nil, frame, "InputBoxTemplate"); frame.eb:SetSize(204, 22); frame.eb:SetPoint("TOPLEFT", 19, -38); frame.eb:SetAutoFocus(false); frame.eb:SetMaxLetters(30)
        frame.go = Button(frame, "Add", 70); frame.go:SetPoint("TOPRIGHT", -14, -38)

        -- Adds and invites the name typed in the box
        local function addTyped()
            local n = (frame.eb:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")

            if n == "" then return end
            if not S.FindPartner(n) and S.PartnersFull() then frame.refresh() return end

            SlashCmdList.QUESTIESBESTIES("partner " .. n); S.Invite(n); frame.eb:SetText(""); frame.eb:ClearFocus()
        end

        frame.go:SetScript("OnClick", addTyped); frame.eb:SetScript("OnEnterPressed", addTyped); frame.eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

        frame.hint = frame:CreateFontString(nil, "OVERLAY", S.FONT); frame.hint:SetPoint("TOPLEFT", 14, -66); frame.hint:SetPoint("RIGHT", -14, 0); frame.hint:SetJustifyH("LEFT"); frame.hint:SetTextColor(.6, .64, .74)

        frame.hint:SetText("Adds them on your side and sends an invite. They need to accept, unless you're already on their list.")

        frame.head = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal"); frame.head:SetPoint("TOPLEFT", 14, -96); frame.head:SetText("Found near you"); frame.head:SetTextColor(S.LabelColor())
        frame.look = Button(frame, "Look now", 70); frame.look:SetPoint("TOPRIGHT", -14, -92); frame.look:SetScript("OnClick", function() S.DiscoverNow(); C_Timer.After(4, function() if frame:IsShown() then frame.refresh() end end) end)
        frame.rows = {}

        for i = 1, 11 do
            local r = CreateFrame("Frame", nil, frame); r:SetHeight(24); r:SetPoint("TOPLEFT", 14, -114 - (i - 1) * 25); r:SetPoint("RIGHT", -14, 0)

            r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints(); r.bg:SetColorTexture(1, 1, 1, .04)
            r.dot = r:CreateTexture(nil, "ARTWORK"); r.dot:SetSize(8, 8); r.dot:SetPoint("LEFT", 6, 0)
            r.name = r:CreateFontString(nil, "OVERLAY", S.FONT); r.name:SetPoint("LEFT", 20, 0); r.name:SetJustifyH("LEFT")
            r.meta = r:CreateFontString(nil, "OVERLAY", S.FONT); r.meta:SetPoint("LEFT", r.name, "RIGHT", 8, 0); r.meta:SetTextColor(.6, .62, .7); r.meta:SetPoint("RIGHT", -92, 0); r.meta:SetJustifyH("LEFT"); r.meta:SetWordWrap(false)
            r.inv = Button(r, "Invite", 58); r.inv:SetPoint("RIGHT", -24, 0)
            r.x = CreateFrame("Button", nil, r); r.x:SetSize(18, 18); r.x:SetPoint("RIGHT", -2, 0)
            r.x.t = r.x:CreateFontString(nil, "OVERLAY", "GameFontNormal"); r.x.t:SetPoint("CENTER"); r.x.t:SetText("x"); r.x.t:SetTextColor(.6, .62, .7)

            r.x:SetScript("OnEnter", function(self) self.t:SetTextColor(1, .61, .57); GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText("Hide " .. (r.who or "")); GameTooltip:AddLine("Hides them here for good and ignores their invites and sync. Undo: Options > Sync > Removed or hidden people.", 1, 1, 1, true); GameTooltip:Show() end)
            r.x:SetScript("OnLeave", function(self) self.t:SetTextColor(.6, .62, .7); GameTooltip:Hide() end)
            r.x:SetScript("OnClick", function() if r.who then S.Block(r.who); frame.refresh() end end)

            r.head = r:CreateFontString(nil, "OVERLAY", S.FONT); r.head:SetPoint("LEFT", 4, -2); r.head:SetTextColor(.6, .64, .74)
            frame.rows[i] = r
        end

        frame.empty = frame:CreateFontString(nil, "OVERLAY", S.FONT); frame.empty:SetPoint("TOPLEFT", 14, -118); frame.empty:SetPoint("RIGHT", -14, 0); frame.empty:SetJustifyH("LEFT"); frame.empty:SetTextColor(.6, .64, .74)

        frame.empty:SetText("No one yet. QuestiesBesties says a quiet hello to your party, guild and online friends; anyone who has it shows up here, and so do people with Sterling Quest Sync.")

        frame.more = frame:CreateFontString(nil, "OVERLAY", S.FONT); frame.more:SetPoint("BOTTOMLEFT", 14, 10); frame.more:SetTextColor(.6, .64, .74)

        -- Fills the list of people found nearby
        frame.refresh = function()
            local list = S.FoundList and S.FoundList() or {}
            local full = S.PartnersFull()

            frame.go:SetEnabled(not full)
            frame.hint:SetText(full and ("|cffff9b92" .. S.Mark("bad") .. "Your Sync list is full (" .. S.MAX_PARTNERS .. " partners).|r Remove someone on the Sync tab to add another.")
                or "Adds them on your side and sends an invite. They need to accept, unless you're already on their list.")
            local lines, lastSrc = {}, nil
            local again   -- seconds until the first "Sent" can be sent again

            for _, item in ipairs(list) do
                if item.src ~= lastSrc then lines[#lines + 1] = { head = SRC_LABEL[item.src] or "Found" }; lastSrc = item.src end

                lines[#lines + 1] = item
            end

            frame.empty:SetShown(#list == 0)

            for i, row in ipairs(frame.rows) do
                local item = lines[i]

                row:SetShown(item ~= nil)

                if item then
                    local isHead = item.head ~= nil

                    row.bg:SetShown(not isHead); row.dot:SetShown(not isHead); row.name:SetShown(not isHead); row.meta:SetShown(not isHead); row.x:SetShown(not isHead); row.inv:SetShown(not isHead)
                    row.head:SetShown(isHead)

                    if isHead then row.head:SetText(item.head); row.who = nil
                    else
                        row.who = item.name

                        local cr, cg, cb = classRGB(item.class)

                        row.dot:SetColorTexture(cr, cg, cb, 1)
                        row.name:SetText(item.name); row.name:SetTextColor(.35 + .65 * cr, .35 + .65 * cg, .35 + .65 * cb)

                        local cmp = S.CompareVer and S.CompareVer(item.ver, S.ADDON_VER) or 0
                        local verTxt = item.ver and ((S.IsSterling(item.ver) and "Sterling") or (cmp < 0 and "|cffff9b92v" .. item.ver .. " (older)|r") or ("v" .. item.ver)) or ""

                        row.meta:SetText((item.level and ("lvl " .. item.level .. " · ") or "") .. verTxt)

                        local age = S.InviteAge(item.name)

                        if item.partner then row.x:Hide() end
                        if item.partner and not S.NotLinked(item.name) then
                            row.inv:SetText("Added"); row.inv:Disable()
                        elseif age and age < S.INVITE_AGAIN then
                            row.inv:SetText("Sent"); row.inv:Disable()

                            again = math.min(again or S.INVITE_AGAIN, S.INVITE_AGAIN - age)
                        else
                            -- an invite can get lost (they were on a loading screen): it can go again after a minute
                            row.inv:SetText(age and "Resend" or "Invite"); row.inv:SetEnabled(item.partner or not full)
                            row.inv:SetScript("OnClick", function() S.Invite(item.name); frame.refresh() end)
                        end
                    end
                end
            end

            if again then C_Timer.After(again + 1, function() if frame:IsShown() then frame.refresh() end end) end

            frame.more:SetText(#lines > #frame.rows and ("+" .. (#lines - #frame.rows) .. " more not shown") or "")
        end
    end

    addWin:Show(); addWin.refresh()
end

-- The prompt the other player sees when you invite them.
local invQueue = {}
local invClosed = {}   -- code -> GetTime() when its prompt was closed without an answer

-- Shows the next invite prompt
local function showInvite()
    local item = table.remove(invQueue, 1)

    if not item then return end
    if S.FindPartner(item.from) then return showInvite() end   -- linked while it waited
    if not invWin then
        invWin = Window("QuestiesBestiesInvite", 300, 104, "Sync invite")

        invWin:SetFrameStrata("DIALOG")

        invWin.text = invWin:CreateFontString(nil, "OVERLAY", S.FONT); invWin.text:SetPoint("TOPLEFT", 14, -38); invWin.text:SetPoint("RIGHT", -14, 0); invWin.text:SetJustifyH("LEFT")
        invWin.yes = Button(invWin, "Accept", 76); invWin.no = Button(invWin, "Not now", 76)

        invWin.yes:SetPoint("BOTTOMRIGHT", invWin, "BOTTOM", -3, 10); invWin.no:SetPoint("BOTTOMLEFT", invWin, "BOTTOM", 3, 10)
        invWin:HookScript("OnHide", function()
            if not invWin.answered and invWin.item then invClosed[invWin.item.code] = GetTime() end

            C_Timer.After(0.3, showInvite)
        end)
    end

    invWin.item, invWin.answered = item, nil

    invWin.text:SetText("|cffffd100" .. item.from .. "|r wants to sync quest logs with you.\nAccept adds each of you to the other's Sync list.")
    invWin.yes:SetScript("OnClick", function() invWin.answered = true; invWin:Hide(); S.AcceptInvite(item.from, item.code) end)
    invWin.no:SetScript("OnClick", function() invWin.answered = true; invWin:Hide(); S.DeclineInvite(item.from, item.code) end)
    invWin:SetHeight(70 + (invWin.text:GetStringHeight() or 24))
    invWin:Show()
end

-- Someone invited you to sync
function S.UI_InvitePrompt(from, code)
    if invClosed[code] and GetTime() - invClosed[code] < S.INVITE_CLOSED then return end   -- closed it a moment ago: it's not asked again by itself

    for _, item in ipairs(invQueue) do if item.from == from then item.code = code return end end

    -- sent again while the prompt is up: one prompt is enough
    if invWin and invWin:IsShown() and invWin.item and invWin.item.from == from then invWin.item.code = code return end

    invQueue[#invQueue + 1] = { from = from, code = code }

    if invWin and invWin:IsShown() then return end
    if S.InCombat() then return end   -- shown when the fight is over

    showInvite()
end

-- Things held back during a fight: pop-ups, and the Catch-up list (it is the one heavy rebuild).
local dirtyAfterCombat = false

-- Things that waited for the end of a fight
function S.AfterCombat()
    if #invQueue > 0 and not (invWin and invWin:IsShown()) then showInvite() end
    if dirtyAfterCombat then dirtyAfterCombat = false; S.UI_Update() end
    if S.GuideAfterCombat then S.GuideAfterCombat() end
end

local lastCatchup = 0

-- Should the Catch-up list rebuild now? (at most every 3 seconds in a fight)
local function catchupNow()
    if not S.InCombat() then return true end
    if GetTime() - lastCatchup >= 3 then lastCatchup = GetTime(); return true end

    dirtyAfterCombat = true

    return false
end

-- The grip in the main window's corner: drag it to make the window bigger, double-click it for the standard size
local function buildGrip()
    local grip = CreateFrame("Button", nil, main); grip:SetSize(12, 12); grip:SetPoint("BOTTOMRIGHT", 0, 0); grip:SetFrameLevel(main:GetFrameLevel() + 9)
    local dots, lastClick, queued = {}, 0, false

    grip:SetHitRectInsets(0, -5, 0, -5)

    for _, at in ipairs({ { 0, 0 }, { 1, 0 }, { 2, 0 }, { 0, 1 }, { 1, 1 }, { 0, 2 } }) do
        local dot = grip:CreateTexture(nil, "OVERLAY"); dot:SetSize(2, 2); dot:SetPoint("BOTTOMRIGHT", -3 - at[1] * 3, 3 + at[2] * 3)

        dots[#dots + 1] = dot
    end

    -- Colours the grip: lit under the cursor and while you drag it
    local function paint(on) for _, dot in ipairs(dots) do if on then dot:SetColorTexture(S.AR, S.AG, S.AB, 1) else dot:SetColorTexture(.6, .62, .68, .8) end end end

    -- Lets go of the corner: keeps the size and the spot
    local function stop()
        if not main.sizing then return end

        main.sizing = nil

        main:GetScript("OnDragStop")(main)

        QuestiesBestiesDB.opts.size = { math.floor(main:GetWidth() + .5), math.floor(main:GetHeight() + .5) }

        paint(false)
        S.UI_Update()

        for _, window in ipairs(S.windows or {}) do if window ~= main and window.bestiesSide and window:IsShown() then pcall(S.PlaceSide, window) end end
    end

    grip:SetScript("OnEnter", function() paint(true) end)
    grip:SetScript("OnLeave", function() if not main.sizing then paint(false) end end)
    grip:SetScript("OnMouseDown", function(_, btn)
        if btn ~= "LeftButton" or S.Opt("lock", false) then return end

        local now = GetTime()

        if now - lastClick < .35 then
            lastClick = 0; QuestiesBestiesDB.opts.size = nil

            S.UI_Update()

            return
        end

        lastClick = now

        local most, tallest = screenSize(main)

        most = math.min(MAX_W, most)

        if main.SetResizeBounds then main:SetResizeBounds(MIN_W, STD_H, most, tallest)
        else main:SetMinResize(MIN_W, STD_H); main:SetMaxResize(most, tallest) end

        main.sizing = true

        main:StartSizing("BOTTOMRIGHT")
    end)

    grip:SetScript("OnMouseUp", stop)
    main:HookScript("OnHide", stop)

    -- the page fills up as you drag
    main:HookScript("OnSizeChanged", function()
        if not main.sizing or queued then return end

        queued = true

        C_Timer.After(.03, function()
            queued = false

            if main.sizing then S.UI_Update() end
        end)
    end)

    main:SetResizable(true)
    paint(false)

    main.grip = grip
end

-- The main window: title row, tabs, pages
local function BuildMain()
    local ver = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("QuestiesBesties", "Version")) or (GetAddOnMetadata and GetAddOnMetadata("QuestiesBesties", "Version")) or "?"

    main = Window("QuestiesBestiesFrame", STD_W, STD_H, "QuestiesBesties")

    buildGrip()

    -- the version sits beside the title in the small font, so the title row has room for Options and Help
    main.ver = main.head:CreateFontString(nil, "OVERLAY", S.FONT); main.ver:SetText("v" .. ver); main.ver:SetTextColor(.53, .57, .65)

    -- tabs: Blizzard's bottom tabs, hanging under the window
    main.Tabs = {}

    for i, t in ipairs({ { "catchup", "Catch-up" }, { "path", "Path" }, { "map", "Map" }, { "sync", "Sync" } }) do
        local button = S.BlizzTab(main, "QuestiesBestiesFrameTab" .. i, i, t[2])

        button:SetScript("OnClick", function()
            if t[1] == "map" then clickMapTab() end

            S.UI_Tab(t[1])
        end)

        main.Tabs[i] = button; tabs[t[1]] = button; tabOrder[t[1]] = i
    end

    main.numTabs = #main.Tabs

    S.LayoutTabs(main, main.Tabs)

    -- sunken content panel behind the pages
    local inset = S.Inset(main, nil)

    if inset then inset:SetPoint("TOPLEFT", 6, PAGES_TOP + 2); inset:SetPoint("BOTTOMRIGHT", -6, 6); inset:SetFrameLevel(main:GetFrameLevel() + 1); main.inset = inset end

    -- version warning strip, hangs below the window so no tab has to make room for it
    main.notice = Box(main); main.notice:SetPoint("BOTTOMLEFT", main, "TOPLEFT", 0, 2); main.notice:SetPoint("BOTTOMRIGHT", main, "TOPRIGHT", 0, 2); main.notice:SetHeight(24)

    main.notice:SetBackdropColor(.45, .12, .12, .95); main.notice:SetBackdropBorderColor(1, .4, .4, .6)

    main.notice.text = main.notice:CreateFontString(nil, "OVERLAY", S.FONT); main.notice.text:SetPoint("LEFT", 10, 0); main.notice.text:SetPoint("RIGHT", -10, 0); main.notice.text:SetJustifyH("LEFT"); main.notice.text:SetTextColor(1, .85, .85); main.notice.text:SetWordWrap(false)

    main.notice:Hide()

    for _, key in ipairs({ "path", "map", "sync", "catchup" }) do
        local page = CreateFrame("Frame", nil, main); page:SetPoint("TOPLEFT", 12, PAGES_TOP - 4); page:SetPoint("BOTTOMRIGHT", -12, 12); page:Hide()

        page:SetFrameLevel(main:GetFrameLevel() + 3)

        pages[key] = page
    end

    BuildPath(pages.path)

    builders.sync, builders.catchup, builders.map = BuildSync, BuildCatchup, S.ViewerBuild

    -- Options button in the title bar, left of the X
    main.optBtn = Button(main.top, "Options", 62); main.optBtn:SetPoint("RIGHT", -4, 0); main.optBtn:SetScale(.85)

    main.optBtn:SetScript("OnClick", function() S.UI_Options() end)

    -- Help: a "?" beside Options, same height and scale so the two read as a pair
    main.helpBtn = Button(main.top, "?", 22); main.helpBtn:SetPoint("RIGHT", main.optBtn, "LEFT", -3, 0); main.helpBtn:SetScale(.85)

    main.helpBtn:SetScript("OnClick", function() if S.UI_Help then S.UI_Help() end end)
    main.helpBtn:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:SetText("Help"); GameTooltip:AddLine("How everything works, the tour, and troubleshooting.", 1, 1, 1, true); GameTooltip:Show() end)
    main.helpBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- title on the left, then (right-aligned) the version, Help, Options and the X: nothing can run into anything
    main.ver:SetPoint("RIGHT", main.helpBtn, "LEFT", -8, 0)
    main.right:ClearAllPoints(); main.right:SetPoint("RIGHT", main.ver, "LEFT", -8, 0)

    -- until you drag it: a bit left of the middle, so a quest's details fit beside it
    main:ClearAllPoints(); main:SetPoint("CENTER", UIParent, "CENTER", -150, 100)
    main:Restore()
    S.UI_ApplyOptions()

    -- the Sync tab counts along (seconds ago, progress)
    local acc = 0

    main:SetScript("OnUpdate", function(_, dt) acc = acc + dt; if acc > 1 then acc = 0; if main:IsShown() and current == "sync" then S.UI_Update() end end end)
end

-- Keeps the Map tab in step: quests picked up or handed in, a path that starts or stops, another zone you walk into
local function UpdateMap()
    fitWindow(); main.right:SetText("")

    local tag = S.ViewerTag()

    if not tag then fillMap()
    elseif tag.what ~= "quest" then
        if S.InCombat() then dirtyAfterCombat = true
        elseif tag.what == "none" then fillMap()
        elseif tag.what == "list" and pages.catchup.follow then fillMap(listTag())
        else
            local before = tag.sig

            if not listMapContent(tag) then fillMap() elseif tag.sig ~= before then fillMap(tag) end
        end
    end

    S.ViewerFit()
end

-- Fills the Path tab
local function UpdatePath(page)
    do
        local card = page.card

        if page.undo then
            local any = (S.lastJump and #S.lastJump > 0) or (QuestiesBestiesDB.manual and next(QuestiesBestiesDB.manual) ~= nil)

            page.undo:SetEnabled(any and true or false)
        end

        if card and card.done then card.done:SetEnabled(S.steps[S.CurrentIndex()] ~= nil) end
        if page.auto then page.auto:SetChecked(QuestiesBestiesDB.path) end
    end

    page.clear:SetShown(S.catchupLabel ~= nil or #S.steps > 0)
    page.b3:SetEnabled(S.catchupLabel ~= nil)

    local i = S.CurrentIndex()
    local step = S.steps[i]

    main.right:SetText("")

    local stepTxt = step and ("  |cff8a93a8step " .. i .. " of " .. #S.steps .. "|r") or ""

    page.follow:SetText(S.catchupLabel and ("|cff8ab8ff" .. S.catchupLabel .. "|r" .. stepTxt) or "")

    local card = page.card
    local busy, going

    if S.CatchupBusy then busy, going = S.CatchupBusy() end
    if going then busy = nil end

    -- a path through every zone takes a moment to work out
    if busy then page.follow:SetText("|cff8ab8ff" .. busy .. "|r") end

    if step then
        card.pill:Set(step.kind); card.q:SetText(step.quest or "")

        local bits = {}

        if step.npc and step.npc ~= "" then bits[#bits + 1] = step.npc end

        -- what's left to do for the quest, from your log
        if step.kind == "do" and S.log[step.qid] then
            for _, objective in ipairs(S.ObjectiveList(step.qid, S.log[step.qid].index)) do
                if objective.text and not objective.finished and objective.text ~= step.npc then bits[#bits + 1] = objective.text end
            end
        end

        card.npc:SetText(table.concat(bits, "  |cff55607a|||r  "))

        local here = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")

        if step.map then
            local zone = S.MapName(step.map)

            if step.place then zone = "|cff8ab8ff" .. step.place .. "|r, entrance in " .. zone
            elseif here and here ~= step.map then zone = "|cfff3c56b" .. zone .. " (not here)|r" else zone = "|cff8ab8ff" .. zone .. "|r" end

            local rest = card.npc:GetText() or ""

            card.npc:SetText(zone .. (rest ~= "" and ("  |cff55607a|||r  " .. rest) or ""))
        end

        card.way:SetText(step.x and ("/way " .. step.x .. " " .. step.y) or "")
        card.wayBtn:SetShown(step.x ~= nil)
        page.empty:SetText("")

        local width = (i - 1) / math.max(1, #S.steps) * card:GetWidth(); page.prog:SetShown(width >= 1); page.prog:SetWidth(math.max(1, width))
    elseif #S.steps == 0 then
        card.pill:Set("none"); card.q:SetText(busy and "Working out the path" or "No path yet"); card.way:SetText("")
        card.npc:SetText(busy and "Your next step shows here in a moment." or "Pick a friend and a zone in Catch-up, then press Start path.")
        page.prog:SetWidth(1); page.prog:Hide()
    else
        local _, after

        if S.catchupLabel and S.CatchupNext then _, after = S.CatchupNext() end

        card.pill:Set("done"); card.q:SetText("Caught up"); card.npc:SetText(after or "Every step in this path is done."); card.way:SetText("")
        page.prog:SetWidth(card:GetWidth()); page.prog:Show()
    end

    local shown = 0

    local compact = not S.Opt("expanded", true)

    setCompact(compact)
    fitWindow(compact and 38 + 20 + 58 + 8 + 21 + 12)

    local maxRows = S.Opt("expanded", true) and pathRowsFit(page) or SHOW_SMALL
    local gap = not compact and (page.rowGap or ROW) or ROW

    if page.lastGap ~= gap then
        page.lastGap = gap

        for i, row in ipairs(page.rows) do row:ClearAllPoints(); row:SetPoint("TOPLEFT", page.card, "BOTTOMLEFT", 14, -16 - (i - 1) * gap); row:SetPoint("RIGHT", page, "RIGHT", -12, 0) end
    end

    page.listArea:SetHeight(math.max(ROW, maxRows * gap))
    page.more:SetText(compact and "More" or "Less")

    -- list window: by default the steps after the current one; wheel to look back at done steps
    if page.lastIndex ~= i then page.scrolled = false; page.lastIndex = i end

    local top = (page.scrolled and page.top) or (i + 1)

    top = math.max(1, math.min(top, math.max(1, #S.steps - maxRows + 1)))
    page.top = top

    for r = 1, math.max(maxRows, #page.rows) do
        local idx = top + r - 1
        local nextStep = r <= maxRows and S.steps[idx] or nil
        local row = page.Row(r)

        row.step = nextStep

        if nextStep then
            shown = r; row:Show(); row.pill:Set(nextStep.kind)

            -- a quest step further down that you've already finished (out of order) says done too
            local isDone = idx < i or (idx > i and S.StepSatisfied(nextStep) and true or false)

            row.done, row.isCurrent = isDone, (idx == i)

            row.cur:SetShown(idx == i)

            local before = S.steps[idx - 1] or {}
            local zoneTag = (nextStep.map and (nextStep.map ~= before.map or nextStep.place ~= before.place)) and ("  |cff8ab8ff" .. (nextStep.place or S.MapName(nextStep.map)) .. "|r") or ""

            row.text:SetText((nextStep.quest or "") .. (nextStep.npc and nextStep.npc ~= "" and ("  |cff8a93a8" .. nextStep.npc .. "|r") or "") .. zoneTag)
            row.time:SetText(isDone and ("|cff7ee2a2" .. S.Mark("good") .. "done|r") or "")
            row:SetAlpha(isDone and .55 or 1)
            row.dotl:SetVertexColor(isDone and .3 or .33, isDone and .6 or .38, isDone and .4 or .5, 1)
        else row:Hide() end
    end

    if maxRows > 0 then page.sb:Set(top - 1, maxRows, #S.steps) else page.sb:Hide() end

    -- the "earlier / more" line is gone: the scroll bar shows it, and the follow line says "step x of y"
    page.scrollHint:SetText("")
    page.tlline:SetHeight(math.max(1, shown * (page.lastGap or ROW) - 6))
end

-- The next free line in the Compare tab
local function Line(page, idx)
    local l = page.lines[idx]

    if not l then l = page.content:CreateFontString(nil, "OVERLAY", S.FONT); l:SetWidth(300); l:SetJustifyH("LEFT"); page.lines[idx] = l end

    l:Show(); return l
end

-- Fills the Compare tab
local function UpdateCompare(page)
    for _, line in ipairs(page.lines) do line:Hide() end

    local d = S.Diff()
    local y, n = -2, 0

    -- Adds a line of text
    local function add(text, r, g, b, indent)
        n = n + 1; local l = Line(page, n); l:ClearAllPoints(); l:SetPoint("TOPLEFT", page.content, "TOPLEFT", indent or 0, y)
        l:SetText(text); l:SetTextColor(r, g, b); y = y - (l:GetStringHeight() + 4)
    end

    local nsn = 0; for _ in pairs(S.snaps) do nsn = nsn + 1 end

    page.pick:Refresh()

    if not d then
        page.who:SetText("Compare: nobody yet")
        add("No partner data yet.", .9, .9, .9)
        add("Add a partner in the Sync tab, or import a quest-log export.", .64, .67, .75)
    else
        local snap = S.partner

        page.who:SetText(("You (lvl %d) vs %s (lvl %d), %s"):format(UnitLevel("player"), snap.name, snap.level, snap.source == "live" and "live" or (snap.source == "import" and "imported" or ("saved " .. ago(snap.at)))))

        y = y - 2

        -- A heading with its list of quests
        local function section(title, list, fmt, r, g, b)
            add(title .. "  (" .. #list .. ")", r, g, b)

            if #list == 0 then add("nothing", .5, .55, .65, 12) end

            for _, q in ipairs(list) do add(fmt(q), .85, .87, .92, 12) end

            y = y - 8
        end

        -- current quest logs only; finished-quest history lives in Everyone
        section("In their log, not yours", d.theyHave, function(quest)
            local done = S.IsFlaggedDone(quest.qid)

            return quest.title .. (quest.complete and "  |cff7ee2a2(they're ready to turn in)|r" or "") .. (done and "  |cff8a93a8(you finished it)|r" or "") end, S.AR, S.AG, S.AB)
        section("In your log, not theirs", d.youHave, function(quest)
            return quest.title .. (quest.complete and "  |cff7ee2a2(you're ready to turn in)|r" or "") .. (snap.completed[quest.qid] and "  |cff8a93a8(they finished it)|r" or "") end, .95, .77, .42)
        add("Both have, different progress  (" .. #d.shared .. ")", .76, .66, 1)

        if #d.shared == 0 then add("nothing", .5, .55, .65, 12) end

        for _, quest in ipairs(d.shared) do
            add(quest.title .. (quest.theyDone and not quest.youDone and "  |cff7ee2a2(they're ready to turn in)|r" or (quest.youDone and not quest.theyDone and "  |cfff3c56b(you're ready to turn in)|r" or "")), .85, .87, .92, 12)

            for _, o in ipairs(quest.diff) do add("you: " .. tostring(o.you or "-") .. "   they: " .. tostring(o.they or "-"), .6, .64, .74, 24) end
        end

        y = y - 8

        local ahead, behind = #d.theyFinished, #d.youFinished

        add(("History: they've finished %d quest%s you haven't, you've finished %d they haven't. Everyone shows them."):format(ahead, ahead == 1 and "" or "s", behind), .5, .55, .65)
    end

    page.content:SetHeight(-y + 10)
end

-- The strip above the window. Red: a partner can't sync with you until someone updates.
-- Amber: everything still syncs, but your copy is the older one.
local function versionNotice()
    local red, newer = {}, nil

    for _, partner in ipairs(S.Partners()) do
        local vs, who, ver = S.VersionState(partner.name)

        if vs == "nosync" then red[#red + 1] = S.PartnerLabel(partner.name) .. (who == "they" and " needs to update" or " is ahead of you")
        elseif vs == "newer" and not newer then newer = { S.PartnerLabel(partner.name), ver } end
    end

    local n = main.notice

    if #red > 0 then
        n:SetBackdropColor(.45, .12, .12, .95); n:SetBackdropBorderColor(1, .4, .4, .6); n.text:SetTextColor(1, .85, .85)
        n.text:SetText(S.Mark("bad") .. "Can't sync: update needed.  " .. table.concat(red, ", "))
        n:Show()
    elseif newer then
        n:SetBackdropColor(.4, .28, .06, .95); n:SetBackdropBorderColor(1, .78, .3, .6); n.text:SetTextColor(1, .92, .75)
        n.text:SetText(S.Mark("warn") .. "Outdated: " .. newer[1] .. " has a newer version (v" .. tostring(newer[2]) .. "). Sync still works; update yours.")
        n:Show()
    else n:Hide() end
end

-- Screenshot mode tag: a clear amber "TEST DATA" in the title bar while /qb testmode is on.
function S.UI_TestTag()
    if not main then return end
    if not main.testTag then
        -- just above the window, so it never covers the title or the buttons
        main.testTag = main.head:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")

        main.testTag:SetPoint("BOTTOM", main, "TOP", 0, 4); main.testTag:SetTextColor(.95, .62, .25)
        main.testTag:SetText("TEST DATA  ·  nothing is saved or sent")
    end

    main.testTag:SetShown(S.testMode ~= nil)
end

-- Updates whatever is showing
function S.UI_Update()
    if main and (main.testTag or S.testMode) then S.UI_TestTag() end

    S.Safe("the quest details", refreshDetails)
    S.GameMapStale()

    if not main or not main:IsShown() then return end

    versionNotice()

    -- a tab that hasn't been built yet (right after Apply rebuilds the windows) gets built before it's filled in
    built(current)

    if current == "path" then S.Safe("the Path tab", UpdatePath, pages.path)
    elseif current == "map" then S.Safe("the Map tab", UpdateMap)
    elseif current == "sync" then S.Safe("the Sync tab", UpdateSync, pages.sync)
    elseif current == "catchup" then if catchupNow() then S.Safe("the Catch-up tab", UpdateCatchup, pages.catchup) end
    end

    if pages.compare and pages.compare:IsShown() then UpdateCompare(pages.compare) end
    if addWin and addWin:IsShown() and addWin.refresh then S.Safe("the Add window", addWin.refresh) end
    if pages.options and pages.options:IsShown() then
        local page = pages.options.inner

        for _, checkbox in ipairs(page.checks) do checkbox.Sync() end

        pages.options.kept.Sync()
    end

    refreshProfile()
end

-- Compare: its own window, opened from a partner's right-click menu (or /qb compare)
local cmpWin

-- Opens the Compare window for a partner
function S.UI_Compare(name)
    if name then S.SelectPartner(name) end
    if not cmpWin then
        cmpWin = Window("QuestiesBestiesCompare", 370, STD_H, "Compare")

        local page = CreateFrame("Frame", nil, cmpWin); page:SetPoint("TOPLEFT", 12, -38); page:SetPoint("BOTTOMRIGHT", -12, 12)
        local inset = S.Inset(cmpWin); if inset then inset:SetPoint("TOPLEFT", 6, -30); inset:SetPoint("BOTTOMRIGHT", -6, 6); page:SetFrameLevel(inset:GetFrameLevel() + 2) end

        pages.compare = page

        BuildCompare(page)
        cmpWin:HookScript("OnShow", function() S.UI_Update() end)
    end

    cmpWin:Show(); S.UI_Update()
end

-- Options: a wider window of its own, so the page has room and scales
local optWin

-- Opens Options
function S.UI_Options()
    if not optWin then
        optWin = Window("QuestiesBestiesOptions", 480, 560, "QuestiesBesties options")

        local page = CreateFrame("Frame", nil, optWin); page:SetPoint("TOPLEFT", 12, -38); page:SetPoint("BOTTOMRIGHT", -10, 12)
        local inset = S.Inset(optWin); if inset then inset:SetPoint("TOPLEFT", 6, -30); inset:SetPoint("BOTTOMRIGHT", -6, 6); page:SetFrameLevel(inset:GetFrameLevel() + 2) end

        pages.options = page

        BuildOptions(page)

        -- tabs hanging under the window, like the main window's
        page.tabIndex, page.Tabs = {}, {}

        for i, t in ipairs(OPT_TABS) do
            local button = S.BlizzTab(optWin, "QuestiesBestiesOptionsTab" .. i, i, t[2])

            button:SetScript("OnClick", function() page.ShowTab(t[1]) end)

            page.Tabs[i] = button; page.tabIndex[t[1]] = i
        end

        page.numTabs = #page.Tabs; optWin.Tabs = page.Tabs; optWin.numTabs = #page.Tabs

        S.LayoutTabs(optWin, page.Tabs)

        -- tabs belong to the window, but selecting goes through the page: point it at the window's layout
        page.bestiesApplyTabs = function() if optWin.bestiesApplyTabs then optWin.bestiesApplyTabs() end end

        page.ShowTab("general")
        optWin:HookScript("OnShow", function() S.UI_Update() end)
        optWin:SetScale(S.Opt("scale", 1))
    end

    optWin:Show(); S.UI_Update()
end

-- Opens or closes the main window
function S.UI_Toggle(show)
    if show == nil then show = not main:IsShown() end
    if show then main:Show(); S.UI_Tab(current) else main:Hide() end
end

---------------------------------------------------------------------------
-- Everyone: one table, every quest anyone has or finished, a column per person
---------------------------------------------------------------------------
local every
local COLW = 78

-- The text and colour for one partner's cell in the Everyone window
local function cellFor(state)
    -- st: nil | { done=true } | { inLog=true, complete=bool, prog="3/8" }
    if not state then return "-", .45, .48, .56 end
    if state.done then return "done", .49, .89, .64 end
    if state.complete then return "ready", .95, .85, .4 end

    return state.prog or "in log", S.AR, S.AG, S.AB
end

-- The Everyone window: every quest in anyone's log, one column per partner
function S.UI_Everyone()
    if not every then
        every = Window("QuestiesBestiesEveryone", 560, 420, "Everyone's quests")

        every:SetFrameStrata("HIGH")

        every.sf = CreateFrame("ScrollFrame", "QuestiesBestiesEveryoneScroll", every, "UIPanelScrollFrameTemplate")

        every.sf:SetPoint("TOPLEFT", 14, -70); every.sf:SetPoint("BOTTOMRIGHT", -36, 34)

        every.content = CreateFrame("Frame", nil, every.sf); every.content:SetSize(500, 10); every.sf:SetScrollChild(every.content)

        every.sf:SetScript("OnSizeChanged", function(self, w) every.content:SetWidth(w) end)

        every.head = CreateFrame("Frame", nil, every); every.head:SetPoint("TOPLEFT", 14, -38); every.head:SetPoint("RIGHT", -36, 0); every.head:SetHeight(30)
        every.head.bg = every.head:CreateTexture(nil, "BACKGROUND"); every.head.bg:SetAllPoints(); every.head.bg:SetColorTexture(.24, .2, .13)
        every.head.cols = {}
        every.rows = {}
        every.legend = every:CreateFontString(nil, "OVERLAY", S.FONT); every.legend:SetPoint("BOTTOMLEFT", 14, 10); every.legend:SetPoint("RIGHT", -14, 0); every.legend:SetJustifyH("LEFT"); every.legend:SetTextColor(.56, .6, .7)

        every.legend:SetText("|cff7ee2a2done|r  |cfff3c56bready|r (complete, not turned in)  |cff8ab8ff3/8|r in log  |cff737a88-|r never had it.   Rows: |cffff9b92red|r = someone finished it and you haven't,  |cfff3c56byellow|r = you finished it and someone hasn't.  Dim columns are logs older than a day.")

        -- in the title bar beside the X, on the same layer and at the same size as the main window's Options button
        every.refresh = Button(every.top, "Refresh", 62); every.refresh:SetPoint("RIGHT", -4, 0); every.refresh:SetScale(.85)

        every.refresh:SetScript("OnClick", function() S.RequestPartner(); S.UI_Everyone() end)
        every.right:ClearAllPoints(); every.right:SetPoint("RIGHT", every.refresh, "LEFT", -8, 0)
        every:HookScript("OnShow", function() S.UI_Everyone() end)
    end

    -- columns: you + every partner (enabled or not) that has a log, in partner order
    local people = { { name = S.MyName(), me = true } }
    local listed = {}

    for _, partner in ipairs(S.Partners()) do listed[partner.name] = true; if partner.on and S.snaps[partner.name] then people[#people + 1] = { name = partner.name, snap = S.snaps[partner.name] } end end
    for n, sn in pairs(S.snaps) do if not listed[n] then people[#people + 1] = { name = n, snap = sn } end end   -- imports with no partner entry
    for _, person in ipairs(people) do if person.snap then person.stale = person.snap.source ~= "live" and (time() - (person.snap.at or 0)) > 86400 end end

    S.Refresh()

    -- gather quests
    local quests, order = {}, {}

    -- Adds a quest to the table (once)
    local function touch(qid, title)
        if not quests[qid] then quests[qid] = { qid = qid, title = title, st = {} }; order[#order + 1] = qid end
        if title and (not quests[qid].title or quests[qid].title:find("^Quest #")) then quests[qid].title = title end

        return quests[qid]
    end

    for qid, quest in pairs(S.log) do
        local objs = {}

        if S.ObjectiveList then for _, o in ipairs(S.ObjectiveList(qid, quest.index)) do local a, b = tostring(o.text or ""):match("(%d+)%s*/%s*(%d+)"); if a then objs[#objs + 1] = a .. "/" .. b end end end

        touch(qid, quest.title).st[1] = { inLog = true, complete = quest.complete, prog = #objs > 0 and table.concat(objs, " ") or nil }
    end

    for qid in pairs(S.completed) do touch(qid, S.QuestName(qid)).st[1] = { done = true } end
    for i = 2, #people do
        local snap = people[i].snap

        for qid, quest in pairs(snap.log) do
            local objs = {}

            for _, objective in ipairs(quest.objs or {}) do local a, b = tostring(objective):match("(%d+)%s*/%s*(%d+)"); if a then objs[#objs + 1] = a .. "/" .. b end end

            touch(qid, quest.title).st[i] = { inLog = true, complete = quest.complete, prog = #objs > 0 and table.concat(objs, " ") or nil }
        end

        for qid in pairs(snap.completed) do if not quests[qid] or not quests[qid].st[i] then touch(qid, nil).st[i] = { done = true } end end
    end

    -- only quests that matter: anyone has it in the log, or it's done by some but not all
    local rows = {}

    for _, qid in ipairs(order) do
        local quest = quests[qid]
        local anyLog, doneCount = false, 0

        for i = 1, #people do local state = quest.st[i]; if state and state.inLog then anyLog = true end; if state and state.done then doneCount = doneCount + 1 end end

        if anyLog or (doneCount > 0 and doneCount < #people) then
            local me = quest.st[1]

            quest.behind = (not (me and me.done)) and (function() for i = 2, #people do if quest.st[i] and quest.st[i].done then return true end end return false end)()
            quest.ahead = (me and me.done) and (function() for i = 2, #people do if not (quest.st[i] and quest.st[i].done) then return true end end return false end)()
            quest.title = quest.title or S.QuestName(qid)
            rows[#rows + 1] = quest
        end
    end

    table.sort(rows, function(a, b)
        local ra, rb = (a.behind and 0 or a.ahead and 1 or 2), (b.behind and 0 or b.ahead and 1 or 2)

        if ra ~= rb then return ra < rb end

        return (a.title or "") < (b.title or "")
    end)

    -- header
    for _, col in ipairs(every.head.cols) do col:Hide() end

    -- the window grows with the number of people (up to 860 wide), then the columns narrow, so ten
    -- partners still fit without anything running off the side
    local np = #people
    local W = math.max(560, math.min(860, 50 + 170 + np * COLW))

    every:SetWidth(W)

    local headW = W - 50
    local COLW = math.max(44, math.min(COLW, math.floor((headW - 150) / np)))
    local nameW = math.max(120, headW - COLW * np - 8)

    for i, person in ipairs(people) do
        local c = every.head.cols[i]

        if not c then c = every.head:CreateFontString(nil, "OVERLAY", "GameFontNormal"); every.head.cols[i] = c end

        c:ClearAllPoints(); c:SetPoint("LEFT", every.head, "LEFT", nameW + (i - 1) * COLW, 0); c:SetWidth(COLW); c:SetJustifyH("CENTER"); c:SetWordWrap(false)
        c:SetText(person.me and "You" or (S.PartnerLabel(person.name) .. (person.stale and "\n|cff8891a5" .. agoShort(person.snap.at) .. "|r" or ""))); c:SetTextColor(S.TR, S.TG, S.TB); c:Show()
    end

    for i = np + 1, #every.head.cols do every.head.cols[i]:Hide() end

    -- rows
    for _, row in ipairs(every.rows) do row:Hide() end

    local y = 0

    for n, row in ipairs(rows) do
        local r = every.rows[n]

        if not r then
            r = CreateFrame("Frame", nil, every.content); r:SetHeight(ROW)
            r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
            r.title = r:CreateFontString(nil, "OVERLAY", S.FONT); r.title:SetPoint("LEFT", 4, 0); r.title:SetJustifyH("LEFT"); r.title:SetWordWrap(false)
            r.cells = {}
            every.rows[n] = r
        end

        r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", 0, 0)
        r.title:SetWidth(nameW - 8); r.title:SetText((row.behind and S.Mark("bad") or (row.ahead and S.Mark("warn") or "")) .. row.title)

        if row.behind then r.bg:SetColorTexture(1, .3, .3, .12); r.title:SetTextColor(1, .75, .72)
        elseif row.ahead then r.bg:SetColorTexture(1, .8, .2, .1); r.title:SetTextColor(1, .92, .7)
        else r.bg:SetColorTexture(1, 1, 1, n % 2 == 0 and .03 or 0); r.title:SetTextColor(.9, .92, 1) end
        for i = 1, #people do
            local cell = r.cells[i]

            if not cell then cell = r:CreateFontString(nil, "OVERLAY", S.FONT); r.cells[i] = cell end

            cell:ClearAllPoints(); cell:SetPoint("LEFT", r, "LEFT", nameW + (i - 1) * COLW, 0); cell:SetWidth(COLW); cell:SetJustifyH("CENTER")

            local t, cr, cg, cb = cellFor(row.st[i])

            if people[i].stale then cr, cg, cb = cr * .55, cg * .55, cb * .55 end

            cell:SetText(t); cell:SetTextColor(cr, cg, cb); cell:Show()
        end

        for i = #people + 1, #r.cells do r.cells[i]:Hide() end

        r:Show()

        y = y + ROW + 1
    end

    every.content:SetHeight(math.max(y, 10))
    every.right:SetText(#rows .. " quests  |  " .. (#people - 1) .. " partner" .. (#people == 2 and "" or "s"))
    every:Show()
end

---------------------------------------------------------------------------
-- Right-click menus. Our own, because EasyMenu/UIDropDownMenu don't exist on this client.
-- Items: { text, func, isTitle, disabled, danger, menuList = { ...submenu items } }
---------------------------------------------------------------------------
S.menus = S.menus or {}

local function HideMenus(from) for l = from or 1, #S.menus do S.menus[l]:Hide() end end

S.HideMenus = HideMenus

-- One level of the right-click menu, made when first needed
local function MenuFrame(level)
    local m = S.menus[level]

    if m then return m end

    m = Box(UIParent, "QuestiesBestiesMenu" .. level)

    m:SetFrameStrata("FULLSCREEN_DIALOG"); m:SetFrameLevel(50 + level * 5); m:SetClampedToScreen(true); m:EnableMouse(true)
    m:SetBackdropColor(.1, .12, .17, .98); m:SetBackdropBorderColor(.33, .38, .5, 1)

    m.rows = {}

    m:Hide()

    if level == 1 then
        tinsert(UISpecialFrames, "QuestiesBestiesMenu1")
        m:SetScript("OnHide", function() HideMenus(2) end)
        m:RegisterEvent("GLOBAL_MOUSE_DOWN")
        m:SetScript("OnEvent", function(self)
            if not self:IsShown() then return end

            for _, menu in ipairs(S.menus) do if menu:IsShown() and menu:IsMouseOver() then return end end

            HideMenus(1)
        end)
    end

    S.menus[level] = m

    return m
end

-- Shows a right-click menu (our own; the game's dropdown menus don't exist here)
function S.ShowMenu(items, anchor, level)
    level = level or 1

    HideMenus(level)

    local m = MenuFrame(level)
    local w = 110

    for i, item in ipairs(items) do
        local row = m.rows[i]

        if not row then
            row = CreateFrame("Button", nil, m); row:SetHeight(ROW)
            row.hl = row:CreateTexture(nil, "HIGHLIGHT"); row.hl:SetAllPoints(); row.hl:SetColorTexture(S.AR, S.AG, S.AB, .18)
            row.text = row:CreateFontString(nil, "OVERLAY", S.FONT); row.text:SetPoint("LEFT", 10, 0); row.text:SetJustifyH("LEFT")
            row.arrow = row:CreateFontString(nil, "OVERLAY", S.FONT); row.arrow:SetPoint("RIGHT", -8, 0); row.arrow:SetText(">"); row.arrow:SetTextColor(.56, .6, .7)
            row.check = row:CreateTexture(nil, "ARTWORK"); row.check:SetSize(14, 14); row.check:SetPoint("RIGHT", -6, 0); row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            row.box = row:CreateTexture(nil, "BORDER"); row.box:SetSize(18, 18); row.box:SetPoint("CENTER", row.check); row.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
            m.rows[i] = row
        end

        local pad = 7

        row:ClearAllPoints(); row:SetPoint("TOPLEFT", pad, -pad - (i - 1) * ROW); row:SetPoint("RIGHT", m, "RIGHT", -pad, 0)
        row.text:SetText(item.text or "")

        if item.isTitle then row.text:SetTextColor(S.AR, S.AG, S.AB)
        elseif item.disabled then row.text:SetTextColor(.42, .46, .55)
        elseif item.danger then row.text:SetTextColor(1, .61, .57)
        else row.text:SetTextColor(.9, .92, .97) end
        row.arrow:SetShown(item.menuList ~= nil)
        row.check:SetShown(item.checked == true)
        row.box:SetShown(item.box == true)

        if item.isTitle or item.disabled then row.hl:SetAlpha(0) else row.hl:SetAlpha(1) end

        row:SetScript("OnEnter", function(self)
            if item.menuList and not item.disabled then S.ShowMenu(item.menuList, self, level + 1) else HideMenus(level + 1) end
        end)

        row:SetScript("OnClick", function()
            if item.isTitle or item.disabled or item.menuList then return end

            HideMenus(1)

            if item.func then item.func() end

            -- a box to tick: the menu stays open for the next one, with the new ticks
            if item.stay then S.ShowMenu(item.stay(), anchor, level) end
        end)

        row:Show()

        w = math.max(w, row.text:GetStringWidth() + ((item.menuList or item.checked ~= nil) and 40 or 26))
    end

    for i = #items + 1, #m.rows do m.rows[i]:Hide() end

    local pad2 = 14

    m:SetSize(math.min(w, 320) + pad2, #items * ROW + pad2)
    m:ClearAllPoints()

    if level > 1 then m:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 4)
    elseif type(anchor) == "table" then m:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    else
        local x, y = GetCursorPosition(); local s = UIParent:GetEffectiveScale()

        m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s - 4, y / s + 4)
    end

    m:Show()
end

---------------------------------------------------------------------------
-- Small pop-ups: a question, or one line to type
---------------------------------------------------------------------------
local function BuildSave()
    save = Window("QuestiesBestiesSaveFrame", 250, 120, "")

    save:SetFrameStrata("DIALOG")

    save.meta = save:CreateFontString(nil, "OVERLAY", S.FONT); save.meta:SetPoint("TOPLEFT", 14, -38); save.meta:SetTextColor(.56, .6, .7); save.meta:SetWidth(222); save.meta:SetJustifyH("LEFT")
    save.eb = CreateFrame("EditBox", nil, save, "InputBoxTemplate"); save.eb:SetSize(216, 22); save.eb:SetPoint("TOPLEFT", 19, -60); save.eb:SetAutoFocus(true)
    save.ok = Button(save, "Save", 60); save.ok:SetPoint("BOTTOMLEFT", 12, 10)
    save.no = Button(save, "Discard", 64); save.no:SetPoint("LEFT", save.ok, "RIGHT", 4, 0)

    save.eb:SetScript("OnEnterPressed", function() save.ok:Click() end)

    -- every pop-up on this frame: buttons centred along the bottom, the box centred over the window you're using
    save:HookScript("OnShow", function(self)
        local okW = self.ok:GetWidth() or 60
        local total = okW + (self.no:IsShown() and (4 + (self.no:GetWidth() or 64)) or 0)

        self.ok:ClearAllPoints(); self.ok:SetPoint("BOTTOMLEFT", self, "BOTTOM", -total / 2, 10)

        local w = S.activeWin

        if not (w and w ~= self and w:IsShown()) then w = _G.QuestiesBestiesFrame end
        if w and w ~= self and w:IsShown() then self:ClearAllPoints(); self:SetPoint("CENTER", w, "CENTER", 0, 0) end
    end)

    save.eb:SetScript("OnEscapePressed", function() save.eb:ClearFocus() end)
end

-- Puts in the title and the text, and makes the small dialog wide enough for the whole title
local function fillSave(title, hint)
    save.title:SetText(title)

    local w = math.max(250, math.ceil(save.title:GetUnboundedStringWidth()) + 88)   -- 88: the icon before it, the X after it

    save:SetWidth(w); save.meta:SetWidth(w - 28); save.eb:SetWidth(w - 34)
    save.meta:SetText(hint or "")
end

-- size the small dialog to its hint text so nothing overlaps the edit box
local function fitSave()
    local h = math.max(12, save.meta:GetStringHeight() or 12)

    save.eb:ClearAllPoints(); save.eb:SetPoint("TOPLEFT", 19, -(40 + h + 8))
    save:SetHeight(40 + h + 8 + 22 + 44)
end

-- Yes/no question built on the save window (no text box).
-- stay: OK leaves it open. For a reload: Forever refuses one from a button that's no longer on screen.
function S.UI_Confirm(title, hint, okText, onOk, stay)
    fillSave(title, hint)
    save.eb:Hide()
    save.ok:SetText(okText or "OK"); save.no:SetText("Cancel"); save.no:Show()
    save.ok:SetScript("OnClick", function() if not stay then save:Hide() end onOk() end)
    save.no:SetScript("OnClick", function() save:Hide() end)

    local h = math.max(12, save.meta:GetStringHeight() or 12)

    save:SetHeight(40 + h + 8 + 44)
    save:Show()
end

-- Generic one-line prompt built on the save window.
function S.UI_Prompt(title, hint, default, okText, onOk)
    save.eb:Show()
    fillSave(title, hint)
    save.eb:SetText(default or "")
    save.ok:SetText(okText or "OK"); save.no:SetText("Cancel"); save.no:Show()
    save.ok:SetScript("OnClick", function() local v = save.eb:GetText(); save:Hide(); onOk(v) end)
    save.no:SetScript("OnClick", function() save:Hide() end)
    fitSave(); save:Show(); save.eb:SetFocus()
end

---------------------------------------------------------------------------
-- Export / import box
---------------------------------------------------------------------------
local function BuildBox()
    box = Window("QuestiesBestiesBoxFrame", 460, 250, "QuestiesBesties")

    box:SetFrameStrata("DIALOG")

    local sf = CreateFrame("ScrollFrame", "QuestiesBestiesBoxScroll", box, "UIPanelScrollFrameTemplate")

    sf:SetPoint("TOPLEFT", 18, -60); sf:SetPoint("BOTTOMRIGHT", -36, 42)

    local field = Box(box); field:SetPoint("TOPLEFT", sf, "TOPLEFT", -4, 4); field:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 22, -4)

    field:SetBackdropColor(0, 0, 0, .35); field:SetBackdropBorderColor(.3, .35, .48, 1); field:SetFrameLevel(math.max(0, sf:GetFrameLevel() - 1))

    box.field = field

    local editBox = CreateFrame("EditBox", nil, sf); editBox:SetMultiLine(true); editBox:SetAutoFocus(false); editBox:SetFontObject(ChatFontSmall); editBox:SetMaxLetters(0)

    editBox:SetWidth(408); editBox:SetTextInsets(4, 4, 4, 4); editBox:SetTextColor(S.TR, S.TG, S.TB); editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    if editBox.SetBlinkSpeed then editBox:SetBlinkSpeed(0.5) end

    -- the field lights up while it has focus and shows a placeholder when empty, so there's never any doubt it's active
    box.placeholder = editBox:CreateFontString(nil, "OVERLAY", S.FONT); box.placeholder:SetPoint("TOPLEFT", 6, -5); box.placeholder:SetTextColor(.45, .5, .6); box.placeholder:SetText("Ctrl+V to paste here")

    editBox:SetScript("OnEditFocusGained", function(self) if box.field then box.field:SetBackdropBorderColor(S.AR, S.AG, S.AB, 1); box.field:SetBackdropColor(0, 0, 0, .5) end; if self:GetText() == "" then box.placeholder:SetText("|cff8ab8ff|  |rCtrl+V to paste here") end end)
    editBox:SetScript("OnEditFocusLost", function(self) if box.field then box.field:SetBackdropBorderColor(.3, .35, .48, 1); box.field:SetBackdropColor(0, 0, 0, .35) end; box.placeholder:SetText("Ctrl+V to paste here") end)

    sf:SetScrollChild(editBox); box.eb = editBox

    -- an empty multi-line edit box has no height, so clicks in the empty area would miss it
    sf:EnableMouse(true)
    sf:SetScript("OnMouseDown", function() editBox:SetFocus() end)
    sf:SetScript("OnSizeChanged", function(self, w, h) editBox:SetWidth(w - 4); if editBox:GetHeight() < h then editBox:SetHeight(h) end end)
    editBox:SetScript("OnTextChanged", function(self) local height = sf:GetHeight(); if self:GetHeight() < height then self:SetHeight(height) end; box.placeholder:SetShown(self:GetText() == "" and box.ok:IsShown()) end)
    editBox:SetHeight(150)

    box.hint = box:CreateFontString(nil, "OVERLAY", S.FONT); box.hint:SetPoint("TOPLEFT", 14, -38); box.hint:SetWidth(432); box.hint:SetJustifyH("LEFT"); box.hint:SetWordWrap(false); box.hint:SetTextColor(.72, .76, .85)
    box.ok = Button(box, "Import", 80); box.ok:SetPoint("BOTTOMRIGHT", -14, 10)

    box.ok:SetScript("OnClick", function() S.ImportString(box.eb:GetText()); box:Hide() end)

    local button = Button(box, "Close", 60); button:SetPoint("RIGHT", box.ok, "LEFT", -4, 0); button:SetScript("OnClick", function() box:Hide() end)
end

-- The Export box: your quest log as a string
function S.UI_ShowExport()
    local text = S.MakeSnapshot()

    box.title:SetText("Export: quest log")
    box.hint:SetText("Ctrl+C to copy, send it to your friend, they paste it into Import.  (" .. #text .. " characters)")
    box.eb:SetText(text); box.ok:Hide(); box:Show(); box.placeholder:Hide()
    box.eb:SetFocus(); box.eb:HighlightText()
end

-- The Import box
function S.UI_ShowImport()
    box.title:SetText("Import"); box.hint:SetText("Paste a friend's quest-log string (STR3...), then Import.")
    box.eb:SetText(""); box.ok:Show(); box:Show(); box.placeholder:Show(); box.eb:SetFocus(); box.eb:SetCursorPosition(0)
end

---------------------------------------------------------------------------
-- Offline sync window: your string for one partner on top, theirs pasted underneath.
---------------------------------------------------------------------------
-- A boxed, scrolling, multi-line text field (the same field the Export / Import box uses).
local function TextField(parent, scrollName, placeholder)
    local sf = CreateFrame("ScrollFrame", scrollName, parent, "UIPanelScrollFrameTemplate")
    local field = Box(parent); field:SetPoint("TOPLEFT", sf, "TOPLEFT", -4, 4); field:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 22, -4)

    field:SetBackdropColor(0, 0, 0, .35); field:SetBackdropBorderColor(.3, .35, .48, 1); field:SetFrameLevel(math.max(0, sf:GetFrameLevel() - 1))

    local editBox = CreateFrame("EditBox", nil, sf); editBox:SetMultiLine(true); editBox:SetAutoFocus(false); editBox:SetFontObject(ChatFontSmall); editBox:SetMaxLetters(0)

    editBox:SetWidth(380); editBox:SetTextInsets(4, 4, 4, 4); editBox:SetTextColor(S.TR, S.TG, S.TB); editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    sf:SetScrollChild(editBox)

    local ph = editBox:CreateFontString(nil, "OVERLAY", S.FONT); ph:SetPoint("TOPLEFT", 6, -5); ph:SetTextColor(.45, .5, .6); ph:SetText(placeholder or "")

    editBox:SetScript("OnEditFocusGained", function() field:SetBackdropBorderColor(S.AR, S.AG, S.AB, 1); field:SetBackdropColor(0, 0, 0, .5) end)
    editBox:SetScript("OnEditFocusLost", function() field:SetBackdropBorderColor(.3, .35, .48, 1); field:SetBackdropColor(0, 0, 0, .35) end)

    -- an empty multi-line edit box has no height, so clicks in the empty area would miss it
    sf:EnableMouse(true)
    sf:SetScript("OnMouseDown", function() editBox:SetFocus() end)
    sf:SetScript("OnSizeChanged", function(self, w, h) editBox:SetWidth(w - 4); if editBox:GetHeight() < h then editBox:SetHeight(h) end end)
    editBox:SetHeight(72)

    return { sf = sf, eb = editBox, field = field, placeholder = ph }
end

-- The line saying what an offline string will hold
local function offlineStatus(f)
    local name = f.who

    if not name then
        f.keyLine:SetText("|cff8a93a8Pick a partner at the top right, or paste a string from anyone below.|r")
        f.make:SetEnabled(false); f.full:SetEnabled(false)

        return
    end

    f.make:SetEnabled(true); f.full:SetEnabled(true)

    local who = S.PartnerLabel(name)

    if S.KeyState(name) == "signed" then
        f.keyLine:SetText("|cff7ee2a2" .. S.Mark("good", true) .. "Signed.|r You and " .. who .. " have swapped keys, so strings are checked on both sides.")
    else
        f.keyLine:SetText("|cfff3c56b" .. S.Mark("warn", true) .. "Offline sync needs one live sync|r to swap keys. Until then you can send a full copy; " .. who .. " gets a warning to confirm.")
    end
end

-- Shows one part of a long offline string to copy
local function offlineShowPart(f)
    local parts = f.parts

    if not parts then
        f.out.eb:SetText(""); f.out.placeholder:Show(); f.outInfo:SetText(""); f.nextBtn:Hide(); f.copy:SetEnabled(false)

        return
    end

    local i = f.part or 1

    f.out.placeholder:Hide()
    f.out.eb:SetText(parts[i]); f.out.eb:SetCursorPosition(0)

    local info = f.info or {}
    local what = info.kind == "D" and ((info.changes or 0) .. (info.changes == 1 and " change" or " changes") .. " since their copy #" .. tostring(info.base)) or "Full copy"

    f.outInfo:SetText(what .. (#parts > 1 and ("  ·  part " .. i .. " of " .. #parts) or "") .. "  ·  " .. #parts[i] .. " characters")
    f.nextBtn:SetShown(#parts > 1); f.nextBtn:SetText(i < #parts and "Next part" or "First part")
    f.copy:SetEnabled(true)
end

-- Makes the offline string for a partner
local function offlineMake(f, forceFull)
    if not f.who then return end

    local parts, info = S.OfflineExport(f.who, forceFull)

    if not parts then f.result:SetText("|cffff9b92" .. S.Mark("bad") .. tostring(info) .. "|r"); return end

    f.parts, f.info, f.part = parts, info, 1

    offlineShowPart(f)
    f.out.eb:SetFocus(); f.out.eb:HighlightText()
    f.result:SetText("|cff8a93a8Ctrl+C to copy" .. (#parts > 1 and (" this part; it comes in " .. #parts .. " parts so each fits a Discord message. Send them all.") or ", then send it to " .. S.PartnerLabel(f.who) .. " any way you like.") .. "|r")
end

-- Reads a pasted offline string and asks before using it when needed
local function offlineImport(f)
    local text = f.inn.eb:GetText() or ""
    local packed, got, need = S.OfflineCollect(text)

    if not packed then
        if need > 0 then f.result:SetText("|cfff3c56b" .. S.Mark("warn") .. "Got part " .. got .. " of " .. need .. ".|r Paste the other part" .. (need - got == 1 and "" or "s") .. " after it (any order), then Import.")
        else f.result:SetText("|cffff9b92" .. S.Mark("bad") .. "No offline sync string in there.|r It starts with STO1: (a quest-log string goes in Import in the Compare window).") end
        return
    end

    local d, err = S.OfflineRead(packed)

    if not d then f.result:SetText("|cffff9b92" .. S.Mark("bad") .. tostring(err) .. "|r"); return end

    local verdict, why = S.OfflineCheck(d)

    -- Uses the string once it's accepted
    local function apply()
        local ok, line = S.OfflineApply(d, verdict)

        if ok then
            f.result:SetText("|cff7ee2a2" .. S.Mark("good") .. line .. "|r"); f.inn.eb:SetText(""); f.inn.placeholder:Show()

            local partner = S.FindPartner(d.from); if partner then f.who = partner.name; f.title:SetText("Offline sync: " .. S.PartnerLabel(partner.name)); f.pick:Refresh() end

            msg(line)
        else f.result:SetText("|cffff9b92" .. S.Mark("bad") .. tostring(line) .. "|r") end
        offlineStatus(f)
    end

    if verdict == "ok" then apply()
    elseif verdict == "confirm" then
        f.result:SetText("|cfff3c56b" .. S.Mark("warn") .. "Waiting for you to confirm.|r")
        S.UI_Confirm("Import an unsigned string?", why, "Import", apply)
    else f.result:SetText("|cffff9b92" .. S.Mark("bad") .. "|r" .. tostring(why)) end
end

-- name: the partner to make a string for (nil = none picked yet). text: a string to drop in the paste box.
function S.UI_Offline(name, text)
    if not offWin then
        offWin = Window("QuestiesBestiesOffline", 460, 430, "Offline sync")

        local frame = offWin

        frame:SetFrameStrata("DIALOG")

        frame.hint = frame:CreateFontString(nil, "OVERLAY", S.FONT); frame.hint:SetPoint("TOPLEFT", 14, -38); frame.hint:SetJustifyH("LEFT"); frame.hint:SetTextColor(.72, .76, .85); frame.hint:SetWordWrap(false)

        frame.hint:SetText("Not online together? Swap strings.")

        frame.pick = Dropdown(frame, 130, function() return frame.who and S.PartnerLabel(frame.who) or "pick a partner" end, function()
            local items = {}

            for _, partner in ipairs(S.Partners()) do
                items[#items + 1] = { text = S.PartnerLabel(partner.name), checked = frame.who == partner.name, func = function() S.UI_Offline(partner.name) end }
            end

            if #items == 0 then items[1] = { text = "No partners yet", disabled = true } end

            return items
        end)

        frame.pick:SetPoint("TOPRIGHT", -14, -34)
        frame.hint:SetPoint("RIGHT", frame.pick, "LEFT", -8, 0)

        frame.keyLine = frame:CreateFontString(nil, "OVERLAY", S.FONT); frame.keyLine:SetPoint("TOPLEFT", 14, -62); frame.keyLine:SetPoint("RIGHT", -14, 0); frame.keyLine:SetJustifyH("LEFT"); frame.keyLine:SetHeight(24); frame.keyLine:SetJustifyV("TOP")

        -- your string
        frame.outHead = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal"); frame.outHead:SetPoint("TOPLEFT", 14, -94); frame.outHead:SetText("Your string"); frame.outHead:SetTextColor(S.LabelColor())
        frame.outInfo = frame:CreateFontString(nil, "OVERLAY", S.FONT); frame.outInfo:SetPoint("TOPLEFT", frame.outHead, "TOPRIGHT", 10, -1); frame.outInfo:SetPoint("RIGHT", -14, 0); frame.outInfo:SetJustifyH("RIGHT"); frame.outInfo:SetTextColor(.56, .6, .7); frame.outInfo:SetWordWrap(false)
        frame.out = TextField(frame, "QuestiesBestiesOfflineOut", "Press Make string")

        frame.out.sf:SetPoint("TOPLEFT", 18, -116); frame.out.sf:SetPoint("TOPRIGHT", -36, -116); frame.out.sf:SetHeight(72)

        frame.make = Button(frame, "Make string", 96); frame.make:SetPoint("TOPLEFT", 14, -198)

        frame.make:SetScript("OnClick", function() offlineMake(frame, false) end)
        frame.make:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Make string"); GameTooltip:AddLine("Everything that changed since the last copy your partner confirmed. If they hold nothing yet, or you haven't swapped keys, it is a full copy.", 1, 1, 1, true); GameTooltip:Show() end)
        frame.make:SetScript("OnLeave", function() GameTooltip:Hide() end)

        frame.full = Button(frame, "Full copy", 80); frame.full:SetPoint("LEFT", frame.make, "RIGHT", 4, 0)

        frame.full:SetScript("OnClick", function() offlineMake(frame, true) end)
        frame.full:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Full copy"); GameTooltip:AddLine("Your whole quest log and history, whatever they hold. Use it when their side says a string doesn't continue from the update they have.", 1, 1, 1, true); GameTooltip:Show() end)
        frame.full:SetScript("OnLeave", function() GameTooltip:Hide() end)

        frame.copy = Button(frame, "Select all", 80); frame.copy:SetPoint("LEFT", frame.full, "RIGHT", 4, 0)

        frame.copy:SetScript("OnClick", function() frame.out.eb:SetFocus(); frame.out.eb:HighlightText() end)

        frame.nextBtn = Button(frame, "Next part", 80); frame.nextBtn:SetPoint("TOPRIGHT", -14, -198)

        frame.nextBtn:SetScript("OnClick", function() if frame.parts then frame.part = (frame.part or 1) % #frame.parts + 1; offlineShowPart(frame); frame.out.eb:SetFocus(); frame.out.eb:HighlightText() end end)

        -- their string
        frame.inHead = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal"); frame.inHead:SetPoint("TOPLEFT", 14, -234); frame.inHead:SetText("Their string"); frame.inHead:SetTextColor(S.LabelColor())
        frame.inn = TextField(frame, "QuestiesBestiesOfflineIn", "Ctrl+V to paste here. Several parts can go in one after another.")

        frame.inn.sf:SetPoint("TOPLEFT", 18, -256); frame.inn.sf:SetPoint("TOPRIGHT", -36, -256); frame.inn.sf:SetHeight(72)
        frame.inn.eb:SetScript("OnTextChanged", function(self) frame.inn.placeholder:SetShown(self:GetText() == "") end)

        frame.result = frame:CreateFontString(nil, "OVERLAY", S.FONT); frame.result:SetPoint("TOPLEFT", 14, -338); frame.result:SetPoint("RIGHT", -14, 0); frame.result:SetJustifyH("LEFT"); frame.result:SetJustifyV("TOP"); frame.result:SetHeight(48)
        frame.imp = Button(frame, "Import", 80); frame.imp:SetPoint("BOTTOMRIGHT", -14, 10)

        frame.imp:SetScript("OnClick", function() offlineImport(frame) end)

        frame.clr = Button(frame, "Clear", 60); frame.clr:SetPoint("RIGHT", frame.imp, "LEFT", -4, 0)

        frame.clr:SetScript("OnClick", function() frame.inn.eb:SetText(""); frame.inn.placeholder:Show(); frame.result:SetText("") end)

        frame.help = Button(frame, "How it works", 100); frame.help:SetPoint("BOTTOMLEFT", 14, 10)

        frame.help:SetScript("OnClick", function() if S.UI_Help then S.UI_Help("offline") end end)
        frame:SetScale(S.Opt("scale", 1))
    end

    local frame = offWin

    if name then local partner = S.FindPartner(name); name = partner and partner.name or nil end
    if name ~= frame.who or not frame.shownOnce then frame.parts, frame.info, frame.part = nil, nil, nil end

    frame.shownOnce = true
    frame.who = name or frame.who

    if frame.who and not S.FindPartner(frame.who) then frame.who = nil end

    frame.title:SetText(frame.who and ("Offline sync: " .. S.PartnerLabel(frame.who)) or "Offline sync")
    frame.pick:Refresh()
    frame.result:SetText("")
    offlineStatus(frame); offlineShowPart(frame)

    if text and text ~= "" then frame.inn.eb:SetText(text); frame.inn.placeholder:Hide() end

    frame:Show()

    if text and text ~= "" then offlineImport(frame) end
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------
local mm

-- The minimap button
local function BuildMinimap()
    mm = CreateFrame("Button", "QuestiesBestiesMinimapButton", Minimap)

    mm:SetSize(31, 31); mm:SetFrameStrata("MEDIUM"); mm:SetFrameLevel(8)
    mm:RegisterForClicks("LeftButtonUp", "RightButtonUp"); mm:RegisterForDrag("LeftButton")

    -- The same ring and glow as every other addon's button (by file number, as LibDBIcon does). Our picture has a rim
    -- of its own; at this size the ring covers it.
    local icon = mm:CreateTexture(nil, "ARTWORK"); icon:SetSize(23, 23); icon:SetPoint("CENTER"); icon:SetTexture("Interface\\AddOns\\QuestiesBesties\\Media\\icon")
    local ring = mm:CreateTexture(nil, "OVERLAY"); ring:SetSize(50, 50); ring:SetPoint("TOPLEFT"); ring:SetTexture(136430)   -- Minimap\MiniMap-TrackingBorder

    mm:SetHighlightTexture(136477)   -- Minimap\UI-Minimap-ZoomButton-Highlight

    -- Follows the minimap's edge: round, square (square map addons set GetMinimapShape) and the corner/side shapes.
    -- true = that quarter is round. Quarters: 1 bottom-right, 2 bottom-left, 3 top-right, 4 top-left.
    local SHAPES =
    {
        ["ROUND"] = { true, true, true, true }, ["SQUARE"] = { false, false, false, false },
        ["CORNER-TOPLEFT"] = { false, false, false, true }, ["CORNER-TOPRIGHT"] = { false, false, true, false },
        ["CORNER-BOTTOMLEFT"] = { false, true, false, false }, ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
        ["SIDE-LEFT"] = { false, true, false, true }, ["SIDE-RIGHT"] = { true, false, true, false },
        ["SIDE-TOP"] = { false, false, true, true }, ["SIDE-BOTTOM"] = { true, true, false, false },
        ["TRICORNER-TOPLEFT"] = { false, true, true, true }, ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
        ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true }, ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
    }

    -- Places the button around the minimap (round or square)
    local function place()
        local a = math.rad(QuestiesBestiesDB.minimapAngle or 200)
        local x, y = math.cos(a), math.sin(a)
        local q = 1

        if x < 0 then q = q + 1 end
        if y > 0 then q = q + 2 end

        local shape = "ROUND"

        if type(GetMinimapShape) == "function" then local ok, v = pcall(GetMinimapShape); if ok and type(v) == "string" then shape = v end end

        local quads = SHAPES[shape] or SHAPES.ROUND
        local width = (Minimap:GetWidth() or 140) / 2 + 5
        local height = (Minimap:GetHeight() or 140) / 2 + 5

        if quads[q] then x, y = x * width, y * height
        else
            local dw, dh = math.sqrt(2 * width * width) - 10, math.sqrt(2 * height * height) - 10

            x = math.max(-width, math.min(x * dw, width)); y = math.max(-height, math.min(y * dh, height))
        end

        mm:ClearAllPoints(); mm:SetPoint("CENTER", Minimap, "CENTER", x, y)
    end

    S.MinimapPlace = place

    -- a square map addon may load after us or resize the map: place again then
    Minimap:HookScript("OnSizeChanged", function() pcall(place) end)

    local frame = CreateFrame("Frame"); frame:RegisterEvent("PLAYER_ENTERING_WORLD")

    frame:SetScript("OnEvent", function() C_Timer.After(1, function() pcall(place) end) end)
    mm:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", function()
        local mx, my = Minimap:GetCenter(); local cx, cy = GetCursorPosition(); local s = UIParent:GetEffectiveScale()

        QuestiesBestiesDB.minimapAngle = math.deg(math.atan2(cy / s - my, cx / s - mx)); place()
    end) end)

    mm:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    mm:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" then S.UI_PathMap() else S.UI_Toggle() end
    end)

    mm:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT"); GameTooltip:AddLine("|TInterface\\AddOns\\QuestiesBesties\\Media\\icon:16:16:0:0|t QuestiesBesties")

        local step = S.steps[S.CurrentIndex()]

        if step then GameTooltip:AddLine("Next: " .. S.StepLabel(step), .8, .83, .9, true) end

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Left: window   Right: map   Drag: move", .5, .8, 1)
        GameTooltip:Show()
    end)

    mm:SetScript("OnLeave", function() GameTooltip:Hide() end)
    place()

    if QuestiesBestiesDB.hideMinimap then mm:Hide() end
end

-- Key bindings (Bindings.xml)
BINDING_HEADER_QUESTIESBESTIES = "QuestiesBesties"
BINDING_NAME_QUESTIESBESTIES_DONE = "Mark current step done"
BINDING_NAME_QUESTIESBESTIES_MAP = "Toggle map"
BINDING_NAME_QUESTIESBESTIES_WINDOW = "Toggle window"

-- The key bindings
function QuestiesBesties_Bind(what)
    if what == "done" then QuestiesBestiesDB.manual[S.CurrentIndex()] = true; S.Recalc(false)
    elseif what == "map" then S.UI_PathMap()
    elseif what == "window" then S.UI_Toggle() end
end

-- Builds every window at login
function S.UI_Init()
    BuildMain(); BuildSave(); BuildBox(); BuildMinimap()
    S.Safe("the game's map", S.GameMapBuild)
    S.UI_Tab(current)

    if QuestiesBestiesDB.shown ~= false then main:Show() end

    main:HookScript("OnShow", function() QuestiesBestiesDB.shown = true; S.UI_Update() end)
    main:HookScript("OnHide", function() QuestiesBestiesDB.shown = false end)
end

-- Reset all settings: builds every QuestiesBesties window again, without a /reload.
-- The old frames are hidden and left alone (the game can't delete frames); the new ones take their names.
function S.UI_Rebuild()
    local wasShown = main and main:IsShown()
    local optOpen, optTab = optWin and optWin:IsShown(), pages.options and pages.options.tab

    for _, window in ipairs(S.windows or {}) do pcall(window.Hide, window) end

    if S.HideMenus then S.HideMenus(1) end

    for _, menu in ipairs(S.menus or {}) do pcall(menu.Hide, menu) end

    S.windows, S.menus = {}, {}
    main, tabs, pages, builders = nil, {}, {}, {}
    save, box, info, share, ask, cmpWin, optWin, profWin, every, details = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
    addWin, invWin, offWin = nil, nil, nil

    if S.GuideReset then S.GuideReset() end

    tabOrder = {}
    S.tabTextPt = nil

    BuildMain(); BuildSave(); BuildBox()
    main:HookScript("OnShow", function() QuestiesBestiesDB.shown = true; S.UI_Update() end)
    main:HookScript("OnHide", function() QuestiesBestiesDB.shown = false end)
    S.UI_Tab(current)

    if wasShown then main:Show() end
    if optOpen then S.UI_Options(); if optTab and pages.options and pages.options.ShowTab then pages.options.ShowTab(optTab) end end

    S.UI_Update()
end
