-- makes the hair: guide strands plus the ribbons that follow them
-- x forward, y right, z up from the middle of the head
local G = {}
local sqrt, max, min, sin, cos, floor, abs, random = math.sqrt, math.max, math.min, math.sin, math.cos, math.floor, math.abs, math.random
local function norm(x, y, z) local l = sqrt(x * x + y * y + z * z) + 1e-9 return x / l, y / l, z / l, l end
local function ramp(a, b, x) local t = max(0, min(1, (x - a) / (b - a))) return t * t * (3 - 2 * t) end
local function mix(a, b, t) return a + (b - a) * t end
G.ramp = ramp

-- hairline painted on his face texture: angle from the front, height
local LINE = {0, 0.44, 24, 0.455, 40, 0.45, 46, 0.415, 50, 0.34, 54, 0.17, 58, -0.04, 61, -0.29, 63.5, -0.44, 67, -0.51, 75, -0.52, 79, -0.47, 83, -0.36, 87, -0.3, 92, -0.265, 97, -0.24,
	103, -0.23, 108, -0.25, 112, -0.33, 114.5, -0.45, 117, -0.59, 121, -0.68, 128, -0.73, 140, -0.755, 180, -0.775}
-- above 0 = has hair
local CELLS, EDGE = 96, {}
for j = 0, CELLS do
	local z = j / CELLS * 2 - 1
	local lat, wide = math.asin(z), sqrt(1 - z * z)
	for i = 0, CELLS do
		local a, best, over = i / CELLS * 180, 1e9, 0
		for k = 1, #LINE - 2, 2 do
			local x, y = (LINE[k] - a) * 0.01745 * wide, math.asin(LINE[k + 1]) - lat
			local dx, dy = (LINE[k + 2] - LINE[k]) * 0.01745 * wide, math.asin(LINE[k + 3]) - lat - y
			local t = max(0, min(1, -(x * dx + y * dy) / (dx * dx + dy * dy + 1e-9)))
			best = min(best, (x + dx * t) ^ 2 + (y + dy * t) ^ 2)
			if a >= LINE[k] and a <= LINE[k + 2] then over = z - mix(LINE[k + 1], LINE[k + 3], (a - LINE[k]) / (LINE[k + 2] - LINE[k])) end
		end
		EDGE[j * (CELLS + 1) + i] = over < 0 and -sqrt(best) or sqrt(best)
	end
end
function G.Hairline(x, y, z)
	local u, v = math.atan2(abs(y), x) / 3.14160 * CELLS, (z * 0.5 + 0.5) * (CELLS - 0.01)
	local i, j = floor(u), floor(v)
	u, v = u - i, v - j
	local k = j * (CELLS + 1) + i
	return (EDGE[k] * (1 - u) + EDGE[k + 1] * u) * (1 - v) + (EDGE[k + CELLS + 1] * (1 - u) + EDGE[k + CELLS + 2] * u) * v
end
-- short sideburns on every style
local function burns(x, z) return 0.3 + 30 * max(ramp(-0.2, 0.15, z), ramp(0.18, 0.05, x)) end

-- whorl at the back of the head
local WX, WY, WZ = norm(-0.5, 0.16, 0.85)
local function whorl(x, y, z, swirl)
	local d = x * WX + y * WY + z * WZ
	local ax, ay, az = norm(x * d - WX, y * d - WY, z * d - WZ)
	local cx, cy, cz = y * az - z * ay, z * ax - x * az, x * ay - y * ax
	local k = swirl * ramp(0.2, 0.95, d)
	return ax + cx * k, ay + cy * k, az + cz * k
end

-- size = strand length, flow = growth direction, x y z = direction from the middle of the head, s = 0 root to 1 tip
local function seam(part, x) return part + 0.02 * sin(x * 17 + 1) + 0.012 * sin(x * 43) end -- nobody parts hair with a ruler
local function drape(part, open)
	return function(x, y, z, s, rx, ry, rz)
		local side = ry < seam(part, rx) and -1 or 1
		local top, front = ramp(0.25, 0.75, z), ramp(0.15, 0.6, x) * ramp(-0.5, 0, z)
		local back = ramp(0.1, -0.6, rx)
		local fx = -0.3 * top - 1.1 * open * front - 0.25 * back * top
		local fy = side * (1.1 * top * (1 - 0.65 * back) + 1.3 * front * ramp(0.75, 0.2, abs(y)))
		local fz = -1.3 * (1 - 0.85 * top) * (1 - 0.6 * front)
		local out = max(0, fx * x + fy * y + fz * z) * ramp(-0.25, 0.1, z)
		return fx - x * out, fy - y * out, fz - z * out - 0.05
	end
end
local function short(x, y, z) return whorl(x, y, z, 0.45) end

-- fades
local function crown(x, z) return z + 0.14 * ramp(0.2, 0.7, x) - 0.17 * ramp(-0.35, -0.85, x) end
local function onTop(x, z, lo, hi) return ramp(lo, hi, crown(x, z)) end
-- slowly, or you see a crease
local function turned(x, z, low) return onTop(x, z, low - 0.2, low + 0.45) end
local function faded(z, len) return 0.1 + len * ramp(-0.5, 0.35, z) end
local function swept(a, b, c, bend, low)
	return function(x, y, z, s)
		local p, q, r = whorl(x, y, z, 0.6)
		local f = turned(x, z, low or 0.35)
		p = p + 0.6 * a * ramp(-0.5, 0.2, x) * ramp(-0.3, 0.3, z)
		return mix(p, a - bend * s, f), mix(q, b, f), mix(r - 0.4, c * (1 - s) - 0.35 * s, f)
	end
end
-- tied hair
local FRINGE = {x = 0.3, y = 0.6, z = 0.25}
local function isFringe(x, y, z) return x > FRINGE.x and abs(y) < FRINGE.y and z > FRINGE.z end
local function bangs(x, y, z, s) return 0.75 - 1.1 * s, 0.12 * y, 0.2 - 1.5 * s end
local function withBangs(flow)
	return function(x, y, z, s, rx, ry, rz)
		if isFringe(rx, ry, rz) then return bangs(x, y, z, s) end
		return flow(x, y, z, s, rx, ry, rz)
	end
end
local function bangsCut(level, front) return function(x, y, z) return isFringe(x, y, z) and front or level end end
local function long(size) return function() return size end end
local BACK, CROWN, UP = {-0.86, 0, 0.1}, {-0.72, 0, 0.62}, {-0.35, 0, 0.92}

