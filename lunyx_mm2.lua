--[[
	Lunyx · MM2 Hub
	GUI: RightShift abre/fecha (ou o botao "L" na tela)
	Reexecutar descarrega a versao anterior automaticamente.
]]

local env = (getgenv and getgenv()) or _G
if env.__LNX_MM2 and type(env.__LNX_MM2.Unload) == "function" then
	pcall(env.__LNX_MM2.Unload)
end

--// Servicos
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local VirtualUser = game:GetService("VirtualUser")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local function cam() return Workspace.CurrentCamera end

--// Estado
local alive = true
local conns = {}
local cleanups = {}
local function track(c) conns[#conns + 1] = c; return c end
local function onUnload(f) cleanups[#cleanups + 1] = f end

local S = {
	-- ESP
	espChams = true, espTags = true, espInnocent = true, espTracers = false,
	espGun = true, espCoins = false, espTraps = false, fullbright = false,
	-- Farm
	farm = false, farmSpeed = 22, autoReset = true, antiAfk = true, autoGun = false,
	-- Combate
	autoShoot = false, autoThrow = false, silentAim = false, showFov = true,
	fov = 180, wallCheck = true, predict = 0.08, throwRange = 90,
	killAll = false, killAura = false, auraRange = 12,
	hitbox = false, hitboxSize = 8, camLock = false,
	-- Movimento
	speedOn = false, walkSpeed = 32, jumpOn = false, jumpPower = 60,
	infJump = false, fly = false, flySpeed = 50, noclip = false, antiFling = false,
}

local ROLE_COLORS = {
	Murderer = Color3.fromRGB(255, 60, 60),
	Sheriff = Color3.fromRGB(70, 140, 255),
	Innocent = Color3.fromRGB(80, 255, 120),
}

--// Helpers
local function new(class, props, parent)
	local i = Instance.new(class)
	for k, v in pairs(props or {}) do i[k] = v end
	if parent then i.Parent = parent end
	return i
end

local function getChar(p) return p and p.Character end
local function getHum(p) local c = getChar(p); return c and c:FindFirstChildOfClass("Humanoid") end
local function getHRP(p) local c = getChar(p); return c and c:FindFirstChild("HumanoidRootPart") end
local function isAlive(p)
	local h = getHum(p)
	return h ~= nil and h.Health > 0 and getHRP(p) ~= nil
end

local function hasTool(p, name)
	local c = p.Character
	if c and c:FindFirstChild(name) then return true end
	local bp = p:FindFirstChildOfClass("Backpack")
	return bp ~= nil and bp:FindFirstChild(name) ~= nil
end

local function getRole(p)
	if hasTool(p, "Knife") then return "Murderer" end
	if hasTool(p, "Gun") then return "Sheriff" end
	return "Innocent"
end

local function findByRole(role)
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer and getRole(p) == role then return p end
	end
end

local function partOf(i)
	if not i then return nil end
	if i:IsA("BasePart") then return i end
	if i:IsA("Model") then return i.PrimaryPart or i:FindFirstChildWhichIsA("BasePart", true) end
	return i:FindFirstChildWhichIsA("BasePart", true)
end

local function getCoinContainer()
	for _, m in ipairs(Workspace:GetChildren()) do
		if m:IsA("Model") then
			local cc = m:FindFirstChild("CoinContainer")
			if cc then return cc, m end
		end
	end
end

local function notify(text)
	pcall(function()
		StarterGui:SetCore("SendNotification", { Title = "Lunyx", Text = text, Duration = 3 })
	end)
end

local warned = {}
local function warnOnce(key, text)
	if warned[key] then return end
	warned[key] = true
	notify(text)
end

local function getTool(name)
	local c = LocalPlayer.Character
	local t = c and c:FindFirstChild(name)
	if t and t:IsA("Tool") then return t, true end
	local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
	t = bp and bp:FindFirstChild(name)
	if t and t:IsA("Tool") then return t, false end
end

local function equip(name)
	local t, equipped = getTool(name)
	if not t then return nil end
	if not equipped then
		local hum = getHum(LocalPlayer)
		if hum then pcall(function() hum:EquipTool(t) end) end
		local tries = 0
		while alive and t.Parent ~= LocalPlayer.Character and tries < 12 do
			task.wait(0.03)
			tries = tries + 1
		end
	end
	return t
end

local function findRemote(tool, names)
	if not tool then return nil end
	for _, d in ipairs(tool:GetDescendants()) do
		if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
			for _, n in ipairs(names) do
				if d.Name == n then return d end
			end
		end
	end
end

local function aimPos(plr)
	local hrp = getHRP(plr)
	if not hrp then return nil end
	return hrp.Position + hrp.AssemblyLinearVelocity * S.predict
end

local function visible(from, targetChar, pos)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local filter = {}
	if LocalPlayer.Character then filter[#filter + 1] = LocalPlayer.Character end
	if targetChar then filter[#filter + 1] = targetChar end
	params.FilterDescendantsInstances = filter
	return Workspace:Raycast(from, pos - from, params) == nil
end

--// ===================== ESP =====================
local function clearPlayerESP(plr)
	local ch = plr.Character
	if not ch then return end
	local hl = ch:FindFirstChild("LNX_HL")
	if hl then hl:Destroy() end
	local head = ch:FindFirstChild("Head")
	local tg = head and head:FindFirstChild("LNX_TAG")
	if tg then tg:Destroy() end
end

local function updatePlayerESP(plr)
	if plr == LocalPlayer then return end
	local ch = plr.Character
	local head = ch and ch:FindFirstChild("Head")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not (ch and head and hum) or hum.Health <= 0 then
		clearPlayerESP(plr)
		return
	end
	local role = getRole(plr)
	local show = S.espChams or S.espTags
	if role == "Innocent" and not S.espInnocent then show = false end
	if not show then
		clearPlayerESP(plr)
		return
	end
	local color = ROLE_COLORS[role]

	local hl = ch:FindFirstChild("LNX_HL")
	if S.espChams then
		if not hl then
			hl = new("Highlight", {
				Name = "LNX_HL", Adornee = ch, FillTransparency = 0.6, OutlineTransparency = 0,
				DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
			}, ch)
		end
		hl.FillColor = color
		hl.OutlineColor = color
	elseif hl then
		hl:Destroy()
	end

	local tag = head:FindFirstChild("LNX_TAG")
	if S.espTags then
		if not tag then
			tag = new("BillboardGui", {
				Name = "LNX_TAG", Size = UDim2.fromOffset(160, 34), StudsOffset = Vector3.new(0, 2.6, 0),
				AlwaysOnTop = true, Adornee = head,
			})
			new("TextLabel", {
				Name = "L", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
				Font = Enum.Font.GothamBold, TextSize = 13, TextStrokeTransparency = 0.4,
			}, tag)
			tag.Parent = head
		end
		local myhrp = getHRP(LocalPlayer)
		local d = ""
		if myhrp then d = " " .. math.floor((head.Position - myhrp.Position).Magnitude) .. "m" end
		tag.L.Text = plr.Name .. "\n[" .. role .. "]" .. d
		tag.L.TextColor3 = color
	elseif tag then
		tag:Destroy()
	end
end

-- gun dropada
local gunHL, gunTag, lastGD
local function clearGunESP()
	if gunHL then gunHL:Destroy(); gunHL = nil end
	if gunTag then gunTag:Destroy(); gunTag = nil end
end
local function updateGunESP()
	local gd = Workspace:FindFirstChild("GunDrop")
	if gd and gd ~= lastGD then
		notify("Gun dropada!")
	end
	lastGD = gd
	local part = partOf(gd)
	if S.espGun and gd and part then
		if not gunHL or gunHL.Parent == nil then
			clearGunESP()
			gunHL = new("Highlight", {
				Name = "LNX_GUN", Adornee = gd, FillColor = Color3.fromRGB(255, 220, 60),
				OutlineColor = Color3.fromRGB(255, 220, 60), FillTransparency = 0.3,
				DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
			}, gd)
			gunTag = new("BillboardGui", {
				Name = "LNX_GUNTAG", Size = UDim2.fromOffset(80, 20), StudsOffset = Vector3.new(0, 3, 0),
				AlwaysOnTop = true, Adornee = part,
			})
			new("TextLabel", {
				Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "GUN",
				Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Color3.fromRGB(255, 220, 60),
				TextStrokeTransparency = 0.3,
			}, gunTag)
			gunTag.Parent = part
		end
	else
		clearGunESP()
	end
end

-- moedas
local coinESPContainer
local function setCoinESP(on)
	local container = getCoinContainer()
	if on and container then
		coinESPContainer = container
		local list, hasVisual = {}, false
		for _, c in ipairs(container:GetChildren()) do
			local p = partOf(c)
			if p then
				local vis = c:FindFirstChild("CoinVisual") ~= nil
				if vis then hasVisual = true end
				list[#list + 1] = { p, vis }
			end
		end
		for _, e in ipairs(list) do
			local p, vis = e[1], e[2]
			local existing = p:FindFirstChild("LNX_COIN")
			if (not hasVisual) or vis then
				if not existing then
					new("BoxHandleAdornment", {
						Name = "LNX_COIN", Adornee = p, Size = Vector3.new(1.4, 1.4, 1.4),
						AlwaysOnTop = true, ZIndex = 2, Transparency = 0.35,
						Color3 = Color3.fromRGB(255, 210, 60),
					}, p)
				end
			elseif existing then
				existing:Destroy()
			end
		end
	elseif (not on) and coinESPContainer then
		for _, c in ipairs(coinESPContainer:GetDescendants()) do
			if c.Name == "LNX_COIN" then c:Destroy() end
		end
		coinESPContainer = nil
	end
end

-- traps
local function setTrapESP(on)
	for _, c in ipairs(Workspace:GetChildren()) do
		if c.Name == "Trap" then
			local hl = c:FindFirstChild("LNX_TRAP")
			if on and not hl then
				new("Highlight", {
					Name = "LNX_TRAP", FillColor = Color3.fromRGB(255, 120, 0),
					OutlineColor = Color3.fromRGB(255, 120, 0), FillTransparency = 0.4,
					DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
				}, c)
			elseif (not on) and hl then
				hl:Destroy()
			end
		end
	end
end

-- fullbright
local lightSaved
local function applyFullbright()
	if S.fullbright then
		if not lightSaved then
			lightSaved = {
				Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime, FogEnd = Lighting.FogEnd,
				GlobalShadows = Lighting.GlobalShadows, Ambient = Lighting.Ambient,
				OutdoorAmbient = Lighting.OutdoorAmbient,
			}
		end
		Lighting.Brightness = 2
		Lighting.ClockTime = 14
		Lighting.FogEnd = 1e6
		Lighting.GlobalShadows = false
		Lighting.Ambient = Color3.fromRGB(178, 178, 178)
		Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
	elseif lightSaved then
		for k, v in pairs(lightSaved) do Lighting[k] = v end
		lightSaved = nil
	end
end

task.spawn(function()
	while alive do
		pcall(function()
			for _, p in ipairs(Players:GetPlayers()) do
				pcall(updatePlayerESP, p)
			end
			updateGunESP()
			setCoinESP(S.espCoins)
			setTrapESP(S.espTraps)
		end)
		task.wait(0.3)
	end
end)

track(RunService.RenderStepped:Connect(function()
	pcall(applyFullbright)
end))

--// Drawing (tracers + FOV) - opcional
local hasDrawing = false
pcall(function()
	hasDrawing = Drawing ~= nil and type(Drawing.new) == "function"
end)
local tracers = {}
local fovCircle
if hasDrawing then
	pcall(function()
		fovCircle = Drawing.new("Circle")
		fovCircle.Thickness = 1.5
		fovCircle.NumSides = 64
		fovCircle.Filled = false
		fovCircle.Color = Color3.fromRGB(255, 255, 255)
		fovCircle.Visible = false
	end)
end

local function removeTracer(plr)
	local l = tracers[plr]
	if l then pcall(function() l:Remove() end); tracers[plr] = nil end
end

track(Players.PlayerRemoving:Connect(function(p) removeTracer(p) end))

local function mousePoint()
	local c = cam()
	if UIS.TouchEnabled and not UIS.MouseEnabled then
		return Vector2.new(c.ViewportSize.X / 2, c.ViewportSize.Y / 2)
	end
	return UIS:GetMouseLocation()
end

local silentPos
local function computeSilentTarget()
	silentPos = nil
	if not S.silentAim then return end
	local candidates = {}
	if hasTool(LocalPlayer, "Gun") then
		local m = findByRole("Murderer")
		if m and isAlive(m) then candidates[1] = m end
	elseif hasTool(LocalPlayer, "Knife") then
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= LocalPlayer and isAlive(p) then candidates[#candidates + 1] = p end
		end
	end
	local c = cam()
	local mp = mousePoint()
	local bestD = S.fov
	for _, p in ipairs(candidates) do
		local pos = aimPos(p)
		if pos then
			local v, on = c:WorldToViewportPoint(pos)
			if on and v.Z > 0 then
				local d = (Vector2.new(v.X, v.Y) - mp).Magnitude
				if d < bestD and ((not S.wallCheck) or visible(c.CFrame.Position, p.Character, pos)) then
					silentPos = pos
					bestD = d
				end
			end
		end
	end
end

track(RunService.RenderStepped:Connect(function()
	pcall(function()
		local c = cam()
		-- tracers
		if hasDrawing and S.espTracers then
			local origin = Vector2.new(c.ViewportSize.X / 2, c.ViewportSize.Y)
			for _, p in ipairs(Players:GetPlayers()) do
				if p ~= LocalPlayer then
					local hrp = getHRP(p)
					local role = getRole(p)
					local show = hrp ~= nil and isAlive(p) and not (role == "Innocent" and not S.espInnocent)
					local line = tracers[p]
					if show then
						local v, on = c:WorldToViewportPoint(hrp.Position)
						if on and v.Z > 0 then
							if not line then
								line = Drawing.new("Line")
								line.Thickness = 1.5
								tracers[p] = line
							end
							line.From = origin
							line.To = Vector2.new(v.X, v.Y)
							line.Color = ROLE_COLORS[role]
							line.Visible = true
						elseif line then
							line.Visible = false
						end
					elseif line then
						line.Visible = false
					end
				end
			end
		else
			for p, l in pairs(tracers) do l.Visible = false end
		end
		-- silent aim target + fov
		computeSilentTarget()
		if fovCircle then
			fovCircle.Visible = S.silentAim and S.showFov
			if fovCircle.Visible then
				fovCircle.Position = mousePoint()
				fovCircle.Radius = S.fov
			end
		end
		-- camera lock
		if S.camLock and isAlive(LocalPlayer) then
			local target
			if hasTool(LocalPlayer, "Knife") then
				local best, bd = nil, math.huge
				local my = getHRP(LocalPlayer)
				for _, p in ipairs(Players:GetPlayers()) do
					if p ~= LocalPlayer and isAlive(p) then
						local d = (getHRP(p).Position - my.Position).Magnitude
						if d < bd then best, bd = p, d end
					end
				end
				target = best
			else
				local m = findByRole("Murderer")
				if m and isAlive(m) then target = m end
			end
			if target then
				local tp = getHRP(target).Position
				c.CFrame = CFrame.new(c.CFrame.Position, tp)
			end
		end
	end)
end))

--// Hook silent aim (so se o executor suportar)
local hookOk = false
if hookmetamethod and getnamecallmethod then
	local cc = checkcaller or function() return false end
	local old
	local function handler(self, ...)
		if alive and S.silentAim and silentPos and typeof(self) == "Instance" then
			local m = getnamecallmethod()
			if (m == "InvokeServer" or m == "FireServer") and not cc() then
				if self:IsA("RemoteEvent") or self:IsA("RemoteFunction") then
					local tool = self:FindFirstAncestorOfClass("Tool")
					if tool and (tool.Name == "Gun" or tool.Name == "Knife") then
						local args = table.pack(...)
						for i = 1, args.n do
							if typeof(args[i]) == "Vector3" then
								args[i] = silentPos
								return old(self, table.unpack(args, 1, args.n))
							end
						end
					end
				end
			end
		end
		return old(self, ...)
	end
	hookOk = pcall(function()
		old = hookmetamethod(game, "__namecall", newcclosure and newcclosure(handler) or handler)
	end)
end

--// ===================== FARM =====================
local visited = setmetatable({}, { __mode = "k" })
local lastContainer
local farmActive = false
local grabbing = false
local bagFull = false
local blockedUntilNewRound = false
local bagCur, bagMax = 0, 0

task.spawn(function()
	pcall(function()
		local rem = ReplicatedStorage:WaitForChild("Remotes", 10)
		rem = rem and rem:WaitForChild("Gameplay", 10)
		rem = rem and rem:WaitForChild("CoinCollected", 10)
		if rem then
			track(rem.OnClientEvent:Connect(function(_, current, max)
				if type(current) == "number" and type(max) == "number" then
					bagCur, bagMax = current, max
					if current >= max then bagFull = true end
				end
			end))
		else
			warnOnce("coinremote", "CoinCollected nao encontrado: deteccao de bag cheia desativada")
		end
	end)
end)

local function holdOn(hrp)
	if not hrp:FindFirstChild("LNX_Hold") then
		new("BodyVelocity", {
			Name = "LNX_Hold", MaxForce = Vector3.new(1e9, 1e9, 1e9), Velocity = Vector3.new(0, 0, 0),
		}, hrp)
	end
end
local function holdOff()
	local hrp = getHRP(LocalPlayer)
	local bv = hrp and hrp:FindFirstChild("LNX_Hold")
	if bv then bv:Destroy() end
end

local function pickCoin(container, from)
	local list, hasVisual = {}, false
	for _, c in ipairs(container:GetChildren()) do
		local p = partOf(c)
		if p and p.Parent and not visited[c] then
			local vis = c:FindFirstChild("CoinVisual") ~= nil
			if vis then hasVisual = true end
			list[#list + 1] = { c, p, vis }
		end
	end
	local best, bestD
	for _, e in ipairs(list) do
		if (not hasVisual) or e[3] then
			local d = (e[2].Position - from).Magnitude
			if not bestD or d < bestD then best, bestD = e, d end
		end
	end
	return best
end

local function visitCoin(e, hrp)
	local coin, part = e[1], e[2]
	visited[coin] = true
	local dist = (part.Position - hrp.Position).Magnitude
	local t = math.max(0.03, dist / math.max(S.farmSpeed, 1))
	local rot = hrp.CFrame - hrp.CFrame.Position
	local tween = TweenService:Create(hrp, TweenInfo.new(t, Enum.EasingStyle.Linear), {
		CFrame = CFrame.new(part.Position) * rot,
	})
	tween:Play()
	local started = tick()
	while alive and S.farm and tween.PlaybackState == Enum.PlaybackState.Playing and tick() - started < t + 1 do
		if (not isAlive(LocalPlayer)) or (not part.Parent) then break end
		task.wait()
	end
	pcall(function() tween:Cancel() end)
	if firetouchinterest and part.Parent and isAlive(LocalPlayer) then
		pcall(function()
			firetouchinterest(hrp, part, 0)
			firetouchinterest(hrp, part, 1)
		end)
	end
	task.wait(0.12)
end

task.spawn(function()
	while alive do
		local did = false
		pcall(function()
			if S.farm and (not grabbing) and (not S.fly) then
				local container = getCoinContainer()
				if container ~= lastContainer then
					lastContainer = container
					visited = setmetatable({}, { __mode = "k" })
				end
				if not container then
					bagFull = false
					blockedUntilNewRound = false
				end
				local hrp = getHRP(LocalPlayer)
				if container and hrp and isAlive(LocalPlayer) and not blockedUntilNewRound then
					if bagFull then
						farmActive = false
						holdOff()
						if S.autoReset then
							local hum = getHum(LocalPlayer)
							if hum then hum.Health = 0 end
							bagFull = false
							blockedUntilNewRound = true
							task.wait(2)
						end
					else
						local e = pickCoin(container, hrp.Position)
						if e then
							farmActive = true
							holdOn(hrp)
							visitCoin(e, hrp)
							did = true
						else
							farmActive = false
							holdOff()
						end
					end
				else
					farmActive = false
					holdOff()
				end
			elseif farmActive then
				farmActive = false
				holdOff()
			end
		end)
		if did then task.wait() else task.wait(0.2) end
	end
end)

-- auto pegar gun
local function grabGun()
	local gd = Workspace:FindFirstChild("GunDrop")
	local part = partOf(gd)
	local hrp = getHRP(LocalPlayer)
	if not (part and hrp) then return end
	grabbing = true
	local ok = pcall(function()
		local prev = hrp.CFrame
		hrp.CFrame = CFrame.new(part.Position)
		task.wait(0.2)
		if firetouchinterest then
			pcall(function()
				firetouchinterest(hrp, part, 0)
				task.wait()
				firetouchinterest(hrp, part, 1)
			end)
		end
		task.wait(0.25)
		local h2 = getHRP(LocalPlayer)
		if h2 then h2.CFrame = prev end
	end)
	grabbing = false
	return ok
end

task.spawn(function()
	local last = 0
	while alive do
		if S.autoGun and isAlive(LocalPlayer)
			and not hasTool(LocalPlayer, "Knife") and not hasTool(LocalPlayer, "Gun")
			and Workspace:FindFirstChild("GunDrop") and tick() - last > 2 then
			last = tick()
			pcall(grabGun)
		end
		task.wait(0.3)
	end
end)

-- anti afk
track(LocalPlayer.Idled:Connect(function()
	if S.antiAfk then
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end
end))

--// ===================== COMBATE =====================
local lastShot, lastThrow = 0, 0

local function gunRemote(gun)
	local kl = gun:FindFirstChild("KnifeLocal")
	local cb = kl and kl:FindFirstChild("CreateBeam")
	local rf = cb and cb:FindFirstChild("RemoteFunction")
	if rf then return rf end
	return findRemote(gun, { "RemoteFunction", "Shoot", "Fire", "CreateBeam" })
end

local function shootAt(pos)
	if tick() - lastShot < 1.1 then return false end
	local gun = equip("Gun")
	if not gun then return false end
	lastShot = tick()
	local rem = gunRemote(gun)
	if rem then
		task.spawn(function()
			pcall(function()
				if rem:IsA("RemoteFunction") then
					rem:InvokeServer(1, pos, "AH2")
				else
					rem:FireServer(1, pos, "AH2")
				end
			end)
		end)
		return true
	end
	warnOnce("gunremote", "Remote da gun nao achado, usando fallback (mira + Activate)")
	local c = cam()
	c.CFrame = CFrame.new(c.CFrame.Position, pos)
	pcall(function() gun:Activate() end)
	return true
end

local function throwAt(pos)
	if tick() - lastThrow < 1.0 then return false end
	local knife = equip("Knife")
	local hrp = getHRP(LocalPlayer)
	if not (knife and hrp) then return false end
	lastThrow = tick()
	local rem = findRemote(knife, { "KnifeThrown", "ThrowKnife", "Throw", "KnifeThrow" })
	if not rem then
		warnOnce("throwremote", "Remote de arremesso da faca nao encontrado")
		return false
	end
	task.spawn(function()
		pcall(function()
			local origin = CFrame.new(hrp.Position, pos)
			if rem:IsA("RemoteEvent") then
				rem:FireServer(origin, pos)
			else
				rem:InvokeServer(origin, pos)
			end
		end)
	end)
	return true
end

local function stab(targetPlr)
	local knife = equip("Knife")
	if not knife then return false end
	local thrp = getHRP(targetPlr)
	if not thrp then return false end
	local handle = knife:FindFirstChild("Handle")
	pcall(function() knife:Activate() end)
	local st = knife:FindFirstChild("Stab")
	if st and st:IsA("RemoteEvent") then
		pcall(function() st:FireServer("Slash") end)
	end
	if firetouchinterest and handle then
		pcall(function()
			firetouchinterest(handle, thrp, 0)
			firetouchinterest(handle, thrp, 1)
		end)
	end
	return true
end

-- auto shoot murderer
task.spawn(function()
	while alive do
		pcall(function()
			if S.autoShoot and isAlive(LocalPlayer) and hasTool(LocalPlayer, "Gun") then
				local m = findByRole("Murderer")
				if m and isAlive(m) then
					local pos = aimPos(m)
					local my = getHRP(LocalPlayer)
					if pos and my and ((not S.wallCheck) or visible(my.Position, m.Character, pos)) then
						shootAt(pos)
					end
				end
			end
		end)
		task.wait(0.1)
	end
end)

-- auto knife throw
task.spawn(function()
	while alive do
		pcall(function()
			if S.autoThrow and isAlive(LocalPlayer) and hasTool(LocalPlayer, "Knife") then
				local my = getHRP(LocalPlayer)
				local best, bd, bpos = nil, S.throwRange, nil
				for _, p in ipairs(Players:GetPlayers()) do
					if p ~= LocalPlayer and isAlive(p) then
						local pos = aimPos(p)
						local d = (getHRP(p).Position - my.Position).Magnitude
						if pos and d < bd and ((not S.wallCheck) or visible(my.Position, p.Character, pos)) then
							best, bd, bpos = p, d, pos
						end
					end
				end
				if best then throwAt(bpos) end
			end
		end)
		task.wait(0.1)
	end
end)

-- kill all (loop)
task.spawn(function()
	while alive do
		local worked = false
		pcall(function()
			if S.killAll and isAlive(LocalPlayer) and hasTool(LocalPlayer, "Knife") then
				local hrp = getHRP(LocalPlayer)
				local prev = hrp.CFrame
				for _, p in ipairs(Players:GetPlayers()) do
					if not (alive and S.killAll) then break end
					if p ~= LocalPlayer and isAlive(p) and isAlive(LocalPlayer) then
						worked = true
						local t0 = tick()
						while alive and S.killAll and isAlive(p) and isAlive(LocalPlayer) and tick() - t0 < 1.2 do
							local mh, th = getHRP(LocalPlayer), getHRP(p)
							if not (mh and th) then break end
							mh.CFrame = th.CFrame * CFrame.new(0, 0, 2.2)
							mh.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
							stab(p)
							task.wait(0.1)
						end
					end
				end
				local mh = getHRP(LocalPlayer)
				if worked and mh then mh.CFrame = prev end
			end
		end)
		task.wait(worked and 0.2 or 0.4)
	end
end)

-- kill aura
task.spawn(function()
	while alive do
		pcall(function()
			if S.killAura and isAlive(LocalPlayer) and hasTool(LocalPlayer, "Knife") then
				local my = getHRP(LocalPlayer)
				for _, p in ipairs(Players:GetPlayers()) do
					if p ~= LocalPlayer and isAlive(p) then
						if (getHRP(p).Position - my.Position).Magnitude <= S.auraRange then
							stab(p)
						end
					end
				end
			end
		end)
		task.wait(0.15)
	end
end)

-- hitbox expander
local hbOriginal = setmetatable({}, { __mode = "k" })
local function hitboxStep()
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer then
			local hrp = getHRP(p)
			if hrp then
				if S.hitbox then
					if not hbOriginal[hrp] then
						hbOriginal[hrp] = { hrp.Size, hrp.Transparency, hrp.CanCollide }
					end
					local s = S.hitboxSize
					hrp.Size = Vector3.new(s, s, s)
					hrp.Transparency = 0.7
					hrp.CanCollide = false
				elseif hbOriginal[hrp] then
					local o = hbOriginal[hrp]
					hrp.Size, hrp.Transparency, hrp.CanCollide = o[1], o[2], o[3]
					hbOriginal[hrp] = nil
				end
			end
		end
	end
end
task.spawn(function()
	while alive do
		pcall(hitboxStep)
		task.wait(0.3)
	end
end)

--// ===================== MOVIMENTO =====================
local flinging = false
local flyBV

local function restoreCollision()
	local ch = LocalPlayer.Character
	if not ch then return end
	for _, n in ipairs({ "HumanoidRootPart", "Torso", "UpperTorso", "LowerTorso", "Head" }) do
		local p = ch:FindFirstChild(n)
		if p and p:IsA("BasePart") then p.CanCollide = true end
	end
end

local wasNoclip = false
track(RunService.Stepped:Connect(function()
	pcall(function()
		if flinging then return end
		local wantNoclip = S.noclip or farmActive
		local ch = LocalPlayer.Character
		if wantNoclip and ch then
			for _, p in ipairs(ch:GetDescendants()) do
				if p:IsA("BasePart") then p.CanCollide = false end
			end
			wasNoclip = true
		elseif wasNoclip then
			wasNoclip = false
			restoreCollision()
		end
		if S.antiFling then
			for _, pl in ipairs(Players:GetPlayers()) do
				if pl ~= LocalPlayer and pl.Character then
					for _, p in ipairs(pl.Character:GetDescendants()) do
						if p:IsA("BasePart") then p.CanCollide = false end
					end
				end
			end
		end
	end)
end))

track(RunService.Heartbeat:Connect(function()
	pcall(function()
		local hum = getHum(LocalPlayer)
		local hrp = getHRP(LocalPlayer)
		if hum then
			if S.speedOn then hum.WalkSpeed = S.walkSpeed end
			if S.jumpOn then
				hum.UseJumpPower = true
				hum.JumpPower = S.jumpPower
			end
		end
		if S.antiFling and hrp and not flinging then
			if hrp.AssemblyLinearVelocity.Magnitude > 150 or hrp.AssemblyAngularVelocity.Magnitude > 60 then
				hrp.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
				hrp.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
			end
		end
	end)
end))

track(UIS.JumpRequest:Connect(function()
	if S.infJump then
		local hum = getHum(LocalPlayer)
		if hum then pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end) end
	end
end))

-- fly
local function removeFly()
	if flyBV then flyBV:Destroy(); flyBV = nil end
end
track(RunService.RenderStepped:Connect(function()
	pcall(function()
		local hrp, hum = getHRP(LocalPlayer), getHum(LocalPlayer)
		if S.fly and hrp and hum then
			if not flyBV or flyBV.Parent ~= hrp then
				removeFly()
				flyBV = new("BodyVelocity", {
					Name = "LNX_Fly", MaxForce = Vector3.new(1e9, 1e9, 1e9), Velocity = Vector3.new(0, 0, 0),
				}, hrp)
			end
			local cf = cam().CFrame
			local rel = cf:VectorToObjectSpace(hum.MoveDirection)
			local vel = (cf.LookVector * (-rel.Z) + cf.RightVector * rel.X) * S.flySpeed
			if UIS:IsKeyDown(Enum.KeyCode.Space) then vel = vel + Vector3.new(0, S.flySpeed, 0) end
			if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then vel = vel - Vector3.new(0, S.flySpeed, 0) end
			flyBV.Velocity = vel
		else
			removeFly()
		end
	end)
end))

-- teleports
local function tpTo(cf)
	local hrp = getHRP(LocalPlayer)
	if hrp and cf then hrp.CFrame = cf end
end
local function tpLobby()
	local lobby = Workspace:FindFirstChild("Lobby")
	if lobby then
		local spawns = lobby:FindFirstChild("Spawns")
		local sp = spawns and partOf(spawns)
		if sp then tpTo(sp.CFrame + Vector3.new(0, 4, 0)); return end
		if lobby:IsA("Model") then tpTo(lobby:GetPivot() + Vector3.new(0, 6, 0)); return end
		local lp = partOf(lobby)
		if lp then tpTo(lp.CFrame + Vector3.new(0, 6, 0)); return end
	end
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	if spawn then tpTo(spawn.CFrame + Vector3.new(0, 4, 0)) else notify("Lobby nao encontrado") end
end
local function tpMap()
	local _, map = getCoinContainer()
	if not map then notify("Sem mapa ativo"); return end
	local spawns = map:FindFirstChild("Spawns")
	local sp = spawns and partOf(spawns)
	if sp then tpTo(sp.CFrame + Vector3.new(0, 4, 0)); return end
	tpTo(map:GetPivot() + Vector3.new(0, 12, 0))
end
local function tpPlayerRole(role)
	local p = findByRole(role)
	local hrp = p and getHRP(p)
	if hrp then tpTo(hrp.CFrame * CFrame.new(0, 0, 3)) else notify(role .. " nao encontrado") end
end
local function tpGun()
	local part = partOf(Workspace:FindFirstChild("GunDrop"))
	if part then tpTo(CFrame.new(part.Position + Vector3.new(0, 3, 0))) else notify("Nenhuma gun dropada") end
end

--// ===================== MISC =====================
local function spectate(p)
	local hum = getHum(p)
	if hum then cam().CameraSubject = hum else notify("Alvo nao encontrado") end
end
local function stopSpectate()
	local hum = getHum(LocalPlayer)
	if hum then cam().CameraSubject = hum end
end

local function flingPlayer(p, dur)
	local my, th = getHRP(LocalPlayer), getHRP(p)
	if not (my and th) then return end
	flinging = true
	local prev = my.CFrame
	local bt = new("BodyThrust", {
		Name = "LNX_Fling", Force = Vector3.new(9e9, 9e9, 9e9), Location = my.Position,
	}, my)
	local t0 = tick()
	pcall(function()
		while alive and tick() - t0 < dur and isAlive(LocalPlayer) and isAlive(p) do
			local m2, t2 = getHRP(LocalPlayer), getHRP(p)
			if not (m2 and t2) then break end
			m2.CFrame = t2.CFrame
			RunService.Heartbeat:Wait()
		end
	end)
	bt:Destroy()
	local m3 = getHRP(LocalPlayer)
	if m3 then
		m3.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
		m3.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
		m3.CFrame = prev
	end
	flinging = false
end
local function flingAll()
	if flinging then return end
	task.spawn(function()
		for _, p in ipairs(Players:GetPlayers()) do
			if not alive then break end
			if p ~= LocalPlayer and isAlive(p) then flingPlayer(p, 0.7) end
		end
	end)
end
local function flingMurderer()
	if flinging then return end
	local m = findByRole("Murderer")
	if m then task.spawn(function() flingPlayer(m, 1.2) end) else notify("Murderer nao encontrado") end
end

--// ===================== GUI =====================
local ACCENT = Color3.fromRGB(125, 90, 255)
local BG = Color3.fromRGB(18, 18, 26)
local ROW = Color3.fromRGB(28, 28, 40)
local OFFC = Color3.fromRGB(60, 60, 78)
local WHITE = Color3.fromRGB(235, 235, 245)

local function corner(p, r) new("UICorner", { CornerRadius = UDim.new(0, r or 6) }, p) end
local function randName()
	local s = ""
	for _ = 1, 12 do s = s .. string.char(math.random(97, 122)) end
	return s
end

local gui = new("ScreenGui", {
	Name = randName(), ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999,
})
pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
if not gui.Parent then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end

local main = new("Frame", {
	Size = UDim2.fromOffset(380, 440), Position = UDim2.new(0.5, -190, 0.5, -220),
	BackgroundColor3 = BG, BorderSizePixel = 0,
}, gui)
corner(main, 10)

local titleBar = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundColor3 = ACCENT, BorderSizePixel = 0 }, main)
corner(titleBar, 10)
new("Frame", { -- cobre cantos de baixo do titulo
	Size = UDim2.new(1, 0, 0, 10), Position = UDim2.new(0, 0, 1, -10), BackgroundColor3 = ACCENT, BorderSizePixel = 0,
}, titleBar)
new("TextLabel", {
	Size = UDim2.new(1, -50, 1, 0), Position = UDim2.fromOffset(12, 0), BackgroundTransparency = 1,
	Text = "Lunyx · MM2 Hub", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = WHITE,
	TextXAlignment = Enum.TextXAlignment.Left,
}, titleBar)
local hideBtn = new("TextButton", {
	Size = UDim2.fromOffset(28, 22), Position = UDim2.new(1, -34, 0, 5), BackgroundColor3 = Color3.fromRGB(90, 60, 200),
	Text = "-", Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = WHITE, AutoButtonColor = true,
}, titleBar)
corner(hideBtn, 5)

-- drag
do
	local dragging, dragStart, startPos
	titleBar.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging, dragStart, startPos = true, i.Position, main.Position
			i.Changed:Connect(function()
				if i.UserInputState == Enum.UserInputState.End then dragging = false end
			end)
		end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = i.Position - dragStart
			main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
		end
	end))
end

local tabBar = new("Frame", {
	Size = UDim2.new(1, -16, 0, 28), Position = UDim2.fromOffset(8, 38), BackgroundTransparency = 1,
}, main)
new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder,
}, tabBar)

