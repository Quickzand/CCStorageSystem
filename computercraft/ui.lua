-- Storage tab: search-first, single header row, right-aligned counts.
local UI = {}

local Icons = (function()
    local fn = loadfile("icons.lua")
    return fn and fn() or nil
end)()

-- Grid cell layout: 6 char wide x 6 char tall.
-- 4 rows of icon (6x4 chars = 12x12 actual px) + 1 row name + 1 row count.
local CELL_W      = 6
local CELL_H      = 6
local ICON_W      = 6
local ICON_H      = 4
local DLG_ICON_W  = 6
local DLG_ICON_H  = 4

local function fmtNum(n)
    local s, result = tostring(math.floor(n)), ""
    local len = #s
    for i = 1, len do
        result = result .. s:sub(i, i)
        if (len - i) % 3 == 0 and i < len then result = result .. "," end
    end
    return result
end

-- Compact representation for cells (max 6 chars).
local function compactNum(n)
    if n < 100000 then return fmtNum(n) end           -- 99,999 max with commas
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

local function requestDialog(item, w, h)
    local stackAmt    = math.min(64, item.count)
    local pw          = math.min(w - 2, 44)
    local ph          = 6
    local px          = math.floor((w - pw) / 2) + 1
    local py          = math.floor((h - ph) / 2)
    local input       = ""
    local stackLabel  = "  Take Stack (" .. fmtNum(stackAmt) .. ")  "
    local cancelLabel = "  Cancel  "
    local iconX       = px + 1
    local iconY       = py + 1
    local infoX       = iconX + DLG_ICON_W + 2
    local allBtnX     = px + 1
    local allBtnX2    = allBtnX + #stackLabel - 1
    local allBtnY     = py + ph - 2
    local cancelBtnX2 = px + pw - 1
    local cancelBtnX  = cancelBtnX2 - #cancelLabel + 1
    local cancelBtnY  = allBtnY
    local inputX      = infoX + 5
    local inputY      = iconY + 2
    local inputW      = px + pw - inputX - 2

    local function draw()
        -- Panel background
        for row = py, py + ph - 1 do
            term.setCursorPos(px, row)
            term.setBackgroundColor(colors.lightGray)
            term.write(string.rep(" ", pw))
        end
        -- Title bar
        term.setCursorPos(px, py)
        term.setBackgroundColor(colors.blue)
        term.setTextColor(colors.white)
        term.write(truncate(center(" " .. item.displayName .. " ", pw), pw))

        -- Big icon
        if Icons then
            local icon = Icons.getCached(item.name, DLG_ICON_W, DLG_ICON_H)
            if icon then Icons.draw(icon, iconX, iconY) end
        end

        -- Info block to the right of the icon
        term.setBackgroundColor(colors.lightGray)
        term.setTextColor(colors.gray)
        term.setCursorPos(infoX, iconY)
        term.write("Available: " .. fmtNum(item.count))

        term.setCursorPos(infoX, inputY)
        term.setTextColor(colors.black)
        term.write("Qty: ")
        term.setBackgroundColor(colors.white)
        local display = truncate(input, inputW)
        term.write(display .. string.rep(" ", inputW - #display))

        -- Buttons
        term.setCursorPos(allBtnX, allBtnY)
        term.setBackgroundColor(colors.green)
        term.setTextColor(colors.white)
        term.write(stackLabel)
        term.setCursorPos(cancelBtnX, cancelBtnY)
        term.setBackgroundColor(colors.red)
        term.setTextColor(colors.white)
        term.write(cancelLabel)

        -- Cursor for typing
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
                    return math.min(count, item.count)
                end
            elseif p1 == keys.escape then
                term.setCursorBlink(false); return nil
            end
        elseif event == "mouse_click" then
            local mx, my = p2, p3
            if my == allBtnY and mx >= allBtnX and mx <= allBtnX2 then
                term.setCursorBlink(false); return stackAmt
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

function UI.run(storage)
    local w, h = term.getSize()

    local SORTS = {
        { label = "Name",   mode = "name"   },
        { label = "Count",  mode = "count"  },
        { label = "Recent", mode = "recent" },
    }
    local function calcSorts(w)
        local x = w
        for i = #SORTS, 1, -1 do
            local lw = #SORTS[i].label + 2
            SORTS[i].x2 = x
            SORTS[i].x1 = x - lw + 1
            x = x - lw
        end
        return x
    end

    local ROW_HDR  = 1
    local ROW_LIST = 2
    local LIST_H   = h - ROW_LIST + 1
    local LIST_W   = w - 1   -- col w = scrollbar
    local COLS     = math.max(1, math.floor(LIST_W / CELL_W))
    local ROWS     = math.max(1, math.floor(LIST_H / CELL_H))
    local PAGE     = COLS * ROWS              -- cells visible per screen
    local GRID_W   = COLS * CELL_W            -- pixels used by grid (left-aligned)

    local sortMode   = "name"
    local searchEnd  = calcSorts(LIST_W)
    local scroll     = 0                       -- in items, must be multiple of COLS
    local query      = ""
    local status     = ""
    local items      = {}
    local hovered    = nil

    local function maxScroll()
        local total = #items
        if total <= PAGE then return 0 end
        local rows  = math.ceil(total / COLS)
        return math.max(0, (rows - ROWS) * COLS)
    end

    local function refresh()
        storage:buildIndex()
        items  = storage:list(query, sortMode)
        scroll = math.max(0, math.min(scroll, maxScroll()))
        hovered = nil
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

            for _, s in ipairs(SORTS) do
                local bw     = s.x2 - s.x1 + 1
                local active = sortMode == s.mode
                term.setCursorPos(s.x1, ROW_HDR)
                term.setBackgroundColor(active and colors.blue or colors.gray)
                term.setTextColor(active and colors.white or colors.lightGray)
                term.write(center(" " .. s.label .. " ", bw):sub(1, bw))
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

                -- Clear cell background
                for cy = 0, CELL_H - 1 do
                    term.setCursorPos(cellX, cellY + cy)
                    term.setBackgroundColor(bg)
                    term.write(string.rep(" ", CELL_W))
                end

                if item then
                    -- Icon (6 wide x 4 tall = 12x12 actual pixels)
                    if Icons then
                        local icon = Icons.getCached(item.name, ICON_W, ICON_H)
                        if icon then Icons.draw(icon, cellX, cellY) end
                    end

                    -- Name row (truncated to CELL_W chars)
                    term.setCursorPos(cellX, cellY + ICON_H)
                    term.setBackgroundColor(bg)
                    term.setTextColor(colors.white)
                    term.write(truncate(item.displayName or item.name, CELL_W))

                    -- Count row (right-aligned, with compact notation for big numbers)
                    local countStr = compactNum(item.count)
                    if #countStr > CELL_W then countStr = countStr:sub(1, CELL_W) end
                    term.setCursorPos(cellX + CELL_W - #countStr, cellY + ICON_H + 1)
                    term.setBackgroundColor(bg)
                    term.setTextColor(isHovered and colors.white or colors.cyan)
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

    local function handleRequest(item)
        if not item then return end
        redraw()
        local count = requestDialog(item, w, h)
        if not count then status = ""; return end
        local pok, ok, result = pcall(storage.request, storage, item.name, count)
        if not pok then
            status = "Crash: " .. tostring(ok)
        elseif ok then
            status = ("Gave %s x %s"):format(fmtNum(result), item.displayName)
        else
            status = "Error: " .. tostring(result)
        end
        refresh()
        if status:find("^Crash") or status:find("^Error") then
            redraw(); os.pullEvent("key"); status = ""
        end
    end

    refresh()

    while true do
        redraw()
        local event, p1, p2, p3 = os.pullEvent()
        status = ""

        -- Map a (column, row) click to a cell index (1-based, within current page)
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
                local rel  = p3 - ROW_LIST
                local mx   = maxScroll()
                scroll = math.floor(rel * mx / math.max(1, LIST_H - 1))
                scroll = math.floor(scroll / COLS) * COLS   -- snap to row boundary
                scroll = math.max(0, math.min(mx, scroll))
            elseif event == "mouse_click" and p3 == ROW_HDR then
                for _, s in ipairs(SORTS) do
                    if p2 >= s.x1 and p2 <= s.x2 then
                        sortMode = s.mode
                        items    = storage:list(query, sortMode)
                        scroll   = 0
                        break
                    end
                end
            elseif event == "mouse_click" and p3 >= ROW_LIST then
                local idx = cellAt(p2, p3)
                if idx then handleRequest(items[scroll + idx]) end
            end

        elseif event == "mouse_scroll" then
            scroll  = math.max(0, math.min(maxScroll(), scroll + p1 * COLS))
            hovered = nil

        elseif event == "char" then
            query   = query .. p1; scroll = 0; hovered = nil
            items   = storage:list(query, sortMode)

        elseif event == "key" then
            if p1 == keys.backspace then
                query = query:sub(1, -2); scroll = 0; items = storage:list(query, sortMode)
            elseif p1 == keys.escape then
                query = ""; scroll = 0; items = storage:list(query, sortMode)
            elseif p1 == keys.up then
                scroll = math.max(0, scroll - COLS)
            elseif p1 == keys.down then
                scroll = math.min(maxScroll(), scroll + COLS)
            elseif p1 == keys.pageUp then
                scroll = math.max(0, scroll - PAGE)
            elseif p1 == keys.pageDown then
                scroll = math.min(maxScroll(), scroll + PAGE)
            elseif p1 == keys.enter then
                handleRequest(items[scroll + (hovered or 1)])
            elseif p1 == keys.f5 then
                refresh()
            end
        end
    end
end

return UI
