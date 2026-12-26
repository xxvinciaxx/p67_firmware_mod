-- Test the packaged data-only face with real Lua codecs and simulated watch I/O.
local source, props = arg[1], arg[2]
local file = assert(io.open(arg[3], "rb"))
local sample = file:read("*a")
file:close()
assert(#sample == 40 and sample:sub(5,8) == string.rep("\0", 4))
local count = 0

local function check(status, expected, opt)
    opt = opt or {}
    local root = opt.empty and arg[4].."/" or "face/"
    local tap, state, rows, calls, closes = nil, nil, {}, {}, 0
    local function noop() end
    local lv = {HOR_RES=function() return 336 end, VER_RES=function() return 480 end,
        OPA=noop, Font=noop, FLAG={}, ALIGN={TOP_RIGHT=3}}
    function lv.Object()
        return {clear_flag=noop, add_flag=noop, onClicked=function(_, fn) tap=fn end}
    end
    function lv.Label(_, args)
        local obj = {set=function(self, attr) self.text=attr.text end}
        if args.text == "Data check" then state=obj end
        if args.align.type == 3 then rows[#rows+1]=obj end
        return obj
    end
    local lib = {}
    for k,v in pairs(string) do lib[k]=v end
    if not opt.host then
        lib.packsize = function(fmt)
            assert(fmt=="I" or fmt=="L" or fmt=="T")
            return 4
        end
    end
    if opt.noCodec then lib.pack,lib.packsize,lib.unpack=nil,nil,nil end
    if opt.noUnpack then lib.unpack=nil end
    if opt.fault then lib.unpack=function() error("unsupported") end end
    if opt.big then
        lib.pack=function(fmt, ...) return string.pack((fmt:gsub("^=",">")), ...) end
        lib.unpack=function(fmt, ...) return string.unpack((fmt:gsub("^=",">")), ...) end
    end
    local env = {ipairs=ipairs, type=type, pcall=pcall, io={}, string=lib,
        require=function(name) assert(name=="lvgl") return lv end, SCRIPT_PATH=root}
    if opt.noPath then env.SCRIPT_PATH=nil end
    function env.io.open(path, mode)
        calls[#calls+1]=path.." "..mode
        local data = opt.props or props
        if path == root.."sample.bin" then
            if opt.empty and mode=="rb" then return io.open(path, mode) end
            if opt.missing then return nil end
            if opt.readError or opt.noData then
                return {close=function() closes=closes+1 end, read=function(_,n)
                    if n~=41 then return "unexpected byte count" end
                    if opt.readError then error("read failed") end
                    return nil,"read failed",5
                end}
            end
            data = opt.sample or sample
        end
        return {close=function() closes=closes+1 end, read=function(_, n) return data:sub(1,n) end}
    end
    assert(loadfile(source, "t", env))()
    assert(tap and #calls==0 and #rows==6)
    tap()
    local actual={}
    for i,row in ipairs(rows) do actual[i]=row.text end
    assert(state.text==status and table.concat(actual,",")==expected,
        state.text.." "..table.concat(actual,","))
    local reads = (status=="FILE STOP" or opt.noPath) and 1 or 2
    assert(#calls==reads and closes==reads-((opt.missing or opt.empty) and 1 or 0))
    assert(calls[1]=="/etc/build.prop rb" and (reads==1 or calls[2]==root.."sample.bin rb"))
    -- No cached success after a failed identity check.
    opt.props="ro.build.version=4.103.060\n"
    tap()
    assert(state.text=="FILE STOP" and #calls==reads+1)
    for i=2,6 do assert(rows[i].text=="-") end
    count=count+1
end

local sizes=string.packsize("I").."/"..string.packsize("L").."/"..string.packsize("T")
local matched="OK,OK,LE,4/4/4,OK,OK"
check(sizes=="4/4/4" and "DATA OK" or "CHECK ROWS", "OK,OK,LE,"..sizes..",OK,OK", {host=true})
check("DATA OK",matched)
check("DATA OK",matched,{props=props:gsub("\n","\r\n")})
check("CHECK ROWS","OK,OK,N/A,N/A,N/A,N/A",{noCodec=true})
check("CHECK ROWS","OK,OK,LE,4/4/4,OK,N/A",{noUnpack=true})
check("CHECK ROWS","OK,OK,LE,4/4/4,OK,ERROR",{fault=true})
check("CHECK ROWS","OK,OK,BE,4/4/4,DIFF,DIFF",{big=true})
check("CHECK ROWS","OK,NO PATH,LE,4/4/4,OK,OK",{noPath=true})
-- An empty resource directory reproduces the second report with real io.open.
check("CHECK ROWS","OK,READ ?,LE,4/4/4,OK,OK",{empty=true})
-- Other I/O failures produce the same ABI headline.
check("CHECK ROWS","OK,READ ?,LE,4/4/4,OK,OK",{missing=true})
check("CHECK ROWS","OK,READ ?,LE,4/4/4,OK,OK",{noData=true})
check("CHECK ROWS","OK,READ ?,LE,4/4/4,OK,OK",{readError=true})
check("CHECK ROWS","OK,DIFF,LE,4/4/4,OK,OK",{sample=sample:sub(1,39)})
check("CHECK ROWS","OK,DIFF,LE,4/4/4,OK,OK",{sample=sample:sub(1,39).."x"})
check("CHECK ROWS","OK,READ ?,LE,4/4/4,OK,OK",{sample=sample.."x"})
check("FILE STOP","STOP,-,-,-,-,-",{props=props..props})
check("FILE STOP","STOP,-,-,-,-,-",{props=props:gsub("CONBINE","OTHER")})
print("M1 ABI face: "..count.." packaged Lua scenarios passed")
