local STYLES = {
	{"Short", {bald = "Bald", induction = "Induction cut", buzz = "Buzz cut", skinfade = "Skin fade", crewcut = "Crew cut", caesar = "Caesar", frenchcrop = "French crop",
		flattop = "Flat top", spiky = "Spiky", bedhead = "Bedhead", quiff = "Quiff", pompadour = "Pompadour", fauxhawk = "Faux hawk", mohawk = "Mohawk",
		sidepart = "Side part", sideswept = "Side swept", undercut = "Undercut", pixie = "Pixie", coils = "Coils"}},
	{"Medium and long", {slickback = "Slicked back", longslick = "Long slicked back", curtains = "Curtains", centerpart = "Center part", mullet = "Mullet", skullet = "Skullet", shag = "Shag",
		bob = "Bob", lob = "Long bob", bangs = "Bangs", straight = "Straight", longstraight = "Long straight", waves = "Waves", longwaves = "Long waves",
		curls = "Curls", bigcurls = "Big curls", curlybob = "Curly bob", afro = "Afro"}},
	{"Tied, braids and locs", {ponytail = "Ponytail", highpony = "High ponytail", sidepony = "Side ponytail", ponybangs = "Ponytail and bangs", bun = "Bun", topknot = "Top knot",
		manbun = "Man bun", twinbuns = "Twin buns", pigtails = "Pigtails", halfup = "Half up", cornrows = "Cornrows", cornrowsfade = "Cornrows and fade",
		dutchbraids = "Dutch braids", boxbraids = "Box braids", locs = "Locs", shortlocs = "Short locs"}},
}
local BEARDS = {
	{"Stubble", {fiveoclock = "Five o'clock shadow", shortstubble = "Short stubble", heavystubble = "Heavy stubble", shapedstubble = "Shaped stubble", designerstubble = "Designer stubble",
		teen = "First beard", lightgrowth = "Light growth", mediumgrowth = "Medium growth", heavygrowth = "Heavy growth", patchybeard = "Patchy beard"}},
	{"Mustaches", {chevron = "Chevron", pencil = "Pencil", lampshade = "Lampshade", painter = "Painter's brush", walrus = "Walrus", bandit = "Bandit", wispy = "Wispy", hipster = "Hipster",
		handlebar = "Handlebar", imperial = "Imperial", english = "English", dali = "Dali", fumanchu = "Fu Manchu", halfhorseshoe = "Half horseshoe", cowboyhorseshoe = "Cowboy horseshoe",
		beardstache = "Beardstache", horseshoegrowth = "Horseshoe and growth"}},
	{"Chin", {soulpatch = "Soul patch", royale = "Royale", chinpatch = "Chin patch", halfhorseshoechin = "Half horseshoe and chin", goatee = "Goatee", goateegrowth = "Goatee and growth",
		doorknocker = "Door knocker", vandyke = "Van Dyke", anchor = "Anchor", balbo = "Balbo", goatpatch = "Goat patch", patchygoatee = "Patchy goatee", patchyhorseshoe = "Patchy horseshoe",
		chinapron = "Chin apron", chinstrap = "Chin strap", chincurtain = "Chin curtain", amish = "Amish", neckbeard = "Neckbeard"}},
	{"Beards", {muttonchops = "Mutton chops", friendlychops = "Friendly mutton chops", shortboxed = "Short boxed beard", boxedbeard = "Boxed beard", fullbeard = "Full beard", scruffy = "Scruffy beard",
		ducktail = "Ducktail", forked = "Forked beard", chinpuff = "Chin puff", garibaldi = "Garibaldi", verdi = "Verdi", chevronwoodsprite = "Wood sprite", horseshoewoodsprite = "Horseshoe wood sprite",
		viking = "Viking braid", twinbraids = "Twin braids", lumberjack = "Lumberjack", wizard = "Wizard"}},
}
local NATURAL = {{"Black", 18, 14, 12}, {"Dark brown", 52, 32, 20}, {"Brown", 120, 70, 38}, {"Light brown", 145, 100, 64}, {"Auburn", 112, 44, 24}, {"Ginger", 185, 88, 36},
	{"Dark blonde", 168, 128, 78}, {"Blonde", 208, 168, 108}, {"Platinum", 234, 218, 184}, {"Silver", 186, 180, 170}, {"White", 228, 225, 218}}
local DYED = {{"Red", 190, 20, 24}, {"Pink", 235, 110, 165}, {"Purple", 112, 48, 160}, {"Blue", 36, 80, 200}, {"Teal", 20, 150, 150}, {"Green", 44, 150, 60}}
local LOOKS = {
	["The usual"] = {"slickback", "boxedbeard", 0, 9, {92, 54, 30}},
	["Surfer"] = {"waves", "shortstubble", 2, 11, {145, 100, 64}, "234 218 184"},
	["Rock star"] = {"mullet", "hipster", 0, 12, {52, 32, 20}},
	["Lumberjack"] = {"undercut", "lumberjack", 0, 11, {112, 44, 24}},
	["Old sailor"] = {"crewcut", "garibaldi", 0, 11, {52, 32, 20}, "", 0.65},
	["Disco"] = {"afro", "goatee", 4, 11, {18, 14, 12}},
}
local SAVED = {"style", "beard", "type", "length", "thickness", "r", "g", "b", "tip", "grey"}

