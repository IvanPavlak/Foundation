# NpmRunBuild

Builds the UI part of a deployment package (alias `nrb`): [Publish-Project](Publish-Project.md) `--part ui`, writing `~/Desktop/<Profile>-package/<Profile>-ui.zip` and keeping the API archive there.

> [!NOTE]
> Every value on this page belongs in the `.local.conf` overlay of its file
> (`Unix/config/NAME.local.conf`), never in the base `NAME.conf` a generic clone ships. See
> [Base and overlay](../../configuration.md#base-and-overlay).

## Configuration Keys

| File | Line | Default (base) | What it controls |
| ---- | ---- | -------------- | ---------------- |
| [`projects.conf`](../../configuration.md#projectsconf) | `path UI DIR` | none | The UI folder of `NpmRunBuild MyProject`; without a project the npm project under the current directory's git root is used |
| [`publish.conf`](../../configuration.md#publishconf) | `default ui-install COMMAND`, `default ui-build COMMAND`, `ui-build-for PROFILE COMMAND...` | `npm ci`, `npm run build -- --mode {Profile}`, none | The install (once per run) and the build |
| [`publish.conf`](../../configuration.md#publishconf) | `default ui-output DIR`, `default ui-marker FILE` | `dist`, `index.html` | The folder the build writes and the file it must hold |
| [`publish.conf`](../../configuration.md#publishconf) | `default ui-profiles GLOB`, `default ui-exclude NAME` (lists) | `env/.env.*`, `.env.*`; `e2e`, `docs` | Where the env files (the profiles) are, and the folders the npm search skips |
| [`publish.conf`](../../configuration.md#publishconf) | `default output-root PATH`, `default package-folder NAME`, `default ui-name NAME`, `default archive on\|off` | `{Desktop}`, `{Profile}-package`, `{Profile}-ui`, `on` | Where the UI output goes, its name, a zip or a folder |
| [`publish.conf`](../../configuration.md#publishconf) | `default ui-require FILE` (list) | none | Files the UI must have before it is built, relative to the UI folder; a profile that lacks one fails with the missing names before the install |
| [`publish.conf`](../../configuration.md#publishconf) | `step InstallDependencies\|UiRequire\|VerifyMarkers\|OpenFolder STATE` | `on`, `on`, `on`, `ask` | The steps of the UI part |

Every other key is on [Publish-Project](Publish-Project.md).

## Decisions

1. How is the UI built for a profile?
    - Options: the default `npm run build -- --mode {Profile}` with an env file per profile; `ui-build npm run build:{Profile}` in the project's section for one script per environment; `ui-build-for PROFILE COMMAND` for one profile. Commands are split on whitespace and run without a shell.
    - Default: a profile with an env file builds with `--mode`; a UI without env files runs its `build:<Profile>` script, else its only build script, else asks which one.
    - More detail: [`publish.conf`](../../configuration.md#publishconf)
2. Where does the build write, and what must it hold?
    - Options: `ui-output DIR`, `ui-marker FILE`.
    - Default: `dist` holding `index.html`.
    - More detail: [`publish.conf`](../../configuration.md#publishconf)
3. Which files must be there before the build?
    - Options: `ui-require FILE` lines with the tokens `{Profile}`, `{Environment}` (the profile in an `nrb` run), `{Project}` and `{Date}`; `--skip UiRequire` for one run.
    - Default: none.
    - More detail: [`publish.conf`](../../configuration.md#publishconf)

## Where to Put Values

`Unix/config/publish.local.conf` (and `projects.local.conf` for the `path UI` line), created when missing: `default` and `step` lines before the first section are added after the base ones, a `[MyProject]` section replaces the base one whole, `-LINE` takes a base line back, `@TYPE` limits a line to machine types.

## Steps Overview

1. Add the UI folder
2. Set the build
3. Check the configuration

## Step 1: Add the UI folder

```conf
[MyProject]
path UI $DEV/MyProject-ui
```

In `projects.local.conf`.

## Step 2: Set the build

```conf
[MyProject]
ui-build npm run build:{Profile}
ui-output build
```

In `publish.local.conf`, for a UI with `build:<Profile>` scripts and a `build` output folder.

## Step 3: Check the configuration

```bash
Test-ConfigurationSchema --quiet
```

## Verification

```bash
Test-ConfigurationSchema --quiet
cat Unix/config/publish.local.conf
```

## Complete Example

`Unix/config/publish.local.conf`:

```conf
default ui-install npm install
step InstallDependencies on

[MyProject]
ui-build npm run build:{Profile}
ui-build-for my-client-test npm run build:test
ui-output build
ui-require env/.env.{Profile}.local
```

## Related

- [`NpmRunBuild` in the Helper module reference](../../modules/Helper.md#npmrunbuild)
- [Helper configuration guides](README.md)
- [FoundationConfigurator](../../foundation-configurator.md)
