-- Only the stock UI dependency may be required. Trap loader calls and unexpected I/O.
local source, reference = arg[1], arg[2]=="--reference"
local labels = {}
local state, tap, cells, calls, violations = nil, nil, {}, 0, 0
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
    if args.text=="Package API" then state=obj end
    if args.align.type==2 then labels[#labels+1]=args.text end
    if args.align.type==3 then cells[#cells+1]=obj end
    return obj
end

local pkg
-- In a fresh reference interpreter, keep its own package library and supply only the UI.
if reference then
    assert(_VERSION=="Lua 5.4" and not package.loaded.lvgl and not package.preload.lvgl)
    package.preload.lvgl = function() return lv end
    pkg = package
end
local env = setmetatable({_VERSION=reference and _VERSION or "Lua 5.4", type=type, pcall=pcall, ipairs=ipairs,
    require=function(name)
        calls = calls + 1
        assert(name=="lvgl")
        if reference then return require(name) end
        return lv
    end}, {__newindex=forbidden, __index=function(_, name)
        if name=="package" then return pkg end
        forbidden()
    end})
assert(loadfile(source, "t", env))()
assert(tap and state and #cells==6 and not cells[1].text and calls==1)

-- Fifth device report, including the displayed order and amber headline.
assert(table.concat(labels,"|")=="Lua version|package|loadlib|cpath|searchers|Preload lvgl")
local reported = "Lua 5.4|TABLE|FUNC|SET|TABLE|FUNC"
local count = 0
local function check(fields, expected, rows)
    pkg = fields
    tap()
    assert(state.text==expected, state.text.." expected "..expected)
    assert(state.color==0xffc46b and calls==1 and violations==0)
    local values = {}
    for i,cell in ipairs(cells) do values[i]=cell.text end
    assert(table.concat(values,"|")==rows, table.concat(values,"|"))
    count = count + 1
end

local function visible(hidden)
    local fields = {loadlib=forbidden, cpath="private", searchers={forbidden},
                    preload={lvgl=forbidden}}
    return setmetatable({}, {__newindex=forbidden, __index=function(_, name)
        if name==hidden then error("restricted") end
        return fields[name] or forbidden()
    end})
end
if reference then
    assert(package.loaded.lvgl==lv)
    check(package, "FIELDS ONLY", reported)
    print("Host Lua package table with preloaded UI reproduced all six .060 rows")
    return
end
check(visible(), "FIELDS ONLY", reported)
check(nil, "NO PACKAGE", "Lua 5.4|NONE|-|-|-|-")
check(false, "CHECK ROWS", "Lua 5.4|OTHER|-|-|-|-")
check({}, "NO LOADLIB", "Lua 5.4|TABLE|NONE|NONE|NONE|-")
check({preload={},cpath=""}, "NO LOADLIB", "Lua 5.4|TABLE|NONE|EMPTY|NONE|NONE")
check({loadlib=forbidden}, "FIELDS ONLY", "Lua 5.4|TABLE|FUNC|NONE|NONE|-")
check({loadlib="private"}, "CHECK ROWS", "Lua 5.4|TABLE|OTHER|NONE|NONE|-")
check(visible("loadlib"), "CHECK ROWS", "Lua 5.4|TABLE|ERROR|SET|TABLE|FUNC")
check(visible("cpath"), "CHECK ROWS", "Lua 5.4|TABLE|FUNC|ERROR|TABLE|FUNC")
check(visible("searchers"), "CHECK ROWS", "Lua 5.4|TABLE|FUNC|SET|ERROR|FUNC")
check(visible("preload"), "CHECK ROWS", "Lua 5.4|TABLE|FUNC|SET|TABLE|ERROR")
check({loadlib=forbidden,searchers=forbidden,cpath={},preload=false}, "CHECK ROWS",
    "Lua 5.4|TABLE|FUNC|OTHER|OTHER|OTHER")
env._VERSION="private"
check(visible(), "CHECK ROWS", "OTHER|TABLE|FUNC|SET|TABLE|FUNC")
print("M1 Lua package: "..count.." read-only scenarios passed")
