local Debugger = require(game.ReplicatedStorage.Library.Debugger).new(script);
--==
local RunService = game:GetService("RunService");

local modAudio = shared.require(game.ReplicatedStorage.Library.Audio);
local modExplosionHandler = shared.require(game.ReplicatedStorage.Library.ExplosionHandler);
local modRaycastUtil = shared.require(game.ReplicatedStorage.Library.Util.RaycastUtil);
local DamageData = shared.require(game.ReplicatedStorage.Data.DamageData);

local destructiblePackage = {
    Name = "Helicopter";
    DebrisName = "Helicopter";
    DisableDestroy = true;
};
--==

function destructiblePackage.BindNew(destructible: DestructibleInstance)
    local properties = destructible.Properties;
    local healthComp: HealthComp = destructible.HealthComp;

    healthComp:SetMaxHealth(500000);
    healthComp:Reset();

    local function setHpFire()
        if properties.HpFire then return end;
        properties.HpFire = true;

        local model = destructible.Model;

        local fire = Instance.new("Fire");
        fire.Heat = 15;
        fire.Size = 10;
        fire.Parent = model.PrimaryPart;

        if properties.PanicAlarmSnd then
            properties.PanicAlarmSnd.PlaybackSpeed = 1;
        end
    end

    local function setHpPanic()
        if properties.HpPanic then return end;
        properties.HpPanic = true;

        local model = destructible.Model;

        local snd = modAudio.Play("PanicAlarm", model.PrimaryPart);
        snd.PlaybackSpeed = 0.8;
        properties.PanicAlarmSnd = snd;
    end

    local function setHpSmoke()
        if properties.HpSmoke then return end;
        properties.HpSmoke = true;

        local model = destructible.Model;
        
        local smoke = Instance.new("Smoke");
        smoke.Color = Color3.fromRGB(0, 0, 0);
        smoke.Size = 5;
        smoke.RiseVelocity = 10;
        smoke.Opacity = 1;
        smoke.Parent = model.PrimaryPart;
    end

    healthComp.OnIsDeadChanged:Connect(function(isDead)
        if not isDead then return end;

        setHpFire();
        setHpPanic();
        setHpSmoke();
    end)

    healthComp.OnHealthChanged:Connect(function(curHealth, oldHealth)
        local model = destructible.Model;
        local hpRatio = curHealth/healthComp.MaxHealth;

        Debugger:StudioLog(`Heli hpRatio {curHealth}/{healthComp.MaxHealth} = {hpRatio}`);
        if hpRatio <= 0.15 then
            setHpFire();

            task.spawn(function()
                if properties.HpBurnOut then return end;
                properties.HpBurnOut = true;

                while task.wait(1) do
                    if healthComp.IsDead then return end;
                    if not workspace:IsAncestorOf(model) then return end;

                    local dmg = healthComp.MaxHealth*0.01;
                    healthComp:TakeDamage(DamageData.new{
                        Damage = dmg;
                        DamageType = "IgnoreArmor";
                    });
                end
            end)

        elseif hpRatio <= 0.30 then
            setHpPanic();

        elseif hpRatio <= 0.45 then
            setHpSmoke();

        end
    end)

end


