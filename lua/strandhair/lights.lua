local Lights = {}
local max, min, sqrt, log = math.max, math.min, math.sqrt, math.log
local W = {0.3, 0.59, 0.11}

-- light on +x -x +y -y +z -z
-- take one directional light out of the cube, what's left is soft light
function Lights.Split(cube, dir, w)
	if not dir then
		local d = {0, 0, 0}
		for a = 1, 3 do for c = 1, 3 do d[a] = d[a] + (w or W)[c] * (cube[a * 2 - 1][c] - cube[a * 2][c]) end end
		local l = sqrt(d[1] ^ 2 + d[2] ^ 2 + d[3] ^ 2)
		if l < 1e-4 then return {0, 0, 1}, {0, 0, 0} end
		dir = {d[1] / l, d[2] / l, d[3] / l}
	end
	local E = {}
	for c = 1, 3 do
		local e, room = 0, 1e9
		for a = 1, 3 do
			e = e + (cube[a * 2 - 1][c] - cube[a * 2][c]) * dir[a]
			if dir[a] > 0.05 then room = min(room, cube[a * 2 - 1][c] / dir[a]) elseif dir[a] < -0.05 then room = min(room, cube[a * 2][c] / -dir[a]) end
		end
		E[c] = max(0, min(e, room))
		for a = 1, 3 do
			local f = dir[a] > 0 and a * 2 - 1 or a * 2
			cube[f][c] = max(0, cube[f][c] - E[c] * math.abs(dir[a]))
		end
	end
	return dir, E
end

-- 2 lights out of one cube, or red left + blue right turns purple
local ONLY = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}
function Lights.Pair(cube)
	local out = {}
	for i = 1, 2 do
		local best, lead = -1, 1
		for c = 1, 3 do
			local d = 0
			for a = 1, 3 do d = d + (cube[a * 2 - 1][c] - cube[a * 2][c]) ^ 2 end
			if d > best * 1.02 then best, lead = d, c end
		end
		local dir, color = Lights.Split(cube, nil, ONLY[lead])
		out[i] = {dir, color, 0}
	end
	return out
end

local function bright(l) return l[2][1] * W[1] + l[2][2] * W[2] + l[2][3] * W[3] end

-- 2 brightest lights, the others go into the soft light
function Lights.Pick(list, cube, last)
	table.sort(list, function(x, y) return bright(x) > bright(y) end)
	for i = 3, #list do
		local dir, color = list[i][1], list[i][2]
		local flat = sqrt(dir[1] ^ 2 + dir[2] ^ 2) / 2
		for c = 1, 3 do
			for a = 1, 3 do
				local f = dir[a] > 0 and a * 2 - 1 or a * 2
				cube[f][c] = cube[f][c] + color[c] * math.abs(dir[a])
			end
			cube[5][c], cube[6][c] = cube[5][c] + color[c] * flat, cube[6][c] + color[c] * flat
		end
	end
	local p, q = list[1], list[2]
	local function same(x, y) return x[1] * y[1] + x[2] * y[2] + x[3] * y[3] end
	if last[1] and same(p[1], last[2]) * bright(p) + same(q[1], last[1]) * bright(q) > same(p[1], last[1]) * bright(p) + same(q[1], last[2]) * bright(q) then
		return q, p
	end
	return p, q
end

function Lights.Soft(cube)
	local mean, side = 1e-4, {0, 0, 0}
	for i = 1, 6 do for c = 1, 3 do mean = mean + cube[i][c] * W[c] / 6 end end
	for a = 1, 2 do for c = 1, 3 do side[a] = side[a] + W[c] * (cube[a * 2 - 1][c] - cube[a * 2][c]) / 2 / mean end end
	return cube[5], cube[6], side
end

-- hair color to melanin
function Lights.Melanin(r, g, b)
	local function s(v) return -log(max((v / 255) ^ 2.2, 0.003)) / 5.887 end
	return s(r), s(g), s(b)
end

-- packed into the matrix registers, there's no other way to send this much
local a, b = Matrix and Matrix(), Matrix and Matrix()
function Lights.Send(mat, d, c, inv, side, root, tip, fogR, fogG)
	a:SetUnpacked(d[1][1], d[2][1], d[3][1], root[1], d[1][2], d[2][2], d[3][2], root[2], d[1][3], d[2][3], d[3][3], root[3], inv[1], inv[2], inv[3], fogR)
	b:SetUnpacked(c[1][1], c[1][2], c[1][3], tip[1], c[2][1], c[2][2], c[2][3], tip[2], c[3][1], c[3][2], c[3][3], tip[3], side[1], side[2], side[3], fogG)
	mat:SetMatrix("$viewprojmat", a) mat:SetMatrix("$invviewprojmat", b)
end

