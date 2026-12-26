-- Exercise the packaged watchface with the stock properties and a mocked UI.
local source, props, reference = arg[1], arg[2], arg[3]
local disabled = "dynamic libraries not enabled; check your Lua installation"
local count = 0
local function check(opt, headline, rows)
    local tap, state, cells, labels = nil, nil, {}, {}
    local opens, closes, calls, violations = 0, 0, 0, 0
    local function forbidden()
        violations = violations + 1
        error("unexpected access")
    end
    local function noop() end
    local lv = {HOR_RES=function() return 336 end, VER_RES=function() return 480 end,
        OPA=noop, Font=noop, FLAG={}, ALIGN={TOP_LEFT=2, TOP_RIGHT=3}}
    function lv.Object()
        return {clear_flag=noop, add_flag=noop, onClicked=function(_, fn) tap=fn end}
    end
    function lv.Label(_, args)
        local obj = {set=function(self, attr) self.text,self.color=attr.text,attr.text_color end}
        if args.text=="Link check" then state=obj end
        if args.align.type==2 then labels[#labels+1]=args.text end
        if args.align.type==3 then cells[#cells+1]=obj end
        return obj
    end
    local function open(path, mode)
        if path~="/etc/build.prop" or mode~="rb" then forbidden() end
        opens = opens + 1
        if opt.noFile then return nil end
        return {
            read=function(_, n)
                if n~=4097 then forbidden() end
                if opt.badRead then error("read failed") end
                return (opt.props or props):sub(1,n)
            end,
            close=function() closes=closes+1 return not opt.badClose end
        }
    end
    local function api(path, name)
        calls = calls + 1
        if path~="/etc/build.prop/canopus-m1-missing" or name~="no_such_export"
                or calls~=1 or closes~=1 then forbidden() end
        if reference then return package.loadlib(path, name) end
        if opt.throws then error("private error") end
        if opt.unexpected then return forbidden end
        if opt.reply then return opt.reply() end
        return nil, disabled, "absent"
    end
    local env = setmetatable({_VERSION=opt.version or (reference and _VERSION or "Lua 5.4"),
        type=type, pcall=pcall, ipairs=ipairs, io={open=open}, package=opt.noAPI and {} or {loadlib=api},
        require=function(name) if name~="lvgl" then forbidden() end return lv end},
        {__index=forbidden, __newindex=forbidden})
    assert(loadfile(source, "t", env))()
    assert(tap and state and #cells==6 and opens==0 and calls==0 and violations==0)
    assert(table.concat(labels,"|")=="build.prop|Lua version|loadlib|Result|Error tag|Stub text")
    tap()
    tap()
    assert(opens==1 and closes==(opt.noFile and 0 or 1) and violations==0)
    assert(calls==(rows and 1 or 0))
    assert(state.text==headline and state.color==0xffc46b, state.text.." expected "..headline)
    local values = {}
    for i,cell in ipairs(cells) do values[i]=cell.text end
    if rows then
        assert(table.concat(values,"|")=="OK|Lua 5.4|FUNC|"..rows, table.concat(values,"|"))
    else
        for i=4,6 do assert(values[i]=="-") end
    end
    count = count + 1
end
-- The sixth .060 report matched the generic reference down to the final three rows.
local stub, ordinary = "NIL|ABSENT|MATCH", "NIL|OPEN|DIFF"
if reference then
    assert(_VERSION=="Lua 5.4" and (reference=="absent" or reference=="open"))
    if reference=="absent" then check({}, "STUB MATCH", stub)
    else check({}, "OPEN ERROR", ordinary) end
    print("Lua 5.4 reference matched "..reference)
    return
end
check({}, "STUB MATCH", stub)
check({reply=function() return nil,"missing","open" end}, "OPEN ERROR", ordinary)
check({reply=function() return nil,disabled,"open" end}, "CHECK ROWS", "NIL|OPEN|MATCH")
check({reply=function() return nil,disabled.."!","absent" end}, "CHECK ROWS", "NIL|ABSENT|DIFF")
check({reply=function() return nil,"other","absent" end}, "CHECK ROWS", "NIL|ABSENT|DIFF")
check({reply=function() return nil,disabled end}, "CHECK ROWS", "NIL|OTHER|MATCH")
check({reply=function() return nil,nil,"open" end}, "CHECK ROWS", "NIL|OPEN|N/A")
check({reply=function() return nil,disabled,"absent",1 end}, "CHECK ROWS", stub)
check({reply=function() return false,disabled,"absent" end}, "CHECK ROWS", "OTHER|ABSENT|MATCH")
check({unexpected=true}, "CHECK ROWS", "OTHER|OTHER|N/A")
check({throws=true}, "API ERROR", "THREW|-|-")
check({noAPI=true}, "NO LOADLIB")
check({version="Lua 5.3"}, "LUA STOP")
check({noFile=true}, "FILE STOP")
check({badRead=true}, "FILE STOP")
check({badClose=true}, "FILE STOP")
check({props=props..props}, "FILE STOP")
check({props=props..string.rep("x",4097)}, "FILE STOP")
check({props=props:gsub("4%.103%.060","4.103.061",1)}, "FILE STOP")
check({props=props:gsub("ro.build.id=","ro.build.id=other")}, "FILE STOP")
print("M1 loadlib: "..count.." packaged Lua scenarios passed")
