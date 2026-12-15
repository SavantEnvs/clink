for w in ("alpha beta  gamma"):gmatch("%a+") do local _ = w end
print(("key=value; k2=v2"):match("(%w+)=(%w+)"), ("%5.2f"):format(3.14159), ("abc"):rep(3, "-"))
print(string.byte("ABC", 1, -1), string.char(72, 105), tostring(nil), tonumber("0x1F"))
