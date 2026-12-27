-- every guide is a curve with 3 moving points, all relative to the head so it never lags behind
local Sim = {}
local sqrt, max, min, sin, floor, abs = math.sqrt, math.max, math.min, math.sin, math.floor, math.abs

-- head as a distance map for collision
local RES = 64
function Sim.HeadMap(cast)
	local m, S = {}, RES
	for j = 0, S - 1 do for i = 0, S - 1 do
		local a, b = (i + 0.5) / S * 2 - 1, (j + 0.5) / S * 2 - 1
		local z = 1 - abs(a) - abs(b)
		if z < 0 then a, b = (1 - abs(b)) * (a < 0 and -1 or 1), (1 - abs(a)) * (b < 0 and -1 or 1) end
		local l = sqrt(a * a + b * b + z * z)
		m[j * S + i + 1] = cast(a / l, b / l, z / l) or 0
	end end
	return m
end
local function lookup(m, x, y, z)
	local k = 1 / (abs(x) + abs(y) + abs(z) + 1e-9)
	local a, b, t = x * k, y * k, max(0, -z) * k
	local a2, b2 = a + a * t / (abs(a) + 1e-9), b + b * t / (abs(b) + 1e-9)
	return m[floor((b2 * 0.4999 + 0.5) * RES) * RES + floor((a2 * 0.4999 + 0.5) * RES) + 1]
end
Sim.Lookup = lookup

-- guides = root and 3 points each
function Sim.New(guides, nb, map, p)
	local N = #guides / 12
	local s = {N = N, p = p, map = map, X = {}, Y = {}, Z = {}, VX = {}, VY = {}, VZ = {}, TX = {}, TY = {}, TZ = {},
		len = {}, clear = {}, nb = nb, gx = {}, acc = 0, h = 1 / 60, frac = 0, still = 0,
		nx = {}, ny = {}, nz = {}}
	for g = 1, N do for j = 0, 3 do
		local i, q = j * N + g, (g - 1) * 12 + j * 3
		local x, y, z = guides[q + 1], guides[q + 2], guides[q + 3]
		s.X[i], s.Y[i], s.Z[i], s.TX[i], s.TY[i], s.TZ[i] = 0, 0, 0, x, y, z
		s.VX[i], s.VY[i], s.VZ[i] = 0, 0, 0
		local d = sqrt(x * x + y * y + z * z)
		local layer = d - lookup(map, x, y, z)
		-- can't be pressed flat
		s.clear[i] = layer < 0.1 and layer or min(p.body or 0.8, max(0.1, layer * 0.6))
		if j == 0 then s.nx[g], s.ny[g], s.nz[g], s.len[i] = x / d, y / d, z / d, 0 else
			local k = i - N
			s.len[i] = sqrt((x - s.TX[k]) ^ 2 + (y - s.TY[k]) ^ 2 + (z - s.TZ[k]) ^ 2)
		end
	end end
	for g = 1, N do s.gx[g] = 0 end
	s.reach = {}
	for j = 1, 3 do
		local lo = 1e9
		for g = 1, N do lo = min(lo, s.TZ[g] - s.len[g + N] - (j > 1 and s.len[g + 2 * N] or 0) - (j > 2 and s.len[g + 3 * N] or 0)) end
		s.reach[j] = lo
	end
	return s
end

function Sim.Reset(s)
	for i = 1, s.N * 4 do s.X[i], s.Y[i], s.Z[i], s.VX[i], s.VY[i], s.VZ[i] = 0, 0, 0, 0, 0, 0 end
	s.U, s.M, s.acc, s.frac = nil, nil, 0, 0
end

-- small loops on purpose, luajit gives up on big ones

local function forces(V, D, TX, TY, TZ, DX, DY, DZ, gust, nb, first, last, N, a, b, c, d, w, k, kc, mix, h, inv)
	local base = floor((first - 1) / N) * N
	k, kc, w = k * h, kc * h, w * h
	for i = first, last do
		local o = D[i]
		V[i] = (V[i] + a * (TX[i] + DX[i]) + b * (TY[i] + DY[i]) + c * (TZ[i] + DZ[i]) + d + w * gust[i - base]
			+ k * (D[i - N] * mix - o) + kc * (D[nb[i - base] + base] - o)) * inv
	end
end

