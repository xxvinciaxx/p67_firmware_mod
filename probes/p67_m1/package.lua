-- Display public Lua field types only. No native loading or path display.
local lv = require("lvgl")

local function kind(value, expected)
    if value == nil then return "NONE" end
    if type(value) ~= expected then return "OTHER" end
    return expected == "function" and "FUNC" or "TABLE"
end

local function inspect(rows)
    local version = _VERSION
    rows[1] = type(version) == "string" and version:match("^Lua %d%.%d$") or "OTHER"
    local pkg = package
    rows[2] = kind(pkg, "table")
    if pkg == nil then return "NO PACKAGE" end
    if type(pkg) ~= "table" then return "CHECK ROWS" end

    -- Each field may be unavailable independently. Read only the documented names.
    local function field(index, read)
        local ok, result = pcall(read)
        rows[index] = ok and result or "ERROR"
    end
    field(3, function() return kind(pkg.loadlib, "function") end)
    field(4, function()
        local path = pkg.cpath
        if type(path) == "string" then return path == "" and "EMPTY" or "SET" end
        return path == nil and "NONE" or "OTHER"
    end)
    field(5, function() return kind(pkg.searchers, "table") end)
    field(6, function()
        local list = pkg.preload
        if list == nil then return "-" end
        if type(list) ~= "table" then return "OTHER" end
        return kind(list.lvgl, "function")
    end)
    for i=1,6 do
        if rows[i] == "ERROR" or rows[i] == "OTHER" then return "CHECK ROWS" end
    end
    if rows[3] == "NONE" then return "NO LOADLIB" end
    return "FIELDS ONLY"
end

local white, gray, mint, amber = 0xf5f8ff, 0xaab9ce, 0x58e8bb, 0xffc46b
local root = lv.Object(nil, {w=lv.HOR_RES(), h=lv.VER_RES(), bg_opa=lv.OPA(100),
    bg_color=0x0c1421, border_width=0, pad_all=0})
root:clear_flag(lv.FLAG.SCROLLABLE)
local function label(text, y, size, color, align, x)
    return lv.Label(root, {text=text, text_font=lv.Font("MiSans-Regular", size),
        text_color=color, align={type=align or lv.ALIGN.TOP_MID, x_ofs=x or 0, y_ofs=y}})
end
label("CANOPUS   /   LUA", 24, 22, mint)
local state = label("Package API", 60, 30, white)
label("p67cn    @firmware_version@", 108, 20, gray)
local cells = {}
local labels = {"Lua version", "package", "loadlib", "cpath", "searchers", "Preload lvgl"}
for i, name in ipairs(labels) do
    local y = 145 + 31 * (i - 1)
    label(name, y, 20, gray, lv.ALIGN.TOP_LEFT, 30)
    cells[i] = label("-", y, 20, white, lv.ALIGN.TOP_RIGHT, -30)
end
label("Read only   /   No load attempt", 342, 18, gray)
local button = lv.Object(root, {w=248, h=60, bg_color=0x2263cf, bg_opa=lv.OPA(100),
    border_width=0, radius=30, pad_all=0, align={type=lv.ALIGN.TOP_MID, x_ofs=0, y_ofs=385}})
button:clear_flag(lv.FLAG.SCROLLABLE)
button:add_flag(lv.FLAG.CLICKABLE)
lv.Label(button, {text="Check API", text_font=lv.Font("MiSans-Regular", 24), text_color=white,
    align={type=lv.ALIGN.CENTER, x_ofs=0, y_ofs=0}})
button:onClicked(function()
    local rows = {}
    local ok, status = pcall(inspect, rows)
    if not ok then status = "LUA ERROR" end
    for i, cell in ipairs(cells) do
        local value = rows[i] or "-"
        cell:set{text=value, text_color=value == "-" and gray or white}
    end
    -- A function can be a stub. There is no positive native-execution result.
    state:set{text=status, text_color=amber}
end)
