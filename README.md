# PuRE-PROXY

Roblox Studio local calculator module. All inputs are manual; the module does not perform game actions.

## Usage

- LocalScript: place `proxy-premium.lua` in StarterPlayerScripts to mount the existing UI automatically.
- ModuleScript: require the module and call `Proxy.mount(playerGui)`.
- `preview.html` remains the standalone browser preview.

## Release obfuscation

`proxy-premium.lua` is generated with a non-VM Prometheus pipeline: EncryptStrings, ConstantArray (strings only, shuffled, rotated, mixed Base64/Base85), variable renaming, minification, and WrapInFunction. The public module API is unchanged.

Based on Prometheus by Elias Oelschner, https://github.com/prometheus-lua/Prometheus

Obfuscation is not encryption for secrets or an access-control mechanism. Previously published source may remain accessible through Git history.
