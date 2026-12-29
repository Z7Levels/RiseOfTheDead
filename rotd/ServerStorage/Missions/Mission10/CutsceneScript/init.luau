local Debugger = require(game.ReplicatedStorage.Library.Debugger).new(script);
--== Client Variables;
local localPlayer = game.Players.LocalPlayer;
local RunService = game:GetService("RunService");

local modEntity = shared.require(game.ReplicatedStorage.Entity);
local modBranchConfigurations = shared.require(game.ReplicatedStorage.Library.BranchConfigurations);
local modReplicationManager = shared.require(game.ReplicatedStorage.Library.ReplicationManager);
local modInteractables = shared.require(game.ReplicatedStorage.Library.Interactables);

--== Variables;
local MISSION_ID = 10;

if RunService:IsServer() then
	modNpcs = shared.modNpcs;
	modStorage = shared.require(game.ServerScriptService.ServerLibrary.Storage);
	modMission = shared.require(game.ServerScriptService.ServerLibrary.Mission);
	
else
	modData = shared.require(localPlayer:WaitForChild("DataModule") :: ModuleScript);
	
end

local function getJeffersonModel()
	local jeffersonNpcClass: NpcClass? = modNpcs.matchNpc(function(npcClass: NpcClass)
		if npcClass.Player then return end;
		if npcClass.Name ~= "Jefferson" then return end;
		return true;
	end);
	return jeffersonNpcClass and jeffersonNpcClass.Character;
end

--== Script;
return function(CutsceneSequence)
	if not modBranchConfigurations.IsWorld("TheWarehouse") then Debugger:Warn("Invalid place for cutscene ("..script.Name..")"); return; end;
	
	CutsceneSequence:Initialize(function()
		local players = CutsceneSequence:GetPlayers();
		local player: Player = players[1];
		local mission = modMission:GetMission(player, MISSION_ID);
		if mission == nil then return end;
			
		if modMission:IsComplete(player, MISSION_ID) then
			local jeffersonModel = getJeffersonModel();
			if jeffersonModel then
				modReplicationManager.SetClientParent(player, jeffersonModel, nil);
			end
			return;
		end
		
		local spawned = false;
		local function Spawn()
			if spawned then return end;
			local item = modStorage.FindItemIdFromStorages("antibiotics", player);
			if item == nil then
				local prefab = script:WaitForChild("antibioticsBottle"):Clone();

				local pickupableConfig = modInteractables.createInteractable("PickupableRotd");
				pickupableConfig:SetAttribute("ItemId", "antibiotics");
				pickupableConfig.Parent = prefab;

				modReplicationManager.ReplicateIn(player, prefab, workspace.Interactables);
				spawned = true;
			end
		end
		
		local function OnChanged(firstRun)
			if mission.Type == 2 then -- OnAvailable
				
			elseif mission.Type == 1 then -- OnActive
				Spawn();
				
			elseif mission.Type == 3 then -- OnComplete
				task.delay(30, function()
					local jeffersonModel = getJeffersonModel();
					if jeffersonModel then
						modReplicationManager.SetClientParent(player, jeffersonModel, nil);
					end
				end)
				mission.OnChanged:Disconnect(OnChanged);
				
			end
		end
		mission.OnChanged:Connect(OnChanged);
		OnChanged(true);
	end)
	
	return CutsceneSequence;
end;