-- p67 (小米手环 10 Pro) 3.101.048 Canopus 空档与L2补扫表盘（纯只读/零风险）
local lvgl = require("lvgl")

local C_BG   = 0x1C1C1E
local C_CARD = 0x2C2C2E
local C_BTN  = 0x2563EB
local C_TXT  = 0xF2F2F2
local C_DIM  = 0xB3B3B3
local C_OK   = 0x30D158
local C_WARN = 0xFFD60A
local C_ERR  = 0xFF453A
local FONT   = "MiSans-Regular"

local SCR_W = lvgl.HOR_RES()
local SCR_H = lvgl.VER_RES()

local root = lvgl.Object(nil, {
  w = SCR_W, h = SCR_H,
  bg_opa = lvgl.OPA(100), bg_color = C_BG,
  border_width = 0, pad_all = 0,
})
root:clear_flag(lvgl.FLAG.SCROLLABLE)
root:add_flag(lvgl.FLAG.CLICKABLE)

lvgl.Label(root, {
  text = "Canopus 048 L2补扫",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 22),
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 12 },
})

local card = lvgl.Object(root, {
  w = SCR_W - 14, h = 354,
  bg_opa = lvgl.OPA(100), bg_color = C_CARD,
  border_width = 1, border_color = 0x3C3C3E,
  radius = 12, pad_all = 8,
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 44 },
})
card:add_flag(lvgl.FLAG.SCROLLABLE)

local out_label = lvgl.Label(card, {
  w = SCR_W - 30,
  text = "点击下方按钮补扫 L2/空档/VTable\n(纯只读约2-3秒，零风险)",
  text_color = C_DIM,
  text_font = lvgl.Font(FONT, 15),
  align = { type = lvgl.ALIGN.TOP_LEFT, x_ofs = 0, y_ofs = 0 },
})

local btn = lvgl.Object(root, {
  w = SCR_W - 32, h = 52,
  bg_opa = lvgl.OPA(100), bg_color = C_BTN,
  border_width = 0, radius = 22, pad_all = 0,
  align = { type = lvgl.ALIGN.BOTTOM_MID, x_ofs = 0, y_ofs = -14 },
})
btn:clear_flag(lvgl.FLAG.SCROLLABLE)
btn:add_flag(lvgl.FLAG.CLICKABLE)

local btn_lbl = lvgl.Label(btn, {
  text = "开始补扫",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 22),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 0 },
})

local BASE_XIP  = 0x0C0C0000
local BASE_DATA = 0x2C0C0000
local MAX_SCAN = 14500000
local CHUNK = 262144
local OVERLAP = 256

local function dfmt(val, ref)
  if not val then return "MISS" end
  local d = math.floor(val - ref)
  if d >= 0 then return string.format("%08X(+%X)", math.floor(val), d) end
  return string.format("%08X(-%X)", math.floor(val), -d)
end

local SIGS = {
  { key = "wfr", ref = 0x0C5F36C0, adj = -10, base = BASE_XIP,  pat = "\x98\xb1\x04\x46\x0d\x4b\x06\x20\x0d\x4a\x0d\x49" },
  { key = "net", ref = 0x0C71132C, adj = 0,   base = BASE_XIP,  pat = "\x2d\xe9\xf0\x47\x8c\xb0\x02\xaf\x41\xb9\x99\x4c\x23\x78\x00\x2b" },
  { key = "cry", ref = 0x0C7D46A4, adj = 0,   base = BASE_XIP,  pat = "\xf0\xb5\x83\xb0\x0f\x46\x15\x46\x1e\x46\xfb\xf7\x81\xff\x04\x46" },
  { key = "l2r", ref = 0x0C7D6E6C, adj = 0,   base = BASE_XIP,  pat = "\x2d\xe9\xf0\x41\x86\xb0\x0d\x46\x16\x46\x1f\x46\xbd\xf8\x30\x80" },
  { key = "l2s", ref = 0x0C7D719C, adj = 0,   base = BASE_XIP,  pat = "\xf0\xb5\x00\x22\x0c\x46\x8b\xb0\x09\xa9\x05\x46\xc0\x89\x09\x92" },
  { key = "ses", ref = 0x0C7D7E94, adj = 0,   base = BASE_XIP,  pat = "\x07\x49\x4b\x68\x8b\x42\x03\xd1\x07\xe0\x5b\x68\x8b\x42\x04\xd0" },
  { key = "l2c", ref = 0x0C805B0C, adj = -8,  base = BASE_XIP,  pat = "\x05\x48\x02\xaf\x00\x68\x05\x4a\x05\x49\x00\x94\xe5\xf7\x32\xff" },
  { key = "qav", ref = 0x2CDA7C80, adj = 0,   base = BASE_DATA, pat = "\xf9\x94\x8d\x0c\x49\x9d\x8d\x0c\x09\xb2\x8d\x0c\x59\x83\x8d\x0c",
    alt = "\xe9\x94\x8d\x0c\x39\x9d\x8d\x0c\xf9\xb1\x8d\x0c\x49\x83\x8d\x0c" },
  { key = "qfv", ref = 0x2CDA8CD8, adj = 0,   base = BASE_DATA, pat = "\xd1\x52\x8e\x0c\xf1\x52\x8e\x0c\x3d\x77\x8e\x0c\x29\x53\x8e\x0c",
    alt = "\xc1\x52\x8e\x0c\xe1\x52\x8e\x0c\x2d\x77\x8e\x0c\x19\x53\x8e\x0c" },
}

