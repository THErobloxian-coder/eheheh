local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")

if not game:IsLoaded() then
	game.Loaded:Wait()
end

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
	LocalPlayer = Players.LocalPlayer
end

local cfgPath = "slapple_hopper_config.json"
local defaults = {
	autoQueue = true,
	loaderUrl = "https://raw.githubusercontent.com/THErobloxian-coder/eheheh/refs/heads/main/slapple_hopper.lua",
	localScriptFile = "",
}

local function getQTP()
	return queue_on_teleport
		or queueonteleport
		or (syn and syn.queue_on_teleport)
		or (fluxus and fluxus.queue_on_teleport)
		or (krnl and krnl.queue_on_teleport)
end

local function loadCfg()
	local t = {
		autoQueue = defaults.autoQueue,
		loaderUrl = defaults.loaderUrl,
		localScriptFile = defaults.localScriptFile,
	}

	if isfile and readfile and isfile(cfgPath) then
		local ok, data = pcall(function()
			return HttpService:JSONDecode(readfile(cfgPath))
		end)
		if ok and type(data) == "table" then
			if type(data.autoQueue) == "boolean" then t.autoQueue = data.autoQueue end
			if type(data.loaderUrl) == "string" and data.loaderUrl ~= "" then t.loaderUrl = data.loaderUrl end
			if type(data.localScriptFile) == "string" then t.localScriptFile = data.localScriptFile end
		end
	end

	return t
end

local function saveCfg(t)
	if writefile then
		pcall(function()
			writefile(cfgPath, HttpService:JSONEncode(t))
		end)
	end
end

local cfg = loadCfg()
local queued = false
local tpFailed = false
local hopping = false
local badServers = {}
local serverPool = {}
local fetchingPool = false

local function makePayload()
	if cfg.loaderUrl ~= "" then
		local v = tostring(os.clock()):gsub("%.", "")
		return string.format('loadstring(game:HttpGet("%s?v=%s", true))()', cfg.loaderUrl, v)
	end

	if cfg.localScriptFile ~= "" and isfile and readfile and isfile(cfgPath) then
		local ok, src = pcall(readfile, cfg.localScriptFile)
		if ok and type(src) == "string" and src ~= "" then
			return src
		end
	end

	return nil
end

local function queueHop(force)
	if not cfg.autoQueue then return end
	if queued and not force then return end

	local qtp = getQTP()
	local payload = makePayload()
	if not qtp or not payload then
		warn("[SlappleHopper] Teleport re-queue skipped: missing queue_on_teleport or loader payload.")
		return
	end

	local ok, err = pcall(qtp, payload)
	if ok then
		queued = true
	else
		warn("[SlappleHopper] Failed to queue teleport script:", err)
	end
end

if getgenv then
	local g = getgenv()
	if g.__SLAPPLE_JOB_ID__ == game.JobId and (os.clock() - (g.__SLAPPLE_LAST_RUN__ or 0)) < 3 then
		return
	end
	g.__SLAPPLE_JOB_ID__ = game.JobId
	g.__SLAPPLE_LAST_RUN__ = os.clock()

	g.SetSlappleAutoQueue = function(enabled)
		cfg.autoQueue = not not enabled
		saveCfg(cfg)
		if cfg.autoQueue then
			queued = false
			queueHop(true)
		end
	end
end

if LocalPlayer and LocalPlayer.OnTeleport then
	LocalPlayer.OnTeleport:Connect(function(state)
		if state == Enum.TeleportState.Started then
			queueHop(false)
		elseif state == Enum.TeleportState.Failed then
			queued = false
			tpFailed = true
		end
	end)
end

TeleportService.TeleportInitFailed:Connect(function(plr, res, msg)
	if plr == LocalPlayer then
		queued = false
		tpFailed = true
		warn(string.format("[SlappleHopper] TeleportInitFailed (%s): %s", tostring(res), tostring(msg)))
	end
end)

local function getPortals()
	local lobby = workspace:FindFirstChild("Lobby")
	if not lobby then return {} end

	local names = {
		teleportbasepart1 = true,
		teleportbasepart2 = true,
		Teleport1 = true,
		Teleport2 = true,
	}

	local list = {}
	for _, v in ipairs(lobby:GetDescendants()) do
		if v:IsA("BasePart") and names[v.Name] then
			table.insert(list, v)
		end
	end
	return list
end

