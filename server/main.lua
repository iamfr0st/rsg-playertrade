local RSGCore = exports['rsg-core']:GetCoreObject()

local PendingRequests = {}
local ActiveTrades = {}
local PlayerTrades = {}

local function getPlayer(source)
    return RSGCore.Functions.GetPlayer(source)
end

local function getPlayerNameSafe(source)
    return GetPlayerName(source) or ('Player %s'):format(source)
end

local function notify(source, description, nType)
    TriggerClientEvent('ox_lib:notify', source, {
        title = 'Trade',
        description = description,
        type = nType or 'inform',
        duration = 5000
    })
end

local function getDistance(source, target)
    local sourcePed = GetPlayerPed(source)
    local targetPed = GetPlayerPed(target)
    if sourcePed <= 0 or targetPed <= 0 then
        return math.huge
    end

    return #(GetEntityCoords(sourcePed) - GetEntityCoords(targetPed))
end

local function cloneInfo(info)
    if type(info) ~= 'table' then
        return {}
    end

    return lib.table.deepclone(info)
end

local function itemWeight(item)
    local shared = RSGCore.Shared.Items[item.name:lower()]
    local weight = shared and shared.weight or item.weight or 0
    return weight * item.amount
end

local function usedSlots(items)
    local count = 0
    for _, item in pairs(items or {}) do
        if item then
            count = count + 1
        end
    end
    return count
end

local function canReceiveOffer(targetSource, offeredItems)
    local player = getPlayer(targetSource)
    if not player then
        return false, 'Target player is not available.'
    end

    local simulated = {}
    for slot, item in pairs(player.PlayerData.items or {}) do
        simulated[slot] = {
            slot = item.slot,
            name = item.name,
            amount = item.amount,
            info = cloneInfo(item.info),
            unique = item.unique
        }
    end

    local currentWeight = 0
    for _, item in pairs(player.PlayerData.items or {}) do
        currentWeight = currentWeight + itemWeight(item)
    end

    local maxWeight = player.PlayerData.weight or 0
    local maxSlots = player.PlayerData.slots or 0
    local slotCount = usedSlots(simulated)

    for _, offered in ipairs(offeredItems) do
        local shared = RSGCore.Shared.Items[offered.name:lower()]
        if not shared then
            return false, ('Unknown item: %s'):format(offered.name)
        end

        currentWeight = currentWeight + (shared.weight * offered.amount)
        if currentWeight > maxWeight then
            return false, ('%s does not have enough carry weight.'):format(getPlayerNameSafe(targetSource))
        end

        local stacked = false
        if not shared.unique then
            for _, existing in pairs(simulated) do
                if existing.name == offered.name then
                    existing.amount = existing.amount + offered.amount
                    stacked = true
                    break
                end
            end
        end

        if not stacked then
            slotCount = slotCount + 1
            if slotCount > maxSlots then
                return false, ('%s does not have enough free slots.'):format(getPlayerNameSafe(targetSource))
            end

            simulated[slotCount] = {
                slot = slotCount,
                name = offered.name,
                amount = offered.amount,
                info = cloneInfo(offered.info),
                unique = shared.unique
            }
        end
    end

    return true
end

local function getTradeByPlayer(source)
    local tradeId = PlayerTrades[source]
    if not tradeId then
        return nil, nil
    end

    return ActiveTrades[tradeId], tradeId
end

local function getOtherPlayer(trade, source)
    if trade.players[1] == source then
        return trade.players[2]
    end

    return trade.players[1]
end

local function getOwnStashId(trade, source)
    return trade.stashes[source]
end

local function getOtherStashId(trade, source)
    return trade.stashes[getOtherPlayer(trade, source)]
end

local function refreshTradeStash(trade, source)
    local player = getPlayer(source)
    if not player then
        return
    end

    exports['rsg-inventory']:CreateInventory(trade.stashes[source], {
        label = 'Your Offer',
        slots = player.PlayerData.slots,
        maxweight = player.PlayerData.weight,
        coords = GetEntityCoords(GetPlayerPed(source))
    })