G.Styles = {
	slickback = {layer = 0.7, hug = 0.35, lock = 0.6, sub = 0.8, wave = 0.05, turns = 1.2, uneven = 0.22, fly = 0.03, root = 5, tip = 1.3,
		size = function(x, y, z) return 1.5 + 2.9 * ramp(-0.6, 0, z) + 2.2 * ramp(0.1, 0.7, z) + 1.2 * ramp(0, 0.7, x) end,
		flow = function(x, y, z, s) local b = ramp(0.0, -0.75, x)
			return -1.2 + 0.95 * b, -0.35 * y * b, 0.3 * (1 - s) ^ 6 * ramp(0, 0.6, x) - 0.35 * ramp(0.6, 0.1, z) - 1.5 * b end},
	straight = {layer = 0.4, hug = 0.6, lock = 0.45, sub = 0.75, wave = 0.05, turns = 0.7, uneven = 0.05, fly = 0.03, cut = -7.2, root = 4, tip = 0.8, part = 0,
		size = function() return 14 end, flow = drape(0, 0.7)},
	waves = {layer = 0.6, hug = 0.45, lock = 0.7, sub = 0.85, wave = 0.34, turns = 1.9, seg = 20, uneven = 0.12, fly = 0.065, cut = -8.6, root = 4, tip = 0.8, part = 0.2,
		size = function() return 16 end, flow = drape(0.2, 0.75)},
	curls = {layer = 1.15, hug = 0.15, lock = 0.85, sub = 0.95, wave = 0, coil = 0.27, turns = 13, uneven = 0.25, fly = 0.05, root = 5, tip = 2, seg = 22,
		size = function(x, y, z) return 0.35 + 1.05 * ramp(-0.55, -0.1, z) + 2.9 * ramp(-0.1, 0.8, z) end,
		flow = function(x, y, z, s, rx, ry, rz) local a, b, c = whorl(x, y, z, 0.6)
			return 0.75 * x + 0.55 * a, 0.75 * y + 0.55 * b, 0.75 * z + 0.4 * c - 1.1 * s end},
	mullet = {layer = 0.6, hug = 0.4, lock = 0.65, sub = 0.85, wave = 0.12, turns = 2.4, uneven = 0.14, fly = 0.05, root = 6, tip = 1.6,
		size = function(x, y, z)
			local nape = ramp(-0.1, -0.6, x) * ramp(0.95, 0.1, z)
			return max(0.45 + 2.75 * onTop(x, z, 0.25, 0.7), 5.8 * nape)
		end,
		flow = function(x, y, z, s, rx, ry, rz) local a, b, c = whorl(x, y, z, 0.6) local top = onTop(rx, rz, 0.2, 0.6)
			return mix(a, -0.5, top) - 0.3 * (1 - top), mix(b, 0.25, top) * (1 - 0.6 * ramp(0, -0.6, x)), c * (1 - top) - 0.7 * (1 - top) * s + 0.45 * top * (1 - s) ^ 3 end},
	curtains = {layer = 0.7, hug = 0.55, lock = 0.65, sub = 0.8, wave = 0.1, turns = 1.5, uneven = 0.13, fly = 0.03, root = 6, tip = 2.2,
		size = function(x, y, z) return 0.12 + 0.25 * ramp(-0.5, 0.2, z) + 4.6 * ramp(0.25, 0.62, z) + 0.5 * ramp(0, 0.6, x) * ramp(0.4, 0.6, z) end,
		flow = function(x, y, z, s, rx, ry, rz) local top = ramp(0.3, 0.75, z) local a, b, c = whorl(x, y, z, 0.6)
			local f, side = ramp(-0.35, 0.15, rx) * onTop(rx, rz, 0.3, 0.55), ry < 0.05 and -1 or 1
			return mix(a, 0.15 - 0.5 * s, f), mix(b, side * (1.1 - 1.0 * s), f), mix(c, 0.8 * (1 - s) ^ 3 - 1.5 * s * s - 0.4 * (1 - top), f) end},
	quiff = {fine = 1.6, seg = 9, layer = 0.35, lock = 0.8, sub = 0.85, wave = 0.05, turns = 2, uneven = 0.25, fly = 0.04, root = 9, tip = 5,
		size = function(x, y, z) return faded(z, 0.4) + onTop(x, z, 0.3, 0.7) * (1.2 + 1.4 * ramp(-0.5, 0.6, x)) end,
		flow = function(x, y, z, s) local a, b, c = whorl(x, y, z, 0.7) local f = ramp(-0.85, -0.1, x) * turned(x, z, 0.35)
			return mix(a, 0.35 - 1.9 * s, f), mix(b, 0.35 * s + 0.25 * y, f), mix(c + 0.3, 1.1 - 0.9 * s, f) end},
	fauxhawk = {layer = 0.3, lock = 0.85, sub = 0.8, wave = 0.04, turns = 2, uneven = 0.3, fly = 0.03, root = 10, tip = 6,
		size = function(x, y, z) return 0.13 + 0.2 * ramp(-0.2, 0.5, z) + 2.3 * ramp(0.62, 0.08, abs(y)) * ramp(0.0, 0.6, z) end,
		flow = function(x, y, z, s) local strip = ramp(0.7, 0.4, abs(y)) * ramp(0.05, 0.45, z) local a, b, c = whorl(x, y, z, 0.7)
			return mix(a, 0.9 * x + 0.35 - 0.7 * s, strip), mix(b, -1.1 * y * s, strip), mix(c + 0.2, 0.9 * z + 0.4, strip) end},
	bald = {layer = 0, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0, fly = 0, root = 20, tip = 20, size = function() return 0 end, flow = short},
	induction = {layer = 0.1, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0.1, fly = 0, root = 20, tip = 20, size = function() return 0.07 end, flow = short},
	buzz = {layer = 0.2, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0.1, fly = 0, root = 20, tip = 20,
		size = function(x, y, z) return 0.09 + 0.21 * ramp(-0.6, 0.4, z) end, flow = short},
	skinfade = {layer = 0.2, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0.1, fly = 0, root = 20, tip = 20,
		size = function(x, y, z) return 0.34 * ramp(-0.2, 0.6, z) end, flow = short},
	crewcut = {layer = 0.2, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0.1, fly = 0, root = 20, tip = 20, fuzz = 1.6, lift = 1,
		size = function(x, y, z) return faded(z, 0.4) + onTop(x, z, 0.25, 0.8) * (0.6 + 0.35 * ramp(0, 0.6, x)) end, flow = swept(0.5, 0.35, 0.9, 0.6)},
	caesar = {layer = 0.2, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0.1, fly = 0, root = 20, tip = 20, fuzz = 1.6,
		size = function(x, y, z) return faded(z, 0.5) + onTop(x, z, 0.2, 0.7) end, flow = swept(1.4, 0, 0.3, 0.2)},
	frenchcrop = {fine = 1.6, seg = 9, layer = 0.35, hug = 0.3, lock = 0.7, sub = 0.8, wave = 0.05, turns = 2, uneven = 0.25, fly = 0.03, root = 8, tip = 4,
		size = function(x, y, z) return faded(z, 0.35) + onTop(x, z, 0.3, 0.65) * 1.9 end, flow = swept(1.4, 0.1, 0.5, 0.4, 0.45)},
	flattop = {layer = 0.2, lock = 0.1, sub = 0.3, wave = 0.02, turns = 2, uneven = 0.03, fly = 0, root = 14, tip = 12, flat = 4.75,
		size = function(x, y, z) return faded(z, 0.4) + onTop(x, z, 0.3, 0.6) * 2.6 end, flow = function(x, y, z) local f = turned(x, z, 0.25)
			local a, b, c = whorl(x, y, z, 0.6) return mix(a, 0.25 * x, f), mix(b, 0.2 * y, f), mix(c, 1, f) end},
	spiky = {fine = 1.6, seg = 9, layer = 0.3, lock = 0.92, sub = 0.75, wave = 0.02, turns = 1, uneven = 0.35, fly = 0.02, root = 10, tip = 7,
		size = function(x, y, z) return faded(z, 0.6) + onTop(x, z, 0.15, 0.65) * 1.7 end,
		flow = function(x, y, z, s) local a, b, c = whorl(x, y, z, 0.5) local f = turned(x, z, 0.25) return mix(a, 0.6 * x + 0.25, f), mix(b, 0.7 * y, f), mix(c, 1, f) end},
	bedhead = {fine = 1.6, seg = 9, layer = 0.5, lock = 0.85, sub = 0.8, wave = 0.12, turns = 3, uneven = 0.4, fly = 0.08, root = 7, tip = 3, messy = 0.9,
		size = function(x, y, z) return 0.2 + 1.5 * ramp(-0.5, 0.35, z) + onTop(x, z, 0.3, 0.7) * 1.3 end, flow = swept(0.5, 0.2, 0.9, 0.5)},
	pompadour = {layer = 0.4, lock = 0.5, sub = 0.8, wave = 0.04, turns = 1.5, uneven = 0.15, fly = 0.02, root = 9, tip = 5,
		size = function(x, y, z) return faded(z, 0.55) + onTop(x, z, 0.3, 0.65) * (1.6 + 2.4 * ramp(-0.3, 0.6, x)) end,
		flow = function(x, y, z, s) local a, b, c = whorl(x, y, z, 0.6) local f = turned(x, z, 0.3)
			return mix(a, 0.7 - 2.6 * s, f), mix(b, 0.15 * y, f), mix(c, 1.25 - 1.5 * s, f) end},
	sidepart = {fine = 1.6, layer = 0.4, hug = 0.35, lock = 0.45, sub = 0.8, wave = 0.04, turns = 1.5, uneven = 0.12, fly = 0.02, root = 8, tip = 4, part = -0.35,
		size = function(x, y, z) return faded(z, 0.55) + onTop(x, z, 0.25, 0.65) * 2.4 end,
		flow = function(x, y, z, s, rx, ry, rz) local a, b, c = whorl(x, y, z, 0.6) local f = turned(rx, rz, 0.35)
			local side = ry < -0.35 and -1 or 1 return mix(a, 0.1 - 0.7 * s, f), mix(b, side * 1.2, f), mix(c - 0.4, 0.75 * (1 - s) - 0.9 * s, f) end},
	sideswept = {layer = 0.4, hug = 0.25, lock = 0.6, sub = 0.8, wave = 0.06, turns = 1.5, uneven = 0.2, fly = 0.03, root = 7, tip = 3.5,
		size = function(x, y, z) return faded(z, 0.25) + onTop(x, z, 0.38, 0.62) * 3.2 end, flow = swept(0.75, 1.1, 0.9, 0.7, 0.4)},
	undercut = {layer = 0.5, hug = 0.35, lock = 0.55, sub = 0.8, wave = 0.05, turns = 1.2, uneven = 0.2, fly = 0.02, root = 7, tip = 2.5,
		size = function(x, y, z) return faded(z, 0.2) + onTop(x, z, 0.42, 0.54) * 4.6 end,
		flow = function(x, y, z, s, rx, ry, rz) local a, b, c = whorl(x, y, z, 0.6) local f = onTop(rx, rz, 0.4, 0.5)
			return mix(a, -1.3, f), mix(b, 0.1 * y, f), mix(c, 0.35 * (1 - s) ^ 5 - 0.3 * ramp(0, -0.6, x), f) end},
	longslick = {layer = 0.55, hug = 0.4, lock = 0.55, sub = 0.8, wave = 0.07, turns = 1.2, uneven = 0.15, fly = 0.03, root = 5, tip = 1, cut = -8,
		size = long(15), flow = function(x, y, z, s) local b = ramp(0.0, -0.7, x) local d = ramp(0.35, -0.2, z)
			return -1.2 + 1.1 * b, -0.3 * y * b, 0.25 * (1 - s) ^ 6 * ramp(0, 0.6, x) - 0.9 * d - 1.6 * b end},
	mohawk = {layer = 0.2, lock = 0.8, sub = 0.8, wave = 0.03, turns = 2, uneven = 0.2, fly = 0.02, root = 11, tip = 6,
		size = function(x, y, z) return 0.05 + 0.12 * ramp(-0.2, 0.5, z) + 4.2 * ramp(0.32, 0.12, abs(y)) * ramp(-0.35, 0.3, z) end,
		flow = function(x, y, z, s) local strip = ramp(0.42, 0.25, abs(y)) local a, b, c = whorl(x, y, z, 0.7)
			return mix(a, x - 0.35 * s, strip), mix(b, -0.6 * y, strip), mix(c, z + 0.15, strip) end},
	skullet = {layer = 0.5, hug = 0.4, lock = 0.7, sub = 0.85, wave = 0.1, turns = 2, uneven = 0.2, fly = 0.04, root = 6, tip = 1.4,
		size = function(x, y, z) local nape = ramp(0.15, -0.5, x) * ramp(0.4, 0.05, z) return max(0.06 + 0.12 * ramp(0, 0.6, z), 6.5 * nape) end,
		flow = function(x, y, z, s) local a, b, c = whorl(x, y, z, 0.6) return a, b * 0.6, c - 0.8 end},
	shag = {layer = 0.75, hug = 0.3, lock = 0.8, sub = 0.85, wave = 0.2, turns = 2.6, uneven = 0.5, fly = 0.06, root = 6, tip = 1.6, messy = 0.35, cut = bangsCut(-6.3, -0.3), seg = 16,
		size = function(x, y, z) return 4 + 6 * ramp(0.75, 0.1, z) end, flow = withBangs(drape(0, 0.5))},
	centerpart = {layer = 0.65, hug = 0.45, lock = 0.65, sub = 0.8, wave = 0.14, turns = 1.6, uneven = 0.18, fly = 0.03, root = 5, tip = 1.6, cut = -4.2, part = 0,
		size = long(12), flow = drape(0, 1)},
	pixie = {fine = 1.6, seg = 9, layer = 0.5, hug = 0.4, lock = 0.7, sub = 0.8, wave = 0.06, turns = 2, uneven = 0.35, fly = 0.04, root = 7, tip = 3, messy = 0.25,
		size = function(x, y, z) return 0.3 + 1.6 * ramp(-0.55, 0.3, z) + onTop(x, z, 0.25, 0.7) * 1.7 end, flow = swept(0.9, 0.9, 0.5, 0.5)},
	bob = {layer = 0.6, hug = 0.4, lock = 0.4, sub = 0.75, wave = 0.05, turns = 0.8, uneven = 0.04, fly = 0.02, cut = -4.6, root = 4.5, tip = 1.4, part = 0, size = long(12), flow = drape(0, 0.7)},
	lob = {layer = 0.5, hug = 0.5, lock = 0.45, sub = 0.75, wave = 0.05, turns = 0.8, uneven = 0.05, fly = 0.03, cut = -6.2, root = 4, tip = 1, part = -0.25, size = long(14), flow = drape(-0.25, 0.7)},
	longstraight = {layer = 0.4, hug = 0.6, lock = 0.45, sub = 0.75, wave = 0.05, turns = 0.6, uneven = 0.06, fly = 0.03, cut = -12, seg = 16, root = 3.5, tip = 0.7, part = 0, size = long(20), flow = drape(0, 0.7)},
	bangs = {layer = 0.45, hug = 0.55, lock = 0.5, sub = 0.75, wave = 0.06, turns = 1, uneven = 0.08, fly = 0.03, fringe = true, cut = bangsCut(-8, -0.15), root = 4.5, tip = 0.9, size = long(16), flow = withBangs(drape(0, 0.2))},
	longwaves = {layer = 0.75, hug = 0.35, lock = 0.75, sub = 0.85, wave = 0.4, turns = 1.7, seg = 24, uneven = 0.15, fly = 0.065, cut = -11.5, root = 3.5, tip = 0.8, part = -0.25, size = long(20), flow = drape(-0.25, 0.8)},
	bigcurls = {layer = 1.0, hug = 0.2, lock = 0.85, sub = 0.92, wave = 0, coil = 0.34, turns = 6.5, seg = 26, uneven = 0.2, fly = 0.05, cut = -8.5, root = 4, tip = 1.2, part = 0.1, size = long(16), flow = drape(0.1, 0.9)},
	curlybob = {layer = 1.5, lock = 0.85, sub = 0.95, wave = 0, coil = 0.26, turns = 11, seg = 26, uneven = 0.2, fly = 0.06, root = 5, tip = 2,
		size = function(x, y, z) return 1.0 + 2.4 * ramp(-0.65, -0.2, z) + 1.4 * ramp(-0.2, 0.6, z) end,
		flow = function(x, y, z, s, rx, ry, rz) local a, b, c = whorl(x, y, z, 0.6) return 0.95 * x + 0.3 * a, 1.05 * y + 0.4 * b, 0.8 * z + 0.3 * c - 0.7 * s end},
	afro = {layer = 0.3, lock = 0.3, sub = 0.5, wave = 0, coil = 0.15, turns = 15, seg = 22, uneven = 0.1, fly = 0.03, root = 7, tip = 4.5, dense = 1.15, wide = 0.75,
		size = function(x, y, z) return 0.5 + 1.7 * ramp(-0.65, -0.15, z) + 1.2 * ramp(-0.3, 0.6, z) end, flow = function(x, y, z) return x, y, z + 0.12 end},
	coils = {layer = 0.3, lock = 0.6, sub = 0.8, wave = 0, coil = 0.11, turns = 24, seg = 14, uneven = 0.2, fly = 0.03, root = 9, tip = 6, dense = 1.2, wide = 0.75,
		size = function(x, y, z) return faded(z, 0.3) + onTop(x, z, 0.28, 0.62) * 1.5 end, flow = function(x, y, z) return x, y, z + 0.2 end},

	ponytail = {layer = 0.2, lock = 0.6, sub = 0.8, wave = 0.08, turns = 1.2, uneven = 0.12, fly = 0.03, root = 5, tip = 1, seg = 18, ties = {{BACK, len = 7, wide = 0.42}}, size = long(9), flow = short},
	highpony = {layer = 0.2, lock = 0.6, sub = 0.8, wave = 0.14, turns = 1.4, uneven = 0.12, fly = 0.03, root = 5, tip = 0.9, seg = 20, ties = {{CROWN, len = 9.5, wide = 0.5}}, size = long(11), flow = short},
	sidepony = {layer = 0.25, lock = 0.6, sub = 0.8, wave = 0.12, turns = 1.4, uneven = 0.12, fly = 0.03, root = 5, tip = 2.4, seg = 20, ties = {{{-0.55, 0.75, -0.3}, len = 8, wide = 0.45}}, size = long(10), flow = short},
	ponybangs = {layer = 0.3, lock = 0.6, sub = 0.8, wave = 0.12, turns = 1.4, uneven = 0.12, fly = 0.04, root = 5, tip = 1, seg = 18, ties = {{CROWN, len = 7.5, wide = 0.45}}, free = isFringe, cut = bangsCut(nil, -0.15), size = long(9), flow = withBangs(short)},
	bun = {layer = 0.2, lock = 0.5, sub = 0.8, wave = 0.04, turns = 1, uneven = 0.05, fly = 0.03, root = 12, tip = 10, seg = 24, ties = {{{-0.92, 0, 0.12}, ball = 1.05}}, size = long(9), flow = short},
	topknot = {layer = 0.2, lock = 0.5, sub = 0.8, wave = 0.04, turns = 1, uneven = 0.05, fly = 0.03, root = 12, tip = 10, seg = 24, ties = {{UP, ball = 1.1}}, size = long(9), flow = short},
	manbun = {layer = 0.2, lock = 0.5, sub = 0.8, wave = 0.04, turns = 1, uneven = 0.05, fly = 0.02, root = 12, tip = 10, seg = 24, ties = {{{-0.7, 0, 0.72}, ball = 0.8}}, free = function(x, y, z) return crown(x, z) < 0.45 end,
		size = function(x, y, z) return crown(x, z) < 0.45 and faded(z, 0.25) or 8 end, flow = short},
	twinbuns = {layer = 0.2, lock = 0.5, sub = 0.8, wave = 0.04, turns = 1, uneven = 0.05, fly = 0.03, root = 12, tip = 10, seg = 24, ties = {{{-0.2, -0.62, 0.75}, ball = 0.9}, {{-0.2, 0.62, 0.75}, ball = 0.9}}, size = long(8), flow = short},
	pigtails = {layer = 0.25, lock = 0.6, sub = 0.8, wave = 0.12, turns = 1.4, uneven = 0.1, fly = 0.03, root = 5, tip = 1, seg = 18, ties = {{{-0.3, -0.9, 0.05}, len = 6.5, wide = 0.42}, {{-0.3, 0.9, 0.05}, len = 6.5, wide = 0.42}}, size = long(9), flow = short},
	halfup = {layer = 0.5, hug = 0.4, lock = 0.7, sub = 0.85, wave = 0.24, turns = 1.7, seg = 24, uneven = 0.12, fly = 0.04, cut = -9.5, root = 5, tip = 1, ties = {{UP, ball = 0.85}}, free = function(x, y, z) return z < 0.45 + 0.08 * sin(y * 61 + x * 47) and x < 0.4 end, size = long(16), flow = drape(0, 0.6)},

	cornrows = {layer = 0.05, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0, fly = 0, root = 7, tip = 1.5, seg = 48, rows = {count = 13, spread = 80, rope = 0.23, tail = 3.5}, size = function() return 0 end, flow = short},
	cornrowsfade = {layer = 0.05, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0, fly = 0, root = 8, tip = 3, seg = 40, rows = {count = 8, spread = 40, rope = 0.22, tail = 1.2},
		size = function(x, y, z) return z < 0.55 and faded(z, 0.15) or 0 end, flow = short},
	dutchbraids = {layer = 0.1, hug = 0.7, lock = 0.15, sub = 0.35, wave = 0.02, turns = 1, uneven = 0.05, fly = 0.01, fine = 1.6, root = 5, tip = 1, seg = 10, rows = {count = 2, seg = 56, spread = 33, rope = 0.5, tail = 8}, part = 0,
		size = function(x, y, z) return 0.4 + 2.4 * ramp(-0.6, -0.1, z) end,
		flow = function(x, y, z, s) local side = y < 0 and -1 or 1 local to = side * 0.52 - y
			return -0.6 - 0.8 * ramp(0.3, -0.4, z), to * 2.4, -to * side * 2 * ramp(-0.9, 0, z) * (abs(y) < 0.52 and 0.6 or 1) end},
	boxbraids = {layer = 0.3, hug = 0.3, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0.08, fly = 0, root = 5, tip = 1, seg = 44, cut = -7.8, rope = 0.15, braid = true, locks = 125, part = 0, size = long(17), flow = drape(0, 0.8)},
	locs = {layer = 0.35, hug = 0.25, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0.2, fly = 0, root = 5, tip = 1.3, seg = 22, cut = -6.5, rope = 0.2, locks = 105, part = 0, size = long(14), flow = drape(0, 0.8)},
	shortlocs = {layer = 0.3, lock = 0, sub = 0, wave = 0, turns = 0, uneven = 0.25, fly = 0, root = 8, tip = 4, seg = 12, rope = 0.17, locks = 75,
		size = function(x, y, z) return faded(z, 0.25) + onTop(x, z, 0.38, 0.58) * 2.6 end,
		flow = function(x, y, z, s) return x * 0.8 + 0.2, y, z * (1 - s) + 0.3 - 1.0 * s end},
}

