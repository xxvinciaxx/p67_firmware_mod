-- Run the packaged face in isolation. Only the host test changes fixture tables.
local source, reference = arg[1], arg[2]=="--reference"
local count = 0
local function check(opt, expected, origin, identity)
    local tap, imports, violations, labels = nil, 0, 0, {}
    local function forbidden()
        violations = violations + 1
        error("unexpected access")
    end
    local function noop() end
    local lv = {HOR_RES=function() return 336 end, VER_RES=function() return 480 end,
        OPA=noop, Font=noop, FLAG={}, ALIGN={TOP_LEFT=1, TOP_MID=2, CENTER=3}}
    local pre = {}
    local pkg = {preload=pre, loaded={lvgl=lv}}
    function lv.Object()
        if opt.stage=="ui" then pre.lvgl=forbidden end
        return {clear_flag=noop, add_flag=noop, onClicked=function(_, fn) tap=fn end}
    end
    function lv.Label(_, a)
        local obj = {text=a.text, set=function(self, args) self.text=args.text end}
        labels[#labels+1]=obj
        return obj
    end
    if reference then
        assert(_VERSION=="Lua 5.4" and not package.preload.lvgl and not package.loaded.lvgl)
        pkg = package
        if opt.preloaded then pkg.preload.lvgl=function() return lv end end
        if not opt.cold then pkg.loaded.lvgl=lv end
    else
        if opt.deny then pkg.preload=setmetatable({}, {__index=function() error("denied") end}) end
        if opt.unusual then pre.lvgl=true end
        if opt.cold then pre.lvgl=forbidden pkg.loaded.lvgl=nil end
        if opt.noLoaded then pkg.loaded=nil end
        if opt.different then pkg.loaded.lvgl={} end
    end
    local env = {package=pkg, type=type, pcall=pcall, ipairs=ipairs, rawequal=rawequal}
    if opt.noIdentity then env.rawequal=false end
    function env.require(name)
        imports=imports+1
        if imports~=1 or name~="lvgl" then forbidden() end
        if reference then return require(name) end
        if opt.stage=="import" then pre.lvgl=forbidden end
        if opt.cold then pkg.loaded.lvgl=lv return lv,":preload:" end
        if opt.different then pkg.loaded.lvgl=lv return lv,"private" end
        return lv
    end
    setmetatable(env,{__index=forbidden,__newindex=forbidden})
    assert(loadfile(source,"t",env))()
    assert(imports==1 and tap and #labels==23)
    assert(labels[17].text=="-" and labels[18].text=="-" and labels[22].text=="-")
    if opt.stage=="tap" then pre.lvgl=forbidden end
    if opt.replace then pkg.preload={lvgl=forbidden} end
    tap()
    if not reference then pkg.preload=nil pkg.loaded=nil end
    tap()
    assert(imports==1 and violations==0 and labels[23].text=="Captured")
    assert(labels[20].text==origin and labels[22].text==identity)
    for i, stage in ipairs({"Before","After","UI ready","Tap"}) do
        local pos = 7 + 3*(i-1)
        assert(labels[pos].text==stage)
        local actual = labels[pos+1].text.."/"..labels[pos+2].text
        assert(actual==expected[i],stage.." "..actual.." expected "..expected[i])
    end
    if reference then
        assert(package.loaded.lvgl==lv)
        package.loaded.lvgl, package.preload.lvgl = nil,nil
    end
    count=count+1
end
local cached, func = "NONE/SAME", "FUNC/SAME"
local function all(row) return {row,row,row,row} end
check({},all(cached),"NONE","SAME")
check({preloaded=true,cold=true},{"FUNC/NONE",func,func,func},"PRELOAD","SAME")
if reference then
    check({preloaded=true},all(func),"NONE","SAME")
    print("Lua 5.4 timing: cached, preload-only and both entries matched")
    return
end
check({stage="import"},{cached,func,func,func},"NONE","SAME")
check({stage="ui"},{cached,cached,func,func},"NONE","SAME")
check({stage="tap"},{cached,cached,cached,func},"NONE","SAME")
check({replace=true},{cached,cached,cached,func},"NONE","CHANGED")
check({deny=true},all("?/SAME"),"NONE","?")
check({noLoaded=true},all("NONE/?"),"NONE","SAME")
check({unusual=true},all("OTHER/SAME"),"NONE","SAME")
check({noIdentity=true},all("NONE/SET"),"NONE","?")
check({different=true},{"NONE/DIFF",cached,cached,cached},"OTHER","SAME")
print("M1 LVGL timing: "..count.." one-import scenarios passed")
