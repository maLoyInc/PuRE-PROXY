# PuRE-PROXY

Readable Lua/Luau source, version 0.4.0. No obfuscation in this release.

- `proxy-premium.lua`: calculator logic, chat-command registration, and visual clothes catalog/selection state.
- `ui.lua`: lazily loaded UI, command information, calculator forms, and Visual Clothes panel.

## Usage

In Roblox Studio put the core LocalScript and a ModuleScript named `ui` under the same parent (StarterPlayerScripts). The native TextChatCommand listeners are installed on startup; no dashboard is opened automatically. Type `/proxy` to display the command reference or `/set` to open Visual Clothes. The core also continues to return its API as a ModuleScript. When running a raw loadstring in an environment providing HttpGet and loadstring, the UI is fetched only when needed.

## Integration

The existing local calculators work without game-specific data. For a game you own or have permission to develop, use `Proxy.configure({catalog = ..., previewClothes = ..., handlers = ...})` before `Proxy.start(player)`. Supply the official clothing catalog (IDs, names, slots and optional rarity metadata) and an authorized visual-preview callback to render the selected set. With no catalog/preview callback, the UI explicitly reports that integration is not connected; it does not modify inventory or grant items. Custom chat can route the input through `Proxy.handleCommand(text, playerGui)`.

The command reference also lists Proxy commands from the provided reference which require game-specific integrations; those are not registered until a handler is provided. No unrelated farming features are included.

`preview.html` was removed because the Roblox UI is now in `ui.lua`.
