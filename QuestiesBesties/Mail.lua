-- QuestiesBesties: sync by mail
-- What friends sent you is taken in when you open a mailbox. A button under the mail window sends each friend who isn't online
-- what they're missing, or that goes by itself too (opts.mailAuto). A letter holds the text of Offline sync (Core.lua), in parts
-- that fit, and is known by its subject.
local _, S = ...

local msg = S.msg

local SUBJECT = "QuestiesBesties sync"
local TOP = "Quest sync from QuestiesBesties. Nothing to do: the add-on reads this when you open your mailbox.\n\n"   -- for whoever opens one
local PART = 484 - #TOP   -- characters of the text in a letter: the game takes 500, and each part has a few of its own in front
local ANSWER = 10    -- seconds the game gets to answer about a letter; after that the button waits for a click to go on

local buttons        -- the frames, once the mailbox has been open
local note           -- the lines under the mail window
local lines = {}     -- what they say: what happened at this visit
local isOpen         -- are you at a mailbox?
local visit = 0      -- which visit this is
local who = {}       -- who needs a letter, as of the last look
local outbox         -- the letters going out: { { to =, subject =, body =, last = the friend's last one }, ..., at = the next one }
local waiting        -- the letter the game hasn't answered about
local reading        -- letters are being taken in
local left = 0       -- our letters that stayed after that: they wait for something

local function plural(n, one) return n .. " " .. one .. (n == 1 and "" or "s") end

local function money(copper) return GetMoneyString and GetMoneyString(copper) or copper .. "c" end

local function postage(count) return count * (GetSendMailPrice and GetSendMailPrice() or 30) end

-- Names in a sentence: "Ann", "Ann and Bea", "Ann, Bea and Cara"
local function names(list)
    local out = {}

    for i, name in ipairs(list) do out[i] = S.PartnerLabel(name) end

    local last = table.remove(out)

    return #out > 0 and table.concat(out, ", ") .. " and " .. last or last
end

local function showNote()
    if not note then return end

    note.text:SetText("|cff8ab8ffQuestiesBesties:|r " .. table.concat(lines, "\n")); note:SetHeight(note.text:GetStringHeight() + 12); note:SetShown(#lines > 0)
end

-- Says it under the mail window, where you're looking, and in chat. chat: another text for there, or false for none.
local function tell(text, chat)
    for _, line in ipairs(lines) do if line == text then return end end

    if chat ~= false then msg(chat or text) end

    lines[#lines + 1] = text

    if #lines > 4 then table.remove(lines, 1) end

    showNote()
end

local function clear() lines = {}; showNote() end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
-- Who needs a letter: friends who are switched on, have synced with you before, aren't online (then it goes by itself) and lack
-- something. { { name =, letters = how many, changes = nil when they get everything, handedIn = how many quests }, ... }
local function lookWho()
    who = {}

    for _, partner in ipairs(S.testMode and {} or S.PartnersSorted()) do
        if partner.on and S.HasSynced(partner.name) and not S.PartnerOnline(partner.name) and S.VersionState(partner.name) ~= "nosync" then
            local missing, handedIn = S.OfflineMissing(partner.name)
            local parts, info

            if missing > 0 then parts, info = S.OfflineExport(partner.name, false, PART, true) end
            if parts then who[#who + 1] = { name = partner.name, letters = #parts, changes = info.kind == "D" and info.changes or nil, handedIn = handedIn } end
        end
    end
end

-- Is something on the game's Send Mail tab? Its items and money would go along with our letter, and a text there would be lost.
local function sendTabInUse()
    for i = 1, ATTACHMENTS_MAX_SEND or 12 do if HasSendMailItem and HasSendMailItem(i) then return true end end

    if (GetSendMailMoney and GetSendMailMoney() or 0) > 0 or (GetSendMailCOD and GetSendMailCOD() or 0) > 0 then return true end

    -- the box you write in has another name in newer versions of the game
    for _, box in ipairs({ "SendMailBodyEditBox", "MailEditBox" }) do
        for _, get in ipairs({ "GetText", "GetInputText" }) do
            local ok, text = pcall(function() return _G[box][get](_G[box]) end)

            if ok and type(text) == "string" and text ~= "" then return true end
        end
    end

    return false
end

-- Is the Send Mail tab in front? You may be writing a letter, and the game empties it when one of ours has gone.
local function onSendTab() return SendMailFrame and SendMailFrame:IsShown() end

local IN_USE = "There's something on the Send Mail tab, and it would go out with this. Send or clear that first."

-- All letters have gone, or can't go
local function finish()
    if #outbox.sent > 0 then tell("Mailed your quests to " .. names(outbox.sent) .. ".") end
    if #outbox.failed > 0 then tell("|cffff9b92The game didn't take the letter to " .. names(outbox.failed) .. ".|r") end

    outbox = nil

    lookWho(); S.MailUpdate()
end

-- Sends the next letter. The game takes one at a time: the one after it goes when it has answered.
local function sendNext()
    if not (outbox and isOpen) or waiting then return end

    local letter = outbox[outbox.at]

    if not letter or outbox.auto and (onSendTab() or sendTabInUse()) then finish() return end
    if sendTabInUse() then tell(IN_USE) S.MailUpdate() return end

    waiting = letter

    SendMail(letter.to, letter.subject, letter.body)
    S.MailUpdate()

    C_Timer.After(ANSWER, function() if waiting == letter then waiting = nil; S.MailUpdate() end end)
end

-- The game answered about the letter that's on its way
local function answered(sent)
    local letter = waiting

    if not (letter and outbox) then return end

    waiting = nil; outbox.at = outbox.at + 1

    if sent and letter.last then S.OfflineMailed(letter.to); table.insert(outbox.sent, letter.to) end

    -- without this one the rest of the text is no use to them
    if not sent then
        table.insert(outbox.failed, letter.to)

        while outbox[outbox.at] and outbox[outbox.at].to == letter.to do outbox.at = outbox.at + 1 end
    end

    S.MailUpdate()
    C_Timer.After(.3, sendNext)
end

-- A letter for everybody who needs one, or on with the ones that were waiting. auto: nobody clicked, so only for friends who lack a
-- quest you handed in, and not a word when it can't be done.
local function send(auto)
    if waiting or reading then return end
    if outbox then outbox.auto = auto; sendNext() return end

    lookWho()

    local to, count = {}, 0

    for _, one in ipairs(who) do if not auto or one.handedIn > 0 then to[#to + 1] = one; count = count + one.letters end end

    local poor, inUse = (GetMoney and GetMoney() or math.huge) < postage(count), sendTabInUse() or auto and onSendTab()

    if count == 0 or auto and (poor or inUse) then S.MailUpdate() return end
    if poor then tell("The postage is " .. money(postage(count)) .. ", and you don't have that.") return end
    if inUse then tell(IN_USE) return end

    outbox = { at = 1, sent = {}, failed = {}, auto = auto }

    for _, one in ipairs(to) do
        local parts = S.OfflineExport(one.name, false, PART) or {}

        for i, part in ipairs(parts) do
            outbox[#outbox + 1] = { to = one.name, subject = SUBJECT .. (#parts > 1 and (" %d/%d"):format(i, #parts) or ""), body = TOP .. part, last = i == #parts }
        end
    end

    sendNext()
end

-- Have you a letter open, or is the game still at work on one? Throwing one away moves the others up, and then the open one would
-- be another.
local function busy()
    return OpenMailFrame and OpenMailFrame:IsShown() or C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending()
end

-- After what came is taken in: that may say what they have by now
local function autoSend(which)
    if not isOpen or which ~= visit then return end
    if reading or waiting or outbox or busy() then C_Timer.After(1, function() autoSend(which) end) return end

    S.Safe("mail", send, true)
end

---------------------------------------------------------------------------
-- Taking in
---------------------------------------------------------------------------
-- Our letters in the mailbox, newest first: { { index =, from =, text = nil while the game is still getting it }, ... }
local function letters(withText)
    local out = {}

    for i = 1, S.testMode and 0 or GetInboxNumItems() or 0 do
        local _, _, from, subject, gold, cod, _, items, _, returned = GetInboxHeaderInfo(i)

        if not S.IsSecret(from, subject) and type(from) == "string" and type(subject) == "string" and subject:sub(1, #SUBJECT) == SUBJECT
            and not returned and (items or 0) == 0 and (gold or 0) == 0 and (cod or 0) == 0 then
            local text = withText and GetInboxText(i) or nil

            out[#out + 1] = { index = i, from = from, text = type(text) == "string" and text ~= "" and text or nil }
        end
    end

    return out
end

local function readingDone() reading = nil; left = #letters(); lookWho(); S.MailUpdate() end

-- Throws letters away, one at a time: the game moves the others up after each. gone: { [sender .. text] = true }. stuck: how many
-- times in a row nothing went; then they stay, for a click on the button.
local function throwAway(gone, stuck)
    if not isOpen or stuck > 3 then readingDone() return end

    local list = letters(true)

    for k = #list, 1, -1 do
        local letter = list[k]

        if letter.text and gone[letter.from .. letter.text] then
            if busy() then C_Timer.After(.3, function() throwAway(gone, stuck) end) return end

            local before, polls = GetInboxNumItems(), 0

            DeleteInboxItem(letter.index)

            -- wait until it's gone
            local function look()
                local same = GetInboxNumItems() == before

                polls = polls + 1

                if isOpen and same and polls < 10 then C_Timer.After(.2, look) else throwAway(gone, same and stuck + 1 or 0) end
            end

            C_Timer.After(.2, look)

            return
        end
    end

    readingDone()
end

-- Takes in one text that's complete. Returns true when its letters can go, and true when there was something new in them.
local function takeIn(set, packed)
    local d, wrong = S.OfflineRead(packed)

    if not d then tell("The letter from " .. set.from .. " can't be read: it's damaged. Ask them to send it again.") return false end

    -- the game says who a letter is from, so one from the partner it names needs no signature
    local verdict, why = S.OfflineCheck(d, S.SameName(set.from, d.from))

    if verdict == "confirm" then verdict, why = nil, "The letter from " .. set.from .. " says it's from " .. d.from .. ", so it's left alone." end
    if not verdict then tell(why or wrong) return false end

    local ok, line, old = S.OfflineApply(d, verdict)

    if ok then msg(line) elseif not old then tell(line) end

    return ok or old or false, ok
end

-- Takes in every text that's complete, the newest of each friend first: what's older than that is in it already
local function takeAll(list)
    local sets, byKey, gone, handled, got, had = {}, {}, {}, {}, {}, {}

    for _, letter in ipairs(list) do
        local id = letter.text and letter.text:match("QBO1:%d+/%d+:(%x+):")

        if id then
            local key = letter.from .. id
            local set = byKey[key]

            if not set then set = { from = letter.from, texts = {}, gone = {} }; byKey[key] = set; sets[#sets + 1] = set end

            set.texts[#set.texts + 1] = letter.text
            set.gone[letter.from .. letter.text] = true
        end
    end

    for _, set in ipairs(sets) do
        local packed, here, need = S.OfflineCollect(table.concat(set.texts, "\n"))
        local done, new = handled[set.from], nil

        if not done and packed then
            done, new = takeIn(set, packed)

            if done then table.insert(new and got or had, set.from) end

            handled[set.from] = done
        elseif not done then
            tell(("%d of the %d letters from %s are here. The rest has to come first."):format(here, need, set.from))
        end

        if done then for key in pairs(set.gone) do gone[key] = true end end
    end

    if #got > 0 then tell("The quests " .. names(got) .. " mailed you are in.", false) end
    if #had > 0 then tell("You already had what " .. names(had) .. " mailed you.") end

    throwAway(gone, 0)
end

-- The game gets the text of a letter when asked, so this looks again until all of them are there
local function read(tries)
    if not isOpen then reading = nil return end

    reading = true

    local list, all = letters(true), true

    for _, letter in ipairs(list) do all = all and letter.text ~= nil end

    if not all and tries < 15 then C_Timer.After(.3, function() read(tries + 1) end) return end

    if not S.Safe("mail", takeAll, list) then readingDone() end
end

-- Takes in what came, by itself. The ones that stayed the last time wait for something, so only a new one counts.
local function readNew()
    local count = #letters()

    left = math.min(left, count)

    if count > left and not (reading or waiting or outbox) then read(0) end
end

---------------------------------------------------------------------------
-- The buttons
---------------------------------------------------------------------------
-- A button under the mail window. fill() puts its lines in the tooltip.
local function mailButton(y, onClick, title, fill)
    local button = CreateFrame("Button", nil, MailFrame, "UIPanelButtonTemplate")

    button:SetSize(118, 22); button:SetPoint("TOPRIGHT", MailFrame, "BOTTOMRIGHT", 0, y)
    button:SetMotionScriptsWhileDisabled(true)
    button:SetScript("OnClick", onClick)

    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT"); GameTooltip:AddLine("QuestiesBesties", S.TR, S.TG, S.TB); GameTooltip:AddLine(title, 1, 1, 1, true)

        fill()

        GameTooltip:Show()
    end)

    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    return button
end

local function build()
    if buttons or not MailFrame then return end

    buttons = {}

    note = CreateFrame("Frame", nil, MailFrame); note:Hide()
    note.back = note:CreateTexture(nil, "BACKGROUND"); note.back:SetAllPoints(); note.back:SetColorTexture(0, 0, 0, .7)
    note.text = note:CreateFontString(nil, "OVERLAY", S.FONT); note.text:SetPoint("TOPLEFT", 8, -6); note.text:SetPoint("TOPRIGHT", -8, -6); note.text:SetJustifyH("LEFT"); note.text:SetTextColor(.9, .92, .96)

    buttons.send = mailButton(-2, function() clear(); send() end, "Mail your friends the quests they're missing from you.", function()
        if not outbox then lookWho(); S.MailUpdate() end

        local count, first = 0, {}

        for _, one in ipairs(who) do
            count = count + one.letters

            GameTooltip:AddDoubleLine(S.PartnerLabel(one.name), (one.changes and plural(one.changes, "change") or "everything") .. ", " .. plural(one.letters, "letter"), .9, .9, .9, .7, .74, .84)
        end

        if count > 0 then GameTooltip:AddDoubleLine("Postage", money(postage(count)), .9, .9, .9, 1, 1, 1) else GameTooltip:AddLine("Nobody's missing anything.", .7, .74, .84, true) end

        for _, partner in ipairs(S.Partners()) do if partner.on and not S.HasSynced(partner.name) then first[#first + 1] = partner.name end end

        if #first > 0 then GameTooltip:AddLine("Sync once while you're both online first: " .. names(first) .. ".", .95, .77, .42, true) end
    end)

    buttons.read = mailButton(-26, function() if not (reading or waiting) then clear(); read(0); S.MailUpdate() end end, "These letters from your friends are still here. Click to try them again.", function()
        local seen = {}

        for _, letter in ipairs(letters()) do
            if not seen[letter.from] then seen[letter.from] = true; GameTooltip:AddLine(S.PartnerLabel(letter.from), .9, .9, .9) end
        end
    end)
end

-- Shows on the buttons what there is to do
function S.MailUpdate()
    if not (buttons and isOpen) then return end

    local on, from, seen = false, 0, {}

    for _, partner in ipairs(S.Partners()) do on = on or partner.on end
    for _, letter in ipairs(letters()) do if not seen[letter.from] then seen[letter.from] = true; from = from + 1 end end

    buttons.send:SetShown(on or outbox ~= nil)
    buttons.send:SetText(outbox and ("%s %d/%d"):format(waiting and "Sending" or "Send letter", math.min(outbox.at, #outbox), #outbox) or #who > 0 and "Send sync (" .. #who .. ")" or "Send sync")
    buttons.send:SetEnabled(not waiting and not reading and (outbox ~= nil or #who > 0))

    buttons.read:SetShown(from > 0 and not reading)
    buttons.read:SetText("Read sync (" .. from .. ")")
    buttons.read:SetEnabled(not waiting)

    local y = buttons.read:IsShown() and -52 or -36   -- under the game's tabs, and that button

    note:SetPoint("TOPLEFT", MailFrame, "BOTTOMLEFT", 0, y); note:SetPoint("TOPRIGHT", MailFrame, "BOTTOMRIGHT", 0, y)
end

local function opened()
    isOpen, visit, left = true, visit + 1, 0

    build(); clear(); lookWho(); readNew(); S.MailUpdate()

    if S.Opt("mailAuto", false) then
        local this = visit

        C_Timer.After(2, function() autoSend(this) end)   -- by then the game has shown what came
    end
end

local frame = CreateFrame("Frame")

for _, event in ipairs({ "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_FAILED" }) do frame:RegisterEvent(event) end

frame:SetScript("OnEvent", function(_, event)
    if event == "MAIL_SHOW" then S.Safe("mail", opened)
    elseif event == "MAIL_CLOSED" then isOpen, outbox, waiting, reading = nil, nil, nil, nil
    elseif event == "MAIL_INBOX_UPDATE" then if isOpen then S.Safe("mail", readNew); S.Safe("mail", S.MailUpdate) end
    elseif event == "MAIL_SEND_SUCCESS" then S.Safe("mail", answered, true)
    else S.Safe("mail", answered, false) end
end)