local pageHolder = new("Frame", {
	Size = UDim2.new(1, -16, 1, -102), Position = UDim2.fromOffset(8, 70), BackgroundTransparency = 1,
}, main)

local statusLbl = new("TextLabel", {
	Size = UDim2.new(1, -16, 0, 24), Position = UDim2.new(0, 8, 1, -28), BackgroundColor3 = ROW,
	Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = WHITE, Text = "...",
}, main)
corner(statusLbl, 6)

local pages, tabBtns, orders = {}, {}, setmetatable({}, { __mode = "k" })
local function nextOrder(page)
	orders[page] = (orders[page] or 0) + 1
	return orders[page]
end

local function showTab(name)
	for n, pg in pairs(pages) do
		pg.Visible = (n == name)
		tabBtns[n].BackgroundColor3 = (n == name) and ACCENT or ROW
	end
end

local function addTab(name)
	local btn = new("TextButton", {
		Size = UDim2.new(0.2, -4, 1, 0), BackgroundColor3 = ROW, Text = name, Font = Enum.Font.GothamBold,
		TextSize = 12, TextColor3 = WHITE, AutoButtonColor = false, LayoutOrder = #tabBar:GetChildren(),
	}, tabBar)
	corner(btn, 6)
	local pg = new("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4,
		CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y, Visible = false,
	}, pageHolder)
	new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, pg)
	pages[name], tabBtns[name] = pg, btn
	btn.MouseButton1Click:Connect(function() showTab(name) end)
	return pg
