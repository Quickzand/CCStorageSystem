-- Pocket deposit tab: ME-style UI, deposits inventory items via rednet.
local CONFIG_FILE = "pocket.cfg"
local PROTOCOL    = "ccstorage"
local TIMEOUT     = 5

local Icons = (function()
    local fn = loadfile("icons.lua")
    return fn and fn() or nil
end)()

local CELL_W     = 6
local CELL_H     = 6
local ICON_W     = 6
local ICON_H     = 4
local DLG_ICON_W = 6
local DLG_ICON_H = 4

local function loadConfig()
    if not fs.exists(CONFIG_FILE) then return {} end
    local f = fs.open(CONFIG_FILE, "r"); local d = f.readAll(); f.close()
    return textutils.unserialiseJSON(d) or {}
end

local cfg         = loadConfig()
local storageName = cfg.storageName or "main"
if Icons and cfg.serverUrl then Icons.setServer(cfg.serverUrl) end

local modem = peripheral.find("modem", function(_, p) return p.isWireless() end)
if not modem then print("No wireless modem! Attach one and reboot."); return end
rednet.open(peripheral.getName(modem))

local mainId = nil
local function findMain() return rednet.lookup(PROTOCOL, storageName) end
local function send(msg)
    if not mainId then return nil end
    rednet.send(mainId, msg, PROTOCOL)
    local _, reply = rednet.receive(PROTOCOL, TIMEOUT)
    if not reply then mainId = nil end
    return reply
end

-- ── helpers ───────────────────────────────────────────────────────────────────

local function fmtNum(n)
    local s, result = tostring(math.floor(n)), ""
    local len = #s
    for i = 1, len do
        result = result .. s:sub(i, i)
        if (len - i) % 3 == 0 and i < len then result = result .. "," end
    end
    return result
end

local function compactNum(n)
    if n < 100000 then return fmtNum(n) end
    if n < 1000000 then return tostring(math.floor(n / 1000)) .. "k" end
    return string.format("%.1fM", n / 1000000)
end

