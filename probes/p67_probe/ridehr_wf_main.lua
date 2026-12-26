-- p67 (小米手环 10 Pro) 一键户外骑行 + 心率广播表盘
-- 配合 Canopus 模块 ridehr v1.3.0 (/dev/ridehr) 使用
local lvgl = require("lvgl")

local C_BG       = 0x000000
local C_CARD     = 0x18181B
local C_BORDER   = 0x323236
local C_RIDE     = 0x16A34A
local C_RIDE_BD  = 0x22C55E
local C_BLUE_BG  = 0x172554
local C_BLUE_BD  = 0x3B82F6
local C_RED_BG   = 0x3B1219
local C_RED_BD   = 0xEF4444
local C_TXT      = 0xFFFFFF
local C_SUB      = 0xA1A1AA
local C_MINT     = 0xDCFCE7
local C_OK       = 0x30D158
local C_WARN     = 0xFF9F0A
local C_ERR      = 0xFF453A
local FONT       = "MiSans-Regular"

local SCR_W = lvgl.HOR_RES()
local SCR_H = lvgl.VER_RES()
local WEEK_CN = { "周日", "周一", "周二", "周三", "周四", "周五", "周六" }

-- 根容器（纯黑 AMOLED 省电底色）
local root = lvgl.Object(nil, {
  w = SCR_W, h = SCR_H,
  bg_opa = lvgl.OPA(100), bg_color = C_BG,
  border_width = 0, pad_all = 0,
})
root:clear_flag(lvgl.FLAG.SCROLLABLE)
root:add_flag(lvgl.FLAG.CLICKABLE)

-- 顶部状态胶囊
local pill = lvgl.Object(root, {
  w = 248, h = 30,
  bg_opa = lvgl.OPA(100), bg_color = C_CARD,
  border_width = 1, border_color = C_BORDER,
  radius = 15, pad_all = 0,
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 14 },
})
pill:clear_flag(lvgl.FLAG.SCROLLABLE)

local status_lbl = lvgl.Label(pill, {
  text = "检测 Canopus 中...",
  text_color = C_SUB,
  text_font = lvgl.Font(FONT, 15),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 0 },
})

-- 大号时间显示
local time_lbl = lvgl.Label(root, {
  text = "--:--",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 82),
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 52 },
})

-- 日期 + 星期 + 秒
local date_lbl = lvgl.Label(root, {
  text = "--月--日  周-",
  text_color = C_SUB,
  text_font = lvgl.Font(FONT, 20),
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 148 },
})

-- 主按钮：一键户外骑行 + 心率广播
local btn_ride = lvgl.Object(root, {
  w = SCR_W - 28, h = 112,
  bg_opa = lvgl.OPA(100), bg_color = C_RIDE,
  border_width = 2, border_color = C_RIDE_BD,
  radius = 26, pad_all = 0,
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 192 },
})
btn_ride:clear_flag(lvgl.FLAG.SCROLLABLE)
btn_ride:add_flag(lvgl.FLAG.CLICKABLE)

local ride_title = lvgl.Label(btn_ride, {
  text = "一键户外骑行",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 30),
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 22 },
})

local ride_sub = lvgl.Label(btn_ride, {
  text = "自动开启 BLE 心率广播",
  text_color = C_MINT,
  text_font = lvgl.Font(FONT, 17),
  align = { type = lvgl.ALIGN.BOTTOM_MID, x_ofs = 0, y_ofs = -20 },
})

-- 第二排左按钮：仅开广播
local half_w = math.floor((SCR_W - 40) / 2)
local btn_on = lvgl.Object(root, {
  w = half_w, h = 64,
  bg_opa = lvgl.OPA(100), bg_color = C_BLUE_BG,
  border_width = 1, border_color = C_BLUE_BD,
  radius = 20, pad_all = 0,
  align = { type = lvgl.ALIGN.TOP_LEFT, x_ofs = 14, y_ofs = 320 },
})
btn_on:clear_flag(lvgl.FLAG.SCROLLABLE)
btn_on:add_flag(lvgl.FLAG.CLICKABLE)

lvgl.Label(btn_on, {
  text = "仅开广播",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 20),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 0 },
})