-- 1 straight, 2 wavy, 3 curly, 4 coily
local TYPES = {
	{wave = 0.02, coil = 0, turns = 1},
	{wave = 0.32, coil = 0, turns = 1.9, seg = 20, lock = 0.7},
	{wave = 0, coil = 0.25, turns = 10, seg = 26, lock = 0.82, sub = 0.93},
	{wave = 0, coil = 0.13, turns = 22, seg = 26, lock = 0.6, sub = 0.85, fly = 0.05},
}
function G.Style(name, kind)
	local st, t = G.Styles[name] or G.Styles.slickback, TYPES[kind]
	local out = {}
	for k, v in pairs(st) do out[k] = v end
	if t and not (st.rope or st.rows) then
		for k, v in pairs(t) do out[k] = k == "seg" and max(v, st.seg or 12) or v end
	end
	if out.coil == 0 then out.coil = nil elseif t and t.coil > 0 then out.fuzz = nil end
	out.size = function(x, y, z) return min(st.size(x, y, z), burns(x, z)) end
	return out
end

-- beards. m = mustache, h = beside the mouth, s = soul patch, c = chin, j = jaw, b = sideburns, all = everything short
G.Beards = {
	fiveoclock = {all = 0.07, d = 0.55}, shortstubble = {all = 0.12, d = 0.8}, heavystubble = {all = 0.22},
	shapedstubble = {all = 0.17, line = 0.45, sharp = true}, designerstubble = {all = 0.14, line = 0.1, m = 0.18, c = 0.25, sharp = true},
	lightgrowth = {all = 0.3, d = 0.7, patchy = 0.35}, mediumgrowth = {all = 0.45, line = 0.9, m = 0.45}, heavygrowth = {all = 0.7, line = 1, m = 0.55, c = 0.9},
	teen = {all = 0.13, d = 0.3, patchy = 0.55, m = 0.22}, patchybeard = {all = 0.45, d = 0.75, patchy = 0.5, m = 0.4, c = 0.6},

	chevron = {m = 0.6}, pencil = {m = 0.17, mt = 0.24, sharp = true}, lampshade = {m = 0.42, mw = 0.95, sharp = true}, painter = {m = 0.4, mt = 0.42, mw = 1.3},
	walrus = {m = 1.2, mw = 1.4, over = 0.6, h = 0.8, hz = -4}, bandit = {m = 0.7, mw = 1.3, over = 0.1, h = 0.65, hz = -4.9}, wispy = {m = 0.3, d = 0.35},
	hipster = {m = 0.55, mw = 1.25, wax = "hipster"}, handlebar = {m = 0.6, mw = 1.25, wax = "handlebar"}, imperial = {m = 0.55, mw = 1.25, wax = "imperial"},
	english = {m = 0.45, mw = 1.2, mt = 0.45, wax = "english"}, dali = {m = 0.3, mw = 1.1, mt = 0.3, wax = "dali"}, fumanchu = {m = 0.35, mw = 1.2, mt = 0.45, wax = "fumanchu"},
	halfhorseshoe = {m = 0.5, h = 0.45, hz = -4.7}, cowboyhorseshoe = {m = 0.7, h = 0.8, hz = -6}, beardstache = {all = 0.17, line = 0.8, m = 0.65},
	horseshoegrowth = {all = 0.15, m = 0.55, h = 0.6, hz = -5.7},

	soulpatch = {s = 0.45, sw = 0.3}, royale = {m = 0.45, s = 0.55, c = 0.5, cw = 0.42, ct = -5}, chinpatch = {c = 0.55, cw = 0.75, ct = -5.1},
	halfhorseshoechin = {m = 0.45, h = 0.4, hz = -4.7, c = 0.8, s = 0.4}, goatee = {m = 0.45, h = 0.5, c = 0.85, s = 0.4},
	goateegrowth = {all = 0.14, m = 0.45, h = 0.5, c = 0.8, s = 0.4}, doorknocker = {m = 0.6, h = 0.7, c = 1.7, s = 0.45},
	vandyke = {m = 0.45, mw = 1.2, wax = "hipster", s = 0.55, c = 1.9, cw = 0.85, ct = -4.75, point = 0.75}, anchor = {m = 0.35, mt = 0.4, s = 0.5, sw = 0.24, c = 0.6, cw = 1.35, ct = -5.25, sharp = true},
	balbo = {m = 0.5, mw = 1.2, s = 0.55, sw = 0.42, c = 0.9, cw = 1.55, ct = -4.85}, goatpatch = {c = 2.6, cw = 0.7, ct = -5.2, point = 0.6},
	patchygoatee = {all = 0.1, m = 0.35, c = 0.6, patchy = 0.45}, patchyhorseshoe = {all = 0.1, m = 0.4, h = 0.4, hz = -5.7, c = 0.6, patchy = 0.4},
	chinapron = {m = 0.17, mt = 0.24, c = 0.8, j = 0.4, line = -0.15, sharp = true}, chinstrap = {j = 0.22, line = -0.25, c = 0.22, ct = -5.45, sharp = true},
	chincurtain = {j = 1.1, b = 0.4, line = 0.05, c = 1.5, ct = -5.1, n = true}, amish = {j = 2.1, b = 0.6, line = 0.35, c = 3.6, ct = -4.9, n = true},
	neckbeard = {neck = 0.75, d = 0.85, wild = 0.6},

	muttonchops = {j = 0.9, b = 0.7, line = 1, nochin = true}, friendlychops = {j = 0.9, b = 0.7, line = 1, nochin = true, m = 0.7, h = 0.7, hz = -4.6},
	shortboxed = {j = 0.32, b = 0.22, line = 0.4, c = 0.42, m = 0.36, h = 0.36, s = 0.3, sharp = true}, boxedbeard = {j = 0.6, b = 0.35, line = 0.5, c = 0.9, m = 0.5, h = 0.55, s = 0.45, sharp = true},
	fullbeard = {j = 0.95, b = 0.5, line = 0.75, c = 1.3, m = 0.65, h = 0.75, s = 0.55, n = true}, scruffy = {j = 1.1, b = 0.55, line = 1, c = 1.5, m = 0.8, over = 0.12, h = 0.9, s = 0.6, n = true, wild = 1, patchy = 0.15},
	ducktail = {j = 0.7, b = 0.4, line = 0.6, c = 2.7, m = 0.6, h = 0.8, s = 0.5, n = true, point = 0.85}, forked = {j = 1.0, b = 0.5, line = 0.8, c = 3.4, m = 0.7, h = 1.0, s = 0.6, n = true, fork = 0.85},
	chinpuff = {j = 1.1, b = 0.5, line = 0.85, c = 2.2, m = 0.65, h = 0.9, s = 0.55, n = true}, garibaldi = {j = 1.7, b = 0.7, line = 1, c = 2.3, m = 0.75, h = 1.3, s = 0.6, n = true, cut = -7.6},
	verdi = {j = 1.5, b = 0.6, line = 0.8, c = 2.2, m = 0.55, mw = 1.25, wax = "handlebar", h = 0.9, s = 0.6, n = true, cut = -7.4},
	chevronwoodsprite = {j = 1.8, b = 0.7, line = 1, c = 3.6, m = 0.75, h = 1.3, s = 0.6, n = true, point = 0.5}, horseshoewoodsprite = {j = 1.6, b = 0.6, line = 0.9, c = 3.8, m = 0.85, h = 1.7, s = 0.6, n = true},
	viking = {j = 1.6, b = 0.7, line = 1, c = 1.7, m = 0.8, over = 0.1, h = 1.3, s = 0.6, n = true, point = 0.6, plaits = {{y = 0, len = 3.4, rope = 0.34}}},
	twinbraids = {j = 1.7, b = 0.7, line = 1, c = 1.9, m = 0.8, over = 0.1, h = 1.4, s = 0.6, n = true, fork = 0.7, plaits = {{y = -0.62, len = 3, rope = 0.26}, {y = 0.62, len = 3, rope = 0.26}}},
	lumberjack = {j = 2.7, b = 0.8, line = 1.1, c = 5.5, m = 0.95, over = 0.1, h = 2.6, s = 0.8, n = true, wild = 0.3},
	wizard = {j = 4, b = 0.9, line = 1.1, c = 10, m = 1.2, over = 0.15, h = 5, s = 1, n = true, point = 0.35, wax = "wizard"},
}
-- waxed mustache shapes, x y z from under the nose outwards
local WAX = {
	hipster = {4.75, 0.1, -3.4, 4.6, 0.7, -3.5, 4.15, 1.35, -3.68, 3.85, 1.85, -3.5, 3.85, 1.95, -3.1, 3.9, 1.8, -2.85},
	handlebar = {4.75, 0.1, -3.4, 4.6, 0.7, -3.55, 4.15, 1.4, -3.85, 3.8, 2.1, -3.8, 3.7, 2.45, -3.3, 3.8, 2.25, -2.8, 3.95, 1.85, -2.8, 4, 1.75, -3.1},
	imperial = {4.75, 0.1, -3.4, 4.6, 0.7, -3.5, 4.05, 1.4, -3.55, 3.7, 1.9, -3.2, 3.5, 2.15, -2.6},
	english = {4.75, 0.1, -3.45, 4.6, 0.7, -3.55, 4.1, 1.3, -3.65, 3.7, 1.9, -3.68, 3.3, 2.45, -3.62},
	dali = {4.75, 0.1, -3.45, 4.6, 0.7, -3.52, 4.05, 1.35, -3.5, 3.75, 1.85, -3.05, 3.7, 2.1, -2.3, 3.8, 2.1, -1.5},
	fumanchu = {4.75, 0.1, -3.4, 4.55, 0.75, -3.55, 4.15, 1.25, -3.95, 4.2, 1.35, -5, 4.35, 1.25, -6.3, 4.4, 1.2, -7.8},
	wizard = {4.75, 0.1, -3.4, 4.6, 0.7, -3.6, 4.15, 1.3, -4.1, 4.2, 1.45, -5, 4.45, 1.3, -6.5, 4.5, 1.15, -8},
}
local function along(line, u)
	local n = #line / 3 - 1
	u = max(0, min(0.9999, u)) * n
	local i, x, y, z = floor(u), 0, 0, 0
	local t = u - i
	local w = {-0.5 * t + t * t - 0.5 * t ^ 3, 1 - 2.5 * t * t + 1.5 * t ^ 3, 0.5 * t + 2 * t * t - 1.5 * t ^ 3, -0.5 * t * t + 0.5 * t ^ 3}
	for k = -1, 2 do
		local o, m = max(0, min(n, i + k)) * 3, w[k + 2]
		x, y, z = x + line[o + 1] * m, y + line[o + 2] * m, z + line[o + 3] * m
	end
	return x, y, z
