-- look = "style|beard|curl type|length|r g b|tip r g b|grey"
strandhair = strandhair or {}

local KEY = "StrandHair"
local HEAD = "ValveBiped.Bip01_Head1"

local BALD = "-" -- bald again :(
local HIS = "slickback|boxedbeard|0|9|92 54 30||0"

-- addon versions of him count too, female_04 doesn't
function strandhair.IsMale04(ent)
	return string.find(string.lower(ent:GetModel() or ""), "[/\\]male_04[^/\\]*%.mdl$") ~= nil
end

-- rebel keeps the beanie so he only gets the beard
function strandhair.HasBeanie(ent)
	return string.find(string.lower(ent:GetModel()), "group03[/\\]") ~= nil
end

for i, name in ipairs({"Citizen", "Refugee", "Rebel", "Medic"}) do
	local group = ({"group01", "group02", "group03", "group03m"})[i]
	list.Set("NPC", "npc_male04_" .. group, {
		Name = "Male_04 (" .. name .. ")",
		Class = "npc_citizen",
		Category = "GHair",
		Model = "models/humans/" .. group .. "/male_04.mdl",
		KeyValues = {citizentype = 4}, -- or he spawns as someone else
	})
end

local function number(text, low, high)
	local n = tonumber(text)
	if not n or n ~= n then return end
	return math.Clamp(n, low, high)
end

local function color(text)
	local r, g, b = string.match(text, "^(%d+) (%d+) (%d+)$")
	if r then return {number(r, 0, 255), number(g, 0, 255), number(b, 0, 255)} end
end

function strandhair.ParseLook(text)
	if not isstring(text) or #text > 120 then return end
	local p = string.Explode("|", text)
	if #p ~= 7 or not string.match(p[1], "^%l+$") or not string.match(p[2], "^%l+$") then return end
	local kind, length, grey = number(p[3], 0, 4), number(p[4], 2, 30), number(p[7], 0, 1)
	local main, tip = color(p[5]), color(p[6])
	if not kind or not length or not grey or not main or p[6] ~= "" and not tip then return end
	-- round it so heads can share hair
	kind, length, grey = math.floor(kind), math.floor(length * 2 + 0.5) / 2, math.floor(grey * 100 + 0.5) / 100
	return table.concat({p[1], p[2], kind, length, table.concat(main, " "), tip and table.concat(tip, " ") or "", grey}, "|"),
		{style = p[1], beard = p[2], type = kind, length = length, color = main, tip = tip, grey = grey}
end

function strandhair.CanHaveLook(ent)
	return IsValid(ent) and (ent:IsPlayer() or ent:IsNPC() or ent:IsNextBot() or ent:IsRagdoll()) and ent:LookupBone(HEAD) ~= nil and strandhair.IsMale04(ent)
end

function strandhair.Look(ent)
	if not strandhair.CanHaveLook(ent) then return "" end
	local look = ent:GetNW2String(KEY, "")
	if look == "" then return CLIENT and strandhair.Mine(ent) or HIS end
	return look ~= BALD and look or ""
end

-- only admins can touch other players
local function allowed(ply, ent)
	return strandhair.CanHaveLook(ent) and (not ent:IsPlayer() or ent == ply or ply:IsAdmin())
end

if SERVER then
	AddCSLuaFile()
	util.AddNetworkString(KEY)

	-- nil makes him bald
	function strandhair.SetLook(ent, text)
		local look = BALD
		if text and text ~= BALD then look = strandhair.ParseLook(text) end
		if not look or not strandhair.CanHaveLook(ent) then return false end
		ent:SetNW2String(KEY, look)
		if not ent:IsPlayer() then duplicator.StoreEntityModifier(ent, KEY, {Look = look}) end
		return true
	end

	duplicator.RegisterEntityModifier(KEY, function(_, ent, data) strandhair.SetLook(ent, data.Look) end)

	-- max 4 updates a second per player
	net.Receive(KEY, function(bits, ply)
		if bits > 1100 then return end
		local on, look = net.ReadBool(), strandhair.ParseLook(net.ReadString())
		if not look then return end
		ply.StrandHairNext = {on, look}
		if ply.StrandHairWaiting then return end
		ply.StrandHairWaiting = true
		timer.Simple(0.25, function()
			if not IsValid(ply) then return end
			ply.StrandHairWaiting = nil
			local wasOn = ply.StrandHairOn
			ply.StrandHairOn, ply.StrandHairLook = ply.StrandHairNext[1], ply.StrandHairNext[2]
			if ply.StrandHairOn then ply:SetNW2String(KEY, ply.StrandHairLook)
			elseif wasOn then ply:SetNW2String(KEY, "") end -- don't remove hair an admin gave him
		end)
	end)

	hook.Add("CreateEntityRagdoll", KEY, function(ent, ragdoll)
		local look = ent:GetNW2String(KEY, "")
		if look ~= "" then strandhair.SetLook(ragdoll, look) end
	end)
else
	strandhair.BuildPanel = include("strandhair/menu.lua").Build
	local cvSelf = CreateClientConVar("strandhair_self_on", "0", true, false, "Your own hairstyle instead of the usual one, if you are Male_04")

	local function cv(name) return GetConVar("strandhair_" .. name) end

	local function mine()
		local style, beard, tip = string.lower(cv("style"):GetString()), string.lower(cv("beard"):GetString()), cv("tip"):GetString()
		return strandhair.ParseLook(table.concat({strandhair.Groom.Styles[style] and style or "slickback", strandhair.Groom.Beards[beard] and beard or beard == "" and "boxedbeard" or "none",
			cv("type"):GetInt(), cv("length"):GetFloat(), cv("r"):GetInt() .. " " .. cv("g"):GetInt() .. " " .. cv("b"):GetInt(),
			color(tip) and tip or "", cv("grey"):GetFloat()}, "|"))
	end

	-- server doesn't have the addon, only i can see it
	function strandhair.Mine(ent)
		return ent == LocalPlayer() and cvSelf:GetBool() and util.NetworkStringToID(KEY) == 0 and mine()
	end

	local applied, sent = setmetatable({}, {__mode = "k"}), nil

	local function update(ent)
		local text = strandhair.Look(ent)
		local before = applied[ent]
		if text == "" then
			if before then
				applied[ent] = nil
				strandhair.Remove(ent)
			end
			return
		end
		local key = text .. "|" .. (ent:GetModel() or "")
		if before == key or ent:IsDormant() then return end
		if not before and strandhair.Has(ent) and ent:GetNW2String(KEY, "") == "" then return end -- corpse already has his
		local look, style = strandhair.ParseLook(text)
		if not look then return end
		applied[ent] = key
		if not strandhair.Groom.Styles[style.style] then style.style = "slickback" end
		if not strandhair.Give(ent, style) then strandhair.Remove(ent) end
	end

	timer.Create(KEY .. "Looks", 0.5, 0, function()
		local me = LocalPlayer()
		if not IsValid(me) then return end
		local on, look = cvSelf:GetBool(), mine()
		local state = tostring(on) .. look
		if state ~= sent and util.NetworkStringToID(KEY) ~= 0 then
			sent = state
			net.Start(KEY)
			net.WriteBool(on)
			net.WriteString(look)
			net.SendToServer()
		end
		for _, ent in ipairs(ents.GetAll()) do update(ent) end
	end)

	-- don't wait for the timer or the ragdoll is bald for a moment
	hook.Add("NetworkEntityCreated", KEY, function(ent)
		if ent:GetClass() ~= "prop_ragdoll" then return end
		timer.Simple(0.05, function() if IsValid(ent) then update(ent) end end)
	end)

	concommand.Add("strandhair_self", function()
		if not strandhair.IsMale04(LocalPlayer()) then return strandhair.Nope() end
		cvSelf:SetBool(not cvSelf:GetBool())
	end, nil, "Toggle your own hairstyle, if you are Male_04")

	concommand.Add("strandhair_wear", function(_, _, args)
		local look, t = strandhair.ParseLook(table.concat(args, " "))
		if not look then return end
		for name, value in pairs({style = t.style, beard = t.beard, type = t.type, length = t.length, r = t.color[1], g = t.color[2], b = t.color[3],
			tip = t.tip and table.concat(t.tip, " ") or "", grey = t.grey}) do cv(name):SetString(tostring(value)) end
	end, nil, "Use a look you copied")

	hook.Add("PopulateToolMenu", KEY, function()
		spawnmenu.AddToolMenuOption("Utilities", "GHair", "StrandHairSettings", "Hair and beards", "", "", strandhair.BuildPanel)
	end)
end

properties.Add("strandhair", {
	MenuLabel = "GHair",
	Order = 1450,
	MenuIcon = "icon16/user_edit.png",
	Filter = function(_, ent, ply)
		return allowed(ply, ent) and gamemode.Call("CanProperty", ply, "strandhair", ent) ~= false
	end,
	Action = function() end,
	MenuOpen = function(self, option, ent)
		local menu = option:AddSubMenu()
		menu:AddOption("Give him my hairstyle", function() self:Send(ent, true) end):SetIcon("icon16/cut.png")
		local look = strandhair.Look(ent)
		if look == "" then return end
		menu:AddOption("Copy his hairstyle", function() RunConsoleCommand("strandhair_wear", look) end):SetIcon("icon16/page_copy.png")
		menu:AddOption("Make him bald again", function() self:Send(ent, false) end):SetIcon("icon16/cross.png")
	end,
	Send = function(self, ent, give)
		self:MsgStart()
		net.WriteEntity(ent)
		net.WriteBool(give)
		self:MsgEnd()
	end,
	Receive = function(self, _, ply)
		local ent, give = net.ReadEntity(), net.ReadBool()
		if not self:Filter(ent, ply) or ent:GetPos():DistToSqr(ply:GetShootPos()) > 1200 * 1200 then return end
		if not give then strandhair.SetLook(ent) elseif ply.StrandHairLook then strandhair.SetLook(ent, ply.StrandHairLook) end
	end,
})
strandhair.Allowed = allowed
