local t = {}
for i = 1, 20 do t[#t + 1] = string.format("%02d:%s", i, string.rep("x", i % 3)) end
local s = table.concat(t, ",")
assert(#s > 0 and s:find("05:xx"))
print(string.gsub(s, "(%d+):", "%1="), bit32.band(0xff, 0x0f), math.floor(3.7))