end

local function refreshTradeCoords(trade)
    refreshTradeStash(trade, trade.players[1])
    refreshTradeStash(trade, trade.players[2])
end

local function getTradeItems(stashId)
    local inventory = exports['rsg-inventory']:GetInventory(stashId)
    local items = {}

    if not inventory or not inventory.items then
        return items
    end

    for _, item in pairs(inventory.items) do
        items[#items + 1] = {
            slot = item.slot,
            name = item.name,
            label = item.label or item.name,
            amount = item.amount,
            info = cloneInfo(item.info)
        }
    end

    table.sort(items, function(a, b)
        return a.slot < b.slot
    end)

    return items
end

local function resetLocks(trade)
    trade.locked[trade.players[1]] = false
    trade.locked[trade.players[2]] = false
end

local function syncTrade(trade, openWindow)
    refreshTradeCoords(trade)

    for _, source in ipairs(trade.players) do
        local player = getPlayer(source)
        local otherSource = getOtherPlayer(trade, source)
        local ownStashId = getOwnStashId(trade, source)
        local otherStashId = getOtherStashId(trade, source)
        local ownInventory = exports['rsg-inventory']:GetInventory(ownStashId)
        local otherInventory = exports['rsg-inventory']:GetInventory(otherStashId)

        if player and ownInventory and otherInventory then
            local inventoryEvent = openWindow and 'rsg-inventory:client:openInventory' or 'rsg-inventory:client:updateInventory'
            TriggerClientEvent(inventoryEvent, source, player.PlayerData.items, {
                name = ownStashId,
                label = 'Your Offer',
                maxweight = ownInventory.maxweight,
                slots = ownInventory.slots,
                inventory = ownInventory.items
            }, {
                enabled = true,
                title = ('Trade With %s [%s]'):format(getPlayerNameSafe(otherSource), otherSource),
                selfLocked = trade.locked[source] or false,
                otherLocked = trade.locked[otherSource] or false,
                otherLabel = ('%s Offer'):format(getPlayerNameSafe(otherSource)),
                otherInventory = {
                    name = otherStashId,
                    label = ('%s Offer'):format(getPlayerNameSafe(otherSource)),
                    maxweight = otherInventory.maxweight,
                    slots = otherInventory.slots,
                    inventory = otherInventory.items
                }
            })
        end
    end
end

local function cleanupTradeInventories(trade)
    for _, source in ipairs(trade.players) do
        local stashId = trade.stashes[source]
        if stashId then
            exports['rsg-inventory']:DeleteInventory(stashId)
        end
    end
end

local function refundTradeInventories(trade)
    for _, source in ipairs(trade.players) do
        local stashId = trade.stashes[source]
        local items = getTradeItems(stashId)
        for _, item in ipairs(items) do
            exports['rsg-inventory']:AddItem(source, item.name, item.amount, false, cloneInfo(item.info), 'trade cancelled refund')
        end
    end
end

local function closeTrade(tradeId, message, nType, completed)
    local trade = ActiveTrades[tradeId]
    if not trade then
        return
    end

    if not completed then
        refundTradeInventories(trade)
    end

    cleanupTradeInventories(trade)

    for _, source in ipairs(trade.players) do
        PlayerTrades[source] = nil
        TriggerClientEvent('rsg-playertrade:client:closeTrade', source, message, nType)
    end

    ActiveTrades[tradeId] = nil
end

local function rollbackAddedItems(targetSource, addedItems)
    for _, item in ipairs(addedItems) do
        exports['rsg-inventory']:RemoveItem(targetSource, item.name, item.amount, nil, 'trade rollback')
    end
end

