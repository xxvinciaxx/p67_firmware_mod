-- p67 (小米手环 10 Pro) 3.101.048 一键心率广播 + 户外骑行表盘
-- 内置 2376B 原生 NuttX 模块 ridehr_048.ko（仅 RAM 加载，不改分区，零变砖风险）
local lvgl = require("lvgl")

local C_BG    = 0x0F1115
local C_CARD  = 0x1C2029
local C_GREEN = 0x16A34A
local C_BLUE  = 0x2563EB
local C_RED   = 0xDC2626
local C_TXT   = 0xF8FAFC
local C_DIM   = 0x94A3B8
local C_OK    = 0x4ADE80
local C_WARN  = 0xFACC15
local C_ERR   = 0xF87171
local FONT    = "MiSans-Regular"

local KO_PATH = "/data/ridehr_048.ko"
local DEV_PATH = "/dev/ridehr"
local KO_SIZE = 2396

local KO_HEX = "7f454c46010101000000000000000000010028000100000001020000000000002c0700000000000534000000000028000e000d0030b5194b194c1a7c"
  .. "abb0d2075ebf1a7c42f001021a74d4f8043e33b91a4614491448154da847c4f8040e104cd4f80c3e2bb915201149124b9847c4f80c0e002301aa1046"
  .. "19460133a42b02f8011bfad10c4b00220193012311468df808300a4b98472bb030bd00bf002e1120002011202d51560c1b0016006114a40c4d5e560c"
  .. "6952aa0c15001700ed52aa0c0020704730b40f4a1378abb90e490f4b0f4811f8014b1d78a54210d101338342f7d101230b4c1370a44630bc00234ff4"
  .. "db72094909486047002030bc70474ff0ff30fae7000000000c00000010080c0c19080c0c61ff1a0c180000000000000038b51446c1b122b10b78a3f1"
  .. "3002032a01d920460fe0094d697801f0ff020029f7d16b7014210648064b98470028f0d168704ff0ff3038bd0846fce700000000000000003500061c"
  .. "00207047002310b594b001aa114618460133202b02f8010bfad1002309aa10461c4601332c2b02f8014bfad10623019303f570230a9302238df82c30"
  .. "034b0c91d3f8e43603b1984714b010bd00b00e2008b5044b9847fff7d5ff0022024b5a7008bd00bfe18d29000000000038b5124d124b6c789847e4b2"
  .. "312c0cd1fff726ff002296210e480f4b9847044610b9fff7b9ff6c7038bd322c04d1fff717ff00236b70f7e7302c02d1074b9847f7e7332cf5d1fff7"
  .. "a7fff2e700000000e18d2900000000003500061cc15f560c46e700bffff7febf2f6465762f72696465687200332e3130312e30343800000000000000"
  .. "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000004743433a202831353a3132"
  .. "2e322e72656c312d31292031322e322e31203230323231323035004133000000616561626900012900000005382d4d2e4d41494e000611074d090312"
  .. "04140115011703180119011a011e0422012e010000000000000000000000000000000000000000000000000000000000030001000000000000000000"
  .. "000000000300030000000000000000000000000003000500000000000000000000000000030006000000000000000000000000000300070000000000"
  .. "00000000000000000300090000000000000000000000000003000a000100000000000000000000000400f1ff0e000000000000000000000000000100"
  .. "11000000010000008c00000002000100270000006800000000000000000001000e0000008c00000000000000000001002a0000008d00000004000000"
  .. "0200010036000000910000005c0000000200010027000000d000000000000000000001000e000000ec000000000000000000010045000000ed000000"
  .. "48000000020001002700000028010000000000000000010052000000a101000060000000020001000e0000003401000000000000000001005f000000"
  .. "3501000004000000020001006c000000390100004c00000002000100270000008001000000000000000001000e000000840100000000000000000100"
  .. "86000000850100001c00000002000100270000009801000000000000000001000e000000a0010000000000000000010027000000ec01000000000000"
  .. "000001000e0000000002000000000000000001000e000000040200000000000000000100950000000502000004000000020001002700000000000000"
  .. "0000000000000700270000000c0000000000000000000300a60000000c0000000900000001000300af000000180000003000000001000300bd000000"
  .. "00000000010000000100060027000000000000000000000000000600c600000001000000010000000100060027000000080200000000000000000300"
  .. "cd000000010200000200000012000100007269646568725f3034382e6300247400646f5f73746172745f68725f62726f616463617374002464007269"
  .. "646568725f6f70656e007269646568725f646f5f696e6974007269646568725f777269746500636d645f74696d65725f6362007269646568725f636c"
  .. "6f736500646f5f6c61756e63685f6f7574646f6f725f6379636c696e6700726964655f7374616765325f6362007269646568725f63746f725f696e69"
  .. "74006578706563742e3000675f7269646568725f666f707300675f696e6974656400675f62757379006d6f64756c655f696e697469616c697a650000"
  .. "d000000002040000d400000002020000e400000002020000e80000000202000028010000020400002c010000021300009c01000002040000ec010000"
  .. "02040000f401000002190000040200001e0e000018000000020d00001c00000002150000240000000211000000000000261f0000002e73796d746162"
  .. "002e737472746162002e7368737472746162002e72656c2e74657874002e72656c2e726f64617461002e64617461002e627373002e72656c2e696e69"
  .. "745f6172726179002e636f6d6d656e74002e41524d2e6174747269627574657300000000000000000000000000000000000000000000000000000000"
  .. "000000000000000000000000000000001f0000000100000006000000000000003400000008020000000000000000000004000000000000001b000000"
  .. "09000000400000000000000054060000500000000b000000010000000400000008000000290000000100000002000000080200003c02000048000000"
  .. "0000000000000000040000000000000025000000090000004000000000000000a4060000180000000b00000003000000040000000800000031000000"
  .. "010000000300000050020000840200000000000000000000000000000100000000000000370000000800000003000000500200008402000002000000"
  .. "00000000000000000100000000000000400000000e00000003000000540200008402000004000000000000000000000004000000040000003c000000"
  .. "090000004000000000000000bc060000080000000b0000000700000004000000080000004c0000000100000030000000000000008802000027000000"
  .. "0000000000000000010000000100000055000000030000700000000000000000af020000340000000000000000000000010000000000000001000000"
  .. "020000000000000000000000e4020000900200000c0000002800000004000000100000000900000003000000000000000000000074050000df000000"
  .. "0000000000000000010000000000000011000000030000000000000000000000c40600006500000000000000000000000100000000000000"

