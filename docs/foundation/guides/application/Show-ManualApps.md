# Show-ManualApps

Names the apps of `manual-apps.conf` that have to be installed by hand and are not on this Mac yet,
each with its link. It downloads, installs and changes nothing; Bootstrap runs it at the end.

> [!NOTE]
> Every value on this page belongs in the `.local.conf` overlay of its file
> (`Unix/config/NAME.local.conf`), never in the base `NAME.conf` a generic clone ships. See
> [Base and overlay](../../configuration.md#base-and-overlay).

## Configuration Keys

| File | Line | Default (base) | What it controls |
| ---- | ---- | -------------- | ---------------- |
| [`manual-apps.conf`](../../configuration.md#manual-appsconf) | `app URL PATH` | none | An app to install by hand: the link to get it from, and the file or folder that exists once it is installed |

## Decisions

1. Which apps does this Mac need that no package manager carries?
    - Options: one `app URL PATH` line per app. URL is the vendor's download page or a direct link. PATH is usually the app's bundle (`/Applications/MyVpn.app`) and may contain spaces; `~`, `$NAME` and `$DEV` are expanded. The app is named after the last part of PATH, without `.app`.
    - Default: none; nothing is checked and nothing is printed.
    - More detail: [`manual-apps.conf`](../../configuration.md#manual-appsconf)
2. Does an app belong on one machine type only?
    - Options: an `@TYPE` prefix on its line (`@Work app ...`).
    - Default: a line without a prefix applies on every machine type.
    - More detail: [Shared format](../../configuration.md#shared-format)

An app Homebrew or the App Store carries belongs in `Unix/Brewfile.local` instead, where Bootstrap
installs it.

## Where to Put Values

`Unix/config/manual-apps.local.conf`, created when missing. Its `app` lines are added to the base
ones, `-LINE` takes a base line back, and `@TYPE` limits a line to one machine type.

## Steps Overview

1. List the apps
2. Check the configuration

## Step 1: List the apps

Install the app once to see where it lands, then name that path:

```conf
app https://example.com/download /Applications/MyVpn.app
@Work app https://example.com/tools /Applications/My Work App.app
```

## Step 2: Check the configuration

```bash
Show-ManualApps --all
```

It shows each app as installed or missing. A line it cannot read (another first word, a link without
`://`, no absolute path) is reported and skipped, and the exit status is then 1; a missing app alone
leaves it 0.

## Verification

```bash
Show-ManualApps
Show-ManualApps --all
Test-ConfigurationSchema --quiet
```

## Complete Example

`Unix/config/manual-apps.local.conf`:

```conf
app https://example.com/download /Applications/MyVpn.app
app https://example.com/fonts ~/Library/Fonts/MyFont.otf
@Work app https://example.com/tools /Applications/My Work App.app
```

## Related

- [`Show-ManualApps` in the Application module reference](../../modules/Application.md#show-manualapps)
- [Bootstrap a Mac](../../bootstrap.md)
- [Application configuration guides](README.md)
- [FoundationConfigurator](../../foundation-configurator.md)