end

function G.Beard(name)
	local B = G.Beards[name]
	if not B then return end
	local wax, over = WAX[B.wax], B.over or 0
	local fade = B.sharp and 7 or 2.6
	-- no ifs in here, luajit compiles every way through on its own and then gives up
	local function above(v) return min(1, max(0, v) * 1e30) end
	local function put(len, edge, on, l, e, k)
		return max(len, on * above(e) * l * (0.6 + 0.4 * min(1, e * 2.5))), max(edge, on * min(1, e * k))
	end
	local M, H, S, C, J, ALL, NECK, line = B.m, B.h, B.s, B.c, B.j, B.all, B.neck, B.line or 1
	local MT, MW, HZ, SW, CW, CT, CJ, sides, low = B.mt, B.mw or 1.2, B.hz or -5.9, B.sw or 0.36, B.cw or 1.3, B.ct or -4.45, B.ct or 0, B.nochin and 1.45 or 0, B.n and -6.3 or -5.55
	local slope, bare, burns = B.n and 0 or 0.12, NECK and 0 or 1, J or B.b or ALL and line > 0.3
	local function area(px, py, pz)
		local y = abs(py)
		local lip = -3.62 - 0.25 * max(0, y - 0.45) -- top of his lip
		local top = -2.96 - 0.12 * y - 0.4 * max(0, y - 0.6)
		local on = above(min(px + 0.4, -0.2 - pz, pz + 6.6)) * (1 - bare * above(min(2.5 - px, 1.2 - y, -5.7 - pz)))
			* (1 - above(min(px - 2, 1.12 - y, pz + 4.31, lip - pz))) -- no hair on the lips
		local front, len, edge = on * above(px - 2.4), 0, 0
		if M then len, edge = put(len, edge, front, min(M, 0.16 + over + 1.1 * (pz - lip) + 0.6 * ramp(0.45, 1.1, y)), min((MT and min(top, lip + MT * (1 - 0.35 * y)) or top) - pz, pz - lip + 0.06, MW - y) * (0.45 + 0.55 * above(y - 0.08)), fade * 1.8) end
		if H then len, edge = put(len, edge, front, H, min(y - 0.95, 1.6 - y, -3.3 - pz, pz - HZ), fade * 1.5) end
		if S then len, edge = put(len, edge, front, S, min(SW * (1 + 0.5 * (-4.6 - pz)) - y, -4.31 - pz, pz + 5.2), fade * 1.8) end
		if C then len, edge = put(len, edge, front, C, min(CW - y - 0.25 * max(0, -4.9 - pz), CT - pz + 0.12 * y, pz + 6.4), fade * 1.2) end
		local cheek = mix(-4.9, -2.55 - 0.42 * max(0, px - 0.6), line) + 0.15
		if burns then cheek = cheek + 0.8 * max(0, 1.7 - px) ^ 2 end -- sideburns
		if J or ALL then
			local back = 0.55 - 0.35 * ramp(-4, -5, pz)
			local neck = low - slope * px + 0.7 * ramp(1.3, 0, px)
			local side, jaw = min(cheek - pz, pz - neck, px - back, y - sides), on * max(above(y - 0.9), above(min(-4.5, CJ) - pz))
			if J then len, edge = put(len, edge, jaw, J, side, fade) end
			if ALL then len, edge = put(len, edge, jaw, ALL, side, fade) end
		end
		if NECK then len, edge = put(len, edge, on, NECK, min(-5.35 - 0.1 * px - pz, pz + 6.5, px + 0.2), fade) end
		if ALL then len, edge = put(len, edge, front * above(1.3 - y), ALL, min(top - pz, 1), fade) end
		if burns then
			local up = ramp(-2.6, -0.5, pz)
			len, edge = put(len, edge, on, (B.b or J or ALL) * (1 - 0.6 * up), min(px - 0.45, 1.3 - 0.22 * up - px, pz + max(3.4, 0.3 - cheek), (-0.35 - pz) * 0.5) * (1 - 0.4 * up), fade * 1.5)
		end
		return len, edge
	end
	local function comb(p, n, look)
		local x, y, z = p[1], p[2], p[3]
		local side = y < 0 and -1 or 1
		if wax and z > -3.95 and abs(y) < 1.4 then
			local from, a, b = 0.55 * ramp(0, 1.5, abs(y)), random() * 6.2832, 0.1 * sqrt(random())
			local cx, cy, cz = along(wax, from)
			for i = 1, n do
				local s = i / n
				local qx, qy, qz = along(wax, from + (1 - from) * s * 0.995)
				local loose = 1 - ramp(0, 0.6, s)
				local thick = b * (1 - 0.8 * s)
				p[i * 3 + 1], p[i * 3 + 2], p[i * 3 + 3] = qx + (x - cx) * loose + cos(a) * thick, qy * side + (y - cy * side) * loose, qz + (z - cz) * loose + sin(a) * thick
			end
		elseif (B.point or B.fork) and z < -4.3 and x > 1 then
			local k = (B.point or B.fork) * ramp(0.4, 1.4, x)
			for i = 1, n do
				local w = k * ramp(0.05, 1, i / n) ^ 0.8
				p[i * 3 + 1] = mix(p[i * 3 + 1], 3.9, w)
				p[i * 3 + 2] = mix(p[i * 3 + 2], B.fork and side * 0.75 or 0, w)
			end
		end
		for i = 1, n do
			local a, b, c, l = norm(p[i * 3 + 1], p[i * 3 + 2], p[i * 3 + 3])
			local need = look(a, b, c) + 0.06
			if l < need then p[i * 3 + 1], p[i * 3 + 2], p[i * 3 + 3] = a * need, b * need, c * need end
		end
	end
	return {
		layer = 0.12, hug = 0, lock = 0.4, sub = 0.6, wave = 0.09, turns = 4.5, uneven = 0.35, fly = 0.12 + 0.2 * (B.wild or 0), root = wax and 11 or 8, tip = wax and 8 or 3.5, seg = 9,
		fuzz = 1.45, cut = B.cut, beard = true, dense = B.d or 1, many = max(B.all or 0, B.m or 0, B.j or 0, B.c or 0, B.neck or 0) < 0.26 and 1.6 or 1, patchy = B.patchy or 0, wild = B.wild or 0, region = area, waxed = wax and (B.mt and 1 or 3), comb = comb, plaits = B.plaits, braid = B.plaits and true,
		size = function(x, y, z, d) return (area(x * d, y * d, z * d)) end,
		mask = function(x, y, z, d) local _, e = area(x * d, y * d, z * d) return e - 0.25 end,
		flow = function(x, y, z, s, rx, ry, rz)
			local side = ry < 0 and -1 or 1
			if rx > 0.45 and rz > -0.67 and abs(ry) < 0.27 then -- mustache
				local out = 0.35 + 1.1 * ramp(0, 0.17, abs(ry))
				return 0.15 * (1 - s), side * out * (1 - min(0.75, 1.3 * over)), -0.75 - 0.5 * s
			end
			local under = ramp(-0.76, -0.92, rz)
			return 0.3 * ramp(0.2, 0.7, rx) * (1 - s) + 0.9 * under, side * (0.22 * (1 - under) - 0.5 * s) * ramp(0, 0.12, abs(ry)), -1
		end,
	}
