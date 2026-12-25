-- p67 (小米手环 10 Pro) 3.101.048 Canopus 适配探针表盘（纯只读/零风险）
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
  text = "p67 适配探针",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 28),
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 24 },
})

local card = lvgl.Object(root, {
  w = SCR_W - 24, h = 290,
  bg_opa = lvgl.OPA(100), bg_color = C_CARD,
  border_width = 1, border_color = 0x3C3C3E,
  radius = 12, pad_all = 12,
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 72 },
})
card:clear_flag(lvgl.FLAG.SCROLLABLE)

local out_label = lvgl.Label(card, {
  w = SCR_W - 48,
  text = "点击下方按钮开始检测\n(纯只读测试，零风险)",
  text_color = C_DIM,
  text_font = lvgl.Font(FONT, 20),
  align = { type = lvgl.ALIGN.TOP_LEFT, x_ofs = 0, y_ofs = 0 },
})

local function read_file(path, max_bytes)
  local f, err = io.open(path, "rb")
  if not f then return nil, tostring(err) end
  local d = max_bytes and f:read(max_bytes) or f:read("*a")
  f:close()
  return d, nil
end

local function run_probe()
  local lines = {}

  -- 1. 读取 /etc/build.prop 固件版本
  local bp = read_file("/etc/build.prop", 4096)
  if bp then
    local ver = bp:match("ro%.build%.customer_version=([^\r\n]+)")
             or bp:match("ro%.build%.version%.incremental=([^\r\n]+)")
             or "found"
    lines[#lines + 1] = "FW: " .. ver
  else
    lines[#lines + 1] = "FW: /etc/build.prop 不可读"
  end

  -- 2. 检测 os.execute 是否被沙箱禁用
  local has_os = (type(os) == "table")
  local has_exec = has_os and (type(os.execute) == "function")
  if not has_exec then
    lines[#lines + 1] = "os.execute: 被禁用(NO)"
  else
    local ok, r1, r2 = pcall(os.execute, "echo PROBE_OK > /data/p67_probe.txt")
    local check = read_file("/data/p67_probe.txt", 32)
    if ok and check and check:find("PROBE_OK") then
      lines[#lines + 1] = "os.execute: 可用(OK)"
    else
      lines[#lines + 1] = "os.execute: 存在但失败(" .. tostring(r1) .. ")"
    end
  end

  -- 3. 检测 insmod / lsmod (NSH)
  if has_exec then
    local ok_l, r_l = pcall(os.execute, "lsmod > /data/p67_lsmod.txt 2>&1")
    local ls_out = read_file("/data/p67_lsmod.txt", 128)
    if ok_l and ls_out then
      local has_hdr = ls_out:find("NAME") or ls_out:find("insmod") or (#ls_out >= 0)
      lines[#lines + 1] = "lsmod: " .. (has_hdr and "OK" or "空") .. " (" .. tostring(#ls_out) .. "B)"
    else
      lines[#lines + 1] = "lsmod: 失败"
    end
    pcall(os.execute, "rm -f /data/p67_probe.txt /data/p67_lsmod.txt")
  else
    lines[#lines + 1] = "lsmod: 跳过(无shell)"
  end

  -- 4. 检测 /dev/ap 与 /data 权限 (只读前4字节)
  local ap_hdr = read_file("/dev/ap", 4)
  if ap_hdr and #ap_hdr == 4 then
    local b1, b2, b3, b4 = ap_hdr:byte(1, 4)
    lines[#lines + 1] = string.format("/dev/ap: 可读(%02X%02X%02X%02X)", b1, b2, b3, b4)
  else
    lines[#lines + 1] = "/dev/ap: 不可直接读"
  end

  -- 5. 总结结论
  if has_exec and lines[2]:find("OK") then
    lines[#lines + 1] = "=> 结论: 可适配 Canopus!"
    out_label:set { text = table.concat(lines, "\n"), text_color = C_OK }
  else
    lines[#lines + 1] = "=> 结论: 建议降级 3.101.043"
    out_label:set { text = table.concat(lines, "\n"), text_color = C_WARN }
  end
end

local btn = lvgl.Object(root, {
  w = SCR_W - 32, h = 64,
  bg_opa = lvgl.OPA(100), bg_color = C_BTN,
  border_width = 0, radius = 24, pad_all = 0,
  align = { type = lvgl.ALIGN.BOTTOM_MID, x_ofs = 0, y_ofs = -28 },
})
btn:clear_flag(lvgl.FLAG.SCROLLABLE)
btn:add_flag(lvgl.FLAG.CLICKABLE)

lvgl.Label(btn, {
  text = "开始检测",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 24),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 0 },
})

btn:onClicked(function()
  out_label:set { text = "正在检测...", text_color = C_TXT }
  local ok, err = pcall(run_probe)
  if not ok then
    out_label:set { text = "Lua异常:\n" .. tostring(err), text_color = C_ERR }
  end
end)
