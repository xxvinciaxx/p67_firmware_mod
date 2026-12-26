-- Check the actual packaged script against a fixed public module list.
local source, reference = arg[1], arg[2]
local names = {"lvgl", "string", "cjson", "lfs", "lsyslog", "luv"}
local count, violations = 0, 0
local function forbidden()
    violations = violations + 1
    error("unexpected access")
end
local function check(pre, loaded, expected, cached)
    local imports, labels = 0, {}
    local lv = {HOR_RES=function() return 336 end, VER_RES=function() return 480 end,
        OPA=function() end, Font=function() end, FLAG={}, ALIGN={TOP_MID=1, TOP_LEFT=2}}
    function lv.Object() return {clear_flag=function() end} end
    function lv.Label(_, a) labels[#labels+1]=a end
    local function guard(values)
        if values==nil then return nil end
        local seen = {}
        return setmetatable({}, {__pairs=forbidden, __newindex=forbidden, __index=function(_, key)
            local known = false
            for _,name in ipairs(names) do if key==name then known=true end end
            if not known or seen[key] or imports~=0 then forbidden() end
            seen[key]=true
            if values[key]=="denied" then error("unavailable") end
            return values[key]
        end})
    end
    local pkg = {preload=guard(pre), loaded=guard(loaded)}
    if reference then
        assert(not package.loaded.lvgl and not package.preload.lvgl)
        if cached then
            package.loaded.lvgl = lv
        else
            package.preload.lvgl = function() return lv end
        end
        pkg = package
    end
    local env = setmetatable({type=type, ipairs=ipairs, pcall=pcall, package=pkg,
        require=function(name)
            imports = imports + 1
            if name~="lvgl" or imports~=1 then forbidden() end
            if reference then return require(name) end
            return lv
        end}, {__index=forbidden, __newindex=forbidden})
    assert(loadfile(source,"t",env))()
    assert(imports==1 and violations==0 and #labels==25)
    assert(labels[5].text=="PRELOAD" and labels[6].text=="LOADED")
    for i,name in ipairs(names) do
        local pos = 7 + 3*(i-1)
        local a,b = labels[pos+1], labels[pos+2]
        assert(labels[pos].text==name and a.align.x_ofs<b.align.x_ofs)
        local actual = a.text.."/"..b.text
        assert(actual==expected[i], name.." "..actual.." expected "..expected[i])
    end
    if reference then
        assert(package.loaded.lvgl==lv)
        -- Standard require returns the cached value without adding a preload entry.
        assert((package.preload.lvgl==nil)==cached)
        package.loaded.lvgl, package.preload.lvgl = nil, nil
    end
    count=count+1
end

local base = {"YES/NO","NO/YES","NO/NO","NO/NO","NO/NO","NO/NO"}
-- The seventh physical report saw these pairs before the UI import.
local reported = {"NO/YES","NO/YES","NO/NO","NO/NO","NO/NO","NO/NO"}
if reference then
    check(nil,nil,base,false)
    check(nil,nil,reported,true)
    print("Lua reference distinguished preloaded LVGL from the cached .060 snapshot")
    return
end
check({}, {lvgl={}, string=string}, reported)
check({lvgl=forbidden}, {string=string}, base)
check({lvgl=forbidden, cjson=forbidden, lsyslog=forbidden}, {lvgl={}, string={}, lfs={}, luv=true},
      {"YES/YES","NO/YES","YES/NO","NO/YES","YES/NO","NO/YES"})
check(nil,nil,{"?/?","?/?","?/?","?/?","?/?","?/?"})
check({},nil,{"NO/?","NO/?","NO/?","NO/?","NO/?","NO/?"})
check(nil,{string=string}, {"?/NO","?/YES","?/NO","?/NO","?/NO","?/NO"})
check({cjson="denied",lfs=true,luv=forbidden}, {string=string, lfs=false, lsyslog="denied", luv={}},
      {"NO/NO","NO/YES","?/NO","?/NO","NO/?","YES/YES"})
print("M1 module snapshot: "..count.." read-only scenarios passed")
