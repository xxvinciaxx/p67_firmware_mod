-- p67 (小米手环 10 Pro) 3.101.048 片上只读符号扫描表盘（零风险）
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
  text = "p67 048 符号扫描",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 24),
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 14 },
})

local card = lvgl.Object(root, {
  w = SCR_W - 16, h = 344,
  bg_opa = lvgl.OPA(100), bg_color = C_CARD,
  border_width = 1, border_color = 0x3C3C3E,
  radius = 12, pad_all = 8,
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 48 },
})
card:add_flag(lvgl.FLAG.SCROLLABLE)

local out_label = lvgl.Label(card, {
  w = SCR_W - 34,
  text = "点击下方按钮扫描 /dev/ap\n(只读分块扫描，约2-4秒，零风险)",
  text_color = C_DIM,
  text_font = lvgl.Font(FONT, 15),
  align = { type = lvgl.ALIGN.TOP_LEFT, x_ofs = 0, y_ofs = 0 },
})

local btn = lvgl.Object(root, {
  w = SCR_W - 32, h = 54,
  bg_opa = lvgl.OPA(100), bg_color = C_BTN,
  border_width = 0, radius = 22, pad_all = 0,
  align = { type = lvgl.ALIGN.BOTTOM_MID, x_ofs = 0, y_ofs = -16 },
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
local MAX_SCAN = 14500000 -- ~14.5MB upper bound for 3.101.x ap partition
local CHUNK = 262144      -- 256KB per timer tick (safe for rtc_watchdog)
local OVERLAP = 512

local function u32le(s, pos)
  if not s or pos + 3 > #s then return nil end
  local b1, b2, b3, b4 = s:byte(pos, pos + 3)
  return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
end

local function hex8(v)
  if not v then return "MISS" end
  return string.format("%08X", math.floor(v))
end

-- 12-byte shift-resilient Thumb-2 signatures (no branch offsets or RAM ptrs)
local SIGS = {
  { key = "wf_sport", pat = "\x2d\xe9\xf0\x41\x9a\xb0\x84\x68\x02\xaf\x00\x2c", lit_ofs = 0x10C, lit_key = "wf_rtr" },
  { key = "stop_hr",  pat = "\xf0\xb5\xad\xb0\x3f\x4c\x02\xaf\x23\x7d\xda\x07", lit_ofs = 0x104, lit_key = "hr_ctx" },
  { key = "keep_cn",  pat = "\xb0\xb5\x04\x46\xac\xb0\x47\x4b\x47\x4a\x06\x20" },
  { key = "sp_end",   pat = "\x19\x4b\x1b\x7d\xdb\x07\x00\xd4\x70\x47\x80\xb5" },
  { key = "evt_sub",  pat = "\x2d\xe9\xf0\x4f\x83\xb0\x2f\x4e\x05\x46\xd6\xf8" },
  { key = "hrs_reg",  pat = "\x90\xb5\x00\x24\x84\x46\x4f\xf0\x01\x0e\x87\xb0" },
  { key = "hrs_ipc",  pat = "\xc8\xb1\x4f\xf0\x01\x0c\x90\xb5\x00\x24\x87\xb0" },
  { key = "app_lkp",  pat = "\x80\xb4\x0c\x4b\x00\xaf\x19\x68\x4b\x68\x99\x42" },
  { key = "lv_tnew",  pat = "\x2d\xe9\xf0\x41\x06\x46\x00\xaf\x14\x48\x88\x46", is_psram = true },
  { key = "lv_tdel",  pat = "\x2a\x28\xf8\xb5\x06\x46\x0c\x46\x69\xd8\x07\x29", is_sram1 = true },
  { key = "reg_drv",  pat = "\x2d\xe9\xf0\x41\x04\x46\x15\x46\x82\xb0\x00\xaf\x88\x46\x1e\x46",
    extra_ofs = 20, extra_pat = "\x20\x46\x29\x46\x3a\x1d" },
}
local LIT_IPC = "\x15\x00\x17\x00" -- 0x00170015 (hrs_start_adv_to_bt IPC ID)

local runner = nil

local function start_scan()
  if runner then return end
  local f, err = io.open("/dev/ap", "rb")
  if not f then
    out_label:set { text = "打开 /dev/ap 失败:\n" .. tostring(err), text_color = C_ERR }
    return
  end

  local res = {}
  local ipc_hits = {}
  local psram_src, sram1_src = nil, nil
  local tail = ""
  local total_read = 0
  local done_first = false

  btn_lbl:set { text = "扫描中 0%" }
  out_label:set { text = "正在只读扫描 /dev/ap ...", text_color = C_TXT }

  local function finish(msg_err)
    if runner then runner:delete(); runner = nil end
    if f then f:close(); f = nil end
    btn_lbl:set { text = "重新扫描" }
    if msg_err then
      out_label:set { text = "扫描异常:\n" .. tostring(msg_err), text_color = C_ERR }
      return
    end

    -- Convert PSRAM/SRAM file offsets to execution addresses
    local tnew_exec, tdel_exec = nil, nil
    if res.lv_tnew and psram_src then
      tnew_exec = 0x1C000000 + (res.lv_tnew - (psram_src - 0x2C0C0000))
    end
    if res.lv_tdel and sram1_src then
      tdel_exec = 0x002765C0 + (res.lv_tdel - (sram1_src - 0x2C0C0000))
    end

    local lines = {
      string.format("VER:%s PSR:%s", res.ver or "?", hex8(psram_src)),
      string.format("WFS:%s RTR:%s", hex8(res.wf_sport), hex8(res.wf_rtr)),
      string.format("STP:%s CTX:%s", hex8(res.stop_hr), hex8(res.hr_ctx)),
      string.format("KCN:%s END:%s", hex8(res.keep_cn), hex8(res.sp_end)),
      string.format("SUB:%s REG:%s", hex8(res.evt_sub), hex8(res.hrs_reg)),
      string.format("IPC:%s DRV:%s", hex8(res.hrs_ipc), hex8(res.reg_drv)),
      string.format("TNW:%s TDL:%s", hex8(tnew_exec or res.lv_tnew), hex8(tdel_exec or res.lv_tdel)),
      string.format("APP:%s SR1:%s", hex8(res.app_lkp), hex8(sram1_src)),
    }
    if #ipc_hits > 0 then
      local s = "L17:"
      for i = 1, math.min(3, #ipc_hits) do
        s = s .. string.format("%07X ", ipc_hits[i])
      end
      lines[#lines + 1] = s
    end

    local ok_cnt = 0
    for _, k in ipairs({"wf_sport","stop_hr","keep_cn","sp_end","evt_sub","hrs_reg","hrs_ipc","reg_drv","lv_tnew"}) do
      if res[k] then ok_cnt = ok_cnt + 1 end
    end
    lines[#lines + 1] = string.format("HIT:%d/9 MB:%.1f", ok_cnt, total_read / 1048576)

    local txt = table.concat(lines, "\n")
    out_label:set { text = txt, text_color = (ok_cnt >= 8) and C_OK or C_WARN }

    -- Save backup to /data/p67_048_scan.txt
    local sf = io.open("/data/p67_048_scan.txt", "wb")
    if sf then sf:write(txt .. "\n"); sf:close() end
  end

  local function step()
    local data = f:read(CHUNK)
    if not data or #data == 0 or total_read >= MAX_SCAN then
      finish(nil)
      return
    end

    if not done_first then
      done_first = true
      -- Extract FW version at 0x810
      if #data > 0x840 then
        local v = data:sub(0x811, 0x830):match("^([%w%._%-]+)")
        res.ver = v or "?"
      end
      -- Extract PSRAM & SRAM1 startup flash sources in first 4KB
      local hdr = data:sub(1, 4096)
      local p_psr = hdr:find("\x00\x00\x00\x3c", 1, true)
      if p_psr and p_psr > 4 then psram_src = u32le(hdr, p_psr - 4) end
      local p_sr1 = hdr:find("\xc0\x65\x07\x20", 1, true)
      if p_sr1 and p_sr1 > 4 then sram1_src = u32le(hdr, p_sr1 - 4) end
    end

    local base_off = total_read - #tail
    local buf = tail .. data
    total_read = total_read + #data

    for _, sig in ipairs(SIGS) do
      if not res[sig.key] then
        local pos = 1
        while true do
          local s = buf:find(sig.pat, pos, true)
          if not s then break end
          local matched = true
          local need = math.max(sig.lit_ofs and (sig.lit_ofs + 4) or 0, sig.extra_ofs and (sig.extra_ofs + #sig.extra_pat) or 0)
          if s + need > #buf then matched = false end
          if matched and sig.extra_pat then
            local ep = s + sig.extra_ofs
            if buf:sub(ep, ep + #sig.extra_pat - 1) ~= sig.extra_pat then
              matched = false
            end
          end
          if matched then
            local file_off = base_off + (s - 1)
            if sig.is_psram or sig.is_sram1 then
              res[sig.key] = file_off
            else
              res[sig.key] = BASE + file_off
            end
            if sig.lit_ofs and sig.lit_key then
              local lp = s + sig.lit_ofs
              if lp + 3 <= #buf then
                res[sig.lit_key] = u32le(buf, lp)
              end
            end
            break
          end
          pos = s + 1
        end
      end
    end

    -- Track 0x00170015 literal pool occurrences (max 4)
    if #ipc_hits < 4 then
      local pos = 1
      while #ipc_hits < 4 do
        local s = buf:find(LIT_IPC, pos, true)
        if not s then break end
        local foff = base_off + (s - 1)
        if (foff % 4) == 0 then
          local addr = BASE + foff
          if #ipc_hits == 0 or ipc_hits[#ipc_hits] ~= addr then
            ipc_hits[#ipc_hits + 1] = addr
          end
        end
        pos = s + 4
      end
    end

    if #data >= OVERLAP then
      tail = data:sub(#data - OVERLAP + 1)
    else
      tail = data
    end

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
  if not runner then
    f:close()
    out_label:set { text = "Timer 创建失败", text_color = C_ERR }
    return
  end
  runner:resume()
end

btn:onClicked(function()
  local ok, err = pcall(start_scan)
  if not ok then
    out_label:set { text = "异常:\n" .. tostring(err), text_color = C_ERR }
  end
end)