end

local function addToggle(page, text, key, cb)
	local row = new("Frame", {
		Size = UDim2.new(1, -6, 0, 30), BackgroundColor3 = ROW, BorderSizePixel = 0, LayoutOrder = nextOrder(page),
	}, page)
	corner(row)
	new("TextLabel", {
		Size = UDim2.new(1, -60, 1, 0), Position = UDim2.fromOffset(10, 0), BackgroundTransparency = 1, Text = text,
		TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = WHITE,
	}, row)
	local sw = new("TextButton", {
		Size = UDim2.fromOffset(40, 20), Position = UDim2.new(1, -48, 0.5, -10), Text = "", AutoButtonColor = false,
		BackgroundColor3 = OFFC,
	}, row)
	corner(sw, 10)
	local knob = new("Frame", {
		Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(2, 2), BackgroundColor3 = WHITE, BorderSizePixel = 0,
	}, sw)
	corner(knob, 8)
	local function render()
		sw.BackgroundColor3 = S[key] and ACCENT or OFFC
		knob.Position = S[key] and UDim2.fromOffset(22, 2) or UDim2.fromOffset(2, 2)
	end
	render()
	sw.MouseButton1Click:Connect(function()
		S[key] = not S[key]
		render()
		if cb then pcall(cb, S[key]) end
	end)
