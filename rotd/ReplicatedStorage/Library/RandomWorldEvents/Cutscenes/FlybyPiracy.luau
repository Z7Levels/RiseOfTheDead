local Debugger = require(game.ReplicatedStorage.Library.Debugger).new(script);
--==
local RunService = game:GetService("RunService");
local TweenService = game:GetService("TweenService");

local modAudio = shared.require(game.ReplicatedStorage.Library.Audio);
local modDestructibles = shared.require(game.ReplicatedStorage.Entity.Destructibles);
local modRandomWorldEvents = shared.require(game.ReplicatedStorage.Library.RandomWorldEvents);
local modVector = shared.require(game.ReplicatedStorage.Library.Util.Vector);
--==

local HELICOPTER_MODEL_NAME = "BanditHelicopterRig";
local HELICOPTER_NAME = "FlybyPiracyHelicopter";
local FLY_SPEED = 18;
local MIN_FLIGHT_DURATION = 120;
local REWARD_CRATE_ID = "flybypiracy_default";
local CRATE_GROUND_OFFSET = 0.5;

local function getFlightCFrame(position: Vector3, direction: Vector3): CFrame
    local flatDirection = Vector3.new(direction.X, 0, direction.Z);
    if flatDirection.Magnitude < 1e-3 then
        return CFrame.new(position);
    end
    flatDirection = flatDirection.Unit;

    local yaw = math.atan2(-flatDirection.Z, flatDirection.X);
    local pitch = math.rad(-20);

    return CFrame.new(position) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(0, 0, pitch);
end

local function getGroundPosition(position: Vector3): Vector3
    local rayParams = RaycastParams.new();
    rayParams.FilterType = Enum.RaycastFilterType.Include;
    rayParams.FilterDescendantsInstances = {workspace.Environment; workspace.Terrain};

    local rayResult = workspace:Raycast(position, Vector3.new(0, -4096, 0), rayParams);
    if rayResult == nil then
        return position;
    end
    return rayResult.Position;
end

