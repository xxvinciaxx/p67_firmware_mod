-- Read the actual extracted files with host Lua, then inject individual failures.
local source, props = arg[1] .. "/main.lua", arg[2]
local total = 0
local function check(status, expected, opt)
    opt = opt or {}
    local root = (opt.empty and arg[3] or arg[1]) .. "/"
    local tap, headline, rows, calls, handles, faults = nil, nil, {}, {}, 0, 0
    local function noop() end
    local lv = {HOR_RES=function() return 336 end, VER_RES=function() return 480 end,
        OPA=noop, Font=noop, FLAG={}, ALIGN={TOP_RIGHT=3}}
    function lv.Object()
        return {clear_flag=noop, add_flag=noop, onClicked=function(_, fn) tap=fn end}
    end
    function lv.Label(_, args)
        local obj = {set=function(self, attr) self.text=attr.text end}
        if args.text=="Resource test" then headline=obj end
        if args.align.type==3 then rows[#rows+1]=obj end
        return obj
    end
    local env = {ipairs=ipairs, type=type, pcall=pcall, string=string, io={},
        SCRIPT_PATH=opt.base or root, require=function(name) assert(name=="lvgl") return lv end}
    local allowed = {["/etc/build.prop"]=true,[root.."main.lua"]=true,
        [root.."sample.bin"]=true,[root.."plain.bin"]=true}
    function env.io.open(path, mode)
        calls[#calls+1]=path
        if not allowed[path] or mode~="rb" then faults=faults+1; error("unexpected access") end
        if path=="/etc/build.prop" then
            return {read=function(_, n) return (opt.props or props):sub(1,n) end, close=noop}
        end
        local binary = path==root.."sample.bin"
        if binary and opt.open then return opt.open() end
        local file, msg, errno = io.open(path,mode)
        if not file then return nil, msg, errno end
        handles=handles+1
        return {read=function(_, n)
            if binary and opt.read then return opt.read(file,n) end
            return file:read(n)
        end,close=function()
            handles=handles-1
            file:close()
            if binary and opt.close then return opt.close() end
            return true
        end}
    end
    assert(loadfile(source,"t",env))()
    assert(tap and #calls==0 and #rows==6)
    if opt.changed then env.SCRIPT_PATH="different/" end
    tap()
    local actual={}
    for i,row in ipairs(rows) do actual[i]=row.text end
    assert(headline.text==status and table.concat(actual,",")==expected,
        headline.text.." "..table.concat(actual,","))
    assert(handles==0 and faults==0 and calls[1]=="/etc/build.prop")
    if status=="NO PATH" or status=="FILE STOP" then
        assert(#calls==1)
    else
        assert(#calls==5 and calls[2]==root.."main.lua" and calls[3]==root.."sample.bin"
            and calls[4]==root.."sample.bin" and calls[5]==root.."plain.bin")
    end
    local n=#calls
    opt.props="ro.build.version=4.103.060\n"
    tap()
    assert(#calls==n+1 and headline.text=="FILE STOP")
    for i=2,6 do assert(rows[i].text=="-") end
    total=total+1
end

-- Exact third device report. Even the running script cannot be reopened.
check("CHECK ROWS","OK,SAME /,OPEN 2,OPEN 2,OPEN 2,OPEN 2",{empty=true})
check("FILES OK","OK,SAME /,OK,OK,OK,OK")
check("FILES OK","OK,SAME /,OK,OK,OK,OK",{props=props:gsub("\n","\r\n")})
check("FILES OK","OK,CHANGED /,OK,OK,OK,OK",{changed=true})
check("FILES OK","OK,SAME +,OK,OK,OK,OK",{base=arg[1]})
check("NO PATH","OK,-,-,-,-,-",{base=""})
check("FILE STOP","STOP,-,-,-,-,-",{props=props..props})
check("FILE STOP","STOP,-,-,-,-,-",{props=props:gsub("CONBINE","OTHER")})
check("CHECK ROWS","OK,SAME /,OK,OPEN 2,OPEN 2,OK",{open=function() return nil,"missing",2 end})
check("CHECK ROWS","OK,SAME /,OK,OPEN ?,OPEN ?,OK",{open=function() return nil end})
check("CHECK ROWS","OK,SAME /,OK,OPEN !,OPEN !,OK",{open=function() error("open") end})
check("CHECK ROWS","OK,SAME /,OK,READ 5,OK,OK",{read=function(file,n)
    if n==41 then return nil,"read",5 end
    return file:read(n)
end})
check("CHECK ROWS","OK,SAME /,OK,READ !,READ !,OK",{read=function() error("read") end})
check("CHECK ROWS","OK,SAME /,OK,EMPTY,EMPTY,OK",{read=function() return nil end})
check("CHECK ROWS","OK,SAME /,OK,SHORT 9,SHORT 9,OK",{read=function(file) return file:read(9) end})
check("CHECK ROWS","OK,SAME /,OK,DIFF,DIFF,OK",{read=function() return string.rep("x",40) end})
check("CHECK ROWS","OK,SAME /,OK,EXTRA,EXTRA,OK",{read=function(file,n)
    if n==1 then return "x" end
    return file:read(n)..(n==41 and "x" or "")
end})
check("CHECK ROWS","OK,SAME /,OK,OK,EOF 5,OK",{read=function(file,n)
    if n==1 then return nil,"read",5 end
    return file:read(n)
end})
check("CHECK ROWS","OK,SAME /,OK,CLOSE 5,CLOSE 5,OK",{close=function() return nil,"close",5 end})
print("M1 files face: "..total.." packaged Lua scenarios passed")
