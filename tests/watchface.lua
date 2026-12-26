local actions, last, fail, count = {}, "", "", 0
local noop = function() end
local function object()
  return {clear_flag=noop, add_flag=noop, set=function(_,p) last=p.text end,
          onClicked=function(_,cb) table.insert(actions,cb) end}
end
package.loaded.lvgl={Object=object, Label=object, Timer=noop, Font=noop, FLAG={}, ALIGN={},
 HOR_RES=function() return 336 end, VER_RES=function() return 480 end, OPA=noop}
local function operation(name)
  return function()
    if name == "close" then count = count + 1 end
    if fail == name then return nil, "I/O error" end
    if fail == name.."!" then error("I/O error") end
    return true
  end
end
io.open=function() return {write=operation("write"), flush=operation("flush"), close=operation("close")} end
dofile("probes/p67_probe/ridehr_wf_main.lua")
for _,f in ipairs({"write","flush","close","write!","flush!","close!",""}) do
  fail, last, count = f, "", 0
  actions[1]()
  assert(count == 1 and (f == "" and last:find("✓") or f ~= "" and last:find("失败")), f)
end
io.open=function() return nil, "permission denied" end
actions[2]()
assert(last:find("本地控制"))
print("Lua I/O and disabled local control tests passed")
