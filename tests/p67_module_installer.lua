-- Run a pinned module installer's unmodified startup in a host-only sandbox.
-- The only readable file is the supplied build.prop. There is no Supervisor.
local source = assert(io.read("*a"))
local endpoint, matched, p67, version, key = arg[1], arg[2], arg[3], arg[4], arg[5]

local function check(properties, rejected_version)
    local status, tick
    local reads, closes, opens, violations = 0, 0, 0, 0
    local function forbidden()
        violations = violations + 1
        error("unexpected operation")
    end
    local function open(path, flags)
        if flags ~= "rb" then return forbidden() end
        if path == "/etc/build.prop" then
            return {
                read = function(_, mode)
                    if mode ~= "*a" then return forbidden() end
                    reads = reads + 1
                    return properties
                end,
                close = function() closes = closes + 1; return true end
            }
        end
        if path ~= endpoint then return forbidden() end
        opens = opens + 1
        return nil, "missing", 2
    end
    local function noop() end
    local lv = {
        FLAG = {}, ALIGN = {}, EVENT = {}, Font = noop, OPA = noop,
        HOR_RES = function() return 336 end, VER_RES = function() return 480 end,
        Object = function() return {clear_flag = noop} end,
        Label = function()
            return {set = function(_, props) status = props.text end}
        end,
        Timer = function(opts)
            return {
                resume = function() tick = opts.cb end,
                delete = function() tick = nil end
            }
        end
    }
    local env = {
        io = {open = open}, os = {}, coroutine = coroutine, error = error,
        pcall = pcall, type = type, tostring = tostring,
        require = function(name)
            if name ~= "lvgl" then return forbidden() end
            return lv
        end
    }
    assert(load(source, "module-installer", "t", env))()
    if rejected_version then
        assert(not tick and opens == 0)
        assert(status == "安装失败\n不支持的固件：" .. rejected_version, status)
    else
        assert(tick and opens == 0)
        tick()
        assert(not tick and opens == 1)
        assert(status:find("安装失败", 1, true) and status:find("Canopus 框架安装表盘", 1, true), status)
    end
    assert(reads == 1 and closes == 1 and violations == 0)
end

check(p67, "4.103.060")
-- Keep the supported version constant to check the family-specific build key.
local altered, count = matched:gsub(key:gsub("%.", "%%.") .. "=", key .. "=wrong-")
assert(count == 1)
check(altered, version)
check(matched)
