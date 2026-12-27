-- reads the flexes out of the mdl and vvd so beards move with the face
local Face = {}
local max, min, floor, abs = math.max, math.min, math.floor, math.abs
local byte = string.byte

local function int(s, o)
	local a, b, c, d = byte(s, o + 1, o + 4)
	local v = a + b * 256 + c * 65536 + d * 16777216
	return v < 2147483648 and v or v - 4294967296
end
local function float(s, o)
	local a, b, c, d = byte(s, o + 1, o + 4)
	local e = d % 128 * 2 + floor(c / 128)
	if e == 0 then return 0 end
	return (d > 127 and -1 or 1) * (1 + ((c % 128 * 256 + b) * 256 + a) / 8388608) * 2 ^ (e - 127)
end
local function half(a, b)
	local e = floor(b / 4) % 32
	if e == 0 then return 0 end
	return (b > 127 and -1 or 1) * (1 + (b % 4 * 256 + a) / 1024) * 2 ^ (e - 15)
end
local function text(s, o) return s:match("^[^%z]*", o + 1) end

-- lips touch but face away from each other
local function key(x, y, z, nx, ny, nz)
	return floor(x * 64 + 0.5) + 16384 * (floor(y * 64 + 0.5) + 16384 * floor(z * 64 + 0.5)) + floor(nx * 2 + 0.5) * 0.25 + floor(ny * 2 + 0.5) * 0.05 + floor(nz * 2 + 0.5) * 0.01
end

