# Publish-Project

Builds deployment packages (alias `pp`): one folder per profile holding the API archive (`dotnet publish`) and the UI archive (the npm build), every name, the layout and the checks from `publish.conf`. [DotnetPublish](DotnetPublish.md) and [NpmRunBuild](NpmRunBuild.md) are its API and UI parts.

> [!NOTE]
> Every value on this page belongs in the `.local.conf` overlay of its file
> (`Unix/config/NAME.local.conf`), never in the base `NAME.conf` a generic clone ships. See
> [Base and overlay](../../configuration.md#base-and-overlay).

## Configuration Keys

| File | Line | Default (base) | What it controls |
| ---- | ---- | -------------- | ---------------- |
| [`projects.conf`](../../configuration.md#projectsconf) | `path API DIR`, `path UI DIR` | none (`[ExampleProject]` has both) | The API folder (searched for the `.csproj` with `Properties/PublishProfiles/*.pubxml`) and the UI folder (searched for the `package.json` with the build script) of `Publish-Project MyProject` |
| [`publish.conf`](../../configuration.md#publishconf) | `[Project]` | `[ExampleProject]`, empty | A project's own `KEY VALUE` overrides of the defaults; a project without a section publishes with the defaults |
| [`publish.conf`](../../configuration.md#publishconf) | `default output-root PATH` | `{Desktop}` | Where the package folders go |
| [`publish.conf`](../../configuration.md#publishconf) | `default package-folder NAME` | `{Profile}-package` | The package folder of one profile |
| [`publish.conf`](../../configuration.md#publishconf) | `default archive on\|off` | `on` | Zip each part, or write it as a folder |
| [`publish.conf`](../../configuration.md#publishconf) | `default api-name NAME`, `default ui-name NAME` | `{Profile}-api`, `{Profile}-ui` | The outputs, without `.zip`; a bare line (archive off only) writes that part straight into the package folder, and both bare is refused for `--part all` |
| [`publish.conf`](../../configuration.md#publishconf) | `default zip-layout Flat\|Wrapped`, `default zip-root NAME` | `Flat`, `{Profile}-{Part}` | Files at the top of each zip, or under one folder named by `zip-root` |
| [`publish.conf`](../../configuration.md#publishconf) | `default name-transform None\|Kebab\|Lower` | `None` | `{Profile}` in the names above (`MyClientTest` becomes `my-client-test` with Kebab); never the profile given to `dotnet` or `npm` |
| [`publish.conf`](../../configuration.md#publishconf) | `default date-format FORMAT` | `yyyy_MM_dd` | `{Date}`, a .NET format (`yyyy`, `yy`, `MM`, `dd`, `HH`, `mm`, `ss`) |
| [`publish.conf`](../../configuration.md#publishconf) | `default ui-install COMMAND` | `npm ci` | The dependency install, once per run, before anything builds (a failed install publishes nothing; skipped when every selected profile lacks a `ui-require` file); `npm ci` becomes `npm install` when the UI has no lockfile; an npm install is skipped when `node_modules` is newer than `package.json` and the lockfile, and an `npm ci` that fails with a system error while `node_modules` exists (a held file, not a lockfile out of sync, which still stops the run) is retried once as `npm install --no-save` |
| [`publish.conf`](../../configuration.md#publishconf) | `default ui-build COMMAND` | `npm run build -- --mode {Profile}` | The UI build. Set in a project's section it is that project's command for every profile (a profile without the script it names fails its UI build); without one a UI with env files builds the profiles that have one with the default, and a UI without env files runs its `build:<Profile>` script, else its only build script, else a menu of the build scripts. `{Environment}` is the `EnvironmentName` the profile's `.pubxml` sets when the run has an API project, else the profile |
| [`publish.conf`](../../configuration.md#publishconf) | `ui-build-for PROFILE COMMAND...` | none | The UI build of one profile (one line per profile) |
| [`publish.conf`](../../configuration.md#publishconf) | `default ui-output DIR` | `dist` | The folder the UI build writes, relative to the UI |
| [`publish.conf`](../../configuration.md#publishconf) | `default ui-profiles GLOB` (list) | `env/.env.*`, `.env.*` | The UI's env files; the profile is the name after `.env.` (`.env`, `.env.development`, `.env.local` and `*.local` never are) |
| [`publish.conf`](../../configuration.md#publishconf) | `default ui-exclude NAME` (list) | `e2e`, `docs` | Folders the npm project search skips (`node_modules` and folders whose name starts with a dot always are) |
| [`publish.conf`](../../configuration.md#publishconf) | `default ui-require FILE` (list) | none | Files the UI build needs, relative to the UI folder (tokens `{Profile}`, `{Environment}`, `{Project}`, `{Date}`), checked for every selected profile before anything builds. The UI of a profile that lacks one is not built: `--part ui` fails that profile with the missing names, `--part all` warns and packages its API only |
| [`publish.conf`](../../configuration.md#publishconf) | `default api-keep GLOB` (list) | `appsettings.json`, `appsettings.{Environment}.json` | The appsettings files pruning keeps; `{Environment}` is the `EnvironmentName` the profile's `.pubxml` sets, else the profile |
| [`publish.conf`](../../configuration.md#publishconf) | `default api-prune GLOB` (list) | `appsettings*.json` | The files at the top of the API output pruning removes (unless kept) |
| [`publish.conf`](../../configuration.md#publishconf) | `default api-marker FILE`, `default ui-marker FILE` | `web.config`, `index.html` | The file each part must hold |
| [`publish.conf`](../../configuration.md#publishconf) | `step NAME on\|off` (`OpenFolder`: also `ask`) | all `on`, `OpenFolder ask` | Whether InstallDependencies, PruneAppSettings, UiRequire, VerifyMarkers and OpenFolder run when neither `--skip NAME` nor `--include NAME` is given |

## Decisions

1. Which projects publish by name?
    - Options: a `[MyProject]` section in `projects.conf` with `path API` and `path UI` lines; a `[MyProject]` section in `publish.conf` only when the project needs other values than the defaults.
    - Default: none of your own; without a project the solution near the current directory and the npm project under the git root of the picked API project (outside a repository: under the current directory) are used. A `.sln` and a `.slnx` solution are found alike.
    - More detail: [`projects.conf`](../../configuration.md#projectsconf)
2. Where should the packages go, and how are they named?
    - Options: `output-root`, `package-folder`, `api-name` and `ui-name` templates with the tokens `{Profile}`, `{Environment}`, `{Project}`, `{Part}`, `{Date}`, `{Desktop}`, `{Downloads}`, `{Dev}`, `{User}`, `{Home}`, `{MachineType}`, `{RepoRoot}`; `name-transform` for `{Profile}`. An unknown token stops the run before anything builds. `{Version}`, in these names and `zip-root` only, is the version of the part being named: the `<Version>` of the `.csproj` in `api-name`, the `version` of `package.json` in `ui-name`, never the other part's; in `output-root` and `package-folder` the API's, else the UI's. A name that uses it for a part without a version fails before that part builds.
    - Default: `~/Desktop/<Profile>-package/<Profile>-api.zip` and `<Profile>-ui.zip`.
    - More detail: [`publish.conf`](../../configuration.md#publishconf)
3. Zips or folders, flat or wrapped?
    - Options: `archive on` or `off`; `zip-layout Flat` or `Wrapped` with `zip-root`.
    - Default: flat zips.
    - More detail: [`publish.conf`](../../configuration.md#publishconf)
4. How is the UI built?
    - Options: `ui-build` in the project's section (`npm run build:{Profile}` for a UI with one script per environment), `ui-build-for PROFILE COMMAND` for one profile, `ui-install`, `ui-output`, `ui-profiles` for where the env files live. Commands are split on whitespace and run without a shell, so no `&&` or quotes.
    - Default: `npm ci`, then `npm run build -- --mode <Profile>` for a profile with an env file; a UI without env files runs its `build:<Profile>` script, else its only build script; the output is `dist`.
    - More detail: [`publish.conf`](../../configuration.md#publishconf)
5. What must a package hold?
    - Options: `api-keep` and `api-prune` for the appsettings files, `api-marker` and `ui-marker`.
    - Default: build the configuration the profile names in `LastUsedBuildConfiguration` (else `Release`) and refuse a profile whose `WebPublishMethod` is not `FileSystem`; keep `appsettings.json` and `appsettings.{Environment}.json`, remove the other `appsettings*.json`, so an `appsettings.<Profile>.local.json` at the top of the API output never ships; require `web.config` and `index.html`.
    - More detail: [`publish.conf`](../../configuration.md#publishconf)
6. Which files must the UI have before it is built?
    - Options: `ui-require FILE` lines, relative to the UI folder, for values the build bakes in from a file that is not in the repository (`ui-require env/.env.{Profile}.local`); `--skip UiRequire` for a run whose values come from the process environment.
    - Default: none. With lines, the UI of a profile that lacks a file is not built: `--part ui` fails that profile, `--part all` packages its API only, with a warning.
    - More detail: [`publish.conf`](../../configuration.md#publishconf)
7. Which steps run by default?
    - Options: `step InstallDependencies|PruneAppSettings|UiRequire|VerifyMarkers on|off`, `step OpenFolder on|off|ask`; `--skip` and `--include` override them per run, `--skip` winning.
    - Default: every step on, OpenFolder asks (nothing is asked without a terminal).
    - More detail: [`publish.conf`](../../configuration.md#publishconf)

## Where to Put Values

`Unix/config/publish.local.conf` and `Unix/config/projects.local.conf`, created when missing. In `publish.local.conf` the `default` and `step` lines go before the first section and are added after the base ones (the last line of a scalar key wins, a list key collects its lines), `-LINE` takes a base line back, and a `[MyProject]` section replaces the base section of that name whole. A project's lines of a list key replace the default list whole. `@TYPE` limits a line to machine types.

## Steps Overview

1. Add the project's folders
2. Set the names and layout
3. Set the UI build and the checks
4. Check the configuration

## Step 1: Add the project's folders

```conf
[MyProject]
path API $DEV/MyProject/src
path UI $DEV/MyProject-ui
```

In `projects.local.conf`. The API folder holds the `.csproj` whose `Properties/PublishProfiles/<Profile>.pubxml` files are the profiles; the UI folder holds the `package.json` (or a folder above it). With this, `pp MyProject` publishes both parts.

## Step 2: Set the names and layout

```conf
default output-root {Desktop}/Packages
default name-transform Kebab

[MyProject]
package-folder {Project}-{Profile}-{Date}
api-name {Profile}-api-{Version}
ui-name {Profile}-ui-{Version}
zip-layout Wrapped
```

In `publish.local.conf`. `{Version}` needs a `<Version>` in the API's `.csproj` and a `version` in the UI's `package.json`. The former `dnp` folder `~/Desktop/<Project>_<Profile>_<date>` is `archive off`, `package-folder {Project}_{Profile}_{Date}` and a bare `api-name` line.

## Step 3: Set the UI build and the checks

```conf
step OpenFolder off

[MyProject]
ui-build npm run build:{Profile}
ui-build-for my-client-test npm run build:test
ui-output build
ui-require env/.env.{Profile}.local
```

A profile the UI has no env file or script for is packaged with the API only, with a warning, and reported as partial; so is one whose UI lacks a `ui-require` file, and so is every profile of a `--part all` run that finds no UI. A `--profile` name that is not available is reported and dropped, and the others are published. A `ui-output` folder that holds no file written by this build (an earlier build's output) fails the profile. A UI with one env file per environment rather than per profile builds with `ui-build npm run build -- --mode {Environment}` and `ui-require env/.env.{Environment}.local`.

## Step 4: Check the configuration

```bash
Test-ConfigurationSchema --quiet
```

It reports a `publish.conf` section that is no project of `projects.conf`, and an unknown `default` key, `step` name or section key.

## Verification

```bash
Test-ConfigurationSchema --quiet
cat Unix/config/publish.local.conf
grep -n -A3 '^\[MyProject\]' Unix/config/projects.local.conf
```

## Complete Example

`Unix/config/projects.local.conf`:

```conf
[MyProject]
path API $DEV/MyProject/src
path UI $DEV/MyProject-ui
```

`Unix/config/publish.local.conf`:

```conf
default output-root {Desktop}/Packages
default name-transform Kebab
step OpenFolder off

[MyProject]
package-folder {Project}-{Profile}-{Date}
api-name {Profile}-api-{Version}
ui-name {Profile}-ui-{Version}
zip-layout Wrapped
ui-build npm run build:{Profile}
ui-build-for my-client-test npm run build:test
ui-output build
ui-require env/.env.{Profile}.local
api-keep appsettings.json
api-keep appsettings.{Environment}.json
```

## Related

- [`Publish-Project` in the Helper module reference](../../modules/Helper.md#publish-project)
- [Helper configuration guides](README.md)
- [FoundationConfigurator](../../foundation-configurator.md)
