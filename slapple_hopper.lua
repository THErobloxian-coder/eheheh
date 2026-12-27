local Players = game:GetService("Players")
local VIM = game:GetService("VirtualInputManager")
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

-- =========================
-- Persistence & Guard Config
-- =========================
local CONFIG_FILE = "slapple_hopper_config.json"
local DEFAULT_CONFIG = {
	autoQueue = true,
	loaderUrl = "https://raw.githubusercontent.com/THErobloxian-coder/eheheh/refs/heads/main/slapple_hopper.lua",
	localScriptFile = "",
}

local function getQueueOnTeleport()
	return queue_on_teleport
		or queueonteleport
		or (syn and syn.queue_on_teleport)
		or (fluxus and fluxus.queue_on_teleport)
		or (krnl and krnl.queue_on_teleport)
end

local function loadConfig()
	local cfg = {
		autoQueue = DEFAULT_CONFIG.autoQueue,
		loaderUrl = DEFAULT_CONFIG.loaderUrl,
		localScriptFile = DEFAULT_CONFIG.localScriptFile,
	}

	if isfile and readfile and isfile(CONFIG_FILE) then
		local ok, decoded = pcall(function()
			return HttpService:JSONDecode(readfile(CONFIG_FILE))
		end)
		if ok and type(decoded) == "table" then
			if type(decoded.autoQueue) == "boolean" then cfg.autoQueue = decoded.autoQueue end
			if type(decoded.loaderUrl) == "string" and decoded.loaderUrl ~= "" then cfg.loaderUrl = decoded.loaderUrl end
			if type(decoded.localScriptFile) == "string" then cfg.localScriptFile = decoded.localScriptFile end
		end
	end

	return cfg
end

local function saveConfig(cfg)
	if writefile then
		pcall(function()
			writefile(CONFIG_FILE, HttpService:JSONEncode(cfg))
		end)
	end
end

local config = loadConfig()
local queueQueued = false
local teleportFailedFlag = false
local hoppingInProgress = false
local failedServerIds = {}

local function buildRequeuePayload()
	if config.loaderUrl ~= "" then
		local cacheBust = tostring(os.clock()):gsub("%.", "")
		return string.format(
			'loadstring(game:HttpGet("%s?v=%s", true))()',
			config.loaderUrl,
			cacheBust
		)
	end

	if config.localScriptFile ~= "" and isfile and readfile and isfile(config.localScriptFile) then
		local ok, src = pcall(readfile, config.localScriptFile)
		if ok and type(src) == "string" and src ~= "" then
			return src
		end
	end

	return nil
end

local function queueNextServerRun(force)
	if not config.autoQueue then return end
	if queueQueued and not force then return end

	local qtp = getQueueOnTeleport()
	local payload = buildRequeuePayload()
	if not qtp or not payload then
		warn("[SlappleHopper] Teleport re-queue skipped: missing queue_on_teleport or loader payload.")
		return
	end

	local ok, err = pcall(qtp, payload)
	if ok then
		queueQueued = true
	else
		warn("[SlappleHopper] Failed to queue teleport script:", err)
	end
end

-- Same-server duplicate guard (does not block new JobIds after hopping)
if getgenv then
	local env = getgenv()
	if env.__SLAPPLE_JOB_ID__ == game.JobId and (os.clock() - (env.__SLAPPLE_LAST_RUN__ or 0)) < 3 then
		return
	end
	env.__SLAPPLE_JOB_ID__ = game.JobId
	env.__SLAPPLE_LAST_RUN__ = os.clock()

	env.SetSlappleAutoQueue = function(enabled)
		config.autoQueue = not not enabled
		saveConfig(config)
		if config.autoQueue then
			queueQueued = false
			queueNextServerRun(true)
		end
	end
end

if LocalPlayer and LocalPlayer.OnTeleport then
	LocalPlayer.OnTeleport:Connect(function(state)
		if state == Enum.TeleportState.Started then
			queueNextServerRun(false)
		elseif state == Enum.TeleportState.Failed then
			queueQueued = false
			teleportFailedFlag = true
		end
	end)
end

TeleportService.TeleportInitFailed:Connect(function(player, teleportResult, errorMessage)
	if player == LocalPlayer then
		queueQueued = false
		teleportFailedFlag = true
		warn(string.format("[SlappleHopper] TeleportInitFailed (%s): %s", tostring(teleportResult), tostring(errorMessage)))
	end
end)

-- =========================
-- Main Logic
-- =========================
local function pressE()
	VIM:SendKeyEvent(true, Enum.KeyCode.E, false, game)
	task.wait(0.1)
	VIM:SendKeyEvent(false, Enum.KeyCode.E, false, game)
end

local function getTeleportBaseParts()
	local lobby = workspace:FindFirstChild("Lobby")
	if not lobby then return {} end

	local targets = {
		teleportbasepart1 = true,
		teleportbasepart2 = true,
		Teleport1 = true,
		Teleport2 = true,
	}

	local found = {}
	for _, obj in ipairs(lobby:GetDescendants()) do
		if obj:IsA("BasePart") and targets[obj.Name] then
			table.insert(found, obj)
		end
	end
	return found
end