end

local function fmt(v)
	return (string.format("%.2f", v):gsub("%.?0+$", ""))
end

local function addSlider(page, text, key, min, max, step)
	local row = new("Frame", {
		Size = UDim2.new(1, -6, 0, 42), BackgroundColor3 = ROW, BorderSizePixel = 0, LayoutOrder = nextOrder(page),
	}, page)
	corner(row)
	local lbl = new("TextLabel", {
		Size = UDim2.new(1, -20, 0, 20), Position = UDim2.fromOffset(10, 3), BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, Font = Enum.Font.Gotham, TextSize = 12, TextColor3 = WHITE,
		Text = text .. ": " .. fmt(S[key]),
	}, row)
	local bar = new("Frame", {
		Size = UDim2.new(1, -20, 0, 6), Position = UDim2.fromOffset(10, 30), BackgroundColor3 = OFFC, BorderSizePixel = 0,
	}, row)
	corner(bar, 3)
	local fill = new("Frame", {
		Size = UDim2.new((S[key] - min) / (max - min), 0, 1, 0), BackgroundColor3 = ACCENT, BorderSizePixel = 0,
	}, bar)
	corner(fill, 3)
	local sliding = false
	local function setFromX(x)
		local rel = math.clamp((x - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
		local v = min + (max - min) * rel
		v = math.floor(v / step + 0.5) * step
		v = math.clamp(v, min, max)
		S[key] = v
		fill.Size = UDim2.new((v - min) / (max - min), 0, 1, 0)
		lbl.Text = text .. ": " .. fmt(v)
	end
	row.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			sliding = true
			page.ScrollingEnabled = false
			setFromX(i.Position.X)
			i.Changed:Connect(function()
				if i.UserInputState == Enum.UserInputState.End then
					sliding = false
					page.ScrollingEnabled = true
				end
			end)
		end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if sliding and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			setFromX(i.Position.X)
		end
	end))
