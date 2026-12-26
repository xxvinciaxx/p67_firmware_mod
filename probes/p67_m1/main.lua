-- Canopus M1.0, p67cn. No native payload. Only run on an explicit tap.
local lv = require("lvgl")
local version, build = "@firmware_version@", "@firmware_build@"
local scratch = "/tmp/canopus-m1-979826040601.txt"

local function read(path, limit)
    local file, _, errno = io.open(path, "rb")
    if not file then return nil, errno end
    local ok, text = pcall(function() return file:read(limit + 1) end)
    file:close()
    if not ok or type(text) ~= "string" or #text > limit then return nil, "invalid" end
    return text
end

local function field(text, key)
    local value
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        if line:sub(1, #key + 1) == key .. "=" then
            if value then return nil end
            value = line:sub(#key + 2):gsub("\r$", "")
        end
    end
    return value
end

-- All command strings and the destination are constants. Never accept old output.
local function capture(command)
    local _, errno = read(scratch, 1)
    if errno ~= 2 then return nil, "TEMP" end
    local ok, rc = pcall(os.execute, command .. " > " .. scratch)
    local readable, text, err = pcall(read, scratch, 1024)
    if not readable or err ~= 2 then
        local removed, result = pcall(os.remove, scratch)
        if not removed or not (result == true or result == 0) then return nil, "CLEAN" end
    end
    if not ok or (rc ~= true and rc ~= 0) then return nil, "EXEC" end
    if not readable or not text or text == "" then return nil, "OUTPUT" end
    return (text:gsub("\r?\n$", ""))
end

local function probe(r)
    if type(io) ~= "table" or type(io.open) ~= "function" then return "NO IO" end
    local props, err = read("/etc/build.prop", 4096)
    if props or err == "invalid" then
        r.file = "FAIL"
        if not props or field(props, "ro.build.version") ~= version
                or field(props, "ro.build.id") ~= build then return "FILE STOP" end
        r.file = "OK"
    else
        r.file = "N/A"
    end
    if type(os) ~= "table" or type(os.execute) ~= "function" then return "NO EXEC" end
    if type(os.remove) ~= "function" then return "NO CLEAN" end

    local echo, reason = capture("echo CANOPUS_M1")
    if echo ~= "CANOPUS_M1" then return reason or "ECHO" end
    r.shell = "OK"
    local v, why = capture("getprop ro.build.version")
    if not v then return "VER " .. why end
    if v ~= version then return "VER STOP" end
    r.version = v
    local id, fault = capture("getprop ro.build.id")
    if not id then return "ID " .. fault end
    if id ~= build then return "ID STOP" end
    r.id = "OK"

    local function usage(command, pattern)
        local output, failure = capture(command)
        if not output then return failure end
        return output:match(pattern) and "OK" or "UNKNOWN"
    end
    r.ins = usage("help insmod", "%f[%w]insmod%s+<file%-path>%s+<module%-name>")
    if r.ins == "CLEAN" or r.ins == "TEMP" then return r.ins end
    r.rm = usage("help rmmod", "%f[%w]rmmod%s+<module%-name>")
    if r.rm == "CLEAN" or r.rm == "TEMP" then return r.rm end
    if r.ins ~= "OK" or r.rm ~= "OK" then return "HELP ?" end
    return "HELP OK"
end

local white, gray, green, amber = 0xf5f8ff, 0xaab9ce, 0x58e8bb, 0xffc46b
local root = lv.Object(nil, {w=lv.HOR_RES(), h=lv.VER_RES(), bg_opa=lv.OPA(100),
    bg_color=0x0c1421, border_width=0, pad_all=0})
root:clear_flag(lv.FLAG.SCROLLABLE)
local function label(text, y, size, color)
    return lv.Label(root, {text=text, text_font=lv.Font("MiSans-Regular", size),
        text_color=color, align={type=lv.ALIGN.TOP_MID, x_ofs=0, y_ofs=y}})
end
label("CANOPUS   /   M1.0", 24, 22, green)
local state = label("Preflight", 59, 32, white)
label("p67cn    4.103.060", 108, 20, gray)
local rows = {}
for i, name in ipairs({"build.prop", "Shell echo", "Live version", "Build ID", "insmod help", "rmmod help"}) do
    local y = 145 + 31 * (i - 1)
    lv.Label(root, {text=name, text_font=lv.Font("MiSans-Regular", 20), text_color=gray,
        align={type=lv.ALIGN.TOP_LEFT, x_ofs=30, y_ofs=y}})
    rows[i] = lv.Label(root, {text="-", text_font=lv.Font("MiSans-Regular", 20), text_color=white,
        align={type=lv.ALIGN.TOP_RIGHT, x_ofs=-30, y_ofs=y}})
end
label("No modules loaded by test", 342, 18, gray)
local button = lv.Object(root, {w=248, h=60, bg_color=0x2263cf, bg_opa=lv.OPA(100),
    border_width=0, radius=30, pad_all=0, align={type=lv.ALIGN.TOP_MID, x_ofs=0, y_ofs=385}})
button:clear_flag(lv.FLAG.SCROLLABLE)
button:add_flag(lv.FLAG.CLICKABLE)
lv.Label(button, {text="Run check", text_font=lv.Font("MiSans-Regular", 24), text_color=white,
    align={type=lv.ALIGN.CENTER, x_ofs=0, y_ofs=0}})
local busy = false
button:onClicked(function()
    if busy then return end
    busy = true
    local r = {}
    local ok, result = pcall(probe, r)
    if not ok then result = "LUA ERROR" end
    for i, key in ipairs({"file", "shell", "version", "id", "ins", "rm"}) do
        local value = r[key] or "-"
        local color = (value == "OK" or value == version) and green or (value == "-" and gray or amber)
        rows[i]:set{text=value, text_color=color}
    end
    state:set{text=result, text_color=result == "HELP OK" and green or amber}
    busy = false
end)