local function walkAndConfirmPortalTouch()
	local portals = getTeleportBaseParts()
	if #portals == 0 then
		warn("No teleportbasepart1 / teleportbasepart2 found in Lobby.")
		return false
	end

	local touchedPart = nil
	local touchConns = {}

	for _, portal in ipairs(portals) do
		table.insert(touchConns, portal.Touched:Connect(function(hit)
			local char = LocalPlayer.Character
			if char and hit and hit:IsDescendantOf(char) then
				touchedPart = portal
			end
		end))
	end

	local function cleanup()
		for _, conn in ipairs(touchConns) do
			conn:Disconnect()
		end
		table.clear(touchConns)
	end

	local deadline = os.clock() + 30
	local index = 1

	while not touchedPart and os.clock() < deadline do
		local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
		local humanoid = char:WaitForChild("Humanoid")
		local root = char:WaitForChild("HumanoidRootPart")

		local portal = portals[index]
		index = (index % #portals) + 1

		if portal and portal.Parent then
			humanoid:MoveTo(portal.Position)

			local reached = false
			local moveConn = humanoid.MoveToFinished:Connect(function()
				reached = true
			end)

			local legDeadline = os.clock() + 6
			while not touchedPart and not reached and os.clock() < legDeadline do
				if (root.Position - portal.Position).Magnitude <= 4 then
					reached = true
					break
				end
				humanoid:MoveTo(portal.Position)
				task.wait(0.1)
			end

			moveConn:Disconnect()
			humanoid:Move(Vector3.zero)

			if not touchedPart and firetouchinterest then
				pcall(function()
					firetouchinterest(root, portal, 0)
					task.wait(0.05)
					firetouchinterest(root, portal, 1)
				end)
			end

			if not touchedPart then
				pressE()
			end

			task.wait(0.35)
		end
	end

	cleanup()
	return touchedPart ~= nil
end

local function collectSlapples()
	local arena = workspace:FindFirstChild("Arena")
	local island5 = arena and arena:FindFirstChild("island5")
	local slapples = island5 and island5:FindFirstChild("Slapples")
	if not slapples then return {} end

	local targets = {}
	for _, obj in ipairs(slapples:GetDescendants()) do
		if obj:IsA("BasePart") then
			table.insert(targets, obj)
		elseif obj:IsA("Model") then
			local pivotPart = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")
			if pivotPart then
				table.insert(targets, pivotPart)
			end
		end
	end
	return targets
end

local function tpThroughSlapples()
	local targets = collectSlapples()
	for _, part in ipairs(targets) do
		local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
		local hrp = char:WaitForChild("HumanoidRootPart")
		if part and part.Parent then
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.CFrame = part.CFrame * CFrame.new(0, 3, 0)

			if firetouchinterest then
				pcall(function()
					firetouchinterest(hrp, part, 0)
					task.wait(0.05)
					firetouchinterest(hrp, part, 1)
				end)
			end
			task.wait(0.2)
		end
	end
end

local function findNewServerId()
	local cursor
	local req = http_request or request or (syn and syn.request)
	if not req then return nil end

	for _ = 1, 3 do
		local url = string.format(
			"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100%s",
			game.PlaceId,
			cursor and ("&cursor=" .. cursor) or ""
		)

		local ok, res = pcall(function()
			return req({ Url = url, Method = "GET" })
		end)

		if ok and res and res.Body then
			local decoded = HttpService:JSONDecode(res.Body)
			if decoded and decoded.data then
				for _, server in ipairs(decoded.data) do
					if server.id ~= game.JobId
						and not failedServerIds[server.id]
						and server.playing < server.maxPlayers then
						return server.id
					end
				end
				cursor = decoded.nextPageCursor
				if not cursor then break end
			end
		end
		task.wait(0.5)
	end

	return nil
end

local function serverHop()
	if hoppingInProgress then return end
	hoppingInProgress = true

	local startJobId = game.JobId
	local attempt = 0
	local lastTargetId = nil

	while true do
		attempt += 1

		if attempt > 1 then
			warn(string.format("[SlappleHopper] Retry #%d in 10s...", attempt))
			task.wait(10)
			if game.JobId ~= startJobId then
				return
			end
		end

		teleportFailedFlag = false
		queueQueued = false
		queueNextServerRun(true)

		local targetJobId = findNewServerId()
		lastTargetId = targetJobId

		local ok, err = pcall(function()
			if targetJobId then
				TeleportService:TeleportToPlaceInstance(game.PlaceId, targetJobId, LocalPlayer)
			else
				TeleportService:Teleport(game.PlaceId, LocalPlayer)
			end
		end)

		if not ok then
			teleportFailedFlag = true
			warn(string.format("[SlappleHopper] Attempt #%d threw: %s", attempt, tostring(err)))
		end

		local checkDeadline = os.clock() + 3
		while os.clock() < checkDeadline do
			if game.JobId ~= startJobId then
				return
			end
			if teleportFailedFlag then
				break
			end
			task.wait(0.2)
		end

		if game.JobId ~= startJobId then
			return
		end

		if lastTargetId then
			failedServerIds[lastTargetId] = true
		end
	end
end

task.spawn(function()
	local touched = walkAndConfirmPortalTouch()
	if not touched then
		return
	end

	task.wait(0.5)
	tpThroughSlapples()
	serverHop()
end)
