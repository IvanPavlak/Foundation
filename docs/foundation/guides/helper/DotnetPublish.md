# DotnetPublish

Publishes the API part of a deployment package (alias `dnp`): [Publish-Project](Publish-Project.md) `--part api`, writing `~/Desktop/<Profile>-package/<Profile>-api.zip` and keeping the UI archive there.

> [!NOTE]
> Every value on this page belongs in the `.local.conf` overlay of its file
> (`Unix/config/NAME.local.conf`), never in the base `NAME.conf` a generic clone ships. See
> [Base and overlay](../../configuration.md#base-and-overlay).

## Configuration Keys

| File | Line | Default (base) | What it controls |
| ---- | ---- | -------------- | ---------------- |
| [`projects.conf`](../../configuration.md#projectsconf) | `path API DIR` | none | The API folder of `DotnetPublish MyProject`; without a project the solution near the current directory is used |
| [`publish.conf`](../../configuration.md#publishconf) | `default output-root PATH`, `default package-folder NAME`, `default api-name NAME` | `{Desktop}`, `{Profile}-package`, `{Profile}-api` | Where the API output goes and its name; `{Version}` in them is the first `<Version>` of the `.csproj` |
| [`publish.conf`](../../configuration.md#publishconf) | `default archive on\|off`, `default zip-layout Flat\|Wrapped`, `default zip-root NAME` | `on`, `Flat`, `{Profile}-{Part}` | A zip or a folder, and the zip's layout |
| [`publish.conf`](../../configuration.md#publishconf) | `default api-keep GLOB`, `default api-prune GLOB` (lists) | `appsettings.json`, `appsettings.{Environment}.json`; `appsettings*.json` | The appsettings files pruning keeps and removes; `{Environment}` is the `EnvironmentName` the profile's `.pubxml` sets, else the profile |
| [`publish.conf`](../../configuration.md#publishconf) | `default api-marker FILE` | `web.config` | The file the output must hold |
| [`publish.conf`](../../configuration.md#publishconf) | `step PruneAppSettings\|VerifyMarkers\|OpenFolder STATE` | `on`, `on`, `ask` | The steps of the API part |

Every other key is on [Publish-Project](Publish-Project.md).

## Decisions

1. Should `dnp` keep writing the former Desktop folder?
    - Options: the package layout (nothing to set), or `archive off`, `package-folder {Project}_{Profile}_{Date}` and a bare `api-name` line (in a project's section or as `default` lines), which publishes the plain folder `~/Desktop/<Project>_<Profile>_<yyyy_MM_dd>` as before.
    - Default: the package layout, `~/Desktop/<Profile>-package/<Profile>-api.zip`.
    - More detail: [`publish.conf`](../../configuration.md#publishconf)
2. Which appsettings files go into the package?
    - Options: `api-keep` and `api-prune` globs; `--skip PruneAppSettings` for one run.
    - Default: `appsettings.json` and `appsettings.<Environment>.json`, the rest of `appsettings*.json` removed.
    - More detail: [`publish.conf`](../../configuration.md#publishconf)

## Where to Put Values

`Unix/config/publish.local.conf` (and `projects.local.conf` for the `path API` line), created when missing: `default` and `step` lines before the first section are added after the base ones, a `[MyProject]` section replaces the base one whole, `-LINE` takes a base line back, `@TYPE` limits a line to machine types.

## Steps Overview

1. Add the API folder
2. Check the configuration

## Step 1: Add the API folder

```conf
[MyProject]
path API $DEV/MyProject/src
```

In `projects.local.conf`; `dnp MyProject --profile Staging` then publishes that project's `Staging.pubxml` profile.

## Step 2: Check the configuration

```bash
Test-ConfigurationSchema --quiet
```

## Verification

```bash
Test-ConfigurationSchema --quiet
cat Unix/config/publish.local.conf
```

## Complete Example

`Unix/config/publish.local.conf`, the former Desktop folder for one project:

```conf
[MyProject]
archive off
package-folder {Project}_{Profile}_{Date}
api-name
```

## Related

- [`DotnetPublish` in the Helper module reference](../../modules/Helper.md#dotnetpublish)
- [Helper configuration guides](README.md)
- [FoundationConfigurator](../../foundation-configurator.md)