-- face.id[corner] = moving point or 0
function Face.Load(model, corners, turn, pause)
	local mdl, vvd = file.Read(model, "GAME"), file.Read((model:gsub("%.mdl$", ".vvd")), "GAME")
	if not mdl or not vvd or #mdl < 408 or mdl:sub(1, 4) ~= "IDST" or vvd:sub(1, 4) ~= "IDSV" then return end
	local version = int(mdl, 4)
	if version < 44 or version > 49 or int(mdl, 260) == 0 or int(mdl, 268) == 0 then return end
	pause()
	local face = {ctrl = {}, named = {}, rules = {}, flex = {}, first = {}, last = {}, F = {}, S = {}, X = {}, Y = {}, Z = {}, id = {}, n = 0}
	for i = 0, int(mdl, 268) - 1 do
		local o = int(mdl, 272) + 20 * i
		face.ctrl[i] = {name = text(mdl, o + int(mdl, o + 4)), lo = float(mdl, o + 12), hi = float(mdl, o + 16)}
		face.named[face.ctrl[i].name] = i
	end
	for i = 0, int(mdl, 276) - 1 do
		local o = int(mdl, 280) + 12 * i
		local rule, at = {flex = int(mdl, o)}, o + int(mdl, o + 8)
		for k = 0, int(mdl, o + 4) - 1 do
			local op = int(mdl, at + 8 * k)
			rule[#rule + 1] = op
			rule[#rule + 1] = op == 1 and float(mdl, at + 8 * k + 4) or int(mdl, at + 8 * k + 4)
		end
		face.rules[#face.rules + 1] = rule
	end
	-- lod fixups
	local fixups, data, parts = int(vvd, 48), int(vvd, 56), {}
	for i = 0, fixups - 1 do parts[#parts + 1] = {int(vvd, int(vvd, 52) + 12 * i + 4), int(vvd, int(vvd, 52) + 12 * i + 8)} end
	local function vertex(i)
		for _, p in ipairs(parts) do
			if i < p[2] then i = i + p[1] break end
			i = i - p[2]
		end
		return data + 48 * i
	end
	local moves, count = {}, 0
	for b = 0, int(mdl, 232) - 1 do
		local part = int(mdl, 236) + 16 * b
		for m = 0, int(mdl, part + 4) - 1 do
			local mo = part + int(mdl, part + 12) + 148 * m
			for k = 0, int(mdl, mo + 72) - 1 do
				local me = mo + int(mdl, mo + 76) + 116 * k
				local base, keys = int(mdl, mo + 84) / 48 + int(mdl, me + 12), {}
				for f = 0, int(mdl, me + 16) - 1 do
					pause()
					local fo = me + int(mdl, me + 20) + 60 * f
					local pair, n = int(mdl, fo + 28), #face.flex + 1
					face.flex[n] = {int(mdl, fo), pair ~= 0 and pair or nil, float(mdl, fo + 4), float(mdl, fo + 8), float(mdl, fo + 12), float(mdl, fo + 16)}
					local at, size = fo + int(mdl, fo + 24), byte(mdl, fo + 33) == 1 and 18 or 16
					for v = 0, int(mdl, fo + 20) - 1 do
						local i0, i1, _, side, x0, x1, y0, y1, z0, z1 = byte(mdl, at + 1, at + 10)
						at = at + size
						local x, y, z = half(x0, x1), half(y0, y1), half(z0, z1)
						if x * x + y * y + z * z > 1e-4 then
							local i = i0 + i1 * 256
							local id = keys[i]
							if not id then
								local o = vertex(base + i)
								id = key(float(vvd, o + 16), float(vvd, o + 20), float(vvd, o + 24), float(vvd, o + 28), float(vvd, o + 32), float(vvd, o + 36))
								keys[i] = id
							end
							local list = moves[id]
							if not list then list = {from = mo + k} moves[id] = list end
							if list.from == mo + k and not list[-n] then -- same spot in another mesh or across a seam
								list[-n] = true
								list[#list + 1], list[#list + 2], list[#list + 3], list[#list + 4], list[#list + 5] = n, side / 255, x, y, z
							end
						end
					end
				end
			end
		end
	end
	pause()
	local ids = {}
	for c, corner in ipairs(corners) do
		if c % 2048 == 0 then pause() end
		local p, q = corner[1], corner[2]
		local k = key(p.x, p.y, p.z, q.x, q.y, q.z)
		local list = moves[k]
		if list and not ids[k] then
			face.n = face.n + 1
			ids[k], face.first[face.n] = face.n, count + 1
			for i = 1, #list, 5 do
				count = count + 1
				face.F[count], face.S[count] = list[i], list[i + 1]
				face.X[count], face.Y[count], face.Z[count] = turn(list[i + 2], list[i + 3], list[i + 4])
			end
			face.last[face.n] = count
		end
		face.id[c] = list and ids[k] or 0
	end
	return face.n > 0 and face or nil
end

-- flex rules, same stack machine as the engine
local st = {}
local function run(face, c, out)
	for _, rule in ipairs(face.rules) do
		local k = 0
		for i = 1, #rule, 2 do
			local op, d = rule[i], rule[i + 1]
			if op == 1 then k = k + 1 st[k] = d
			elseif op == 2 then k = k + 1 st[k] = c[d] or 0
			elseif op == 3 then k = k + 1 st[k] = out[d] or 0
			elseif op == 4 then k = k - 1 st[k] = st[k] + st[k + 1]
			elseif op == 5 then k = k - 1 st[k] = st[k] - st[k + 1]
			elseif op == 6 then k = k - 1 st[k] = st[k] * st[k + 1]
			elseif op == 7 then k = k - 1 st[k] = st[k + 1] > 0.0001 and st[k] / st[k + 1] or 0
			elseif op == 8 then st[k] = -st[k]
			elseif op == 13 then k = k - 1 st[k] = max(st[k], st[k + 1])
			elseif op == 14 then k = k - 1 st[k] = min(st[k], st[k + 1])
			elseif op == 15 then k = k + 1 st[k] = max(0, min(1, -(c[d] or 0)))
			elseif op == 16 then k = k + 1 st[k] = max(0, min(1, c[d] or 0))
			elseif op == 17 then
				local v, x, y, z, w = c[st[k]] or 0, st[k - 4], st[k - 3], st[k - 2], st[k - 1]
				k = k - 4
				st[k] = (c[d] or 0) * ((v <= x or v >= w) and 0 or v < y and (v - x) / (y - x) or v > z and (w - v) / (w - z) or 1)
			elseif op == 18 then for _ = 2, d do k = k - 1 st[k] = st[k] * st[k + 1] end
			elseif op == 19 then
				local by = 1
				for _ = 1, d do by = by * st[k] k = k - 1 end
				st[k] = st[k] * (1 - by)
			elseif op == 20 or op == 21 then k = k - 2 st[k] = 0 end -- game skips unknown ones too
		end
		out[rule.flex] = st[1] or 0
	end
end

local function ramp(f, w)
	if w <= f[3] or w >= f[6] then return 0 end
	if w < f[4] then return (w - f[3]) / (f[4] - f[3]) end
	if w > f[5] then return (f[6] - w) / (f[6] - f[5]) end
	return max(1, w) -- no clamp, the game doesn't either
end

local strength, one, two = {}, {}, {}
function Face.Pose(face, controls, scale, x, y, z)
	for k in pairs(strength) do strength[k] = 0 end
	run(face, controls, strength)
	for i, f in ipairs(face.flex) do
		one[i] = ramp(f, (strength[f[1]] or 0) * scale)
		two[i] = f[2] and ramp(f, (strength[f[2]] or 0) * scale) or one[i]
	end
	local F, S, X, Y, Z, first, last = face.F, face.S, face.X, face.Y, face.Z, face.first, face.last
	for v = 1, face.n do
		local a, b, c = 0, 0, 0
		for i = first[v], last[v] do
			local f, s = F[i], S[i]
			local w = one[f] * (1 - s) + two[f] * s
			a, b, c = a + w * X[i], b + w * Y[i], c + w * Z[i]
		end
		x[v], y[v], z[v] = a, b, c
	end
end

-- broken rules would error every frame, so try them once here
local load = Face.Load
function Face.Load(...)
	local face = load(...)
	if not face then return end
	for _, k in ipairs({"lo", "hi"}) do
		local c, x, y, z = {}, {}, {}, {}
		for i, ctrl in pairs(face.ctrl) do c[i] = max(-1, min(1, ctrl[k])) end
		Face.Pose(face, c, 1, x, y, z)
		for v = 1, face.n do assert(abs(x[v]) + abs(y[v]) + abs(z[v]) < 50, "face goes wild") end
	end
	return face
end

-- moving every stubble hair is way too much, points that move together share a handle
function Face.Handles(face, pause)
	if face.handles then return face.handles, face.handle end
	local POSES, F, S, X, Y, Z = 8, face.F, face.S, face.X, face.Y, face.Z
	local one, two, seed = {}, {}, 7
	for i = 1, #face.flex * POSES do
		seed = seed * 16807 % 2147483647
		one[i] = seed % 2 * 2 - 1
		seed = seed * 16807 % 2147483647
		two[i] = seed % 2 * 2 - 1
	end
	local list, of, was, now, size = {}, {}, {}, {}, POSES * 3
	for v = 1, face.n do
		if v % 32 == 0 then pause() end
		for p = 1, POSES do
			local x, y, z = 0, 0, 0
			for i = face.first[v], face.last[v] do
				local o, s = (F[i] - 1) * POSES + p, S[i]
				local w = one[o] * (1 - s) + two[o] * s
				x, y, z = x + w * X[i], y + w * Y[i], z + w * Z[i]
			end
			now[p * 3 - 2], now[p * 3 - 1], now[p * 3] = x, y, z
		end
		local best, near = 0.2, nil
		for h = 0, #list - 1 do
			local worst, o = 0, h * size
			for k = 1, size do
				worst = max(worst, abs(now[k] - was[o + k]))
				if worst >= best then break end
			end
			if worst < best then best, near = worst, h + 1 end
		end
		if not near then
			near = #list + 1
			list[near] = v
			for k = 1, size do was[#was + 1] = now[k] end
		end
		of[v] = near
	end
	face.handles, face.handle = list, of
	return list, of
end

-- lua can't read lip sync, so get the phonemes out of the wav
local shapes, lines = nil, {}
local function shape(code)
	if not shapes then
		shapes = {}
		local keys = {}
		for line in (file.Read("expressions/phonemes.txt", "GAME") or ""):gmatch("[^\r\n]+") do
			if line:sub(1, 5) == "$keys" then for name in line:sub(6):gmatch("%S+") do keys[#keys + 1] = name end end
			local char, rest = line:match('^"[^"]*"%s+"([^"]+)"%s+([%d%.%s%-]+)')
			if char then
				local list, i = {}, 0
				for value in rest:gmatch("(%S+)%s+%S+") do
					i = i + 1
					if tonumber(value) and tonumber(value) ~= 0 and keys[i] then list[keys[i]] = tonumber(value) end
				end
				shapes[char:sub(1, 2) == "0x" and tonumber(char) or byte(char)] = list
			end
		end
	end
	return shapes[code]
end

local function phonemes(name)
	if lines[name] ~= nil then return lines[name] end
	lines[name] = false
	local f = file.Open("sound/" .. name, "rb", "GAME")
	if not f then return false end
	local size, at = f:Size(), 12
	while at + 8 < size do
		f:Seek(at)
		local head = f:Read(8)
		if not head or #head < 8 then break end
		local n = int(head, 4)
		if n < 0 then break end
		if head:sub(1, 4) == "VDAT" then
			local list = {}
			local block = f:Read(min(n, 65536)) or ""
			for code, from, to in block:sub(block:find("WORDS", 1, true) or 1):gmatch("[\r\n]%s*(%d+)%s+%S+%s+(%d+%.?%d*)%s+(%d+%.?%d*)%s+%d") do
				list[#list + 1], list[#list + 2], list[#list + 3] = tonumber(code), tonumber(from), tonumber(to)
			end
			if #list > 0 then lines[name] = list end
			break
		end
		at = at + 8 + n + n % 2
	end
	f:Close()
	return lines[name]
end

local talking = setmetatable({}, {__mode = "k"})
-- change = same sound with another volume or pitch
function Face.Say(ent, name, speed, change)
	local line, now = talking[ent], CurTime()
	if change and line and line[4] == name then
		line[2], line[3] = now - (now - line[2]) * line[3] / speed, speed
	else talking[ent] = {name ~= "" and phonemes(name), now, speed, name} end
end

function Face.Speech(ent, add)
	local line = talking[ent]
	local list = line and line[1]
	if not list then return end
	local t = (CurTime() - line[2]) * line[3]
	if t > list[#list] + 0.1 then line[1] = false return end -- done talking
	local blend = 0.08
	for i = 1, #list, 3 do
		local from, to = list[i + 1], list[i + 2]
		if t > from and t < to and list[i + 3] then blend = max(blend, min((list[i + 4] <= to and list[i + 5] or list[i + 4]) - t, to - from)) end
		local a, b = max(0, (from - t) / blend), min(1, (to - t) / blend)
		if a < 1 and b > 0 and b > a then
			for name, value in pairs(shape(list[i]) or {}) do add(name, value * (b - a)) end
		end
	end
end

return Face