end

local function fib(i, total) local z = 1 - 2 * (i + 0.5) / total local r, a = sqrt(1 - z * z), i * 2.399963 return r * cos(a), r * sin(a), z end

local function clear(x, y, z, caps, gap)
	for o = 1, #caps, 7 do
		local ox, oy, oz, ux, uy, uz = caps[o], caps[o + 1], caps[o + 2], caps[o + 3] - caps[o], caps[o + 4] - caps[o + 1], caps[o + 5] - caps[o + 2]
		local t = max(0, min(1, ((x - ox) * ux + (y - oy) * uy + (z - oz) * uz) / (ux * ux + uy * uy + uz * uz)))
		local ax, ay, az, l = norm(x - ox - ux * t, y - oy - uy * t, z - oz - uz * t)
		local R = caps[o + 6] + gap
		if l < R then x, y, z = x + ax * (R - l), y + ay * (R - l), z + az * (R - l) end
	end
	return x, y, z
end

-- grow one strand over the head
local function trace(st, look, caps, rx, ry, rz, size, n, out, d)
	local cut = st.cut
	if type(cut) == "function" then cut = cut(rx, ry, rz) end
	local mx, my, mz = 0, 0, 0
	if st.messy then mx, my, mz = (random() - 0.5) * 2 * st.messy, (random() - 0.5) * 2 * st.messy, (random() - 0.5) * st.messy end
	local x, y, z = rx * d, ry * d, rz * d
	local ds, fine = size / n, 24 / n
	local k = 0.55 ^ fine
	local px, py, pz = rx, ry, rz
	out[1], out[2], out[3] = x, y, z
	local count = n
	for i = 1, n do
		local s = (i - 1) / n
		local nx, ny, nz = norm(x, y, z)
		if cut then s = min(1, (i - 1) * ds / cut > -2 and 3 or max(4, d * rz + 7 - cut)) end
		local fx, fy, fz = st.flow(nx, ny, nz, s, rx, ry, rz)
		fx, fy, fz = norm(fx + mx, fy + my, fz + mz)
		local lift = i == 1 and (cut and 0.1 or 0.35) or 0
		px, py, pz = norm(px * k + fx * (1 - k) + nx * lift, py * k + fy * (1 - k) + ny * lift, pz * k + fz * (1 - k) + nz * lift)
		x, y, z = x + px * ds, y + py * ds, z + pz * ds
		local r = sqrt(x * x + y * y + z * z)
		local need = look(x / r, y / r, z / r) + st.layer * min(1, i * ds / (cut and 3.2 or 2.2)) * (0.55 + 0.45 * ramp(-0.3, 0.6, rz)) + 0.02
		-- gravity
		local want = r < need and need or r - (r - need) * (st.hug or 0) * fine * ramp(-0.5, 0, z / r)
		x, y, z = x * want / r, y * want / r, z * want / r
		x, y, z = clear(x, y, z, caps, 0.15 + (st.rope or 0))
		out[i * 3 + 1], out[i * 3 + 2], out[i * 3 + 3] = x, y, z
		if cut and z < cut or st.flat and z > st.flat then count = max(i, 2) break end
	end
	return count
end

-- ponytails and buns
local function gather(st, look, caps, x, y, z, n, out, d)
	local tie, near = nil, -9
	for _, q in ipairs(st.ties) do local a = q[1][1] * x + q[1][2] * y + q[1][3] * z if a > near then tie, near = q, a end end
	local tx, ty, tz = norm(tie[1][1], tie[1][2], tie[1][3])
	local lift, arc = look(tx, ty, tz) + 0.3, floor(n * 0.4)
	out[1], out[2], out[3] = x * d, y * d, z * d
	local a, b = random() * 6.2832, sqrt(random())
	local gx, gy, gz = norm(ty, -tx, 0.001)
	local around = 4 * abs(ty) * max(0, 0.2 - near) -- around the back, not through his neck
	local hx, hy, hz = ty * gz - tz * gy, tz * gx - tx * gz, tx * gy - ty * gx
	local u, v = cos(a) * b, sin(a) * b
	for i = 1, arc do
		local s = i / arc
		local e = s * s * (3 - 2 * s) * 0.35 + s * 0.65
		local qx, qy, qz = norm(mix(x, tx, e) - around * e * (1 - e), mix(y, ty, e), mix(z, tz, e) + 0.3 * around * e * (1 - e))
		local r = mix(look(qx, qy, qz) + st.layer * min(1, s * 4) * (0.5 + b), lift, ramp(0.75, 1, s))
		local w = 0.2 * ramp(0.6, 1, s)
		out[i * 3 + 1], out[i * 3 + 2], out[i * 3 + 3] = qx * r + (gx * u + hx * v) * w, qy * r + (gy * u + hy * v) * w, qz * r + (gz * u + hz * v) * w
	end
	local px, py, pz = tx * lift, ty * lift, tz * lift
	if tie.ball then
		local R = tie.ball * (0.72 + 0.28 * b)
		local cx, cy, cz = px + tx * tie.ball * 0.75, py + ty * tie.ball * 0.75, pz + tz * tie.ball * 0.75
		local turn, tilt = 6.2832 * (1.5 + 0.7 * random()), (random() - 0.5) * 1.3
		for i = arc + 1, n do
			local s = (i - arc) / (n - arc)
			local q = a + s * turn
			local up = -0.75 * tie.ball * (1 - ramp(0, 0.35, s)) + tie.ball * 0.8 * sin(tilt + sin(q * 0.5 + a) * 0.35) * ramp(0, 0.35, s)
			local r = sqrt(max(0.05, R * R - up * up)) * (0.35 + 0.65 * ramp(0, 0.3, s))
			local f, g = cos(q) * r, sin(q) * r
			out[i * 3 + 1], out[i * 3 + 2], out[i * 3 + 3] = cx + gx * f + hx * g + tx * up, cy + gy * f + hy * g + ty * up, cz + gz * f + hz * g + tz * up
		end
		return n
	end
	local len = tie.len * (1 - 0.25 * random())
	local ds, dx, dy, dz = len / (n - arc), norm(tx, ty, tz * 0.6 + 0.35)
	for i = arc + 1, n do
		local s = (i - arc) / (n - arc)
		dx, dy, dz = norm(dx * 0.72, dy * 0.72, dz * 0.72 - 0.32)
		px, py, pz = px + dx * ds, py + dy * ds, pz + dz * ds
		local r = sqrt(px * px + py * py + pz * pz)
		local need = look(px / r, py / r, pz / r) + tie.wide * 0.8
		if r < need then px, py, pz = px * need / r, py * need / r, pz * need / r end
		px, py, pz = clear(px, py, pz, caps, tie.wide * 0.8)
		local w = tie.wide * (0.5 + 1.1 * ramp(0, 0.35, s) - 0.9 * ramp(0.5, 1, s))
		out[i * 3 + 1], out[i * 3 + 2], out[i * 3 + 3] = px + (gx * u + hx * v) * w, py + (gy * u + hy * v) * w, pz + (gz * u + hz * v) * w
	end
	return n
