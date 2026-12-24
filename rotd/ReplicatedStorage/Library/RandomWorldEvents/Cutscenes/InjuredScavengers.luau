local Debugger = require(game.ReplicatedStorage.Library.Debugger).new(script);
--==
local RunService = game:GetService("RunService");
local CollectionService = game:GetService("CollectionService");

local modAoeHighlight = shared.require(game.ReplicatedStorage.Particles.AoeHighlight);
local modVector = shared.require(game.ReplicatedStorage.Library.Util.Vector);
local modRandomWorldEvents = shared.require(game.ReplicatedStorage.Library.RandomWorldEvents);
local modConfigVariable = shared.require(game.ReplicatedStorage.Library.ConfigVariable);
local modInteractables = shared.require(game.ReplicatedStorage.Library.Interactables);
local DamageData = shared.require(game.ReplicatedStorage.Data.DamageData);
--==

local STRANGER_NPC_NAME = "Stranger";
local REWARD_CRATE_ID = "injuredscavengers_default";
local CRATE_GROUND_OFFSET = 0.5;
local DETECTION_RANGE_MODIFIER_ID = "InjuredScavengers_DetectionRange";
local DETECTION_RANGE_BOOST = 128;

local function getGroundPosition(position: Vector3): Vector3
    local rayParams = RaycastParams.new();
    rayParams.FilterType = Enum.RaycastFilterType.Include;
    rayParams.FilterDescendantsInstances = {workspace.Environment; workspace.Terrain};

    local rayResult = workspace:Raycast(position, Vector3.new(0, -128, 0), rayParams);
    if rayResult == nil then
        return position;
    end
    return rayResult.Position;
end

