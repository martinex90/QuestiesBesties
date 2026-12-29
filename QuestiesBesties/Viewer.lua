-- QuestiesBesties: its own maps. Zone artwork from the client's map tiles (plus the player's explored patches), on the Map tab
-- with numbered pins and a list of the places, and as small maps for other windows.
local _, S = ...
local msg = S.msg

local BG = { bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 }
local BD = BackdropTemplateMixin and "BackdropTemplate" or nil
local HEAD_ROW, FOOT_ROW = 26, 18        -- the rows above and under the map
local PANEL_W, PANEL_H = 220, 110         -- the least room the list keeps: beside the map its width, under it its height
local BESIDE_W = 620                      -- from this width on the list is beside the map, else under it
local ROW_H, ROW_1, HEAD_H = 32, 20, 22   -- a row with two lines, with one, a zone's heading

local page, canvas, art, view, panel, content
local zoom, ox, dy = 1, 0, 0          -- map zoom and pan (content offset inside the viewport, dy <= 0)
local baseW, baseH = 1, 1              -- the map's size at zoom 1
local drawnW, drawnH                  -- the page's size it was drawn for
local tiles, fogs, lines, dots, pins = {}, {}, {}, {}, {}
local lineN, dotN, pinN = 0, 0, 0
local shown, zones                    -- what the map shows, and its places by zone for the list
local viewMap                         -- the zone on the map
local artCache = {}
local rowFrames, headFrames = {}, {}
local collapsed = {}                  -- the zones you folded (true) or unfolded (false) in the list, by map
local MANY = 60                       -- with more places than this only the zone on the map is unfolded
local lit                             -- the quest whose pins are ringed

local KIND_TEXT = { pickup = "PICK UP", turnin = "TURN IN", ["do"] = "DO" }

---------------------------------------------------------------------------
-- Zone artwork + explored patches
---------------------------------------------------------------------------
local function artInfo(map)
    if not map then return nil end
    if artCache[map] ~= nil then return artCache[map] or nil end

    local info

    if C_Map and C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures then
        local ok, layers = pcall(C_Map.GetMapArtLayers, map)
        local L = ok and layers and layers[1]

        if L and L.layerWidth and L.layerWidth > 0 then
            local ok2, tex = pcall(C_Map.GetMapArtLayerTextures, map, 1)

            if ok2 and tex and #tex > 0 then
                info = { w = L.layerWidth, h = L.layerHeight, tw = L.tileWidth, th = L.tileHeight, tex = tex }
            end
        end
    end

    artCache[map] = info or false

    return info
end

-- The textures of the areas you've explored on a map. Asked again for every drawing: you may have found a new one.
local function exploredInfo(map)
    if not (C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures) then return {} end

    local ok, list = pcall(C_MapExplorationInfo.GetExploredMapTextures, map)

    return ok and type(list) == "table" and list or {}
end

