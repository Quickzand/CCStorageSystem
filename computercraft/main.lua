-- Main entry point for the storage computer.
-- Runs: terminal UI + rednet server + periodic index refresh, all in parallel.
local function load(name)
    local fn, err = loadfile(name .. ".lua")
    if not fn then error(err) end
    return fn()
end
local Storage = load("storage")
local UI      = load("ui")

local CONFIG_FILE = "storage.cfg"

local function loadConfig()
    if not fs.exists(CONFIG_FILE) then return {} end
    local f = fs.open(CONFIG_FILE, "r")
    local d = f.readAll()
    f.close()
    return textutils.unserialiseJSON(d) or {}
end

local function prettifyId(id)
    local name = id:match(":(.+)$") or id
    return name:gsub("_", " "):gsub("(%a)([%w]*)", function(a, b) return a:upper() .. b end)
end

local cfg     = loadConfig()
local storage = Storage.new(cfg)
storage:buildIndex()

-- Open wireless modem for rednet
local modem = peripheral.find("modem", function(_, p) return p.isWireless() end)
if modem then
    rednet.open(peripheral.getName(modem))
    rednet.host("ccstorage", cfg.storageName or "main")
end

-- Handle a single message from a pocket computer or other client.
local function handleMessage(senderId, msg)
    if type(msg) ~= "table" or not msg.cmd then return end

    local reply

    if msg.cmd == "list" then
        reply = { ok = true, items = storage:list(msg.query, msg.sort) }

    elseif msg.cmd == "request" then
        local ok, result = storage:request(msg.item, msg.count or 1)
        reply = { ok = ok, result = result }

    elseif msg.cmd == "listplayer" then
        local mgr = peripheral.wrap(cfg.invManager or "")
        if not mgr then
            reply = { ok = false, result = "no inventory manager" }
        else
            local ok, result = pcall(mgr.getItems)
            if not ok or not result then
                reply = { ok = false, result = "getItems failed" }
            else
                local out, ql = {}, (msg.query or ""):lower()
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
                if msg.sort == "count" then
                    table.sort(out, function(a, b) return a.count > b.count end)
                else
                    table.sort(out, function(a, b)
                        return (a.displayName or ""):lower() < (b.displayName or ""):lower()
                    end)
                end
                reply = { ok = true, items = out }
            end
        end

    elseif msg.cmd == "deposititem" then
        local mgr = peripheral.wrap(cfg.invManager or "")
        if not mgr then
            reply = { ok = false, result = "no inventory manager" }
        else
            local ok, moved = pcall(mgr.removeItemFromPlayer,
                cfg.invManagerDir or "top", { name = msg.item }, msg.count or 1)
            if not ok then
                reply = { ok = false, result = tostring(moved) }
            elseif not moved or moved == 0 then
                reply = { ok = false, result = "moved 0 — check invManagerDir" }
            else
                storage:_consolidate()
                reply = { ok = true, result = moved }
            end
        end

    elseif msg.cmd == "depositall" then
        local mgr = peripheral.wrap(cfg.invManager or "")
        if not mgr then
            reply = { ok = false, result = "no inventory manager" }
        else
            local ok, result = pcall(mgr.getItems)
            if not ok or not result then
                reply = { ok = false, result = "getItems failed" }
            else
                local total = 0
                for _, item in ipairs(result) do
                    if (item.slot or 0) < 36 then
                        local pok, moved = pcall(mgr.removeItemFromPlayer,
                            cfg.invManagerDir or "top", { name = item.name }, item.count)
                        if pok and moved and moved > 0 then total = total + moved end
                    end
                end
                storage:_consolidate()
                reply = { ok = true, result = total }
            end
        end

    elseif msg.cmd == "status" then
        reply = {
            ok    = true,
            total = storage:totalItems(),
            types = storage:totalTypes(),
        }
    end

    if reply then
        rednet.send(senderId, reply, "ccstorage")
    end
end

local function rednetServer()
    while true do
        local senderId, msg = rednet.receive("ccstorage", 10)
        if senderId then
            handleMessage(senderId, msg)
        end
    end
end

local function periodicRefresh()
    while true do
        sleep(30)
        storage:buildIndex()
    end
end

-- Lazily fetch icons in the background so the UI never blocks on HTTP.
local function iconLoop()
    while true do
        sleep(3)
        pcall(function() storage:prefetchIcons() end)
    end
end

parallel.waitForAll(
    function() UI.run(storage) end,
    rednetServer,
    periodicRefresh,
    iconLoop
)