local function getFurthestSpawnPart(playerPositions: {Vector3}): BasePart?
    local furthestSpawnParts = {};
    local furthestDist = -1;

    for _, config in pairs(CollectionService:GetTagged("NpcSpawner")) do
        if not config:IsA("Configuration") then continue end;
        if config:GetAttribute("SkipRandomEventUse") then continue end;

        local spawnPart = config.Parent;
        if spawnPart == nil or not spawnPart:IsA("BasePart") then continue end;

        local minDist = math.huge;
        for _, pos in pairs(playerPositions) do
            local dist = (spawnPart.Position - pos).Magnitude;
            if dist < minDist then
                minDist = dist;
            end
        end

        if minDist > furthestDist then
            furthestDist = minDist;
            furthestSpawnParts = {spawnPart};
        elseif minDist == furthestDist then
            table.insert(furthestSpawnParts, spawnPart);
        end
    end

    if #furthestSpawnParts == 0 then return nil end;
    return furthestSpawnParts[math.random(1, #furthestSpawnParts)];
end

local function getSpawnCFrame(spawnPart: BasePart, modelSize: Vector3): CFrame?
    local rayParam = RaycastParams.new();
    rayParam.IncludeInstances = {workspace.Environment; workspace.Terrain};

    local startTime = tick();
    while true do
        for _ = 1, 4 do
            local targetCf, spawnRegion = modVector.getRandomCFrameInBoundingBox(spawnPart.CFrame, spawnPart.Size);
            targetCf = CFrame.new(targetCf.X, spawnRegion.Max.Y, targetCf.Z);
            local targetPos = targetCf.Position;

            local rayDist = (spawnRegion.Max.Y - spawnRegion.Min.Y) + modelSize.Y;

            local groundRayResult = workspace:Raycast(targetPos, Vector3.new(0, -rayDist, 0), rayParam);
            if groundRayResult == nil then continue end;

            targetPos = groundRayResult.Position;
            targetPos = targetPos + Vector3.new(0, modelSize.Y/2, 0);

            local targetCFrame = CFrame.new(targetPos) * CFrame.Angles(0, math.rad(math.random(0, 360)), 0);

            local isFreeSpace = modVector.IsFreeSpace(targetCFrame + Vector3.new(0, 0.5, 0), modelSize);
            if isFreeSpace then
                return targetCFrame;
            end
        end

        if tick() - startTime >= 60 then
            break;
        end
        task.wait(1);
    end

    return nil;
end

local function getSpawnCFrameNear(centerPos: Vector3, radius: number, minDistance: number, modelSize: Vector3): CFrame?
    local rayParam = RaycastParams.new();
    rayParam.IncludeInstances = {workspace.Environment; workspace.Terrain};

    local startTime = tick();
    while true do
        for _ = 1, 8 do
            local angle = math.random() * math.pi * 2;
            local dist = math.random() * (radius - minDistance) + minDistance;
            local x = centerPos.X + math.cos(angle) * dist;
            local z = centerPos.Z + math.sin(angle) * dist;

            local targetPos = Vector3.new(x, centerPos.Y + modelSize.Y, z);
            local rayDist = modelSize.Y * 2 + 10;

            local groundRayResult = workspace:Raycast(targetPos, Vector3.new(0, -rayDist, 0), rayParam);
            if groundRayResult == nil then continue end;

            local groundPos = groundRayResult.Position + Vector3.new(0, modelSize.Y/2, 0);
            local targetCFrame = CFrame.new(groundPos) * CFrame.Angles(0, math.rad(math.random(0, 360)), 0);

            local isFreeSpace = modVector.IsFreeSpace(targetCFrame + Vector3.new(0, 0.5, 0), modelSize);
            if isFreeSpace then
                return targetCFrame;
            end
        end

        if tick() - startTime >= 10 then
            break;
        end
        task.wait(0.5);
    end

    return nil;
end

return function(CutsceneSequence)
    CutsceneSequence:Initialize(function(params)
        local eventInfo = params.EventInfo or params;

        if RunService:IsStudio() then
            Debugger:StudioWarn(`Testing in studio;`);
        elseif eventInfo.World ~= nil and shared.WorldName ~= eventInfo.World then
            return;
        end

        local playerPositions = {};
        for _, player in pairs(game.Players:GetPlayers()) do
            local playerClass = shared.modPlayers.get(player);
            if playerClass == nil or playerClass.Character == nil then continue end;
            if playerClass.HealthComp == nil or playerClass.HealthComp.IsDead then continue end;

            local playerCf = playerClass:GetCFrame();
            if playerCf == nil then continue end;
            table.insert(playerPositions, playerCf.Position);
        end

        local spawnPart = getFurthestSpawnPart(playerPositions);
        if spawnPart == nil then
            Debugger:Warn(`InjuredScavengers event found no NpcSpawner spawn parts.`);
            return;
        end

        local npcPrefab = shared.modNpcs.getNpcPrefab(STRANGER_NPC_NAME);
        local modelSize = npcPrefab and npcPrefab:GetExtentsSize() or Vector3.new(4, 5, 4);

        local spawnCf = getSpawnCFrame(spawnPart, modelSize);
        if spawnCf == nil then
            Debugger:Warn(`InjuredScavengers event failed to find a spawn CFrame at {spawnPart:GetFullName()}.`);
            return;
        end

        local strangerA: NpcClass = shared.modNpcs.spawn2{
            Name = STRANGER_NPC_NAME;
            CFrame = spawnCf;
        };
        if strangerA == nil then
            Debugger:Warn(`Failed to spawn InjuredScavengers StrangerA.`);
            return;
        end

        local attractNpcsComp = strangerA:GetComponent("AttractNpcs");
        if attractNpcsComp then
            attractNpcsComp.AttractHumanoidType = {"Zombie"};
            attractNpcsComp:Activate();
        end

        strangerA.Character:SetAttribute("EntityHudHealth", true);
        strangerA.PlayAnimation("injured");
        strangerA.Properties.Immortal = nil;

        local strangerBCf = getSpawnCFrameNear(
            strangerA.RootPart.Position,
            5,
            3,
            modelSize
        );
        if strangerBCf == nil then
            Debugger:Warn(`InjuredScavengers event failed to find a spawn CFrame near StrangerA.`);
            strangerA:Destroy();
            Debugger.Expire(strangerA.Character, 0);
            return;
        end

        local strangerB: NpcClass = shared.modNpcs.spawn2{
            Name = STRANGER_NPC_NAME;
            CFrame = strangerBCf;
            AddComponents = {
                "FollowEntity";
            };
        };
        if strangerB == nil then
            Debugger:Warn(`Failed to spawn InjuredScavengers StrangerB.`);
            strangerA:Destroy();
            Debugger.Expire(strangerA.Character, 0);
            return;
        end

        strangerB.Properties.Immortal = nil;
        strangerB.WieldComp:Equip{
            ItemId = "tec9";
        };
        local attractNpcsCompB = strangerB:GetComponent("AttractNpcs");
        if attractNpcsCompB then
            attractNpcsCompB.AttractHumanoidType = {"Zombie"};
            attractNpcsCompB.SelfAttractAlert = true;
            attractNpcsCompB:Activate();
        end

        Debugger:Log(`Spawned InjuredScavengers at {spawnCf.Position}.`);

        local resolved = false;
        local detectionBoostedPlayers: {[PlayerClass]: boolean} = {};

        local function setDetectionBoost(playerClass: PlayerClass, enabled: boolean)
            if enabled then
                if detectionBoostedPlayers[playerClass] then return end;
                detectionBoostedPlayers[playerClass] = true;

                local modifier = modConfigVariable.newModifier(DETECTION_RANGE_MODIFIER_ID);
                modifier.SetValues.EnemyDetectionRange = DETECTION_RANGE_BOOST;
                playerClass.Configurations:AddModifier(modifier);
            else
                if not detectionBoostedPlayers[playerClass] then return end;
                detectionBoostedPlayers[playerClass] = nil;
                playerClass.Configurations:RemoveModifier(DETECTION_RANGE_MODIFIER_ID);
            end
        end

        local function clearDetectionBoosts()
            for playerClass in pairs(detectionBoostedPlayers) do
                playerClass.Configurations:RemoveModifier(DETECTION_RANGE_MODIFIER_ID);
            end
            table.clear(detectionBoostedPlayers);
        end

        local function despawnStrangers()
            clearDetectionBoosts();
            strangerA:Destroy();
            Debugger.Expire(strangerA.Character, 0);
            strangerB:Destroy();
            Debugger.Expire(strangerB.Character, 0);
        end

        local function spawnRewardCrate(destroyPosition: Vector3)
            local modCrates = shared.require(game.ReplicatedStorage.Library.Crates);

            local cratePosition = getGroundPosition(destroyPosition);
            local crateCFrame = CFrame.new(cratePosition + Vector3.new(0, CRATE_GROUND_OFFSET, 0));

            local rewards = modCrates.GenerateRewards(REWARD_CRATE_ID);
            if #rewards <= 0 then
                Debugger:Warn(`InjuredScavengers reward crate generated no rewards for {REWARD_CRATE_ID}.`);
                return;
            end

            local players = game.Players:GetPlayers();
            if #players <= 0 then
                Debugger:Warn(`InjuredScavengers reward crate skipped: no players.`);
                return;
            end

            modCrates.spawn(REWARD_CRATE_ID, crateCFrame, players, rewards);
        end

        local endTime = eventInfo.EndTime or (os.time() + 60*5);
        local remaining = endTime - os.time();
        if remaining > 0 then
            task.delay(remaining, function()
                if resolved then return end;
                resolved = true;

                local playersInRange = shared.modPlayers.listInRange(strangerA:GetCFrame().Position, 64);
                if #playersInRange > 0 then
                    shared.Notify(playersInRange, "The strangers' backup has arrived, your help is no longer needed.", "Inform");
                end

                despawnStrangers();
                Debugger:Log(`Despawned InjuredScavengers as event time ran out.`);
            end)
        else
            resolved = true;
            despawnStrangers();
        end

        local groundCframe = modAoeHighlight:Ray(spawnCf.Position, Vector3.new(0, -8, 0));
        
        if groundCframe then
            local new = modAoeHighlight.newCylinder(-1);
            new.CFrame = groundCframe;
            new.Size = Vector3.new(32, 32, 2.5);
            new.Color = Color3.fromRGB(255, 255, 255);
            new.Material = Enum.Material.ForceField;
            new.Parent = workspace.Debris;
            strangerA.Garbage:Tag(new);
        end

        strangerB:GetComponent("FollowEntity")(strangerA, function()
            local enemyTargetData = strangerB:GetComponent("TargetHandler"):MatchFirstWieldTargettable();
            if enemyTargetData then
                local enemyHealthComp: HealthComp = enemyTargetData.HealthComp;
                local enemyNpcClass: NpcClass = enemyHealthComp.CompOwner :: NpcClass;

                if enemyNpcClass
                and enemyHealthComp.IsDead ~= true
                and enemyHealthComp:CanTakeDamageFrom(strangerB) then
                    local equipmentClass: EquipmentClass? = strangerB.WieldComp.EquipmentClass;
                    if equipmentClass then
                        if (equipmentClass.Properties.Ammo :: number) <= 0 then
                            strangerB.WieldComp:InvokeToolAction("ReloadRequest");

                        else
                            local shootDirection = (enemyNpcClass:GetCFrame().Position - strangerB:GetCFrame().Position).Unit;
                            
                            strangerB.Move:Face(enemyNpcClass.RootPart);
                            strangerB.WieldComp:InvokeToolAction(
                                "PrimaryFireRequest", 
                                shootDirection, 
                                enemyNpcClass.Humanoid 
                            );
                        end
                    end
                end
            else
                strangerB.WieldComp.Controls.Mouse1Down = false;
            end
            
            return true;
        end);

        local newInteractable = modInteractables.createInteractable("Message");
        newInteractable:SetAttribute("Text", ``);
        newInteractable.Parent = strangerA.Character;

        task.spawn(function()
            local recoverVal = 0;
            local strangerAHealthComp = strangerA.HealthComp;
            
            while not strangerAHealthComp.IsDead do
                local nearbyNpcs = shared.modNpcs.listInRange(strangerA:GetCFrame().Position, 32);
                local nearbyZombie: NpcClass? = nil;
                for _, npcClass: NpcClass in pairs(nearbyNpcs) do
                    if npcClass == strangerA or npcClass == strangerB then continue end;
                    if npcClass.HumanoidType ~= "Zombie" then continue end;
                    if npcClass.HealthComp == nil or npcClass.HealthComp.IsDead then continue end;
                    nearbyZombie = npcClass;
                    break;
                end


                local playersInRange = shared.modPlayers.listInRange(strangerA:GetCFrame().Position, 64);
                local playersInRangeSet: {[PlayerClass]: boolean} = {};
                for _, playerClass: PlayerClass in pairs(playersInRange) do
                    playersInRangeSet[playerClass] = true;
                    setDetectionBoost(playerClass, true);
                end
                for playerClass in pairs(detectionBoostedPlayers) do
                    if not playersInRangeSet[playerClass] then
                        setDetectionBoost(playerClass, false);
                    end
                end

                if #playersInRange > 0 then
                    if nearbyZombie then
                        strangerAHealthComp:TakeDamage(DamageData.new{
                            Damage = 1;
                            DamageBy = nearbyZombie;
                            DamageType = "IgnoreArmor";
                        });

                    else
                        local duration = RunService:IsStudio() and 1 or 3;
                        local rate = 100/60/ duration;
                        recoverVal = math.clamp(recoverVal + rate, 0, 100);

                        newInteractable:SetAttribute("Text", `Recovering.. {string.format("%.1f", recoverVal)}%`);

                        if recoverVal >= 100 then
                            if resolved then break end;
                            resolved = true;

                            spawnRewardCrate(strangerA:GetCFrame().Position);
                            shared.Notify(game.Players:GetPlayers(), "You've successfully defended the injuried survivors while they recover.", "Reward");
                            modRandomWorldEvents:EndEvent(eventInfo);

                            despawnStrangers();
                            break;
                        end
                        
                    end
                end

                task.wait(1);
            end

            if not resolved and strangerAHealthComp.IsDead then
                resolved = true;

                local playersInRange = shared.modPlayers.listInRange(strangerA:GetCFrame().Position, 64);
                if #playersInRange > 0 then
                    shared.Notify(playersInRange, "The injured survivor did not make it and the friend had to move on.", "Inform");
                end

                despawnStrangers();
            end
        end)
    end)

    return CutsceneSequence;
end;
