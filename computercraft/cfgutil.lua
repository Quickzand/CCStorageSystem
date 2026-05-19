-- Config utilities: pretty-printing and deep merge of missing keys.

local Cfg = {}

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

function Cfg.jsonPretty(value, indent)
    indent = indent or 0
    local pad = string.rep("  ", indent)
    local t = type(value)
    if t == "nil" then
        return "null"
    elseif t == "boolean" or t == "number" then
        return tostring(value)
    elseif t == "string" then
        return string.format("%q", value):gsub("\\\n", "\\n")
    elseif t == "table" then
        if next(value) == nil then return "{}" end
        local isArray = (#value > 0)
        if isArray then
            local parts = {}
            for _, v in ipairs(value) do
                parts[#parts + 1] = pad .. "  " .. Cfg.jsonPretty(v, indent + 1)
            end
            return "[\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "]"
        else
            local parts = {}
            for _, k in ipairs(sortedKeys(value)) do
                parts[#parts + 1] = pad .. "  " .. string.format("%q", k) .. ": " ..
                    Cfg.jsonPretty(value[k], indent + 1)
            end
            return "{\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "}"
        end
    end
    return "null"
end

-- Recursively copies keys present in `defaults` but missing from `current`.
-- Returns a list of dotted key paths that were added.
function Cfg.deepMergeMissing(defaults, current, prefix, added)
    added = added or {}
    prefix = prefix or ""
    for k, v in pairs(defaults) do
        local path = prefix == "" and tostring(k) or (prefix .. "." .. tostring(k))
        if current[k] == nil then
            current[k] = v
            added[#added + 1] = path
        elseif type(v) == "table" and type(current[k]) == "table" then
            Cfg.deepMergeMissing(v, current[k], path, added)
        end
    end
    return added
end

return Cfg
