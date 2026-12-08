# Helper Module Configuration Guides

General helpers: search, translation, the command reference, the colour palette, countdowns,
backups, project runs, deployment packages and the .NET/npm shorthands; see [the module reference](../../modules/Helper.md).

## Configurable Commands

| Command | Configuration files | Guide |
| ------- | ------------------- | ----- |
| `Clear-OldBackups` | `backups.conf` | [Clear-OldBackups](Clear-OldBackups.md) |
| `DotnetPublish` | `publish.conf`, `projects.conf` | [DotnetPublish](DotnetPublish.md) |
| `Get-VideoTranscript` | `transcript.conf` | [Get-VideoTranscript](Get-VideoTranscript.md) |
| `Invoke-GoogleTranslate` | `translate.conf` | [Invoke-GoogleTranslate](Invoke-GoogleTranslate.md) |
| `List-Functions` | `list-functions.conf` | [List-Functions](List-Functions.md) |
| `Loading-Spinner` | `spinners.conf` | [Loading-Spinner](Loading-Spinner.md) |
| `NpmRunBuild` | `publish.conf`, `projects.conf` | [NpmRunBuild](NpmRunBuild.md) |
| `Publish-Project` | `publish.conf`, `projects.conf` | [Publish-Project](Publish-Project.md) |
| `Run-Project` | `projects.conf`, `docker.conf` | [Run-Project](Run-Project.md) |

## Commands With No Configuration

[Countdown](Countdown.md), [DotnetBuildAndRun](DotnetBuildAndRun.md),
[DotnetRun](DotnetRun.md), [Find-Item](Find-Item.md),
[Get-RepositoryPath](Get-RepositoryPath.md), [List-AvailableColors](List-AvailableColors.md),
[NpmInstallAndStart](NpmInstallAndStart.md),
[Show-Image](Show-Image.md)

## Related

- [All configuration guides](../README.md)
- [Configuration](../../configuration.md)
