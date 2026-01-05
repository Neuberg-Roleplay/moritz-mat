local Vehicles
local Customs = {}

-- Wer darf MAT benutzen
local allowedGroups = {
    admin = true,
    superadmin = true,
    dev = true
}

local function CanUseMAT(source)
    local xPlayer = ESX.GetPlayerFromId(source)
    if not xPlayer then return false end
    local group = xPlayer.getGroup()
    return allowedGroups[group] == true
end

-- Plates sind in der DB oft getrimmt, in VehicleProps aber gerne mal mit Leerzeichen
-- -> ohne Normalize findet er den Eintrag nicht und dann wird nix gespeichert.
local function NormalizePlate(plate)
    if not plate then return nil end
    local p = tostring(plate)
    if ESX and ESX.Math and ESX.Math.Trim then
        p = ESX.Math.Trim(p)
    else
        p = p:gsub('^%s+', ''):gsub('%s+$', '')
    end
    return p
end

local function Bool01(v)
    if v == true then return 1 end
    if v == false then return 0 end
    if type(v) == 'number' then return v end
    return 0
end

local function BuildTuningMods(vehicleProps)
    local extras2 = false
    if vehicleProps.extras then
        local e2 = vehicleProps.extras["2"] or vehicleProps.extras[2]
        extras2 = (e2 == 1 or e2 == true)
    end

    return {
        modArmor = vehicleProps.modArmor,
        modBrakes = vehicleProps.modBrakes,
        modTurbo = Bool01(vehicleProps.modTurbo),
        modEngine = vehicleProps.modEngine,
        modTransmission = vehicleProps.modTransmission,
        modSuspension = vehicleProps.modSuspension,
        modXenonColor = vehicleProps.xenonColor or -1,

        primaryRespray = vehicleProps.color1,
        secondaryRespray = vehicleProps.color2,
        pearlescentRespray = vehicleProps.pearlescentColor,
        interiorRespray = vehicleProps.interiorColor or 0,

        wheels = vehicleProps.wheels,
        modFrontWheels = vehicleProps.modFrontWheels,
        modBackWheels = vehicleProps.modBackWheels,
        modFrontWheelsColor = vehicleProps.wheelColor,

        plateIndex = vehicleProps.plateIndex,
        windowTint = vehicleProps.windowTint,

        extra_2 = extras2
    }
end

local function SaveTuningToVehicleTable(plate, modsJson)
    -- Erwartetes Schema:
    -- vehicle_tuning(id, plate, mods, created_at, nitrous, hasNitrous)
    plate = NormalizePlate(plate)
    if not plate then return end

    MySQL.single('SELECT id FROM vehicle_tuning WHERE plate = ?', { plate }, function(row)
        if row and row.id then
            MySQL.update('UPDATE vehicle_tuning SET mods = ?, created_at = NOW() WHERE id = ?', { modsJson, row.id })
        else
            MySQL.insert('INSERT INTO vehicle_tuning (plate, mods, created_at, nitrous, hasNitrous) VALUES (?, ?, NOW(), ?, ?)',
                { plate, modsJson, '0', '0' })
        end
    end)
end

local function UpsertCustomsCache(src, plate, vehicleProps, netId)
    src = tostring(src)
    plate = tostring(plate)

    if Customs[src] then
        if Customs[src][plate] then
            Customs[src][plate].props = vehicleProps
            Customs[src][plate].netId = netId
        else
            Customs[src][plate] = { props = vehicleProps, netId = netId }
        end
    else
        Customs[src] = {}
        Customs[src][plate] = { props = vehicleProps, netId = netId }
    end
end

RegisterNetEvent('matv3:startModing', function(props, netId)
    if not CanUseMAT(source) then return end
    if not props or not props.plate then return end

    local src = tostring(source)
    UpsertCustomsCache(src, props.plate, props, netId)
end)

RegisterNetEvent('matv3:stopModing', function(plate)
    if not CanUseMAT(source) then return end
    local src = tostring(source)
    if Customs[src] and plate then
        Customs[src][tostring(plate)] = nil
    end
end)

