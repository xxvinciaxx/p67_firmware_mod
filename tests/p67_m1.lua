-- Run in an isolated environment. No commands reach the host shell.
local source, props = arg[1], arg[2]
local version, build = "4.103.060", "CONBINE_LTALM078_T4.103.060"
local tmp = "/tmp/canopus-m1-979826040601.txt"
local commands = {"echo CANOPUS_M1", "getprop ro.build.version", "getprop ro.build.id",
    "help insmod", "help rmmod"}
local replies = {"CANOPUS_M1", version, build,
    "  insmod <file-path> <module-name>", "  rmmod <module-name>"}
local count = 0

local function check(expected, calls, opt)
    opt = opt or {}
    local click, state, rows
    local scratch, runs, opens = opt.stale, 0, 0
    local function noop() end
    local lv = {HOR_RES=function() return 336 end, VER_RES=function() return 480 end,
        OPA=noop, Font=noop, FLAG={}, ALIGN={TOP_RIGHT=3}}
    function lv.Object()
        return {clear_flag=noop, add_flag=noop, onClicked=function(_, fn) click=fn end}
    end
    rows = {}
    function lv.Label(_, args)
        local obj = {set=function(self, attr) self.text=attr.text end}
        if args.text == "Preflight" then state=obj end
        if args.align.type == 3 then rows[#rows+1]=obj end
        return obj
    end
    local env = {ipairs=ipairs, type=type, pcall=pcall, io={}, os={},
        require=function(name) assert(name=="lvgl") return lv end}
    function env.io.open(path, mode)
        opens=opens+1
        assert(mode=="rb" and (path==tmp or path=="/etc/build.prop"))
        local raw = scratch
        if path ~= tmp then raw = opt.props or props end
        if path == tmp and opt.denied then return nil,"denied",13 end
        if not raw or raw=="absent" then return nil,"missing",2 end
        return {close=noop,read=function(_, size) return raw:sub(1, size) end}
    end
    function env.os.execute(command)
        runs=runs+1
        assert(not scratch and command==commands[runs].." > "..tmp, command)
        if opt.throw==runs then error("disabled") end
        scratch = (opt[runs] or replies[runs]).."\r\n"
        if opt.fail==runs then return 1 end
        if opt.numeric then return 0 end
        return true, "exit", 0
    end
    function env.os.remove(path)
        assert(path==tmp and scratch)
        if opt.cleanup then return nil end
        scratch=nil
        return true
    end
    if opt.noio then env.io=nil end
    if opt.noos then env.os=nil end
    if opt.noexec then env.os.execute=nil end
    if opt.stub then env.os.execute=false end
    if opt.noclean then env.os.remove=nil end
    assert(loadfile(source, "t", env))()
    assert(click and opens==0 and runs==0)
    click()
    assert(state.text==expected and runs==calls, expected.." got "..state.text.." calls "..runs)
    assert(opt.cleanup or scratch==opt.stale)
    if expected=="NO EXEC" then
        -- Reproduce the physical M1.0 screen. Only build.prop was opened.
        assert(opens==1 and #rows==6 and rows[1].text=="OK")
        for i=2,6 do assert(rows[i].text=="-") end
    end
    if expected=="HELP OK" then
        for i, row in ipairs(rows) do
            assert(row.text==(i==3 and version or i==1 and opt.props=="absent" and "N/A" or "OK"))
        end
        -- A second failed tap must erase the previous positive result.
        env.os=nil
        click()
        assert(state.text=="NO EXEC" and rows[6].text=="-")
    end
    count=count+1
end

check("HELP OK",5)
check("HELP OK",5,{props=props:gsub("\n","\r\n"),numeric=true})
check("HELP OK",5,{props="absent"})
check("FILE STOP",0,{props=props:gsub("4%.103%.060","4.103.0601")})
check("FILE STOP",0,{props=props.."ro.build.id="..build.."\n"})
check("FILE STOP",0,{props=props:gsub("ro.build.id=","ro.build.customer_version=")})
check("FILE STOP",0,{props=props..string.rep(" ",4097)})
check("NO IO",0,{noio=true})
check("NO EXEC",0,{noos=true})
check("NO EXEC",0,{noexec=true})
check("NO EXEC",0,{stub=true})
check("NO CLEAN",0,{noclean=true})
check("TEMP",0,{stale="CANOPUS_M1"})
check("TEMP",0,{denied=true})
check("CLEAN",1,{cleanup=true})
check("EXEC",1,{throw=1})
check("ECHO",1,{"wrong"})
check("VER EXEC",2,{fail=2})
check("VER STOP",2,{[2]="4.103.060a"})
check("ID STOP",3,{[3]=build.." "})
check("ID OUTPUT",3,{[3]=string.rep("a",1025)})
check("HELP ?",5,{[4]="insmod: unknown command"})
check("HELP ?",5,{[5]=""})
check("HELP ?",5,{fail=5})
print("M1 watchface: "..count.." packaged Lua scenarios passed")
