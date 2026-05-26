local RSGCore = exports['rsg-core']:GetCoreObject()

local function notify(title, description, nType)
    lib.notify({
        title = title,
        description = description,
        type = nType or 'inform',
        duration = 5000
    })
end

local function getClosestServerId()
    local player, distance = RSGCore.Functions.GetClosestPlayer()
    if player == -1 or distance == -1 or distance > Config.TradeDistance then
        return nil
    end

    return GetPlayerServerId(player)
end

local function requestTrade(targetId)
    local ok, message = lib.callback.await('rsg-playertrade:server:requestTrade', false, targetId)
    if not ok and message then
        notify('Trade', message, 'error')
    elseif message then
        notify('Trade', message, 'success')
    end
end

RegisterNetEvent('rsg-playertrade:client:receiveRequest', function(sourceId, playerName)
    lib.registerContext({
        id = 'rsg_playertrade_request',
        title = 'Trade Request',
        options = {
            {
                title = ('Accept %s [%s]'):format(playerName, sourceId),
                description = 'Open a player-to-player trade.',
                icon = 'check',
                onSelect = function()
                    local ok, message = lib.callback.await('rsg-playertrade:server:respondRequest', false, sourceId, true)
                    if not ok and message then
                        notify('Trade', message, 'error')
                    end
                end
            },
            {
                title = 'Decline',
                description = 'Decline this trade request.',
                icon = 'xmark',
                onSelect = function()
                    lib.callback.await('rsg-playertrade:server:respondRequest', false, sourceId, false)
                end
            }
        }
    })

    lib.showContext('rsg_playertrade_request')
end)

RegisterNetEvent('rsg-playertrade:client:closeTrade', function(message, nType)
    TriggerEvent('rsg-inventory:client:closeInv')
    if message then
        notify('Trade', message, nType or 'inform')
    end
end)

exports['ox_target']:addGlobalPlayer({
    {
        name = 'request_trade',
        icon = 'fas fa-handshake',
        label = 'Trade',
        canInteract = function(entity, distance)
            return entity and DoesEntityExist(entity) and distance <= Config.TradeDistance
        end,
        onSelect = function(data)
            local targetId = GetPlayerServerId(NetworkGetPlayerIndexFromPed(data.entity))
            if not targetId or targetId <= 0 then
                notify('Trade', 'Invalid trade target.', 'error')
                return
            end

            requestTrade(targetId)
        end
    }
})

RegisterCommand(Config.CommandName, function(_, args)
    if args[1] and tonumber(args[1]) then
        requestTrade(tonumber(args[1]))
        return
    end

    local reopened = lib.callback.await('rsg-playertrade:server:openTrade', false)
    if reopened then
        return
    end

    local targetId = getClosestServerId()
    if not targetId then
        notify('Trade', ('No player found within %.1f meters.'):format(Config.TradeDistance), 'error')
        return
    end

    requestTrade(targetId)
end, false)