AddEventHandler('esx:playerDropped', function(src)
    src = tostring(src)
    local playersCount = #GetPlayers()

    if Customs[src] then
        for _, v in pairs(Customs[src]) do
            local entity = NetworkGetEntityFromNetworkId(v.netId)
            if DoesEntityExist(entity) then
                if playersCount > 0 then
                    TriggerClientEvent('matv3:restoreMods', -1, v.netId, v.props)
                else
                    DeleteEntity(entity)
                end
            end
        end

        Customs[src] = nil
    end
end)

RegisterNetEvent('matv3:buyMod', function(price)
    local src = source
    if not CanUseMAT(src) then return end

    -- MAT v4: immer kostenlos, kein Money-Abzug
    TriggerClientEvent('matv3:installMod', src)
    TriggerClientEvent('esx:showNotification', src, TranslateCap('purchased'))
end)

RegisterNetEvent('matv3:refreshOwnedVehicle', function(vehicleProps, netId)
    if not CanUseMAT(source) then return end

    local src = source
    local xPlayer = ESX.GetPlayerFromId(src)

    if not vehicleProps then
        return print('^3[MAT]^0 WARNING: VehicleProps konnten nicht gefunden werden.')
    end
    if not vehicleProps.plate then
        return print('^3[MAT]^0 WARNING: Fahrzeug-Kennzeichen (plate) fehlt.')
    end
    if not vehicleProps.model then
        return print('^3[MAT]^0 WARNING: Fahrzeug-Modell (model) fehlt.')
    end
    if not xPlayer then
        return print('^3[MAT]^0 WARNING: Player konnte nicht gefunden werden.')
    end

    local plate = NormalizePlate(vehicleProps.plate)
    vehicleProps.plate = plate

    -- 1) Immer in vehicle_tuning speichern (auch wenn das Fahrzeug nicht in owned_vehicles existiert)
    local mods = BuildTuningMods(vehicleProps)
    SaveTuningToVehicleTable(plate, json.encode(mods))

    -- 2) owned_vehicles updaten, wenn Eintrag existiert
    MySQL.single('SELECT vehicle FROM owned_vehicles WHERE plate = ?', { plate }, function(result)
        if result and result.vehicle then
            local ok, dbVehicle = pcall(json.decode, result.vehicle)
            if ok and dbVehicle and dbVehicle.model and (vehicleProps.model == dbVehicle.model) then
                MySQL.update('UPDATE owned_vehicles SET vehicle = ? WHERE plate = ?', { json.encode(vehicleProps), plate })
            else
                -- Wenn der DB-Eintrag kaputt ist oder das Modell nicht passt, nicht blind überschreiben.
                print(('[^3MAT^7] WARNING: Mismatch/Decode-Problem bei plate %s (Player %s). Owned_vehicles wird NICHT überschrieben.'):format(plate, src))
                TriggerClientEvent('esx:showNotification', src,
                    ('MAT: Konnte owned_vehicles nicht speichern (Model-Mismatch oder DB-JSON kaputt). Plate: %s'):format(plate))
            end
        else
            -- Genau hier war bei dir der "speichert nicht"-Bug: result=nil => vorher wurde GAR NICHTS gespeichert.
            -- Jetzt: vehicle_tuning wurde schon gespeichert, und wir sagen dir, warum owned_vehicles nicht geht.
            TriggerClientEvent('esx:showNotification', src,
                ('MAT: Nicht in owned_vehicles gefunden (Plate: %s) – Tuning wurde trotzdem in vehicle_tuning gespeichert.'):format(plate))
        end

        -- 3) Cache + Entity State aktualisieren, damit es ingame direkt sauber bleibt
        UpsertCustomsCache(src, plate, vehicleProps, netId)

        local veh = NetworkGetEntityFromNetworkId(netId)
        if veh and DoesEntityExist(veh) then
            local state = Entity(veh).state
            if state then
                state:set('VehicleProperties', vehicleProps, true)
            end
        end
    end)
end)

ESX.RegisterServerCallback('matv3:getVehiclesPrices', function(source, cb)
    if not Vehicles then
        Vehicles = MySQL.query.await('SELECT model, price FROM vehicles')
    end
    cb(Vehicles)
end)

ESX.RegisterServerCallback('matv3:isAdmin', function(source, cb)
    cb(CanUseMAT(source))
end)
