-- DoomClient: LocalScript (StarterPlayerScripts)
-- Runs LuauDOOM: WAD loading, frame output, touch controls.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- ===== SETTINGS =====
local WIDTH, HEIGHT = 320, 200 -- recommended: 320x200, 640x400, 960x600
local TURN_SENS = 11 -- turn sensitivity (higher = faster); 11 ~ half a screen per swipe
local AUTORUN = false -- true = always run; false = run when the stick is pushed to its edge
-- =====================

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- disable the default Roblox character controls
pcall(function()
	local scripts = player:WaitForChild("PlayerScripts")
	local pm = require(scripts:WaitForChild("PlayerModule", 10))
	pm:GetControls():Disable()
end)

-- ===== INTERFACE =====
local gui = Instance.new("ScreenGui")
gui.Name = "DOOM"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 10
gui.Parent = playerGui

local bg = Instance.new("Frame")
bg.Size = UDim2.fromScale(1, 1)
bg.BackgroundColor3 = Color3.new(0, 0, 0)
bg.BorderSizePixel = 0
bg.Parent = gui

local screenLabel = Instance.new("ImageLabel")
screenLabel.AnchorPoint = Vector2.new(0.5, 0.5)
screenLabel.Position = UDim2.fromScale(0.5, 0.5)
screenLabel.Size = UDim2.fromScale(1, 1)
screenLabel.BackgroundColor3 = Color3.new(0, 0, 0)
screenLabel.BorderSizePixel = 0
screenLabel.ResampleMode = Enum.ResamplerMode.Pixelated
screenLabel.Parent = bg
local aspect = Instance.new("UIAspectRatioConstraint")
aspect.AspectRatio = 4 / 3
aspect.Parent = screenLabel

local status = Instance.new("TextLabel")
status.Size = UDim2.new(1, -20, 0, 200)
status.Position = UDim2.fromOffset(10, 60)
status.BackgroundTransparency = 1
status.TextColor3 = Color3.new(1, 1, 1)
status.TextXAlignment = Enum.TextXAlignment.Left
status.TextYAlignment = Enum.TextYAlignment.Top
status.TextWrapped = true
status.TextSize = 22
status.Font = Enum.Font.Code
status.ZIndex = 50
status.Text = "DOOM: starting..."
status.Parent = gui

local function setStatus(text)
	status.Visible = true
	status.Text = text
end

local function fail(where, err)
	warn("DOOM error (" .. where .. "):", err)
	setStatus("ERROR (" .. where .. "):\n" .. tostring(err))
end

-- ===== ENGINE LOADING =====
local okEngine, DOOM = pcall(function()
	return require(ReplicatedStorage:WaitForChild("LuauDOOM"))
end)
if not okEngine then
	fail("require LuauDOOM", DOOM)
	return
end
setStatus("Engine loaded. Reading WAD...")

