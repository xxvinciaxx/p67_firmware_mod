-- Exercise only the pinned Band 10 Pro installer's startup checks. No host
-- files, commands, device handles or install callbacks reach the Lua chunk.
local input, props, version = arg[1], arg[2], arg[3]
local file = assert(io.open(input, "rb"))
local source = file:read("*a")
file:close()
local prefix = assert(source:match("^(.-)\nlocal expected_fp = module_supported"))
local startup = prefix .. "\nreturn firmware_version, module_supported"
local output = "/data/canopus-installer-firmware-version.tmp"
local query = "getprop 'ro.build.version' > '"..output.."'"
local asset = "fixture/canopus_supervisor-xiaomi-band-10-pro-" .. version .. ".bin"

local function check(mode)
    local logged
    local commands, properties, lookups, violations = 0, 0, 0, 0
    local function forbidden()
        violations = violations + 1
        error("unexpected operation")
    end
    local function text(data)
        return {read=function(_, kind)
            if kind~="*a" then forbidden() end
            return data
        end, close=function() return true end}
    end
    local function open(path, flags)
        if flags~="r" and flags~="rb" then forbidden() end
        if path=="/etc/build.prop" then
            properties = properties + 1
            return text(props)
        end
        if path==output and commands==1 then return text(version.."\n") end
        if path==asset then lookups = lookups + 1
        elseif path~="/data/canopus/lang" and path~="/data/persist.db"
            and path~="/nv/app_nv.prop" and path~="/misc/factory.prop" then forbidden() end
        return nil, "missing", 2
    end
    local shell = {}
    if mode=="no-os" then shell=nil end
    if mode=="nonfunction" then shell.execute=false end
    if mode=="version-only" then
        -- Counterfactual control: the version query succeeds, but the bundled
        -- Supervisor has the same lookup failure as the Files face resources.
        function shell.execute(command)
            if command~=query then forbidden() end
            commands = commands+1
            return true
        end
    end
    local env = {SCRIPT_PATH="fixture/", io={open=open}, os=shell, type=type,
        pcall=pcall, select=select, ipairs=ipairs, pairs=pairs, tostring=tostring,
        string={format=string.format}, collectgarbage=function() end,
        print=function(line) logged=line end,
        require=function(name) if name~="lvgl" then forbidden() end return {} end}
    local chunk = assert(load(startup, "band10-pro-startup", "t", env))
    local ok, detected, supported = pcall(chunk)
    assert(properties==1 and violations==0, mode)
    assert(logged=="[canopus-installer-prod] exec: "..query, mode)
    if mode=="version-only" then
        assert(ok and detected==version and supported==false, tostring(detected))
        assert(commands==1 and lookups==1)
    else
        local expected = mode=="no-os" and "os" or "execute"
        assert(not ok and detected:find("'"..expected.."'",1,true), tostring(detected))
        assert(commands==0 and lookups==0)
    end
end
check("no-os")
check("no-execute")
check("nonfunction")
check("version-only")
print("Band 10 Pro startup: NO EXEC stopped version detection, mocked version alone failed resource lookup")