local function set(name, value) RunConsoleCommand("strandhair_" .. name, tostring(value)) end
local function is(name, value) return GetConVar("strandhair_" .. name):GetString() == tostring(value) end
local function frame(on, w, h)
	if not on then return end
	surface.SetDrawColor(255, 150, 40)
	surface.DrawOutlinedRect(0, 0, w, h, 3)
end

local function flow(panel)
	local list = vgui.Create("DIconLayout")
	list:SetSpaceX(4)
	list:SetSpaceY(4)
	panel:AddItem(list)
	return list
end

local function pictures(panel, cvar, groups)
	for _, group in ipairs(groups) do
		panel:Help(group[1])
		local list = flow(panel)
		for name, label in SortedPairsByValue(group[2]) do
			local b = list:Add("DImageButton")
			b:SetSize(64, 64)
			b:SetImage("strandhair/icons/" .. name .. ".png")
			b:SetTooltip(label)
			b.DoClick = function() set(cvar, name) end
			b.PaintOver = function(_, w, h) frame(is(cvar, name), w, h) end
		end
	end
end

local function swatches(panel, colors, pick, picked)
	local list = flow(panel)
	for _, c in ipairs(colors) do
		local b = list:Add("DButton")
		b:SetSize(26, 26)
		b:SetText(c[2] and "" or "X")
		b:SetTooltip(c[1])
		b.DoClick = function() pick(c) end
		b.Paint = c[2] and function(_, w, h)
			surface.SetDrawColor(c[2], c[3], c[4])
			surface.DrawRect(0, 0, w, h)
			frame(picked(c), w, h)
		end or nil
	end
end

local function build(panel)
	local presets = vgui.Create("ControlPresets", panel)
	local options = {}
	for name, l in pairs(LOOKS) do
		options[name] = {strandhair_style = l[1], strandhair_beard = l[2], strandhair_type = tostring(l[3]), strandhair_length = tostring(l[4]),
			strandhair_r = tostring(l[5][1]), strandhair_g = tostring(l[5][2]), strandhair_b = tostring(l[5][3]), strandhair_tip = l[6] or "", strandhair_grey = tostring(l[7] or 0)}
	end
	presets:SetOptions(options)
	presets:SetPreset("strandhair")
	for _, name in ipairs(SAVED) do presets:AddConVar("strandhair_" .. name) end
	panel:AddItem(presets)

	panel:Help("He's been bald since 2004. Not anymore.")
	panel:CheckBox("Use this hairstyle on me", "strandhair_self_on")
	panel:ControlHelp("Only if you are Male_04. For any other Male_04 use the GHair tool, or hold C and right-click him.")
	local become = panel:Button("Be Male_04 (after you respawn)")
	become.DoClick = function() RunConsoleCommand("cl_playermodel", "male04") end
	local busy = panel:Help("")
	busy.Think = function(label)
		local text = strandhair.Building() > 0 and "Growing hair..." or " "
		if label:GetText() ~= text then label:SetText(text) end
	end

	pictures(panel, "style", STYLES)
	pictures(panel, "beard", BEARDS)
	local plain = panel:Button("No facial hair")
	plain.DoClick = function() set("beard", "none") end

	panel:Help("Color")
	local function pick(c) set("r", c[2]) set("g", c[3]) set("b", c[4]) end
	local function picked(c) return is("r", c[2]) and is("g", c[3]) and is("b", c[4]) end
	swatches(panel, NATURAL, pick, picked)
	swatches(panel, DYED, pick, picked)
	panel:ColorPicker("Any color", "strandhair_r", "strandhair_g", "strandhair_b")
	panel:Help("Tips")
	local tips = {{"Same as the roots"}}
	table.Add(tips, NATURAL)
	table.Add(tips, DYED)
	local function text(c) return c[2] and c[2] .. " " .. c[3] .. " " .. c[4] or "" end
	swatches(panel, tips, function(c) set("tip", text(c)) end, function(c) return is("tip", text(c)) end)
	panel:NumSlider("Grey hairs", "strandhair_grey", 0, 1, 2)

	panel:Help("Shape")
	local curl = panel:ComboBox("Curl pattern", "strandhair_type")
	for i, name in ipairs({"The style's own", "Straight", "Wavy", "Curly", "Coily"}) do curl:AddChoice(name, tostring(i - 1)) end
	panel:NumSlider("Length", "strandhair_length", 2, 30, 1)
	panel:NumSlider("Strand width", "strandhair_thickness", 0.3, 3, 2)

	panel:Help("World and performance")
	panel:NumSlider("Wind", "strandhair_wind", 0, 300, 0)
	panel:NumSlider("Wetness", "strandhair_wet", 0, 1, 2)
	panel:NumSlider("Moving heads", "strandhair_crowd", 1, 64, 0)
	panel:ControlHelp("How many characters have moving hair at the same time, nearest first.")
	panel:CheckBox("Draw the hair", "strandhair_enable")
	panel:Button("Spawn or remove a test Male_04", "strandhair_dummy")
end

return {Build = build, Styles = STYLES, Beards = BEARDS}
