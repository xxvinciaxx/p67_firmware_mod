-- p67 (小米手环 10 Pro) 3.101.048 Canopus 全区间路标扫描表盘（纯只读/零风险）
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
  text = "Canopus 048 路标扫描",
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
  text = "点击下方按钮扫描 Canopus 中/高区路标\n(纯只读约2-3秒，零风险)",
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
  text = "开始扫描",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 22),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 0 },
})

local BASE = 0x0C0C0000
local MAX_SCAN = 14500000
local CHUNK = 262144
local OVERLAP = 256

local function u32le(s, pos)
  if not s or pos + 3 > #s then return nil end
  local b1, b2, b3, b4 = s:byte(pos, pos + 3)
  return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
end

local function dfmt(val, ref)
  if not val then return "MISS" end
  local d = math.floor(val - ref)
  if d >= 0 then return string.format("%08X(+%X)", math.floor(val), d) end
  return string.format("%08X(-%X)", math.floor(val), -d)
end

local SIGS = {
  { key = "lvx_lbl", ref = 0x0C588F30, pat = "\x5f\xf8\x00\xf0\x7d\xe2\x06\x1c\x5f\xf8\x00\xf0\xb5\x98\x07\x1c" },
  { key = "wf_rst",  ref = 0x0C5F36C0, pat = "\xb0\xb5\x00\xaf\x05\x46\xa2\xf0\x3b\xf2\x98\xb1" },
  { key = "fnt_new", ref = 0x0C85F6CC, pat = "\x2d\xe9\xf0\x43\x85\xb0\x04\xaf\x06\x46\x0d\x46" },
  { key = "fnt_mgr", ref = 0x0C86037C, pat = "\x03\x46\x80\xb5\x0a\x46\x04\x49\x00\xaf\x09\x68", lit_ofs = 0x18, lit_key = "fm_ram", lit_ref = 0x20103174 },
  { key = "qa_reg",  ref = 0x0C862898, pat = "\x80\xb5\x00\xaf\x61\xb1\x10\xb1\x0b\xf0\x90\xff" },
  { key = "qa_anc",  ref = 0x0C8FF444, pat = "\x00\xaf\x2c\x68\x0c\xb1\x20\x46\xb0\xbd\x10\x20", lit_ofs = 0x20, lit_key = "qa_ram", lit_ref = 0x2013CFE0 },
  { key = "act_fin", ref = 0x0CA6B9E8, pat = "\x2d\xe9\xf0\x41\x04\x46\x00\xaf\x9f\x48\x55\xf0" },
  { key = "act_nav", ref = 0x0CA6C358, pat = "\x2d\xe9\xf0\x47\x84\xb0\x05\x46\x02\xaf\x00\x28" },
  { key = "scr_on",  ref = 0x0CA7323C, pat = "\xb0\xb5\x82\xb0\x0f\x4b\x02\xaf\xd3\xf8\xbc\x31" },
  { key = "wf_del",  ref = 0x0CA95C68, pat = "\x80\xb5\x00\xaf\x18\xb1\x01\x21\xe6\xf7\xce\xff" },
  { key = "ntf_ins", ref = 0x0CA9A898, pat = "\x2d\xe9\xf0\x41\x82\xb0\x02\xaf\x00\x28\x6a\xd0" },
  { key = "obj_flg", ref = 0x0CAC00C0, pat = "\x5f\xf8\x00\xf0\xd9\x8b\x02\x1c\x5f\xf8\x00\xf0\x39\xe7\x04\x1c" },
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

  btn_lbl:set { text = "扫描中 0%" }
  out_label:set { text = "正在扫描 Canopus 路标...", text_color = C_TXT }

  local function finish(msg_err)
    if runner then runner:delete(); runner = nil end
    if f then f:close(); f = nil end
    btn_lbl:set { text = "重新扫描" }
    if msg_err then
      out_label:set { text = "异常:\n" .. tostring(msg_err), text_color = C_ERR }
      return
    end
    local lines = {
      "LVX:" .. dfmt(res.lvx_lbl, 0x0C588F30),
      "WFR:" .. dfmt(res.wf_rst,  0x0C5F36C0),
      "FNT:" .. dfmt(res.fnt_new, 0x0C85F6CC),
      "QAR:" .. dfmt(res.qa_reg,  0x0C862898),
      "QAA:" .. dfmt(res.qa_anc,  0x0C8FF444),
      "AFN:" .. dfmt(res.act_fin, 0x0CA6B9E8),
      "ANV:" .. dfmt(res.act_nav, 0x0CA6C358),
      "SCR:" .. dfmt(res.scr_on,  0x0CA7323C),
      "WFD:" .. dfmt(res.wf_del,  0x0CA95C68),
      "NTF:" .. dfmt(res.ntf_ins, 0x0CA9A898),
      "OBJ:" .. dfmt(res.obj_flg, 0x0CAC00C0),
      "FM$:" .. dfmt(res.fm_ram,  0x20103174),
      "QA$:" .. dfmt(res.qa_ram,  0x2013CFE0),
    }
    local hit = 0
    for _, sig in ipairs(SIGS) do if res[sig.key] then hit = hit + 1 end end
    lines[#lines + 1] = string.format("HIT:%d/%d", hit, #SIGS)
    local txt = table.concat(lines, "\n")
    out_label:set { text = txt, text_color = (hit >= 10) and C_OK or C_WARN }
    local sf = io.open("/data/p67_048_cscan.txt", "wb")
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
        if s then
          local need = sig.lit_ofs and (sig.lit_ofs + 4) or 0
          if s + need <= #buf then
            res[sig.key] = BASE + base_off + (s - 1)
            if sig.lit_ofs and sig.lit_key then
              res[sig.lit_key] = u32le(buf, s + sig.lit_ofs)
            end
          end
        end
      end
    end

    tail = (#data >= OVERLAP) and data:sub(#data - OVERLAP + 1) or data
    local pct = math.min(99, math.floor(total_read * 100 / 14000000))
    btn_lbl:set { text = string.format("扫描中 %d%%", pct) }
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
