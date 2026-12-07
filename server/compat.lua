Compat = {}

local recentCalls, recentShots, perSource, seenRefs, shotAt = {}, {}, {}, {}, {}
local runningCache = {}

local TYPE_DEPT = {
    leo = 'police', police = 'police', sheriff = 'police', state = 'police',
    ems = 'ems', ambulance = 'ems', medical = 'ems', doctor = 'ems',
    fire = 'fire', firefighter = 'fire',
}

local POLICE_JOBS = { 'XS-PoliceSystem', 'qb-policejob', 'qbx_police', 'qbx_policejob' }

local LINDEN = {
    melee       = { '10-10', 'Fight in progress', { 'police' } },
    officerdown = { '10-99', 'Officer down', { 'police', 'ambulance' } },
    persondown  = { '10-52', 'Person down', { 'police', 'ambulance' } },
    autotheft   = { '10-16', 'Vehicle theft', { 'police' } },
    speeding    = { '10-66', 'Speeding vehicle', { 'police' } },
    shooting    = { '10-13', 'Shots fired', { 'police' } },
    driveby     = { '10-13', 'Drive-by shooting', { 'police' } },
}

function Compat.On(key)
    local c = Config.Compat or {}
    if c.enabled == false then return false end
    return c[key] ~= false
end

local function squash(s) return (tostring(s or ''):lower():gsub('[^%w]', '')) end