-- ===== WAD LOADING (base64 in chunk modules) =====
local function decodeWad()
	local folder = ReplicatedStorage:WaitForChild("DoomWad")
	local meta = require(folder:WaitForChild("Meta"))
	if meta.size == 0 then
		error("No WAD in this build (DoomWad is empty)")
	end

	local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	local map = {}
	for i = 1, 64 do
		map[string.byte(alphabet, i)] = i - 1
	end

	local out = buffer.create(meta.size + 3)
	local outPos = 0
	for index = 1, meta.chunks do
		local chunkModule = folder:WaitForChild(string.format("P%03d", index))
		local text = require(chunkModule)
		local src = buffer.fromstring(text)
		local len = buffer.len(src)
		local p = 0
		while p + 3 < len do
			local a = map[buffer.readu8(src, p)]
			local b = map[buffer.readu8(src, p + 1)]
			local c = map[buffer.readu8(src, p + 2)]
			local d = map[buffer.readu8(src, p + 3)]
			local v = a * 262144 + b * 4096 + c * 64 + d
			buffer.writeu8(out, outPos, v // 65536)
			buffer.writeu8(out, outPos + 1, (v // 256) % 256)
			buffer.writeu8(out, outPos + 2, v % 256)
			outPos = outPos + 3
			p = p + 4
		end
		setStatus(string.format("Decoding WAD: %d / %d", index, meta.chunks))
		task.wait()
	end

	local exact = buffer.create(meta.size)
	buffer.copy(exact, 0, out, 0, meta.size)
	return exact
end

local okWad, wad = pcall(decodeWad)
if not okWad then
	fail("WAD", wad)
	return
end
setStatus(string.format("WAD ready: %d bytes. Starting engine...", buffer.len(wad)))
task.wait()

-- ===== SCREEN =====
local Size = Vector2.new(WIDTH, HEIGHT)
local okImg, Screen = pcall(function()
	return AssetService:CreateEditableImage({ Size = Size })
end)
if not okImg then
	fail("EditableImage", Screen)
	return
end
screenLabel.ImageContent = Content.fromObject(Screen)

local okInit, errInit = pcall(function()
	DOOM.init({ screenWidth = WIDTH, screenHeight = HEIGHT })
	DOOM.loadIWAD(wad)
end)
if not okInit then
	fail("init/loadIWAD", errInit)
	return
end
status.Visible = false

-- ===== SOUND (effects from a single audio file; the id is set at build time) =====
local okAtlas, atlas = pcall(function()
	return require(ReplicatedStorage:WaitForChild("SfxAtlas"))
end)
if okAtlas and type(atlas) == "table" and atlas.id ~= 0 then
	local okSound, errSound = pcall(DOOM.setSound, atlas.id, atlas)
	if not okSound then
		warn("DOOM sound error:", errSound)
	end
end

-- ===== INPUT =====
-- Controls live in a separate ScreenGui that respects the top inset: GUI coordinates
-- then match touch coordinates, so the stick knob sits exactly under the finger.
local ui = Instance.new("ScreenGui")
ui.Name = "DOOMControls"
ui.ResetOnSpawn = false
ui.IgnoreGuiInset = false
ui.DisplayOrder = 11
ui.Parent = playerGui

local topUi = Instance.new("ScreenGui")
topUi.Name = "DOOMTopButtons"
topUi.ResetOnSpawn = false
topUi.IgnoreGuiInset = true
topUi.DisplayOrder = 12
topUi.Parent = playerGui

local keyState = {}
local lookAccum = 0 -- accumulated finger movement between frames
local lookHeld = {} -- fingers that also turn the view (e.g. the held FIRE button)
local function key(name, down)
	if keyState[name] == down then
		return
	end
	keyState[name] = down
	if down then
		DOOM.keyDown(name)
	else
		DOOM.keyUp(name)
	end
end

if AUTORUN then
	key("LeftShift", true)
end

local function isPress(input)
	return input.UserInputType == Enum.UserInputType.Touch
		or input.UserInputType == Enum.UserInputType.MouseButton1
end

local function makeButton(text, pos, size, onDown, onUp, textSize, lookWhileHeld, parent)
	local b = Instance.new("TextButton")
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.Position = pos
	b.Size = UDim2.fromOffset(size, size)
	b.BackgroundColor3 = Color3.new(1, 1, 1)
	b.BackgroundTransparency = 0.93
	b.TextColor3 = Color3.new(1, 1, 1)
	b.TextTransparency = 0.3
	b.Text = text
	b.TextSize = textSize or math.floor(size * 0.26)
	b.Font = Enum.Font.GothamMedium
	b.AutoButtonColor = false
	b.ZIndex = 20
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = b
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Transparency = 0.6
	stroke.Thickness = 1.5
	stroke.Parent = b
	b.InputBegan:Connect(function(input)
		if isPress(input) then
			b.BackgroundTransparency = 0.65
			stroke.Transparency = 0.2
			onDown()
			if lookWhileHeld then
				lookHeld[input] = true
			end
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					lookHeld[input] = nil
					b.BackgroundTransparency = 0.93
					stroke.Transparency = 0.6
					onUp()
				end
			end)
		end
	end)
	b.Parent = parent or ui
	return b
end

-- fire / use (bottom right), menu / enter / map (top right)
makeButton("FIRE", UDim2.new(1, -70, 1, -78), 78, function() key("LeftControl", true) end, function() key("LeftControl", false) end, nil, true)
makeButton("USE", UDim2.new(1, -150, 1, -42), 48, function() key("Space", true) end, function() key("Space", false) end)
makeButton("MENU", UDim2.new(1, -28, 0, 28), 36, function() DOOM.setInput("ESCAPE", 1) end, function() DOOM.setInput("ESCAPE", 0) end, 9, false, topUi)
makeButton("OK", UDim2.new(1, -68, 0, 28), 36, function() key("Return", true) end, function() key("Return", false) end, 10, false, topUi)
makeButton("MAP", UDim2.new(1, -108, 0, 28), 36, function() key("Tab", true) end, function() key("Tab", false) end, 9, false, topUi)

-- weapon switching: < > buttons above FIRE (cycle only through owned weapons)
local digitNames = { "One", "Two", "Three", "Four", "Five", "Six", "Seven" }
local SLOT_OF = { [0] = 0, 1, 2, 3, 4, 5, 6, [7] = 0, [8] = 2 } -- weapon -> slot (digit - 1)
local SLOT_WEAPON = { [0] = 0, 1, 2, 3, 4, 5, 6 }

local function slotOwned(slot, owned)
	if slot == 0 then
		return true
	end
	if slot == 2 and owned[8] then
		return true
	end
	return owned[SLOT_WEAPON[slot]] == true
end

local function cycleWeapon(dir)
	local ok, ready, pending, owned = pcall(DOOM.getWeaponState)
	if not ok or owned == nil then
		return
	end
	local cur = ready
	if pending ~= nil and SLOT_OF[pending] ~= nil then
		cur = pending -- a switch is already in progress: continue from it
	end
	local slot = SLOT_OF[cur] or 1
	for step = 1, 7 do
		local target = (slot + dir * step) % 7
		if slotOwned(target, owned) then
			local name = digitNames[target + 1]
			key(name, true)
			task.delay(0.12, function()
				key(name, false)
			end)
			return
		end
	end
end

makeButton("<", UDim2.new(1, -105, 1, -150), 40, function() cycleWeapon(-1) end, function() end, 20)
makeButton(">", UDim2.new(1, -55, 1, -150), 40, function() cycleWeapon(1) end, function() end, 20)

-- ===== ON-SCREEN KEYBOARD (shown while typing a save name) =====
local KEY_W, KEY_H, GAP = 34, 32, 4
local kb = Instance.new("Frame")
kb.AnchorPoint = Vector2.new(0.5, 1)
kb.Position = UDim2.new(0.5, 0, 1, -8)
kb.Size = UDim2.fromOffset(10 * KEY_W + 9 * GAP + 16, 5 * KEY_H + 4 * GAP + 16)
kb.BackgroundColor3 = Color3.new(0, 0, 0)
kb.BackgroundTransparency = 0.3
kb.BorderSizePixel = 0
kb.Active = true
kb.Visible = false
kb.ZIndex = 40
local kbCorner = Instance.new("UICorner")
kbCorner.CornerRadius = UDim.new(0, 12)
kbCorner.Parent = kb
kb.Parent = ui

local function tapKey(name)
	if name == "Escape" then
		DOOM.setInput("ESCAPE", 1)
		task.delay(0.08, function()
			DOOM.setInput("ESCAPE", 0)
		end)
		return
	end
	key(name, true)
	task.delay(0.08, function()
		key(name, false)
	end)
end

local kbRows = {
	{ { "1", "One" }, { "2", "Two" }, { "3", "Three" }, { "4", "Four" }, { "5", "Five" }, { "6", "Six" }, { "7", "Seven" }, { "8", "Eight" }, { "9", "Nine" }, { "0", "Zero" } },
	{ { "Q" }, { "W" }, { "E" }, { "R" }, { "T" }, { "Y" }, { "U" }, { "I" }, { "O" }, { "P" } },
	{ { "A" }, { "S" }, { "D" }, { "F" }, { "G" }, { "H" }, { "J" }, { "K" }, { "L" }, { "DEL", "Backspace", 1 } },
	{ { "Z" }, { "X" }, { "C" }, { "V" }, { "B" }, { "N" }, { "M" }, { "OK", "Return", 2 } },
	{ { "SPACE", "Space", 5 }, { "CANCEL", "Escape", 3 } },
}
for r, row in ipairs(kbRows) do
	local units = 0
	for _, k in ipairs(row) do
		units = units + (k[3] or 1)
	end
	local rowWidth = units * KEY_W + (units - 1) * GAP
	local x = (kb.Size.X.Offset - rowWidth) / 2
	-- width includes the gaps inside wide keys
	local y = 8 + (r - 1) * (KEY_H + GAP)
	for _, k in ipairs(row) do
		local w = k[3] or 1
		local width = w * KEY_W + (w - 1) * GAP
		local btn = Instance.new("TextButton")
		btn.Position = UDim2.fromOffset(x, y)
		btn.Size = UDim2.fromOffset(width, KEY_H)
		btn.BackgroundColor3 = Color3.new(1, 1, 1)
		btn.BackgroundTransparency = 0.88
		btn.TextColor3 = Color3.new(1, 1, 1)
		btn.TextTransparency = 0.1
		btn.Text = k[1]
		btn.TextSize = (#k[1] > 2) and 11 or 15
		btn.Font = Enum.Font.GothamMedium
		btn.AutoButtonColor = false
		btn.ZIndex = 41
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 7)
		c.Parent = btn
		local name = k[2] or k[1]
		btn.InputBegan:Connect(function(input)
			if isPress(input) then
				btn.BackgroundTransparency = 0.55
				tapKey(name)
				input.Changed:Connect(function()
					if input.UserInputState == Enum.UserInputState.End then
						btn.BackgroundTransparency = 0.88
					end
				end)
			end
		end)
		btn.Parent = kb
		x = x + width + GAP
	end
end

-- stick zone (left side): forward/back + strafe
local moveZone = Instance.new("Frame")
moveZone.Size = UDim2.fromScale(0.4, 0.7)
moveZone.Position = UDim2.fromScale(0, 0.3)
moveZone.BackgroundTransparency = 1
moveZone.Active = true
moveZone.ZIndex = 5
moveZone.Parent = ui

local stickBase = Instance.new("Frame")
stickBase.AnchorPoint = Vector2.new(0.5, 0.5)
stickBase.Size = UDim2.fromOffset(104, 104)
stickBase.BackgroundColor3 = Color3.new(1, 1, 1)
stickBase.BackgroundTransparency = 0.95
stickBase.Visible = false
stickBase.ZIndex = 6
local sbc = Instance.new("UICorner")
sbc.CornerRadius = UDim.new(1, 0)
sbc.Parent = stickBase
local sbs = Instance.new("UIStroke")
sbs.Color = Color3.new(1, 1, 1)
sbs.Transparency = 0.6
sbs.Thickness = 1.5
sbs.Parent = stickBase
stickBase.Parent = ui

local stickKnob = Instance.new("Frame")
stickKnob.AnchorPoint = Vector2.new(0.5, 0.5)
stickKnob.Size = UDim2.fromOffset(34, 34)
stickKnob.Position = UDim2.fromScale(0.5, 0.5)
stickKnob.BackgroundColor3 = Color3.new(1, 1, 1)
stickKnob.BackgroundTransparency = 0.55
stickKnob.ZIndex = 7
local skc = Instance.new("UICorner")
skc.CornerRadius = UDim.new(1, 0)
skc.Parent = stickKnob
stickKnob.Parent = stickBase

-- look zone (right side)
local lookZone = Instance.new("Frame")
lookZone.Size = UDim2.fromScale(0.6, 1)
lookZone.Position = UDim2.fromScale(0.4, 0)
lookZone.BackgroundTransparency = 1
lookZone.Active = true
lookZone.ZIndex = 4
lookZone.Parent = ui

local moveInput = nil
local moveOrigin = Vector2.zero
local lookInput = nil

local function releaseMove()
	moveInput = nil
	stickBase.Visible = false
	key("Up", false)
	key("Down", false)
	key("Comma", false)
	key("Period", false)
	key("LeftShift", AUTORUN)
	stickKnob.BackgroundTransparency = 0.55
end

moveZone.InputBegan:Connect(function(input)
	if moveInput == nil and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
		moveInput = input
		moveOrigin = Vector2.new(input.Position.X, input.Position.Y)
		stickBase.Position = UDim2.fromOffset(moveOrigin.X, moveOrigin.Y)
		stickKnob.Position = UDim2.fromScale(0.5, 0.5)
		stickBase.Visible = true
		input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End and moveInput == input then
				releaseMove()
			end
		end)
	end
end)

lookZone.InputBegan:Connect(function(input)
	if lookInput == nil and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1) then
		lookInput = input
		input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End and lookInput == input then
				lookInput = nil
				lookAccum = 0
			end
		end)
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if input == moveInput then
		local pos = Vector2.new(input.Position.X, input.Position.Y)
		local radius = 52
		local d = pos - moveOrigin
		-- the ring stays where you touched; the knob is always exactly under the finger
		stickKnob.Position = UDim2.new(0.5, d.X, 0.5, d.Y)
		local th = radius * 0.3
		key("Up", d.Y < -th)
		key("Down", d.Y > th)
		key("Comma", d.X < -th)
		key("Period", d.X > th)
		if not AUTORUN then
			local run = keyState["LeftShift"] == true
			if d.Magnitude >= radius * 0.95 then
				run = true
			elseif d.Magnitude < radius * 0.8 then
				run = false
			end
			key("LeftShift", run)
			stickKnob.BackgroundTransparency = run and 0.2 or 0.55
		end
	elseif input == lookInput or lookHeld[input] then
		lookAccum = lookAccum + input.Delta.X
	end
