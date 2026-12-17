<!-- reference: module unix Git -->

# Git

Git shorthands and repository cloning and updating.

Manifest: [`Unix/modules/Git/module.conf`](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/module.conf). One entry per command, alphabetical; the bullet block right under each heading is the parsed part.


`git-obsidian` (a POSIX helper of this module, the Git-Obsidian of Windows) commits and pushes the
**vault** repository - the notes. The vault's `.obsidian` settings are not in it: `.obsidian` is a
symlink into the settings folder the `settings` line of `obsidian.conf` names (linked by
Bootstrap's ObsidianSettings step), so settings changes are committed with the repository that holds
that folder.
It runs in its own process, so the shell always stays in the folder it was called from: there is
no `end-location` setting like the Windows `Obsidian.GitEndLocation`. A vault that is not set,
missing or not a git repository stops it before any git command; `git-obsidian --help` (or `-h`)
only prints its usage, and any other argument is refused, so neither commits nor pushes.

## [Get-RepositoryHooks](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/Get-RepositoryHooks)

- **Description:** Lists every repository line of `Unix/config/repositories.conf` that carries `hooks=FOLDER`, in file order and each folder once, with the folder configured, the `core.hooksPath` found in the clone's own configuration and a state: `Active` (the value is the configured folder; the hook files git skips for lack of the executable bit are named after it), `NotSet` (no value yet) and `Different` (another value), both set by the next Update-Repositories, `MissingFolder` (the folder is not in the clone: a branch without it, a typo), `Invalid` (the folder is absolute or leaves the repository), `NotCloned`, `NotConfigured` (the line has no folder on this machine) and `NotARepository`. A clone whose hooks path an earlier run set and whose line no longer carries the word is listed as `Stale`: the next Update-Repositories of that repository removes the value it set. Read-only: it writes no git configuration and no state, and its exit status is 0 whatever it lists. The twin of the Windows `Get-RepositoryHooks`. A flag it does not know is an error.
- **Usage:** `Get-RepositoryHooks`

## [Git-Diff](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/Git-Diff)

- **Description:** `git diff HEAD`.
- **Usage:** `Git-Diff`
- **Alias:** `gdf`

## [GitBranch](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/GitBranch)

- **Description:** Lists all branches with their last commit, or creates BRANCH. The Windows `-BranchName` names the branch too; a flag it does not know is an error.
- **Usage:** `GitBranch [BRANCH | --branch-name BRANCH]`
- **Alias:** `gb`

## [GitBranchDeleteAndPrune](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/GitBranchDeleteAndPrune)

- **Description:** Deletes local branches with `git branch -d` and prunes stale `origin` refs. `git branch -d` refuses a branch that is not fully merged into its upstream or HEAD (a squash-merged branch included): the refused ones are named and offered once for `git branch -D`, Enter meaning No (without a terminal they are kept). `--force` deletes with `-D` straight away and asks nothing. The Windows `-BranchName` and `-Force` work too, and `a, b` names several branches as in PowerShell; a flag it does not know (`-WhatIf` included) is an error and nothing is deleted. Without a branch it lists the local branches (the checked-out one left out) in a menu that takes one or more by number or name, and Enter deletes nothing and exits 0; without a terminal the menu cannot be answered and the command fails, deleting nothing. Each branch is deleted on its own and `origin` is pruned once, only when at least one was deleted. Exit status 1 when a branch was not deleted.
- **Usage:** `GitBranchDeleteAndPrune [BRANCH... | --branch-name BRANCH...] [--force]`
- **Alias:** `gbd`

## [GitMergeM](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/GitMergeM)

- **Description:** Merges master (or main) into the current branch.
- **Usage:** `GitMergeM`
- **Alias:** `gmm`

## [GitPull](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/GitPull)

- **Description:** `git pull`, arguments passed through.
- **Usage:** `GitPull [ARGS...]`
- **Alias:** `gp`

## [GitStatus](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/GitStatus)

- **Description:** `git status` with the `status-arguments` of `git.conf` (the Windows `GitStatusArguments`; `--short` without a line, a bare `status-arguments` line runs a plain `git status`, `@TYPE` per machine type). Arguments given on the call replace the configured ones entirely, as on Windows: `gs -v -v -u` shows the full diff of staged changes and every untracked file.
- **Usage:** `GitStatus [ARGS...]`
- **Alias:** `gs`

## [GitSwitch](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/GitSwitch)

- **Description:** Switches to BRANCH, or to master/main when none is given. Only local branches count, as on Windows: a branch that exists only on `origin` is refused (`Branch 'NAME' does not exist!`), never created as a tracking branch. The Windows `-BranchName` names the branch too; a flag it does not know is an error.
- **Usage:** `GitSwitch [BRANCH | --branch-name BRANCH]`
- **Alias:** `gsw`

## [GitWorktreeRemoveAndPrune](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/GitWorktreeRemoveAndPrune)

- **Description:** Removes linked worktrees and offers to delete their branches. Runs `git worktree prune` first, so a worktree whose folder was deleted by hand is dropped and never offered, then `git worktree remove` on each WORKTREE, named by the branch checked out in it or by its path (a relative path resolves against the current folder). git refuses a worktree with uncommitted changes or untracked files; `--force` passes `--force` and discards them. The main worktree, the one the shell is in and a locked one are never removed: each is reported and the others still go ahead (unlock a locked one with `git worktree unlock` first). The Windows `-Worktree` and `-Force` work too, and `a, b` names several worktrees as in PowerShell; a flag it does not know (`-WhatIf` included) is an error and nothing is removed. Without WORKTREE it lists the linked worktrees as `branch -> path` (`(detached abc1234) -> path` without a branch) in a menu that takes one or more; locked ones are listed apart and not offered, and Enter removes nothing and exits 0. When a removed worktree had a branch it asks once, Enter meaning No (and no terminal too): `Yes` runs [GitBranchDeleteAndPrune](#gitbranchdeleteandprune) on those branches, which offers `-D` for the unmerged ones, and `Force` runs it with `--force`; `--force` of this command never answers that question. Exit status 1 when a named worktree was not removed.
- **Usage:** `GitWorktreeRemoveAndPrune [WORKTREE... | --worktree WORKTREE...] [--force]`
- **Alias:** `gwd`

## [Initialize-Repository](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/Initialize-Repository)

- **Description:** Clones URL into DIR; when DIR already is a checkout, updates it the way Update-Repositories does (local changes stashed and restored exactly, fast-forward only, never over an ignored file, nothing done that cannot be done without loss) instead of a plain `git pull`. `--archive` clones without history. A URL that a repository line of `repositories.conf` marks `shallow` is cloned `--depth 1` and keeps its `.git` (`Shallow` on Windows). A URL that a repository line marks `hooks=FOLDER` has `core.hooksPath` of the clone set to FOLDER after the clone and after an update alike, as Update-Repositories does (the clone's own configuration only; a folder missing in the clone or a hook file without the executable bit is reported and nothing is changed); a URL no line marks is never touched, and a removed mark is undone by Update-Repositories, never here. Credentials stay with git's credential helper: `--token` (the Windows `-Token`) takes its value, warns that it is not used and goes on, so the Windows call shape clones into `--local-path`. Any other flag, or a third path, fails before anything is cloned.
- **Usage:** `Initialize-Repository URL|--repository-url URL DIR|--local-path DIR [--archive] [--token TOKEN]`

## [Merge-Upstreams](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/Merge-Upstreams)

- **Description:** Merges the upstream project NAME into the current branch of the repository (`$DOTFILES_ROOT`, from any folder) by path ownership and stops before the commit: the merge is left staged and you commit it. Run it once per upstream (`Merge-Upstreams winux`, commit, `Merge-Upstreams foundation`, commit); WinuX ships the same command in PowerShell with the same staging result. Each project ships a manifest, a tracked file named `upstream.conf` in any case (`name`, `url`, `tag-prefix`, `changelog`, `own` and `mirror` lines; Foundation's is `Unix/config/upstream.conf`). The remote is the one whose fetch URL matches the manifest's `url`, under any name, else the remote named NAME; a missing one, or one named NAME that points elsewhere, is printed as the `git remote add` or `git remote set-url` to run and nothing is done. BRANCH defaults to the remote's HEAD branch, then `master`, then `main`; only the project's prefixed tags (`foundation/*`) are fetched. Every changed path is handled by the first rule that matches: under another upstream's `own` line, declined; under NAME's `own` line, taken; named by a `take NAME PATH` line of `Git/upstreams.local.conf`, taken; a `mirror` file, taken; anything else is the hallway, taken only when the root owner is NAME (`root-owner NAME|fork` of `Git/upstreams.local.conf`, default the only upstream the repository knows, else `fork`). NAME's rules come from its manifest as the merged commit has it. A declined path is put back as HEAD has it, one HEAD lacks is unstaged and removed with its empty folders, and every declined path is listed (`git show REF:PATH` reads one). It refuses to start with uncommitted changes to tracked files or a merge in progress; an upstream that shares no history with the branch is refused with the one-time bridge to run (`git merge -s ours --allow-unrelated-histories -m "Bridge NAME as an upstream" REMOTE/BRANCH`). It then names the conflicts left, or prints the staged count per rule, the suggested commit message `Merge NAME BRANCH: X` (X the newest `## [x.y.z]` of the project's changelog, else `unreleased changes`) and the push command (`git switch -c merge-NAME` first when on `master` or `main`). `--dry-run` (the Windows `-WhatIf`) fetches and computes the same merge with `git merge-tree` (git 2.38 or newer), touching neither the index nor the working tree, so it lists exactly what the real run would take (the counts), put back and stop on as a conflict, and every `mirror` file whose merged copy would differ from the upstream's, merging nothing, even on a dirty tree. Exit status 1 when conflicts are left or it could not start; `git merge --abort` undoes a staged merge. Never commits, pushes or writes git config.
- **Usage:** `Merge-Upstreams NAME|--name NAME [--branch BRANCH] [--dry-run]`

See [Fork Model](../fork-model.md) for rooms, the hallway, `root-owner` and `take`.

## [Test-GitRepository](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/Test-GitRepository)

- **Description:** Tells whether a path (default: the current directory) is inside a git repository by walking up for a `.git` entry - the directory of a clone or the file of a worktree or submodule - without running git; a path that does not exist is not an error. Exit status 0 with the repository root on stdout, 1 outside; `--quiet` prints nothing
- **Usage:** `Test-GitRepository [PATH] [--quiet]` (the Windows-style `--path PATH` works too)

## [Update-Repositories](https://github.com/IvanPavlak/Foundation/blob/master/Unix/modules/Git/bin/Update-Repositories)

- **Description:** Clones missing repositories and updates existing ones from `Unix/config/repositories.conf`, by repository name, `--group`, `--all`, or a menu of the groups with their repositories nested under them, as on Windows, without ever losing or misplacing local work (`Unix/lib/repository.sh`, the port of the Windows `Update-Repository`): a path that is not the top of its own repository, a merge, rebase, cherry-pick, revert or bisect in progress, unresolved conflicts or a detached HEAD are left alone; local changes, untracked files included, are stashed, tracked by commit and restored exactly, staged ones staged again, and a stash that cannot be restored cleanly is kept and named; the branch is fetched and only fast-forwarded (`git merge --ff-only --no-overwrite-ignore`), never over an ignored local file; a branch origin does not have and an unreachable origin are reported, not pulled. `--include-default-branch` (default from `include-default-branch` in the file, `--no-include-default-branch` turns it off for one run) also fast-forwards each default branch while another branch is checked out (`git fetch origin <default>:<default>`, never touching the working tree; `default-branch` or `origin/HEAD` names it), leaving one with local commits untouched. `--no-clone` reports missing repositories as skipped; every repository is printed under the name of its URL, like Get-RepositoryName on Windows (`/Owner/My_Repo.git` is `[My_Repo]`, whatever the entry is called); `--quiet` prints one line per repository (`[MyRepo] feature/login - updated, master fast-forwarded`) with a blank line after the title and none between the lines of a group, and a totals line, each line and each count colored by its bucket like Windows (updated green, up to date white, need attention red, skipped yellow), and lists the stashes a repository holds under its line in white (`* Stashes =>` one tab in, each `git stash list` entry two tabs in, a blank line before the next repository; only for a folder that is the top of its own repository); `--archive` writes history-less copies (shallow clone, `.git` removed) to `<root>/<FOLDER>/<name>`, never the configured path (the root is `archive-root` of `repositories.conf`, absolute or relative to `~/Desktop`, and `~/Desktop` by default; FOLDER is `archive=FOLDER` of the repository line, a relative path of any depth, absent meaning the root itself; `--in-current-directory` replaces the root), and skips every one whose folder already exists with a warning, printing its own lines and no group headings, summaries or totals, with or without `--quiet`, and ignoring `--no-clone`, like the Windows archive mode; `--in-current-directory` (Windows `-InCurrentDirectory`) clones and updates in `./<name>` instead of the configured paths, and with `--archive` puts the copies there instead of the Desktop. A run over several groups prints a heading per group, with or without `--quiet`. Every run opens with the title Windows prints: `[Updating All Repositories]` for `--all`, `[Updating [Private, Work] Repositories]` for `--group` or one group picked in the menu, `[Updating Specified Repository]` for the URL/path pair, `[Updating Selected Repositories]` otherwise, bare names included. A bare name is a repository, the positional `-Repositories` on Windows, and an unknown one is reported while the others run; `--group` (Windows `-Group`) takes group names only and one that is no group aborts the call with the configured groups, nothing updated; `--repositories` (Windows `-Repositories`) is the spelled-out form of bare names; `--repository-url URL --local-path DIR` (the Windows custom mode) clones or updates one repository outside the file. `--all`, `--group`, `--repositories` and the URL/path pair are separate modes, as the Windows parameter sets. Repositories run in file order and each folder once: a repository listed in two groups runs once, two entries that only share a name both run. A repository line ending in `shallow` is cloned `--depth 1`, keeping its `.git` (`Shallow` on Windows). A repository line that carries `hooks=FOLDER` (a folder inside the repository, `.githooks`; `Hooks` on Windows) has `core.hooksPath` of its clone set to FOLDER after it was cloned or updated, so the hooks the repository tracks run without a command per clone: only the clone's own configuration is written (`git config --local`), only when the value differs, never `.git/hooks`, and a line without the word is never touched, whatever the repository contains. A folder missing in the clone, or one that is absolute or leaves the repository, is reported and nothing is written or created; hook files without the executable bit are named, never changed. Once the word is removed, the value is unset where this command set it and it is still that value (recorded in `repository-hooks.state` of the state folder); one set by hand is left alone and reported once. These are notes: on a `--quiet` line they follow the result (`[MyRepo] master - up to date, hooks path set to [.githooks]`) and never change its bucket, its color or the exit status. An `--archive` run sets nothing, and the URL/path pair sets it only when a `hooks=FOLDER` line has the same URL. [Get-RepositoryHooks](#get-repositoryhooks) lists what each clone has. A missing folder is cloned, its lines and git's output printed with `--quiet` too; an existing empty folder is reported as not a repository, never cloned into. Exit status 1 when a repository needs attention. A flag it does not know is an error and nothing is updated.
- **Usage:** `Update-Repositories [NAME[,...]...] [--all] [--archive] [--in-current-directory] [--no-clone] [--quiet] [--include-default-branch | --no-include-default-branch]`; `Update-Repositories --group GROUP[,...]... | --repositories NAME[,...]... [OPTIONS]`; `Update-Repositories --repository-url URL --local-path DIR [OPTIONS]`