-- how open every point of the hair is
local CELL, STEPS = 0.4, 9
local DIRS = {}
for x = -1, 1 do for y = -1, 1 do for z = -1, 1 do
	local l = sqrt(x * x + y * y + z * z)
	if l > 0 and l < 1.1 or l > 1.6 then DIRS[#DIRS + 1] = {x, y, z, l} end
end end end
function Lights.BakeOpen(rows, pts, look, pause)
	local floor, exp, total = math.floor, math.exp, #rows
	if total == 0 then return {} end
	local x0, y0, z0, x1, y1, z1 = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
	for o = 1, total * 3, 3 do
		local x, y, z = pts[o], pts[o + 1], pts[o + 2]
		x0, y0, z0, x1, y1, z1 = min(x0, x), min(y0, y), min(z0, z), max(x1, x), max(y1, y), max(z1, z)
	end
	local room = STEPS + 2
	x0, y0, z0 = floor(x0 / CELL) - room, floor(y0 / CELL) - room, floor(z0 / CELL) - room
	local ROW = floor(x1 / CELL) - x0 + room + 1
	local SLAB = ROW * (floor(y1 / CELL) - y0 + room + 1)
	local cells = SLAB * (floor(z1 / CELL) - z0 + room + 1)
	local first = 1 - x0 - y0 * ROW - z0 * SLAB
	local hair = {}
	for c = 1, cells do hair[c] = 0 end
	pause()
	for i = 1, total - 1 do
		if i % 1024 == 0 then pause() end
		local v, b = rows[i], rows[i + 1]
		if v[1] == b[1] then
			local o = i * 3 - 2
			local x, y, z = pts[o] / CELL, pts[o + 1] / CELL, pts[o + 2] / CELL
			local dx, dy, dz = pts[o + 3] / CELL - x, pts[o + 4] / CELL - y, pts[o + 5] / CELL - z
			local len = sqrt(dx * dx + dy * dy + dz * dz)
			local n = max(1, math.ceil(len))
			local area = (v[9] + b[9]) * len / n / CELL
			for k = 0, n - 1 do
				local s = (k + 0.5) / n
				local px, py, pz = x + dx * s, y + dy * s, z + dz * s
				local ix, iy, iz = floor(px), floor(py), floor(pz)
				local fx, fy, fz = px - ix, py - iy, pz - iz
				local c = first + ix + iy * ROW + iz * SLAB
				local d, gx, gy = c + SLAB, area * (1 - fx), area * fx
				local p, q, r, s = gx * (1 - fy), gy * (1 - fy), gx * fy, gy * fy
				hair[c], hair[c + 1], hair[c + ROW], hair[c + ROW + 1] = hair[c] + p * (1 - fz), hair[c + 1] + q * (1 - fz), hair[c + ROW] + r * (1 - fz), hair[c + ROW + 1] + s * (1 - fz)
				hair[d], hair[d + 1], hair[d + ROW], hair[d + ROW + 1] = hair[d] + p * fz, hair[d + 1] + q * fz, hair[d + ROW] + r * fz, hair[d + ROW + 1] + s * fz
			end
		end
	end
	local sum, sq = 1e-6, 1e-6
	for c = 1, cells do
		local m = hair[c]
		sum, sq = sum + m, sq + m * m
	end
	pause()
	local fade = min(0.35, 0.65 * sum / sq)
	local open, slot, at, seen = {0, 0, 0, 0, 0}, {}, 0, 0
	for c = 1, cells do slot[c] = 0 end
	for c = 1, cells do
		local own = hair[c] * 0.5
		if own > 0 then
			seen = seen + 1
			if seen % 64 == 0 then pause() end
			local x, y, z = (c - 1) % ROW + x0, floor((c - 1) % SLAB / ROW) + y0, floor((c - 1) / SLAB) + z0
			local a, bx, by, bz = 0, 0, 0, 0
			for d = 1, #DIRS do
				local q = DIRS[d]
				local qx, qy, qz, l = q[1], q[2], q[3], q[4]
				local px, py, pz = (x + qx * 2) * CELL, (y + qy * 2) * CELL, (z + qz * 2) * CELL
				local r = sqrt(px * px + py * py + pz * pz) + 1e-6
				local free = min(1, (r - look(px / r, py / r, pz / r)) * 1.2 + 1)
				if free > 0 then -- skull in the way
					local s = qx + qy * ROW + qz * SLAB
					local t = exp(-fade * (own + hair[c + s] + hair[c + 2 * s] + hair[c + 3 * s] + hair[c + 4 * s] + hair[c + 5 * s] + hair[c + 6 * s] + hair[c + 7 * s] + hair[c + 8 * s] + hair[c + 9 * s]) * l) * free
					a, bx, by, bz = a + t, bx + t * qx / l, by + t * qy / l, bz + t * qz / l
				end
			end
			at = at + 5
			slot[c] = at
			open[at + 1], open[at + 2], open[at + 3], open[at + 4], open[at + 5] = a / #DIRS, bx / #DIRS, by / #DIRS, bz / #DIRS, 1
		end
	end
	pause()
	local out = {}
	for i = 1, total do
		if i % 1024 == 0 then pause() end
		local x, y, z = pts[i * 3 - 2] / CELL, pts[i * 3 - 1] / CELL, pts[i * 3] / CELL
		local ix, iy, iz = floor(x), floor(y), floor(z)
		local fx, fy, fz, c = x - ix, y - iy, z - iz, first + ix + iy * ROW + iz * SLAB
		local a, bx, by, bz, sum = 0, 0, 0, 0, 1e-6
		for j = 0, 1 do
			local g = j == 0 and 1 - fz or fz
			local p, q, r, s = slot[c], slot[c + 1], slot[c + ROW], slot[c + ROW + 1]
			local wp, wq, wr, ws = (1 - fx) * (1 - fy) * g, fx * (1 - fy) * g, (1 - fx) * fy * g, fx * fy * g
			a = a + wp * open[p + 1] + wq * open[q + 1] + wr * open[r + 1] + ws * open[s + 1]
			bx = bx + wp * open[p + 2] + wq * open[q + 2] + wr * open[r + 2] + ws * open[s + 2]
			by = by + wp * open[p + 3] + wq * open[q + 3] + wr * open[r + 3] + ws * open[s + 3]
			bz = bz + wp * open[p + 4] + wq * open[q + 4] + wr * open[r + 4] + ws * open[s + 4]
			sum = sum + wp * open[p + 5] + wq * open[q + 5] + wr * open[r + 5] + ws * open[s + 5]
			c = c + SLAB
		end
		local o = i * 4
		out[o - 3], out[o - 2], out[o - 1], out[o] = a / sum, bx / sum, by / sum, bz / sum
	end
	return out
end
return Lights