local SCR_W = lvgl.HOR_RES()
local SCR_H = lvgl.VER_RES()

local root = lvgl.Object(nil, {
  w = SCR_W, h = SCR_H,
  bg_opa = lvgl.OPA(100), bg_color = C_BG,
  border_width = 0, pad_all = 0,
})
root:clear_flag(lvgl.FLAG.SCROLLABLE)
root:add_flag(lvgl.FLAG.CLICKABLE)

-- 顶部时间卡片
local time_lbl = lvgl.Label(root, {
  text = "--:--",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 64),
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 28 },
})

local date_lbl = lvgl.Label(root, {
  text = "小米手环 10 Pro · 3.101.048",
  text_color = C_DIM,
  text_font = lvgl.Font(FONT, 18),
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 104 },
})

local status_card = lvgl.Object(root, {
  w = SCR_W - 28, h = 58,
  bg_opa = lvgl.OPA(100), bg_color = C_CARD,
  border_width = 1, border_color = 0x2D3545,
  radius = 14, pad_all = 8,
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 142 },
})
status_card:clear_flag(lvgl.FLAG.SCROLLABLE)

local status_lbl = lvgl.Label(status_card, {
  text = "就绪 · 点击下方一键开启",
  text_color = C_DIM,
  text_font = lvgl.Font(FONT, 17),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 0 },
})

local function set_status(msg, col)
  status_lbl:set { text = msg, text_color = col or C_TXT }
end

local function hex_to_bin(h)
  return (h:gsub("..", function(cc)
    return string.char(tonumber(cc, 16))
  end))
end

local function file_size(path)
  local f = io.open(path, "rb")
  if not f then return -1 end
  local sz = f:seek("end") or -1
  f:close()
  return sz
end

local function ensure_module()
  -- 1. 已加载则直接返回
  local df = io.open(DEV_PATH, "wb")
  if df then df:close(); return true end

  -- 2. 解包内置 ridehr_048.ko 到 /data/ridehr_048.ko
  if true then
    local wf, err = io.open(KO_PATH, "wb")
    if not wf then return false, "写入模块失败:" .. tostring(err) end
    wf:write(hex_to_bin(KO_HEX))
    wf:close()
  end

  -- 3. 加载模块（仅驻留内存，重启自动清除）
  if type(os) ~= "table" or type(os.execute) ~= "function" then
    return false, "无 os.execute 权限"
  end
  os.execute("insmod " .. KO_PATH .. " ridehr > /data/ridehr_ins.log")

  local df2 = io.open(DEV_PATH, "wb")
  if df2 then df2:close(); return true end
  local lf = io.open("/data/ridehr_ins.log", "rb")
  local ltxt = lf and lf:read(64) or ""
  if lf then lf:close() end
  ltxt = ltxt:gsub("[\r\n]+", " ")
  return false, "insmod失败:" .. (ltxt ~= "" and ltxt or "无日志")