-- length and head collision
local function solve(s, first, last, h, squash, fb, rub)
	local N, DX, DY, DZ, VX, VY, VZ, TX, TY, TZ = s.N, s.X, s.Y, s.Z, s.VX, s.VY, s.VZ, s.TX, s.TY, s.TZ
	local len, clear, map, ih = s.len, s.clear, s.map, 1 / h
	for i = first, last do
		local q = i - N
		local px, py, pz = TX[q] + DX[q], TY[q] + DY[q], TZ[q] + DZ[q]
		local x, y, z = TX[i] + DX[i], TY[i] + DY[i], TZ[i] + DZ[i]
		local wx, wy, wz = x + VX[i] * h, y + VY[i] * h, z + VZ[i] * h
		local dx, dy, dz = wx - px, wy - py, wz - pz
		local l = len[i] / sqrt(dx * dx + dy * dy + dz * dz + 1e-12)
		local ax, ay, az = px + dx * l, py + dy * l, pz + dz * l
		local d, f = sqrt(ax * ax + ay * ay + az * az) + 1e-9, ih
		local need = lookup(map, ax, ay, az) + clear[i] * squash
		if d < need then
			local t = need / d
			dx, dy, dz = ax * t - px, ay * t - py, az * t - pz
			l = len[i] / sqrt(dx * dx + dy * dy + dz * dz + 1e-12)
			ax, ay, az, f = px + dx * l, py + dy * l, pz + dz * l, ih * rub
		end
		local vx, vy, vz = (ax - x) * f, (ay - y) * f, (az - z) * f
		DX[i], DY[i], DZ[i], VX[i], VY[i], VZ[i] = ax - TX[i], ay - TY[i], az - TZ[i], vx, vy, vz
		-- tip pulls the rest along
		VX[q], VY[q], VZ[q] = VX[q] - (ax - wx) * fb, VY[q] - (ay - wy) * fb, VZ[q] - (az - wz) * fb
	end
end

-- shoulders
local function capsule(s, first, last, h, ox, oy, oz, ux, uy, uz, r, low)
	local N, DX, DY, DZ, VX, VY, VZ, TX, TY, TZ, len = s.N, s.X, s.Y, s.Z, s.VX, s.VY, s.VZ, s.TX, s.TY, s.TZ, s.len
	local iu, r2, ih = 1 / (ux * ux + uy * uy + uz * uz + 1e-9), r * r, 1 / h
	for i = first, last do
		local z = TZ[i] + DZ[i]
		if z < low then
			local x, y = TX[i] + DX[i], TY[i] + DY[i]
			local rx, ry, rz = x - ox, y - oy, z - oz
			local t = max(0, min(1, (rx * ux + ry * uy + rz * uz) * iu))
			rx, ry, rz = rx - ux * t, ry - uy * t, rz - uz * t
			local d2 = rx * rx + ry * ry + rz * rz
			if d2 < r2 then
				local q, t = i - N, r / sqrt(d2 + 1e-9) - 1
				local px, py, pz = TX[q] + DX[q], TY[q] + DY[q], TZ[q] + DZ[q]
				local dx, dy, dz = x + rx * t - px, y + ry * t - py, z + rz * t - pz
				local l = len[i] / sqrt(dx * dx + dy * dy + dz * dz + 1e-12)
				local mx, my, mz = px + dx * l - x, py + dy * l - y, pz + dz * l - z
				DX[i], DY[i], DZ[i] = DX[i] + mx, DY[i] + my, DZ[i] + mz
				VX[i], VY[i], VZ[i] = VX[i] * 0.9 + mx * ih * 0.5, VY[i] * 0.9 + my * ih * 0.5, VZ[i] * 0.9 + mz * ih * 0.5
			end
		end
	end
end