local BURNT_TEXTURE = game.ReplicatedStorage.Prefabs.Textures:WaitForChild("Burnt");
function destructiblePackage.BindDestroy(destructible: DestructibleInstance, damageData, players)
    Debugger:Warn("Helicopter destroy");

    local model = destructible.Model;
    local heliRoot = model.PrimaryPart;
    
    local flightSpeed = destructible.Config:GetAttribute("FlightSpeed") or 10;

    local function startCrashSpiral(startPosition: Vector3, targetPosition: Vector3, onImpact: (Vector3) -> ())
        local offset = Vector3.new(startPosition.X - targetPosition.X, 0, startPosition.Z - targetPosition.Z);
        local startRadius = offset.Magnitude;
        local startAngle = math.atan2(offset.Z, offset.X);
        local totalAngle = math.rad(360);

        local spiralSpeedFactor = math.sqrt(totalAngle*totalAngle + 1);
        local initialProgressSpeed = math.max(flightSpeed, 0.1) / math.max(startRadius * spiralSpeedFactor, 1e-3);
        local CRASH_DURATION = 3;
        local accelFactor = 1.8 / (initialProgressSpeed * CRASH_DURATION) - 1;
        local progressAcceleration = (accelFactor - 1) * initialProgressSpeed / CRASH_DURATION;

        local progressValue = Instance.new("NumberValue");
        progressValue.Name = "CrashProgress";
        progressValue.Value = 0;
        progressValue.Parent = heliRoot;

        local spinYaw, spinLasped = 0, nil;
        local function getSpiralCFrame(progress: number): CFrame
            local radius = startRadius * (1 - progress);
            local angle = startAngle + totalAngle * progress;
            local x = targetPosition.X + math.cos(angle) * radius;
            local z = targetPosition.Z + math.sin(angle) * radius;
            local y = startPosition.Y + (targetPosition.Y - startPosition.Y) * (progress * progress);
            local position = Vector3.new(x, y, z);

            local nextProgress = math.min(progress + 0.01, 1);
            local nextRadius = startRadius * (1 - nextProgress);
            local nextAngle = startAngle + totalAngle * nextProgress;
            local nextX = targetPosition.X + math.cos(nextAngle) * nextRadius;
            local nextZ = targetPosition.Z + math.sin(nextAngle) * nextRadius;
            local nextY = startPosition.Y + (targetPosition.Y - startPosition.Y) * (nextProgress * nextProgress);
            local nextPosition = Vector3.new(nextX, nextY, nextZ);

            local direction = nextPosition - position;
            local flatDirection = Vector3.new(direction.X, 0, direction.Z);
            local yaw = 0;
            if flatDirection.Magnitude > 1e-3 then
                flatDirection = flatDirection.Unit;
                yaw = math.atan2(-flatDirection.Z, flatDirection.X);
            end
            local pitch = math.atan2(direction.Y, math.max(flatDirection.Magnitude, 1e-3));
            local roll = math.rad(25) * progress;

            if spinLasped then  
                spinYaw += (tick()-spinLasped) *progress
            end;
            spinLasped = tick();

            return CFrame.new(position) * CFrame.Angles(0, yaw + spinYaw, 0) * CFrame.Angles(0, 0, pitch) * CFrame.Angles(roll, 0, 0);
        end

        local heartbeatConnection: RBXScriptConnection? = nil;
        local crashStartTime = os.clock();
        local impactFired = false;

        local function cleanup()
            if heartbeatConnection then
                heartbeatConnection:Disconnect();
                heartbeatConnection = nil;
            end
            if progressValue and progressValue.Parent then
                progressValue:Destroy();
            end
        end

        heartbeatConnection = RunService.Heartbeat:Connect(function()
            if not workspace:IsAncestorOf(model) then
                cleanup();
                return;
            end

            local elapsed = os.clock() - crashStartTime;
            local progress = initialProgressSpeed * elapsed + 0.5 * progressAcceleration * elapsed * elapsed;
            if progress >= 0.9 then
                progress = 0.9;
                progressValue.Value = progress;
                model:PivotTo(getSpiralCFrame(progress));

                if not impactFired then
                    impactFired = true;
                    local impactPosition = getSpiralCFrame(1).Position;
                    cleanup();
                    onImpact(impactPosition);
                end
                return;
            end

            progressValue.Value = progress;
            model:PivotTo(getSpiralCFrame(progress));
        end);
    end

    local destroyPosition = model:GetPivot().Position;
    local groundHit = modRaycastUtil.getGround(destroyPosition, 256);
    local targetPosition = groundHit and groundHit.Position or destroyPosition;

    local nearestPlayerClasses = shared.modPlayers.PositionsOctree:KNearestNeighborsSearch(destroyPosition, 1, 1024);
    local nearestPlayerClass: PlayerClass? = nearestPlayerClasses[1];
    if nearestPlayerClass then
        targetPosition = nearestPlayerClass:GetCFrame().Position;
    end

    local debrisParts, motorJoints = {}, {};
    for _, child in pairs(model:GetDescendants()) do
        if child:IsA("Seat") then
            child:Destroy();

            
        elseif child:IsA("BasePart") then 
            if child.Transparency == 1 then
                if child.Name ~= "Root" then
                    child:Destroy();
                end

            else
                child.CollisionGroup = "Debris";
                table.insert(debrisParts, child);

                for a=1, 6 do
                    if math.random(1, 2) ~= 1 then continue end;
                    local newBurntTexture: Texture = BURNT_TEXTURE:Clone();
                    newBurntTexture.Face = Enum.NormalId:FromValue(math.random(0, 5)) :: Enum.NormalId;
                    newBurntTexture.Parent = child;
                end

            end

        elseif child:IsA("Motor6D") then
            table.insert(motorJoints, child);

        end
        
    end
    startCrashSpiral(destroyPosition, targetPosition, function(impactPosition)
        modAudio.Play("VechicleExplosion", targetPosition);
        modAudio.Play("Explosion4", targetPosition);

        local ex = Instance.new("Explosion");
        ex.DestroyJointRadiusPercent = 0;
        ex.BlastRadius = 32;
        ex.BlastPressure = 0;
        ex.Position = targetPosition;
        ex.Parent = workspace;
        Debugger.Expire(ex, 1);
        
        game.Debris:AddItem(model.PrimaryPart, 0);
        for _, motor in pairs(motorJoints) do
            if math.random(1, 3) == 1 then 
                motor:Destroy();
            end
        end
        for _, debrisPart in pairs(debrisParts) do
            if not debrisPart:IsDescendantOf(workspace) then continue end;
            debrisPart.Anchored = false;

            local dir = debrisPart.Position - targetPosition;
            if dir.Magnitude < 1e-3 then
                dir = Vector3.new(math.random(-1, 1), 1, math.random(-1, 1));
            end
            dir = (dir.Unit + Vector3.new(0, 0.5, 0)).Unit;

            debrisPart:ApplyImpulse(dir * debrisPart.AssemblyMass * 100);
            debrisPart:ApplyAngularImpulse(Vector3.new(math.random(), math.random(), math.random()) * debrisPart.AssemblyMass * 10);
        end

        destructible.Config:SetAttribute("CrashImpactPosition", impactPosition);
        
        local hitLayers = modExplosionHandler:Cast(targetPosition, {
            Radius = 32;
        });

        modExplosionHandler:Process(targetPosition, hitLayers, {
            ExplosionStun = 2;

            DamageOrigin = targetPosition;
            OnPartHit = modExplosionHandler.GenericOnPartHit;

            BindDamageDataNew = function(dmgData: DamageData)
                local damageTo: EntityClass = dmgData.DamageTo :: EntityClass;

                if damageTo.ClassName == "NpcClass" then
                    local npcClass: NpcClass = damageTo :: NpcClass;
                    local isBasicEnemy = npcClass.Properties.BasicEnemy == true;
                    dmgData.Damage = npcClass.HealthComp.MaxHealth * (isBasicEnemy and 1 or math.random(10, 20)/100);

                elseif damageTo.ClassName == "Destructible" then
                    local destructible: DestructibleInstance = damageTo :: DestructibleInstance;
                    dmgData.Damage = math.floor(destructible.HealthComp.MaxHealth * 0.334);

                elseif damageTo.ClassName == "PlayerClass" then
                    dmgData.Damage = 90;

                end
            end;
        });

    end);
end

return destructiblePackage;