local function waitPortalTouch()
	local portals = getPortals()
	if #portals == 0 then
		warn("No teleportbasepart1 / teleportbasepart2 found in Lobby.")
		return false
	end

	local hitPart = nil
	local conns = {}

	for _, p in ipairs(portals) do
		table.insert(conns, p.Touched:Connect(function(part)
			local char = LocalPlayer.Character
			if char and part and part:IsDescendantOf(char) then
				hitPart = p
			end
		end))
	end

	local function disconnectAll()
		for _, c in ipairs(conns) do
			c:Disconnect()
		end
		table.clear(conns)
	end

	local deadline = os.clock() + 30
	local idx = 1

	while not hitPart and os.clock() < deadline do
		local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
		local hum = char:WaitForChild("Humanoid")
		local root = char:WaitForChild("HumanoidRootPart")

		local portal = portals[idx]
		idx = (idx % #portals) + 1

		if portal and portal.Parent then
			hum:MoveTo(portal.Position)

			local arrived = false
			local moveConn = hum.MoveToFinished:Connect(function()
				arrived = true
			end)

			local legEnd = os.clock() + 6
			while not hitPart and not arrived and os.clock() < legEnd do
				if (root.Position - portal.Position).Magnitude <= 4 then
					arrived = true
					break
				end
				hum:MoveTo(portal.Position)
				task.wait(0.1)
			end

			moveConn:Disconnect()
			hum:Move(Vector3.zero)

			if not hitPart and firetouchinterest then
				pcall(function()
					firetouchinterest(root, portal, 0)
					task.wait(0.05)
					firetouchinterest(root, portal, 1)
				end)
			end

			task.wait(0.35)
		end
	end

	disconnectAll()
	return hitPart ~= nil
end

local function getSlapples()
	local arena = workspace:FindFirstChild("Arena")
	local island5 = arena and arena:FindFirstChild("island5")
	local slapples = island5 and island5:FindFirstChild("Slapples")
	if not slapples then return {} end

	local parts = {}
	for _, v in ipairs(slapples:GetDescendants()) do
		if v:IsA("BasePart") then
			table.insert(parts, v)
		elseif v:IsA("Model") then
			local base = v.PrimaryPart or v:FindFirstChildWhichIsA("BasePart")
			if base then
				table.insert(parts, base)
			end
		end
	end
	return parts
end

local function grabSlapples()
	local parts = getSlapples()
	for _, p in ipairs(parts) do
		local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
		local hrp = char:WaitForChild("HumanoidRootPart")
		if p and p.Parent then
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.CFrame = p.CFrame * CFrame.new(0, 3, 0)

			if firetouchinterest then
				pcall(function()
					firetouchinterest(hrp, p, 0)
					firetouchinterest(hrp, p, 1)
				end)
			end
			task.wait(0.03)
		end
	end
end

local function refillServerPool()
	if fetchingPool then return end
	fetchingPool = true

	local req = http_request or request or (syn and syn.request)
	if not req then
		fetchingPool = false
		return
	end

	local url = string.format(
		"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&limit=100",
		game.PlaceId
	)

	local ok, res = pcall(function()
		return req({ Url = url, Method = "GET" })
	end)

	if ok and res and res.Body then
		local decoded = HttpService:JSONDecode(res.Body)
		if decoded and decoded.data then
			table.clear(serverPool)
			for _, srv in ipairs(decoded.data) do
				if srv.id ~= game.JobId and not badServers[srv.id] and srv.playing < srv.maxPlayers then
					table.insert(serverPool, srv.id)
					if #serverPool >= 25 then break end
				end
			end
		end
	end

	fetchingPool = false
end

local function popServerId()
	while #serverPool > 0 do
		local id = table.remove(serverPool, 1)
		if id and id ~= game.JobId and not badServers[id] then
			return id
		end
	end
	return nil
end

local function hop()
	if hopping then return end
	hopping = true

	local startJob = game.JobId
	local tries = 0
	local lastId = nil

	while true do
		tries += 1

		if tries > 1 then
			warn(string.format("[SlappleHopper] Retry #%d in 10s...", tries))
			task.wait(10)
			if game.JobId ~= startJob then
				return
			end
			refillServerPool()
		end

		tpFailed = false
		queued = false
		queueHop(true)

		local targetId = popServerId()
		if not targetId and tries == 1 then
			refillServerPool()
			targetId = popServerId()
		end
		lastId = targetId

		local ok, err = pcall(function()
			if targetId then
				TeleportService:TeleportToPlaceInstance(game.PlaceId, targetId, LocalPlayer)
			else
				TeleportService:Teleport(game.PlaceId, LocalPlayer)
			end
		end)

		if not ok then
			tpFailed = true
			warn(string.format("[SlappleHopper] Attempt #%d threw: %s", tries, tostring(err)))
		end

		local checkUntil = os.clock() + 3
		while os.clock() < checkUntil do
			if game.JobId ~= startJob then
				return
			end
			if tpFailed then
				break
			end
			task.wait(0.15)
		end

		if game.JobId ~= startJob then
			return
		end

		if lastId then
			badServers[lastId] = true
		end
	end
end

task.spawn(function()
	if not waitPortalTouch() then
		return
	end

	task.spawn(refillServerPool)
	task.wait(0.1)
	grabSlapples()
	hop()
end)
