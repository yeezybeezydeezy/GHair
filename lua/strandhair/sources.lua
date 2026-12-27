-- finds every light that isn't baked into the map
local CLASSES = {"env_projectedtexture", "light_dynamic"}
local NET = "StrandHairLights"
local max, min = math.max, math.min

-- clients can't read map light settings so the server sends them
if SERVER then
	util.AddNetworkString(NET)
	local function lit()
		local list = {}
		for i, class in ipairs(CLASSES) do
			for _, e in ipairs(ents.FindByClass(class)) do
				local parent = e:GetParent()
				local v = e:GetInternalVariable(i == 1 and "m_bState" or "m_On") and not (IsValid(parent) and parent:GetClass() == "gmod_lamp") and e:GetSaveTable(true)
				local l
				if v and i == 1 and not tobool(v.lightonlytarget) then
					local c = v.m_LinearFloatLightColor
					l = {c.x, c.y, c.z, v.farz or 0, v.lightfov or 90, tobool(v.enableshadows) and 1 or 0, v.nearz or 0}
				elseif v and i == 2 and bit.band(e:GetSpawnFlags(), 2) == 0 then
					local c = e:GetColor()
					l = {c.r, c.g, c.b, v.distance or 0, v._cone or 0, v.brightness or 0, v._inner_cone or 0, v.style or 0}
				end
				if l then
					local p, d = e:GetPos(), e:GetForward()
					l[8], l.point = l[8] or 0, i == 2
					l.pos = Vector(math.Round(p.x), math.Round(p.y), math.Round(p.z))
					l.dir, l.id = d, #list + 1
					l.text = util.TableToJSON({i, l.pos.x, l.pos.y, l.pos.z, math.Round(d.x, 2), math.Round(d.y, 2), math.Round(d.z, 2), unpack(l, 1, 8)})
					list[#list + 1] = l
				end
			end
		end
		return list
	end
	timer.Create(NET, 0.1, 0, function()
		local all = lit()
		for _, ply in ipairs(player.GetHumans()) do
			local eye, list, texts = ply:EyePos(), {}, {}
			for _, l in ipairs(all) do
				if l.pos:DistToSqr(eye) < 4000 ^ 2 then list[#list + 1] = l end
			end
			if #list > 24 then
				table.sort(list, function(a, b) return a.pos:DistToSqr(eye) < b.pos:DistToSqr(eye) end)
				for k = #list, 25, -1 do list[k] = nil end
				table.sort(list, function(a, b) return a.id < b.id end)
			end
			for k = 1, #list do texts[k] = list[k].text end
			local text, old = table.concat(texts, "|"), ply.StrandHairLights or {"", 0}
			if text ~= old[1] or text ~= "" and CurTime() > old[2] + 3 then -- again for people who just joined
				ply.StrandHairLights = {text, CurTime()}
				net.Start(NET)
				net.WriteUInt(#texts, 5)
				for k = 1, #texts do
					local l = list[k]
					net.WriteBool(l.point)
					net.WriteVector(l.pos)
					net.WriteVector(l.dir * 100)
					for n = 1, 8 do net.WriteFloat(l[n]) end
				end
				net.Send(ply)
			end
		end
	end)
	return
end

strandhair = strandhair or {}
local Sources = {}

local fromMap = {}
net.Receive(NET, function()
	fromMap = {}
	for i = 1, net.ReadUInt(5) do
		local l = {point = net.ReadBool(), pos = net.ReadVector(), dir = net.ReadVector():GetNormalized()}
		for k = 1, 8 do l[k] = net.ReadFloat() end
		fromMap[i] = l
	end
end)

-- no way to list ProjectedTextures, so catch them when they're made
local projected = strandhair.Projected or setmetatable({}, {__mode = "k"})
if not strandhair.Projected and ProjectedTexture then
	local make = ProjectedTexture
	function ProjectedTexture(...)
		local light = make(...)
		if light then projected[light] = true end
		return light
	end
end
strandhair.Projected = projected

-- dx12 returns nothing from ComputeDynamicLighting, so catch DynamicLight() too
local clustered = ConVarExists("r_clustered_lighting_enable") and GetConVar("r_clustered_lighting_enable")
local points = strandhair.Points or {}
local function over(f, now) -- some get remade every frame
	return now > max(tonumber(f.dietime) or 0, f.at + 0.05) or now < f.at - 1
end
if not strandhair.Points and clustered and DynamicLight then
	local meta = FindMetaTable("dlight_t")
	local make, write = DynamicLight, meta and meta.__newindex
	if isfunction(write) then
		local fields, prune = setmetatable({}, {__mode = "k"}), 0
		function DynamicLight(index, elight, ...)
			if CurTime() > prune or prune > CurTime() + 2 then
				prune = CurTime() + 1
				for key, f in pairs(points) do if over(f, CurTime()) then points[key] = nil end end
			end
			local light = make(index, elight, ...)
			if light then
				local new = {at = CurTime()}
				fields[light] = new
				index = tonumber(index) or 0
				points[index == 0 and new or index + (elight and 2 ^ 20 or 0)] = new
			end
			return light
		end
		meta.__newindex = function(light, key, value)
			local f = fields[light]
			if f and isstring(key) then f[string.lower(key)] = isvector(value) and Vector(value) or value end
			return write(light, key, value)
		end
	end
end
strandhair.Points = points

local LAMP = 0.625
local lamps, lampsAt = {}, -1

-- flashlights, lamps and projected textures
function Sources.Lamps()
	if lampsAt == FrameNumber() then return lamps end
	lamps, lampsAt = {}, FrameNumber()
	local function add(pos, dir, fov, r, g, b, near, far, c, l, q, owner, open)
		if far > 0 and max(r, g, b) > 0 then
			lamps[#lamps + 1] = {pos = pos + dir * min(near, 40), dir = dir, -- lights are usually inside their own prop
				 tan = math.tan(math.rad(math.Clamp(fov, 1, 170) / 2)), r = r * LAMP, g = g * LAMP, b = b * LAMP, far = far, c = c, l = l, q = q, owner = owner, open = open}
		end
	end
	for _, ply in ipairs(player.GetAll()) do
		if ply:FlashlightIsOn() and not ply:IsDormant() then add(ply:GetShootPos(), ply:EyeAngles():Forward(), 45, 1, 1, 1, 0, 900, 0, 100, 0, ply) end
	end
	for _, e in ipairs(ents.FindByClass("gmod_lamp")) do
		if e.GetOn and e:GetOn() and not e:IsDormant() then
			local info, c, b = e:GetLightInfo(), e:GetColor(), e:GetBrightness()
			add(e:LocalToWorld(info.Offset), e:LocalToWorldAngles(info.Angle):Forward(), e:GetLightFOV(),
				c.r / 255 * b, c.g / 255 * b, c.b / 255 * b, 0, e:GetDistance(), 0, 100, 0, e)
		end
	end
	for light in pairs(projected) do
		if not light:IsValid() then projected[light] = nil
		elseif not light:GetOrthographic() then -- stands in for the sun, already have that
			local c, b = light:GetColor(), light:GetBrightness()
			add(light:GetPos(), light:GetAngles():Forward(), max(light:GetHorizontalFOV(), light:GetVerticalFOV()), c.r / 255 * b, c.g / 255 * b, c.b / 255 * b,
				light:GetNearZ(), light:GetFarZ(), light:GetConstantAttenuation(), light:GetLinearAttenuation(), light:GetQuadraticAttenuation(), nil, not light:GetEnableShadows())
		end
	end
	for _, l in ipairs(fromMap) do
		if not l.point then add(l.pos, l.dir, l[5], l[1], l[2], l[3], l[7], l[4], 0, 100, 0, nil, l[6] == 0) end
	end
	return lamps
end

-- light styles, a = dark, m = normal, z = double
local STYLES = {"mmnmmommommnonmmonqnmmo", "abcdefghijklmnopqrstuvwxyzyxwvutsrqponmlkjihgfedcba", "mmmmmaaaaammmmmaaaaaabcdefgabcdefg", "mamamamamama",
	"jklmnopqrstuvwxyzyxwvutsrqponmlkj", "nmonqnmomnmomomno", "mmmaaaabcdefgmmmmaaaammmaamm", "mmmaaammmaaammmabcdefaaaammmmabcdefmmmaaaa",
	"aaaaaaaazzzzzzzz", "mmamammmmammamamaaamammma", "abcdefghijklmnopqrrqponmlkjihgfedcba", "mmnnmmnnnmmnn"}
local function style(n, now)
	local s = STYLES[n]
	if not s then return 1 end
	local i = math.floor(now * 10) % #s + 1
	return (string.byte(s, i) - 97) / 12
end

function Sources.AddPoints(at, list)
	if not clustered or clustered:GetInt() == 0 then return end
	local now = CurTime()
	local function add(pos, r, g, b, exponent, size, dir, inner, outer, least, kind)
		local to = pos - at
		local d = max(8, to:Length())
		if d >= size then return end
		local k = 2 ^ math.Clamp(math.floor(exponent), -8, 8) / 255 * max(least, 1 / 256) * (size * size / (d * d) - 1) * style(kind, now)
		if dir and outer > 0 then
			local a, i, o = -to:Dot(dir) / d, math.cos(math.rad(min(inner, outer))), math.cos(math.rad(outer))
			k = k * math.Clamp((a - o) / max(1e-3, i - o), 0, 1)
		end
		if k * max(r, g, b) > 0.002 then list[#list + 1] = {{to.x / d, to.y / d, to.z / d}, {r * k, g * k, b * k}, 1 / d} end
	end
	for key, f in pairs(points) do
		local size = (tonumber(f.size) or 0) - (tonumber(f.decay) or 0) * (now - f.at)
		if over(f, now) or size <= 0 then points[key] = nil
		elseif f.pos and not tobool(f.nomodel) then
			add(f.pos, f.r or 0, f.g or 0, f.b or 0, f.brightness or 0, size, f.dir, f.innerangle or 0, f.outerangle or 0, f.minlight or 0, f.style)
		end
	end
	for _, l in ipairs(fromMap) do
		if l.point then add(l.pos, l[1], l[2], l[3], l[6], l[4], l.dir, l[7], l[5], 0, l[8]) end
	end
end

return Sources
