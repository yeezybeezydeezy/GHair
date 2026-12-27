if SERVER then
	AddCSLuaFile()
	for _, name in ipairs({"groom", "sim", "lights", "sources", "menu", "face"}) do AddCSLuaFile("strandhair/" .. name .. ".lua") end
	include("strandhair/sources.lua")
	util.AddNetworkString("StrandHairSay")
	hook.Add("EntityEmitSound", "StrandHair", function(data)
		local ent = data.Entity
		if player.GetCount() == 0 or not IsValid(ent) or not (ent:IsNPC() or ent:IsPlayer() or ent:IsNextBot()) then return end
		if data.Channel ~= CHAN_VOICE and data.Channel ~= CHAN_VOICE2 and not string.find(string.lower(data.SoundName or ""), "vo/", 1, true) then return end
		-- next tick, another addon could be in the middle of a net message right now
		timer.Simple(0, function()
			if not IsValid(ent) then return end
			local name, flags = string.lower(data.SoundName or ""), data.Flags or 0
			if name:sub(-4) ~= ".wav" or bit.band(flags, SND_STOP) ~= 0 then name = "" end
			net.Start("StrandHairSay", true)
			net.WriteEntity(ent)
			net.WriteString(name)
			net.WriteUInt(math.Clamp(math.floor(data.Pitch or 100), 1, 255), 8)
			net.WriteBool(bit.band(flags, SND_CHANGE_VOL + SND_CHANGE_PITCH) ~= 0)
			net.SendPAS(ent:GetPos())
		end)
	end)
	resource.AddSingleFile("materials/strandhair/strands.png") -- at least the fallback texture, shaders can't be downloaded
	return
end

local Groom, Sim, Lights = include("strandhair/groom.lua"), include("strandhair/sim.lua"), include("strandhair/lights.lua")
local Sources, Face = include("strandhair/sources.lua"), include("strandhair/face.lua")
local HEAD = "ValveBiped.Bip01_Head1"
local BODY = {"ValveBiped.Bip01_Neck1", "ValveBiped.Bip01_Spine4", "ValveBiped.Bip01_L_UpperArm", "ValveBiped.Bip01_R_UpperArm"}
local BATCH = 50 -- engine takes 52 bones per draw, 2 are taken
-- extra slots of a ribbon point
local PX, PY, PZ, SX, SY, SZ, MELANIN, FADE, OPEN, BEARD, FACING = 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24
local LIGHT, FAR, GONE = 350, 700, 3500 -- lod distances
local max, min, floor, sqrt = math.max, math.min, math.floor, math.sqrt

local cvShader = CreateClientConVar("strandhair_gpu", "1", true, false, "Use the graphics card hair shader")
local cvEnable = CreateClientConVar("strandhair_enable", "1", true, false, "Draw the hair")
local cvGuides = CreateClientConVar("strandhair_guides", "200", true, false, "Simulated strands (needs strandhair_rebuild)", 50, 600)
local cvRibbons = CreateClientConVar("strandhair_ribbons", "2600", true, false, "Hair density, higher draws more ribbons (needs strandhair_rebuild)", 500, 8000)
local cvLength = CreateClientConVar("strandhair_length", "11", true, false, "Hair length; 11 is the style's normal length", 2, 30)
local cvStyle = CreateClientConVar("strandhair_style", "", true, false, "Hairstyle, empty for the usual one. strandhair_list prints all of them")
local cvBeard = CreateClientConVar("strandhair_beard", "", true, false, "Facial hair, empty for the usual one, \"none\" for clean-shaven. strandhair_list prints all of them")
local cvType = CreateClientConVar("strandhair_type", "0", true, false, "Curl pattern: 0 the style's own, 1 straight, 2 wavy, 3 curly, 4 coily", 0, 4)
local cvThick = CreateClientConVar("strandhair_thickness", "1", true, false, "Ribbon width; 1 is normal", 0.3, 3)
local cvWind = CreateClientConVar("strandhair_wind", "60", true, false, "Wind strength", 0, 1500)
local cvWet = CreateClientConVar("strandhair_wet", "0", true, false, "Force wetness, 0 to 1", 0, 1)
local cvR = CreateClientConVar("strandhair_r", "120", true, false, "Hair color red", 0, 255)
local cvG = CreateClientConVar("strandhair_g", "70", true, false, "Hair color green", 0, 255)
local cvB = CreateClientConVar("strandhair_b", "38", true, false, "Hair color blue", 0, 255)
local cvTip = CreateClientConVar("strandhair_tip", "", true, false, "Color the hair fades to at the ends, as \"r g b\". Empty for one color")

local cvGrey = CreateClientConVar("strandhair_grey", "0", true, false, "Share of grey hairs, 0 to 1", 0, 1)
local cvCrowd = CreateClientConVar("strandhair_crowd", "12", true, false, "How many heads move their hair at once, nearest first. The rest keep theirs still", 1, 64)

local active = {} -- [entity] = hair
local jobs = {} -- grooms being built
local grooms = {} -- shared by every head with the same settings
local heads = {} -- [model] = head shape
local dummy
local last = setmetatable({}, {__mode = "k"}) -- what toggling back on restores
local paused = setmetatable({}, {__mode = "k"})

-- fallback for linux, mac and missing shader files
local mat = Material("strandhair/strands.png", "nocull alphatest mips smooth")
mat:SetFloat("$alphatestreference", 0.35)
local slowWidth = 1.9
if mat:IsError() then
	mat = CreateMaterial("strandhair_plain", "UnlitGeneric", {["$basetexture"] = "color/white", ["$vertexcolor"] = "1", ["$nocull"] = "1"})
	slowWidth = 0.8
end

-- shaderapidx12 can't run dx9 shaders so it has its own
local isDX12 = render.GetDXLevel() >= 100 or ConVarExists("r_clustered_lighting_enable")
local ps = isDX12 and "strandhair4_ps64" or "strandhair4_ps30"
local vs = isDX12 and "strandhair4_vs64" or "strandhair4_vs30"
local shaderMat
if system.IsWindows() and mesh.BoneData and FindMetaTable("IMesh").DrawSkinned
	and file.Exists("shaders/fxc/" .. ps .. ".vcs", "GAME") and file.Exists("shaders/fxc/" .. vs .. ".vcs", "GAME") then
	shaderMat = CreateMaterial(isDX12 and "strandhair4_dx12" or "strandhair4_dx9", "screenspace_general", {
		["$pixshader"] = ps,
		["$vertexshader"] = vs,
		["$linearwrite"] = "0",
		["$vertexcolor"] = "1",
		["$vertextransform"] = "1",
		["$model"] = "1", -- without $model 1 the bones never get sent
		["$tcsize0"] = "4",
		["$tcsize1"] = "4",
		["$ignorez"] = "0",
		["$depthtest"] = "1",
		-- no $writedepth here, it draws over everything then
		["$alpha_blend"] = "1",
		["$cull"] = "0",
	})
	if shaderMat:IsError() then shaderMat = nil end
end

local scalpMat = CreateMaterial("strandhair_scalp", "UnlitGeneric", {
	["$basetexture"] = "color/white",
	["$vertexcolor"] = "1",
	["$vertexalpha"] = "1",
	["$translucent"] = "1",
})

-- painted skin that moves with the face
local skinMat = CreateMaterial("strandhair_skin", "UnlitGeneric", {
	["$basetexture"] = "color/white",
	["$vertexcolor"] = "1",
	["$vertexalpha"] = "1",
	["$translucent"] = "1",
	["$model"] = "1",
})

local function say(msg) chat.AddText(Color(255, 180, 90), "[GHair] ", color_white, msg) end

