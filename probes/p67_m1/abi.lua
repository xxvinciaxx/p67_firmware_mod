-- Read-only comparison with a pointer-free sample from the offline SDK test.
local lv = require("lvgl")
local version, build = "@firmware_version@", "@firmware_build@"
local expected = "CMR1" .. string.rep("\0", 4) .. "p67.probe" .. string.rep("\0", 23)

local function read(path, limit)
    local file = io.open(path, "rb")
    if not file then return nil end
    local ok, data = pcall(function() return file:read(limit + 1) end)
    file:close()
    if ok and type(data) == "string" and #data <= limit then return data end
end

local function matches(text, key, value)
    local count = 0
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        if line:sub(1, #key + 1) == key .. "=" then
            if line:gsub("\r$", "") ~= key .. "=" .. value then return false end
            count = count + 1
        end
    end
    return count == 1
end

local function resource()
    if type(SCRIPT_PATH) ~= "string" or SCRIPT_PATH == "" then return "NO PATH" end
    local data = read(SCRIPT_PATH .. "sample.bin", 40)
    if not data then return "READ ?" end
    return data == expected and "OK" or "DIFF"
end

local function widths()
    local function size(fmt)
        if type(string.packsize) == "function" then return string.packsize(fmt) end
        return #string.pack(fmt, 0)
    end
    return size("I") .. "/" .. size("L") .. "/" .. size("T")
end

local function endian()
    local magic = string.pack("=I4", 0x31524d43)
    if magic == "CMR1" then return "LE" end
    if magic == "1RMC" then return "BE" end
    return "DIFF"
end

local function encode()
    return string.pack("=IIc32", 0x31524d43, 0, "p67.probe") == expected and "OK" or "DIFF"
end

local function decode()
    local magic, descriptor, name, next_byte = string.unpack("=IIc32", expected)
    return magic == 0x31524d43 and descriptor == 0 and name == expected:sub(9)
        and next_byte == 41 and "OK" or "DIFF"
end

local function check(fn, available)
    if not available then return "N/A" end
    local ok, result = pcall(fn)
    return ok and result or "ERROR"
end

local function probe(r)
    if type(io) ~= "table" or type(io.open) ~= "function" then return "NO IO" end
    local props = read("/etc/build.prop", 4096)
    if not props or not matches(props, "ro.build.version", version)
            or not matches(props, "ro.build.id", build) then
        r[1] = "STOP"
        return "FILE STOP"
    end
    r[1] = "OK"
    -- Keep the in-memory codec tests independent of resource I/O.
    local pack = type(string.pack) == "function"
    r[2] = check(resource, true)
    r[3] = check(endian, pack)
    r[4] = check(widths, pack or type(string.packsize) == "function")
    r[5] = check(encode, pack)
    r[6] = check(decode, type(string.unpack) == "function")
    if r[2] == "OK" and r[3] == "LE" and r[4] == "4/4/4"
            and r[5] == "OK" and r[6] == "OK" then return "DATA OK" end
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
label("CANOPUS   /   M1 ABI", 24, 22, green)
local state = label("Data check", 60, 30, white)
label("p67cn    4.103.060", 108, 20, gray)
local rows = {}
local names = {"build.prop", "Sample file", "Byte order", "Int / Long / Size", "CMR1 pack", "CMR1 unpack"}
local wanted = {"OK", "OK", "LE", "4/4/4", "OK", "OK"}
for i, name in ipairs(names) do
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
        row:set{text=value, text_color=value == wanted[i] and green or (value == "-" and gray or amber)}
    end
    state:set{text=status, text_color=status == "DATA OK" and green or amber}
end)
