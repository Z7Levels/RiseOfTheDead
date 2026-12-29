local Debugger = require(game.ReplicatedStorage.Library.Debugger).new(script);

local MissionLogic = {};
local RunService = game:GetService("RunService");

local modEntity = shared.require(game.ReplicatedStorage.Entity);

local MISSION_ID = 30;
if RunService:IsServer() then
	local modMission = shared.require(game.ServerScriptService.ServerLibrary.Mission);
	
	function MissionLogic.Init(missionProfile, mission)
		local player: Player = missionProfile.Player;

		local function OnChanged(firstRun)
			if mission.Type == 3 then -- OnComplete
				if shared.WorldName == "TheMall" then
					local patrickNpcClass: NpcClass? = shared.modNpcs.matchNpc(function(npcClass: NpcClass)
						if npcClass.Player then return end;
						return npcClass.Name == "Patrick";
					end);
					local patrickPrefab = patrickNpcClass and patrickNpcClass.Character;
					if patrickPrefab then
						local mission58 = missionProfile:Get(58);
						if mission.Redo and mission58 and mission58.Type == 3 then
							modEntity.setVisible(player, patrickPrefab, false);
						end
					end
				end

			else
				if shared.WorldName == "TheMall" then
					local patrickNpcClass: NpcClass? = shared.modNpcs.matchNpc(function(npcClass: NpcClass)
						if npcClass.Player then return end;
						return npcClass.Name == "Patrick";
					end);
					local patrickPrefab = patrickNpcClass and patrickNpcClass.Character;
					if patrickPrefab then
						modEntity.setVisible(player, patrickPrefab, true);
					end
				end
				
			end
		end
		
		mission.OnChanged:Connect(OnChanged);
		OnChanged(true);
	end
end

return MissionLogic;