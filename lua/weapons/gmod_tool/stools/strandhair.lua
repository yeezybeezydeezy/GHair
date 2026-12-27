TOOL.Category = "Render"
TOOL.Name = "#tool.strandhair.name"
TOOL.Information = {{name = "left"}, {name = "right"}, {name = "reload"}}

if CLIENT then
	language.Add("tool.strandhair.name", "GHair")
	language.Add("tool.strandhair.desc", "Male_04 finally gets hair")
	language.Add("tool.strandhair.left", "Give Male_04 your hairstyle")
	language.Add("tool.strandhair.right", "Copy his hairstyle, or toggle your own when you aim at nothing")
	language.Add("tool.strandhair.reload", "Make him bald again")
end

local function target(tool, trace)
	local ent = trace.Entity
	if strandhair.Allowed(tool:GetOwner(), ent) then return ent end
	if CLIENT and IsFirstTimePredicted() and IsValid(ent) and (ent:IsPlayer() or ent:IsNPC() or ent:IsRagdoll()) and not strandhair.IsMale04(ent) then strandhair.Nope() end
end

function TOOL:LeftClick(trace)
	local ent = target(self, trace)
	if not ent then return false end
	return CLIENT or strandhair.SetLook(ent, self:GetOwner().StrandHairLook or "")
end

function TOOL:RightClick(trace)
	local ply, ent = self:GetOwner(), target(self, trace)
	if CLIENT then return true end
	if not ent then
		ply:ConCommand("strandhair_self")
		return true
	end
	local look = strandhair.Look(ent)
	if look == "" then return false end
	ply:ConCommand("strandhair_wear \"" .. look .. "\"")
	return true
end

function TOOL:Reload(trace)
	local ent = target(self, trace)
	if not ent then return false end
	return CLIENT or strandhair.SetLook(ent)
end

TOOL.BuildCPanel = function(panel) strandhair.BuildPanel(panel) end