end

-- cornrows and braids
local function row(st, look, caps, angle, n, out)
	local q, first, last = st.rows, nil, nil
	local ca, sa, tilt = cos(angle), sin(angle), 0.42
	local ct, tt = cos(tilt), sin(tilt)
	local function dir(a) local x, r = cos(a), sin(a) local z = r * ca return x * ct, r * sa, z * ct + x * tt * (x < 0 and 1 or 0.4) end
	for i = 0, 80 do
		local x, y, z = norm(dir(i / 80 * 3.0))
		if G.Hairline(x, y, z) > 0.02 then first = first or i last = i elseif first then break end
	end
	if not first or last - first < 10 then return 0 end
	local arc = floor(n * 0.7)
	for i = 0, arc do
		local x, y, z = norm(dir((first + (last - first) * i / arc) / 80 * 3.0))
		local r = look(x, y, z) + q.rope * 0.45
		out[i * 3 + 1], out[i * 3 + 2], out[i * 3 + 3] = x * r, y * r, z * r
	end
	local k = arc * 3
	local px, py, pz = out[k + 1], out[k + 2], out[k + 3]
	local dx, dy, dz = norm(px - out[k - 2], py - out[k - 1], pz - out[k])
	local ds = q.tail / (n - arc)
	for i = arc + 1, n do
		dx, dy, dz = norm(dx * 0.7, dy * 0.7, dz * 0.7 - 0.4)
		px, py, pz = px + dx * ds, py + dy * ds, pz + dz * ds
		px, py, pz = clear(px, py, pz, caps, q.rope)
		out[i * 3 + 1], out[i * 3 + 2], out[i * 3 + 3] = px, py, pz
	end
	return n
end

-- fit a bezier
local function fit(p, n, c, o)
	local s, total = {[0] = 0}, 0
	for i = 1, n do
		local a, b = i * 3, i * 3 - 3
		total = total + sqrt((p[a + 1] - p[b + 1]) ^ 2 + (p[a + 2] - p[b + 2]) ^ 2 + (p[a + 3] - p[b + 3]) ^ 2)
		s[i] = total
	end
	local aa, ab, bb = 1e-9, 0, 1e-9
	local ra, rb = {0, 0, 0}, {0, 0, 0}
	for i = 0, n do
		local t = s[i] / total
		local u = 1 - t
		local b0, b1, b2, b3 = u * u * u, 3 * t * u * u, 3 * t * t * u, t * t * t
		aa, ab, bb = aa + b1 * b1, ab + b1 * b2, bb + b2 * b2
		for a = 1, 3 do
			local r = p[i * 3 + a] - b0 * p[a] - b3 * p[n * 3 + a]
			ra[a], rb[a] = ra[a] + b1 * r, rb[a] + b2 * r
		end
	end
	local det = aa * bb - ab * ab
	for a = 1, 3 do
		c[o + a], c[o + 3 + a], c[o + 6 + a], c[o + 9 + a] = p[a], (ra[a] * bb - rb[a] * ab) / det, (rb[a] * aa - ra[a] * ab) / det, p[n * 3 + a]
	end
	local true_, j = {}, 1
	for k = 0, 48 do
		local d = k / 48 * total
		while j < n and s[j] < d do j = j + 1 end
		local w = max(0, min(1, (d - s[j - 1]) / (s[j] - s[j - 1])))
		for a = 1, 3 do true_[k * 3 + a] = p[j * 3 - 3 + a] + (p[j * 3 + a] - p[j * 3 - 3 + a]) * w end
	end
	return total, true_
end

-- reuse the point tables, garbage collecting them took as long as the hair
local spare = {}
function G.Recycle(rows)
	if not rows then if spare[1] then spare = {} end return end
	for i = #rows, 1, -1 do spare[#spare + 1], rows[i] = rows[i], nil end
end

-- finer map of the face for beards
local function finer(cast, look)
	local map = {}
	for k = 1, 379 * 182 do map[k] = -1 end
	local function corner(k, i, j)
		local z, a = min(0.9999, j / 90 - 1), i / 60
		local r = sqrt(1 - z * z)
		local x, y = r * cos(a), r * sin(a)
		local d = cast(x, y, z) or look(x, y, z)
		map[k] = d
		return d
	end
	return function(x, y, z)
		local u, v = math.atan2(y, x) * 60, (max(-1, z) + 1) * 90
		local i, j = floor(u), floor(v)
		local k = (i + 189) * 182 + j + 1
		local a, b, c, d = map[k], map[k + 182], map[k + 1], map[k + 183]
		if min(a, b, c, d) < 0 then
			if a < 0 then a = corner(k, i, j) end
			if b < 0 then b = corner(k + 182, i + 1, j) end
			if c < 0 then c = corner(k + 1, i, j + 1) end
			if d < 0 then d = corner(k + 183, i + 1, j + 1) end
		end
		if min(a, b, c, d) <= 0 then return 0 end
		u, v = u - i, v - j
		return mix(mix(a, b, u), mix(c, d, u), v)
	end
end

