# rsg-playertrade

Player-to-player item trading for **RedM** using **RSG Framework**.

This resource allows two nearby players to safely trade items through a shared trade flow with:

- trade requests
- accept / decline prompt
- live dual-offer trade window
- lock / unlock confirmation
- distance validation
- inventory slot / weight validation
- automatic refund on cancel, disconnect, or failed completion

## Features

- Send a trade request to a nearby player
- Accept or decline trade requests through `ox_lib`
- Open a two-sided trade interface inside `rsg-inventory`
- Show your own offer and the other player's offer in real time
- Prevent editing the other player's offer
- Prevent changes while your offer is locked
- Automatically unlock both sides whenever either offer changes
- Validate carry weight and free slots before completing the trade
- Refund items if the trade is cancelled or interrupted
- Close the trade cleanly if a player disconnects

## Dependencies

This resource requires:

- `rsg-core`
- `rsg-inventory`
- `ox_lib`
- `ox_target`

These dependencies are declared in [fxmanifest.lua](./fxmanifest.lua).

## Important Note About `rsg-inventory`

`rsg-playertrade` is **not** a fully standalone drop-in resource.

It depends on `rsg-inventory` in two ways:

1. `rsg-inventory` must be installed and running
2. `rsg-inventory` must contain the trade integration hooks used by this resource

If your `rsg-inventory` already includes the player-trade hooks and UI changes, `rsg-playertrade` should work without additional inventory edits.

If your `rsg-inventory` is a clean/default version without those hooks, you must add the required integration before `rsg-playertrade` will work correctly.

## Installation

### 1. Add the resource

Place the resource in your RedM resources folder:

```text
resources/[fr0st scripts]/rsg-playertrade
```

### 2. Ensure dependencies are installed

Make sure these resources exist and start before `rsg-playertrade`:

```cfg
ensure ox_lib
ensure ox_target
ensure rsg-core
ensure rsg-inventory
ensure rsg-playertrade
```

### 3. Configure the script

Open [config.lua](./config.lua) and adjust the values if needed:

```lua
Config = {}

Config.TradeDistance = 3.0
Config.RequestTimeout = 30
Config.CommandName = 'trade'
```

Configuration notes:

- `Config.TradeDistance`
  - Maximum distance allowed for requesting and maintaining a trade
- `Config.RequestTimeout`
  - Number of seconds before a pending trade request expires
- `Config.CommandName`
  - Chat command used to request / reopen trades

### 4. Restart the server

After adding the resource and ensuring dependencies:

```cfg
restart rsg-inventory
restart rsg-playertrade
```

or fully restart your server.

## How To Use

### Start a trade

Players can start a trade in two ways:

- use the `ox_target` player interaction labeled `Trade`
- use the chat command:

```text
/trade
```

Behavior:

- `/trade` with no ID sends a request to the closest nearby player
- `/trade <serverid>` sends a request to a specific player

### Accept or decline

The target player receives a trade request context menu and can:

- accept the trade
- decline the trade

### Trading items

Once accepted:

- both players get a trade window inside `rsg-inventory`
- the top section is your offer
- the lower section shows the other player's offer
- you can move items into and out of your own trade offer
- you cannot edit the other player's offer

### Complete the trade

To complete a trade:

1. both players place the items they want to offer
2. each player presses `Lock`
3. when both sides are locked, the trade finalizes automatically

If an offer changes before completion:

- both locks reset automatically

### Cancel a trade

A trade will cancel or close if:

- one player presses `Cancel`
- one player disconnects
- a player becomes unavailable
- the trade fails final validation
- both offers are empty when finalizing

When a trade is cancelled:

- items in both trade offers are refunded

## Trade Rules

This resource enforces the following rules:

- players must remain within `Config.TradeDistance`
- both players must be available and valid
- players cannot trade with themselves
- a player cannot be in more than one trade at a time
- locked offers cannot be edited
- players cannot modify the other player's offer
- trade completion checks carry weight and slot availability
- unknown items are rejected

## `rsg-inventory` Integration Requirements

If you want to use this resource with another copy of `rsg-inventory`, the inventory must support the following:

### Required server-side behavior

- treat trade inventories such as `trade-...` as temporary inventories
- do not persist temporary trade inventories like normal stash SQL inventories
- validate all item moves involving `trade-...` inventories by calling:

```lua
exports['rsg-playertrade']:ValidateTradeMove(src, fromInventory, toInventory)
```

- after a successful move involving a trade inventory, notify the trade resource:

```lua
exports['rsg-playertrade']:OnTradeInventoryChanged(src, fromInventory, toInventory)
```

### Required client-side behavior

- `rsg-inventory:client:openInventory` must accept a third `trade` parameter
- `rsg-inventory:client:updateInventory` must accept a third `trade` parameter
- both events must forward the `trade` payload to NUI

### Required NUI callback

The inventory must register a callback like:

```lua
RegisterNUICallback('TradeAction', function(data, cb)
    if not data or not data.action then
        cb(false)
        return
    end

    local ok = lib.callback.await('rsg-playertrade:server:handleUiAction', false, data.action)
    cb(ok)
end)
```

### Required UI support

The inventory UI must support:

- trade mode state
- your offer panel
- other player's offer panel
- lock / unlock button
- cancel button
- locked state indicators
- read-only display for the other player's offer

### Required inventory exports

`rsg-playertrade` uses these `rsg-inventory` exports:

- `CreateInventory`
- `GetInventory`
- `DeleteInventory`
- `AddItem`
- `RemoveItem`

If your inventory resource uses different export names or different behavior, you must adapt `rsg-playertrade` accordingly.

## Integration Reference From This Version

In this setup, the player-trade hooks exist in these `rsg-inventory` areas:

- `client/ui/events.lua`
  - open/update inventory events accept and forward `trade`
- `client/ui/callbacks.lua`
  - `TradeAction` NUI callback
- `server/events/events.lua`
  - close handling for `trade-...` inventories
  - move validation for trade inventories
  - post-move sync hook back to `rsg-playertrade`
- `html/app.js`
  - trade mode state and UI behavior
- `html/index.html`
  - trade panel markup

## Exports Provided By `rsg-playertrade`

This resource exposes:

```lua
exports['rsg-playertrade']:ValidateTradeMove(source, fromInventory, toInventory)
exports['rsg-playertrade']:OnTradeInventoryChanged(source, fromInventory, toInventory)
```

These are intended to be called from `rsg-inventory`.

## Example Server.cfg Order

```cfg
ensure ox_lib
ensure ox_target
ensure rsg-core
ensure rsg-inventory
ensure rsg-playertrade
```

## Troubleshooting

### Trade request sends but no trade UI opens

Possible causes:

- `rsg-inventory` does not support the `trade` payload
- `TradeAction` callback is missing
- inventory UI files do not contain trade mode support

### Players can open a trade but item moves fail

Possible causes:

- `ValidateTradeMove` hook is missing from `rsg-inventory`
- inventory does not recognize `trade-...` temporary inventories
- your inventory exports behave differently than expected

### Trade closes or unlocks unexpectedly

Possible causes:

- players moved outside `Config.TradeDistance`
- one player edited an offer after locking
- one player disconnected

### Trade completes but received items fail

Possible causes:

- player does not have enough available slots
- player does not have enough carry weight
- item definitions do not match correctly in `RSGCore.Shared.Items`

## Compatibility

This resource is built around:

- RedM
- RSG Framework
- `rsg-inventory`
- `ox_lib`
- `ox_target`

If you are using a heavily customized inventory, expect to adapt the integration layer.

## Credits

Built for RSG Framework / RedM player-to-player item trading.