local runner = nil

local function start_scan()
  if runner then return end
  local f, err = io.open("/dev/ap", "rb")
  if not f then
    out_label:set { text = "打开 /dev/ap 失败:\n" .. tostring(err), text_color = C_ERR }
    return
  end

  local res = {}
  local tail = ""
  local total_read = 0

  btn_lbl:set { text = "补扫中 0%" }
  out_label:set { text = "正在补扫 L2/空档/VTable...", text_color = C_TXT }

  local function finish(msg_err)
    if runner then runner:delete(); runner = nil end
    if f then f:close(); f = nil end
    btn_lbl:set { text = "重新补扫" }
    if msg_err then
      out_label:set { text = "异常:\n" .. tostring(msg_err), text_color = C_ERR }
      return
    end
    local lines = {
      "WFR:" .. dfmt(res.wfr, 0x0C5F36C0),
      "NET:" .. dfmt(res.net, 0x0C71132C),
      "CRY:" .. dfmt(res.cry, 0x0C7D46A4),
      "L2R:" .. dfmt(res.l2r, 0x0C7D6E6C),
      "L2S:" .. dfmt(res.l2s, 0x0C7D719C),
      "SES:" .. dfmt(res.ses, 0x0C7D7E94),
      "L2C:" .. dfmt(res.l2c, 0x0C805B0C),
      "QAV:" .. dfmt(res.qav, 0x2CDA7C80),
      "QFV:" .. dfmt(res.qfv, 0x2CDA8CD8),
    }
    local hit = 0
    for _, sig in ipairs(SIGS) do if res[sig.key] then hit = hit + 1 end end
    lines[#lines + 1] = string.format("HIT:%d/%d", hit, #SIGS)
    local txt = table.concat(lines, "\n")
    out_label:set { text = txt, text_color = (hit >= 7) and C_OK or C_WARN }
    local sf = io.open("/data/p67_048_gapscan.txt", "wb")
    if sf then sf:write(txt .. "\n"); sf:close() end
  end

  local function step()
    local data = f:read(CHUNK)
    if not data or #data == 0 or total_read >= MAX_SCAN then
      finish(nil)
      return
    end
    local base_off = total_read - #tail
    local buf = tail .. data
    total_read = total_read + #data

    for _, sig in ipairs(SIGS) do
      if not res[sig.key] then
        local s = buf:find(sig.pat, 1, true)
        if not s and sig.alt then
          s = buf:find(sig.alt, 1, true)
        end
        if s then
          res[sig.key] = sig.base + base_off + (s - 1) + sig.adj
        end
      end
    end

    tail = (#data >= OVERLAP) and data:sub(#data - OVERLAP + 1) or data
    local pct = math.min(99, math.floor(total_read * 100 / 14000000))
    btn_lbl:set { text = string.format("补扫中 %d%%", pct) }
  end

  runner = lvgl.Timer {
    period = 20, repeat_count = -1, paused = true,
    cb = function()
      local ok, e = pcall(step)
      if not ok then finish(e) end
    end,
  }
  if not runner then f:close(); return end
  runner:resume()
end

btn:onClicked(function()
  local ok, err = pcall(start_scan)
  if not ok then out_label:set { text = "异常:\n" .. tostring(err), text_color = C_ERR } end
end)