local function step(s, h, E, gx, gy, gz, wx, wy, wz, caps, wet)
	local N, p = s.N, s.p
	local kc = (p.cohere * 6.2832) ^ 2
	for j = 1, 3 do
		local f, first, last, own = j / 3, j * N + 1, j * N + N, p.own or N
		for part = 1, 2 do
			local from, to = part == 1 and first or first + own, part == 1 and first + own - 1 or last
			if from <= to then
				local root, tip = part == 1 and p.root or p.root2, part == 1 and p.tip or p.tip2
				local hz = (root + (tip - root) * f) * 6.2832 * (1 - 0.45 * wet)
				local k, air = hz * hz, p.air * (0.4 + 0.6 * f)
				local inv = 1 / (1 + h * (2 * p.damp * hz + air) + h * h * (k + kc))
				local mix, w = (j - 1) * 0.5 * p.follow, air * p.wind * f
				forces(s.VX, s.X, s.TX, s.TY, s.TZ, s.X, s.Y, s.Z, s.gx, s.nb, from, to, N, E[1], E[2], E[3], E[4] + h * gx, w * wx, k, kc, mix, h, inv)
				forces(s.VY, s.Y, s.TX, s.TY, s.TZ, s.X, s.Y, s.Z, s.gx, s.nb, from, to, N, E[5], E[6], E[7], E[8] + h * gy, w * wy, k, kc, mix, h, inv)
				forces(s.VZ, s.Z, s.TX, s.TY, s.TZ, s.X, s.Y, s.Z, s.gx, s.nb, from, to, N, E[9], E[10], E[11], E[12] + h * gz, w * wz, k, kc, mix, h, inv)
			end
		end
		solve(s, first, last, h, 1 - 0.65 * wet, 0.4 / h, 1 / (1 + 12 * h))
		if s.reach[j] < s.low then
			for o = 1, #caps, 7 do
				capsule(s, first, last, h, caps[o], caps[o + 1], caps[o + 2], caps[o + 3] - caps[o], caps[o + 4] - caps[o + 1], caps[o + 5] - caps[o + 2], caps[o + 6], s.low)
			end
		end
	end
end

-- catches nan too
local function motion(s)
	local X, Y, Z, sum = s.VX, s.VY, s.VZ, 0
	for i = 3 * s.N + 1, 4 * s.N do sum = sum + X[i] * X[i] + Y[i] * Y[i] + Z[i] * Z[i] end
	return sum / s.N
end

local E, U, lc = {}, {}, {}

