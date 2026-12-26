-- Run only the pinned installer's property reader and profile selector on host Lua.
local file = assert(io.open(arg[1], "rb"))
local source = file:read("*a")
file:close()
local selector = assert(source:match("(local function read_identity.-)\nfunction M%.recover%("))
local profiles = assert(source:match("(local PROFILES = {.-\n})\nlocal native_loader"))
local props, opens, closes
local function open(path, mode)
    assert(path == "/etc/build.prop" and mode == "rb")
    opens = opens + 1
    return {
        read = function(_, n) return props:sub(1, n) end,
        close = function() closes = closes + 1 return true end,
    }
end
local env = {M={}, io={open=open}, type=type, pcall=pcall}
local chunk = selector .. profiles .. "\nreturn read_identity, M.select_profile, PROFILES"
local read_identity, select_profile, list = assert(load(chunk, "band11-identity", "t", env))()
local function check(text, expected)
    props, opens, closes = text, 0, 0
    local found, err = select_profile(list)
    assert(opens == 1 and closes == 1)
    assert(found == expected, err or "unexpected profile")
    return err
end

local count = 0
for _ in pairs(list) do count = count + 1 end
assert(count == 6)
for i = 3, #arg, 4 do
    local version, build, id, hash = arg[i], arg[i+1], arg[i+2], arg[i+3]
    local target = assert(list[version])
    assert(target.target_id == id and target.firmware_sha256 == hash)
    assert(target.firmware_version == version and target.firmware_build == build)
    local good = "ro.build.version=" .. version .. "\nro.build.id=" .. build
    check(good, target)
    assert(check(good .. "-other") == "Firmware identity mismatch")
    assert(check(good .. "\nro.build.id=" .. build) == "Firmware identity unreadable or unsupported")
end
-- The upstream error combines parse failure with unsupported versions. Distinguish them.
props, opens, closes = arg[2], 0, 0
local identity = assert(read_identity("/etc/build.prop"))
assert(identity["ro.build.version"] == "4.103.060" and not list[identity["ro.build.version"]])
assert(identity["ro.build.id"] == "CONBINE_LTALM078_T4.103.060")
assert(check(arg[2]) == "Firmware identity unreadable or unsupported")
print("Band 11 selector: 6 exact matches, 12 invalid identities rejected, p67cn .060 parsed but unsupported")
