-- In-memory test of the local Supervisor query format. No live transport.
local lv = require("lvgl")
local target = "@target_id@"
local queries = {"@query1@", "@query2@"}
local replies = {"@reply1@", "@reply2@"}
local header = "<I4I2I2I2I2I4I4I4I4I4I4"
local device = "<I4I4I4I4I4I4i4I4I4c48I4"
local cpc2, cqd1 = 0x43504332, 0x43514431

local function query(id)
    return string.pack(header, cpc2, 36, 1, 2, 0, 36, 9, id, 0, 0, 0)
end

-- Local ABI 2.0 fixture only. The result of this query and the last
-- operation's signed error are independent fields.
local function decode(raw, id)
    if #raw ~= 124 then return nil, "SIZE" end
    local magic, size, kind, major, minor, total, command, seq, flags, result, len, pos =
        string.unpack(header, raw)
    if magic ~= cpc2 or size ~= 36 or kind ~= 2 or major ~= 2 or minor ~= 0
        or total ~= #raw or command ~= 9 or flags ~= 0 or len ~= 88 or pos ~= 37 then
        return nil, "HEADER"
    end
    if seq ~= id then return nil, "ID" end
    if result ~= 5 then return nil, "STATE" end
    local tag, bytes, revision, safe, modules, reason, err, diag, locale, name, slots, ending =
        string.unpack(device, raw, pos)
    if tag ~= cqd1 or bytes ~= len or ending ~= #raw + 1 then return nil, "RECORD" end
    if name ~= target .. string.rep("\0", 48 - #target) then return nil, "TARGET" end
    if revision ~= 1 or safe ~= 0 or modules ~= 0 or reason ~= 0
        or diag ~= 0 or locale ~= 0 or slots ~= 0 then return nil, "FIELDS" end
    return err
end

local function rejected(raw, id, reason)
    local value, why = decode(raw, id)
    return value == nil and why == reason and "OK" or "FAIL"
end

local function replay(rows)
    if type(string.pack) ~= "function" or type(string.unpack) ~= "function" then
        return "NO CODEC"
    end
    rows[1] = query(1) == queries[1] and query(2) == queries[2] and "OK" or "DIFF"
    local first, why = decode(replies[1], 1)
    local second, fault = decode(replies[2], 2)
    rows[2] = first == 0 and "OK" or why or "DIFF"
    rows[3] = second == -6 and "OK" or fault or "DIFF"
    rows[4] = rejected(replies[1], 2, "ID")
    rows[5] = rejected(replies[1]:sub(1, 123), 1, "SIZE")
    -- Change one byte of the target field without changing the record size.
    rows[6] = rejected(replies[1]:sub(1, 72) .. "!" .. replies[1]:sub(74), 1, "TARGET")
    for i=1,6 do
        if rows[i] ~= "OK" then return "CHECK ROWS" end
    end
    return "REPLAY OK"
end

local white, gray, mint, amber = 0xf5f8ff, 0xaab9ce, 0x58e8bb, 0xffc46b
local root = lv.Object(nil, {w=lv.HOR_RES(), h=lv.VER_RES(), bg_opa=lv.OPA(100),
    bg_color=0x0c1421, border_width=0, pad_all=0})
root:clear_flag(lv.FLAG.SCROLLABLE)
local function label(text, y, size, color, align, x)
    return lv.Label(root, {text=text, text_font=lv.Font("MiSans-Regular", size),
        text_color=color, align={type=align or lv.ALIGN.TOP_MID, x_ofs=x or 0, y_ofs=y}})
end
label("CANOPUS   /   REPLAY", 24, 22, mint)
local state = label("Offline test", 60, 30, white)
label("Test data   /   @firmware_version@", 108, 20, gray)
local cells = {}
local labels = {"Query bytes", "Clean reply", "Prior error -6",
                "Reject stale ID", "Reject short", "Reject target"}
for i, name in ipairs(labels) do
    local y = 145 + 31 * (i - 1)
    label(name, y, 20, gray, lv.ALIGN.TOP_LEFT, 30)
    cells[i] = label("-", y, 20, white, lv.ALIGN.TOP_RIGHT, -30)
end
label("No live device query", 342, 18, gray)
local button = lv.Object(root, {w=248, h=60, bg_color=0x2263cf, bg_opa=lv.OPA(100),
    border_width=0, radius=30, pad_all=0, align={type=lv.ALIGN.TOP_MID, x_ofs=0, y_ofs=385}})
button:clear_flag(lv.FLAG.SCROLLABLE)
button:add_flag(lv.FLAG.CLICKABLE)
lv.Label(button, {text="Run replay", text_font=lv.Font("MiSans-Regular", 24), text_color=white,
    align={type=lv.ALIGN.CENTER, x_ofs=0, y_ofs=0}})
button:onClicked(function()
    local rows = {}
    local ok, status = pcall(replay, rows)
    if not ok then status = "LUA ERROR" end
    for i, cell in ipairs(cells) do
        local value = rows[i] or "-"
        cell:set{text=value, text_color=value == "OK" and mint or (value == "-" and gray or amber)}
    end
    state:set{text=status, text_color=status == "REPLAY OK" and mint or amber}
end)