-- Paints a map's art into a frame at W x H: base tiles, then the areas you've explored. tiles and fogs are that
-- frame's own texture pools. Returns the art info, or nil when the client has no art for the map.
local function paintArt(frame, tiles, fogs, map, W, H)
    for _, tile in ipairs(tiles) do tile:Hide() end
    for _, fog in ipairs(fogs) do fog:Hide() end

    local info = artInfo(map)

    if not info then return nil end

    local art = frame
    local cols = math.ceil(info.w / info.tw)
    local sx, sy = W / info.w, H / info.h
    local n = 0

    for i, fileID in ipairs(info.tex) do
        n = n + 1

        local texture = tiles[n]

        if not texture then texture = art:CreateTexture(nil, "BACKGROUND", nil, 0); tiles[n] = texture end

        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)

        texture:SetTexture(fileID); texture:SetTexCoord(0, 1, 0, 1)
        texture:ClearAllPoints()
        texture:SetPoint("TOPLEFT", art, "TOPLEFT", col * info.tw * sx, -row * info.th * sy)
        texture:SetSize(info.tw * sx, info.th * sy)
        texture:Show()
    end

    -- Explored areas (same layout rules as Blizzard's MapExplorationDataProvider). The rest looks like it does on the game's map.
    do
        local TILE = 256
        local f = 0

        for _, patch in ipairs(exploredInfo(map)) do
            local wide, tall = math.ceil(patch.textureWidth / TILE), math.ceil(patch.textureHeight / TILE)

            for j = 1, tall do
                local ph, fh

                if j < tall then ph, fh = TILE, TILE else ph = patch.textureHeight % TILE; if ph == 0 then ph = TILE end; fh = 16; while fh < ph do fh = fh * 2 end end

                for k = 1, wide do
                    local pw, fw

                    if k < wide then pw, fw = TILE, TILE else pw = patch.textureWidth % TILE; if pw == 0 then pw = TILE end; fw = 16; while fw < pw do fw = fw * 2 end end

                    local id = patch.fileDataIDs[(j - 1) * wide + k]

                    if id then
                        f = f + 1

                        local texture = fogs[f]

                        if not texture then texture = art:CreateTexture(nil, "BACKGROUND", nil, 1); fogs[f] = texture end

                        texture:SetTexture(id); texture:SetTexCoord(0, pw / fw, 0, ph / fh)
                        texture:ClearAllPoints()
                        texture:SetPoint("TOPLEFT", art, "TOPLEFT", (patch.offsetX + (k - 1) * TILE) * sx, -(patch.offsetY + (j - 1) * TILE) * sy)
                        texture:SetSize(pw * sx, ph * sy)
                        texture:Show()
                    end
                end
            end
        end
    end

    return info
end

-- Gives the map the biggest size that fits the page in its own shape, and the list what's left
local function fitMap(info)
    local ratio = info and info.h / info.w or 2 / 3
    local beside = page:GetWidth() >= BESIDE_W
    local wide, high = page:GetWidth(), page:GetHeight() - HEAD_ROW - FOOT_ROW

    if beside then wide = wide - PANEL_W - 6 else high = high - PANEL_H end

    local w = math.max(120, math.floor(math.min(wide, high / ratio)))
    local h = math.floor(w * ratio + .5)

    -- in another size you keep looking at the same spot
    ox, dy = ox * w / baseW, dy * h / baseH
    baseW, baseH = w, h
    drawnW, drawnH = page:GetWidth(), page:GetHeight()

    view:SetSize(w, h)
    panel:ClearAllPoints(); panel:SetPoint("BOTTOMRIGHT", 0, 0)

    if beside then panel:SetPoint("TOPLEFT", view, "TOPRIGHT", 6, 0) else panel:SetPoint("TOPLEFT", view, "BOTTOMLEFT", 0, -FOOT_ROW) end

    content:SetWidth((beside and drawnW - w - 6 or drawnW) - 30)
    art.fallbackText:SetWidth(w - 10)
end

-- Draws the Map tab's art: sizes the view and canvas for the zoom and pan, then paints
local function drawArt(map)
    local info = artInfo(map)

    fitMap(info)

    local W, H = baseW * zoom, baseH * zoom

    -- clamp the pan so the map always fills the viewport, then place the canvas
    ox = math.max(baseW - W, math.min(0, ox)); dy = math.max(baseH - H, math.min(0, dy))

    canvas:SetSize(W, H)
    canvas:ClearAllPoints(); canvas:SetPoint("TOPLEFT", view, "TOPLEFT", ox, -dy)
    art.fallback:SetShown(not info)
    paintArt(art, tiles, fogs, map, W, H)

    if not info then art.fallbackText:SetText((map and S.MapName(map) or "") .. "\n|cff8891a5(no map art available on this client)|r") end

    return W, H
end

---------------------------------------------------------------------------
-- A small zone map for other windows (quest details): the zone's art with pins and paths. It opens zoomed in to a
-- quarter of the zone (half its width and height) around a spot; the wheel zooms, a drag pans, a plain click calls
-- frame.onClick(map). frame:SetPlace(map, x, y, pins, paths) shows a zone; pins = { { x =, y =, kind =, title = } },
-- kind "pickup", "turnin" or "both"; paths = { { { x =, y = }, ... } }. Coordinates are 0-100.
---------------------------------------------------------------------------
local MINI_COLOR = { pickup = { 1, .82, .2 }, turnin = { .49, .89, .64 }, both = { .95, .77, .42 }, ["do"] = { .54, .72, 1 } }
local MINI_MARK = { pickup = "!", turnin = "?", both = "!", ["do"] = "o" }
local MINI_ZOOM = 2

-- Makes a small zone map, w x h, on parent
function S.ZoneMap(parent, w, h)
    local frame = CreateFrame("Frame", nil, parent, BD)
    local st = { tiles = {}, fogs = {}, lines = {}, pins = {}, zoom = MINI_ZOOM, ox = 0, dy = 0, pinList = {}, paths = {} }

    frame:SetSize(w, h); frame:SetBackdrop(BG); frame:SetBackdropColor(.06, .07, .1, 1); frame:SetBackdropBorderColor(.25, .28, .4, 1)

    local vw, vh = w - 2, h - 2
    local view = CreateFrame("Frame", nil, frame); view:SetPoint("TOPLEFT", 1, -1); view:SetSize(vw, vh)

    if view.SetClipsChildren then view:SetClipsChildren(true) end

    local canvas = CreateFrame("Frame", nil, view); canvas:SetPoint("TOPLEFT", 0, 0); canvas:SetSize(vw, vh)

    canvas.fallback = canvas:CreateTexture(nil, "BACKGROUND", nil, 2); canvas.fallback:SetAllPoints(); canvas.fallback:SetColorTexture(.14, .16, .22, 1)
    frame.note = view:CreateFontString(nil, "OVERLAY", S.FONT_SMALL); frame.note:SetPoint("BOTTOM", 0, 6); frame.note:SetWidth(vw - 12); frame.note:SetTextColor(.6, .65, .75)
    frame.st, frame.view, frame.canvas = st, view, canvas

    -- The canvas size at the current zoom: the zone fills the view at zoom 1 (cut to fit, never stretched)
    local function size()
        local info = st.map and artInfo(st.map)
        local k = info and math.max(vw / info.w, vh / info.h) or 1
        local bw, bh = info and info.w * k or vw, info and info.h * k or vh

        return bw * st.zoom, bh * st.zoom
    end

    -- Keeps the canvas covering the view, then places it
    local function place(W, H)
        st.ox = math.max(vw - W, math.min(0, st.ox)); st.dy = math.max(vh - H, math.min(0, st.dy))

        canvas:ClearAllPoints(); canvas:SetPoint("TOPLEFT", view, "TOPLEFT", st.ox, -st.dy)
    end

    -- The canvas's line number i, made when first needed
    local function getLine(i) st.lines[i] = st.lines[i] or canvas:CreateLine(nil, "ARTWORK"); return st.lines[i] end

    -- The canvas's pin number i, made when first needed
    local function getPin(i)
        local pin = st.pins[i]

        if pin then return pin end

        pin = CreateFrame("Frame", nil, canvas); pin:SetSize(13, 13); pin:SetFrameLevel(canvas:GetFrameLevel() + 5)
        pin.ring = pin:CreateTexture(nil, "BACKGROUND"); pin.ring:SetPoint("TOPLEFT", -1, 1); pin.ring:SetPoint("BOTTOMRIGHT", 1, -1); pin.ring:SetColorTexture(0, 0, 0, .8)
        pin.bg = pin:CreateTexture(nil, "BORDER"); pin.bg:SetAllPoints(); pin.bg:SetColorTexture(1, 1, 1, 1)
        pin.mark = pin:CreateFontString(nil, "OVERLAY", S.FONT_SMALL); pin.mark:SetPoint("CENTER", 0, 0); pin.mark:SetTextColor(0, 0, 0)

        pin:EnableMouse(true)
        pin:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(self.title or ""); GameTooltip:Show() end)
        pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
        pin:SetScript("OnMouseUp", function() if frame.onClick and st.map then frame.onClick(st.map) end end)

        st.pins[i] = pin

        return pin
    end

    -- Paints the zone, its paths and pins at the current zoom and pan
    local function redraw()
        local W, H = size()

        canvas:SetSize(W, H)
        place(W, H)

        local info = st.map and paintArt(canvas, st.tiles, st.fogs, st.map, W, H)

        canvas.fallback:SetShown(not info)
        frame.note:SetText(info and "" or (st.map and S.MapName(st.map) or ""))

        for _, line in ipairs(st.lines) do line:Hide() end
        for _, pin in ipairs(st.pins) do pin:Hide() end

        local n = 0

        for _, path in ipairs(canvas.CreateLine and st.paths or {}) do
            for i = 2, #path do
                n = n + 1

                local line = getLine(n)

                line:SetColorTexture(.95, .77, .42, .85); line:SetThickness(2)
                line:SetStartPoint("TOPLEFT", canvas, path[i - 1].x / 100 * W, -path[i - 1].y / 100 * H)
                line:SetEndPoint("TOPLEFT", canvas, path[i].x / 100 * W, -path[i].y / 100 * H)
                line:Show()
            end
        end

        for i, mark in ipairs(st.pinList) do
            local pin = getPin(i)
            local color = MINI_COLOR[mark.kind] or MINI_COLOR.both

            pin.bg:SetVertexColor(color[1], color[2], color[3], 1); pin.mark:SetText(MINI_MARK[mark.kind] or "!"); pin.title = mark.title

            pin:ClearAllPoints(); pin:SetPoint("CENTER", canvas, "TOPLEFT", mark.x / 100 * W, -mark.y / 100 * H)
            pin:Show()
        end
    end

    -- Makes the map higher or lower; SetPlace after it
    function frame:SetMapHeight(height) vh = height - 2; frame:SetHeight(height); view:SetHeight(vh) end

    -- Shows a zone, zoomed to a quarter of it around x, y
    function frame:SetPlace(map, x, y, pins, paths)
        st.map, st.pinList, st.paths, st.zoom = map, pins or {}, paths or {}, MINI_ZOOM

        local W, H = size()

        st.ox, st.dy = vw / 2 - (x or 50) / 100 * W, vh / 2 - (y or 50) / 100 * H

        redraw()
    end

    -- The cursor's spot inside the view, down-positive
    local function cursor()
        local cx, cy = GetCursorPosition()
        local sc = view:GetEffectiveScale() or 1

        return cx / sc - (view:GetLeft() or 0), (view:GetTop() or 0) - cy / sc
    end

    view:EnableMouse(true); view:EnableMouseWheel(true)
    view:SetScript("OnMouseWheel", function(_, delta)
        if not st.map then return end

        local cx, cy = cursor()
        local px, py = (cx - st.ox) / st.zoom, (cy - st.dy) / st.zoom

        st.zoom = math.max(1, math.min(6, st.zoom * (delta > 0 and 1.25 or 0.8)))
        st.ox, st.dy = cx - px * st.zoom, cy - py * st.zoom

        redraw()
    end)

    -- a press and release without moving is a click (the full map); moving more than a few pixels drags the map
    view:SetScript("OnMouseDown", function(_, btn)
        if btn ~= "LeftButton" or not st.map then return end

        st.down, st.dragged = true, false
        st.sx, st.sy = cursor(); st.ox0, st.dy0 = st.ox, st.dy
    end)

    view:SetScript("OnUpdate", function()
        if not st.down then return end
        if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then st.down = false return end

        local cx, cy = cursor()

        if not st.dragged and math.abs(cx - st.sx) + math.abs(cy - st.sy) < 4 then return end

        st.dragged = true
        st.ox, st.dy = st.ox0 + (cx - st.sx), st.dy0 + (cy - st.sy)

        place(size())
    end)

    view:SetScript("OnMouseUp", function(_, btn)
        local click = st.down and not st.dragged and btn == "LeftButton"

        st.down = false

        if click and frame.onClick and st.map then frame.onClick(st.map) end
    end)

    -- lights up on hover
    view:SetScript("OnEnter", function() frame:SetBackdropBorderColor(S.AR, S.AG, S.AB, 1) end)
    view:SetScript("OnLeave", function() frame:SetBackdropBorderColor(.25, .28, .4, 1) end)

    return frame