local function finalizeTrade(tradeId)
    local trade = ActiveTrades[tradeId]
    if not trade then
        return
    end

    local sourceA, sourceB = trade.players[1], trade.players[2]
    local offerA = getTradeItems(trade.stashes[sourceA])
    local offerB = getTradeItems(trade.stashes[sourceB])

    if #offerA == 0 and #offerB == 0 then
        closeTrade(tradeId, 'Trade cancelled because both offers are empty.', 'error', false)
        return
    end

    if getDistance(sourceA, sourceB) > Config.TradeDistance then
        resetLocks(trade)
        syncTrade(trade, false)
        notify(sourceA, 'Trade unlocked because one player moved too far away.', 'error')
        notify(sourceB, 'Trade unlocked because one player moved too far away.', 'error')
        return
    end

    local ok, message = canReceiveOffer(sourceA, offerB)
    if not ok then
        resetLocks(trade)
        syncTrade(trade, false)
        notify(sourceA, message, 'error')
        notify(sourceB, message, 'error')
        return
    end

    ok, message = canReceiveOffer(sourceB, offerA)
    if not ok then
        resetLocks(trade)
        syncTrade(trade, false)
        notify(sourceA, message, 'error')
        notify(sourceB, message, 'error')
        return
    end

    local addedToA, addedToB = {}, {}

    for _, item in ipairs(offerB) do
        local added = exports['rsg-inventory']:AddItem(sourceA, item.name, item.amount, false, cloneInfo(item.info), 'player trade')
        if not added then
            rollbackAddedItems(sourceA, addedToA)
            rollbackAddedItems(sourceB, addedToB)
            resetLocks(trade)
            syncTrade(trade, false)
            notify(sourceA, 'Trade failed while delivering received items.', 'error')
            notify(sourceB, 'Trade failed while delivering received items.', 'error')
            return
        end

        addedToA[#addedToA + 1] = item
    end

    for _, item in ipairs(offerA) do
        local added = exports['rsg-inventory']:AddItem(sourceB, item.name, item.amount, false, cloneInfo(item.info), 'player trade')
        if not added then
            rollbackAddedItems(sourceA, addedToA)
            rollbackAddedItems(sourceB, addedToB)
            resetLocks(trade)
            syncTrade(trade, false)
            notify(sourceA, 'Trade failed while delivering received items.', 'error')
            notify(sourceB, 'Trade failed while delivering received items.', 'error')
            return
        end

        addedToB[#addedToB + 1] = item
    end

    closeTrade(tradeId, 'Trade completed successfully.', 'success', true)
end

local function ensureTradeAccess(source)
    local trade, tradeId = getTradeByPlayer(source)
    if not trade then
        return nil, nil, 'You are not in an active trade.'
    end

    local other = getOtherPlayer(trade, source)
    if not getPlayer(other) then
        closeTrade(tradeId, 'Trade closed because the other player is unavailable.', 'error', false)
        return nil, nil, 'The other player is unavailable.'
    end

    return trade, tradeId
end

lib.callback.register('rsg-playertrade:server:requestTrade', function(source, target)
    target = tonumber(target)
    if not target or target == source then
        return false, 'Invalid trade target.'
    end

    if PlayerTrades[source] or PlayerTrades[target] then
        return false, 'One of the players is already in a trade.'
    end

    if not getPlayer(source) or not getPlayer(target) then
        return false, 'Target player is not available.'
    end

    if getDistance(source, target) > Config.TradeDistance then
        return false, ('Target player must be within %.1f meters.'):format(Config.TradeDistance)
    end

    PendingRequests[target] = {
        source = source,
        expires = os.time() + Config.RequestTimeout
    }

    TriggerClientEvent('rsg-playertrade:client:receiveRequest', target, source, getPlayerNameSafe(source))
    return true, ('Trade request sent to %s.'):format(getPlayerNameSafe(target))
end)

lib.callback.register('rsg-playertrade:server:respondRequest', function(source, requester, accepted)
    requester = tonumber(requester)
    local request = PendingRequests[source]
    if not request or request.source ~= requester or request.expires < os.time() then
        PendingRequests[source] = nil
        return false, 'That trade request is no longer valid.'
    end

    PendingRequests[source] = nil

    if not accepted then
        notify(requester, ('%s declined your trade request.'):format(getPlayerNameSafe(source)), 'error')
        return true
    end

    if PlayerTrades[source] or PlayerTrades[requester] then
        return false, 'One of the players is already in a trade.'
    end

    if not getPlayer(source) or not getPlayer(requester) then
        return false, 'One of the players is no longer available.'
    end

    if getDistance(source, requester) > Config.TradeDistance then
        return false, ('Players must stay within %.1f meters.'):format(Config.TradeDistance)
    end

    local tradeId = ('trade-%s-%s-%s'):format(requester, source, os.time())
    ActiveTrades[tradeId] = {
        id = tradeId,
        players = { requester, source },
        stashes = {
            [requester] = ('%s-%s'):format(tradeId, requester),
            [source] = ('%s-%s'):format(tradeId, source)
        },
        locked = {
            [requester] = false,
            [source] = false
        }
    }

    PlayerTrades[requester] = tradeId
    PlayerTrades[source] = tradeId

    refreshTradeCoords(ActiveTrades[tradeId])
    syncTrade(ActiveTrades[tradeId], true)
    notify(requester, ('%s accepted your trade request.'):format(getPlayerNameSafe(source)), 'success')
    notify(source, ('Trade started with %s.'):format(getPlayerNameSafe(requester)), 'success')

    return true
end)

lib.callback.register('rsg-playertrade:server:openTrade', function(source)
    local trade = ensureTradeAccess(source)
    if not trade then
        return false
    end

    syncTrade(trade, true)
    return true
end)

lib.callback.register('rsg-playertrade:server:handleUiAction', function(source, action)
    local trade, tradeId, message = ensureTradeAccess(source)
    if not trade then
        return false, message
    end

    if action == 'toggleLock' then
        if getDistance(source, getOtherPlayer(trade, source)) > Config.TradeDistance then
            return false, ('Players must stay within %.1f meters.'):format(Config.TradeDistance)
        end

        trade.locked[source] = not trade.locked[source]
        syncTrade(trade, false)

        local other = getOtherPlayer(trade, source)
        if trade.locked[source] and trade.locked[other] then
            finalizeTrade(tradeId)
        end

        return true
    end

    if action == 'cancel' then
        closeTrade(tradeId, ('%s cancelled the trade.'):format(getPlayerNameSafe(source)), 'error', false)
        return true
    end

    return false, 'Unknown trade action.'
end)

local function validateTradeMove(source, fromInventory, toInventory)
    local trade, _, message = ensureTradeAccess(source)
    if not trade then
        return false, message
    end

    local otherSource = getOtherPlayer(trade, source)
    local ownStash = getOwnStashId(trade, source)
    local otherStash = getOtherStashId(trade, source)

    if getDistance(source, otherSource) > Config.TradeDistance then
        return false, ('Players must stay within %.1f meters.'):format(Config.TradeDistance)
    end

    local involvesOwn = fromInventory == ownStash or toInventory == ownStash
    local involvesOther = fromInventory == otherStash or toInventory == otherStash

    if not involvesOwn and not involvesOther then
        return false, 'Invalid trade inventory.'
    end

    if involvesOther then
        return false, 'You cannot edit the other player offer.'
    end

    if trade.locked[source] then
        return false, 'Unlock your offer before editing.'
    end

    return true
end

exports('ValidateTradeMove', validateTradeMove)

local function onTradeInventoryChanged(source, fromInventory, toInventory)
    local trade = ensureTradeAccess(source)
    if not trade then
        return
    end

    resetLocks(trade)
    syncTrade(trade, false)
end

exports('OnTradeInventoryChanged', onTradeInventoryChanged)

AddEventHandler('playerDropped', function()
    local source = source

    if PendingRequests[source] then
        PendingRequests[source] = nil
    end

    for target, request in pairs(PendingRequests) do
        if request.source == source then
            PendingRequests[target] = nil
            notify(target, 'Trade request expired because the other player left.', 'error')
        end
    end

    local _, tradeId = getTradeByPlayer(source)
    if tradeId then
        closeTrade(tradeId, 'Trade closed because one player disconnected.', 'error', false)
    end
end)
