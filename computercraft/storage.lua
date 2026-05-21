-- Core storage engine. No UI, no rednet — just chest/inventory manager ops.
local Storage = {}
Storage.__index = Storage

-- Lazy-load the icons module so missing/broken icons.lua doesn't break storage.
local function loadIcons()
    local fn = loadfile("icons.lua")
    return fn and fn() or nil
end

local NAME_CACHE_FILE = "namecache.json"

local function loadNameCache()
    if not fs.exists(NAME_CACHE_FILE) then return {} end
    local f = fs.open(NAME_CACHE_FILE, "r")
    local d = f.readAll()
    f.close()
    local cache = textutils.unserialiseJSON(d) or {}
    -- Migrate old format (string values) to new table format
    for k, v in pairs(cache) do
        if type(v) == "string" then
            cache[k] = { displayName = v, firstSeen = 0 }
        end
    end
    return cache
end

local function saveNameCache(cache)
    local f = fs.open(NAME_CACHE_FILE, "w")
    f.write(textutils.serialiseJSON(cache))
    f.close()
end

local function prettifyId(id)
    local name = id:match(":(.+)$") or id
    return name:gsub("_", " "):gsub("(%a)([%w]*)", function(a, b)
        return a:upper() .. b
    end)
end

function Storage.new(cfg)
    return setmetatable({
        storageNames = cfg.storageChests or {},
        outputName   = cfg.outputChest  or "",
        mgrName      = cfg.invManager   or "",
        mgrDir       = cfg.invManagerDir or "top",
        serverUrl    = cfg.serverUrl    or "",
        index        = {},
    }, Storage)
end

function Storage:buildIndex()
    local nameCache  = loadNameCache()
    local cacheDirty = false
    local idx        = {}

    for _, name in ipairs(self.storageNames) do
        local chest = peripheral.wrap(name)
        if not chest then goto cont end
        local ok, items = pcall(chest.list)
        if not ok or not items then goto cont end

        for slot, item in pairs(items) do
            local entry = nameCache[item.name]
            if not entry then
                local dok, detail = pcall(chest.getItemDetail, slot)
                local displayName = (dok and detail and detail.displayName)
                    or prettifyId(item.name)
                entry = { displayName = displayName, firstSeen = os.epoch("utc") }
                nameCache[item.name] = entry
                cacheDirty = true
            end

            local e = idx[item.name]
            if not e then
                e = {
                    name        = item.name,
                    displayName = entry.displayName,
                    firstSeen   = entry.firstSeen,
                    count       = 0,
                    slots       = {},
                }
                idx[item.name] = e
            end
            e.count = e.count + item.count
            e.slots[#e.slots + 1] = { chest = name, slot = slot, count = item.count }
        end
        ::cont::
    end

    if cacheDirty then saveNameCache(nameCache) end
    self.index = idx
end

-- Fetch + cache icons for every currently-indexed item. Slow on first call
-- (one HTTP request per uncached icon) so this must run in a background
-- coroutine, never inline with buildIndex.
function Storage:prefetchIcons()
    local Icons = loadIcons()
    if not Icons or not self.serverUrl or self.serverUrl == "" then return end
    Icons.setServer(self.serverUrl)
    local ids = {}
    for id in pairs(self.index) do ids[#ids + 1] = id end
    Icons.prefetch(ids, 3, 1)  -- small icon for list rows
    Icons.prefetch(ids, 6, 4)  -- bigger icon for popup dialogs
end

-- sortMode: "name" (default), "count", "recent"
function Storage:list(query, sortMode)
    local out, q = {}, (query or ""):lower()
    for _, e in pairs(self.index) do
        if q == ""
            or e.name:lower():find(q, 1, true)
            or e.displayName:lower():find(q, 1, true)
        then
            out[#out + 1] = {
                name        = e.name,
                displayName = e.displayName,
                firstSeen   = e.firstSeen,
                count       = e.count,
            }
        end
    end

    if sortMode == "count" then
        table.sort(out, function(a, b) return a.count > b.count end)
    elseif sortMode == "recent" then
        table.sort(out, function(a, b) return (a.firstSeen or 0) > (b.firstSeen or 0) end)
    else
        table.sort(out, function(a, b)
            return a.displayName:lower() < b.displayName:lower()
        end)
    end
    return out
end

function Storage:totalItems()
    local n = 0
    for _, e in pairs(self.index) do n = n + e.count end
    return n
end

function Storage:totalTypes()
    local n = 0
    for _ in pairs(self.index) do n = n + 1 end
    return n
end

function Storage:request(itemName, count)
    local entry = self.index[itemName]
    if not entry then return false, "item not found" end
    count = math.min(count, entry.count)
    if count < 1 then return false, "none available" end

    local output = peripheral.wrap(self.outputName)
    if not output then return false, "output chest unavailable" end

    local remaining = count
    for _, loc in ipairs(entry.slots) do
        if remaining <= 0 then break end
        local src = peripheral.wrap(loc.chest)
        if src then
            local ok, moved = pcall(src.pushItems, self.outputName, loc.slot, remaining)
            if ok and moved then remaining = remaining - moved end
        end
    end
    local got = count - remaining

    local mgr = peripheral.wrap(self.mgrName)
    if mgr then
        local given = mgr.addItemToPlayer(self.mgrDir, { name = itemName }, got)
        if not given or given == 0 then
            self:_consolidate()
            self:buildIndex()
            return false, ("addItemToPlayer returned %s — check invManagerDir"):format(tostring(given))
        end
        got = given
    else
        self:_consolidate()
        self:buildIndex()
        return false, "inventory manager not found: " .. tostring(self.mgrName)
    end

    self:buildIndex()
    return true, got
end

function Storage:_consolidate()
    local output = peripheral.wrap(self.outputName)
    if not output then return end
    local items = output.list()
    for slot, item in pairs(items) do
        local left = item.count
        for _, storageName in ipairs(self.storageNames) do
            if left <= 0 then break end
            local ok, moved = pcall(output.pushItems, storageName, slot, left)
            if ok and moved then left = left - moved end
        end
    end
end

return Storage