end

local function addButton(page, text, cb)
	local b = new("TextButton", {
		Size = UDim2.new(1, -6, 0, 30), BackgroundColor3 = ACCENT, Text = text, Font = Enum.Font.GothamBold,
		TextSize = 13, TextColor3 = WHITE, LayoutOrder = nextOrder(page),
	}, page)
	corner(b)
	b.MouseButton1Click:Connect(function() pcall(cb) end)
end

-- Abas
local pEsp = addTab("ESP")
local pFarm = addTab("Farm")
local pCmb = addTab("Combate")
local pMov = addTab("Mover")
local pMisc = addTab("Misc")

-- ESP
addToggle(pEsp, "Chams (cor por role)", "espChams", function()
	for _, p in ipairs(Players:GetPlayers()) do pcall(updatePlayerESP, p) end
end)
addToggle(pEsp, "Tags nome / role / distancia", "espTags", function()
	for _, p in ipairs(Players:GetPlayers()) do pcall(updatePlayerESP, p) end
end)
addToggle(pEsp, "Mostrar inocentes", "espInnocent")
addToggle(pEsp, hasDrawing and "Tracers" or "Tracers (Drawing indisponivel)", "espTracers")
addToggle(pEsp, "ESP gun dropada", "espGun")
addToggle(pEsp, "ESP moedas", "espCoins")
addToggle(pEsp, "ESP traps", "espTraps")
addToggle(pEsp, "Fullbright", "fullbright")

