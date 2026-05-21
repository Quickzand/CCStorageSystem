-- Deposit tab: search-first, single header row, right-aligned counts.
local function load(name)
    local fn, err = loadfile(name .. ".lua")
    if not fn then error(err) end
    return fn()
end
local Storage = load("storage")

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

local CONFIG_FILE = "storage.cfg"
local function loadConfig()
    if not fs.exists(CONFIG_FILE) then return {} end
    local f = fs.open(CONFIG_FILE, "r")
    local d = f.readAll()
    f.close()
    return textutils.unserialiseJSON(d) or {}
end

local cfg     = loadConfig()
local storage = Storage.new(cfg)
local mgrName = cfg.invManager    or ""
local mgrDir  = cfg.invManagerDir or "top"

if Icons and cfg.serverUrl then Icons.setServer(cfg.serverUrl) end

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

local function prettifyId(id)
    local name = id:match(":(.+)$") or id
    return name:gsub("_", " "):gsub("(%a)([%w]*)", function(a, b) return a:upper() .. b end)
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
    local allLabel    = "  Deposit All (" .. fmtNum(allAmt) .. ")  "
    local cancelLabel = "  Cancel  "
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
    local inputW      = px + pw - inputX - 2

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
        term.write("Holding: " .. fmtNum(item.count))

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
                if count and count >= 1 then
                    term.setCursorBlink(false)
                    return math.min(count, allAmt)
                end
            elseif p1 == keys.escape then
                term.setCursorBlink(false); return nil
            end
        elseif event == "mouse_click" then
            local mx, my = p2, p3
            if my == allBtnY and mx >= allBtnX and mx <= allBtnX2 then
                term.setCursorBlink(false); return allAmt
            end
            if my == cancelBtnY and mx >= cancelBtnX and mx <= cancelBtnX2 then
                term.setCursorBlink(false); return nil
            end
            if mx < px or mx > px + pw - 1 or my < py or my > py + ph - 1 then
                term.setCursorBlink(false); return nil
            end
        end
    end
end

local w, h = term.getSize()

local BTNS = {
    { label = "Name",        mode = "name"   },
    { label = "Count",       mode = "count"  },
    { label = "Deposit All", mode = "depall" },
}
local function calcBtns(w)
    local x = w
    for i = #BTNS, 1, -1 do
        local lw = #BTNS[i].label + 2
        BTNS[i].x2 = x
        BTNS[i].x1 = x - lw + 1
        x = x - lw
    end
    return x
end

local ROW_HDR  = 1
local ROW_LIST = 2
local LIST_H   = h - ROW_LIST + 1
local LIST_W   = w - 1
local COLS     = math.max(1, math.floor(LIST_W / CELL_W))
local ROWS     = math.max(1, math.floor(LIST_H / CELL_H))
local PAGE     = COLS * ROWS
local GRID_W   = COLS * CELL_W

local sortMode  = "name"
local searchEnd = calcBtns(LIST_W)
local scroll    = 0
local query     = ""
local status    = ""
local hovered   = nil
local items     = {}

local function maxScroll()
    local total = #items
    if total <= PAGE then return 0 end
    local rows = math.ceil(total / COLS)
    return math.max(0, (rows - ROWS) * COLS)
end