function G.Build(st, look, caps, opt)
	local pause = opt.pause or function() end
	local scale = opt.scale or 1
	local mask, skinAt, fuzzy = st.mask or G.Hairline, opt.skin or look, st.fuzz or st.coil and 0.7 or 1.25
	local function onLip(x, y, z, d) return st.beard and z * d > -3.95 and abs(y * d) < 1.4 and x > 0.4 end
	local function waxed(x, y, z, d) return st.waxed and onLip(x, y, z, d) end
	if st.beard then look = finer(skinAt, look) skinAt = look end
	local h = {ctrl = {}, sim = {}, nb = {}, N = 0, ribbons = 0}
	-- hair on different sides of a parting can't share guides
	local function kind(x, y, z)
		local k = st.part and y < seam(st.part, x) and 1 or 0
		if st.fringe and isFringe(x, y, z) then k = k + 2 end
		if waxed(x, y, z, 5.6) then return y < 0 and 1 or 2 end
		if st.ties and not (st.free and st.free(x, y, z)) then
			local near = -9
			for i, q in ipairs(st.ties) do
				local a = q[1][1] * x + q[1][2] * y + q[1][3] * z
				if a > near then near, k = a, i * 4 end
			end
		end
		return k
	end
	-- guides
	local gd, p = {}, {}
	local total = floor((st.locks or opt.guides or 220) / 0.5)
	local function guide(x, y, z, n, rope)
		local g = #gd + 1
		local len, real = fit(p, n, h.ctrl, (g - 1) * 12)
		gd[g] = {x, y, z, len, random() * 6.2832, 0.8 + 0.4 * random(), real, rope, false, kind(x, y, z)}
	end
	if st.rows then
		for i = 1, st.rows.count do
			local a = ((i - 1) / (st.rows.count - 1) * 2 - 1) * st.rows.spread / 57.2958
			local n = row(st, look, caps, a, 40, p)
			if n > 0 then local x, y, z = norm(p[1], p[2], p[3]) guide(x, y, z, n, st.rows.rope) end
		end
	end
	-- braided beards
	for _, q in ipairs(st.plaits or {}) do
		local x, y, z, n = 4.0, q.y, -6.5, 40
		for i = 0, n do
			p[i * 3 + 1], p[i * 3 + 2], p[i * 3 + 3] = x, y, z
			z = z - q.len / n
			x, y, z = clear(x, y, z, caps, q.rope)
		end
		x, y, z = norm(p[1], p[2], p[3])
		guide(x, y, z, n, q.rope)
	end
	for i = 0, st.waxed and 39 or -1 do -- waxed ones need their own guides
		local x, y, z, d
		for _ = 1, 12 do
			x, y, z = norm(4.4, (i % 2 * 2 - 1) * (0.06 + i * 0.03), -3.1 - 0.5 * random())
			d = look(x, y, z)
			if st.region(x * d, y * d, z * d) > 0 then break end
			d = nil
		end
		if d then
			p[1], p[2], p[3] = x * d, y * d, z * d
			st.comb(p, 24, look)
			guide(x, y, z, 24)
		end
	end
	for i = 0, total - 1 do
		local x, y, z = fib(i, total)
		if i % 16 == 0 then pause() end
		x, y, z = norm(x + (random() - 0.5) * 0.07, y + (random() - 0.5) * 0.07, z + (random() - 0.5) * 0.07)
		local d = look(x, y, z)
		if d > 0 and mask(x, y, z, d) > 0 then
			local size = st.size(x, y, z, d) * scale
			if size >= fuzzy then
				d = skinAt(x, y, z) or d
				local uneven = 1 - st.uneven * random()
				local n = st.ties and not (st.free and st.free(x, y, z)) and gather(st, look, caps, x, y, z, 32, p, d)
					or trace(st, look, caps, x, y, z, size * uneven, size > 10 and 40 or 24, p, d)
				if st.comb and n > 2 then st.comb(p, n, look) end
				guide(x, y, z, n, st.rope)
			end
		end
	end
	local N, c = #gd, h.ctrl
	h.N = N
	-- big locks
	if not (st.beard or st.ties or st.rope or st.coil) and st.lock > 0 then
		local lead, own = {}, {}
		for g = 1, N do lead[g] = random() < 0.4 and 0.35 + 0.65 * random() or false end
		for i = 1, N * 12 do own[i] = c[i] end
		for g = 1, N do
			if g % 16 == 0 then pause() end
			local best, to, o, q = 0.35, nil, (g - 1) * 12, gd[g]
			for j = 1, N do if lead[j] and not lead[g] then
				local e = gd[j]
				local d = (q[1] - e[1]) ^ 2 + (q[2] - e[2]) ^ 2 + (q[3] - e[3]) ^ 2 + 0.12 * ((c[o + 10] - own[j * 12 - 2]) ^ 2 + (c[o + 11] - own[j * 12 - 1]) ^ 2 + (c[o + 12] - own[j * 12]) ^ 2)
				if d < best and not q[8] and not e[8] then best, to = d, j end
			end end
			if to then
				local pull, e, a, b = 0.4 * st.lock * lead[to], (to - 1) * 12, q[7], gd[to][7]
				for k = 1, 12 do c[o + k] = c[o + k] + (own[e + k] - c[o + k]) * pull * (k > 9 and 1 or k > 6 and 0.6 or k > 3 and 0.1 or 0) end
				for k = 1, 147 do a[k] = a[k] + (b[k] - a[k]) * pull * ramp(0.1, 1, (k - 1) / 146) end
			end
		end
	end
	for g = 1, N do
		local o = (g - 1) * 12
		for a = 1, 3 do
			local p0, p1, p2, p3 = c[o + a], c[o + 3 + a], c[o + 6 + a], c[o + 9 + a]
			h.sim[o + a], h.sim[o + 9 + a] = p0, p3
			h.sim[o + 3 + a], h.sim[o + 6 + a] = (8 * p0 + 12 * p1 + 6 * p2 + p3) / 27, (p0 + 6 * p1 + 12 * p2 + 8 * p3) / 27
		end
		if g % 16 == 0 then pause() end
		local best, bi = 1e9, g
		for j = 1, N do if j ~= g then
			local q, d = (j - 1) * 12, 0
			for a = 1, 3 do d = d + (c[o + a] - c[q + a]) ^ 2 + 0.5 * (c[o + 9 + a] - c[q + 9 + a]) ^ 2 end
			if d < best then best, bi = d, j end
		end end
		h.nb[g] = bi
	end
	local function at(g, t, a) local o, u = (g - 1) * 12 + a, 1 - t
		return u * u * u * c[o] + 3 * t * u * u * c[o + 3] + 3 * t * t * u * c[o + 6] + t * t * t * c[o + 9] end

	local function real(g, t, a)
		local r, k = gd[g][7], min(47, floor(t * 48))
		return r[k * 3 + a] + (r[k * 3 + 3 + a] - r[k * 3 + a]) * (t * 48 - k)
	end

	-- ribbons
	local V, nv
	-- writing 0s here on purpose, luajit can't compile varargs
	local function put(r, t, a, b, w, ox, oy, oz, half, v, seed, shade, rope)
		nv = nv + 1
		local row = spare[#spare]
		if not row then
			V[nv] = {r, t, a, b, w, ox, oy, oz, half, v, seed, shade, rope or false, 0, 0, 0, 0, 0, 0, 0, 0, 0, false, 0}
			return
		end
		spare[#spare] = nil
		V[nv] = row
		row[1], row[2], row[3], row[4], row[5], row[6], row[7], row[8], row[9], row[10], row[11], row[12], row[13], row[23] = r, t, a, b, w, ox, oy, oz, half, v, seed, shade, rope or false, false
	end
	local want = floor((opt.ribbons or 2600) / 0.42 * (st.beard and 7 * st.many or 1.15 * (st.dense or 1) * (st.many or 1) * (st.fine or 1)))
	local W = 0.21 * (st.wide or 1)
	local bare = st.rope or st.rows and st.rows.count > 2
	local sub = {}
	local fine = st.beard and 3 or st.locks and 2 or st.fine and 3 or 4
	local points = want * fine
	local from, to = 0, points - 1
	if st.beard then from = floor((1 - 0.1) / 2 * points) elseif not st.mask then to = min(to, floor((1 + 0.72) / 2 * points)) end
	-- more hairs where the skin is slanted, the chin came out thin without it
	local function spread(x, y, z, d)
		local e, h = 0.03, sqrt(x * x + y * y)
		local tx, ty = -y / h, x / h
		local a = look(norm(x + tx * e, y + ty * e, z)) / d - 1
		local b = look(norm(x - ty * z * e, y + tx * z * e, z + h * e)) / d - 1
		return min(3.5, d * d / 26 * sqrt(1 + (a * a + b * b) / (e * e))) * (onLip(x, y, z, d) and 1.8 or 1)
	end
	-- 2 or 3 short hairs, each bends its own way
	local wild = st.wild or 0
	local function whisker(x, y, z, skin, len, shade, soft, back)
		local n = opt.plain and 1 or len > 0.6 and 6 or len > 0.25 and 4 or 2
		local px, py, pz = x * skin, y * skin, z * skin
		local fx, fy, fz = norm(st.flow(x, y, z, 0, x, y, z))
		if back then fx, fz = fx - 0.7 * back, fz + 0.7 * back end
		local d = fx * x + fy * y + fz * z
		fx, fy, fz = norm(fx - x * d, fy - y * d, fz - z * d)
		local a, long = (random() + random() - 1) * (0.75 + 0.8 * wild), min(1, len)
		local sx, sy, sz = y * fz - z * fy, z * fx - x * fz, x * fy - y * fx
		local ca, sa, lift = cos(a), sin(a), (0.25 + 0.6 * random()) * (1.15 - 0.5 * long) + (st.lift or 0) * long
		local dx, dy, dz = norm(fx * ca + sx * sa + x * lift, fy * ca + sy * sa + y * lift, fz * ca + sz * sa + z * lift)
		local bend, back = (random() + random() - 1) * (1.1 + 0.9 * wild) * long / n, (1.5 * min(1, lift) + 0.5 * random()) * long / n
		local seed, w = floor(random() * 64) + 64, W * (0.1 + 0.07 * long) * soft
		h.ribbons = h.ribbons + 1
		for k = 0, n do
			local s = k / n
			put(h.ribbons, s, 0, 0, 0, px, py, pz, w * (1 - 0.55 * s * s), s * 0.93, seed, shade, 1)
			local nx, ny, nz = norm(px, py, pz)
			sx, sy, sz = ny * dz - nz * dy, nz * dx - nx * dz, nx * dy - ny * dx
			dx, dy, dz = norm(dx + sx * bend - nx * back, dy + sy * bend - ny * back, dz + sz * bend - nz * back - 0.25 * long / n)
			px, py, pz = px + dx * len / n, py + dy * len / n, pz + dz * len / n
			local a, b, c, l = norm(px, py, pz)
			local need = look(a, b, c) + 0.015 + 0.1 * len * s
			if l < need then px, py, pz = a * need, b * need, c * need end
		end
	end
	local kinds = {}
	for g = 1, N do
		local q = gd[g]
		if not q[8] then
			local list = kinds[q[10]]
			if not list then list = {} kinds[q[10]] = list end
			local n = #list
			list[n + 1], list[n + 2], list[n + 3], list[n + 4] = q[1], q[2], q[3], g
		end
	end
	-- same for every ribbon so it's only done once
	local seg, coil, flat = st.seg or 13, st.coil or 0, st.flat or 1e9
	local ALONG, CROSS, GATHER, SUB, OPEN, WAVE, COIL, THICK, SINK = {}, {}, {}, {}, {}, {}, {}, {}, {}
	for k = 0, seg do
		local s = k / seg
		if st.cut and not st.coil then s = s * (0.7 + 0.3 * s) end
		local on = ramp(0.03, 0.35, s)
		ALONG[k], CROSS[k], GATHER[k], SUB[k], OPEN[k] = s, ramp(0.1, 0.9, s), ramp(0.05, 1, s), 1 - st.sub * ramp(0, 0.65, s), ramp(0, 0.4, s)
		WAVE[k], COIL[k], THICK[k], SINK[k] = st.wave * on, coil * on * (1 - 0.35 * s), (1 - 0.62 * s * s) * (0.55 + 0.45 * ramp(0, 0.12, s)), ramp(0.55, 1, s)
	end
	local P = {}
	local side, tight, small = (st.beard or st.coil) and 0 or 1, st.beard and 0.5 or 1, st.beard and 0.36 or 1
	local function strand(x, y, z, skin, size, edge, seed, shade, rim)
		-- 2 nearest guides
		local a, b, da, db, list = 0, 0, -9, 0.8, kinds[kind(x, y, z)]
		if not list then return end
		for i = 1, #list, 4 do
			local d = list[i] * x + list[i + 1] * y + list[i + 2] * z
			if d > db then
				if d > da then a, b, da, db = list[i + 3], a, d, max(0.8, da) else b, db = list[i + 3], d end
			end
		end
		if a == 0 then return end
		local ga = gd[a]
		local oa, ob = (a - 1) * 12, (b - 1) * 12
		if b == 0 or abs(ga[4] - gd[b][4]) > 0.45 * max(ga[4], gd[b][4]) or (c[oa + 10] - c[ob + 10]) ^ 2 + (c[oa + 11] - c[ob + 11]) ^ 2 + (c[oa + 12] - c[ob + 12]) ^ 2 > 9 then b, db, ob = a, -1, oa end
		local ea, eb = sqrt(max(0, 1 - da * da)), sqrt(max(0, 1 - db * db))
		local w = (b == a or st.ties) and 0 or 0.5 * (ea / max(eb, 1e-6)) ^ 2 * (1 - 0.6 * st.lock)
		local group = floor((st.beard or st.coil) and random() * 3 or random() ^ 1.8 * 4)
		local key = a * 4 + group
		local cl = sub[key]
		if not cl then
			cl = {(random() - 0.5) * 0.7, (random() - 0.5) * 0.7, (random() - 0.5) * 0.7, 1 - st.uneven * random() * 0.7, random() * 6.2832, random()}
			sub[key] = cl
		end
		if not st.beard then shade = (0.9 + 0.2 * cl[6]) * (0.92 + 0.16 * random()) end
		for i = 1, 12 do P[i] = mix(c[oa + i], c[ob + i], w) end
		local ox, oy, oz = x * skin - P[1], y * skin - P[2], z * skin - P[3]
		local fly = st.beard and (random() < st.fly and 0.5 + random() * 0.9 or 0) or random() < 2 * st.fly and 0.3 + 1.1 * random() ^ 2.5 or 0
		local stray, far = random() ^ 4 * (st.coil and 0.3 or 0.7), random() < 0.1 and b ~= a and not st.coil and 0.9 or w
		local tmax = min(1, max(0.35, size / (ga[4] / (1 - st.uneven * 0.5))))
		local wax = waxed(x, y, z, skin)
		if wax then tmax = 1 - 0.7 * random() ^ 1.6 else tmax = min(tmax, cl[4] * (0.9 + 0.1 * random())) end
		if not st.beard then tmax = tmax * (1 - min(0.4, (st.cut and 0.04 or 0.1) + 0.7 * st.uneven) * (0.35 * min(1, ea * 5) + 0.65 * random() ^ 2)) end -- thin tips
		if fly == 0 and random() < 0.15 then tmax = tmax * (0.55 + 0.4 * random()) end
		local len = ga[4] * tmax
		fly = fly * min(1, len / 5)
		local slim = st.beard and 1 or st.fine and 0.3 + 0.5 * ramp(1, 5, len) or 0.4 + 0.45 * ramp(1, 5, len)
		local lock = wax and 0.9 or st.lock
		local phase = ga[5] + cl[5] * 0.15 + (random() - 0.5) * (st.coil and 0.5 or 0.35)
		local turns = st.turns * ga[6] * len / 10 * 6.2832
		local fx, fy, fz = random() - 0.5, random() - 0.5, random() - 0.3
		local id, ra, rb = h.ribbons + 1, ga[7], gd[b][7]
		h.ribbons = id
		local half = W * slim * (fly > 0 and 0.35 or 1) * small * (rim and 0.3 + 0.2 * ramp(0, 0.16, edge) or 1)
		local tone, above, waves, coils = shade * (0.93 + 0.14 * cl[6]), 0.05 + 0.1 * cl[6], 0.8 + 0.4 * cl[6], 0.75 + 0.5 * cl[6]
		local c1, c2, c3, gap, narrow = cl[1], cl[2], cl[3] * tight, min(1, len / 5), (lock > 0.8 and 1 or 0.55) * lock
		local sink, hold = st.hug and fly == 0 and 0.35 * st.layer or 0, lock * (1 - stray)
		local bx, by, bz = x, y, z
		for k = 0, seg do
			local s = ALONG[k]
			local t = s * tmax
			local u, t2 = 1 - t, min(1, t + 0.02)
			local t1 = t2 - 0.02
			local u1, u2 = 1 - t1, 1 - t2
			local b0, b1, b2, b3 = u * u * u, 3 * t * u * u, 3 * t * t * u, t * t * t
			local ex, ey, ez = b0 * P[1] + b1 * P[4] + b2 * P[7] + b3 * P[10], b0 * P[2] + b1 * P[5] + b2 * P[8] + b3 * P[11], b0 * P[3] + b1 * P[6] + b2 * P[9] + b3 * P[12]
			b0, b1, b2, b3 = u2 * u2 * u2 - u1 * u1 * u1, 3 * (t2 * u2 * u2 - t1 * u1 * u1), 3 * (t2 * t2 * u2 - t1 * t1 * u1), t2 * t2 * t2 - t1 * t1 * t1
			local tx, ty, tz = norm(b0 * P[1] + b1 * P[4] + b2 * P[7] + b3 * P[10], b0 * P[2] + b1 * P[5] + b2 * P[8] + b3 * P[11], b0 * P[3] + b1 * P[6] + b2 * P[9] + b3 * P[12])
			local d = bx * tx + by * ty + bz * tz
			bx, by, bz = norm(bx - tx * d, by - ty * d, bz - tz * d)
			local i, e = min(47, floor(t * 48)), mix(w, far, CROSS[k])
			local f = t * 48 - i
			i = i * 3
			local cx = mix(mix(ra[i + 1], ra[i + 4], f), mix(rb[i + 1], rb[i + 4], f), e)
			local cy = mix(mix(ra[i + 2], ra[i + 5], f), mix(rb[i + 2], rb[i + 5], f), e)
			local cz = mix(mix(ra[i + 3], ra[i + 6], f), mix(rb[i + 3], rb[i + 6], f), e)
			-- small locks inside big locks
			local near, own = 1 - hold * GATHER[k], SUB[k]
			local wide = gap * OPEN[k] * (1 - narrow * s)
			local up = side * (c1 * bx + c2 * by + c3 * bz) * ramp(-1, 0.5, cz)
			local X = cx + (ox * own + (c1 - bx * up) * wide) * near
			local Y = cy + (oy * own + (c2 - by * up) * wide) * near
			local Z = cz + (oz * own + (c3 - bz * up) * wide) * near
			-- waves and coils
			local ang, wv, co = s * turns + phase, WAVE[k] * waves, COIL[k] * coils
			local m1, m2 = sin(ang) * (wv + co), cos(ang) * (wv * 0.3 + co)
			X, Y, Z = X + (ty * bz - tz * by) * m1 + bx * m2, Y + (tz * bx - tx * bz) * m1 + by * m2, Z + (tx * by - ty * bx) * m1 + bz * m2
			if fly > 0 then
				local f, up = fly * s * s * 1.1 + 0.12 * sin(s * 9 + phase), st.beard and 0.6 or 0.5
				X, Y, Z = X + (fx + bx * up) * f, Y + (fy + by * up) * f, Z + (fz + bz * up) * f
			end
			local r = sqrt(X * X + Y * Y + Z * Z)
			local need = k == 0 and skin or look(X / r, Y / r, Z / r) + above
			if Z > flat then Z = flat r = sqrt(X * X + Y * Y + Z * Z) end
			local out = (k == 0 and need or max(need, r - sink * SINK[k] * ramp(0, 0.4, Z / r))) / r
			put(id, t, a, b, w, X * out - ex, Y * out - ey, Z * out - ez, half * THICK[k], s * 0.96, seed, tone, 0)
		end
	end

	function h.Grow(rows, part, parts)
		V, nv = rows, #rows
		for i = from, to do
			if i % 64 == 0 then pause() end
			if floor(i / fine) % parts == part then
				local x, y, z = fib(i, points)
				x, y, z = norm(x + (random() - 0.5) * 0.04, y + (random() - 0.5) * 0.04, z + (random() - 0.5) * 0.04)
				local skin = (not st.beard or z < 0.05 and x > -0.35) and look(x, y, z) or 0 -- no beard behind the ears
				local edge = skin > 0 and (st.beard and 1 or mask(x, y, z, skin) - random() * 0.03) or -1
				if not st.beard and random() > 0.25 + ramp(0, 0.09, edge) then edge = -1 end -- thinner at the edge
				if edge > 0 then
					if skinAt ~= look then skin = skinAt(x, y, z) or skin end
					local size
					if st.beard then
						size, edge = st.region(x * skin, y * skin, z * skin)
						local even = 0.5 + 0.5 * sin(x * 23 + 1 + 2 * sin(y * 13)) * sin(y * 19 + 2 + 2 * sin(z * 17)) * sin(z * 21)
						if random() > edge * edge * (3 - 2 * edge) * st.dense * (1 - 0.25 * even) or even > 1 - 0.75 * st.patchy and random() < 0.9 then size = 0 end
					else size = st.size(x, y, z, skin) * scale end
					if not st.beard and size < 2.6 then size = size * (1 - 0.7 * ramp(0.16, 0, edge) * ramp(0.2, 0.5, x)) end -- soft hairline
					local seed, shade = floor(random() * 64), st.beard and 0.65 + random() * 0.5 or 0.88 + random() * 0.2
					local rim = not (st.beard or st.coil) and edge < 0.16
					local baby = rim and size > 0 and (size < 1.8 or random() < 0.75 - 4 * edge)
					local short = size < (st.beard and fuzzy or fuzzy * (1 + 0.35 * random()))
					local under = not short and i % fine ~= 0 and not bare and size < 3 and random() < 0.45
					if not (st.beard or bare) and size > 0.3 and size < 1.3 then size = max(0.2, size + (random() - 0.5) * 0.5) end
					local long = st.beard and (not short or size > 0 and waxed(x, y, z, skin))
					if st.beard and size > 0 and not (long and i % (waxed(x, y, z, skin) and st.waxed or fine) == 0 and edge > 0.3) then
						for k = 1, floor(spread(x, y, z, skin) + random()) do
							local len = long and min(1.1, size) * (0.3 + 0.7 * random()) or size * (0.4 + 0.75 * random())
							if k > 1 then
								x, y, z = norm(x + (random() - 0.5) * 0.04, y + (random() - 0.5) * 0.04, z + (random() - 0.5) * 0.04)
								skin = look(x, y, z)
								if st.region(x * skin, y * skin, z * skin) <= 0 then break end
							end
							whisker(x, y, z, skin, len, random() < 0.07 and 0.4 + 0.2 * random() or 1.25 - 0.6 * random() * min(1, 0.4 + len), 0.7 + 0.3 * edge, 0)
						end
					elseif size <= 0 or not st.beard and not short and (bare and not st.locks or not bare and i % fine ~= 0 and not rim) and not under then
					elseif not st.beard and (short or baby or under or bare) then -- stubble and baby hair
						local len = bare and not short and 0.6 or baby and not short and 0.35 + 0.9 * random() * min(1, size / 3) or size * (0.75 + 0.5 * random())
						if rim and not st.fringe then len = min(len * (0.45 + 0.55 * ramp(0, 0.16, edge)), 0.35 + 5 * edge) end
						local back = baby and 1.1 * ramp(-0.2, 0.3, x) or 0
						whisker(x, y, z, skin, len, random() < 0.04 and 0.6 or shade * (0.85 + 0.3 * random()), (st.locks and 1.5 or 1) * (0.6 + 0.4 * ramp(0, 0.16, edge)), back)
					else strand(x, y, z, skin, size, edge, seed, shade, rim) end
				end
			end
		end
		-- braids and locs
		for g = 1, N do
			local q, R = gd[g], gd[g][8]
			if R then
				pause()
				local len, n, braid = q[4], st.rows and st.rows.seg or st.plaits and 40 or st.seg, st.braid or st.rows
				local per = braid and (R > 0.3 and 36 or 15) or 16
				local pitch = braid and R * 5.2 or R * 14
				q[9] = q[9] or 0.86 + 0.24 * random()
				local shade = q[9]
				for j = part + 1, per, parts do
					local seed, spin, far, lump = floor(random() * 64), random() * 6.2832, 0.55 + 0.45 * sqrt(random()), random() * 6.2832
					local rx, ry, rz = norm(q[1] + (random() - 0.5) * R * 0.55, q[2] + (random() - 0.5) * R * 0.55, q[3] + (random() - 0.5) * R * 0.55)
					local rd = look(rx, ry, rz)
					local bx, by, bz = q[1], q[2], q[3]
					h.ribbons = h.ribbons + 1
					local tone = shade * (0.93 + 0.14 * random()) * (st.plaits and 0.7 or 1)
					for k = 0, n do
						local s = k / n
						local t2 = min(1, s + 0.02)
						local tx, ty, tz = norm(real(g, t2, 1) - real(g, t2 - 0.02, 1), real(g, t2, 2) - real(g, t2 - 0.02, 2), real(g, t2, 3) - real(g, t2 - 0.02, 3))
						local cx, cy, cz = real(g, s, 1), real(g, s, 2), real(g, s, 3)
						if st.rows and s < 0.7 then bx, by, bz = norm(cx, cy, cz) end
						local d = bx * tx + by * ty + bz * tz
						bx, by, bz = norm(bx - tx * d, by - ty * d, bz - tz * d)
						local sx, sy, sz = ty * bz - tz * by, tz * bx - tx * bz, tx * by - ty * bx
						local u, v
						local r = R * (1 - 0.35 * s) * (0.55 + 0.45 * ramp(0, 0.04, s))
						if braid then
							local a = s * len / pitch * 6.2832 + (floor((j - 1) / parts) % 3) * 2.0944
							local loose = 1 + 0.9 * ramp(0.95, 1, s) -- loose end
							u = (sin(a) * 0.62 + cos(spin) * 0.42 * far * loose) * r
							v = (sin(2 * a) * 0.34 + sin(spin) * 0.42 * far * loose) * r
						else
							local a = spin + s * len / pitch * 6.2832
							r = r * (1 + 0.14 * sin(s * len * 3.1 + q[5]) + 0.1 * sin(s * len * 7.3 + lump)) * far
							u, v = cos(a) * r, sin(a) * r
						end
						local X, Y, Z = cx + sx * u + bx * v, cy + sy * u + by * v, cz + sz * u + bz * v
						local on = ramp(0, 0.5, s * len)
						if not st.rows then X, Y, Z = mix(rx * rd, X, on), mix(ry * rd, Y, on), mix(rz * rd, Z, on) end
						put(h.ribbons, s, g, g, 0, X - at(g, s, 1), Y - at(g, s, 2), Z - at(g, s, 3), R * (braid and 0.34 or 0.42) * (1 - 0.4 * s), s < 0.9 and 0.02 + 0.33 * s or 0.317 + 6 * (s - 0.9), seed, tone, true)
					end
				end
			end
		end
	end
	return h
end

return G
