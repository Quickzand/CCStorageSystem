-- Storage tab: search-first, single header row, right-aligned counts.
local UI = {}

local Icons = (function()
    local fn = loadfile("icons.lua")
    return fn and fn() or nil
end)()

local ICON_W      = 3   -- icon width in list rows
local DLG_ICON_W  = 6   -- icon width in popup dialog
local DLG_ICON_H  = 4   -- icon height in popup dialog

local function fmtNum(n)
    local s, result = tostring(math.floor(n)), ""
    local len = #s
    for i = 1, len do
        result = result .. s:sub(i, i)
        if (len - i) % 3 == 0 and i < len then result = result .. "," end
    end
    return result
end

local function center(text, w)
    return string.rep(" ", math.max(0, math.floor((w - #text) / 2))) .. text
end

local function truncate(text, maxLen)
    if #text <= maxLen then return text end
    return text:sub(1, maxLen - 1) .. ">"
end

local function drawScrollbar(scroll, total, listH, col, topRow)
    if total <= listH then return end
    local barH   = math.max(1, math.floor(listH * listH / total))
    local barPos = math.floor(scroll * (listH - barH) / math.max(1, total - listH))
    for i = 1, listH do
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
    local LIST_W   = w - 1

    local sortMode   = "name"
    local searchEnd  = calcSorts(LIST_W)
    local scroll     = 0
    local query      = ""
    local status     = ""
    local items      = {}
    local hovered    = nil

    local function refresh()
        storage:buildIndex()
        items  = storage:list(query, sortMode)
        scroll = math.max(0, math.min(scroll, math.max(0, #items - LIST_H)))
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

        -- Item list
        for i = 1, LIST_H do
            local item      = items[scroll + i]
            local isHovered = hovered == i
            local rowY      = ROW_LIST + i - 1

            term.setCursorPos(1, rowY)
            term.setBackgroundColor(isHovered and colors.gray or colors.black)
            term.write(string.rep(" ", w))

            if item then
                -- Icon at the left edge
                if Icons then
                    local icon = Icons.getCached(item.name, ICON_W, 1)
                    if icon then Icons.draw(icon, 1, rowY) end
                end

                -- Name + count after the icon
                local nameX    = ICON_W + 2
                local rowW     = LIST_W - (nameX - 1)
                local countStr = fmtNum(item.count)
                local nameMaxW = rowW - #countStr - 1
                local name     = truncate(item.displayName, nameMaxW)

                term.setCursorPos(nameX, rowY)
                term.setBackgroundColor(isHovered and colors.gray or colors.black)
                term.setTextColor(colors.white)
                term.write(name)
                term.setTextColor(colors.black)
                term.write(string.rep(" ", rowW - #name - #countStr))
                term.setTextColor(isHovered and colors.white or colors.cyan)
                term.write(countStr)
            end
        end

        drawScrollbar(scroll, #items, LIST_H, w, ROW_LIST)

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

        if event == "mouse_move" then
            hovered = (p3 >= ROW_LIST) and (p3 - ROW_LIST + 1) or nil

        elseif event == "mouse_click" or event == "mouse_drag" then
            if p3 >= ROW_LIST and p2 == w and #items > LIST_H then
                local rel = p3 - ROW_LIST
                scroll = math.floor(rel * math.max(0, #items - LIST_H) / math.max(1, LIST_H - 1))
                scroll = math.max(0, math.min(math.max(0, #items - LIST_H), scroll))
            elseif event == "mouse_click" and p3 == ROW_HDR then
                for _, s in ipairs(SORTS) do
                    if p2 >= s.x1 and p2 <= s.x2 then
                        sortMode = s.mode
                        items    = storage:list(query, sortMode)
                        scroll   = 0
                        break
                    end
                end
            elseif event == "mouse_click" and p3 >= ROW_LIST and p2 < w then
                handleRequest(items[scroll + (p3 - ROW_LIST + 1)])
            end

        elseif event == "mouse_scroll" then
            scroll  = math.max(0, math.min(math.max(0, #items - LIST_H), scroll + p1))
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
                scroll = math.max(0, scroll - 1)
            elseif p1 == keys.down then
                scroll = math.min(math.max(0, #items - LIST_H), scroll + 1)
            elseif p1 == keys.pageUp then
                scroll = math.max(0, scroll - LIST_H)
            elseif p1 == keys.pageDown then
                scroll = math.min(math.max(0, #items - LIST_H), scroll + LIST_H)
            elseif p1 == keys.enter then
                handleRequest(items[scroll + (hovered or 1)])
            elseif p1 == keys.f5 then
                refresh()
            end
        end
    end
end

return UI
