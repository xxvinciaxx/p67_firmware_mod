-- Snapshot two public Lua tables before the UI import can update package.loaded.
-- Only LVGL, the standard string library and four documented openVela names.
local names = {"lvgl", "string", "cjson", "lfs", "lsyslog", "luv"}
local function status(field, name)
    local list = package[field]
    if type(list) ~= "table" then return "?" end
    local value = list[name]
    if field == "preload" then
        if value == nil then return "NO" end
        return type(value) == "function" and "YES" or "?"
    end
    return value and "YES" or "NO"
end
local function cell(field, name)
    local ok, result = pcall(status, field, name)
    return ok and result or "?"
end
local rows = {}
for i, name in ipairs(names) do
    rows[i] = {cell("preload", name), cell("loaded", name)}
end

local lv = require("lvgl")
local white, gray, mint, amber = 0xf5f8ff, 0xaab9ce, 0x58e8bb, 0xffc46b
local root = lv.Object(nil, {w=lv.HOR_RES(), h=lv.VER_RES(), bg_opa=lv.OPA(100),
    bg_color=0x0c1421, border_width=0, pad_all=0})
root:clear_flag(lv.FLAG.SCROLLABLE)
local function label(text, y, size, color, x, left)
    lv.Label(root, {text=text, text_font=lv.Font("MiSans-Regular", size),
        text_color=color, align={type=left and lv.ALIGN.TOP_LEFT or lv.ALIGN.TOP_MID,
        x_ofs=x, y_ofs=y}})
end
label("CANOPUS   /   LIBS", 25, 22, mint, 0)
label("At startup", 61, 30, white, 0)
label("p67cn    @firmware_version@", 106, 20, gray, 0)
label("MODULE", 155, 17, gray, 22, true)
label("PRELOAD", 155, 17, gray, 7)
label("LOADED", 155, 17, gray, 103)
for i, name in ipairs(names) do
    local y = 190 + 35 * (i - 1)
    label(name, y, 21, white, 22, true)
    for j, value in ipairs(rows[i]) do
        local color = value == "?" and amber or (value == "YES" and white or gray)
        label(value, y, 20, color, j == 1 and 7 or 103)
    end
end
label("Before LVGL import", 414, 18, gray, 0)