-- head triangles in head bone space
local function headTriangles(model, bone)
	local meshes, bind = util.GetModelMeshes(model, 0, 0)
	if not meshes or not bind or not bind[bone] then return nil, "could not read this model's mesh" end
	local verts, corners = {}, {}
	for _, m in ipairs(meshes) do
		local t = m.triangles
		for i = 1, #t - 2, 3 do
			local onHead = true
			for k = 0, 2 do
				local w = 0
				for _, bw in ipairs(t[i + k].weights or {}) do
					if bw.bone == bone then w = bw.weight end
				end
				if w < 0.5 then onHead = false break end
			end
			if onHead then
				for k = 0, 2 do
					verts[#verts + 1] = t[i + k].pos
					corners[#verts] = {t[i + k].pos, t[i + k].normal or vector_origin}
				end
			end
		end
	end
	if #verts == 0 then return nil, "no head geometry on this model" end

	-- bind matrix can be either way around, take the one that puts the head near the bone
	local function convert(m)
		local out, sum = {}, Vector()
		for _, v in ipairs(verts) do
			local p = m * v
			sum:Add(p)
			out[#out + 1], out[#out + 2], out[#out + 3] = p.x, p.y, p.z
		end
		return out, (sum / #verts):Length()
	end
	local place = bind[bone].matrix
	local best, dist = convert(place)
	local inv = Matrix(place)
	if inv:Invert() then
		local other, d = convert(inv)
		if d < dist then best, place = other, inv end
	end
	return best, corners, place
end

-- distance to the surface along a ray from the middle of the head, plus which triangle
local function raycaster(tris)
	local N, pi, bins = 48, math.pi, {}
	for i = 0, N do bins[i] = {} end
	local function bin(x, y) return math.floor((math.atan2(y, x) / pi * 0.5 + 0.5) * N) end
	for i = 1, #tris, 9 do
		local ax, ay, az = tris[i], tris[i + 1], tris[i + 2]
		local bx, by, bz = tris[i + 3] - ax, tris[i + 4] - ay, tris[i + 5] - az
		local cx, cy, cz = tris[i + 6] - ax, tris[i + 7] - ay, tris[i + 8] - az
		local qx, qy, qz = az * by - ay * bz, ax * bz - az * bx, ay * bx - ax * by
		local tri = {cy * bz - cz * by, cz * bx - cx * bz, cx * by - cy * bx,
			cz * ay - cy * az, cx * az - cz * ax, cy * ax - cx * ay, qx, qy, qz, cx * qx + cy * qy + cz * qz, i}
		local a, b, c = bin(ax, ay), bin(tris[i + 3], tris[i + 4]), bin(tris[i + 6], tris[i + 7])
		local lo, hi = min(a, b, c), max(a, b, c)
		if hi - lo >= N / 2 - 1 then lo, hi = 0, N end
		for k = lo, hi do
			local l = bins[k]
			for j = 1, 11 do l[#l + 1] = tri[j] end
		end
	end
	return function(x, y, z)
		local l, best, tri = bins[bin(x, y)], 0, nil
		for i = 1, #l, 11 do
			local det = x * l[i] + y * l[i + 1] + z * l[i + 2]
			if det > 1e-9 or det < -1e-9 then
				local u = (x * l[i + 3] + y * l[i + 4] + z * l[i + 5]) / det
				if u >= 0 and u <= 1 then
					local v = (x * l[i + 6] + y * l[i + 7] + z * l[i + 8]) / det
					if v >= 0 and u + v <= 1 then
						local t = l[i + 9] / det
						if t < 9 and t > best then best, tri = t, l[i + 10] end
					end
				end
			end
		end
		return best > 0 and best or nil, tri
	end
end

local function shares(t, i, x, y, z)
	local ax, ay, az, bx, by, bz = t[i + 3] - t[i], t[i + 4] - t[i + 1], t[i + 5] - t[i + 2], t[i + 6] - t[i], t[i + 7] - t[i + 1], t[i + 8] - t[i + 2]
	x, y, z = x - t[i], y - t[i + 1], z - t[i + 2]
	local aa, ab, bb, pa, pb = ax * ax + ay * ay + az * az, ax * bx + ay * by + az * bz, bx * bx + by * by + bz * bz, x * ax + y * ay + z * az, x * bx + y * by + z * bz
	local d = aa * bb - ab * ab
	if d < 1e-12 then return 1, 0, 0 end
	local v, w = max(0, min(1, (bb * pa - ab * pb) / d)), max(0, min(1, (aa * pb - ab * pa) / d))
	local s = max(1, v + w)
	return 1 - (v + w) / s, v / s, w / s
end

local function getHead(ent, bone)
	local model = ent:GetModel()
	if heads[model] then return heads[model] end
	local bm, eyes = ent:GetBoneMatrix(bone), ent:GetAttachment(ent:LookupAttachment("eyes"))
	if not bm or not eyes then return nil, "this model has no eyes attachment" end
	local tris, corners, place = headTriangles(model, bone)
	if not tris then return nil, corners end
	local inv = Matrix(bm) -- WorldToLocal ignores bone scale
	if not inv:Invert() then return nil, "its head is hidden" end
	local pos = inv * eyes.Pos
	local f = (inv * (eyes.Pos + eyes.Ang:Forward()) - pos):GetNormalized()
	local u = (inv * (eyes.Pos + eyes.Ang:Up()) - pos):GetNormalized()
	local c, r = pos - f * 3 + u, f:Cross(u)
	local skull = Matrix()
	skull:SetUnpacked(f.x, r.x, u.x, c.x, f.y, r.y, u.y, c.y, f.z, r.z, u.z, c.z, 0, 0, 0, 1)
	local flat = {}
	for i = 1, #tris, 3 do
		local p = Vector(tris[i], tris[i + 1], tris[i + 2]) - c
		flat[i], flat[i + 1], flat[i + 2] = p:Dot(f), p:Dot(r), p:Dot(u)
	end
	local zero = place * vector_origin
	local head = {skull = skull, tris = flat, bone = bone, model = model, body = {}, corners = corners, turn = function(x, y, z)
		local p = place * Vector(x, y, z) - zero
		return p:Dot(f), p:Dot(r), p:Dot(u)
	end}
	for i, name in ipairs(BODY) do
		head.body[i] = ent:LookupBone(name)
		local m = head.body[i] and ent:GetBoneMatrix(head.body[i])
		if m then
			local p = inv * m:GetTranslation() - c
			head.body[i .. "rest"] = {p:Dot(f), p:Dot(r), p:Dot(u)}
		end
	end
	heads[model] = head
	return head
end

-- neck and shoulders as capsules
local function capsules(at)
	local out, n = {}, 0
	local function add(a, b, r, pull)
		if not a or not b then return end
		for k = 1, 3 do
			local d = (b[k] - a[k]) * pull
			out[n + k], out[n + 3 + k] = a[k] + d, b[k] - d
		end
		out[n + 7], n = r * (a[4] or 1), n + 7
	end
	add(at(1), at(2), 2.6, 0)
	add(at(3), at(4), 3.0, 0.05)
	return out
end

local ROWS = 2 ^ 20

-- counting sort, way faster than table.sort here
local from, into, count = {}, {}, {}
local function sortQuads(quads, n)
	local lo, hi = 1e18, 0
	for i = 1, n do
		local k = floor(quads[i] / ROWS)
		lo, hi = min(lo, k), max(hi, k)
	end
	local base = floor(sqrt(hi - lo + 1)) + 1
	for i = 1, n do from[i] = quads[i] end
	for div = 0, 1 do
		local by = div == 0 and 1 or base
		for d = 0, base do count[d] = 0 end
		for i = 1, n do local d = floor((floor(from[i] / ROWS) - lo) / by) % base + 1 count[d] = count[d] + 1 end
		for d = 1, base do count[d] = count[d] + count[d - 1] end
		for i = 1, n do
			local q = from[i]
			local d = floor((floor(q / ROWS) - lo) / by) % base
			local at = count[d] + 1
			count[d], into[at] = at, q
		end
		from, into = into, from
	end
	for i = 1, n do
		local q, k = from[i], i
		while k > 1 and quads[k - 1] > q do quads[k], k = quads[k - 1], k - 1 end
		quads[k] = q
	end
end

-- nothing but engine calls, it got slower when luajit compiled it
local function sendQuads(rows, quads, n, slot, wide, position, color, texCoord, boneData, advance)
	for i = 1, n do
		local q = quads[i] % ROWS
		for k = q, q + 1 do
			local v = rows[k]
			local x, y, z, m, f, b, o = v[6], v[7], v[8], v[MELANIN], v[FADE], v[BEARD] and 255 or 0, v[OPEN]
			local t, s, l, w, sx, sy, sz, g = v[2], v[11], v[10], v[9] * wide, v[SX], v[SY], v[SZ], v[FACING]
			local a, c, e = slot[v[3]] or 0, slot[v[4]] or 0, v[5]
			local wa, wc = a > 0 and 1 - e or 0, c > 0 and e or 0
			position(x, y, z)
			color(m, f, b, o)
			texCoord(0, t, s + (k == q and 0.002 or 0.998), l, w)
			texCoord(1, sx, sy, sz, g)
			boneData(0, a, wa)
			boneData(1, c, wc)
			advance()
			position(x, y, z)
			color(m, f, b, o)
			texCoord(0, t, s + (k == q and 0.998 or 0.002), l, w)
			texCoord(1, sx, sy, sz, g)
			boneData(0, a, wa)
			boneData(1, c, wc)
			advance()
		end
	end
end
if jit and jit.off then jit.off(sendQuads) end

local function uploadMesh(rows, quads, n, slot, wide, pause)
	-- inner hair first, soft edges need back to front
	sortQuads(quads, n)
	pause()
	local im = Mesh(shaderMat, 2)
	mesh.Begin(im, MATERIAL_QUADS, n)
	sendQuads(rows, quads, n, slot, wide, mesh.Position, mesh.Color, mesh.TexCoord, mesh.BoneData, mesh.AdvanceVertex)
	mesh.End()
	return im
end

-- max 50 guides per draw
local function makeBatches(rows, h, wide, pause)
	local function reaches(a, b) return (a[PX] - b[PX]) ^ 2 + (a[PY] - b[PY]) ^ 2 + (a[PZ] - b[PZ]) ^ 2 > 0.25 end
	local byGuide, fuzz, stubble, at = {}, {}, {}, h.at or h.ctrl
	local first, total = 1, #rows
	while first <= total do
		if first % 16 == 0 then pause() end
		local a, last = rows[first], first
		local id, g = a[1], a[3]
		while last < total and rows[last + 1][1] == id do last = last + 1 end
		local b, list = rows[last], nil
		if g > 0 then
			list = byGuide[g]
			if not list then list = {} byGuide[g] = list end
		else list = reaches(a, b) and fuzz or stubble end
		local n = #list
		list[n + 1], list[n + 2] = first, last
		first = last + 1
	end
	local out, slot, guides, quads, n, mx, my, mz, long = {}, {}, {}, {}, 0, 0, 0, 0, false
	local function flush()
		if n > 0 then
			pause()
			out[#out + 1] = {mesh = uploadMesh(rows, quads, n, slot, wide, pause), guides = guides, stubble = not long, mid = Vector(mx / n, my / n, mz / n)}
			pause()
		end
		slot, guides, n, mx, my, mz, long = {}, {}, 0, 0, 0, 0, false
	end
	local function add(list)
		for r = 1, #list, 2 do
			local from, to = list[r], list[r + 1]
			if (n + to - from) * 4 > 60000 then flush() end
			long = long or reaches(rows[from], rows[to])
			local a, b = rows[from][3], rows[from][4]
			if a > 0 and not slot[a] then guides[#guides + 1] = a slot[a] = #guides end
			if b > 0 and not slot[b] then guides[#guides + 1] = b slot[b] = #guides end
			local x0, y0, z0, k = mx, my, mz, n
			for i = from, to - 1 do
				local v = rows[i]
				local x, y, z = v[PX], v[PY], v[PZ]
				x0, y0, z0, k = x0 + x, y0 + y, z0 + z, k + 1
				quads[k] = floor((x * x + y * y + z * z * (z > 0 and 1 or 0.16)) * 4096) * ROWS + i
			end
			mx, my, mz, n = x0, y0, z0, k
		end
	end
	-- nearest guide next so every draw is one patch
	local left, counted, g = {}, {}, next(byGuide)
	for j in pairs(byGuide) do left[#left + 1] = j end
	while g do
		local need, list = 0, byGuide[g]
		for r = 1, #list, 2 do
			local v = rows[list[r]]
			for k = 3, 4 do
				local id = v[k]
				if id > 0 and not slot[id] and counted[id] ~= g then counted[id], need = g, need + 1 end
			end
		end
		if #guides + need > BATCH then flush() end
		add(list)
		pause()
		local best, near = 1e9, nil
		local a = (g - 1) * 12
		local x, y, z, keep = at[a + 1], at[a + 2], at[a + 3], 0
		for i = 1, #left do
			local j = left[i]
			if j ~= g then
				local b = (j - 1) * 12
				local d = (x - at[b + 1]) ^ 2 + (y - at[b + 2]) ^ 2 + (z - at[b + 3]) ^ 2
				keep = keep + 1
				left[keep] = j
				if d < best then best, near = d, j end
			end
		end
		left[#left] = nil
		g = near
	end
	flush()
	add(fuzz)
	flush()
	add(stubble)
	flush()
	return out
end

local function headSurface(head, pause)
	if head.normals then return head.normals, head.ends end
	local t, ids, id, sum, edges, normals, ends, n = head.tris, {}, {}, {}, {}, {}, {}, 0
	for i = 1, #t, 9 do
		if i % 1152 == 1 then pause() end
		local ax, ay, az, bx, by, bz = t[i + 3] - t[i], t[i + 4] - t[i + 1], t[i + 5] - t[i + 2], t[i + 6] - t[i], t[i + 7] - t[i + 1], t[i + 8] - t[i + 2]
		local x, y, z = ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx
		for k = i, i + 6, 3 do
			local key = floor(t[k] * 50 + 1e3) + 4096 * (floor(t[k + 1] * 50 + 1e3) + 4096 * floor(t[k + 2] * 50 + 1e3))
			if not ids[key] then n = n + 1 ids[key], sum[n * 3 + 1], sum[n * 3 + 2], sum[n * 3 + 3] = n, 0, 0, 0 end
			local o = ids[key]
			id[k], o = o, o * 3
			sum[o + 1], sum[o + 2], sum[o + 3] = sum[o + 1] + x, sum[o + 2] + y, sum[o + 3] + z
		end
		for k = 0, 6, 3 do
			local a, b = id[i + k], id[i + (k + 3) % 9]
			local e = min(a, b) * 65536 + max(a, b)
			edges[e] = (edges[e] or 0) + 1
		end
	end
	local out = 0
	for i = 1, #t, 3 do out = out + sum[id[i] * 3 + 1] * t[i] + sum[id[i] * 3 + 2] * t[i + 1] + sum[id[i] * 3 + 3] * t[i + 2] end
	for i = 1, #t, 3 do
		if i % 1536 == 1 then pause() end
		local o, next = id[i] * 3, (i - 1) % 9 == 6 and i - 6 or i + 3
		local x, y, z = sum[o + 1], sum[o + 2], sum[o + 3]
		local k = (out < 0 and -1 or 1) / (sqrt(x * x + y * y + z * z) + 1e-9)
		normals[i], normals[i + 1], normals[i + 2] = x * k, y * k, z * k
		if min(t[i + 2], t[next + 2]) < -3 and edges[min(id[i], id[next]) * 65536 + max(id[i], id[next])] == 1 then
			for j = 0, 2 do ends[#ends + 1] = (t[i + j] + t[next + j]) / 2 end
		end
	end
	head.normals, head.ends = normals, ends
	return normals, ends
end

-- how much hair is above a point on the skin
local RAYS = {{0, 0, 1}, {0, 0.7, 1.2}, {0, 1.6, 0}, {1, 0.5, 0.3}, {-1, 0.5, 0.3}}
local STEPS = {0.3, 0.8, 1.5, 2.6}
local function hairShadow(rows, times, pause)
	local grid = {}
	for k = 1, 48 ^ 3 do grid[k] = 0 end
	pause()
	for i = 1, #rows - 1 do
		if i % 1024 == 0 then pause() end
		local v, b = rows[i], rows[i + 1]
		local x, y, z = v[PX] * 2 + 24, v[PY] * 2 + 24, v[PZ] * 2 + 24
		if v[1] == b[1] and min(x, y, z) > 0 and max(x, y, z) < 48 then
			local k = 1 + floor(x) + 48 * (floor(y) + 48 * floor(z))
			grid[k] = grid[k] + times * v[9] * sqrt((b[PX] - v[PX]) ^ 2 + (b[PY] - v[PY]) ^ 2 + (b[PZ] - v[PZ]) ^ 2)
		end
	end
	local function at(x, y, z)
		x, y, z = x * 2 + 23.5, y * 2 + 23.5, z * 2 + 23.5
		if min(x, y, z) < 0 or max(x, y, z) >= 47 then return 0 end
		local i, j, l = floor(x), floor(y), floor(z)
		x, y, z = x - i, y - j, z - l
		local k = 1 + i + 48 * (j + 48 * l)
		local a = (grid[k] * (1 - x) + grid[k + 1] * x) * (1 - y) + (grid[k + 48] * (1 - x) + grid[k + 49] * x) * y
		k = k + 2304
		local b = (grid[k] * (1 - x) + grid[k + 1] * x) * (1 - y) + (grid[k + 48] * (1 - x) + grid[k + 49] * x) * y
		return a * (1 - z) + b * z
	end
	return function(x, y, z, nx, ny, nz)
		local h = sqrt(nx * nx + ny * ny) + 1e-6
		local light = 0
		for r = 1, #RAYS do
			local ray = RAYS[r]
			local dx, dy, dz = nx * ray[3] - ny / h * ray[1], ny * ray[3] + nx / h * ray[1], nz * ray[3] + ray[2]
			local k, sum = 1 / sqrt(dx * dx + dy * dy + dz * dz), 0
			for s = 1, #STEPS do
				local t = STEPS[s] * k
				sum = sum + at(x + dx * t, y + dy * t, z + dz * t) * STEPS[s]
			end
			light = light + math.exp(-9 * sum)
		end
		return 1 - light / #RAYS
	end
end

-- runs in a coroutine, pause() waits for the next frame when time is up
local function buildGroom(groom, pause)
	local head, st, look = groom.head, groom.style, nil
	if not head.map then
		local n = 0
		head.cast = head.cast or raycaster(head.tris)
		head.map = Sim.HeadMap(function(x, y, z)
			n = n + 1
			if n % 64 == 0 then pause() end
			return head.cast(x, y, z)
		end)
		local sum = 0
		for i = 1, 64 do
			local a = i * 2.399963
			local z = i / 64
			local r = sqrt(1 - z * z)
			sum = sum + Sim.Lookup(head.map, r * math.cos(a), r * math.sin(a), z)
		end
		head.radius = sum / 64
	end
	local map = head.map
	look = function(x, y, z) return Sim.Lookup(map, x, y, z) end
	if head.corners then
		local ok, face = pcall(Face.Load, head.model, head.corners, head.turn, pause) -- broken model file: no face movement but still hair
		head.face, head.corners = ok and face or nil, nil
	end
	local face, ids, t = head.face, head.face and head.face.id, head.tris
	head.cast = head.cast or raycaster(t)
	local rest = capsules(function(i) return head.body[i .. "rest"] end)
	local h = Groom.Build(st, look, rest, {guides = groom.guides, ribbons = groom.ribbons, scale = groom.scale, pause = pause, plain = not groom.gpu})
	local beard, own = groom.beard and Groom.Build(groom.beard, look, rest, {guides = 500, ribbons = groom.ribbons, pause = pause, skin = head.cast, plain = not groom.gpu}), h.N
	if beard then
		for _, k in ipairs({"ctrl", "sim"}) do for _, x in ipairs(beard[k]) do h[k][#h[k] + 1] = x end end
		for _, g in ipairs(beard.nb) do h.nb[#h.nb + 1] = g + own end
		h.N, h.own = own + beard.N, own
	end
	groom.data = h
	pause()
	local rows, c, pts, reach = {}, h.ctrl, {}, 0
	-- which face points every guide follows
	if face and h.N > 0 then
		h.ride, h.K = {}, 0
		for g = 1, h.N do
			local x, y, z = c[g * 12 - 11], c[g * 12 - 10], c[g * 12 - 9]
			local d = 1 / (sqrt(x * x + y * y + z * z) + 1e-9)
			local _, i = head.cast(x * d, y * d, z * d)
			local o, n = g * 6 - 5, i and (i - 1) / 3 + 1
			local a, b, e = 1, 0, 0
			if i then a, b, e = shares(t, i, x, y, z) end
			h.ride[o], h.ride[o + 1], h.ride[o + 2], h.ride[o + 3], h.ride[o + 4], h.ride[o + 5] = i and ids[n] or 0, a, i and ids[n + 1] or 0, b, i and ids[n + 2] or 0, e
		end
		pause()
	end
	local handles, handle
	if face and beard then -- stubble handles go after the guides
		handles, handle = Face.Handles(face, pause)
		h.K, h.handles = #handles, handles
	end
	local function mixed(a, b, k, b0, b1, b2, b3, w)
		return (b0 * c[a + k] + b1 * c[a + 3 + k] + b2 * c[a + 6 + k] + b3 * c[a + 9 + k]) * (1 - w)
			+ (b0 * c[b + k] + b1 * c[b + 3 + k] + b2 * c[b + 6 + k] + b3 * c[b + 9 + k]) * w
	end
	if handles then
		h.at = {}
		for i = 1, h.N * 12 do h.at[i] = c[i] end
		for i = 1, #ids do
			local k = ids[i] > 0 and handle[ids[i]]
			if k and handles[k] == ids[i] then for j = 1, 3 do h.at[(h.N + k - 1) * 12 + j] = t[i * 3 - 3 + j] end end
		end
	end
	local function grow(part)
		local new = #rows + 1
		h.Grow(rows, part, 3)
		if beard then
			local first = #rows + 1
			beard.Grow(rows, part, 3)
			for i = first, #rows do
				local v = rows[i]
				v[1], v[BEARD] = v[1] + 1e6, true
				if v[3] > 0 then v[3], v[4] = v[3] + own, v[4] + own end
			end
		end
		pause()
		for i = new, #rows do
			if i % 512 == 0 then pause() end
			local v = rows[i]
			local t, a, b, w = v[2], (v[3] - 1) * 12, (v[4] - 1) * 12, v[5]
			local u, x, y, z = 1 - t, v[6], v[7], v[8]
			if a >= 0 then
				local b0, b1, b2, b3 = u * u * u, 3 * t * u * u, 3 * t * t * u, t * t * t
				x, y, z = x + mixed(a, b, 1, b0, b1, b2, b3, w), y + mixed(a, b, 2, b0, b1, b2, b3, w), z + mixed(a, b, 3, b0, b1, b2, b3, w)
			end
			v[PX], v[PY], v[PZ] = x, y, z
			pts[i * 3 - 2], pts[i * 3 - 1], pts[i * 3] = x, y, z
			reach = max(reach, x * x + y * y + z * z)
			local prev = rows[i - 1] and rows[i - 1][1] == v[1] and rows[i - 1] or v
			local after = rows[i + 1] and rows[i + 1][1] == v[1] and rows[i + 1] or v
			local k = 1 / max(1e-4, after[2] - prev[2])
			v[SX], v[SY], v[SZ] = (after[6] - prev[6]) * k, (after[7] - prev[7]) * k, (after[8] - prev[8]) * k
			v[MELANIN] = max(0, min(255, 127.5 * v[12]))
			v[FADE] = max(0, min(1, (v[13] and v[2] or v[10]) * 1.4 - 0.25)) * 255 -- braids only reach the end at the tuft
		end
		groom.reach = sqrt(reach) + 3
		for i = handles and new or #rows + 1, #rows do
			if i % 256 == 0 then pause() end
			local v, prev = rows[i], rows[i - 1]
			if v[3] == 0 and v[BEARD] then
				if prev and prev[1] == v[1] then v[3], v[4], v[5] = prev[3], prev[4], prev[5]
				else
					local d = 1 / (sqrt(v[PX] ^ 2 + v[PY] ^ 2 + v[PZ] ^ 2) + 1e-9)
					local _, k = head.cast(v[PX] * d, v[PY] * d, v[PZ] * d)
					if k then
						local n, a, b, e = (k - 1) / 3 + 1, shares(t, k, v[PX], v[PY], v[PZ])
						local p, q, r = handle[ids[n]] or 0, handle[ids[n + 1]] or 0, handle[ids[n + 2]] or 0
						if a <= b and a <= e then a, p, e, r = e, r, a, p elseif b <= a and b <= e then b, q, e, r = e, r, b, q end
						if p == 0 then a, p, b, q = b, q, a, p end
						if p > 0 then v[3], v[4], v[5] = h.N + p, q > 0 and h.N + q or 0, b / (a + b) end
					end
				end
			end
		end
	end
	local function bake()
		local open = Lights.BakeOpen(rows, pts, look, pause)
		for i, v in ipairs(rows) do
			if i % 1024 == 0 then pause() end
			local o = i * 4
			v[OPEN] = open[o - 3] * 255
			v[FACING] = floor(open[o - 2] * 63 + 64.5) * 16384 + floor(open[o - 1] * 63 + 64.5) * 128 + floor(open[o] * 63 + 64.5)
		end
		pause()
	end
	-- a third of the hair first so something shows up fast
	grow(0)
	if not groom.gpu then grow(1) grow(2) end
	bake()
	local shadow = hairShadow(rows, groom.gpu and 3 or 1, pause)
	if groom.gpu then
		groom.meshing = true
		groom.far = makeBatches(rows, h, 1.9, pause)
	else groom.verts = rows end

	-- painted hair and shadow on the scalp
	local tris, verts, normals, ends = head.tris, {}, headSurface(head, pause)
	local done = {}
	local function skin(x, y, z, nx, ny, nz)
		local key = floor(x * 512) + 32768 * (floor(y * 512) + 32768 * floor(z * 512))
		if done[key] then return done[key] end
		local d = sqrt(x * x + y * y + z * z) + 1e-6
		local size = st.size(x / d, y / d, z / d)
		local a = Groom.ramp(-0.01, 0.15, Groom.Hairline(x / d, y / d, z / d)) * max(min(1, size * 16, 0.4 + 0.8 * size), st.rows and 0.65 or 0)
		if d > head.radius * 1.45 or d < head.radius * 0.6 then a = 0 end
		if groom.beard then
			local len, edge = groom.beard.region(x, y, z)
			a = max(a, min(0.85, 0.38 + 1.1 * len) * min(1, edge * 1.7) * groom.beard.dense)
		end
		a = max(0, a) * 0.88
		local s = 0.45 * shadow(x, y, z, nx, ny, nz)
		for i = 1, z < -1.7 and #ends or 0, 3 do
			local q = (x - ends[i]) ^ 2 + (y - ends[i + 1]) ^ 2 + (z - ends[i + 2]) ^ 2
			if q < 1.5 then s = s * q / 1.5 end
		end
		s = s * (1 - a)
		s = s * (1 - Groom.ramp(1.8, 2.8, x) * Groom.ramp(-2.4, -1.6, z) * Groom.ramp(0.4, -0.2, z)) -- keep eyes and glasses clean
		done[key] = {x, y, z, a, s, nx, ny, nz}
		return done[key]
	end
	local n = 0
	local tri, moving, loose = 1, false, {}
	-- split edges where the color changes
	local function add(a, b, c, level)
		n = n + 1
		if n % 32 == 0 then pause() end
		local long, mid = 0.03, nil
		for k = 1, 3 do
			local q = (a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2
			if q > long then
				local m = skin((a[1] + b[1]) / 2, (a[2] + b[2]) / 2, (a[3] + b[3]) / 2, (a[6] + b[6]) / 2, (a[7] + b[7]) / 2, (a[8] + b[8]) / 2)
				if math.abs(m[4] - (a[4] + b[4]) / 2) + math.abs(m[5] - (a[5] + b[5]) / 2) > 0.012 / q then long, mid = q, {m, a, b, c} end
			end
			a, b, c = b, c, a
		end
		if mid and level < 6 then -- slivers would never end
			add(mid[1], mid[4], mid[2], level + 1)
			return add(mid[1], mid[3], mid[4], level + 1)
		end
		if a[4] + b[4] + c[4] + a[5] + b[5] + c[5] < 0.02 then return end
		for k = 1, 3 do
			local h, s = a[4], a[5]
			local all = 1 - (1 - h) * (1 - s)
			local own, glow = h * (1 - s) / max(all, 1e-3), (1 - h) * s / max(all, 1e-3)
			local out = moving and loose or verts
			out[#out + 1] = {tri = moving and tri or nil, pos = Vector(a[1] + a[6] * 0.04, a[2] + a[7] * 0.04, a[3] + a[8] * 0.04), u = 0, v = 0, color = Color(255 * min(1, own + 0.15 * glow) ^ 0.4545,
				255 * min(1, own + 0.06 * glow) ^ 0.4545, 255 * min(1, own + 0.03 * glow) ^ 0.4545, 255 * all)}
			a, b, c = b, c, a
		end
	end
	for i = 1, #tris, 9 do
		local c, n = {}, (i - 1) / 3 + 1
		tri, moving = i, face and groom.gpu and ids[n] + ids[n + 1] + ids[n + 2] > 0
		for k = 0, 2 do
			local o = i + k * 3
			c[k] = skin(tris[o], tris[o + 1], tris[o + 2], normals[o], normals[o + 1], normals[o + 2])
		end
		add(c[0], c[1], c[2], 0)
	end
	if #verts > 0 then
		groom.scalp = Mesh(scalpMat)
		groom.scalp:BuildFromTriangles(verts)
	end
	if #loose > 0 then
		groom.skin = {still = Mesh(scalpMat)}
		groom.skin.still:BuildFromTriangles(loose)
		-- only 2 bones per vertex, so points inside a triangle get their own
		local bones, made = {}, {}
		for i, v in ipairs(loose) do
			if i % 96 == 0 then pause() end
			local n, a, b, e = (v.tri - 1) / 3 + 1, shares(tris, v.tri, v.pos.x, v.pos.y, v.pos.z)
			local p, q, r = ids[n], ids[n + 1], ids[n + 2]
			if a <= b and a <= e then a, p, e, r = e, r, a, p elseif b <= a and b <= e then b, q, e, r = e, r, b, q end
			if e < 0.01 then bones[i] = {p, q, b / (a + b)}
			else
				local k = ("%.3f %.3f %.3f"):format(v.pos.x, v.pos.y, v.pos.z)
				made[k] = made[k] or {p, a, q, b, r, e}
				bones[i] = {made[k], made[k], 0}
			end
		end
		local slot, points, from = {}, {}, 1
		local function flush(to)
			if to < from then return end
			local im = Mesh(skinMat, 2)
			mesh.Begin(im, MATERIAL_TRIANGLES, (to - from + 1) / 3)
			for i = from, to do
				local v, k = loose[i], bones[i]
				mesh.Position(v.pos)
				mesh.Color(v.color.r, v.color.g, v.color.b, v.color.a)
				mesh.TexCoord(0, 0, 0)
				mesh.BoneData(0, slot[k[1]], 1 - k[3])
				mesh.BoneData(1, slot[k[2]], k[3])
				mesh.AdvanceVertex()
			end
			mesh.End()
			groom.skin[#groom.skin + 1] = {mesh = im, points = points}
			slot, points, from = {}, {}, to + 1
		end
		for i = 1, #loose, 3 do
			if i % 96 == 1 then pause() end
			if #points > BATCH - 6 or i - from > 30000 then flush(i - 1) end
			for c = i, i + 2 do
				for k = 1, 2 do
					local p = bones[c][k]
					if not slot[p] then points[#points + 1] = p slot[p] = #points end
				end
			end
		end
		flush(#loose)
	end
	groom.ready, groom.meshing = true, false
	if not groom.gpu then return end
	coroutine.yield(true)
	grow(1)
	grow(2)
	bake()
	groom.meshing = true
	groom.near = makeBatches(rows, h, 1, pause)
	Groom.Recycle(rows)
end

local function freeGroom(groom)
	for _, list in ipairs({groom.near or {}, groom.far or {}}) do
		for _, b in ipairs(list) do b.mesh:Destroy() end
	end
	if groom.scalp then groom.scalp:Destroy() end
	if groom.skin then
		groom.skin.still:Destroy()
		for _, b in ipairs(groom.skin) do b.mesh:Destroy() end
	end
	groom.near, groom.far, groom.scalp, groom.skin, groom.dead = nil, nil, nil, nil, true
end

local function release(groom)
	groom.users = groom.users - 1
	groom.unused = CurTime() -- freed a second later, his ragdoll might want it
end

local function free(groom)
	if grooms[groom.key] == groom then grooms[groom.key] = nil end
	groom.dead = true
	if groom.ready then freeGroom(groom) end
end

-- right after loading nobody cares about fps
local loadingUntil = 0
hook.Add("InitPostEntity", "StrandHairLoading", function() loadingUntil = SysTime() + 15 end)

-- nearest bald guy first
local function nextJob()
	local eye, ahead, near = EyePos(), EyeAngles():Forward(), {}
	for ent, hair in pairs(active) do
		if IsValid(ent) then
			local to = ent:WorldSpaceCenter() - eye
			local d = (ent:IsDormant() and 1e9 or to:Length() + (to:Dot(ahead) < 0 and 5000 or 0)) + (hair.groom.ready and 1e7 or hair.old and 1e6 or 0)
			near[hair.groom] = min(near[hair.groom] or 1e12, d)
		end
	end
	local best, at = 1e13, 1
	for i, job in ipairs(jobs) do
		local d = near[job.groom] or 1e12
		if d < best then best, at = d, i end
	end
	table.insert(jobs, 1, table.remove(jobs, at))
	jobs[1].running = true
	jobs[1].spend = SysTime() < loadingUntil and 0.035 or best < 1e6 and 0.012 or 0.006
end

local function work()
	for _, groom in pairs(grooms) do
		if groom.users <= 0 and CurTime() > groom.unused + 1 then free(groom) end
	end
	for i = #jobs, 1, -1 do
		local groom = jobs[i].groom
		if groom.dead and not groom.meshing then
			freeGroom(groom) -- can die while making meshes
			table.remove(jobs, i)
		end
	end
	if not jobs[1] then return Groom.Recycle() end
	if not jobs[1].running then nextJob() end
	local job = jobs[1]
	job.co = job.co or coroutine.create(buildGroom)
	local stop = SysTime() + job.spend
	local ok, shown = coroutine.resume(job.co, job.groom, function()
		if SysTime() > stop then coroutine.yield() stop = SysTime() + job.spend end
	end)
	if ok and coroutine.status(job.co) ~= "dead" then
		if shown then job.running = false end
		return
	end
	table.remove(jobs, 1)
	if not ok and job.groom.ready then
		ErrorNoHalt("[GHair] " .. tostring(shown) .. "\n")
	elseif not ok then
		job.groom.failed = tostring(shown)
		if grooms[job.groom.key] == job.groom then grooms[job.groom.key] = nil end
		if not job.groom.dead then say("Can't add hair: " .. job.groom.failed) end
	end
	if job.groom.dead or job.groom.failed then freeGroom(job.groom) end
end

local PHYSICS = {damp = 0.35, cohere = 1.2, air = 1.6, follow = 0.8, grav = 1, wind = 1, inertia = 0.8, body = 0.8}
PHYSICS.__index = PHYSICS

local function newHair(ent, groom, style)
	groom.users = groom.users + 1
	return {groom = groom, style = style, model = ent:GetModel(), wet = 0, wetNow = 0, air = 1, nextLight = 0, light = {}}
end

local function start(hair)
	local h = hair.groom.data
	hair.started = true
	if h.N > 0 then
		local a, b = hair.groom.style, hair.groom.beard or {}
		hair.sim = Sim.New(h.sim, h.nb, hair.groom.head.map, setmetatable({root = a.root, tip = a.tip, own = h.own, root2 = b.root, tip2 = b.tip}, PHYSICS))
	end
	hair.bones, hair.ctrl, hair.curves = {}, {}, {}
	for g = 1, h.N + (h.K or 0) do hair.bones[g] = Matrix() end
	hair.set = Matrix()
	local fill = Matrix()
	hair.palettes = setmetatable({}, {__index = function(t, batch)
		local list = {}
		for i = 1, BATCH do list[i] = batch.guides[i] and hair.bones[batch.guides[i]] or fill end
		list[BATCH + 1] = hair.set
		t[batch] = list
		return list
	end})
end

local function drop(ent)
	paused[ent] = nil
	local hair = active[ent]
	if not hair then return end
	active[ent] = nil
	release(hair.groom)
	if hair.old then release(hair.old.groom) end
end

-- style = {style, beard, type, length, color, tip, grey}, nil for the player's own settings
local function give(ent, style, quiet)
	if not cvEnable:GetBool() and IsValid(ent) then
		if not quiet then say("GHair is turned off (strandhair_enable).") end
		paused[ent] = style or false
		return true
	end
	local head, err
	if not IsValid(ent) then err = "nothing there"
	elseif not strandhair.IsMale04(ent) then
		if not quiet then strandhair.Nope() end
		return false
	else
		local bone = ent:LookupBone(HEAD)
		if not bone then err = "this model has no standard head bone" else
			ent:SetupBones()
			head, err = getHead(ent, bone)
		end
	end
	if not head then
		if not quiet then say("Can't add hair: " .. err) end
		return false
	end
	local name = style and style.style or string.lower(cvStyle:GetString())
	if not Groom.Styles[name] then name = "slickback" end
	if strandhair.HasBeanie(ent) then name = "bald" end
	local beard, kind = string.lower(cvBeard:GetString()), cvType:GetInt()
	if style then beard, kind = style.beard or "none", style.type or 0 elseif beard == "" then beard = "boxedbeard" end
	local scale = (style and style.length or cvLength:GetFloat()) / 11
	local guides, ribbons = cvGuides:GetInt(), cvRibbons:GetInt()
	local gpu = shaderMat ~= nil and cvShader:GetBool()
	local key = table.concat({head.model, name, beard, kind, scale, guides, ribbons, tostring(gpu)}, "|")
	local groom = grooms[key]
	if not groom then
		groom = {key = key, head = head, style = Groom.Style(name, kind), beard = Groom.Beard(beard), gpu = gpu, scale = scale, guides = guides, ribbons = ribbons, users = 0}
		grooms[key] = groom
		jobs[#jobs + 1] = {groom = groom}
	end
	if style then last[ent] = {head.model, style} end
	local before = active[ent]
	if before and before.groom == groom and groom.ready then before.style = style return true end
	local hair = newHair(ent, groom, style)
	if before then
		-- keep the old hair until the new one is done
		if before.groom.ready then
			if before.old then release(before.old.groom) before.old = nil end
			hair.old = before
		else
			hair.old = before.old
			release(before.groom)
		end
		hair.wet = before.wet
	end
	hair.announce = not quiet
	active[ent] = hair
	return true
end

local function toggle(ent)
	if active[ent] or paused[ent] ~= nil then drop(ent) return end
	local l = last[ent]
	give(ent, l and IsValid(ent) and l[1] == ent:GetModel() and l[2] or nil)
end

strandhair = strandhair or {}
strandhair.Groom = Groom
function strandhair.Has(ent) return active[ent] ~= nil or paused[ent] ~= nil end
function strandhair.Give(ent, style, loud) return give(ent, style, not loud) end
function strandhair.Building() return #jobs end
strandhair.Remove = drop

local NOPE = {
	"Nope. This is Male_04's moment.",
	"Only Male_04 gets hair. Everyone else had their chance.",
	"They already have hair. He's been waiting since 2004.",
	"That's not Male_04.",
	"Male_04 only. Sorry, Male_07 fans.",
}
function strandhair.Nope() say(NOPE[math.random(#NOPE)]) end

local AXES = {Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0), Vector(0, 0, 1), Vector(0, 0, -1)}

-- 0 to 1, how much of the head a lamp sees
local function seenBy(lamp, at, to, dist, ent)
	if lamp.open then return 1 end
	local side = Vector(-to.y, to.x, 0)
	side = side:LengthSqr() > 1 and side:GetNormalized() * 3.5 or Vector(3.5, 0, 0)
	local up = side:Cross(to) / dist
	local filter, n = {lamp.owner or ent, ent}, 0
	local tr = util.TraceLine({start = lamp.pos, endpos = at, filter = filter, mask = MASK_OPAQUE})
	if tr.StartSolid and IsValid(tr.Entity) then filter[3] = tr.Entity end
	for _, p in ipairs({at, at + side, at - side, at + up, at - up}) do
		if util.TraceLine({start = lamp.pos, endpos = p, filter = filter, mask = MASK_OPAQUE}).Fraction > 0.95 then n = n + 1 end
	end
	return n / 5
end

local function lampLight(at, ent, list)
	for _, lamp in ipairs(Sources.Lamps()) do
		local to = at - lamp.pos
		local dist, along = to:Length(), to:Dot(lamp.dir)
		if dist > 8 and dist < lamp.far and along > 0 then
			local off = sqrt(max(0, dist * dist - along * along)) / along / lamp.tan
			local k = max(0, min(1, (1.1 - off) / 0.4)) * min(1, lamp.c + lamp.l / dist + lamp.q / dist ^ 2) * min(1, (1 - dist / lamp.far) / 0.4)
			if k * max(lamp.r, lamp.g, lamp.b) > 0.002 then k = k * seenBy(lamp, at, to, dist, ent) else k = 0 end
			if k > 0 then
				list[#list + 1] = {{-to.x / dist, -to.y / dist, -to.z / dist}, {k * lamp.r, k * lamp.g, k * lamp.b}, 1 / dist}
			end
		end
	end
end

-- 3 real lights, the rest gets mixed into soft light
local function updateLight(ent, hair, head)
	local first = hair.nextLight == 0
	local at = head + Vector(0, 0, 6)
	-- flashlights can flicker so check often
	hair.nextLight = CurTime() + (at:DistToSqr(EyePos()) < 700 * 700 and 0.025 or 0.08) + math.random() * 0.01
	local world, dyn = {}, {}
	for i, n in ipairs(AXES) do
		local a, b = render.ComputeLighting(at, n), render.ComputeDynamicLighting(at, n)
		world[i], dyn[i] = {a.x, a.y, a.z}, {b.x, b.y, b.z}
	end
	if CurTime() >= (hair.nextSky or 0) then
		hair.nextSky = CurTime() + 0.5
		hair.open = util.TraceLine({start = at, endpos = at + Vector(0, 0, 32768), filter = ent, mask = MASK_OPAQUE}).HitSky and 1 or 0.15
		if bit.band(util.PointContents(head), CONTENTS_WATER) ~= 0 then hair.wet = 1 end
	end
	hair.air = first and hair.open or hair.air + (hair.open - hair.air) * 0.05
	local sun, dir = util.GetSunInfo(), nil
	if sun and sun.direction and sun.direction.z > 0
		and util.TraceLine({start = at, endpos = at + sun.direction * 32768, filter = ent, mask = MASK_OPAQUE}).HitSky then
		dir = {sun.direction.x, sun.direction.y, sun.direction.z}
	end
	local d1, c1 = Lights.Split(world, dir)
	local list = Lights.Pair(dyn)
	lampLight(head, ent, list)
	Sources.AddPoints(at, list)
	local l2, l3 = Lights.Pick(list, dyn, {hair.light[2], hair.light[3]})
	for i = 1, 6 do for c = 1, 3 do world[i][c] = world[i][c] + dyn[i][c] + 0.003 end end
	local sky, ground, side = Lights.Soft(world)
	local now = {d1, l2[1], l3[1], c1, l2[2], l3[2], sky, ground, side}
	local l, k = hair.light, first and 1 or 0.7 -- no popping at shadow edges
	for i, v in ipairs(now) do
		local t = l[i] or {0, 0, 0}
		l[i] = t
		for c = 1, 3 do t[c] = t[c] + (max(-4, min(6, v[c])) - t[c]) * k end
		if i <= 3 then
			local n = sqrt(t[1] ^ 2 + t[2] ^ 2 + t[3] ^ 2)
			for c = 1, 3 do t[c] = n > 0.1 and t[c] / n or v[c] end
		end
	end
	hair.near = {0, l2[3], l3[3]}
end

local wind, M = {0, 0, 0}, {}

local function updateState(ent, hair, world, scale)
	local now = CurTime()
	if ent:WaterLevel() >= 3 then hair.wet = 1
	else hair.wet = max(0, hair.wet - (now - (hair.time or now)) / 20) end -- dries in 20 seconds
	hair.time = now
	hair.wetNow = max(hair.wet, cvWet:GetFloat())
	local own = hair.style and hair.style.color and hair.style
	hair.set:SetUnpacked(hair.wetNow * 0.55, cvThick:GetFloat() * scale, own and (own.grey or 0) or cvGrey:GetFloat(), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)
	if now >= hair.nextLight then updateLight(ent, hair, world:GetTranslation()) end
end

local function pose(ent, hair, size)
	local face = hair.groom.head.face
	if not face or size > 450 then return false end
	local f = hair.face
	if not f then
		f = {set = {}, now = {}, scale = 1, x = {}, y = {}, z = {}, moves = false}
		hair.face = f
		for v = 1, face.n do f.x[v], f.y[v], f.z[v] = 0, 0, 0 end
	end
	local now, set, scale = f.now, f.set, ent:GetFlexScale() or 1
	local changed = f.scale ~= scale
	-- server flexes are 0-1 of the range, client ones are raw
	local posed = ent.HasFlexManipulatior and ent:HasFlexManipulatior()
	for i, c in pairs(face.ctrl) do
		local w = ent:GetFlexWeight(i) or 0
		now[i] = posed and c.lo + (c.hi - c.lo) * w or w
	end
	if not posed then
		Face.Speech(ent, function(name, value)
			local i = face.named[name]
			if i then now[i] = now[i] + value end
		end)
	end
	for i, w in pairs(now) do
		if math.abs(w - (set[i] or 0)) > 0.002 then changed = true break end
	end
	if not changed then return false end
	f.set, f.now, f.scale = now, set, scale
	Face.Pose(face, now, scale, f.x, f.y, f.z)
	f.moves = false
	for v = 1, face.n do
		if math.abs(f.x[v]) + math.abs(f.y[v]) + math.abs(f.z[v]) > 0.01 then f.moves = true break end
	end
	return true
end

local function simulate(ent, hair, world, size)
	local s, moved = hair.sim, false
	local late = hair.simFrame and hair.simFrame < FrameNumber() - 1 and CurTime() - hair.simTime > 0.2
	hair.simFrame, hair.simTime = FrameNumber(), CurTime()
	if s then
		-- wasn't on screen, don't catch up in one step
		if late then s.M, s.U, s.acc = nil, nil, 0 end
		local w, t = cvWind:GetFloat() * hair.air, CurTime() * 0.15
		wind[1], wind[2], wind[3] = math.cos(t) * w, math.sin(t) * w, 0
		if ent:WaterLevel() >= 3 then wind[1], wind[2] = 0, 0 end
		M[1], M[2], M[3], M[4], M[5], M[6], M[7], M[8], M[9], M[10], M[11], M[12] = world:Unpack()
		local body = hair.groom.head.body
		local caps = capsules(function(i)
			local m = body[i] and ent:GetBoneMatrix(body[i])
			if m then
				local a, _, _, x, b, _, _, y, c, _, _, z = m:Unpack()
				return {x, y, z, sqrt(a * a + b * b + c * c)}
			end
		end)
		moved = Sim.Update(s, M, FrameTime(), wind, caps, hair.wetNow, size < 300 and 90 or 45)
		moved = moved or s.frac ~= hair.drawn
		hair.drawn = s.frac
	end
	local faced = pose(ent, hair, size)
	local h, c, bones, f = hair.groom.data, hair.ctrl, hair.bones, hair.face
	if s and (moved or faced) then
		local k = hair.curves
		Sim.Curves(s, k)
		local ride, X, Y, Z = f and f.moves and h.ride, f and f.x, f and f.y, f and f.z
		for g = 1, h.N do
			local q, x, y, z = g * 12 - 12, 0, 0, 0
			if ride then -- skin under this root moved
				for o = g * 6 - 5, g * 6 - 1, 2 do
					local v, w = ride[o], ride[o + 1]
					if v > 0 then x, y, z = x + X[v] * w, y + Y[v] * w, z + Z[v] * w end
				end
			end
			for o = q, q + 9, 3 do c[o + 1], c[o + 2], c[o + 3] = k[o + 1] + x, k[o + 2] + y, k[o + 3] + z end
			bones[g]:SetUnpacked(c[q + 1], c[q + 4], c[q + 7], c[q + 10], c[q + 2], c[q + 5], c[q + 8], c[q + 11],
				c[q + 3], c[q + 6], c[q + 9], c[q + 12], 0, 0, 0, 1)
		end
	end
	if h.handles and (faced or not c[h.N * 12 + 1]) then
		for i, v in ipairs(h.handles) do
			local q, x, y, z = (h.N + i) * 12 - 12, f and f.x[v] or 0, f and f.y[v] or 0, f and f.z[v] or 0
			for o = q, q + 9, 3 do c[o + 1], c[o + 2], c[o + 3] = x, y, z end
			bones[h.N + i]:SetUnpacked(x, x, x, x, y, y, y, y, z, z, z, z, 0, 0, 0, 1)
		end
	end
end

local fog = {0, 0, 0, 0, 0, 0}

local function updateFog()
	fog[1], fog[2], fog[3] = 0, 0, 0
	if render.GetFogMode() == MATERIAL_FOG_NONE then return end
	local from, to = render.GetFogDistances()
	if from and to and to > from then
		fog[1], fog[2] = from, 1 / (to - from)
		-- gm_construct returns -2 here sometimes and the hair turned white
		local d = render.GetFogMaxDensity and render.GetFogMaxDensity() or 1
		fog[3] = d > 0 and min(d, 1) or 0
		local r, g, b = render.GetFogColor()
		fog[4], fog[5], fog[6] = (r / 255) ^ 2.2, (g / 255) ^ 2.2, (b / 255) ^ 2.2
	end
end

local tipText, tip
local function tipColor()
	local text = cvTip:GetString()
	if text ~= tipText then
		tipText = text
		local r, g, b = text:match("^%s*(%d+)%s+(%d+)%s+(%d+)%s*$")
		tip = r and {min(r, 255), min(g, 255), min(b, 255)} or nil
	end
	return tip
end

local function colors(hair)
	local c = hair.style and hair.style.color
	if c then return c, hair.style.tip or c end
	c = {cvR:GetInt(), cvG:GetInt(), cvB:GetInt()}
	return c, tipColor() or c
end

local function set(name, x, y, z, w)
	shaderMat:SetFloat(name .. "_x", x) shaderMat:SetFloat(name .. "_y", y)
	shaderMat:SetFloat(name .. "_z", z) shaderMat:SetFloat(name .. "_w", w)
end

local function drawSkinned(hair, world, far, shadow)
	local l, root, ends = hair.light, colors(hair)
	local at = world:GetTranslation()
	updateFog()
	set("$c0", at.x, at.y, at.z, hair.wetNow)
	set("$c1", fog[1], fog[2], fog[3], render.GetToneMappingScaleLinear().x)
	set("$c2", l[7][1], l[7][2], l[7][3], hair.groom.head.radius * 0.95)
	set("$c3", l[8][1], l[8][2], l[8][3], fog[6])
	Lights.Send(shaderMat, {l[1], l[2], l[3]}, {l[4], l[5], l[6]}, hair.near, l[9],
		{Lights.Melanin(root[1], root[2], root[3])}, {Lights.Melanin(ends[1], ends[2], ends[3])}, fog[4], fog[5])

	-- far patches first
	local eye, order = EyePos(), {}
	for i, b in ipairs(not far and hair.groom.near or hair.groom.far) do order[i] = {b, (world * b.mid):DistToSqr(eye)} end
	table.sort(order, function(a, b) return a[2] > b[2] end)
	render.SetMaterial(shaderMat)
	render.OverrideDepthEnable(true, true)
	render.OverrideBlend(true, BLEND_SRC_ALPHA, BLEND_ONE_MINUS_SRC_ALPHA, BLENDFUNC_ADD)
	cam.PushModelMatrix(world)
	for _, o in ipairs(order) do
		-- stubble only makes stripes in the shadow map
		if not (shadow and o[1].stubble) then o[1].mesh:DrawSkinned(hair.palettes[o[1]]) end
	end
	cam.PopModelMatrix()
	render.OverrideBlend(false)
	render.OverrideDepthEnable(false)
end

-- no shader, so place and light everything in lua
local function drawSlow(hair, world)
	local rows, c, l = hair.groom.verts, hair.ctrl, hair.light
	local root, ends = colors(hair)
	local m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11, m12 = world:Unpack()
	local eye, thick = EyePos(), cvThick:GetFloat() * slowWidth * sqrt(m1 * m1 + m5 * m5 + m9 * m9)
	local v1, v2, v3, v4 = Vector(), Vector(), Vector(), Vector()
	local list = {}
	for i = 1, #rows - 1 do
		local a, b = rows[i], rows[i + 1]
		if a[1] == b[1] and a[1] % 3 == 0 then list[#list + 1] = i end
	end
	local seen, px, py, pz, qx, qy, qz, pr, pg, pb = 0
	local function place(v)
		local t, a, b, w = v[2], (v[3] - 1) * 12, (v[4] - 1) * 12, v[5]
		local u, x, y, z = 1 - t, v[6], v[7], v[8]
		local dx, dy, dz = v[SX], v[SY], v[SZ]
		if a >= 0 then
			local b0, b1, b2, b3 = u * u * u, 3 * t * u * u, 3 * t * t * u, t * t * t
			local e0, e1, e2, e3 = -3 * u * u, 3 * u * (u - 2 * t), 3 * t * (2 * u - t), 3 * t * t
			for k = 0, 9, 3 do
				local f, e = k == 0 and b0 or k == 3 and b1 or k == 6 and b2 or b3, k == 0 and e0 or k == 3 and e1 or k == 6 and e2 or e3
				local gx, gy, gz = c[a + k + 1] * (1 - w), c[a + k + 2] * (1 - w), c[a + k + 3] * (1 - w)
				if b >= 0 then gx, gy, gz = gx + c[b + k + 1] * w, gy + c[b + k + 2] * w, gz + c[b + k + 3] * w end
				x, y, z, dx, dy, dz = x + gx * f, y + gy * f, z + gz * f, dx + gx * e, dy + gy * e, dz + gz * e
			end
		end
		local X, Y, Z = m1 * x + m2 * y + m3 * z + m4, m5 * x + m6 * y + m7 * z + m8, m9 * x + m10 * y + m11 * z + m12
		local tx, ty, tz = m1 * dx + m2 * dy + m3 * dz, m5 * dx + m6 * dy + m7 * dz, m9 * dx + m10 * dy + m11 * dz
		local n = 1 / (sqrt(tx * tx + ty * ty + tz * tz) + 1e-9)
		tx, ty, tz = tx * n, ty * n, tz * n
		local ex, ey, ez = eye.x - X, eye.y - Y, eye.z - Z
		local sx, sy, sz = ty * ez - tz * ey, tz * ex - tx * ez, tx * ey - ty * ex
		local s = v[9] * thick / (sqrt(sx * sx + sy * sy + sz * sz) + 1e-9)
		sx, sy, sz = sx * s, sy * s, sz * s
		local k = -1.6 * math.log(max(5, min(159, v[OPEN])) / 159)
		local function lit(d)
			local along = tx * d[1] + ty * d[2] + tz * d[3]
			return sqrt(max(0, 1 - along * along)) * 0.6 / (1 + k)
		end
		local lit1, lit2, lit3, open, f = lit(l[1]), lit(l[2]), lit(l[3]), 1 / (1 + k * 0.6), v[FADE] / 255
		local col = {}
		for i = 1, 3 do
			local base = ((root[i] + (ends[i] - root[i]) * f) / 255) ^ 2.2
			col[i] = min(255, (base * (l[4][i] * lit1 + l[5][i] * lit2 + l[6][i] * lit3 + (l[7][i] + l[8][i]) * 0.5 * open)) ^ (1 / 2.2) * 255 * v[12])
		end
		return X - sx, Y - sy, Z - sz, X + sx, Y + sy, Z + sz, col[1], col[2], col[3]
	end
	render.SetMaterial(mat)
	for from = 1, #list, 1500 do
		local to = min(#list, from + 1499)
		mesh.Begin(MATERIAL_QUADS, to - from + 1)
		for n = from, to do
			local i = list[n]
			if i ~= seen then px, py, pz, qx, qy, qz, pr, pg, pb = place(rows[i]) end
			local ax, ay, az, bx, by, bz, r, g, b = place(rows[i + 1])
			seen = i + 1
			v1:SetUnpacked(px, py, pz) v2:SetUnpacked(qx, qy, qz) v3:SetUnpacked(bx, by, bz) v4:SetUnpacked(ax, ay, az)
			mesh.Position(v1) mesh.TexCoord(0, 0, rows[i][10]) mesh.Color(pr, pg, pb, 255) mesh.AdvanceVertex()
			mesh.Position(v2) mesh.TexCoord(0, 1, rows[i][10]) mesh.Color(pr, pg, pb, 255) mesh.AdvanceVertex()
			mesh.Position(v3) mesh.TexCoord(0, 1, rows[i + 1][10]) mesh.Color(r, g, b, 255) mesh.AdvanceVertex()
			mesh.Position(v4) mesh.TexCoord(0, 0, rows[i + 1][10]) mesh.Color(r, g, b, 255) mesh.AdvanceVertex()
			px, py, pz, qx, qy, qz, pr, pg, pb = ax, ay, az, bx, by, bz, r, g, b
		end
		mesh.End()
	end
end

local tint = Vector()
local function drawScalp(hair, world)
	local scalp, skin = hair.groom.scalp, hair.groom.skin
	if not scalp and not skin then return end
	local l, c = hair.light, colors(hair)
	for i = 1, 3 do
		tint[i] = min(1, c[i] / 255 * 0.55 * ((l[4][i] + l[5][i] + l[6][i]) * 0.45 + l[7][i]) ^ (1 / 2.2))
	end
	scalpMat:SetVector("$color", tint)
	render.SetMaterial(scalpMat)
	local f = hair.face and hair.face.moves and not hair.far and hair.face
	cam.PushModelMatrix(world)
	if scalp then scalp:Draw() end
	if skin and not f then skin.still:Draw() end
	cam.PopModelMatrix()
	if not skin or not f then return end
	skinMat:SetVector("$color", tint)
	render.SetMaterial(skinMat)
	local a, b, c, x, d, e, g, y, h, i, j, z = world:Unpack()
	local X, Y, Z = f.x, f.y, f.z
	local near = EyePos() -- tiny bit towards the camera or it z-fights
	near = (near - world:GetTranslation()):GetNormalized() * 0.08
	x, y, z = x + near.x, y + near.y, z + near.z
	for _, part in ipairs(skin) do
		local bones = part.bones
		if not bones then
			bones = {}
			for k = 1, BATCH + 1 do bones[k] = Matrix() end
			part.bones = bones
		end
		for k, v in ipairs(part.points) do
			local p, q, r
			if istable(v) then
				local v1, w1, v2, w2, v3, w3 = v[1], v[2], v[3], v[4], v[5], v[6]
				p = (X[v1] or 0) * w1 + (X[v2] or 0) * w2 + (X[v3] or 0) * w3
				q = (Y[v1] or 0) * w1 + (Y[v2] or 0) * w2 + (Y[v3] or 0) * w3
				r = (Z[v1] or 0) * w1 + (Z[v2] or 0) * w2 + (Z[v3] or 0) * w3
			else p, q, r = X[v] or 0, Y[v] or 0, Z[v] or 0 end
			bones[k]:SetUnpacked(a, b, c, x + a * p + b * q + c * r, d, e, g, y + d * p + e * q + g * r, h, i, j, z + h * p + i * q + j * r, 0, 0, 0, 1)
		end
		part.mesh:DrawSkinned(part.bones)
	end
end

local view = {}
local function updateView()
	local v = render.GetViewSetup and render.GetViewSetup() or {}
	local plain, aspect = math.tan(math.rad(v.fov_unscaled or 75) / 2), v.aspect or ScrW() / ScrH()
	local half = math.atan(max(plain * aspect * 0.75, math.tan(math.rad(v.fov or 90) / 2)) * sqrt(1 + 1 / (aspect * aspect)))
	view.eye, view.dir, view.sin, view.cos = EyePos(), EyeVector(), math.sin(half), math.cos(half)
	view.all = v.ortho or v.offcenter
	view.zoom = plain / 0.767 -- 1 at fov 75
end

local function inView(at, radius)
	if view.all then return true end
	local to = at - view.eye
	local along = to:Dot(view.dir)
	return sqrt(max(0, to:LengthSqr() - along * along)) * view.cos - along * view.sin < radius
end

local function show(ent, hair)
	if hair.old then
		if hair.groom.ready then release(hair.old.groom) hair.old = nil
		else return show(ent, hair.old) end
	end
	local groom = hair.groom
	if not groom.ready then
		if groom.failed then drop(ent) end
		return
	end
	if not hair.started then
		start(hair)
		if hair.announce then say(groom.data.N > 0 and ("Done, %d simulated strands."):format(groom.data.N) or "Done.") end
	end
	if not inView(ent:WorldSpaceCenter(), (45 + groom.reach) * max(1, hair.scale or 1)) then return end
	ent:SetupBones()
	local bm = ent:GetBoneMatrix(groom.head.bone)
	if not bm then return end
	local world = bm * groom.head.skull
	local x, _, _, _, y, _, _, _, z = world:Unpack()
	local scale = sqrt(x * x + y * y + z * z)
	hair.scale = scale
	if scale < 0.05 then return end -- hidden heads are scaled to 0
	local dist = view.eye:Distance(world:GetTranslation())
	if dist > GONE then return end
	local size = dist * view.zoom / scale
	hair.seen = min(size, hair.seen or size)
	if hair.still then size = max(size, FAR) end
	if hair.frame ~= FrameNumber() then
		hair.frame = FrameNumber()
		updateState(ent, hair, world, scale)
	end
	if hair.simFrame ~= FrameNumber() and (size < FAR or not hair.drawn) then simulate(ent, hair, world, size) end
	hair.far = size > (hair.far and LIGHT - 40 or LIGHT)
	drawScalp(hair, world)
	if hair.groom.gpu then drawSkinned(hair, world, hair.far)
	elseif groom.verts then drawSlow(hair, world) end
end

-- flashlight and lamp shadows
local function castShadow(ent, hair)
	if hair.old then hair = hair.old end
	local groom, eye = hair.groom, EyePos()
	if not hair.frame or hair.still or not groom.gpu or not groom.ready then return end
	local at = ent:WorldSpaceCenter()
	if at:DistToSqr(view.eye) > 2000 ^ 2 or (at - eye):Dot(EyeVector()) < -60 then return end
	ent:SetupBones()
	local bm = ent:GetBoneMatrix(groom.head.bone)
	if not bm then return end
	local world = bm * groom.head.skull
	if hair.scale < 0.05 or eye:Distance(world:GetTranslation()) < 14 * hair.scale then return end -- his own flashlight is inside his head
	drawSkinned(hair, world, true, true)
end

-- only the nearest heads get physics
timer.Create("StrandHairCrowd", 0.25, 0, function()
	local list = {}
	for _, hair in pairs(active) do
		if hair.seen then list[#list + 1] = hair else hair.still = false end
	end
	table.sort(list, function(a, b) return a.seen < b.seen end)
	for i, hair in ipairs(list) do hair.still, hair.seen = i > cvCrowd:GetInt(), nil end
end)

local INVISIBLE = {["models/effects/vol_light001"] = true, ["models/effects/vol_light001.mdl"] = true}
local function hidden(ent)
	local mode = ent:GetRenderMode()
	return ent:GetNoDraw() or mode == RENDERMODE_NONE or mode ~= RENDERMODE_NORMAL and ent:GetColor().a < 40
		or INVISIBLE[string.lower(ent:GetMaterial() or "")] or false
end

local function eachVisible(draw)
	local me = LocalPlayer()
	local watched = IsValid(me) and me:GetObserverMode() == OBS_MODE_IN_EYE and me:GetObserverTarget() or nil
	for ent, hair in pairs(active) do
		if not IsValid(ent) or ent:GetModel() ~= hair.model then
			drop(ent)
		elseif not ent:IsDormant() and not hidden(ent) and not (ent.Alive and not ent:Alive())
			and not (ent == me and not ent:ShouldDrawLocalPlayer())
			and not (ent == watched and (view.eye or EyePos()):DistToSqr(ent:EyePos()) < 400) then
			draw(ent, hair)
		end
	end
end

-- 3rd argument, the 2nd is always true on maps without a 3d skybox
hook.Add("PostDrawOpaqueRenderables", "StrandHair", function(depth, _, skybox3d)
	if depth or skybox3d or not cvEnable:GetBool() then return end
	updateView()
	eachVisible(show)
end)

-- no hook runs for shadow maps but models do get drawn, so one invisible model draws the hair in there
local SHADOW_MAP = 0x40000000
local caster
local function keepCaster()
	if IsValid(caster) or not shaderMat or not next(active) then return end
	caster = ClientsideModel("models/props_junk/popcan01a.mdl", RENDERGROUP_OPAQUE)
	if not IsValid(caster) then return end
	caster:SetPos(vector_origin)
	caster:SetRenderBounds(Vector(-32768, -32768, -32768), Vector(32768, 32768, 32768))
	caster.RenderOverride = function(_, flags)
		if bit.band(flags or 0, SHADOW_MAP) ~= 0 and cvEnable:GetBool() then eachVisible(castShadow) end
	end
end

-- ragdoll keeps the hair
hook.Add("CreateClientsideRagdoll", "StrandHair", function(ent, ragdoll)
	local hair = active[ent]
	if not hair or not IsValid(ragdoll) or ragdoll:GetModel() ~= hair.model then return end
	if hair.old and not hair.groom.ready then hair = hair.old end
	local copy = newHair(ragdoll, hair.groom, hair.style)
	active[ragdoll], copy.wet = copy, hair.wet
	if not hair.started then return end
	start(copy)
	copy.light, copy.near, copy.nextLight, copy.air = table.Copy(hair.light), hair.near, CurTime(), hair.air
	if copy.sim then
		for _, k in ipairs({"X", "Y", "Z", "VX", "VY", "VZ"}) do copy.sim[k] = table.Copy(hair.sim[k]) end
	end
end)

net.Receive("StrandHairSay", function()
	local ent, name, pitch, change = net.ReadEntity(), net.ReadString(), net.ReadUInt(8), net.ReadBool()
	if IsValid(ent) and active[ent] then Face.Say(ent, (name:gsub("^[%*#@<>%^%)%(}$!%?&~`%+%%]+", "")), pitch / 100, change) end
end)

hook.Add("Think", "StrandHair", function()
	work()
	keepCaster()
	if IsValid(dummy) then -- turn him around so the hair moves
		dummy:SetAngles(Angle(0, dummy.Yaw + math.sin(CurTime() * 1.8) * 60, 0))
		dummy:FrameAdvance()
	end
end)

concommand.Add("strandhair_dummy", function(ply)
	if IsValid(dummy) then drop(dummy) dummy:Remove() dummy = nil return end
	local tr = ply:GetEyeTrace()
	dummy = ClientsideModel("models/player/group01/male_04.mdl", RENDERGROUP_OPAQUE)
	if not IsValid(dummy) then say("Couldn't create the test model.") return end
	dummy.Yaw = ply:EyeAngles().y + 180
	dummy:SetPos(tr.HitPos)
	dummy:SetAngles(Angle(0, dummy.Yaw, 0))
	dummy:ResetSequence(max(0, dummy:LookupSequence("idle_all_01")))
	give(dummy)
end, nil, "Spawn or remove a turning test model with hair")

cvars.AddChangeCallback("strandhair_enable", function()
	if cvEnable:GetBool() then
		for _, ent in ipairs(table.GetKeys(paused)) do
			local style = paused[ent] or nil
			paused[ent] = nil
			if IsValid(ent) then give(ent, style, true) end
		end
	else
		for _, ent in ipairs(table.GetKeys(active)) do
			local style = active[ent].style or false
			drop(ent)
			paused[ent] = style
		end
	end
end, "StrandHair")

concommand.Add("strandhair_target", function(ply)
	local ent = ply:GetEyeTrace().Entity
	if IsValid(ent) then toggle(ent) else say("Look at Male_04 first.") end
end, nil, "Toggle hair on the Male_04 you are looking at")

local function rebuild()
	for _, ent in ipairs(table.GetKeys(active)) do if IsValid(ent) then give(ent, active[ent].style, true) end end
end

concommand.Add("strandhair_rebuild", rebuild, nil, "Apply new guide and ribbon settings")
for _, name in ipairs({"style", "beard", "type", "gpu"}) do cvars.AddChangeCallback("strandhair_" .. name, rebuild, "StrandHair") end
cvars.AddChangeCallback("strandhair_length", function() timer.Create("StrandHairLength", 0.5, 1, rebuild) end, "StrandHair") -- wait for the slider

concommand.Add("strandhair_list", function()
	for _, name in ipairs({"Styles", "Beards"}) do print("[GHair] " .. name .. ": " .. table.concat(table.GetKeys(Groom[name]), ", ")) end
end, nil, "Print every hairstyle and beard")