end

local function send_cmd(cmd, ok_msg)
  local ok, err = ensure_module()
  if not ok then
    set_status(err, C_ERR)
    return
  end
  local f, ferr = io.open(DEV_PATH, "wb")
  if not f then
    set_status("打开设备失败:" .. tostring(ferr), C_ERR)
    return
  end
  f:write(cmd)
  f:close()
  set_status(ok_msg, C_OK)
end

-- 主按钮：一键开启心率广播 + 户外骑行
local btn_main = lvgl.Object(root, {
  w = SCR_W - 28, h = 112,
  bg_opa = lvgl.OPA(100), bg_color = C_GREEN,
  border_width = 0, radius = 24, pad_all = 0,
  align = { type = lvgl.ALIGN.TOP_MID, x_ofs = 0, y_ofs = 220 },
})
btn_main:clear_flag(lvgl.FLAG.SCROLLABLE)
btn_main:add_flag(lvgl.FLAG.CLICKABLE)

lvgl.Label(btn_main, {
  text = "一键骑行 + 心率广播",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 24),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = -12 },
})
lvgl.Label(btn_main, {
  text = "自动开启 BLE 广播并启动户外骑行",
  text_color = 0xDCFCE7,
  text_font = lvgl.Font(FONT, 15),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 20 },
})

btn_main:onClicked(function()
  set_status("正在开启广播并启动骑行...", C_WARN)
  local ok, err = pcall(send_cmd, "1", "已开启广播 + 启动户外骑行")
  if not ok then set_status("异常:" .. tostring(err), C_ERR) end
end)

-- 底部双副按钮：仅开广播 / 关闭广播
local half_w = math.floor((SCR_W - 40) / 2)

local btn_on = lvgl.Object(root, {
  w = half_w, h = 76,
  bg_opa = lvgl.OPA(100), bg_color = C_BLUE,
  border_width = 0, radius = 20, pad_all = 0,
  align = { type = lvgl.ALIGN.BOTTOM_LEFT, x_ofs = 14, y_ofs = -36 },
})
btn_on:clear_flag(lvgl.FLAG.SCROLLABLE)
btn_on:add_flag(lvgl.FLAG.CLICKABLE)
lvgl.Label(btn_on, {
  text = "仅开广播",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 20),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 0 },
})
btn_on:onClicked(function()
  local ok, err = pcall(send_cmd, "2", "已开启 BLE 心率广播")
  if not ok then set_status("异常:" .. tostring(err), C_ERR) end
end)

local btn_off = lvgl.Object(root, {
  w = half_w, h = 76,
  bg_opa = lvgl.OPA(100), bg_color = C_RED,
  border_width = 0, radius = 20, pad_all = 0,
  align = { type = lvgl.ALIGN.BOTTOM_RIGHT, x_ofs = -14, y_ofs = -36 },
})
btn_off:clear_flag(lvgl.FLAG.SCROLLABLE)
btn_off:add_flag(lvgl.FLAG.CLICKABLE)
lvgl.Label(btn_off, {
  text = "关闭广播",
  text_color = C_TXT,
  text_font = lvgl.Font(FONT, 20),
  align = { type = lvgl.ALIGN.CENTER, x_ofs = 0, y_ofs = 0 },
})
btn_off:onClicked(function()
  local ok, err = pcall(send_cmd, "0", "已关闭 BLE 心率广播")
  if not ok then set_status("异常:" .. tostring(err), C_ERR) end
end)

-- 时钟刷新定时器
local function update_clock()
  if type(os) == "table" and type(os.date) == "function" then
    local ok, t = pcall(os.date, "*t")
    if ok and type(t) == "table" then
      time_lbl:set { text = string.format("%02d:%02d", t.hour or 0, t.min or 0) }
      local wdays = {"周日","周一","周二","周三","周四","周五","周六"}
      local wd = wdays[t.wday or 1] or ""
      date_lbl:set { text = string.format("%02d月%02d日 %s", t.month or 1, t.day or 1, wd) }
    end
  end
end
update_clock()
local clk = lvgl.Timer {
  period = 1000, repeat_count = -1, paused = false,
  cb = function() pcall(update_clock) end,
}
