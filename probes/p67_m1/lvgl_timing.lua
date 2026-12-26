-- Compare only public LVGL entries in one script instance. No module cache edits.
local function sample()
    local ok, list, entry = pcall(function()
        local t = package.preload
        if type(t) == "table" then return t, t.lvgl end
    end)
    local pre = "?"
    if ok and list then
        if entry == nil then pre = "NONE"
        elseif type(entry) == "function" then pre = "FUNC"
        else pre = "OTHER" end
    else
        list = nil
    end
    local read, value = pcall(function()
        local t = package.loaded
        if type(t) == "table" then return t.lvgl or false end
    end)
    if not read then value = nil end
    return {pre=pre, list=list, value=value}
end

local before = sample()
local lv, data = require("lvgl")
local after = sample()
local origin = data == nil and "NONE" or (data == ":preload:" and "PRELOAD" or "OTHER")

local function cached(row)
    if row.value == nil then return "?" end
    if row.value == false then return "NONE" end
    if type(rawequal) ~= "function" then return "SET" end
    return rawequal(row.value, lv) and "SAME" or "DIFF"
end

local white, gray, mint = 0xf5f8ff, 0xaab9ce, 0x58e8bb
local root = lv.Object(nil, {w=lv.HOR_RES(), h=lv.VER_RES(), bg_opa=lv.OPA(100),
    bg_color=0x0c1421, border_width=0, pad_all=0})
root:clear_flag(lv.FLAG.SCROLLABLE)
local function label(text, y, size, color, x, left)
    return lv.Label(root, {text=text, text_font=lv.Font("MiSans-Regular", size),
        text_color=color, align={type=left and lv.ALIGN.TOP_LEFT or lv.ALIGN.TOP_MID,
        x_ofs=x, y_ofs=y}})
end
label("CANOPUS   /   LVGL", 22, 21, mint, 0)
label("Import timing", 53, 28, white, 0)
label("p67cn    @firmware_version@", 94, 18, gray, 0)
label("STAGE", 133, 16, gray, 22, true)
label("PRELOAD", 133, 16, gray, 4)
label("CACHE", 133, 16, gray, 101)
local cells = {}
for i, name in ipairs({"Before", "After", "UI ready", "Tap"}) do
    local y = 160 + 34 * (i - 1)
    label(name, y, 20, white, 22, true)
    cells[i] = {label("-", y, 19, white, 4), label("-", y, 19, white, 101)}
end
local function show(i, row)
    cells[i][1]:set{text=row.pre}
    cells[i][2]:set{text=cached(row)}
end
label("Loader data", 307, 19, gray, 25, true)
label(origin, 307, 19, white, 77)
label("Preload table", 336, 19, gray, 25, true)
local table_state = label("-", 336, 19, white, 77)
local button = lv.Object(root, {w=248, h=60, bg_color=0x2263cf, bg_opa=lv.OPA(100),
    border_width=0, radius=30, pad_all=0, align={type=lv.ALIGN.TOP_MID, x_ofs=0, y_ofs=382}})
button:clear_flag(lv.FLAG.SCROLLABLE)
button:add_flag(lv.FLAG.CLICKABLE)
local prompt = lv.Label(button, {text="Capture tap", text_font=lv.Font("MiSans-Regular", 23),
    text_color=white, align={type=lv.ALIGN.CENTER, x_ofs=0, y_ofs=0}})
local ready, tapped
button:onClicked(function()
    if not ready or tapped then return end
    tapped = sample()
    show(4, tapped)
    local status = "?"
    if type(rawequal) == "function" and before.list and after.list and ready.list and tapped.list then
        status = rawequal(before.list, after.list) and rawequal(before.list, ready.list)
            and rawequal(before.list, tapped.list) and "SAME" or "CHANGED"
    end
    table_state:set{text=status}
    prompt:set{text="Captured"}
end)
show(1, before)
show(2, after)
ready = sample()
show(3, ready)
