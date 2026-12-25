# PuRE-PROXY

Readable Lua/Luau source, version 0.5.0. The core is separate from its on-demand UI.

- `proxy-premium.lua`: calculator, runtime event handlers and command routing.
- `ui.lua`: UI shown on demand with `/proxy` or `/set`.

## Scope

Balance, Gems (and range/chat), Wrench, Spin/REME, Visual Clothes and Host.
Surgery, Malady, Fast Trash, Drop All and unrelated automation are out of scope.

The calculator, clothing selection/filter state and Host payout calculations work locally. Live inventory, gem and spin data, wrench actions, clothing rendering, and position data require the game developer's authorized integration. The module does not inspect private game memory, override chat listeners or mutate inventory. Host payout calculates a plan rather than transferring in-game items.

## Integration

In a Roblox project you own or are authorized to develop, put the two files under the same parent, with `ui` a ModuleScript. Configure the core ModuleScript before starting it, using `Proxy.configure(options)`. Supported integration fields:

- `getBalance()`: returns a table with numeric `wl`, `dl`, and `bgl`.
- `gemEvent`, `spinEvent`: signals yielding amount/outcome and distance from the local player.
- `sendGemMessage(n, total)`: optional game-owned, permission-checked and rate-limited notification callback.
- `wrenchEvent`: a signal yielding a selected target, and `wrenchAction(mode, target)`: a server-authorized operation.
- `catalog`: clothing records indexed by item ID (name, slot, and optional rarity metadata).
- `previewClothes(set)`: authorized render callback for a local cosmetic preview.
- `getPosition()`: returns the current game position for Host.
- `handlers`: optional game-authorized command overrides restricted to the listed Proxy commands.

Call `Proxy.start(player)` after configuration to register native TextChatCommands and subscribe to the relevant events. No polling or dashboard on startup. `Proxy.cleanup()` disconnects the event subscriptions and removes commands/UI. Custom chat under your control can pass messages to `Proxy.handleCommand(text, playerGui)`.

The raw loadstring entry point registers the native commands; `ui.lua` is loaded lazily. No Growblox live integration has been verified.
