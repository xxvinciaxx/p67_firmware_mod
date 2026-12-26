-- Test the packaged script without io, os, SCRIPT_PATH or a native backend.
local source = arg[1]
local count = 0
local function check(opt)
    local tap, state, cells, missing = nil, nil, {}, {}
    local function noop() end
    local lv = {HOR_RES=function() return 336 end, VER_RES=function() return 480 end,
        OPA=noop, Font=noop, FLAG={}, ALIGN={TOP_RIGHT=3}}
    function lv.Object()
        return {clear_flag=noop, add_flag=noop, onClicked=function(_, fn) tap=fn end}
    end
    function lv.Label(_, args)
        local obj = {set=function(self, attr) self.text,self.color=attr.text,attr.text_color end}
        if args.text=="Offline test" then state=obj end
        if args.align.type==3 then cells[#cells+1]=obj end
        return obj
    end
    local lib = {pack=string.pack, unpack=string.unpack, rep=string.rep}
    if opt.offset then
        -- Change one byte of a reply, including when unpacking the inner record.
        lib.unpack=function(fmt, raw, pos)
            if #raw==124 and raw:byte(21)==(opt.id or 1) then
                local i=opt.offset+1
                raw=raw:sub(1,i-1)..string.char((raw:byte(i)+1)%256)..raw:sub(i+1)
            end
            return string.unpack(fmt, raw, pos)
        end
    end
    if opt.badQuery then lib.pack=function() return "" end end
    if opt.noPack then lib.pack=nil end
    if opt.failure then lib.unpack=function() error("codec failure") end end
    local env = setmetatable({ipairs=ipairs, type=type, pcall=pcall, string=lib,
        require=function(name) assert(name=="lvgl") return lv end}, {
            __index=function(_, name) missing[#missing+1]=name; error(name) end
        })
    assert(loadfile(source, "t", env))()
    assert(tap and state and #cells==6 and not cells[1].text)
    tap()
    local expected=opt.status or (opt.row and "CHECK ROWS" or "REPLAY OK")
    assert(state.text==expected, state.text.." expected "..expected)
    if opt.row then
        assert(cells[opt.row].text==opt.code, cells[opt.row].text.." expected "..opt.code)
    elseif not opt.status then
        -- Match the fourth physical report, including the green headline.
        assert(state.color==0x58e8bb)
        for _,cell in ipairs(cells) do assert(cell.text=="OK") end
    end
    -- Never leave a stale positive result after an unsuccessful second tap.
    lib.unpack=nil
    tap()
    assert(state.text=="NO CODEC" and state.color~=0x58e8bb and #missing==0, table.concat(missing,","))
    for _,cell in ipairs(cells) do assert(cell.text=="-") end
    count=count+1
end

check({})
check({noPack=true,status="NO CODEC"})
check({failure=true,status="LUA ERROR"})
check({badQuery=true,row=1,code="DIFF"})
for _, offset in ipairs({0,4,6,8,10,12,16,24,32}) do
    check({offset=offset,row=2,code="HEADER"})
end
check({offset=20,row=2,code="ID"})
check({offset=28,row=2,code="STATE"})
check({offset=36,row=2,code="RECORD"})
check({offset=40,row=2,code="RECORD"})
check({offset=52,row=2,code="FIELDS"})
check({offset=60,id=2,row=3,code="DIFF"})
check({offset=72,row=2,code="TARGET"})
check({offset=119,row=2,code="TARGET"})
check({offset=120,row=2,code="FIELDS"})
print("M1 self-contained replay: "..count.." packaged Lua scenarios passed")