end

---------------------------------------------------------------------------
-- The Map tab: a zone with places on it, and a list of them beside it (under it in a narrow window). shown = { name =, places =,
-- marks =, paths =, tag =, note = }, marks being every spot of every place: { place =, map =, x =, y = }.
---------------------------------------------------------------------------

-- The maps with something on them, in the order of the list
local function shownMaps()
    local seen, list = {}, {}

    for _, mark in ipairs(shown and shown.marks or {}) do if not seen[mark.map] then seen[mark.map] = true; list[#list + 1] = mark.map end end

    return list
end

-- The list: a heading per zone, a row per place
local function buildZones()
    local byMap = {}

    zones = {}

    for _, p in ipairs(shown.places) do
        local key = p.map or 0
        local zone = byMap[key]

        if not zone then
            zone = { map = p.map, name = p.map and S.MapName(p.map) or "No place on a map", rows = {} }
            byMap[key] = zone; zones[#zones + 1] = zone
        end

        local spawns = p.spawns or {}
        local sp = spawns[1]
        local bits = {}

        if p.npc and p.npc ~= "" then bits[#bits + 1] = p.npc .. (sp and (" (%.0f, %.0f)"):format(sp.x, sp.y) or "") end
        if #spawns > 1 then bits[#bits + 1] = #spawns .. " places" end
        if p.note and p.note ~= "" then bits[#bits + 1] = p.note end

        zone.rows[#zone.rows + 1] = { place = p, sub = table.concat(bits, "  -  "), x = sp and sp.x, y = sp and sp.y }
    end
end

-- Rings a quest's pins on the map; nil: none
local function light(qid)
    lit = qid

    for i = 1, pinN do
        local pin = pins[i]
        local on = false

        for _, mark in ipairs(qid and pin.list or {}) do if mark.place.qid == qid then on = true end end

        pin.glow:SetShown(on); pin:SetFrameLevel(canvas:GetFrameLevel() + (on and 7 or 5))
    end
end

-- A row in the list, made when first needed
local function rowFrame(i)
    local row = rowFrames[i]

    if row then return row end

    row = CreateFrame("Button", nil, content)

    row:SetHeight(ROW_H)

    row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints(); row.bg:SetColorTexture(1, 1, 1, .035)
    row.hl = row:CreateTexture(nil, "BORDER"); row.hl:SetAllPoints(); row.hl:SetColorTexture(S.AR, S.AG, S.AB, .18); row.hl:Hide()
    row.badge = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); row.badge:SetPoint("TOPLEFT", 6, -4); row.badge:SetWidth(20); row.badge:SetJustifyH("RIGHT"); row.badge:SetTextColor(.6, .65, .75)
    row.mark = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); row.mark:SetPoint("TOPLEFT", 29, -4); row.mark:SetWidth(12); row.mark:SetJustifyH("CENTER")
    row.label = row:CreateFontString(nil, "OVERLAY", S.FONT_SMALL); row.label:SetPoint("TOPLEFT", 44, -4); row.label:SetPoint("RIGHT", -4, 0); row.label:SetJustifyH("LEFT"); row.label:SetWordWrap(false)
    row.sub = row:CreateFontString(nil, "OVERLAY", S.FONT_SMALL); row.sub:SetPoint("BOTTOMLEFT", 44, 4); row.sub:SetPoint("RIGHT", -4, 0); row.sub:SetJustifyH("LEFT"); row.sub:SetWordWrap(false); row.sub:SetTextColor(.56, .6, .7)

    row:SetScript("OnEnter", function(self) self.hl:Show(); if self.row then light(self.row.place.qid) end end)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); if lit then light(nil) end end)

    -- its zone, with the place in the middle when zoomed in
    row:SetScript("OnClick", function(self)
        if not (self.row and self.row.x) then return end

        viewMap = self.row.place.map
        ox, dy = baseW / 2 - self.row.x / 100 * baseW * zoom, baseH / 2 - self.row.y / 100 * baseH * zoom

        S.ViewerRedraw()
    end)

    rowFrames[i] = row

    return row
end

-- A zone heading in the list, made when first needed
local function headFrame(i)
    local h = headFrames[i]

    if h then return h end

    h = CreateFrame("Button", nil, content)

    h:SetHeight(HEAD_H)

    h.bg = h:CreateTexture(nil, "BACKGROUND"); h.bg:SetAllPoints(); h.bg:SetColorTexture(.24, .2, .13, 1)
    h.chev = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); h.chev:SetPoint("LEFT", 8, 0); h.chev:SetTextColor(.7, .75, .85)
    h.name = h:CreateFontString(nil, "OVERLAY", "GameFontNormal"); h.name:SetPoint("LEFT", 22, 0); h.name:SetPoint("RIGHT", -6, 0); h.name:SetJustifyH("LEFT"); h.name:SetWordWrap(false)

    h:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    h:SetScript("OnClick", function(self, btn)
        if btn == "RightButton" then collapsed[self.zone.map or 0] = not self.folded else viewMap = self.zone.map or viewMap end

        S.ViewerRedraw()
    end)

    h:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_LEFT"); GameTooltip:AddLine(self.zone.name); GameTooltip:AddLine("Click: jump here.  Right-click: fold / unfold.", .5, .55, .65); GameTooltip:Show() end)
    h:SetScript("OnLeave", function() GameTooltip:Hide() end)

    headFrames[i] = h

    return h