-- Farm
addToggle(pFarm, "Auto farm moedas", "farm", function(v)
	if not v then
		farmActive = false
		holdOff()
	end
end)
addSlider(pFarm, "Velocidade do farm (studs/s)", "farmSpeed", 10, 45, 1)
addToggle(pFarm, "Resetar quando a bag encher", "autoReset")
addToggle(pFarm, "Auto pegar gun dropada", "autoGun")
addToggle(pFarm, "Anti-AFK", "antiAfk")
addButton(pFarm, "Teleportar para a gun dropada", tpGun)

-- Combate
addToggle(pCmb, "Auto atirar no Murderer (Sheriff)", "autoShoot")
addToggle(pCmb, "Auto arremessar faca (Murderer)", "autoThrow")
addSlider(pCmb, "Alcance do arremesso", "throwRange", 30, 200, 5)
addToggle(pCmb, hookOk and "Silent aim" or "Silent aim (hook indisponivel)", "silentAim")
addToggle(pCmb, "Mostrar FOV", "showFov")
addSlider(pCmb, "FOV", "fov", 40, 500, 10)
addSlider(pCmb, "Predicao (s)", "predict", 0, 0.3, 0.01)
addToggle(pCmb, "Checar parede", "wallCheck")
addToggle(pCmb, "Kill all (Murderer)", "killAll")
addToggle(pCmb, "Kill aura (Murderer)", "killAura")
addSlider(pCmb, "Alcance da aura", "auraRange", 6, 30, 1)
addToggle(pCmb, "Hitbox expander", "hitbox")
addSlider(pCmb, "Tamanho da hitbox", "hitboxSize", 3, 25, 1)
addToggle(pCmb, "Camera lock", "camLock")
addButton(pCmb, "Equipar faca", function() equip("Knife") end)
addButton(pCmb, "Equipar gun", function() equip("Gun") end)

