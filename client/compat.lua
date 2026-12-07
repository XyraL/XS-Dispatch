local runningCache = {}

local function on(key)
    local c = Config.Compat or {}
    if c.enabled == false then return false end
    return c[key] ~= false
end

local function squash(s) return (tostring(s or ''):lower():gsub('[^%w]', '')) end

local function running(name)
    local cached = runningCache[name]
    if cached and GetGameTimer() - cached.at < 5000 then return cached.on end
    local result = GetResourceState(name) == 'started'
    if not result then
        local want, me = squash(name), GetCurrentResourceName()
        for i = 0, GetNumResources() - 1 do
            local res = GetResourceByFindIndex(i)
            if res and res ~= me and GetResourceState(res) == 'started' and squash(res):sub(1, #want) == want then result = true break end
        end
    end
    runningCache[name] = { at = GetGameTimer(), on = result }
    return result
end

local mdtCheck = { at = -10000, on = false }

local function mdtDetects()
    if GetGameTimer() - mdtCheck.at < 2000 then return mdtCheck.on end
    local on = false
    if GetResourceState('XS-MDT') == 'started' then
        local major, minor = tostring(GetResourceMetadata('XS-MDT', 'version', 0) or ''):match('^(%d+)%.(%d+)')
        major, minor = tonumber(major) or 0, tonumber(minor) or 0
        on = major > 3 or (major == 3 and minor >= 2)
    end
    mdtCheck.at, mdtCheck.on = GetGameTimer(), on
    return on
end

local function streetAt(c)
    local a, b = GetStreetNameAtCoord(c.x, c.y, c.z)
    local first = GetStreetNameFromHashKey(a)
    local second = b and b ~= 0 and GetStreetNameFromHashKey(b) or nil
    if second and second ~= '' then return first .. ' / ' .. second end
    return first
end

local function playerData() return Framework.GetPlayerData() or {} end

local function gender()
    local info = playerData().charinfo or {}
    local g = tostring(info.gender or ''):lower()
    return (g == '1' or g == 'f' or g == 'female') and 'Female' or 'Male'
end

local function vehicleInfo(vehicle)
    if type(vehicle) ~= 'number' or vehicle == 0 or not DoesEntityExist(vehicle) then
        vehicle = GetVehiclePedIsIn(PlayerPedId(), true)
    end
    if not vehicle or vehicle == 0 then return {} end
    local model = GetDisplayNameFromVehicleModel(GetEntityModel(vehicle))
    local label = GetLabelText(model)
    if not label or label == 'NULL' then label = model end
    return { vehicle = label, plate = GetVehicleNumberPlateText(vehicle) }
end

local function send(data)
    local c = data.coords
    if type(c) ~= 'table' and type(c) ~= 'vector3' and type(c) ~= 'vector4' then c = GetEntityCoords(PlayerPedId()) end
    data.coords = { x = c.x + 0.0, y = c.y + 0.0, z = (c.z or 0.0) + 0.0 }
    data.street = data.street or streetAt(data.coords)
    TriggerServerEvent('ps-dispatch:server:notify', data)
end

local NAMED = {
    VehicleTheft = { 'Vehicle theft', '10-35', 2, { 'leo' }, 'vehicle' },
    Shooting = { 'Shots fired', '10-11', 2, { 'leo' } },
    Hunting = { 'Hunting reported', '10-13', 2, { 'leo' } },
    VehicleShooting = { 'Shots fired from a vehicle', '10-60', 2, { 'leo' }, 'vehicle' },
    SpeedingVehicle = { 'Speeding vehicle', '10-11', 2, { 'leo' }, 'vehicle' },
    Fight = { 'Fight in progress', '10-10', 2, { 'leo' } },
    PrisonBreak = { 'Prison break', '10-90', 2, { 'leo' } },
    StoreRobbery = { 'Store robbery', '10-90', 2, { 'leo' }, 'camera' },
    FleecaBankRobbery = { 'Fleeca bank robbery', '10-90', 2, { 'leo' }, 'camera' },
    PaletoBankRobbery = { 'Paleto bank robbery', '10-90', 2, { 'leo' }, 'camera' },
    PacificBankRobbery = { 'Pacific Standard robbery', '10-90', 2, { 'leo' }, 'camera' },
    VangelicoRobbery = { 'Vangelico robbery', '10-90', 2, { 'leo' }, 'camera' },
    HouseRobbery = { 'House robbery', '10-90', 2, { 'leo' } },
    YachtHeist = { 'Yacht heist', '10-65', 2, { 'leo' } },
    DrugSale = { 'Suspicious hand-off', '10-13', 2, { 'leo' } },
    SuspiciousActivity = { 'Suspicious activity', '10-66', 2, { 'leo' } },
    CarJacking = { 'Carjacking', '10-35', 2, { 'leo' }, 'vehicle' },
    InjuriedPerson = { 'Injured person', '10-69', 1, { 'ems' } },
    DeceasedPerson = { 'Person down', '10-69', 1, { 'ems' } },
    OfficerDown = { 'Officer down', '10-99', 1, { 'ems', 'leo' }, 'officer' },
    OfficerBackup = { 'Officer needs backup', '10-32', 1, { 'ems', 'leo' }, 'officer' },
    PlateBackup = { 'Backup requested', '10-32', 2, { 'ems', 'leo' }, 'officer' },
    OfficerInDistress = { 'Officer in distress', '10-99', 1, { 'ems', 'leo' }, 'officer' },
    EmsDown = { 'EMS down', '10-99', 1, { 'ems', 'leo' }, 'officer' },
    Explosion = { 'Explosion', '10-80', 2, { 'leo' } },
    ArtGalleryRobbery = { 'Art gallery robbery', '10-90', 2, { 'leo' } },
    HumaneRobbery = { 'Humane Labs robbery', '10-90', 2, { 'leo' } },
    TrainRobbery = { 'Train robbery', '10-90', 2, { 'leo' } },
    VanRobbery = { 'Van robbery', '10-90', 2, { 'leo' } },
    UndergroundRobbery = { 'Underground robbery', '10-90', 2, { 'leo' } },
    DrugBoatRobbery = { 'Drug boat robbery', '10-65', 2, { 'leo' } },
    UnionRobbery = { 'Union Depository robbery', '10-90', 2, { 'leo' } },
    CarBoosting = { 'Car boosting', '10-50', 2, { 'leo' }, 'vehicle' },
    SignRobbery = { 'Sign theft', '10-10', 2, { 'leo' } },
    BobcatSecurityHeist = { 'Bobcat Security heist', '10-90', 2, { 'leo' } },
}

local function named(name, def)
    return function(arg)
        local data = { message = def[1], codeName = name:lower(), code = def[2], priority = def[3], jobs = def[4], gender = gender() }
        if def[5] == 'vehicle' then
            for k, v in pairs(vehicleInfo(arg)) do data[k] = v end
        elseif def[5] == 'camera' then
            data.camId = tonumber(arg)
        elseif def[5] == 'officer' then
            local pd = playerData()
            local info = pd.charinfo or {}
            data.name = ((info.firstname or '') .. ' ' .. (info.lastname or '')):gsub('^%s*(.-)%s*$', '%1')
            data.callsign = pd.metadata and pd.metadata.callsign or nil
        end
        send(data)
    end
end

for name, def in pairs(NAMED) do
    local fn = named(name, def)
    AddEventHandler(('__cfx_export_ps-dispatch_%s'):format(name), function(setCB)
        if on('ps') and not running('ps-dispatch') then setCB(fn) end
    end)
end

AddEventHandler('__cfx_export_ps-dispatch_CustomAlert', function(setCB)
    if not on('ps') or running('ps-dispatch') then return end
    setCB(function(d)
        d = type(d) == 'table' and d or {}
        send({
            message = d.message, codeName = d.dispatchCode, code = d.code or '10-80', priority = d.priority or 2,
            jobs = d.jobs or { 'leo' }, coords = d.coords, street = d.street, information = d.information,
            name = d.name, vehicle = d.model, plate = d.plate, color = d.firstColor, weapon = d.weapon,
            camId = d.camId, gender = d.gender and gender() or nil,
            alert = { sprite = d.sprite, color = d.color },
        })
    end)
end)

RegisterNetEvent('cd_dispatch:AddNotification', function(d)
    if type(d) ~= 'table' or not on('cd') or running('cd_dispatch') then return end
    local jobs = d.job_table
    if type(jobs) == 'table' and #jobs > 0 then
        local job = playerData().job
        local mine = false
        for _, j in ipairs(jobs) do
            if job and j == job.name then mine = true break end
        end
        if not mine then return end
    end
    TriggerServerEvent('XS-Dispatch:server:cdRelay', d)
end)

local QUIET = {
    [GetHashKey('WEAPON_STUNGUN')] = true, [GetHashKey('WEAPON_STUNGUN_MP')] = true,
    [GetHashKey('WEAPON_FLARE')] = true, [GetHashKey('WEAPON_FLAREGUN')] = true,
    [GetHashKey('WEAPON_SNOWBALL')] = true, [GetHashKey('WEAPON_BALL')] = true,
    [GetHashKey('WEAPON_FIREEXTINGUISHER')] = true, [GetHashKey('WEAPON_PETROLCAN')] = true,
}

local muted = false

exports('SetPlayerMuted', function(state) muted = state == true end)
AddEventHandler('XS-Arena:client:matchStateChanged', function(inMatch) muted = inMatch == true end)

local function onDutyResponder()
    local job = playerData().job
    if not job or (Config.OnDutyOnly and not job.onduty) then return false end
    for _, d in pairs(Config.Departments) do
        if d.jobs[job.name] then return true end
    end
    return false
end

CreateThread(function()
    local lastShot, idle = -60000, true
    while true do
        Wait(idle and 750 or 0)
        local detection = Config.Detection or {}
        local ped = PlayerPedId()
        idle = detection.shots == false or not IsPedArmed(ped, 4) or mdtDetects()
        if not idle and IsPedShooting(ped) and GetGameTimer() - lastShot > (tonumber(detection.shotCooldown) or 15) * 1000 then
            if not muted and not QUIET[GetSelectedPedWeapon(ped)] and not IsPedCurrentWeaponSilenced(ped) and not onDutyResponder() then
                lastShot = GetGameTimer()
                local c = GetEntityCoords(ped)
                TriggerServerEvent('XS-Dispatch:server:shotsFired', { x = c.x, y = c.y, z = c.z }, streetAt(c))
            end
        end
    end
end)