local function center(text, w)
    return string.rep(" ", math.max(0, math.floor((w - #text) / 2))) .. text
end

local function truncate(text, maxLen)
    if #text <= maxLen then return text end
    return text:sub(1, maxLen - 1) .. ">"
end

local function drawScrollbar(scroll, total, visible, screenH, col, topRow)
    if total <= visible then return end
    local barH   = math.max(1, math.floor(screenH * visible / total))
    local barPos = math.floor(scroll * (screenH - barH) / math.max(1, total - visible))
    for i = 1, screenH do
        term.setCursorPos(col, topRow + i - 1)
        term.setBackgroundColor(i >= barPos + 1 and i <= barPos + barH
            and colors.white or colors.lightGray)
        term.write(" ")
    end
end

local function depositDialog(item, w, h)
    local allAmt      = item.count
    local pw          = math.min(w - 2, 44)
    local ph          = 6
    local px          = math.floor((w - pw) / 2) + 1
    local py          = math.floor((h - ph) / 2)
    local input       = ""
    local allLabel    = "  All (" .. fmtNum(allAmt) .. ")  "
    local cancelLabel = " Cancel "
    local iconX       = px + 1
    local iconY       = py + 1
    local infoX       = iconX + DLG_ICON_W + 2
    local allBtnX     = px + 1
    local allBtnX2    = allBtnX + #allLabel - 1
    local allBtnY     = py + ph - 2
    local cancelBtnX2 = px + pw - 1
    local cancelBtnX  = cancelBtnX2 - #cancelLabel + 1
    local cancelBtnY  = allBtnY
    local inputX      = infoX + 5
    local inputY      = iconY + 2
    local inputW      = math.max(3, px + pw - inputX - 2)

    -- Lazy fetch icon (may block briefly the first time per item)
    if Icons then Icons.get(item.name, DLG_ICON_W, DLG_ICON_H) end

    local function draw()
        for row = py, py + ph - 1 do
            term.setCursorPos(px, row)
            term.setBackgroundColor(colors.lightGray)
            term.write(string.rep(" ", pw))
        end
        term.setCursorPos(px, py)
        term.setBackgroundColor(colors.orange)
        term.setTextColor(colors.white)
        term.write(truncate(center(" " .. item.displayName .. " ", pw), pw))

        if Icons then
            local icon = Icons.getCached(item.name, DLG_ICON_W, DLG_ICON_H)
            if icon then Icons.draw(icon, iconX, iconY) end
        end

        term.setBackgroundColor(colors.lightGray)
        term.setTextColor(colors.gray)
        term.setCursorPos(infoX, iconY)
        term.write("Hold: " .. fmtNum(item.count))

        term.setCursorPos(infoX, inputY)
        term.setTextColor(colors.black)
        term.write("Qty: ")
        term.setBackgroundColor(colors.white)
        local display = truncate(input, inputW)
        term.write(display .. string.rep(" ", inputW - #display))

        term.setCursorPos(allBtnX, allBtnY)
        term.setBackgroundColor(colors.orange)
        term.setTextColor(colors.white)
        term.write(allLabel)
        term.setCursorPos(cancelBtnX, cancelBtnY)
        term.setBackgroundColor(colors.red)
        term.setTextColor(colors.white)
        term.write(cancelLabel)

        term.setCursorPos(inputX + #input, inputY)
        term.setBackgroundColor(colors.white)
        term.setCursorBlink(true)
    end

    while true do
        draw()
        local event, p1, p2, p3 = os.pullEvent()
        if event == "char" then
            if p1:match("%d") and #input < inputW - 1 then input = input .. p1 end
        elseif event == "key" then
            if p1 == keys.backspace then input = input:sub(1, -2)
            elseif p1 == keys.enter then
                local count = tonumber(input)
                if count and count >= 1 then term.setCursorBlink(false); return math.min(count, allAmt) end
            elseif p1 == keys.escape then term.setCursorBlink(false); return nil end
        elseif event == "mouse_click" then
            local mx, my = p2, p3
            if my == allBtnY and mx >= allBtnX and mx <= allBtnX2 then
                term.setCursorBlink(false); return allAmt end
            if my == cancelBtnY and mx >= cancelBtnX and mx <= cancelBtnX2 then
                term.setCursorBlink(false); return nil end
            if mx < px or mx > px + pw - 1 or my < py or my > py + ph - 1 then
                term.setCursorBlink(false); return nil end
        end
    end
end

-- ── layout ────────────────────────────────────────────────────────────────────

local w, h = term.getSize()

local BTNS = {
    { label = "Name",    mode = "name"   },
    { label = "Count",   mode = "count"  },
    { label = "Dep All", mode = "depall" },
}
local function calcBtns()
    local bw = math.floor(w / #BTNS)
    for i, btn in ipairs(BTNS) do
        btn.x1 = (i - 1) * bw + 1
        btn.x2 = (i == #BTNS) and w or (i * bw)
    end
end
calcBtns()

local ROW_HDR  = 1
local ROW_BTNS = 2
local ROW_LIST = 3
local LIST_H   = h - ROW_LIST + 1
local LIST_W   = w - 1
local COLS     = math.max(1, math.floor(LIST_W / CELL_W))
local ROWS     = math.max(1, math.floor(LIST_H / CELL_H))
local PAGE     = COLS * ROWS
local GRID_W   = COLS * CELL_W

local sortMode = "name"
local scroll   = 0
local query    = ""
local status   = ""
local items    = {}
local hovered  = nil

local function maxScroll()
    local total = #items
    if total <= PAGE then return 0 end
    local rows = math.ceil(total / COLS)
    return math.max(0, (rows - ROWS) * COLS)
end

-- ── data ──────────────────────────────────────────────────────────────────────

local function prefetchVisible()
    if not Icons then return end
    local ids = {}
    for i = 1, math.min(PAGE, #items - scroll) do
        local item = items[scroll + i]
        if item then ids[#ids + 1] = item.name end
    end
    Icons.prefetch(ids, ICON_W, ICON_H)
end

local function refresh()
    if not mainId then mainId = findMain() end
    if not mainId then items = {}; status = "Offline"; return end
    local reply = send({ cmd = "listplayer", query = query, sort = sortMode })
    if reply and reply.ok then
        items  = reply.items or {}
        scroll = math.max(0, math.min(scroll, maxScroll()))
        status = ""
        prefetchVisible()
    else
        items = {}; status = "Offline"
    end
end

-- ── drawing ───────────────────────────────────────────────────────────────────

local function redraw()
    term.setBackgroundColor(colors.black)
    term.clear()

    -- Search row
    term.setCursorPos(1, ROW_HDR)
    term.setBackgroundColor(colors.gray)
    term.setTextColor(colors.white)
    term.clearLine()
    if status ~= "" then
        term.write(truncate(center(status, w), w))
    else
        term.setTextColor(colors.yellow)
        term.write("> ")
        term.setTextColor(colors.white)
        term.write(truncate(query, w - 2))
    end

    -- Button row
    term.setCursorPos(1, ROW_BTNS)
    term.setBackgroundColor(colors.gray)
    term.clearLine()
    for _, btn in ipairs(BTNS) do
        local bw     = btn.x2 - btn.x1 + 1
        local active = sortMode == btn.mode
        term.setCursorPos(btn.x1, ROW_BTNS)
        if btn.mode == "depall" then
            term.setBackgroundColor(colors.orange)
            term.setTextColor(colors.white)
        else
            term.setBackgroundColor(active and colors.blue or colors.gray)
            term.setTextColor(active and colors.white or colors.lightGray)
        end
        term.write(center(" " .. btn.label .. " ", bw):sub(1, bw))
    end

    -- Item grid
    for r = 0, ROWS - 1 do
        for c = 0, COLS - 1 do
            local idx       = r * COLS + c + 1
            local item      = items[scroll + idx]
            local isHovered = hovered == idx
            local cellX     = c * CELL_W + 1
            local cellY     = ROW_LIST + r * CELL_H
            local bg        = isHovered and colors.gray or colors.black

            for cy = 0, CELL_H - 1 do
                term.setCursorPos(cellX, cellY + cy)
                term.setBackgroundColor(bg)
                term.write(string.rep(" ", CELL_W))
            end

            if item then
                if Icons then
                    local icon = Icons.getCached(item.name, ICON_W, ICON_H)
                    if icon then Icons.draw(icon, cellX, cellY) end
                end

                term.setCursorPos(cellX, cellY + ICON_H)
                term.setBackgroundColor(bg)
                term.setTextColor(colors.white)
                term.write(truncate(item.displayName or item.name, CELL_W))

                local countStr = compactNum(item.count)
                if #countStr > CELL_W then countStr = countStr:sub(1, CELL_W) end
                term.setCursorPos(cellX + CELL_W - #countStr, cellY + ICON_H + 1)
                term.setBackgroundColor(bg)
                term.setTextColor(isHovered and colors.white or colors.orange)
                term.write(countStr)
            end
        end
    end

    drawScrollbar(scroll, math.ceil(#items / COLS) * COLS, PAGE, LIST_H, w, ROW_LIST)

    if status == "" then
        term.setBackgroundColor(colors.gray)
        term.setTextColor(colors.white)
        term.setCursorPos(math.min(3 + #query, w), ROW_HDR)
    end
end

-- ── actions ───────────────────────────────────────────────────────────────────

local function handleItem(item)
    if not item then return end
    redraw()
    local count = depositDialog(item, w, h)
    if not count then status = ""; return end
    local reply = send({ cmd = "deposititem", item = item.name, count = count })
    if reply and reply.ok then
        status = ("Dep %s x %s"):format(fmtNum(reply.result), item.displayName)
        refresh()
    else
        status = "Error: " .. (reply and tostring(reply.result) or "no response")
    end
end

local function handleDepositAll()
    local reply = send({ cmd = "depositall" })
    if reply and reply.ok then
        status = ("Dep %s items"):format(fmtNum(reply.result))
        refresh()
    else
        status = "Error: " .. (reply and tostring(reply.result) or "no response")
    end
end

-- ── main loop ─────────────────────────────────────────────────────────────────

mainId = findMain()
refresh()

while true do
    redraw()
    local event, p1, p2, p3 = os.pullEvent()
    status = ""

    local function cellAt(p2, p3)
        if p3 < ROW_LIST or p2 < 1 or p2 > GRID_W then return nil end
        local col = math.floor((p2 - 1) / CELL_W)
        local row = math.floor((p3 - ROW_LIST) / CELL_H)
        if col >= COLS or row >= ROWS then return nil end
        return row * COLS + col + 1
    end

    if event == "mouse_move" then
        hovered = cellAt(p2, p3)

    elseif event == "mouse_click" or event == "mouse_drag" then
        if p3 >= ROW_LIST and p2 == w then
            local rel = p3 - ROW_LIST
            local mx  = maxScroll()
            scroll = math.floor(rel * mx / math.max(1, LIST_H - 1))
            scroll = math.floor(scroll / COLS) * COLS
            scroll = math.max(0, math.min(mx, scroll))
        elseif event == "mouse_click" and p3 == ROW_BTNS then
            for _, btn in ipairs(BTNS) do
                if p2 >= btn.x1 and p2 <= btn.x2 then
                    if btn.mode == "depall" then
                        handleDepositAll()
                    else
                        sortMode = btn.mode; refresh(); scroll = 0
                    end
                    break
                end
            end
        elseif event == "mouse_click" and p3 >= ROW_LIST then
            local idx = cellAt(p2, p3)
            if idx then handleItem(items[scroll + idx]) end
        end

    elseif event == "mouse_scroll" then
        scroll  = math.max(0, math.min(maxScroll(), scroll + p1 * COLS))
        hovered = nil
        prefetchVisible()

    elseif event == "char" then
        query = query .. p1; scroll = 0; hovered = nil; refresh()

    elseif event == "key" then
        if p1 == keys.backspace then
            query = query:sub(1, -2); scroll = 0; refresh()
        elseif p1 == keys.escape then
            query = ""; scroll = 0; refresh()
        elseif p1 == keys.up then
            scroll = math.max(0, scroll - COLS); prefetchVisible()
        elseif p1 == keys.down then
            scroll = math.min(maxScroll(), scroll + COLS); prefetchVisible()
        elseif p1 == keys.pageUp then
            scroll = math.max(0, scroll - PAGE); prefetchVisible()
        elseif p1 == keys.pageDown then
            scroll = math.min(maxScroll(), scroll + PAGE); prefetchVisible()
        elseif p1 == keys.enter then
            handleItem(items[scroll + (hovered or 1)])
        elseif p1 == keys.f5 then
            mainId = findMain(); refresh()
        end
    end
end
