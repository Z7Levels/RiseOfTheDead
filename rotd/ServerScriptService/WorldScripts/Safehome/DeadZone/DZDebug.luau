local RunService = game:GetService("RunService");

local DeadZoneDebug = {};
local DeadZone = nil;

--== Noise map visualization
local MAP_Y = 100;
local MAP_FOLDER_NAME = "DeadZoneNoiseMap";
local MAP_YIELD_INTERVAL = 256;
local MAP_REFRESH_INTERVAL = 1;
local DEFAULT_SAMPLES_PER_CHUNK = 4;

local GREY = Color3.fromRGB(128, 128, 128);
local GREEN = Color3.fromRGB(0, 255, 0);
local BLUE = Color3.fromRGB(0, 128, 255);

local mapFolder: Folder? = nil;
local mapParts: { [string]: Part } = {};
local chunkModels: { [string]: Model } = {};
local mapVersion: number? = nil;
local drawing = false;

local function getOrCreateMapFolder(): Folder
    local existing = workspace.CurrentCamera:FindFirstChild(MAP_FOLDER_NAME);
    if existing and existing:IsA("Folder") then
        return existing;
    end

    local folder = Instance.new("Folder");
    folder.Name = MAP_FOLDER_NAME;
    folder.Parent = workspace.CurrentCamera;
    return folder;
end

local function sampleKey(sx: number, sz: number): string
    return `{sx}:{sz}`;
end

local function getOrCreateChunkModel(folder: Folder, cx: number, cz: number): Model
    local key = DeadZone.chunkKey(cx, cz);
    local existing = chunkModels[key];
    if existing ~= nil and existing.Parent ~= nil then
        return existing;
    end

    local model = Instance.new("Model");
    model.Name = `Chunk_{key}`;
    model.Parent = folder;
    chunkModels[key] = model;
    return model;
end

local function sampleToChunkCoord(sample: number, samplesPerChunk: number): number
    return math.floor((sample + samplesPerChunk / 2) / samplesPerChunk);
end

local function isSampleOverSafehomeChunk(sx: number, sz: number, samplesPerChunk: number): boolean
    local cx = sampleToChunkCoord(sx, samplesPerChunk);
    local cz = sampleToChunkCoord(sz, samplesPerChunk);
    for _, chunkVec in ipairs(DeadZone.SAFEHOME_CHUNKS) do
        if chunkVec.X == cx and chunkVec.Y == cz then
            return true;
        end
    end
    return false;
end

local function collectSampleTiles(samplesPerChunk: number): { [string]: Vector2 }
    local result: { [string]: Vector2 } = {};

    local function addChunk(cx: number, cz: number)
        if cx == nil or cz == nil then
            return;
        end

        local baseX = cx * samplesPerChunk - samplesPerChunk / 2;
        local baseZ = cz * samplesPerChunk - samplesPerChunk / 2;
        for ox = 0, samplesPerChunk - 1 do
            for oz = 0, samplesPerChunk - 1 do
                local sx = baseX + ox;
                local sz = baseZ + oz;
                result[sampleKey(sx, sz)] = Vector2.new(sx, sz);
            end
        end
    end

    for _, chunkVec in ipairs(DeadZone.SAFEHOME_CHUNKS) do
        addChunk(chunkVec.X, chunkVec.Y);
    end

    for _, coord in pairs(DeadZone.chunkCoords) do
        if coord ~= nil then
            addChunk(coord.X, coord.Y);
        end
    end

    return result;
end

local function isMapUpToDate(desired: { [string]: Vector2 }): boolean
    for key, part in pairs(mapParts) do
        if desired[key] == nil or part.Parent == nil then
            return false;
        end
    end
    for key in pairs(desired) do
        if mapParts[key] == nil then
            return false;
        end
    end
    return true;
end

function DeadZoneDebug.onRequire(deadZone)
    DeadZone = deadZone;

    if not RunService:IsStudio() then
        return;
    end

    task.defer(function()
        DeadZoneDebug.drawNoiseMap();
    end);

    task.spawn(function()
        while true do
            task.wait(MAP_REFRESH_INTERVAL);
            DeadZoneDebug.drawNoiseMap();
        end
    end);
end

function DeadZoneDebug.drawNoiseMap()
    if not RunService:IsStudio() then
        return;
    end
    if DeadZone == nil then
        return;
    end
    if drawing then
        return;
    end
    drawing = true;

    local samplesPerChunk = DeadZone.SAMPLES_PER_CHUNK or DEFAULT_SAMPLES_PER_CHUNK;
    local tileSize = DeadZone.CHUNK_SIZE / samplesPerChunk;
    local structureThreshold = DeadZone.STRUCTURE_ZONE_THRESHOLD or 0.55;
    local version = DeadZone.SafehomeChunksVersion;
    local desired = collectSampleTiles(samplesPerChunk);

    if version == mapVersion and isMapUpToDate(desired) then
        drawing = false;
        return;
    end

    local folder = getOrCreateMapFolder();
    if mapFolder ~= folder then
        table.clear(mapParts);
        table.clear(chunkModels);
        mapFolder = folder;
        if #folder:GetChildren() > 0 then
            folder:ClearAllChildren();
        end
    end

    for key, part in pairs(mapParts) do
        if desired[key] == nil then
            part:Destroy();
            mapParts[key] = nil;
        end
    end

    local created = 0;
    for key, sample in pairs(desired) do
        local sx, sz = sample.X, sample.Y;
        local part = mapParts[key];
        if part == nil or part.Parent == nil then
            local cx = sampleToChunkCoord(sx, samplesPerChunk);
            local cz = sampleToChunkCoord(sz, samplesPerChunk);
            local chunkModel = getOrCreateChunkModel(folder, cx, cz);

            part = Instance.new("Part");
            part.Name = `Noise_{sx}_{sz}`;
            part.Anchored = true;
            part.CanCollide = false;
            part.CanQuery = false;
            part.CanTouch = false;
            part.Size = Vector3.new(tileSize, 1, tileSize);
            part.Position = Vector3.new(
                DeadZone.ORIGIN.X + sx * tileSize + tileSize / 2,
                MAP_Y,
                DeadZone.ORIGIN.Z + sz * tileSize + tileSize / 2
            );
            part.Material = Enum.Material.SmoothPlastic;
            part.TopSurface = Enum.SurfaceType.Smooth;
            part.BottomSurface = Enum.SurfaceType.Smooth;
            part.Parent = chunkModel;
            mapParts[key] = part;
        end

        local heightValue = DeadZone.getHeightValueAt(sx, sz);
        local structureZone = DeadZone.getStructuresZoneAt(sx, sz);
        part.Transparency = heightValue;
        part.Color = if isSampleOverSafehomeChunk(sx, sz, samplesPerChunk)
            then BLUE
            elseif structureZone >= structureThreshold then GREEN
            else GREY;

        created += 1;
        if created % MAP_YIELD_INTERVAL == 0 then
            task.wait();
        end
    end

    for key, model in pairs(chunkModels) do
        if model.Parent == nil or #model:GetChildren() == 0 then
            model:Destroy();
            chunkModels[key] = nil;
        end
    end

    mapVersion = version;
    drawing = false;
end

return DeadZoneDebug;
