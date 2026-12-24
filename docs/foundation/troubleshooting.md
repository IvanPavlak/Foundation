# Troubleshooting on a Mac

Common problems of Foundation on a Mac, by area, each with its fix. Every command also writes a
session log, with what the package tools of `Upgrade-All` and Bootstrap printed (`Get-LogPath` prints the newest, `Get-LogPath --errors` the error log), and a
`Bootstrap` run keeps a transcript in `~/Desktop/BootstrapLog_<yyyy-MM-dd_HH-mm-ss>.log`: start
there when a message scrolled away.

## Bootstrap and Homebrew

### "bash 3.2.57 is too old for Foundation"

**Problem:** A command stops with `bash 3.2.57 is too old for Foundation (needs 4.4+)`.

**Solution:** Every module command needs bash 4.4+, which the HomebrewBash step installs; only
`Unix/bootstrap.sh` and `bootstrap-first-run` run on the stock bash. Run `brew install bash` (or
`Bootstrap --only HomebrewBash`), then open a new terminal so Homebrew's `bin` comes first on PATH.

### bootstrap.sh stops at the Command Line Tools

**Problem:** `Unix/bootstrap.sh` opens the Command Line Tools installer and exits.

**Solution:** By design: git, clang and the rest of the toolchain come with them and nothing can
continue without. Finish the installer, then run `Unix/bootstrap.sh` again.

### brew bundle refuses a third-party tap

**Problem:** The Packages step (or `brew bundle` by hand) refuses an entry from a third-party tap
until it is trusted.