end)

-- hardware keyboard (for testing on a computer)
UserInputService.InputBegan:Connect(function(input, processed)
	if input.UserInputType == Enum.UserInputType.Keyboard then
		if input.KeyCode == Enum.KeyCode.Escape then
			return
		end
		if input.KeyCode == Enum.KeyCode.Period or input.KeyCode == Enum.KeyCode.Comma then
			key(input.KeyCode.Name, true)
		elseif input.KeyCode ~= Enum.KeyCode.Unknown then
			key(input.KeyCode.Name, true)
		end
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Keyboard then
		if input.KeyCode ~= Enum.KeyCode.Unknown and input.KeyCode ~= Enum.KeyCode.Escape then
			key(input.KeyCode.Name, false)
		end
	end
end)

-- ===== FRAME LOOP =====
local running = true
RunService.PreRender:Connect(function(dt)
	if not running then
		return
	end
	local typing = false
	if DOOM.isTextEntry then
		typing = DOOM.isTextEntry() == true
	end
	if kb.Visible ~= typing then
		kb.Visible = typing
	end
	-- always pass the turn delta every frame (including 0): otherwise the engine
	-- keeps re-applying the last value and the view keeps spinning
	DOOM.setMouseDelta(lookAccum * TURN_SENS, 0)
	lookAccum = 0
	local ok, frame = pcall(function()
		return DOOM.advanceFrame(math.min(dt, 0.1))
	end)
	if not ok then
		running = false
		fail("advanceFrame", frame)
		return
	end
	Screen:WritePixelsBuffer(Vector2.zero, Size, frame)
end)