-- Mover
addToggle(pMov, "Walkspeed", "speedOn", function(v)
	if not v then
		local h = getHum(LocalPlayer)
		if h then h.WalkSpeed = 16 end
	end
end)
addSlider(pMov, "Velocidade", "walkSpeed", 16, 120, 1)
addToggle(pMov, "Jump power", "jumpOn", function(v)
	if not v then
		local h = getHum(LocalPlayer)
		if h then h.JumpPower = 50 end
	end
end)
addSlider(pMov, "Forca do pulo", "jumpPower", 50, 200, 5)
addToggle(pMov, "Pulo infinito", "infJump")
addToggle(pMov, "Fly (Espaco sobe / Ctrl desce)", "fly")
addSlider(pMov, "Velocidade do fly", "flySpeed", 10, 150, 5)
addToggle(pMov, "Noclip", "noclip")
addToggle(pMov, "Anti-fling", "antiFling")
addButton(pMov, "TP: Lobby", tpLobby)
addButton(pMov, "TP: Mapa", tpMap)
addButton(pMov, "TP: Murderer", function() tpPlayerRole("Murderer") end)
addButton(pMov, "TP: Sheriff", function() tpPlayerRole("Sheriff") end)

-- Misc
addButton(pMisc, "Spectar Murderer", function()
	local p = findByRole("Murderer")
	if p then spectate(p) else notify("Murderer nao encontrado") end
end)
addButton(pMisc, "Spectar Sheriff", function()
	local p = findByRole("Sheriff")
	if p then spectate(p) else notify("Sheriff nao encontrado") end
end)
addButton(pMisc, "Parar spectate", stopSpectate)
addButton(pMisc, "Fling Murderer (instavel)", flingMurderer)
addButton(pMisc, "Fling todos (instavel)", flingAll)