function Sim.Update(s, M, dt, wind, caps, wet, rate)
	s.acc, s.time = s.acc + dt, (s.time or 0) + dt
	local period = 1 / (rate or 90)
	if s.M and s.acc < period * 0.7 then s.frac = 1 - s.acc / s.h if s.frac < 0 then s.frac = 0 end return false end
	local total = min(s.acc, 0.1)
	s.acc = 0
	local O = s.M
	if not O then s.M = {unpack(M)} return true end
	local steps = max(1, floor(total * min(60, rate or 60) + 0.75))
	local h = total / steps
	local jump = (M[4] - O[4]) ^ 2 + (M[8] - O[8]) ^ 2 + (M[12] - O[12]) ^ 2
	local m1, m2, m3, m5, m6, m7, m9, m10, m11 = M[1], M[2], M[3], M[5], M[6], M[7], M[9], M[10], M[11]
	local q = 1 / (m1 * m1 + m5 * m5 + m9 * m9)
	local shrink = sqrt(q)
	m1, m2, m3, m5, m6, m7, m9, m10, m11 = m1 * q, m2 * q, m3 * q, m5 * q, m6 * q, m7 * q, m9 * q, m10 * q, m11 * q
	local it = 1 / total
	for c = 1, 4 do
		local a, b, d = O[c], O[4 + c], O[8 + c]
		if c == 4 then a, b, d = a - M[4], b - M[8], d - M[12] end
		U[c], U[4 + c], U[8 + c] = (m1 * a + m5 * b + m9 * d) * it, (m2 * a + m6 * b + m10 * d) * it, (m3 * a + m7 * b + m11 * d) * it
	end
	U[1], U[6], U[11] = U[1] - it, U[6] - it, U[11] - it
	for i = 1, 12 do O[i] = M[i] end
	local P = s.U
	if not P or jump > 64 * 64 then -- teleported
		s.U = {unpack(U)}
		P = s.U
		if jump > 64 * 64 then
			U[1], U[2], U[3], U[4], U[5], U[6], U[7], U[8], U[9], U[10], U[11], U[12] = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
			for i = 1, 12 do P[i] = 0 end
		end
	end
	local ine = s.p.inertia
	-- head acceleration
	for r = 0, 8, 4 do
		for c = 1, 4 do
			local cross = U[r + 1] * U[c] + U[r + 2] * U[4 + c] + U[r + 3] * U[8 + c]
			E[r + c] = ((U[r + c] - P[r + c]) / steps - h * cross) * ine
		end
	end
	for i = 1, 12 do P[i] = U[i] end
	-- explosions shouldn't whip it
	local lim = 5000 * h
	local kx, ky, kz = E[4] + E[3] * 6, E[8] + E[7] * 6, E[12] + E[11] * 6
	local kick = sqrt(kx * kx + ky * ky + kz * kz)
	if kick > lim * 0.5 then
		local over = kick / lim - 0.5
		local t = lim * (0.5 + 0.5 * over / (over + 0.5)) / kick
		for i = 1, 12 do E[i] = E[i] * t end
	end
	-- gravity
	local g, comp = 386 * s.p.grav, 1 - 0.5 * wet
	local gx, gy, gz = -m9 * g, -m10 * g, -m11 * g + g * comp * shrink
	-- air
	local ax, ay, az = wind[1], wind[2], wind[3]
	local wx, wy, wz = m1 * ax + m5 * ay + m9 * az, m2 * ax + m6 * ay + m10 * az, m3 * ax + m7 * ay + m11 * az
	local speed = sqrt(wx * wx + wy * wy + wz * wz)
	wx, wy, wz = wx + U[4], wy + U[8], wz + U[12]
	local aw = sqrt(wx * wx + wy * wy + wz * wz)
	if aw > 300 then local t = 300 / aw wx, wy, wz, aw = wx * t, wy * t, wz * t, 300 end
	-- asleep
	local quiet = aw < 3 and kick < 1 * h and (gx * gx + gy * gy + (gz) ^ 2) < 4 * g * g
	if quiet and s.still > 20 and abs(gx - s.lgx) + abs(gy - s.lgy) + abs(gz - s.lgz) < 4 then s.frac = 0 return false end
	s.lgx, s.lgy, s.lgz = gx, gy, gz
	local n, low = 0, -1e9
	for o = 1, #caps, 7 do
		for e = 0, 3, 3 do
			local x, y, z = caps[o + e] - M[4], caps[o + e + 1] - M[8], caps[o + e + 2] - M[12]
			local lz = m3 * x + m7 * y + m11 * z
			lc[n + 1], lc[n + 2], lc[n + 3] = m1 * x + m5 * y + m9 * z, m2 * x + m6 * y + m10 * z, lz
			low, n = max(low, lz + caps[o + 6] * shrink), n + 3
		end
		n = n + 1
		lc[n] = caps[o + 6] * shrink
	end
	for i = #lc, n + 1, -1 do lc[i] = nil end
	s.low = low
	-- gusts
	local X, Y, Z, gust, t, N = s.nx, s.ny, s.nz, s.gx, s.time, s.N
	local ia = 1 / max(aw, 1)
	local ux, uy, uz = wx * ia, wy * ia, wz * ia
	local swell = 0.55 + 0.3 * sin(t * 0.9) + 0.25 * sin(t * 2.3 + 1)
	local turb = 0.35 * min(1, speed * ia + 0.3)
	for i = 1, N do
		local along = X[i] * ux + Y[i] * uy + Z[i] * uz
		gust[i] = max(0, swell + turb * (sin(t * 7 - along * 4 + i * 0.13) + 0.6 * sin(t * 11.3 - along * 6 + i * 0.7))) * (0.65 - 0.45 * along)
	end
	for _ = 1, steps do
		step(s, h, E, gx, gy, gz, wx, wy, wz, lc, wet)
	end
	local fast = motion(s)
	if not (fast < 1e9) then Sim.Reset(s) return true end -- blew up, reset
	s.still = quiet and fast < 0.05 and s.still + 1 or 0
	s.h, s.frac, s.speed = h, 1, fast
	return true
end

-- bezier points for the shader
local function curve(out, a, N, T, D, V, b)
	for g = 1, N do
		local i1, i2, i3, q = g + N, g + 2 * N, g + 3 * N, g * 12 - 12 + a
		local x0, x1, x2, x3 = T[g], T[i1] + D[i1] - V[i1] * b, T[i2] + D[i2] - V[i2] * b, T[i3] + D[i3] - V[i3] * b
		out[q], out[q + 3], out[q + 6], out[q + 9] = x0, (-5 * x0 + 18 * x1 - 9 * x2 + 2 * x3) / 6, (2 * x0 - 9 * x1 + 18 * x2 - 5 * x3) / 6, x3
	end
end
function Sim.Curves(s, out)
	local b = s.frac * s.h
	curve(out, 1, s.N, s.TX, s.X, s.VX, b)
	curve(out, 2, s.N, s.TY, s.Y, s.VY, b)
	curve(out, 3, s.N, s.TZ, s.Z, s.VZ, b)
end

return Sim
