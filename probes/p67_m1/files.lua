-- Canopus Files 060
-- Match the .060 stock face's load-time capture. Never print device paths.
local lv = require("lvgl")
local base = SCRIPT_PATH
local version, build = "@firmware_version@", "@firmware_build@"
local sample = "CMR1" .. string.rep("\0", 4) .. "p67.probe" .. string.rep("\0", 23)

local function failure(stage, errno)
    if type(errno) == "number" then return stage .. " " .. errno end
    return stage .. " ?"
end

-- Keep opening, reading and closing separate, including when a binding throws.
local function inspect(path, test)
    local ok, file, _, errno = pcall(io.open, path, "rb")
    if not ok then return "OPEN !" end
    if not file then return failure("OPEN", errno) end
    local done, result = pcall(test, file)
    local closed, rc, msg, code = pcall(function() return file:close() end)
    if not closed then return "CLOSE !" end
    if rc == false or (rc == nil and msg) then return failure("CLOSE", code) end
    return done and result or "READ !"
end

local function identity(file)
    local text = file:read(4097)
    if type(text) ~= "string" or #text > 4096 then return "STOP" end
    local wanted = {["ro.build.version"]=version, ["ro.build.id"]=build}
    local seen = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local key, value = line:gsub("\r$", ""):match("^([^=]+)=(.*)$")
        if wanted[key] then
            if seen[key] or value ~= wanted[key] then return "STOP" end
            seen[key] = true
        end
    end
    return seen["ro.build.version"] and seen["ro.build.id"] and "OK" or "STOP"
end

local function compare(expected, mode)
    return function(file)
        local data, msg, errno = file:read(#expected + (mode == "plus" and 1 or 0))
        if data == nil and not msg and not errno then return "EMPTY" end
        if type(data) ~= "string" then return failure("READ", errno) end
        if #data < #expected then return "SHORT " .. #data end
        if #data > #expected then return "EXTRA" end
        if data ~= expected then return "DIFF" end
        if mode == "exact" then
            local ok, tail, err, code = pcall(function() return file:read(1) end)
            if not ok then return "EOF !" end
            if err or code or (tail ~= nil and type(tail) ~= "string") then
                return failure("EOF", code)
            end
            if tail and #tail > 0 then return "EXTRA" end
        end
        return "OK"
    end
end

local function probe(r)
    if type(io) ~= "table" or type(io.open) ~= "function" then return "NO IO" end
    r[1] = inspect("/etc/build.prop", identity)
    if r[1] ~= "OK" then return "FILE STOP" end
    if type(base) ~= "string" or base == "" then return "NO PATH" end
    local slash = base:sub(-1) == "/"
    r[2] = (base == SCRIPT_PATH and "SAME" or "CHANGED") .. (slash and " /" or " +")
    local dir = slash and base or base .. "/"
    r[3] = inspect(dir .. "main.lua", compare("-- Canopus Files 060", "prefix"))
    r[4] = inspect(dir .. "sample.bin", compare(sample, "plus"))
    r[5] = inspect(dir .. "sample.bin", compare(sample, "exact"))
    r[6] = inspect(dir .. "plain.bin", compare(string.rep("0123456789", 4), "exact"))
    if r[3] == "OK" and r[4] == "OK" and r[5] == "OK" and r[6] == "OK" then
        return "FILES OK"
    end
    return "CHECK ROWS"
end

local white, gray, green, amber = 0xf5f8ff, 0xaab9ce, 0x58e8bb, 0xffc46b
local root = lv.Object(nil, {w=lv.HOR_RES(), h=lv.VER_RES(), bg_opa=lv.OPA(100),
    bg_color=0x0c1421, border_width=0, pad_all=0})
root:clear_flag(lv.FLAG.SCROLLABLE)
local function label(text, y, size, color, align, x)
    return lv.Label(root, {text=text, text_font=lv.Font("MiSans-Regular", size),
        text_color=color, align={type=align or lv.ALIGN.TOP_MID, x_ofs=x or 0, y_ofs=y}})
end
label("CANOPUS   /   FILES", 24, 22, green)
local state = label("Resource test", 60, 30, white)
label("p67cn    4.103.060", 108, 20, gray)
local rows = {}
for i, name in ipairs({"build.prop", "Script path", "Main prefix", "Sample 41", "Sample 40", "Plain 40"}) do
    local y = 145 + 31 * (i - 1)
    label(name, y, 20, gray, lv.ALIGN.TOP_LEFT, 30)
    rows[i] = label("-", y, 20, white, lv.ALIGN.TOP_RIGHT, -30)
end
label("Read only   /   No module", 342, 18, gray)
local button = lv.Object(root, {w=248, h=60, bg_color=0x2263cf, bg_opa=lv.OPA(100),
    border_width=0, radius=30, pad_all=0, align={type=lv.ALIGN.TOP_MID, x_ofs=0, y_ofs=385}})
button:clear_flag(lv.FLAG.SCROLLABLE)
button:add_flag(lv.FLAG.CLICKABLE)
lv.Label(button, {text="Run check", text_font=lv.Font("MiSans-Regular", 24), text_color=white,
    align={type=lv.ALIGN.CENTER, x_ofs=0, y_ofs=0}})
button:onClicked(function()
    local result = {}
    local ok, status = pcall(probe, result)
    if not ok then status = "LUA ERROR" end
    for i, row in ipairs(rows) do
        local value = result[i] or "-"
        local color = (value == "OK" or value == "SAME /") and green or (value == "-" and gray or amber)
        row:set{text=value, text_color=color}
    end
    state:set{text=status, text_color=status == "FILES OK" and green or amber}
end)