return function(CutsceneSequence)
    CutsceneSequence:Initialize(function(params)
        local eventInfo = params.EventInfo or params;

        if RunService:IsStudio() then
            Debugger:StudioWarn(`Testing in studio, ignore world check;`);
        elseif eventInfo.World ~= nil and shared.WorldName ~= eventInfo.World then
            return;
        end

        local flybyPart = workspace:FindFirstChild("FlybyPiracy", true);
        if flybyPart == nil then
            Debugger:Warn(`FlybyPiracy event missing workspace part "FlybyPiracy".`);
            return;
        end

        local flightPaths = {};
        for _, spawnAtt in pairs(flybyPart:GetChildren()) do
            if not spawnAtt:IsA("Attachment") then continue end;
            for _, endAtt in pairs(spawnAtt:GetChildren()) do
                if not endAtt:IsA("Attachment") or endAtt.Name ~= "End" then continue end;
                table.insert(flightPaths, {
                    Spawn = spawnAtt;
                    End = endAtt;
                });
            end
        end
        if #flightPaths == 0 then
            Debugger:Warn(`FlybyPiracy event found no spawn/end attachments in {flybyPart:GetFullName()}.`);
            return;
        end

        local flightPath = flightPaths[math.random(1, #flightPaths)];
        local spawnPosition = flightPath.Spawn.WorldPosition;
        local endPosition = flightPath.End.WorldPosition;
        local direction = endPosition - spawnPosition;

        local spawnCFrame = getFlightCFrame(spawnPosition, direction);
        local endCFrame = getFlightCFrame(endPosition, direction);

        local distance = direction.Magnitude;
        local flightDuration = math.max(distance / FLY_SPEED, eventInfo.Duration or MIN_FLIGHT_DURATION);

        local endTime = eventInfo.EndTime or (os.time() + 60*5.1);
        local remaining = endTime - os.time();
        if remaining <= 0 then
            return;
        end

        local heliTemplate = game.ServerStorage.Prefabs.Objects:WaitForChild(HELICOPTER_MODEL_NAME);
        local newHeliModel = heliTemplate:Clone();
        newHeliModel.Name = HELICOPTER_NAME;

        local heliRoot = newHeliModel:WaitForChild("Root");
        newHeliModel.PrimaryPart = heliRoot;
        heliRoot.Anchored = true;
        newHeliModel:SetAttribute("DynamicPlatform", true);

        for _, part in pairs(newHeliModel:GetDescendants()) do
            if not part:IsA("BasePart") then continue end;
            part.CanCollide = false;
        end
        for _, obj in pairs(heliRoot:GetChildren()) do
            if obj.Name ~= "DropOrigin" then continue end;
            obj:Destroy();
        end

        newHeliModel:PivotTo(spawnCFrame);
        newHeliModel.Parent = workspace.Environment;

        local destructConfig: Configuration = modDestructibles.createDestructible("Helicopter");
        destructConfig.Parent = newHeliModel;

        local heliDestructible: DestructibleInstance = modDestructibles.getOrNew(destructConfig);
        
        local heliHealthComp: HealthComp = heliDestructible.HealthComp;
        heliHealthComp:SetMaxHealth(1_000_000);
        heliHealthComp:Reset();

        heliDestructible:SetHealthbarEnabled(true);
        heliDestructible:SetupHealthbar{
            Size = UDim2.new(6, 0, 1, 0);
            Distance = 256;
            OffsetWorldSpace = Vector3.new(0, -16, 0);
            ShowLabel = false;
        };

        local animationController = newHeliModel:WaitForChild("AnimationController");
        local animationsFolder = newHeliModel:WaitForChild("Animations");
        local topRotorAnimation = animationController:LoadAnimation(animationsFolder:WaitForChild("TopRotor"));
        topRotorAnimation:Play();
        modAudio.Play("HelicopterCore", heliRoot);

        local tweenValue = Instance.new("CFrameValue");
        tweenValue.Name = "RootCFrame";
        tweenValue.Value = spawnCFrame;
        tweenValue.Parent = heliRoot;

        local resolved = false;
        local activeTween: Tween? = nil;

        local function destroyHelicopter(despawnDelay: number?)
            if despawnDelay and despawnDelay > 0 then
                task.delay(despawnDelay, function()
                    if newHeliModel and newHeliModel.Parent then
                        newHeliModel:Destroy();
                    end
                end);
            else
                if newHeliModel and newHeliModel.Parent then
                    newHeliModel:Destroy();
                end
            end
        end

        local function stopFlight()
            if activeTween then
                activeTween:Cancel();
                activeTween = nil;
            end
        end

        local function resolve(despawnDelay: number?)
            if resolved then return end;
            resolved = true;
            stopFlight();
            destroyHelicopter(despawnDelay);
        end

        local function spawnRewardCrate(destroyPosition: Vector3)
            local modCrates = shared.require(game.ReplicatedStorage.Library.Crates);

            local cratePosition = getGroundPosition(destroyPosition);
            local crateCFrame = CFrame.new(cratePosition + Vector3.new(0, CRATE_GROUND_OFFSET, 0));

            local rewards = modCrates.GenerateRewards(REWARD_CRATE_ID);
            if #rewards <= 0 then
                Debugger:Warn(`FlybyPiracy reward crate generated no rewards for {REWARD_CRATE_ID}.`);
                return;
            end

            local players = game.Players:GetPlayers();
            if #players <= 0 then
                Debugger:Warn(`FlybyPiracy reward crate skipped: no players.`);
                return;
            end

            modCrates.spawn(REWARD_CRATE_ID, crateCFrame, players, rewards);
        end

        destructConfig:GetAttributeChangedSignal("CrashImpactPosition"):Connect(function()
            local impactPosition = destructConfig:GetAttribute("CrashImpactPosition");
            if impactPosition == nil then return end;

            spawnRewardCrate(impactPosition);
            modRandomWorldEvents:EndEvent(eventInfo);

        end)
        heliHealthComp.OnIsDeadChanged:Connect(function(isDead)
            if not isDead then return end;
            if resolved then return end;

            resolved = true;
            stopFlight();
        end)

        task.spawn(function()
            while not resolved and workspace:IsAncestorOf(newHeliModel) do
                task.wait();
                if heliHealthComp.IsDead then break end;

                local swayRot = CFrame.Angles(math.sin(tick()/2)/16, 0, math.sin(tick()/2)/16);
                newHeliModel:PivotTo(tweenValue.Value * swayRot);
            end
        end)

        local flightTween = TweenService:Create(
            tweenValue,
            TweenInfo.new(flightDuration, Enum.EasingStyle.Linear),
            {Value = endCFrame}
        );
        activeTween = flightTween;

        destructConfig:SetAttribute("FlightSpeed", distance/flightDuration);

        flightTween.Completed:Connect(function(state)
            if resolved then return end;
            if state ~= Enum.PlaybackState.Completed then return end;
            if heliHealthComp.IsDead then return end;

            resolve(0);
            modRandomWorldEvents:EndEvent(eventInfo);
        end);
        flightTween:Play();

        task.delay(remaining, function()
            if resolved then return end;
            resolve(0);
            modRandomWorldEvents:EndEvent(eventInfo);
        end);
    end)

    return CutsceneSequence;
end;