-- 第二排右按钮：关闭广播
local btn_off = lvgl.Object(root, {
  w = half_w, h = 64,
  bg_opa = lvgl.OPA(100), bg_color = C_RED_BG,
  border_width = 1, border_color = C_RED_BD,
  radius = 20, pad_all = 0,
  align = { type = lvgl.ALIGN.TOP_RIGHT, x_ofs = -14, y_ofs = 320 },
})
btn_off:clear_flag(lvgl.FLAG.SCROLLABLE)
btn_off:add_flag(lvgl.FLAG.CLICKABLE)

lvgl.Label(btn_off, {
  text = "关闭广播",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 20),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 0 },
})

-- 第三排按钮：心率广播 + 运动列表
local btn_list = lvgl.Object(root, {
  w = SCR_W - 28, h = 54,
  bg_opa = lvgl.OPA(100), bg_color = C_CARD,
  border_width = 1, border_color = C_BORDER,
  radius = 18, pad_all = 0,
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 400 },
})
btn_list:clear_flag(lvgl.FLAG.SCROLLABLE)
btn_list:add_flag(lvgl.FLAG.CLICKABLE)

lvgl.Label(btn_list, {
  text = "心率广播 + 运动列表",
  text_color = C_SUB,
  text_font = lvgl.Font(FONT, 19),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 0 },
})

-- ---- /dev/ridehr 通信逻辑 ----
local DEV_PATH = "/dev/ridehr"
local toast_until = 0
local last_trigger = nil
local tick_count = 0

local function now_sec()
  local ok, t = pcall(os.time)
  return (ok and type(t) == "number") and t or 0
end

local function show_toast(msg, color, duration)
  status_lbl:set { text = msg, text_color = color }
  toast_until = now_sec() + (duration or 3)
end

local function check_ready()
  local f = io.open(DEV_PATH, "wb")
  if f then
    f:close()
    return true
  end
  return false
end

local function refresh_status()
  if now_sec() < toast_until then return end
  if check_ready() then
    status_lbl:set { text = "● ridehr 已就绪", text_color = C_OK }
  else
    status_lbl:set { text = "● 未就绪(请启用Canopus)", text_color = C_WARN }
  end
end

local function send_cmd(cmd, ok_msg)
  local now = now_sec()
  if cmd == "1" or cmd == "4" then
    if last_trigger and now >= last_trigger and now - last_trigger < 2 then
      return
    end
  end

  local f, err = io.open(DEV_PATH, "wb")
  if not f then
    show_toast("请先激活 Canopus/ridehr", C_ERR, 4)
    return
  end
  -- Lua I/O can return nil plus an error without throwing. Always close once.
  local ok, sent = pcall(function()
    return f:write(cmd) and f:flush()
  end)
  local closed, result = pcall(function() return f:close() end)
  if ok and sent and closed and result then
    if (cmd == "1" or cmd == "4") and now > 0 then last_trigger = now end
    if cmd == "0" then last_trigger = nil end
    show_toast(ok_msg, C_OK, 3)
  else
    show_toast("指令失败，请检查状态", C_ERR, 3)
  end
end

local function update_clock()
  local ok, dt = pcall(os.date, "*t")
  if ok and type(dt) == "table" then
    time_lbl:set { text = string.format("%02d:%02d", dt.hour or 0, dt.min or 0) }
    local wk = WEEK_CN[dt.wday or 1] or ""
    date_lbl:set {
      text = string.format("%d月%d日  %s  %02d", dt.month or 1, dt.day or 1, wk, dt.sec or 0),
    }
  end
  tick_count = tick_count + 1
  if tick_count == 1 or (tick_count % 5) == 0 then
    refresh_status()
  end
end

-- 绑定按钮事件
btn_ride:onClicked(function()
  pcall(send_cmd, "1", "✓ 已提交骑行请求")
end)

btn_on:onClicked(function()
  pcall(send_cmd, "2", "✓ 已请求开启心率广播")
end)

btn_off:onClicked(function()
  pcall(send_cmd, "0", "✓ 已请求关闭心率广播")
end)

btn_list:onClicked(function()
  pcall(send_cmd, "4", "✓ 已请求打开运动列表")
end)

-- 立即刷新一次并启动 1 秒时钟定时器
pcall(update_clock)

local clk_timer = lvgl.Timer {
  period = 1000,
  repeat_count = -1,
  paused = true,
  cb = function()
    pcall(update_clock)
  end,
}
if clk_timer then
  clk_timer:resume()
end