function Compat.Running(name)
    local cached = runningCache[name]
    if cached and GetGameTimer() - cached.at < 5000 then return cached.on end
    local on = GetResourceState(name) == 'started'
    if not on then
        local want, me = squash(name), GetCurrentResourceName()
        for i = 0, GetNumResources() - 1 do
            local res = GetResourceByFindIndex(i)
            if res and res ~= me and GetResourceState(res) == 'started' and squash(res):sub(1, #want) == want then on = true break end
        end
    end
    runningCache[name] = { at = GetGameTimer(), on = on }
    return on
end

AddEventHandler('onResourceStart', function() runningCache = {} end)
AddEventHandler('onResourceStop', function() runningCache = {} end)

local function mdtDetects()
    if GetResourceState('XS-MDT') ~= 'started' then return false end
    local major, minor = tostring(GetResourceMetadata('XS-MDT', 'version', 0) or ''):match('^(%d+)%.(%d+)')
    major, minor = tonumber(major) or 0, tonumber(minor) or 0
    return major > 3 or (major == 3 and minor >= 2)
end

local function text(v, max)
    if type(v) == 'number' then v = tostring(v) end
    if type(v) ~= 'string' then return nil end
    v = v:gsub('<[^>]*>', ' '):gsub('%c', ' '):gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')
    if v == '' then return nil end
    return v:sub(1, max)
end

local function lines(list)
    local out = {}
    for _, line in ipairs(list) do
        line = text(line, 200)
        if line then out[#out + 1] = line end
    end
    return table.concat(out, '\n')
end

local function coordsOf(v)
    local t = type(v)
    if t ~= 'table' and t ~= 'vector3' and t ~= 'vector4' then return nil end
    local x, y, z = tonumber(v.x or v[1]), tonumber(v.y or v[2]), tonumber(v.z or v[3]) or 0.0
    if not x or not y or math.abs(x) > 20000 or math.abs(y) > 20000 then return nil end
    return vector3(x + 0.0, y + 0.0, z + 0.0)
end

local function splitCode(s)
    s = text(s, 100)
    if not s then return nil, nil end
    local code, rest = s:match('^(%d[%w%-]*)%s+[%-|]%s+(.+)$')
    if not code then code, rest = s:match('^(%d[%w%-]*):%s*(.+)$') end
    if code then return code, rest end
    if s:match('^%d[%w%-]*$') then return s, nil end
    return nil, s
end

local function departmentsFor(jobs)
    local list = type(jobs) == 'string' and { jobs } or (type(jobs) == 'table' and jobs or {})
    local out, seen = {}, {}
    for _, j in pairs(list) do
        if type(j) == 'string' then
            local dept
            for id, d in pairs(Config.Departments) do
                if d.jobs[j] or d.jobs[j:lower()] then dept = id break end
            end
            dept = dept or TYPE_DEPT[j:lower()]
            if dept and Config.Departments[dept] and not seen[dept] then
                seen[dept] = true
                out[#out + 1] = dept
            end
        end
    end
    if #out == 0 and Config.Departments.police then out[1] = 'police' end
    return out
end

local function isResponder(src)
    local player = Framework.GetPlayer(src)
    local job = player and player.PlayerData and player.PlayerData.job
    if not job then return false end
    for _, d in pairs(Config.Departments) do
        if d.jobs[job.name] then return true end
    end
    return false
end

local function allowed(src)
    if not src then return true end
    local now = os.time()
    local bucket = perSource[src]
    if not bucket or now - bucket.start >= 60 then
        bucket = { start = now, n = 0 }
        perSource[src] = bucket
    end
    bucket.n = bucket.n + 1
    return bucket.n <= ((Config.Compat or {}).perMinute or 8)
end

local function duplicate(title, coords, ref)
    local now = os.time()
    if ref then
        for key, at in pairs(seenRefs) do
            if now - at > 120 then seenRefs[key] = nil end
        end
        if seenRefs[ref] then return true end
        seenRefs[ref] = now
    end
    for i = #recentCalls, 1, -1 do
        local r = recentCalls[i]
        if now - r.t > 10 then
            table.remove(recentCalls, i)
        elseif r.title == title and #(r.coords - coords) < 30.0 then
            return true
        end
    end
    recentCalls[#recentCalls + 1] = { title = title, coords = coords, t = now }
    return false
end

function Compat.Raise(origin, src, a, trustCoords)
    if type(a) ~= 'table' then return nil end
    local coords = coordsOf(a.coords)
    if src then
        local ped = GetPlayerPed(src)
        if not ped or ped == 0 then return nil end
        local here = GetEntityCoords(ped)
        if not coords or (not trustCoords and #(coords - here) > 200.0) then coords = here end
    end
    if not coords then return nil end
    local title = text(a.title, 80) or text(a.code, 16) or 'Dispatch Call'
    if duplicate(title, coords, a.ref and tostring(a.ref)) then return nil end
    if not allowed(src) then return nil end
    local id = XSDispatchCore.createCall({
        type = 'custom', code = text(a.code, 16) or '10-90', title = title,
        description = text(a.description, 480) or title,
        priority = math.max(1, math.min(3, math.floor(tonumber(a.priority) or 2))),
        departments = departmentsFor(a.jobs), coords = coords,
        street = text(a.street, 100), caller = text(a.caller, 60) or 'Anonymous',
        sprite = tonumber(a.sprite), color = tonumber(a.color), origin = origin,
    }, nil)
    return id
end

local function sourceOf()
    local s = tonumber(source)
    if s and s > 0 then return s end
    return nil
end

local function listen(event, key, resource, fn)
    RegisterNetEvent(event, function(...)
        if not Compat.On(key) or Compat.Running(resource) then return end
        local src = sourceOf()
        local ok, err = pcall(fn, src, ...)
        if not ok then print(('^3[XS-Dispatch]^0 could not read a %s alert (%s).'):format(resource, tostring(err))) end
    end)
end

local function answer(resource, key, name, fn)
    AddEventHandler(('__cfx_export_%s_%s'):format(resource, name), function(setCB)
        if Compat.On(key) and not Compat.Running(resource) then setCB(fn) end
    end)
end

local function fromPs(src, d)
    if type(d) ~= 'table' then return end
    local extra = {
        d.information or false,
        d.name and ('Caller: ' .. tostring(d.name) .. (d.number and (' (' .. tostring(d.number) .. ')') or '')) or false,
        d.vehicle and ('Vehicle: ' .. tostring(d.vehicle) .. (d.plate and (' · ' .. tostring(d.plate)) or '') .. (type(d.color) == 'string' and (' · ' .. d.color) or '')) or false,
        d.weapon and ('Weapon: ' .. tostring(d.weapon)) or false,
        d.gender and ('Suspect: ' .. tostring(d.gender)) or false,
        d.camId and ('Camera: ' .. tostring(d.camId)) or false,
    }
    local details = lines(extra)
    local alert = type(d.alert) == 'table' and d.alert or {}
    Compat.Raise('ps-dispatch', src, {
        code = d.code, title = d.message, description = details ~= '' and details or d.message,
        priority = (tonumber(d.priority) or 2) <= 1 and 1 or 2, jobs = d.jobs or { 'leo' },
        coords = d.coords, street = d.street, caller = d.name, sprite = alert.sprite, color = alert.color,
    })
end

listen('ps-dispatch:server:notify', 'ps', 'ps-dispatch', fromPs)
answer('ps-dispatch', 'ps', 'SendTargetedAlert', function(_, data) fromPs(nil, data) return true end)

listen('qs-dispatch:server:CreateDispatchCall', 'qs', 'qs-dispatch', function(src, d)
    if type(d) ~= 'table' then return end
    local callCode = type(d.callCode) == 'table' and d.callCode or {}
    local blip = type(d.blip) == 'table' and d.blip or {}
    local extra = { d.message or false }
    for _, row in ipairs(type(d.otherData) == 'table' and d.otherData or {}) do
        if type(row) == 'table' then extra[#extra + 1] = row.text or false end
    end
    local code = splitCode(callCode.code) or splitCode(callCode.snippet)
    Compat.Raise('qs-dispatch', src, {
        code = code, title = blip.text or callCode.snippet or callCode.code, description = lines(extra),
        priority = d.flashes == true and 1 or 2, jobs = d.job, coords = d.callLocation,
        sprite = blip.sprite, color = blip.colour,
    })
end)

local function fromCd(src, d, relayed)
    if type(d) ~= 'table' then return end
    local code, title = splitCode(d.title)
    local blip = type(d.blip) == 'table' and d.blip or {}
    Compat.Raise('cd_dispatch', src, {
        code = code, title = title or blip.text, description = d.message,
        priority = (tonumber(d.flash) == 1 or tonumber(d.sound) == 3) and 1 or 2,
        jobs = d.job_table, coords = d.coords, ref = d.unique_id and ('cd:' .. tostring(d.unique_id)) or nil,
        sprite = blip.sprite, color = blip.colour,
    }, relayed)
end

listen('cd_dispatch:AddNotification', 'cd', 'cd_dispatch', function(src, d) fromCd(src, d, false) end)

RegisterNetEvent('XS-Dispatch:server:cdRelay', function(d)
    local src = sourceOf()
    if not src or not Compat.On('cd') or Compat.Running('cd_dispatch') or not isResponder(src) then return end
    fromCd(src, d, true)
end)

local function coreExtra(extraInfo)
    local out = {}
    for _, row in ipairs(type(extraInfo) == 'table' and extraInfo or {}) do
        if type(row) == 'table' then out[#out + 1] = row.info or false end
    end
    return lines(out)
end

local function fromCoreCall(src, code, title, extraInfo, coords, job, _, sprite, color, priority)
    Compat.Raise('core_dispatch', src, {
        code = code, title = title, description = coreExtra(extraInfo), jobs = job, coords = coords,
        sprite = sprite, color = color, priority = priority and 1 or 2,
    })
end

listen('core_dispatch:addCall', 'core', 'core_dispatch', fromCoreCall)
listen('core_dispatch:addMessage', 'core', 'core_dispatch', function(src, message, coords, job, _, sprite, color, priority)
    Compat.Raise('core_dispatch', src, { title = message, description = message, jobs = job, coords = coords, sprite = sprite, color = color, priority = priority and 1 or 2 })
end)
answer('core_dispatch', 'core', 'sendAlert', function(d)
    if type(d) ~= 'table' then return false end
    Compat.Raise('core_dispatch', nil, {
        code = d.code, title = d.message, description = coreExtra(d.extraInfo), jobs = d.job, coords = d.coords,
        sprite = d.blip, color = d.color, priority = d.priority and 1 or 2,
    })
    return true
end)
answer('core_dispatch', 'core', 'addCall', function(...) fromCoreCall(nil, ...) return true end)

listen('rcore_dispatch:server:sendAlert', 'rcore', 'rcore_dispatch', function(src, d)
    if type(d) ~= 'table' then return end
    local blip = type(d.blip) == 'table' and d.blip or {}
    local code, title = splitCode(d.code)
    local pr = ({ high = 1, medium = 2, low = 3 })[tostring(d.default_priority or ''):lower()] or 2
    Compat.Raise('rcore_dispatch', src, {
        code = code, title = title or blip.text or d.code, description = d.text, priority = pr,
        jobs = d.job, coords = d.coords, sprite = blip.sprite, color = blip.colour,
    })
end)

listen('wf-alerts:svNotify', 'linden', 'linden_outlawalert', function(src, d)
    if type(d) ~= 'table' then return end
    local known = LINDEN[d.dispatchCode]
    if known then
        local details = lines({ d.info or false, d.info2 or false })
        Compat.Raise('linden_outlawalert', src, {
            code = known[1], title = known[2], description = details ~= '' and details or known[2],
            priority = d.dispatchCode == 'officerdown' and 1 or 2, jobs = known[3], coords = d.coords, caller = d.caller,
        })
        return
    end
    local custom = type(d.dispatchData) == 'table' and d.dispatchData or nil
    if not custom then return end
    Compat.Raise('linden_outlawalert', src, {
        code = custom.displayCode, title = custom.description,
        description = lines({ d.info or custom.info or false, d.info2 or custom.info2 or false }),
        priority = tonumber(custom.isImportant) == 1 and 1 or 2, jobs = custom.recipientList, coords = d.coords,
        caller = d.caller, sprite = custom.blipSprite, color = custom.blipColour,
    })
end)

listen('wf-alerts:svNotify911', 'linden', 'linden_outlawalert', function(src, message, caller, coords)
    Compat.Raise('linden_outlawalert', src, {
        code = '911', title = 'Emergency call', description = message, priority = 2,
        jobs = { 'police', 'ambulance' }, coords = coords, caller = caller,
    })
end)

RegisterNetEvent('police:server:policeAlert', function(message, camId, playerSource)
    if not Compat.On('policeAlert') then return end
    for _, name in ipairs(POLICE_JOBS) do
        if GetResourceState(name) == 'started' then return end
    end
    local src = sourceOf() or tonumber(playerSource)
    if not src or not GetPlayerName(src) then return end
    local cam = tonumber(camId)
    Compat.Raise('qb-policejob', src, {
        code = '10-90', title = text(message, 80) or 'Police alert',
        description = cam and ('Camera ' .. cam) or message, priority = 2, jobs = { 'police' },
    })
end)

RegisterNetEvent('XS-Dispatch:server:shotsFired', function(coords, street)
    local src = sourceOf()
    local detection = Config.Detection or {}
    if not src or detection.shots == false or mdtDetects() then return end
    local now = os.time()
    if (shotAt[src] or 0) > now then return end
    shotAt[src] = now + (tonumber(detection.shotCooldown) or 15)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return end
    local here = GetEntityCoords(ped)
    local c = coordsOf(coords)
    if not c or #(c - here) > 100.0 then c = here end
    for i = #recentShots, 1, -1 do
        local r = recentShots[i]
        if now - r.t > 60 then
            table.remove(recentShots, i)
        elseif #(r.coords - c) < 75.0 then
            return
        end
    end
    recentShots[#recentShots + 1] = { coords = c, t = now }
    XSDispatchCore.createCall({
        type = 'shots_fired', title = 'Shots Fired', description = 'Shots fired reported in the area.',
        street = text(street, 100), coords = c, caller = 'Anonymous', anonymous = true,
    }, nil)
end)

AddEventHandler('playerDropped', function()
    local src = tonumber(source)
    if src then perSource[src], shotAt[src] = nil, nil end
end)
