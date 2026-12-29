local Debugger = require(game.ReplicatedStorage.Library.Debugger).new(script);

local RunService = game:GetService("RunService");

local modEntity = shared.require(game.ReplicatedStorage.Entity);

local MissionLogic = {};

local MISSION_ID = 38;
if RunService:IsServer() then

	function MissionLogic.Init(missionProfile, mission)
		local player: Player = missionProfile.Player;

		local function OnChanged(firstRun)
			if shared.WorldName ~= "TheMall" then return end;

			local patrickNpcClass: NpcClass? = shared.modNpcs.matchNpc(function(npcClass: NpcClass)
				if npcClass.Player then return end;
				return npcClass.Name == "Patrick";
			end);
			local patrickPrefab = patrickNpcClass and patrickNpcClass.Character;
			if patrickPrefab == nil then return end;

			if mission.Type == 2 then -- OnAvailable
				modEntity.setVisible(player, patrickPrefab, true);
				
			elseif mission.Type == 1 then -- OnActive
				modEntity.setVisible(player, patrickPrefab, true);
				
			elseif mission.Type == 3 then -- OnComplete
				local mission58 = missionProfile:Get(58);
				if mission.Redo and mission58 and mission58.Type == 3 then
					modEntity.setVisible(player, patrickPrefab, false);
				end

			elseif mission.Type == 4 then -- Failed
				
			end
		end
		
		mission.OnChanged:Connect(OnChanged);
		OnChanged(true);
	end
end

return MissionLogic;