**Solution:** Homebrew 7 keeps the trust list in `$XDG_CONFIG_HOME/homebrew/trust.json` when that
variable is set (the shared rc sets it) and in `~/.homebrew/trust.json` otherwise. The Packages
step trusts every `trust TYPE NAME` line of `bootstrap.conf`'s `[Packages]` section in both (the
base file trusts AeroSpace's cask), so `brew` works the same from the bootstrap and from a
terminal. For a tap of your own, add its line to `[Packages]` of `bootstrap.local.conf` (copy the
base section's lines too: an overlay section replaces the base one whole), then rerun
`Bootstrap --only Packages`.

### An App Store app was skipped

**Problem:** The Packages step warns `App Store app <id> skipped - sign in to the App Store app`.

**Solution:** `brew bundle` installs only App Store apps the Apple Account already got, so the
step runs `mas get` for each `mas` line first. That needs an Apple Account signed in to the App
Store app itself (iCloud is not enough), which no script can do; an app that cannot be got is left
out (`HOMEBREW_BUNDLE_MAS_SKIP`) and the rest still installs. Sign in through App Store > Sign In,
then run `Bootstrap --only Packages`.

### A download or disk image mount failed

**Problem:** `brew bundle` fails on a cask with a failed download or `hdiutil: Resource busy`.

**Solution:** The Packages step already retries with one more `brew bundle` pass, which installs
only what is still missing. When the retry fails too, run `Bootstrap --only Packages` again later.

### A cask's kernel extension or an unverified app is blocked

**Problem:** An app installed by a cask does not start (VeraCrypt without macFUSE, or DBeaver,
whose signer Homebrew could not verify).

**Solution:** Still manual, once per Mac: approve the kernel extension under System Settings >
Privacy & Security (the Permissions step of `--with-initial-setup` opens that pane), and use
"Open Anyway" there for the unverified app.

### Steps were skipped for lack of administrator rights

**Problem:** Bootstrap warns `No administrator rights - the steps that need them are skipped` and
exits with status 1 although no step failed.

**Solution:** The password is asked once, and only when an enabled step needs root (Power,
Spotlight, Firewall, SoftwareUpdate, Rosetta, DotnetSdks, RenameMachine; Packages and AiArtifacts
for their root parts). A refused or cancelled prompt skips those steps. Rerun `Bootstrap` (or
`Bootstrap --only` the skipped steps) from an administrator account and answer the prompt.

### InitializeConfiguration, RenameMachine or Permissions did not run

**Problem:** A plain `Bootstrap` run lists these steps as off although `bootstrap.conf` turns them on.

**Solution:** They run only with `--with-initial-setup` (or when `--only` names them):
`Bootstrap --only Permissions` reopens the permission panes, `Bootstrap --only InitializeConfiguration`
asks the identity and paths again.

### RepositoryUpdate fails: a scope name is no group

**Problem:** The RepositoryUpdate step reports a `repository-scope` name that is no
`repositories.conf` group, updates nothing and fails.

**Solution:** The scope takes group names only (or `All`). Put the repositories to update in a group
of their own in `repositories.local.conf` and name that group.

### A repository's tracked git hook does not run

**Problem:** A repository whose `repositories.conf` line carries `hooks=FOLDER` commits without running its `pre-commit` (or another hook), or `Update-Repositories --quiet` ends that repository's line with a hooks note.

**Solution:** Run `Get-RepositoryHooks`: it lists every marked repository with the folder configured, the `core.hooksPath` its clone has and a state. `NotSet` or `Different`: run `Update-Repositories NAME`, which sets it. `MissingFolder` (the note `hooks folder [FOLDER] missing`): the checked-out branch has no such folder, or the word is misspelled; nothing is created for you, so check out a branch that has it or correct the line. `Active, not executable: NAME` (the note `hooks not executable: NAME`): git skips a hook file without the executable bit, and Foundation never changes the mode of a tracked file; fix it in the repository with `git update-index --chmod=+x FOLDER/NAME` and commit. `hooks path [VALUE] was set by hand, left alone` appears once, after the word was removed from a line while the clone held another value than the one Foundation wrote: clear it yourself with `git config --local --unset core.hooksPath` if it should go. A repository without `hooks=` on its line is never touched, even when it contains a hooks folder.

### The Obsidian vault was not found

**Problem:** The ObsidianSettings step warns `Obsidian vault not found`.

**Solution:** The vault is not cloned yet (cloning into a folder that already holds `.obsidian`
would fail, so the step waits). Clone it (the RepositoryUpdate step, or `Update-Repositories`),
then run `Bootstrap --only ObsidianSettings`.

### Git asks for a password and GitHub rejects it

**Problem:** `git push`, `git pull` or the Obsidian Git plugin asks for a password, and GitHub
answers that password authentication is not supported.

**Solution:** Git authenticates through the GitHub CLI: run `gh auth login` once. The helper comes
from `Git/Unix/gitconfig.local`, which chezmoi links to `~/.gitconfig.local`; check the link with
`readlink ~/.gitconfig.local` (see [Git credentials](README.md#git-credentials)).

### npm install answers 401 Unauthorized from npm.pkg.github.com

**Problem:** `npm install` stops with `E401` and `authentication token not provided` for a
private scoped package (`@my-org/...`), and the scripts that need the installed packages then fail
with `command not found`.

**Solution:** npm has no token for GitHub Packages. Run `Configure-NpmConfig` (or turn the
NpmConfig step on) with a classic personal access token that has `read:packages`; with an org that
enforces SAML SSO, also authorize the token for the org on GitHub. Do not run `npm config set
//npm.pkg.github.com/:_authToken TOKEN`: npm writes its own command line, the token included, into
the debug log under `~/.npm/_logs/`.

### A new command is "not found" or its Bootstrap step fails to start

**Problem:** A command under `Unix/modules/<Module>/bin` is on disk, but the shell answers
`command not found` (or `permission denied` by path), and the Bootstrap step that runs it fails.

**Solution:** The file was committed from Windows, which records it as mode `100644`, so the Mac
checkout has no execute bit. Run `chmod +x` on it and `git update-index --chmod=+x` on the same
path, then commit the mode change. The `commands` suite (`Run-Tests commands`) fails on any command
git does not track as executable.

## chezmoi

### A Mac Keeps Its Old Machine Type After machines.conf Changes

**Problem:** The machine type in `Unix/config/machines.conf` (or its `.local.conf` overlay) was
changed, but `chezmoi apply` still links the old type's files, for example
`~/.config/fastfetch/config.jsonc` to `config_Laptop.jsonc` on a Work Mac. A
`chezmoi: warning: config file template has changed, run chezmoi init to regenerate config file`
line may appear as well.

**Cause:** `chezmoi init` asks for the machine type once and saves the answer as `machineType` in
`~/.config/chezmoi/chezmoi.toml`. Every later `chezmoi init` reuses that answer, so the `host` line
is only the default for the first question. The warning only means the template changed since the
last init, and a plain `chezmoi init` keeps the saved type.

**Solution:** Ask both questions again, answer the new type, then apply:

```bash
chezmoi init --prompt
chezmoi apply
```

`chezmoi data` shows the `machineType` in effect.

### chezmoi applied nothing: a backup failed

**Problem:** `Unix/bootstrap.sh` or Bootstrap's Dotfiles step stops before `chezmoi apply` after a
`Backup of <path> failed` line.

**Solution:** A real file or folder sat where a link goes and could not be copied into
`Backups/Unix/SymbolicLinks/Dotfiles.<path>/`; nothing is applied over an original without a
backup. Free disk space or fix the permissions the message names, then rerun. `Unix/bootstrap.sh
--dry-run` lists what would be backed up. See [Backups on a Mac](backups.md).

### A machine type warning names a type that does not exist

**Problem:** Every command warns once that the machine type is no `type` line of `machines.conf`.

**Solution:** The type came from `FOUNDATION_MACHINE_TYPE`, a `host` line or `MACHINE_TYPE` (the
warning names which) and has a typo, or its `type` line is missing. Fix the source, or add
`type MyType` to `machines.local.conf`; `Test-ConfigurationSchema` lists every such problem. See
[Machine type](README.md#machine-type).

## Workspaces

The workspace problems (AeroSpace not answering, the Accessibility and Automation permissions,
layout verification, browser windows, WezTerm tabs) are on
[macOS Workspaces: Troubleshooting](macos-workspaces.md#troubleshooting).

### A Templated Workspace Opens Nothing

**Problem:** `w MyRepo` prints `workspaces.conf [MyRepo]: <problem>` (an unknown template, a
variable without a value, an unknown placeholder, an ambiguous override) and
`Workspace [MyRepo] not opened`.

**Solution:** The workspace is a `template NAME` section of `workspaces.conf` and its template a
section of `workspace-templates.conf`. Nothing is expanded at load: a workspace that cannot be
expanded opens nothing, on purpose. Fix what the message names (`set` lines for variables,
`replace` / `drop` / `add` lines for overrides, `:ID` for an action id), then check with
`Test-ConfigurationSchema`, which lists the same problems. See
[workspace-templates.conf](configuration.md#workspace-templatesconf).

### Project tabs open in a new window

**Problem:** `Open-ProjectTerminals` (or a workspace) opens the project tabs in a new WezTerm window
instead of the one the command was typed in.

**Solution:** The tabs join the window by its WezTerm window id, which the command has only when it
runs in a WezTerm pane. An app started from WezTerm (VS Code, the Claude app) inherits
`WEZTERM_PANE`, so the variable counts only when that pane's tty is the command's own terminal.
Run the command in a WezTerm tab.

## Shell

### A leftover zsh fills RAM and swap

**Problem:** macOS runs out of application memory with little open. `ps -axo pid,ppid,rss,command
-m` shows a `-zsh` at the top whose parent is another `-zsh` with no terminal (`??`) and parent
PID 1, and the kernel log has `memorystatus: killing zsh [PID] due to low-swap`.

**Solution:** That is a completion worker of zsh-autocomplete left behind by a closed terminal:
the plugin forks a worker and a helper zsh on a pseudo-terminal of its own for every key, and once
the completion runs long nothing stops them. The shared rc no longer loads zsh-autocomplete, so a
new terminal starts none; `kill PID` ends one left over from an older shell. Should the plugin come
back, `Unix/shell/autocomplete-guard.zsh` is the hard limit made for it: sourced right after the
plugin, it kills a worker still running after 10 seconds with its helper. To catch one still
running, `sample PID 3` shows what it is doing.

## Helpers

### A command reports a missing tool but does not offer to install it

**Problem:** A command stops with `NAME is not installed => brew install NAME` and never asks whether to install it.

**Solution:** The question is only asked when `Unix/config/external-tools.conf` says `mode ask`, the tool has a `tool NAME brew|cask PACKAGE` line there, brew is installed, and a terminal can answer: a script, a scheduled run or a pipe that feeds the input gets the message alone. When a command misses several tools and one of them has no `tool` line, none is offered. Run the brew command the message names, or add the line to `external-tools.local.conf`; see [external-tools.conf](configuration.md#external-toolsconf).

### A menu lists everything and ignores the arrow keys

**Problem:** A command shows its menu without the `Up/Down move` line, and an arrow key prints `^[[A` instead of moving.

**Solution:** The menu fell back to typed answers, which work as always: type a number or a name. It does that when its output goes through a pipe (during the Bootstrap run, whose output is also written to a transcript, or after `2>&1 |`), in a window smaller than 20 columns by 8 rows, with `TERM` unset or `dumb`, and in a terminal that does not answer when it is asked for the cursor position (the menu then comes up a second late). Make the window larger or run the command directly in the terminal.

### A resize leaves part of an old menu above the menu

**Problem:** After the window was made lower or narrower while a menu was open, rows of the old menu stand above the current one.

**Solution:** Rows a terminal moved into its scrollback cannot be changed by any program. It happens in a window lower than the menu, and in tmux, which moves rows into its history on a resize and does not bring them back. The menu in view is the right one; `clear` removes the rest.

### A tool was installed but the command still stops

**Problem:** After a Yes, brew finishes and the command ends with `NAME was installed but is not on PATH`.

**Solution:** The formula installed a program under another name, or into a folder that is not on PATH. `brew list FORMULA` shows what it installed; the NAME of the `tool` line must be the executable the command looks for. Open a new terminal and run the command again once `command -v NAME` finds it.

### transcript fails with "HTTP Error 429" or the site refuses the captions

**Problem:** `transcript URL` stops with `Could not fetch the [en] captions` or `Could not read the video`, followed by yt-dlp's own error, often `HTTP Error 429: Too Many Requests`.

**Solution:** The site changed what it expects from a client or is throttling this address, and the installed yt-dlp is behind: update it with `brew upgrade yt-dlp` and try again a little later. For this site yt-dlp may also need a JavaScript runtime, which `brew install deno` provides. `yt-dlp --list-subs URL` shows whether yt-dlp can reach the captions at all, outside Foundation.

## Startup tasks

The tasks of `startup.conf`; the walkthrough is
[Invoke-StartupTasks](guides/workflow/Invoke-StartupTasks.md).

### A sign-in task cannot control another app

**Problem:** A task started at sign-in that drives AeroSpace windows or a browser (`Open-Workspace`,
`Open-Browser`) does nothing in those apps, and the log names AppleScript error -1743 ("Not
authorized to send Apple events").

**Solution:** macOS refuses the Automation consent to a process with no window, and the LaunchAgent
that runs the sign-in tasks has none. Give the task `window tab`: it then runs in a WezTerm tab of
the `FoundationStartup` window, which holds the terminal's own Automation permission. Only commands
that script no other app (`Update-Repositories`, a backup) can run `window hidden`.

### A sign-in task did not run

**Problem:** A task with the SignIn trigger was added, but nothing ran when the Mac started, or
nothing ran at the last sign-in.

**Solution:** Nothing runs before you sign in: the tasks start with your session, never at boot or
on the lock screen. The agent behind them is written by `Set-StartupTasks` (Bootstrap's StartupTasks
step) only once the first task with that trigger exists, and macOS loads it at the next sign-in,
not when it is written. Check it, then load it now to try it without signing out (that runs the
sign-in tasks at once):

```bash
Set-StartupTasks --list
Invoke-StartupTasks --trigger SignIn --dry-run
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/foundation.StartupTasks-SignIn.plist
launchctl print gui/$(id -u)/foundation.StartupTasks-SignIn
```

Once loaded, `launchctl kickstart gui/$(id -u)/foundation.StartupTasks-SignIn` runs it again. A task
that is disabled, out of this Mac's scope (`machine`, `host`) or not valid needs no agent, and
`--list` then shows none.

### A task runs again in every new terminal

**Problem:** A TerminalOpen task with `frequency once-per-day` (or `interval`) runs in each terminal
you open, not once.

**Solution:** Only a run that succeeded counts for the frequency, so a task that failed is due again
at the next trigger. A task fails when its command exits non-zero, and some commands do that on
purpose: `Update-Repositories` exits 1 when a repository needs attention. When that should not fail
the task, append `|| true` to its command:

```conf
[RepositoryUpdate]
command   Update-Repositories --all --no-clone --quiet || true
```

A task skipped because its condition is not met (offline, for `requires Network`) is tried again by
a new shell after 300 seconds, not at once. `Invoke-StartupTask NAME --dry-run` says whether the
task would run now and why not.

### Reading what the sign-in run did

**Problem:** A sign-in task failed or never showed a tab, and the failure report tab is gone.

**Solution:** The sign-in run has no window. What the agent itself printed (an error before any
task started, a missing bash) is in `.startup-agent-SignIn.log` in the log folder; each task's
result line, and the output of a hidden task, is in the session log of that run (the newest is
`Get-LogPath Invoke-StartupTasks`; a terminal-open run writes one too); the last failure report is
`.startup-report-SignIn.txt`. All three are in the log folder:

```bash
log_dir=$(Get-LogPath --directory)
cat "$log_dir/.startup-agent-SignIn.log"
cat "$log_dir/.startup-report-SignIn.txt"
less "$(Get-LogPath Invoke-StartupTasks)"
ls -la "$log_dir"/.startup-task-*
```

`.startup-task-NAME.stamp` is the time of the last successful run; delete it to make the task due
now.

## Docker

### Docker Desktop shows "An unexpected error occurred" when it is stopped

**Problem:** `DockerWizard --stop`, `Open-Docker --stop` or Kill-All stops the containers, then
Docker Desktop shows "the Docker Desktop VM stopped unexpectedly: the virtualization process exited
without being asked to" with Reset to factory defaults and Quit, and the command waits on "Waiting
for Docker Desktop to quit".

**Solution:** Nothing is broken: click Quit. The stop quits Docker Desktop through
`docker desktop stop`, its own shutdown; the dialog comes from an Apple Event quit, which Foundation
falls back to only when `docker desktop stop --help` fails (a Docker Desktop older than 4.37, or a
`docker` on PATH that is not Docker Desktop's: `command -v docker` should lead into
`/Applications/Docker.app` or `~/.docker/bin`). Update Docker Desktop. Docker's own log says which
shutdown ran: `grep -E 'shutdown requested|stopped unexpectedly'
~/Library/Containers/com.docker.docker/Data/log/host/com.docker.backend.log`.

### Docker Desktop's PATH block keeps coming back into bash_profile

**Problem:** `Unix/shell/bash_profile` (and `~/.zprofile`) start with "The following lines were
added by Docker Desktop to add commands to your PATH" again after every start of Docker Desktop, and
`Run-Tests` lint fails on `bash_profile` (SC2148).

**Solution:** Docker Desktop installs its tools in user mode (`~/.docker/bin`) and adds that folder
to PATH through the shell profiles at every start; `~/.bash_profile` is a link into the repository.
Put `cli-install system` in `Unix/config/docker.local.conf` and run `Configure-DockerDesktop` (or
the DockerDesktop step): Docker Desktop then links its tools into `/usr/local/bin`, asking for the
administrator password once, and writes no PATH block. Remove the old block from `~/.zprofile` by
hand and restore `Unix/shell/bash_profile` from git. `~/.docker/bin` stays on PATH through
`shellrc.sh` for a Mac that keeps user mode.

## AI

The deployment itself (paths, steps, verification) is on [AI on a Mac](ai.md).

### An Artifact Is Not Deployed

**Problem:** A skill, rules item, prompt or agent sits under `AI/` but `Deploy-AiArtifacts` does not
link it, or links another one of the same name.

**Solution:** `List-AiArtifacts --list-discrepancies` names what is missing. The usual causes:

1. Its source folder is not read: only `own`, `foundation`, `example` and the vendored
   `[sections]` of `ai-artifacts.conf` are (WinuX's `winux` folder never is on a Mac). Move the item
   into `own`.
2. Another source carries the same name: the first in precedence wins (own, checkout sources,
   foundation, example, vendored sources, manifest rows), with a `Duplicate ...` warning. Rename
   one, or `exclude KIND/SOURCE/NAME` the one you do not want.
3. An `exclude` line names it, or the AI profile's `include` lines name other items of its kind.
4. A manifest row: `... is not fetched yet` means its clone is not in the cache (run
   `Update-AiArtifacts NAME`; the first deploy fetches every missing pin itself, one
   `[NAME] fetching OWNER/REPO@REF` line each, which takes a while but is never repeated); a row whose scope does not name the machine's profile is skipped on
   purpose; a `repo:NAME` row goes into that repository's `.claude/skills/`, not the harnesses.
5. No harness of the `deploy` line takes that kind, or the item has none of the files the
   destination names (`codex.toml` for Codex agents, for instance): add the variant to the item.
6. A rules item: only the `use rules NAME` line's item is linked (the AI profile's `rules` line
   when there is one), and the last such line wins.

### Test-AiProfile Reports A Mismatch

**Problem:** `Test-AiProfile` exits 1.

**Solution:** each error line names its cause:

1. `signed in to another organization`: Claude Code's login belongs to another Plan. Run
   `Initialize-AiProfile` (or `/login` in Claude Code) and pick the organization the profile's
   `plan` line names; every open session keeps its old login until it restarts.
2. `The managed settings ... pin [...]` or `are not deployed`: run `Deploy-AiArtifacts`; the copy is
   rewritten whenever its rendering differs.
3. `... is set in ...`: a pay-per-use credential would bypass the Plan. Remove the line from that
   file (or `launchctl unsetenv NAME`) and open a new shell.
4. `AI profile: ... is no section`: `FOUNDATION_AI_PROFILE` or a `host` line names a profile that
   `ai-profiles.conf` does not define; `Test-ConfigurationSchema` reports it too. When the line
   names the switch file, the profile `Switch-AiProfile` set was renamed or removed since: run
   `Switch-AiProfile --reset`, or `Switch-AiProfile PROFILE` with one that exists.
5. The profile line says `picked by switched` on a Mac that should follow its `host` line: an
   earlier `Switch-AiProfile` is still in effect; `Switch-AiProfile --reset` undoes it.

### A Mod Does Not Appear In Claude Code

**Problem:** `Deploy-AiArtifacts` ran, but a new Claude Code session shows no band, pane or status entry
from the mod.

**Solution:**

1. Confirm the link, the settings key and that the CLI accepts the mod:

    ```bash
    ls -l ~/.claude/mods
    python3 -c 'import json,os; print(json.load(open(os.path.expanduser("~/.claude/settings.json")))["env"]["CLAUDE_CODE_PLUGIN_DIRS"])'
    claude plugin validate ~/.claude/mods/my-mod
    ```

2. Claude Code reads `CLAUDE_CODE_PLUGIN_DIRS` when a session starts: close and reopen the session
   (and quit and reopen the desktop app for its Code tab).
3. If the key is missing although `Deploy-AiArtifacts` set it, something rewrote `settings.json`
   without it (a manual edit or another tool). Run `Deploy-AiArtifacts --kind mods` again; it only
   rewrites that one key.

### A Marketplace Plugin Is Installed But Draws Nothing

**Problem:** `claude plugin install <plugin>@<marketplace>` reports the plugin installed and
enabled (and `Deploy-AiMarketplaces` reports it installed), yet a new session shows nothing from it.

**Solution:** Claude Code 2.1.286 loads hooks modules only when `CLAUDE_CODE_ENABLE_FUNCTION_HOOKS`
is `1`, read from the `env` block of `~/.claude/settings.json`; a plugin cannot set it for itself.
Check `claude --version`, then add the line to the marketplace's section of
`ai-marketplaces.local.conf` and run `Deploy-AiMarketplaces` (or `Bootstrap --only AiMarketplaces`):

```
[my-marketplace]
repository  MyOrg/MyMarketplace
plugins     my-plugin
env         CLAUDE_CODE_ENABLE_FUNCTION_HOOKS 1
```

Start a new session, or run `/reload-plugins` in an open one. Claude Code 2.1.287 and later ignore
the variable, so the line can go once every copy on the Mac is that new.

### A Marketplace Plugin Ignores Its Options

**Problem:** The options under `pluginConfigs.<plugin>@<marketplace>` are set, yet the plugin draws
with its defaults; `Deploy-AiMarketplaces` may warn that the plugin `is installed from its
marketplace and also loaded from` a folder.

**Solution:** A folder holding the same plugin is listed in `env.CLAUDE_CODE_PLUGIN_DIRS`, usually
a development clone added by hand, so Claude Code loads it twice and the folder copy reads
`pluginConfigs.<plugin>` instead. Remove that entry from the `env` block of
`~/.claude/settings.json`, start a new session, and load a clone only for development with
`claude --plugin-dir <clone>`. An option that is still ignored may have the wrong type: an `option`
value is JSON when it parses, so write `true`, not `"true"` (a string).

### "Claude Code CLI (claude) not found on PATH" Or "claude plugin validate failed"

**Problem:** `Deploy-AiArtifacts` warns that mods are deployed but cannot be used yet.

**Solution:** The links and the settings key are in place; the warning is about the CLI only.
Install the Claude Code CLI (`brew install --cask claude-code`, or its line in `Brewfile.local`) or
update it: an older CLI that predates the mod API rejects a mod it cannot load. When the CLI is
current and validation still fails, run `claude plugin validate <mod folder>` to see what it
refuses, and fix the mod upstream.

### settings.json Could Not Be Parsed

**Problem:** `Deploy-AiArtifacts` or `Deploy-AiMarketplaces` reports `Could not parse ~/.claude/settings.json - left untouched`.

**Solution:** The file is not valid JSON, usually a trailing comma or a comment added by hand. Fix
it (Claude Code refuses an invalid settings file too), then run the command again. A file it cannot
read is never overwritten, so nothing was lost.

### The managed settings were not linked

**Problem:** `Deploy-AiArtifacts` reports `SKIPPED /Library/Application Support/ClaudeCode/managed-settings.json`.

**Solution:** That path is root-owned and linked through sudo (the `+managed-settings` hook of the
`claude-code` harness). Run `Deploy-AiArtifacts` (or `Bootstrap --only AiArtifacts`) from an
administrator account and answer the password prompt. When the line says its backup failed, a file
there could not be copied into
`Backups/Unix/SymbolicLinks/AiArtifacts.rules.<Name>.managed-settings.json/`: fix what the error
names and rerun.

### An MCP Server Is Listed but Its Tools Are Missing

**Problem:** `Deploy-AiMcpServers` reports the server added or already configured and `claude mcp list` lists it, yet a new session has none of its tools, or the list says it needs authentication.

**Solution:** The configuration carries the server, not its credentials. An OAuth server needs the sign-in once per machine and app, because the tokens stay in the keychain: `/mcp` in Claude Code, `codex mcp login <name>` for Codex. A `bearer-token-env` server needs that variable exported where the app starts (your shell profile, then a new terminal; restart the desktop app). The same gotchas on Windows, and why a hand-added option of a Codex table is replaced, are on WinuX's [Troubleshooting](https://ivanpavlak.github.io/WinuX/#/winux/reference/troubleshooting?id=ai-mcp-server-issues).