end

-- Is a zone folded in the list?
local function folded(zone)
    local yours = collapsed[zone.map or 0]

    if yours ~= nil then return yours end

    return #shown.places > MANY and zone.map ~= viewMap
end

-- Draws the list; the zone on the map has a gold heading
local function drawList()
    for _, r in ipairs(rowFrames) do r:Hide() end
    for _, h in ipairs(headFrames) do h:Hide() end

    local y, n = 0, 0

    for i, zone in ipairs(zones) do
        local h = headFrame(i)

        h.zone, h.folded = zone, folded(zone)

        h.chev:SetText(h.folded and "+" or "-")
        h.name:SetText(zone.name)

        if zone.map == viewMap then h.name:SetTextColor(1, .85, .3) else h.name:SetTextColor(.9, .92, 1) end

        h:ClearAllPoints(); h:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y); h:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        h:Show()

        y = y + HEAD_H + 1

        for _, row in ipairs(h.folded and {} or zone.rows) do
            n = n + 1

            local r = rowFrame(n)
            local color = MINI_COLOR[row.place.kind] or MINI_COLOR.both

            r.row = row

            r.mark:SetText(MINI_MARK[row.place.kind] or ""); r.mark:SetTextColor(color[1], color[2], color[3])
            r.label:SetText(row.place.quest or "")
            r.sub:SetText(row.sub); r:SetHeight(row.sub ~= "" and ROW_H or ROW_1)
            r.badge:SetText(row.place.n and tostring(row.place.n) or "")

            if row.place.later then r.label:SetTextColor(.7, .72, .78) else r.label:SetTextColor(S.TR, S.TG, S.TB) end

            r:ClearAllPoints(); r:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y); r:SetPoint("RIGHT", content, "RIGHT", 0, 0)
            r:Show()

            y = y + r:GetHeight() + 1
        end
    end

    content:SetHeight(math.max(y, 10))
    panel.empty:SetText(#zones == 0 and shown.note or "")
end

---------------------------------------------------------------------------
-- Map drawing
---------------------------------------------------------------------------

-- A stretch of a walking route in canvas pixels (top-left origin): the game's line object when the client has it, dots otherwise
local function segment(x1, y1, x2, y2)
    if canvas.CreateLine then
        lineN = lineN + 1

        local l = lines[lineN]

        if not l then l = canvas:CreateLine(nil, "ARTWORK"); lines[lineN] = l end

        l:SetColorTexture(.95, .77, .42, .85); l:SetThickness(2)
        l:SetStartPoint("TOPLEFT", canvas, x1, -y1); l:SetEndPoint("TOPLEFT", canvas, x2, -y2)
        l:Show()

        return
    end

    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(1, math.floor(math.sqrt(dx * dx + dy * dy) / 3))

    for i = 0, n do
        dotN = dotN + 1

        local d = dots[dotN]

        if not d then d = canvas:CreateTexture(nil, "ARTWORK"); d:SetColorTexture(.95, .77, .42, .85); d:SetSize(2, 2); dots[dotN] = d end

        d:ClearAllPoints(); d:SetPoint("CENTER", canvas, "TOPLEFT", x1 + dx * i / n, -(y1 + dy * i / n))
        d:Show()
    end
end

-- A pin's tooltip: each NPC there, with its quests
local function pinTip(marks)
    local who

    for _, mark in ipairs(marks) do
        local p = mark.place
        local at = (p.npc or "") .. (" (%.0f, %.0f)"):format(mark.x, mark.y)
        local color = MINI_COLOR[p.kind] or MINI_COLOR.both

        if at ~= who then GameTooltip:AddLine(at, 1, 1, 1); who = at end

        GameTooltip:AddDoubleLine((p.n and (p.n .. ". ") or "") .. (p.quest or ""), (KIND_TEXT[p.kind] or ""):lower(), .85, .88, .95, color[1], color[2], color[3])

        if p.note and p.note ~= "" then GameTooltip:AddLine(p.note, .56, .6, .7) end
    end

    GameTooltip:AddLine("Click: set arrow.", .5, .55, .65)
    GameTooltip:Show()
end

-- The next free pin
local function getPin()
    pinN = pinN + 1

    local pin = pins[pinN]

    if pin then return pin end

    pin = CreateFrame("Frame", nil, canvas)

    pin:SetSize(14, 14); pin:SetFrameLevel(canvas:GetFrameLevel() + 5)

    pin.glow = pin:CreateTexture(nil, "BACKGROUND", nil, -1); pin.glow:SetPoint("TOPLEFT", -4, 4); pin.glow:SetPoint("BOTTOMRIGHT", 4, -4); pin.glow:SetColorTexture(1, 1, 1, .9); pin.glow:Hide()
    pin.ring = pin:CreateTexture(nil, "BACKGROUND"); pin.ring:SetPoint("TOPLEFT", -1, 1); pin.ring:SetPoint("BOTTOMRIGHT", 1, -1); pin.ring:SetColorTexture(0, 0, 0, .7)
    pin.bg = pin:CreateTexture(nil, "BORDER"); pin.bg:SetAllPoints(); pin.bg:SetColorTexture(1, 1, 1, 1)
    pin.num = pin:CreateFontString(nil, "OVERLAY", S.FONT_SMALL); pin.num:SetPoint("CENTER", 0, 0); pin.num:SetTextColor(0, 0, 0)

    pin:EnableMouse(true)
    pin:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); pinTip(self.list) end)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- the arrow goes there
    pin:SetScript("OnMouseUp", function(self)
        local mark = self.list[1]
        local p = mark.place

        S.SetWaypoint({ kind = p.kind, qid = p.qid, quest = p.quest, npc = p.npc, map = mark.map, x = mark.x, y = mark.y })
        msg("Arrow set: " .. (p.quest or "") .. ((p.npc and p.npc ~= "") and (", " .. p.npc) or "") .. ".")
    end)

    pins[pinN] = pin

    return pin
