# Lock-Windows

Keeps chosen windows open through Kill-All and Close-Workspace for a while: until you sign out, or
until the shell it was typed in closes.

## Configuration Keys

This command reads no `Unix/config` files. There is nothing to configure.

## Usage

```bash
Lock-Windows
Lock-Windows YouTube
Lock-Windows YouTube,Music --until session
```

## Related

- [`Lock-Windows` in the Window module reference](../../modules/Window.md#lock-windows)
- [Unlock-Windows](Unlock-Windows.md)
- [Kill-All](../system/Kill-All.md), whose `keep` lines name the apps that always stay
- [Window configuration guides](README.md)
