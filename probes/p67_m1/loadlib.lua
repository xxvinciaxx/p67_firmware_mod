-- One negative test of the public Lua API. No native library or executable resource.
local lv = require("lvgl")
local version, build = "@firmware_version@", "@firmware_build@"
local disabled = "dynamic libraries not enabled; check your Lua installation"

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

local function correct_build()
    local file = io.open("/etc/build.prop", "rb")
    if not file then return false end
    local ok, result = pcall(identity, file)
    local closed = file:close()
    return closed and ok and result == "OK"
end

local function inspect(rows)
    rows[1] = "STOP"
    local checked, match = pcall(correct_build)
    if not checked or not match then return "FILE STOP" end
    rows[1] = "OK"
    if _VERSION ~= "Lua 5.4" then rows[2] = "OTHER" return "LUA STOP" end
    rows[2] = "Lua 5.4"
    local api = type(package) == "table" and package.loadlib
    if type(api) ~= "function" then rows[3] = "N/A" return "NO LOADLIB" end
    rows[3] = "FUNC"

    -- The verified properties file cannot be a directory containing a library.
    -- No caller-supplied arguments, path search, retry or invocation of the result.
    local ok, value, message, tag, extra = pcall(api,
        "/etc/build.prop/canopus-m1-missing", "no_such_export")
    if not ok then rows[4] = "THREW" return "API ERROR" end
    rows[4] = value == nil and "NIL" or "OTHER"
    rows[5] = tag == "absent" and "ABSENT" or (tag == "open" and "OPEN" or "OTHER")
    local text = type(message) == "string" and message ~= ""
    rows[6] = message == disabled and "MATCH" or (text and "DIFF" or "N/A")
    if value ~= nil or extra ~= nil or not text then return "CHECK ROWS" end
    if tag == "absent" and message == disabled then return "STUB MATCH" end
    if tag == "open" and message ~= disabled then return "OPEN ERROR" end
    return "CHECK ROWS"
end

local white, gray, mint, amber = 0xf5f8ff, 0xaab9ce, 0x58e8bb, 0xffc46b
local root = lv.Object(nil, {w=lv.HOR_RES(), h=lv.VER_RES(), bg_opa=lv.OPA(100),
    bg_color=0x0c1421, border_width=0, pad_all=0})
root:clear_flag(lv.FLAG.SCROLLABLE)
local function label(text, y, size, color, align, x)
    return lv.Label(root, {text=text, text_font=lv.Font("MiSans-Regular", size),
        text_color=color, align={type=align or lv.ALIGN.TOP_MID, x_ofs=x or 0, y_ofs=y}})
end
label("CANOPUS   /   LINK", 24, 22, mint)
local state = label("Link check", 60, 30, white)
label("p67cn    @firmware_version@", 108, 20, gray)
local cells = {}
local labels = {"build.prop", "Lua version", "loadlib", "Result", "Error tag", "Stub text"}
for i, name in ipairs(labels) do
    local y = 145 + 31 * (i - 1)
    label(name, y, 20, gray, lv.ALIGN.TOP_LEFT, 30)
    cells[i] = label("-", y, 20, white, lv.ALIGN.TOP_RIGHT, -30)
end
label("No library supplied", 342, 18, gray)
local button = lv.Object(root, {w=248, h=60, bg_color=0x2263cf, bg_opa=lv.OPA(100),
    border_width=0, radius=30, pad_all=0, align={type=lv.ALIGN.TOP_MID, x_ofs=0, y_ofs=385}})
button:clear_flag(lv.FLAG.SCROLLABLE)
button:add_flag(lv.FLAG.CLICKABLE)
lv.Label(button, {text="Check once", text_font=lv.Font("MiSans-Regular", 24), text_color=white,
    align={type=lv.ALIGN.CENTER, x_ofs=0, y_ofs=0}})
local ran = false
button:onClicked(function()
    if ran then return end
    ran = true
    local rows = {}
    local ok, status = pcall(inspect, rows)
    for i, cell in ipairs(cells) do
        local value = rows[i] or "-"
        cell:set{text=value, text_color=value == "-" and gray or white}
    end
    state:set{text=ok and status or "LUA ERROR", text_color=amber}
end)