end

-- The pins on a map. Places closer together than a pin is wide share one; zooming in splits them up.
-- It carries their numbers, or ! and ? when they have none, and is faded when nothing there can be done yet.
local function drawPins(map, W, H)
    local spots = {}

    for _, mark in ipairs(shown.marks) do
        if mark.map == map then
            local x, y = mark.x / 100 * W, mark.y / 100 * H
            local spot

            for _, other in ipairs(spots) do if math.abs(other.x - x) < 17 and math.abs(other.y - y) < 14 then spot = other break end end

            if not spot then spot = { x = x, y = y, list = {} }; spots[#spots + 1] = spot end

            spot.list[#spot.list + 1] = mark
        end
    end

    for _, spot in ipairs(spots) do
        local pin = getPin()
        local kind, later, numbers, seen = nil, true, {}, {}

        for _, mark in ipairs(spot.list) do
            local p = mark.place

            kind = (kind == nil or kind == p.kind) and p.kind or "both"

            if not p.later then later = false end
            if p.n and not seen[p.n] then seen[p.n] = true; numbers[#numbers + 1] = p.n end
        end

        local color = MINI_COLOR[kind] or MINI_COLOR.both
        local text = table.concat(numbers, ",", 1, math.min(#numbers, 3)) .. (#numbers > 3 and "+" or "")

        if text == "" then text = MINI_MARK[kind] or "!" end

        pin.bg:SetVertexColor(color[1], color[2], color[3], 1)
        pin.num:SetText(text)

        pin:SetWidth(math.max(14, (pin.num:GetStringWidth() or 8) + 6))

        pin.list = spot.list

        pin:ClearAllPoints(); pin:SetPoint("CENTER", canvas, "TOPLEFT", spot.x, -spot.y)
        pin:SetAlpha(later and .55 or 1)
        pin:Show()
    end

    light(lit)
end

-- Draws the Map tab: art, routes, pins, list
local function redraw()
    if not (page and page:IsVisible() and shown) then return end

    lineN, dotN, pinN = 0, 0, 0

    for _, line in ipairs(lines) do line:Hide() end
    for _, dot in ipairs(dots) do dot:Hide() end
    for _, pin in ipairs(pins) do pin:Hide() end

    local map = viewMap
    local W, H = drawArt(map)

    local maps = shownMaps()
    local idx = 0

    for i, m in ipairs(maps) do if m == map then idx = i end end

    page.title:SetText(shown.name)
    page.sub:SetText((map and S.MapName(map) or "") .. (#maps > 1 and ("   " .. idx .. "/" .. #maps .. " zones") or "")
        .. (zoom > 1 and ("   %.1fx zoom  (wheel to zoom, drag to pan, double-click to reset)"):format(zoom) or ""))
    page.prev:SetEnabled(#maps > 1); page.next:SetEnabled(#maps > 1); page.world:SetEnabled(map ~= nil)

    -- where an NPC that walks about goes
    for _, path in ipairs(shown.paths) do
        for i = 2, path.map == map and #path.points or 0 do
            local a, b = path.points[i - 1], path.points[i]

            segment(a.x / 100 * W, a.y / 100 * H, b.x / 100 * W, b.y / 100 * H)
        end
    end

    drawPins(map, W, H)
    drawList()
end

local queued = false

-- Redraws the Map tab on the next frame
function S.ViewerRedraw()
    if queued then return end

    queued = true

    C_Timer.After(0.05, function() queued = false; S.Safe("the Map tab", redraw) end)
end

-- Redraws it when the page has another size than it was drawn for
function S.ViewerFit() if page and (page:GetWidth() ~= drawnW or page:GetHeight() ~= drawnH) then S.ViewerRedraw() end end

---------------------------------------------------------------------------
-- The tab's page
---------------------------------------------------------------------------

-- Builds the Map tab in its page (again after a reset, which makes new windows)
function S.ViewerBuild(frame)
    page, shown, drawnW = frame, nil, nil
    tiles, fogs, lines, dots, pins, rowFrames, headFrames, collapsed = {}, {}, {}, {}, {}, {}, {}, {}
    lineN, dotN, pinN, lit = 0, 0, 0, nil

    -- on one line: what it shows, and the buttons
    page.next = S.UI_Button(page, ">", 24); page.next:SetPoint("TOPRIGHT", 0, 0)
    page.prev = S.UI_Button(page, "<", 24); page.prev:SetPoint("RIGHT", page.next, "LEFT", -2, 0)
    page.world = S.UI_Button(page, "World map", 82); page.world:SetPoint("RIGHT", page.prev, "LEFT", -4, 0)

    page.title = page:CreateFontString(nil, "OVERLAY", "GameFontNormal"); page.title:SetPoint("LEFT", page, "TOPLEFT", 2, -11); page.title:SetPoint("RIGHT", page.world, "LEFT", -8, 0)

    page.title:SetJustifyH("LEFT"); page.title:SetWordWrap(false)

    -- Moves to the previous or next map with something on it
    local function step(d)
        local maps = shownMaps(); if #maps < 2 then return end
        local idx = 1; for i, map in ipairs(maps) do if map == viewMap then idx = i end end

        idx = ((idx - 1 + d) % #maps) + 1
        viewMap = maps[idx]; S.ViewerRedraw()
    end

    page.prev:SetScript("OnClick", function() step(-1) end)
    page.next:SetScript("OnClick", function() step(1) end)

    page.world:SetScript("OnClick", function() S.ShowZoneOnMap(viewMap) end)

    -- map art + canvas
    view = CreateFrame("Frame", nil, page); view:SetPoint("TOPLEFT", 0, -HEAD_ROW); view:SetSize(1, 1)

    if view.SetClipsChildren then view:SetClipsChildren(true) end

    view:EnableMouse(true); view:EnableMouseWheel(true)

    -- The cursor's spot inside the map view
    local function cursorInView()
        local x, y = GetCursorPosition(); local sc = view:GetEffectiveScale()

        return x / sc - view:GetLeft(), view:GetTop() - y / sc      -- down-positive
    end

    view:SetScript("OnMouseWheel", function(_, delta)
        local cx, cy = cursorInView()
        local px, py = (cx - ox) / zoom, (cy - dy) / zoom        -- map point under the cursor
        local nz = math.max(1, math.min(6, zoom * (delta > 0 and 1.25 or 0.8)))

        if nz < 1.05 then nz = 1 end

        zoom = nz
        ox, dy = cx - px * zoom, cy - py * zoom

        if zoom == 1 then ox, dy = 0, 0 end

        S.ViewerRedraw()
    end)

    local panning, sx0, sy0, ox0, dy0
    local lastClick = 0

    view:SetScript("OnMouseDown", function(_, btn)
        if btn ~= "LeftButton" then return end

        local now = GetTime()

        if now - lastClick < 0.35 then lastClick = 0; zoom, ox, dy = 1, 0, 0; panning = false; S.ViewerRedraw() return end

        lastClick = now

        if zoom == 1 then return end

        panning = true; sx0, sy0 = cursorInView(); ox0, dy0 = ox, dy
    end)

    view:SetScript("OnMouseUp", function() panning = false end)
    view:SetScript("OnUpdate", function()
        if not panning then return end
        if not IsMouseButtonDown or not IsMouseButtonDown("LeftButton") then panning = false return end

        local cx, cy = cursorInView()
        local nox, ndy = ox0 + (cx - sx0), dy0 + (cy - sy0)

        nox = math.max(baseW - baseW * zoom, math.min(0, nox)); ndy = math.max(baseH - baseH * zoom, math.min(0, ndy))

        if nox ~= ox or ndy ~= dy then
            ox, dy = nox, ndy

            canvas:ClearAllPoints(); canvas:SetPoint("TOPLEFT", view, "TOPLEFT", ox, -dy)
        end
    end)

    art = CreateFrame("Frame", nil, view); art:SetPoint("TOPLEFT", 0, 0)
    art.fallback = art:CreateTexture(nil, "BACKGROUND", nil, 2); art.fallback:SetAllPoints(); art.fallback:SetColorTexture(.14, .16, .22, 1)
    art.fallbackText = art:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); art.fallbackText:SetPoint("TOP", 0, -8)
    canvas = art

    art:SetSize(1, 1)

    -- the zone, right under the map
    page.sub = page:CreateFontString(nil, "OVERLAY", S.FONT_SMALL); page.sub:SetPoint("TOPLEFT", view, "BOTTOMLEFT", 2, -3); page.sub:SetPoint("RIGHT", view, "RIGHT", 0, 0); page.sub:SetTextColor(.75, .8, .9)

    page.sub:SetJustifyH("LEFT"); page.sub:SetWordWrap(false)

    -- the list (fitMap gives it its place)
    panel = CreateFrame("Frame", nil, page, BD)

    S.SkinBox(panel); panel:SetBackdropColor(.08, .09, .13, 1); panel:SetBackdropBorderColor(.25, .28, .4, 1)

    panel.empty = panel:CreateFontString(nil, "OVERLAY", S.FONT_SMALL); panel.empty:SetPoint("TOPLEFT", 10, -12); panel.empty:SetPoint("RIGHT", -10, 0); panel.empty:SetTextColor(.6, .65, .75)

    local scroll = CreateFrame("ScrollFrame", "QuestiesBestiesViewerScroll", panel, "UIPanelScrollFrameTemplate")

    scroll:SetPoint("TOPLEFT", 4, -4); scroll:SetPoint("BOTTOMRIGHT", -26, 4)

    content = CreateFrame("Frame", nil, scroll)

    content:SetSize(PANEL_W - 32, 10)
    scroll:SetScrollChild(content)

    page:SetScript("OnShow", function() S.Safe("the Map tab", redraw) end)
end

-- The mark of the places the map shows now, nil when it has none
function S.ViewerTag() return shown and shown.tag or nil end

-- Puts places on the Map tab. places = { { kind = "pickup", "do" or "turnin", qid =, quest =, npc =, map =,
-- spawns = { { x =, y = } }, paths =, n = number on the pin, later = can't be done yet (faded), note = why } }, in the order
-- the list has them. tag: the caller's own mark for S.ViewerTag. note: what the list says without places. Without a map it's
-- an update of the places on show: zone and zoom stay.
function S.ViewerShowPlaces(title, places, map, tag, note)
    shown = { name = title, places = places, marks = {}, paths = {}, tag = tag, note = note }

    for _, p in ipairs(places) do
        for _, sp in ipairs(p.map and p.spawns or {}) do shown.marks[#shown.marks + 1] = { place = p, map = p.map, x = sp.x, y = sp.y } end
        for _, points in ipairs(p.paths or {}) do shown.paths[#shown.paths + 1] = { map = p.map, points = points } end
    end

    buildZones()

    if map then viewMap, zoom, ox, dy, collapsed = map, 1, 0, 0, {} end

    S.ViewerRedraw()
end