-- botao flutuante + atalho
local floatBtn = new("TextButton", {
	Size = UDim2.fromOffset(34, 34), Position = UDim2.new(0, 10, 0.5, -17), BackgroundColor3 = ACCENT,
	Text = "L", Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = WHITE, Visible = false,
}, gui)
corner(floatBtn, 17)
local function setOpen(v)
	main.Visible = v
	floatBtn.Visible = not v
end
hideBtn.MouseButton1Click:Connect(function() setOpen(false) end)
floatBtn.MouseButton1Click:Connect(function() setOpen(true) end)
track(UIS.InputBegan:Connect(function(input, gpe)
	if not gpe and input.KeyCode == Enum.KeyCode.RightShift then setOpen(not main.Visible) end
end))

showTab("ESP")

-- status
task.spawn(function()
	while alive do
		pcall(function()
			local m, sh = findByRole("Murderer"), findByRole("Sheriff")
			statusLbl.Text = string.format(
				"Voce: %s | Bag: %s/%s | M: %s | S: %s",
				getRole(LocalPlayer), tostring(math.floor(bagCur)), tostring(math.floor(bagMax)),
				m and m.Name or "-", sh and sh.Name or "-"
			)
		end)
		task.wait(0.4)
	end
end)

--// ===================== UNLOAD =====================
local function Unload()
	if not alive then return end
	alive = false
	S.silentAim, S.hitbox, S.fullbright, S.fly, S.farm = false, false, false, false, false
	S.killAll, S.killAura, S.autoShoot, S.autoThrow, S.camLock = false, false, false, false, false
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	pcall(function() applyFullbright() end)
	pcall(hitboxStep)
	pcall(holdOff)
	pcall(removeFly)
	pcall(function() setCoinESP(false) end)
	pcall(function() setTrapESP(false) end)
	pcall(clearGunESP)
	for _, p in ipairs(Players:GetPlayers()) do pcall(clearPlayerESP, p) end
	for p in pairs(tracers) do removeTracer(p) end
	if fovCircle then pcall(function() fovCircle:Remove() end) end
	pcall(stopSpectate)
	pcall(restoreCollision)
	for _, f in ipairs(cleanups) do pcall(f) end
	pcall(function() gui:Destroy() end)
	if env.__LNX_MM2 and env.__LNX_MM2.Unload == Unload then env.__LNX_MM2 = nil end
end
env.__LNX_MM2 = { Unload = Unload }
addButton(pMisc, "Descarregar script", Unload)

notify("Lunyx MM2 Hub carregado - RightShift abre/fecha")
