-- Icon cache and renderer for CCStorageSystem.
-- Fetches blit-format item icons from the storage server on demand and
-- caches them to disk. Each (w,h) size is cached separately.
--
-- Usage:
--   local Icons = (loadfile("icons.lua"))()
--   Icons.setServer("http://...")
--   Icons.prefetch({"minecraft:cobblestone", ...}, 3, 1)
--   local icon = Icons.getCached("minecraft:cobblestone", 3, 1)
--   if icon then Icons.draw(icon, 1, 5) end

local Icons = {}

local ICON_CACHE_FILE = "iconcache.json"
local cache     = nil   -- lazy-loaded
local serverUrl = nil

function Icons.setServer(url) serverUrl = url end

local function readJson(path)
    if not fs.exists(path) then return {} end
    local f = fs.open(path, "r"); local d = f.readAll(); f.close()
    local ok, t = pcall(textutils.unserialiseJSON, d)
    return ok and type(t) == "table" and t or {}
end

local function writeJson(path, t)
    local f = fs.open(path, "w"); f.write(textutils.serialiseJSON(t)); f.close()
end

local function loadCache()
    if cache == nil then cache = readJson(ICON_CACHE_FILE) end
    return cache
end

local function key(itemId, w, h) return itemId .. "@" .. w .. "x" .. h end

local function fetch(itemId, w, h)
    if not serverUrl then return nil end
    local full = serverUrl .. "/icon/" .. textutils.urlEncode(itemId)
        .. "?w=" .. w .. "&h=" .. h
    local ok, res = pcall(http.get, full)
    if not ok or not res then return nil end
    local body = res.readAll(); res.close()
    local pok, parsed = pcall(textutils.unserialiseJSON, body)
    return pok and type(parsed) == "table" and parsed or nil
end

--- Returns cached icon or nil. Never blocks on HTTP.
function Icons.getCached(itemId, w, h)
    w, h = w or 3, h or 1
    return loadCache()[key(itemId, w, h)]
end

--- Returns icon, fetching from server if not cached. May block on HTTP.
function Icons.get(itemId, w, h)
    w, h = w or 3, h or 1
    local c = loadCache()
    local k = key(itemId, w, h)
    if c[k] then return c[k] end
    local icon = fetch(itemId, w, h)
    if icon then
        c[k] = icon
        writeJson(ICON_CACHE_FILE, c)
    end
    return icon
end

--- Pre-fetch icons for a list of item IDs. Skips already-cached entries.
function Icons.prefetch(itemIds, w, h)
    w, h = w or 3, h or 1
    local c = loadCache()
    local dirty = false
    for _, id in ipairs(itemIds) do
        local k = key(id, w, h)
        if not c[k] then
            local icon = fetch(id, w, h)
            if icon then c[k] = icon; dirty = true end
        end
    end
    if dirty then writeJson(ICON_CACHE_FILE, c) end
end

--- Draw an icon at (x, y) using term.blit.
function Icons.draw(icon, x, y)
    if not icon or type(icon.text) ~= "table" then return end
    for i = 1, #icon.text do
        term.setCursorPos(x, y + i - 1)
        term.blit(
            icon.text[i],
            icon.fg[i] or string.rep("0", #icon.text[i]),
            icon.bg[i] or string.rep("f", #icon.text[i])
        )
    end
end

return Icons