local function getPlayerItems(q, mode)
    local mgr = peripheral.wrap(mgrName)
    if not mgr then return {} end
    local ok, result = pcall(mgr.getItems)
    if not ok or not result then return {} end
    local out, ql = {}, (q or ""):lower()
    for _, item in ipairs(result) do
        if (item.slot or 0) < 36 then
            item.displayName = item.displayName or prettifyId(item.name)
            if ql == ""
                or item.name:lower():find(ql, 1, true)
                or item.displayName:lower():find(ql, 1, true)
            then
                out[#out + 1] = item
            end
        end
    end
    if mode == "count" then
        table.sort(out, function(a, b) return a.count > b.count end)
    else
        table.sort(out, function(a, b) return a.displayName:lower() < b.displayName:lower() end)
    end
    return out
end

local function refresh()
    items   = getPlayerItems(query, sortMode)
    scroll  = math.max(0, math.min(scroll, maxScroll()))
    hovered = nil
end

local function doDeposit(item, count)
    local mgr = peripheral.wrap(mgrName)
    if not mgr then return false, "no inventory manager" end
    local pok, moved = pcall(mgr.removeItemFromPlayer, mgrDir, { name = item.name }, count)
    if not pok then return false, tostring(moved) end
    if not moved or moved == 0 then return false, "returned 0 — check invManagerDir" end
    storage:_consolidate()
    return true, moved
end

local function doDepositAll()
    local mgr = peripheral.wrap(mgrName)
    if not mgr then return false, "no inventory manager" end
    local total = 0
    for _, item in ipairs(items) do
        local pok, moved = pcall(mgr.removeItemFromPlayer, mgrDir, { name = item.name }, item.count)
        if pok and moved and moved > 0 then total = total + moved end
    end
    storage:_consolidate()
    return true, total
end

local function redraw()
    term.setBackgroundColor(colors.black)
    term.clear()

    -- Header row
    term.setCursorPos(1, ROW_HDR)
    term.setBackgroundColor(colors.gray)
    term.setTextColor(colors.white)
    term.clearLine()

    if status ~= "" then
        term.setCursorPos(1, ROW_HDR)
        term.write(truncate(center(status, w), w))
    else
        term.setCursorPos(1, ROW_HDR)
        term.setTextColor(colors.yellow)
        term.write("> ")
        term.setTextColor(colors.white)
        term.write(truncate(query, searchEnd - 2))

        for _, btn in ipairs(BTNS) do
            local bw = btn.x2 - btn.x1 + 1
            local active = sortMode == btn.mode
            term.setCursorPos(btn.x1, ROW_HDR)
            if btn.mode == "depall" then
                term.setBackgroundColor(colors.orange)
                term.setTextColor(colors.white)
            else
                term.setBackgroundColor(active and colors.blue or colors.gray)
                term.setTextColor(active and colors.white or colors.lightGray)
            end
            term.write(center(" " .. btn.label .. " ", bw):sub(1, bw))
        end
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
        term.setCursorPos(3 + #query, ROW_HDR)
    end
end

local function handleItem(item)
    if not item then return end
    redraw()
    local count = depositDialog(item, w, h)
    if not count then status = ""; return end
    local pok, ok, result = pcall(doDeposit, item, count)
    if not pok then
        status = "Crash: " .. tostring(ok)
    elseif ok then
        status = ("Deposited %s x %s"):format(fmtNum(result), item.displayName)
        refresh()
    else
        status = "Error: " .. tostring(result)
    end
    if status:find("^Crash") or status:find("^Error") then
        redraw(); os.pullEvent("key"); status = ""
    end
end

local function handleDepositAll()
    local pok, ok, n = pcall(doDepositAll)
    if not pok then
        status = "Crash: " .. tostring(ok)
    elseif ok then
        status = ("Deposited %s items"):format(fmtNum(n))
        refresh()
    else
        status = "Error: " .. tostring(n)
    end
    if status:find("^Crash") or status:find("^Error") then
        redraw(); os.pullEvent("key"); status = ""
    end
end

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
        elseif event == "mouse_click" and p3 == ROW_HDR then
            for _, btn in ipairs(BTNS) do
                if p2 >= btn.x1 and p2 <= btn.x2 then
                    if btn.mode == "depall" then
                        handleDepositAll()
                    else
                        sortMode = btn.mode
                        items    = getPlayerItems(query, sortMode)
                        scroll   = 0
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

    elseif event == "char" then
        query   = query .. p1; scroll = 0; hovered = nil
        items   = getPlayerItems(query, sortMode)

    elseif event == "key" then
        if p1 == keys.backspace then
            query = query:sub(1, -2); scroll = 0; items = getPlayerItems(query, sortMode)
        elseif p1 == keys.escape then
            query = ""; scroll = 0; items = getPlayerItems(query, sortMode)
        elseif p1 == keys.up then
            scroll = math.max(0, scroll - COLS)
        elseif p1 == keys.down then
            scroll = math.min(maxScroll(), scroll + COLS)
        elseif p1 == keys.pageUp then
            scroll = math.max(0, scroll - PAGE)
        elseif p1 == keys.pageDown then
            scroll = math.min(maxScroll(), scroll + PAGE)
        elseif p1 == keys.enter then
            handleItem(items[scroll + (hovered or 1)])
        end
    end
end
