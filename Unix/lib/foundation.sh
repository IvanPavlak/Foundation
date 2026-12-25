# shellcheck shell=bash
# Core library of Foundation, the Unix half. Sourced by every executable in Unix/modules/<Module>/bin, never run.
#
# What it gives a command:
#   - DOTFILES_ROOT, FOUNDATION_UNIX, FOUNDATION_CONFIG_DIR, FOUNDATION_STATE_DIR resolved from its own location
#   - the logging voice of Unix/lib/log.sh plus log_debug (FOUNDATION_LOG_LEVEL=verbose, or -v/--verbose;
#     quiet prints only warnings and errors; the level line of logging.conf is the default)
#   - foundation_require_bash: the bash 4.4 gate every executable passes before doing work
#   - foundation_normalize_args: accept the Windows spelling of a flag (-TimeoutSeconds 45) next to the
#     Unix one (--timeout-seconds 45), so muscle memory from WinuX works unchanged
#   - foundation_match_*: the pattern rules of the Windows Get-WindowHandle / Test-WindowTitleMatch
#   - foundation_title_has_segment: the whole-segment rule of the Windows Test-WindowTitleCandidates
#   - foundation_usage: prints the man-style header comment of the calling executable
#
# Written to run under bash 3.2 as well (no associative arrays, no mapfile, no ${x,,}) so the
# pure helpers stay testable on a stock macOS; the version gate is a policy decision, not a
# technical need of this file. See docs/foundation/README.md.

# Guard against double sourcing.
if [ -n "${FOUNDATION_LIB_LOADED:-}" ]; then
	return 0
fi
FOUNDATION_LIB_LOADED=1

# ---------------------------------------------------------------------------------------------
# Locations
# ---------------------------------------------------------------------------------------------

# Resolve Unix/ from this file's own path (through symlinks), so nothing depends on where the
# repository is cloned. BASH_SOURCE[0] is this library.
foundation__self=${BASH_SOURCE[0]}
while [ -L "$foundation__self" ]; do
	foundation__target=$(readlink "$foundation__self")
	case $foundation__target in
		/*) foundation__self=$foundation__target ;;
		*) case $foundation__self in */*) foundation__self=${foundation__self%/*}/$foundation__target ;; *) foundation__self=$foundation__target ;; esac ;;
	esac
done
case $foundation__self in */*) foundation__self=${foundation__self%/*} ;; *) foundation__self=. ;; esac
FOUNDATION_UNIX=$(CDPATH='' cd -- "$foundation__self/.." && pwd -P)
unset foundation__self foundation__target

# FOUNDATION_UNIX is absolute: its parent needs no dirname, one process less on every command start.
# DOTFILES_ROOT is always the checkout this library lives in, whatever the calling shell exported:
# a command run by path from a second clone must read that clone's config, docs and AI items, not
# the ones of the clone the shell was started from. FOUNDATION_KEEP_DOTFILES_ROOT=1 keeps an
# inherited DOTFILES_ROOT instead: the test seam setup_foundation sets (tests/helpers.bash), so a
# suite can point a command at a fixture repository.
foundation__parent=${FOUNDATION_UNIX%/*}
if [ "${FOUNDATION_KEEP_DOTFILES_ROOT:-}" != 1 ] || [ -z "${DOTFILES_ROOT:-}" ]; then
	DOTFILES_ROOT=${foundation__parent:-/}
fi
unset foundation__parent
FOUNDATION_CONFIG_DIR=${FOUNDATION_CONFIG_DIR:-$FOUNDATION_UNIX/config}
FOUNDATION_STATE_DIR=${FOUNDATION_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/foundation}
export DOTFILES_ROOT FOUNDATION_UNIX FOUNDATION_CONFIG_DIR FOUNDATION_STATE_DIR

# Homebrew's prefix is missing from PATH when a command is started from a GUI context
# (AeroSpace exec-and-forget, Finder), which would hide aerospace, wezterm and jq.
# FOUNDATION_NO_BREW_PATH=1 leaves PATH as it is: the test seam behind hide_tool
# (tests/helpers.bash), so a "not installed" case cannot reach the real brew, mas, conda or dotnet.
if [ "${FOUNDATION_NO_BREW_PATH:-}" != 1 ]; then
	for foundation__brew in /opt/homebrew/bin /usr/local/bin; do
		case ":$PATH:" in
			*":$foundation__brew:"*) ;;
			*) [ -d "$foundation__brew" ] && PATH="$PATH:$foundation__brew" ;;
		esac
	done
fi
unset foundation__brew
# Every module's bin, the Import-Module analog: a module is a folder of Unix/modules with a
# module.conf manifest and a bin of commands. The fork-only modules of the Custom area
# (Unix/modules/Custom/<Module>) go on PATH first, so the engine's are prepended before them and
# an engine command wins over a Custom one of the same name, as on Windows.
for foundation__bin in "$FOUNDATION_UNIX"/modules/Custom/*/bin "$FOUNDATION_UNIX"/modules/*/bin; do
	case ":$PATH:" in
		*":$foundation__bin:"*) ;;
		*) [ -d "$foundation__bin" ] && PATH="$foundation__bin:$PATH" ;;
	esac
done
unset foundation__bin
export PATH

# Run-Tests --build-impact-map (the -BuildImpactMap of Windows): while FOUNDATION_IMPACT_LOG is
# set, every Foundation command that starts records itself for the suite running it
# (FOUNDATION_IMPACT_SUITE), and foundation_load records each library, as SUITE<TAB>KIND<TAB>NAME.
# Recorded here and not through a PATH shim, since the suites start commands by path and
# foundation_run resolves them in Unix/modules directly.
if [ -n "${FOUNDATION_IMPACT_LOG:-}" ]; then
	case $0 in
		*/modules/*/bin/*) printf '%s\tcommand\t%s\n' "${FOUNDATION_IMPACT_SUITE:-}" "${0##*/}" >>"$FOUNDATION_IMPACT_LOG" 2>/dev/null ;;
	esac
fi

# shellcheck source=log.sh
. "$FOUNDATION_UNIX/lib/log.sh"

# Source further libraries by name: foundation_load config apps drivers/aerospace
foundation_load() {
	local name
	for name in "$@"; do
		[ -z "${FOUNDATION_IMPACT_LOG:-}" ] || printf '%s\tlib\t%s\n' "${FOUNDATION_IMPACT_SUITE:-}" "$name" >>"$FOUNDATION_IMPACT_LOG" 2>/dev/null
		# shellcheck source=/dev/null
		. "$FOUNDATION_UNIX/lib/$name.sh" || return 1
	done
}

# The module folders, one per line: every engine module (Unix/modules/<Module>), then every
# fork-only module of the Custom area (Unix/modules/Custom/<Module>, Modules/Custom on Windows).
# Custom itself is the area, not a module.
foundation_module_dirs() {
	local dir
	for dir in "$FOUNDATION_UNIX"/modules/*/ "$FOUNDATION_UNIX"/modules/Custom/*/; do
		[ -d "$dir" ] || continue
		dir=${dir%/}
		[ "$dir" = "$FOUNDATION_UNIX/modules/Custom" ] && continue
		printf '%s\n' "$dir"
	done
}

# The name of the module in folder DIR: Workflow, or Custom/Workflow in the Custom area. It is also
# the folder of the module's suites under tests/modules.
foundation_module_name() { # DIR
	local dir=${1%/}
	case $dir in
		*/modules/Custom/*) printf 'Custom/%s\n' "${dir##*/}" ;;
		*) printf '%s\n' "${dir##*/}" ;;
	esac
}

# The page of module NAME (foundation_module_name), relative to the repository root:
# docs/foundation/modules/<Module>.md, or docs/foundation/custom/<module>.md (lowercase, as docs/custom on
# Windows) for a Custom module.
foundation_module_page() { # NAME
	case $1 in
		Custom/*) printf 'docs/foundation/custom/%s.md\n' "$(foundation_lower "${1#Custom/}")" ;;
		*) printf 'docs/foundation/modules/%s.md\n' "$1" ;;
	esac
}

# Path of the Foundation command NAME, in whichever module holds it; an engine command wins over a
# Custom one. (Checked as a file, not -x, so a checkout that lost the executable bit still works.)
foundation_command_path() {
	local file
	[ -n "$1" ] || return 1
	for file in "$FOUNDATION_UNIX"/modules/*/bin/"$1" "$FOUNDATION_UNIX"/modules/Custom/*/bin/"$1"; do
		[ -f "$file" ] && {
			printf '%s\n' "$file"
			return 0
		}
	done
	return 1
}

# Is NAME a Foundation command?
foundation_has_command() {
	foundation_command_path "$1" >/dev/null
}

# Every command as MODULE<TAB>NAME (MODULE as foundation_module_name prints it), sorted by module then
# name, the engine modules first.
foundation_commands() {
	local dir file module
	while IFS= read -r dir; do
		module=$(foundation_module_name "$dir")
		for file in "$dir"/bin/*; do
			[ -f "$file" ] || continue
			printf '%s\t%s\n' "$module" "${file##*/}"
		done
	done < <(foundation_module_dirs)
}

# Runs an application (or anything that outlives this command) without Foundation's own environment.
# Apps inherit the environment of whoever starts them: an app started by `w` would otherwise keep
# FOUNDATION_LOG_FILE, FOUNDATION_WORKSPACE_OPEN, FOUNDATION_RUN_DIR, ... of that open, and every Foundation command
# run later from it (a VS Code or Claude terminal) would log into that finished session and act
# as if a workspace open were in progress. Usage: foundation_launch PROGRAM [ARGS...]
foundation_launch() {
	local unset=() name
	while IFS='=' read -r name _; do
		case $name in FOUNDATION_*) unset+=(-u "$name") ;; esac
	done < <(env)
	env ${unset[@]+"${unset[@]}"} "$@"
}

# Runs COMMAND with a time limit, as GNU timeout does (macOS has none): a COMMAND still running
# after SECONDS is sent TERM and the status is 124; otherwise COMMAND's own status. The watcher
# holds no output of the caller, so `out=$(foundation_timeout ...)` returns at once when COMMAND
# ends. Usage: foundation_timeout SECONDS COMMAND [ARGS...]
foundation_timeout() {
	local seconds=$1 pid watcher status
	shift
	"$@" &
	pid=$!
	(
		trap 'kill "$sleeper" 2>/dev/null; exit 0' TERM
		sleep "$seconds" &
		sleeper=$!
		wait "$sleeper"
		kill -TERM "$pid" 2>/dev/null
	) </dev/null >/dev/null 2>&1 &
	watcher=$!
	wait "$pid"
	status=$?
	kill -TERM "$watcher" 2>/dev/null
	wait "$watcher" 2>/dev/null
	[ "$status" -eq 143 ] && status=124
	return "$status"
}

# Run another Foundation command in a fresh process under the same bash.
foundation_run() {
	local name=$1 path
	shift
	path=$(foundation_command_path "$name") || {
		log_error "Unknown Foundation command => $name"
		return 127
	}
	"${BASH:-bash}" "$path" "$@"
}

# Register-DeferredAction: queues the slow tail of an action (Obsidian's workspace load after a
# cold start) so the actions after it do not wait for it; Open-Workspace runs the queue with
# foundation_flush_deferred just before its layout, by which time the tail is usually instant.
# Generic: any opener may use it. COMMAND is a Foundation command (run through foundation_run).
# Without a run directory (the command started on its own) it runs at once, as on Windows.
# Usage: foundation_defer LABEL COMMAND [ARGUMENT...]
foundation_defer() {
	local label=$1 line
	shift
	if [ -n "${FOUNDATION_RUN_DIR:-}" ] && [ -d "$FOUNDATION_RUN_DIR" ]; then
		line=$(printf ' %q' "$@")
		printf '%s\t%s\n' "$label" "${line# }" >>"$FOUNDATION_RUN_DIR/deferred-actions"
		log_debug "[foundation_defer] queued [$label]"
		return 0
	fi
	foundation_run "$@"
}

# Complete-DeferredActions: runs every queued action in order and empties the queue (an action
# queued while it runs waits for the next flush). Exit status 1 when one failed; each failure is
# a warning naming its label. Usage: foundation_flush_deferred
foundation_flush_deferred() {
	local file=${FOUNDATION_RUN_DIR:-}/deferred-actions queue label line status=0
	local -a words
	[ -n "${FOUNDATION_RUN_DIR:-}" ] && [ -s "$file" ] || return 0
	queue=$file.running
	mv "$file" "$queue" || return 0
	while IFS=$'\t' read -r label line; do
		[ -n "$line" ] || continue
		eval "words=($line)"
		log_debug "[foundation_flush_deferred] running [$label]"
		foundation_run "${words[@]}" </dev/null || {
			log_warning "Deferred action [$label] failed"
			status=1
		}
	done <"$queue"
	rm -f "$queue"
	return $status
}

# ---------------------------------------------------------------------------------------------
# Logging additions
# ---------------------------------------------------------------------------------------------

# Write-LogDebug analog: only printed at the verbose level, dimmed, on stderr so it never mixes
# into a command's data output.
log_debug() {
	case ${FOUNDATION_LOG_LEVEL:-normal} in
		verbose | debug) ;;
		*) return 0 ;;
	esac
	if log_use_color 2; then
		printf '\033[%sm  [debug] %s\033[0m\n' "${LOG_COLOR_DEBUG:-90}" "$1" >&2
	else
		printf '  [debug] %s\n' "$1" >&2
	fi
}

# Fatal error: log and exit with the given status (default 1).
foundation_die() {
	log_error "$1"
	exit "${2:-1}"
}

# File logging (lib/logfile.sh): the log_* functions above also write the session log. A session
# opens only for a module command (Unix/modules/*/bin/*), after logging.conf's level, colours and
# folder are read; a library sourced by the tests or a background snippet writes nothing.
# shellcheck source=logfile.sh
. "$FOUNDATION_UNIX/lib/logfile.sh"
case $0 in *modules/*/bin/*)
	logfile_load_settings
	logfile_start "${0##*/}" "$@"
	;;
esac

# ---------------------------------------------------------------------------------------------
# Version gate
# ---------------------------------------------------------------------------------------------

# Every executable calls this first. Standing decision: executables need bash 4.4+, which macOS
# does not ship (it froze at 3.2.57), so Homebrew bash is installed by the first bootstrap step.
# FOUNDATION_ALLOW_OLD_BASH=1 lets the test suite run the pure helpers on a stock bash; it is not
# meant for day-to-day use.
foundation_require_bash() {
	if [ "${BASH_VERSINFO[0]:-0}" -gt 4 ] ||
		{ [ "${BASH_VERSINFO[0]:-0}" -eq 4 ] && [ "${BASH_VERSINFO[1]:-0}" -ge 4 ]; }; then
		return 0
	fi
	[ "${FOUNDATION_ALLOW_OLD_BASH:-0}" = "1" ] && return 0
	log_error "bash ${BASH_VERSION%%(*} is too old for Foundation (needs 4.4+). Install it with => brew install bash"
	log_step "Then open a new terminal so /opt/homebrew/bin comes before /bin on PATH."
	return 1
}

# ---------------------------------------------------------------------------------------------
# Arguments
# ---------------------------------------------------------------------------------------------

# Convert a Windows-style parameter name to its Unix spelling:
#   -TimeoutSeconds -> --timeout-seconds, -Skip -> --skip, -v stays -v, --x stays --x.
foundation_flag_name() {
	case $1 in
		--*) printf '%s' "$1" ;;
		-[A-Z]*)
			printf -- '-%s' "$(printf '%s' "${1#-}" | sed -e 's/\([A-Z]\)/-\1/g' | tr '[:upper:]' '[:lower:]')"
			;;
		*) printf '%s' "$1" ;;
	esac
}

# The long flags a command documents in its header (--include-current ...), one per line.
# Usage: foundation_command_flags SCRIPT
foundation_command_flags() {
	foundation__read_flags "$1"
	[ ${#FOUNDATION__FLAGS[@]} -eq 0 ] || printf '%s\n' "${FOUNDATION__FLAGS[@]}" | sort -u
}

# The long flags of SCRIPT's header, once each and in header order, into the array
# FOUNDATION__FLAGS. Without a process, since foundation_normalize_args asks on every command
# start. Reads the block foundation_usage prints.
foundation__read_flags() {
	local line first=1 flag seen=' '
	FOUNDATION__FLAGS=()
	[ -r "$1" ] || return 0
	while IFS= read -r line || [ -n "$line" ]; do
		case $line in
			'#!'*) [ "$first" -eq 1 ] && {
				first=0
				continue
			} ;;
			'#'*) ;;
			*) break ;;
		esac
		first=0
		while [[ $line =~ --[a-z][a-z0-9-]* ]]; do
			flag=${BASH_REMATCH[0]}
			line=${line#*"$flag"}
			case $seen in *" $flag "*) ;; *)
				FOUNDATION__FLAGS+=("$flag")
				seen+="$flag "
				;;
			esac
		done
	done <"$1"
}

# A flag with every dash removed and lowercased: the case- and dash-insensitive key PowerShell
# parameter binding effectively uses (-IncludeCurrent, -includecurrent, --include-current).
foundation__flag_key() {
	foundation_lower "${1//-/}"
}

# Rewrites "$@" into the global array FOUNDATION_ARGS with every Windows-style flag converted. A
# flag that matches one of the calling command's documented flags case- and dash-insensitively
# becomes that flag, so `kill-all -includecurrent` works like PowerShell; anything else gets the
# CamelCase conversion of foundation_flag_name. The PowerShell switches a command does not
# document never reach it as a value: -WhatIf becomes --dry-run where the header documents one and
# stops the command elsewhere (as on Windows, where only a few functions take it); -Confirm,
# -Debug and -ErrorAction stop it too. A PowerShell-style flag (one dash) that matches no flag
# whole may be an abbreviation, as the Windows binder allows: the one documented flag whose key
# starts with it is taken (-Along => --alongside), and a prefix several flags share stops the
# command as ambiguous; a single letter (-v, -h) is a short option and never abbreviates.
# Nothing has run at that point.
# Usage: foundation_normalize_args "$@"; set -- "${FOUNDATION_ARGS[@]}"
foundation_normalize_args() {
	FOUNDATION_ARGS=()
	local argument key flag converted read_flags=0
	for argument in "$@"; do
		converted=''
		case $argument in
			-?*)
				# Read at the first flag: a command started with plain values never needs them.
				if [ "$read_flags" -eq 0 ]; then
					foundation__read_flags "$0"
					read_flags=1
				fi
				key=$(foundation__flag_key "$argument")
				# A documented flag is lowercase already (foundation__read_flags), so its key is the
				# flag without its dashes: no process per flag and argument.
				for flag in ${FOUNDATION__FLAGS[@]+"${FOUNDATION__FLAGS[@]}"}; do
					if [ "${flag//-/}" = "$key" ]; then
						converted=$flag
						break
					fi
				done
				# -WhatIf:$true, -Confirm:$false: the switch is the part before the colon.
				[ -n "$converted" ] || case ${key%%:*} in
					whatif)
						case " ${FOUNDATION__FLAGS[*]-} " in
							*" --dry-run "*) converted=--dry-run ;;
							*) foundation_die "${0##*/} has no dry run ($argument) - nothing was done" ;;
						esac
						;;
					confirm | debug | erroraction)
						foundation_die "${0##*/} does not take $argument - nothing was done"
						;;
				esac
				# A PowerShell abbreviation (-Along for -Alongside): the one documented flag whose
				# key starts with this one; several are an error, as the Windows binder says. Two
				# characters at least: a single letter (-v, -h, -d) is a short option, never an
				# abbreviation.
				case $argument in
					-[!-]?*)
						[ -n "$converted" ] || case $key in
							*:*) ;;
							*)
								local matches=()
								for flag in ${FOUNDATION__FLAGS[@]+"${FOUNDATION__FLAGS[@]}"}; do
									case ${flag//-/} in "$key"*) matches+=("$flag") ;; esac
								done
								if [ ${#matches[@]} -eq 1 ]; then
									converted=${matches[0]}
								elif [ ${#matches[@]} -gt 1 ]; then
									foundation_die "${0##*/}: $argument is ambiguous ($(printf '%s\n' "${matches[@]}" | sort | paste -sd ' ' -)) - nothing was done"
								fi
								;;
						esac
						;;
				esac
				;;
		esac
		[ -n "$converted" ] || converted=$(foundation_flag_name "$argument")
		FOUNDATION_ARGS+=("$converted")
	done
}

# Appends the comma-separated names in VALUE to the array named LIST, so `cw Server,Client` works
# as `cw Server, Client` does in PowerShell: blanks around a name and empty items (the trailing
# comma of `A, B` arriving as `A,` `B`) are dropped. Usage: foundation_split_list LIST VALUE
foundation_split_list() {
	# The locals carry a prefix: eval appends to the caller's array by name, and a local of the
	# same name (names, list) would shadow it.
	local _fsl_list=$1 _fsl_item _fsl_items
	IFS=, read -r -a _fsl_items <<<"$2"
	for _fsl_item in ${_fsl_items[@]+"${_fsl_items[@]}"}; do
		_fsl_item=$(foundation_trim "$_fsl_item")
		[ -n "$_fsl_item" ] || continue
		eval "$_fsl_list+=(\"\$_fsl_item\")"
	done
}

# Prints the man-style header of the calling executable: every comment line after the shebang
# up to the first non-comment line, with the leading "# " removed. The same block is what the
# docs pages reproduce, so `<Command> --help` and the docs never disagree.
foundation_usage() {
	local script=${1:-$0}
	awk 'NR == 1 && /^#!/ { next } /^#/ { sub(/^# ?/, ""); print; next } { exit }' "$script"
}

# Standard handling of -h/--help and -v/--verbose for executables; call it with "$@" before
# parsing. Sets FOUNDATION_LOG_LEVEL when verbose is asked for.
foundation_common_flags() {
	local argument
	for argument in "$@"; do
		case $argument in
			-h | --help)
				foundation_usage "$0"
				exit 0
				;;
			-v | --verbose) FOUNDATION_LOG_LEVEL=verbose ;;
		esac
	done
	export FOUNDATION_LOG_LEVEL
}

# ---------------------------------------------------------------------------------------------
# Text helpers
# ---------------------------------------------------------------------------------------------

# Lowercase as tr does in the current locale. Bash 4+ lowercases a plain name (ASCII letters,
# digits, space, dot, underscore, hyphen) itself, no process: the zone, app and project lookups
# lower one for every window and layout entry, and bash's locale lowercase gives tr's result on
# those characters in every locale (Turkish I included); any other text still goes through tr.
foundation_lower() {
	if [ "${BASH_VERSINFO[0]:-0}" -ge 4 ] && [ -z "${1//[ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 ._-]/}" ]; then
		printf '%s' "${1,,}"
		return
	fi
	printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

# Is VALUE a whole number from MIN to MAX (the ValidateRange of Windows)?
# Usage: foundation_whole_number VALUE MIN MAX
foundation_whole_number() {
	case $1 in '' | *[!0-9]*) return 1 ;; esac
	[ ${#1} -le 9 ] && [ "$((10#$1))" -ge "$2" ] && [ "$((10#$1))" -le "$3" ]
}

foundation_trim() {
	local value=$1
	value=${value#"${value%%[![:space:]]*}"}
	value=${value%"${value##*[![:space:]]}"}
	printf '%s' "$value"
}

# Case-insensitive string equality (PowerShell -eq semantics). Without a process: the step
# resolvers compare every catalog step with every config line, and two `tr` runs per comparison
# cost Bootstrap seconds per start. nocasematch is restored to what the caller had.
foundation_ieq() {
	local result=0
	if shopt -q nocasematch; then
		[[ $1 == "$2" ]] || result=1
	else
		shopt -s nocasematch
		[[ $1 == "$2" ]] || result=1
		shopt -u nocasematch
	fi
	return $result
}

# Expand ~ and $VARIABLES in a configured path without eval. DEFAULT means $HOME. $DEV (or ${DEV})
# is the dev root, the {Dev} of Windows (foundation_dev_root of lib/config.sh, else the folder
# holding this clone), whatever DEV the environment holds; it is resolved once per process.
foundation_expand_path() {
	local path=$1
	case $path in
		DEFAULT)
			printf '%s' "$HOME"
			return 0
			;;
		'~') path=$HOME ;;
		\~/*) path=$HOME/${path#\~/} ;;
	esac
	# ${NAME} and $NAME, one pass, unknown variables expand to empty like the shell would.
	while [[ $path =~ \$\{?([A-Za-z_][A-Za-z0-9_]*)\}? ]]; do
		local name=${BASH_REMATCH[1]}
		local whole=${BASH_REMATCH[0]}
		if [ "$name" = DEV ]; then
			if [ -z "${foundation__dev_root:-}" ]; then
				if declare -F foundation_dev_root >/dev/null; then
					foundation__dev_root=$(foundation_dev_root)
				else
					foundation__dev_root=$(dirname "$DOTFILES_ROOT")
				fi
			fi
			path=${path/"$whole"/$foundation__dev_root}
			continue
		fi
		path=${path/"$whole"/${!name:-}}
	done
	printf '%s' "$path"
}

# Milliseconds since the epoch where the platform can say so, seconds * 1000 otherwise. Used
# for timeouts only, so the coarse fallback is harmless.
foundation_now_ms() {
	if [ -n "${EPOCHREALTIME:-}" ]; then
		local now=${EPOCHREALTIME/./}
		printf '%s' "${now:0:13}"
	else
		printf '%s000' "$(date +%s)"
	fi
}

# ---------------------------------------------------------------------------------------------
# Pattern matching - Windows semantics
# ---------------------------------------------------------------------------------------------
#
# Layout files, Kill-All -Exclude and the app lookups carry the patterns the Windows side uses.
# Two rule sets exist there, and both are reproduced:
#
#   process patterns (Get-WindowHandle -ProcessName): the EXACT name always matches (notepad++);
#     otherwise a value with only * and ? is a wildcard and anything else a regex.
#   title patterns (Test-WindowTitleMatch): a value is tried as a REGEX first (so a plain word is a
#     substring match); only a value .NET rejects as a regex but that looks like a wildcard is
#     treated as one. The only such values in practice start with "*" ("*YouTube*"). A value POSIX
#     ERE rejects (notepad++) is matched literally, as a substring.
#
# Matching is case-insensitive, like PowerShell's -match and -like. .NET shorthand classes that
# POSIX ERE lacks (\s \d \w) are translated before matching, and a leading (?i) is dropped.

foundation__has_regex_meta() {
	case $1 in
		*[.\[\]\(\)\{\}+^\$\|\\]*) return 0 ;;
	esac
	return 1
}

foundation__has_wildcard() {
	case $1 in
		*[\*\?]*) return 0 ;;
	esac
	return 1
}

# Sets the variable VAR (printf -v, no process: it runs for every title a layout wait tests).
# Usage: foundation__to_ere PATTERN VAR
foundation__to_ere() {
	local re=$1
	# .NET's inline case-insensitive flag, which ERE rejects; matching is case-insensitive anyway.
	re=${re#'(?i)'}
	re=${re//\\s/[[:space:]]}
	re=${re//\\S/[^[:space:]]}
	re=${re//\\d/[0-9]}
	re=${re//\\w/[[:alnum:]_]}
	printf -v "$2" '%s' "$re"
}

# Case-insensitive glob and regex tests that restore the caller's nocasematch setting.
foundation__glob_match() {
	local text=$1 pattern=$2 status=1 restore=0
	shopt -q nocasematch || {
		shopt -s nocasematch
		restore=1
	}
	# shellcheck disable=SC2053 # the right-hand side is a glob on purpose
	[[ $text == $pattern ]] && status=0
	[ "$restore" -eq 1 ] && shopt -u nocasematch
	return $status
}

# Status 0 on a match, 1 on none, 2 when ERE rejects the pattern (notepad++, a .NET construct
# ERE lacks); bash's own complaint about it is kept off the terminal.
foundation__regex_match() {
	local text=$1 pattern status restore=0
	foundation__to_ere "$2" pattern
	shopt -q nocasematch || {
		shopt -s nocasematch
		restore=1
	}
	[[ $text =~ $pattern ]] 2>/dev/null
	status=$?
	[ "$restore" -eq 1 ] && shopt -u nocasematch
	return $status
}

# A title pattern ERE rejects is taken literally: a case-insensitive substring of the title.
foundation__title_regex_match() { # TITLE PATTERN
	local status literal=${2#'(?i)'} restore=0
	foundation__regex_match "$1" "$2"
	status=$?
	[ $status -eq 2 ] || return $status
	shopt -q nocasematch || {
		shopt -s nocasematch
		restore=1
	}
	status=1
	[[ $1 == *"$literal"* ]] && status=0
	[ "$restore" -eq 1 ] && shopt -u nocasematch
	return $status
}

# Usage: foundation_match_process PATTERN NAME
foundation_match_process() {
	local pattern=$1 name=$2
	[ -n "$pattern" ] || return 1
	# An exact name always matches, metacharacters or not: process names may hold them
	# (notepad++), and Windows falls back to the exact name when the pattern is no valid regex.
	foundation_ieq "$pattern" "$name" && return 0
	if ! foundation__has_regex_meta "$pattern" && ! foundation__has_wildcard "$pattern"; then
		return 1
	fi
	if foundation__has_wildcard "$pattern" && ! foundation__has_regex_meta "$pattern"; then
		foundation__glob_match "$name" "$pattern"
		return
	fi
	foundation__regex_match "$name" "$pattern" && return 0
	return 1
}

# Usage: foundation_match_title PATTERN TITLE   (an empty pattern matches every title)
foundation_match_title() {
	local pattern=$1 title=$2
	[ -n "$pattern" ] || return 0
	[ "$pattern" = '$null' ] && return 0
	[ -n "$title" ] || return 1
	# .NET rejects a leading quantifier; those values are the wildcard ones.
	case $pattern in
		'*'* | '?'*)
			if ! foundation__has_regex_meta "$pattern"; then
				foundation__glob_match "$title" "$pattern"
				return
			fi
			# "*x.y*": wildcard with a literal dot - escape the metas and glob it.
			foundation__glob_match "$title" "$pattern"
			return
			;;
	esac
	if foundation__has_wildcard "$pattern" && ! foundation__has_regex_meta "$pattern"; then
		# "foo*bar": valid .NET regex (o* = zero or more o), matched as one.
		foundation__title_regex_match "$title" "$pattern"
		return
	fi
	foundation__title_regex_match "$title" "$pattern"
}

# Test-WindowTitleMatch with a process: a pattern equal to the process name also matches.
# Usage: foundation_match_any PROCESS TITLE PATTERN...
foundation_match_any() {
	local process=$1 title=$2 pattern
	shift 2
	for pattern in "$@"; do
		[ -n "$pattern" ] || continue
		if [ -n "$process" ] && foundation_ieq "$pattern" "$process"; then
			return 0
		fi
		[ -n "$title" ] || continue
		foundation_match_title "$pattern" "$title" && return 0
	done
	return 1
}

# Test-WindowTitleCandidates analog: does any CANDIDATE fill a whole segment of TITLE? Segments are
# separated by " - " or by " <em-dash> ", VS Code's default separator on macOS; the candidate is
# compared case-insensitively and literally, so "MyApp" matches "main.ts <em-dash> MyApp" but not
# "main.ts <em-dash> myapp-ui", and a folder "MyApp" does not match a "MyApp (Workspace)" window.
# A leading dirty marker (U+25CF and a space) is ignored and blank candidates are skipped.
# Both characters are built from bytes so this file stays ASCII.
printf -v FOUNDATION__EM_DASH '\342\200\224'
printf -v FOUNDATION__DIRTY_MARK '\342\227\217'
# Usage: foundation_title_has_segment TITLE CANDIDATE...
foundation_title_has_segment() {
	local title=$1 candidate result=1 restore=0
	shift
	title=${title#"$FOUNDATION__DIRTY_MARK "}
	title=" - ${title//" $FOUNDATION__EM_DASH "/ - } - "
	shopt -q nocasematch || {
		shopt -s nocasematch
		restore=1
	}
	for candidate in "$@"; do
		[[ $candidate == *[![:space:]]* ]] || continue
		candidate=${candidate//" $FOUNDATION__EM_DASH "/ - }
		if [[ $title == *" - $candidate - "* ]]; then
			result=0
			break
		fi
	done
	[ "$restore" -eq 1 ] && shopt -u nocasematch
	return $result
}

# ---------------------------------------------------------------------------------------------
# Interactive selection (Resolve-Selection analog)
# ---------------------------------------------------------------------------------------------

# Port of Resolve-Selection, the one menu every command uses:
#
#    [Available workspaces]
#
#    [1] Example
#    [2] Dotfiles
#
#   Enter workspace(s) or press [Enter] to open default workspace (default: Example):
#
# It is driven with the keys (menu.sh) or typed. A typed answer is one or more numbers or names,
# separated by spaces or commas: the whole line is tried as one name first, then each item as the
# position in the menu, the exact spelling and any case. Each option is printed once, in the order
# given, and one picked together with the group above it is left to the group. Any invalid item re-prompts with the offending
# entries listed, as on Windows. An empty answer prints the default when there is one
# (FOUNDATION_SELECTION_DEFAULT, an option's number or name, set for one call:
# `FOUNDATION_SELECTION_DEFAULT=2 foundation_resolve_selection ...`, the -DefaultOptionIndex of
# Windows, shown as "(default: NAME)" in the prompt), else prints nothing and succeeds when
# ALLOW-EMPTY is 1 (the caller then applies its own default) and re-prompts otherwise. With MULTI 0
# only one item may be given. The menu is drawn on stderr and read from the terminal, so the
# chosen names are the only thing on stdout. FOUNDATION_TTY replaces /dev/tty as the terminal every
# Foundation prompt reads; the test suites point it at a missing file, so a prompt fails as it
# does without a terminal instead of waiting for keyboard input.
# Usage: foundation_resolve_selection TITLE PROMPT ALLOW-EMPTY MULTI OPTION...
foundation_resolve_selection() {
	local title=$1 prompt=$2 allow_empty=$3 multi=$4
	shift 4
	[ $# -gt 0 ] || return 1
	foundation__flat_options "$@"
	foundation__select "$title" "$prompt" "$allow_empty" "$multi" ''
}

# The menu gives back the text of what was picked, so two rows with one text are one row to it. This
# prints each LABEL on a line, in order, and adds " #2", " #3" and so on to a repeated one, any case.
# Usage: foundation_unique_labels LABEL...
foundation_unique_labels() {
	printf '%s\n' "$@" | awk '{
		label = $0
		number = 1
		while (tolower(label) in used) label = $0 " #" (++number)
		used[tolower(label)] = 1
		print label
	}'
}

# The -InputObject path of Resolve-Selection: the names a command was given, resolved against the
# OPTIONs its menu would show (the same list, in the same order, its own extra entries such as All
# or None included) without showing it, by the same matching as a menu answer: a number is the
# option at that position, a name matches case-insensitively, and both print the option's own
# spelling. An item that matches neither is printed as given, so the caller still reports it as it
# always has. One line per ITEM.
# Usage: foundation_resolve_items ITEM... -- OPTION...
foundation_resolve_items() {
	local items=()
	while [ $# -gt 0 ] && [ "$1" != -- ]; do
		items+=("$1")
		shift
	done
	[ $# -eq 0 ] || shift
	foundation__flat_options "$@"
	foundation__resolve_given ${items[@]+"${items[@]}"}
}

# Succeeds when an ITEM is a menu number (a whole number, or an index path such as 1.2 of the tree
# menu), so a command whose menu list is costly to build (one config read per project) builds it
# only when a number needs it. Usage: foundation_has_number ITEM...
foundation_has_number() {
	local item
	for item in "$@"; do [[ $item =~ ^[0-9]+(\.[0-9]+)*$ ]] && return 0; done
	return 1
}

# Hierarchical mode of Resolve-Selection (-GroupsConfig, ProcessGroupRecursive): NODEs are dotted
# paths in tree order, each parent before its children (AI, AI.Claude, GitHub, GitHub.Personal),
# optionally followed by a tab and the value to print for it (the path itself by default). The
# menu numbers them by position, 1, 1.1, 1.2, 2, 2.1, ..., indents each level by two spaces and
# shows the last segment; an answer item is an index path, a path, a node's name (its last
# segment) or its value, case-insensitive. Everything else is foundation_resolve_selection's.
# Usage: foundation_resolve_tree_selection TITLE PROMPT ALLOW-EMPTY MULTI NODE...
foundation_resolve_tree_selection() {
	local title=$1 prompt=$2 allow_empty=$3 multi=$4
	shift 4
	[ $# -gt 0 ] || return 1
	foundation__tree_options "$@"
	foundation__select "$title" "$prompt" "$allow_empty" "$multi" tree
}

# foundation_resolve_items for the tree menu: an ITEM is an index path (1.2), a path, a name or a
# value, as an answer to foundation_resolve_tree_selection is.
# Usage: foundation_resolve_tree_items ITEM... -- NODE...
foundation_resolve_tree_items() {
	local items=()
	while [ $# -gt 0 ] && [ "$1" != -- ]; do
		items+=("$1")
		shift
	done
	[ $# -eq 0 ] || shift
	foundation__tree_options "$@"
	foundation__resolve_given ${items[@]+"${items[@]}"}
}

# The flat menu's options: OPTION N is named by N and by itself.
# Usage: foundation__flat_options OPTION...
foundation__flat_options() {
	local option index=1
	FOUNDATION__SEL_VALUES=()
	FOUNDATION__SEL_KEYS=()
	FOUNDATION__SEL_LINES=()
	for option in "$@"; do
		FOUNDATION__SEL_VALUES+=("$option")
		FOUNDATION__SEL_KEYS+=("$index"$'\037'"$option")
		FOUNDATION__SEL_LINES+=("0"$'\t'"$index"$'\t'"$option")
		index=$((index + 1))
	done
}

# The tree menu's options: each NODE named by its index path, path, name and value.
# Usage: foundation__tree_options NODE...
foundation__tree_options() {
	local node path value name depth label i counters=()
	FOUNDATION__SEL_VALUES=()
	FOUNDATION__SEL_KEYS=()
	FOUNDATION__SEL_LINES=()
	for node in "$@"; do
		path=${node%%$'\t'*}
		value=$path
		case $node in *$'\t'*) value=${node#*$'\t'} ;; esac
		name=${path##*.}
		depth=$(printf '%s' "$path" | tr -cd '.' | wc -c | tr -d ' ')
		counters[depth]=$((${counters[depth]:-0} + 1))
		# A new node at this depth starts its children's numbering again.
		for ((i = depth + 1; i < ${#counters[@]}; i++)); do counters[i]=0; done
		label=${counters[0]:-0}
		for ((i = 1; i <= depth; i++)); do label="$label.${counters[i]:-0}"; done
		FOUNDATION__SEL_VALUES+=("$value")
		FOUNDATION__SEL_KEYS+=("$label"$'\037'"$path"$'\037'"$name"$'\037'"$value")
		FOUNDATION__SEL_LINES+=("$depth"$'\t'"$label"$'\t'"$name")
	done
}

# Each ITEM through foundation__select_resolve, or as given when it names no option.
# Usage: foundation__resolve_given ITEM...
foundation__resolve_given() {
	local item resolved
	for item in "$@"; do
		resolved=$(foundation__select_resolve "$item") || resolved=$item
		printf '%s\n' "$resolved"
	done
}

# A Yes/No question (Resolve-Selection -ConfirmationMessage): MESSAGE in red, Enter means No, so a
# confirmation never passes on muscle memory. Succeeds on Yes; fails on No and without a terminal
# (reported as such). Usage: foundation_confirm TITLE MESSAGE
foundation_confirm() {
	local answer
	FOUNDATION__SEL_VALUES=(Yes No)
	FOUNDATION__SEL_KEYS=("1"$'\037'"Yes"$'\037'"y" "2"$'\037'"No"$'\037'"n")
	FOUNDATION__SEL_LINES=("0"$'\t'"1"$'\t'"Yes" "0"$'\t'"2"$'\t'"No")
	answer=$(FOUNDATION_SELECTION_DEFAULT=No foundation__select "$1" "$2" 0 0 confirm) || return 1
	[ "$answer" = Yes ]
}

# Succeeds when a prompt can read the keyboard: FOUNDATION_TTY (the suites' answers file), else
# /dev/tty, exists and opens. A command that offers a menu only when it can be answered asks this
# instead of [ -t 0 ], so the suites can drive that menu.
foundation_has_terminal() {
	[ -r "${FOUNDATION_TTY:-/dev/tty}" ] && { : <"${FOUNDATION_TTY:-/dev/tty}"; } 2>/dev/null
}

# ---------------------------------------------------------------------------------------------
# External tools (Confirm-ExternalTool): a command names the tools it needs, and a missing one
# the catalog config/external-tools.conf knows is offered for install.
# ---------------------------------------------------------------------------------------------

# Data lines of external-tools.conf (base, then overlay); nothing when the file does not exist.
foundation__tool_lines() {
	local file
	declare -F conf_lines >/dev/null || foundation_load config || return 1
	file=$(conf_path external-tools.conf) || return 0
	conf_lines "$file"
}

# `KIND PACKAGE` of the last `tool NAME brew|cask PACKAGE` line; fails when NAME has none.
# Usage: foundation__tool_entry NAME
foundation__tool_entry() {
	local line key name kind package found=''
	while IFS= read -r line; do
		read -r key name kind package _ <<<"$line"
		foundation_ieq "$key" tool && [ "$name" = "$1" ] && [ -n "$package" ] || continue
		kind=$(foundation_lower "$kind")
		case $kind in
			brew | cask) found="$kind $package" ;;
		esac
	done < <(foundation__tool_lines)
	[ -n "$found" ] || return 1
	printf '%s' "$found"
}

# What to tell the user when NAME is missing: its last `hint NAME TEXT...` line, else the brew
# command of its `tool` line, else nothing. Usage: foundation__tool_hint NAME
foundation__tool_hint() {
	local line key name rest hint='' entry
	while IFS= read -r line; do
		read -r key name rest <<<"$line"
		foundation_ieq "$key" hint && [ "$name" = "$1" ] && [ -n "$rest" ] && hint=$rest
	done < <(foundation__tool_lines)
	if [ -z "$hint" ] && entry=$(foundation__tool_entry "$1"); then
		case $entry in
			cask\ *) hint="brew install --cask ${entry#cask }" ;;
			*) hint="brew install ${entry#brew }" ;;
		esac
	fi
	printf '%s' "$hint"
}

# Installs one package with Homebrew, the latest version, with brew's own output on standard
# error so a command that prints data stays clean. Standard input is left alone: a cask may ask
# for the password. The only place a tool is installed. Usage: foundation__tool_install brew|cask PACKAGE
foundation__tool_install() {
	if [ "$1" = cask ]; then
		brew install --cask "$2" >&2
	else
		brew install "$2" >&2
	fi
}

# Reports every NAME as missing, each with its hint, and exits 1.
foundation__tool_refuse() {
	local name hint
	for name in "$@"; do
		hint=$(foundation__tool_hint "$name")
		log_error "$name is not installed${hint:+ => $hint}"
	done
	exit 1
}

# Makes sure the tools a command needs are installed: returns when every NAME is on PATH and
# exits 1 otherwise. A missing tool with a `tool` line in external-tools.conf is offered for
# install: one Yes/No question names every missing tool (Enter means No) and Yes installs them
# in order with Homebrew, then looks for each again. Nothing is asked and nothing is installed
# with `mode never`, without a terminal, without brew, or when one of the missing tools has no
# `tool` line: each is then reported with its hint. A tool that is found after its install
# counts as installed whatever brew's status was; one that is still missing ends the command.
# The question and brew's output go to standard error, never to standard output.
# Usage: foundation_require_tool NAME...
foundation_require_tool() {
	local name seen entry mode list='' status i
	local -a missing=() entries=()
	for name in "$@"; do
		command -v "$name" >/dev/null 2>&1 && continue
		for seen in ${missing[@]+"${missing[@]}"}; do [ "$seen" = "$name" ] && continue 2; done
		missing+=("$name")
	done
	[ ${#missing[@]} -gt 0 ] || return 0

	mode=$(foundation__tool_lines | awk 'tolower($1) == "mode" { value = tolower($2) } END { print value }')
	case ${mode:-ask} in
		ask | never) ;;
		*) foundation_die "external-tools.conf: mode must be ask or never, not [$mode]" ;;
	esac

	local offer=1
	[ "${mode:-ask}" = ask ] && command -v brew >/dev/null 2>&1 && foundation_has_terminal || offer=0
	for name in "${missing[@]}"; do
		entry=$(foundation__tool_entry "$name") || {
			offer=0
			break
		}
		entries+=("$entry")
		list="$list${list:+, }$name"
	done
	[ "$offer" -eq 1 ] && foundation_confirm "[Missing Tools]" "Install $list with Homebrew now?" || foundation__tool_refuse "${missing[@]}"

	for ((i = 0; i < ${#missing[@]}; i++)); do
		name=${missing[i]}
		entry=${entries[i]}
		log_title "Installing $name with Homebrew" >&2
		printf '
' >&2
		status=0
		foundation__tool_install "${entry%% *}" "${entry#* }" || status=$?
		hash -r
		command -v "$name" >/dev/null 2>&1 && continue
		[ "$status" -ne 0 ] || foundation_die "$name was installed but is not on PATH => open a new terminal and run the command again"
		foundation_die "Installing $name failed (brew exit status $status) => $(foundation__tool_hint "$name")"
	done
}

# The loop behind the three menus above, over FOUNDATION__SEL_VALUES (what an item resolves to),
# FOUNDATION__SEL_KEYS (the spellings that name it, separated by \037) and FOUNDATION__SEL_LINES
# (DEPTH<TAB>LABEL<TAB>TEXT per menu line). STYLE confirm draws the prompt in red, tree is the menu
# of nested groups. The keys of lib/menu.sh drive the menu where the terminal allows it; everywhere
# else, a pipe in the suites included, the answer is a typed line.
# Usage: foundation__select TITLE PROMPT ALLOW-EMPTY MULTI STYLE
foundation__select() {
	local status
	if ! foundation_has_terminal; then
		log_error "No selection possible without a terminal - pass the name(s) as arguments"
		return 1
	fi
	foundation_load menu || return 1
	if menu_can_use_keys; then
		# In a subshell, so the terminal and the traps are put back however the menu ends.
		(
			menu_open_terminal || exit 3
			foundation__select_loop keys "$@"
		)
		status=$?
		[ "$status" -eq 3 ] || return "$status"
	fi
	foundation__select_loop typed "$@"
}

# foundation__select once it is known how the answer comes, HOW being keys or typed.
# Usage: foundation__select_loop HOW TITLE PROMPT ALLOW-EMPTY MULTI STYLE
# shellcheck disable=SC2034,SC2154 # the menu__* state belongs to menu.sh
foundation__select_loop() {
	local how=$1 title=$2 prompt=$3 allow_empty=$4 multi=$5 style=$6
	local cyan='' green='' red='' reset=''
	if log_use_color 2; then
		cyan=$'\033[36m' green=$'\033[32m' red=$'\033[31m' reset=$'\033[0m'
	fi

	# Resolve-Selection's defaults: a prompt when the caller gives none, and the suffix that
	# tells a multi-select menu apart.
	if [ -z "$prompt" ]; then
		if [ "$multi" = "1" ]; then prompt="Enter selection(s) by number or name"; else prompt="Enter selection by number or name"; fi
	fi
	local default='' default_row=-1 prompt_color=''
	[ "$style" = confirm ] && prompt_color=$red
	if [ -n "${FOUNDATION_SELECTION_DEFAULT:-}" ] && foundation__select_row "$FOUNDATION_SELECTION_DEFAULT"; then
		default=${FOUNDATION__SEL_VALUES[FOUNDATION__SEL_ROW]}
		[ "$style" = tree ] || default_row=$FOUNDATION__SEL_ROW
		[ -n "$default" ] && prompt="$prompt (default: $default)"
	fi
	if [ "$multi" = "1" ]; then prompt="$prompt (space/comma-separated): "; else prompt="$prompt: "; fi

	local line depth label text indent
	printf '\n%s%s%s\n\n' "$cyan" "$title" "$reset" >&2
	if [ "$how" = keys ]; then
		menu__cyan=$cyan menu__green=$green menu__reset=$reset
		menu_load "$multi" "$default_row" "$(foundation__menu_setting page-size 15)" "$(foundation__menu_setting open-levels 1)"
		menu_list "$menu__open"
		printf '%s\n' "${menu__painted[@]}" >&2
	else
		for line in "${FOUNDATION__SEL_LINES[@]}"; do
			IFS=$'\t' read -r depth label text <<<"$line"
			printf -v indent '%*s' $((depth * 2)) ''
			printf ' %s%s[%s%s%s%s]%s %s\n' "$indent" "$cyan" "$reset" "$green" "$label" "$cyan" "$reset" "$text" >&2
		done
	fi

	local reply n attached=1 again='Try again!'
	[ "$style" = tree ] && again='Please try again!'
	while :; do
		if [ "$how" = keys ]; then
			[ "$attached" -eq 1 ] || menu__start
			menu__done=0
			menu_read_selection "$prompt" "$prompt_color" "$attached" || return 1
			# Asked again, the menu stands below an error message, away from the list.
			attached=0
			reply=$menu__typed
			if [ "$menu__picked" != ' ' ]; then
				read -r -a FOUNDATION__SEL_PICKED <<<"$menu__picked"
				foundation__select_print
				return 0
			fi
		else
			printf '\n%s%s%s' "$prompt_color" "$prompt" "$reset" >&2
			IFS= read -r reply <"${FOUNDATION_TTY:-/dev/tty}" || return 1
		fi
		# Separators alone answer nothing either.
		if [ -z "${reply//[$' \t,']/}" ]; then
			if [ -n "$default" ]; then
				printf '%s\n' "$default"
				return 0
			fi
			[ "$allow_empty" = "1" ] && return 0
			printf '\n%s=> Empty input is not allowed. Make a selection!%s\n' "$red" "$reset" >&2
			continue
		fi
		if ! foundation__select_answer "$reply"; then
			for n in "${FOUNDATION__SEL_INVALID[@]}"; do printf '\n%s=> Invalid selection => [%s]%s' "$red" "$n" "$reset" >&2; done
			printf '\n\n%s  %s%s\n' "$cyan" "$again" "$reset" >&2
			continue
		fi
		if [ "$multi" != "1" ] && [ ${#FOUNDATION__SEL_PICKED[@]} -gt 1 ]; then
			printf '\n%s=> Only one selection is allowed!%s\n' "$red" "$reset" >&2
			continue
		fi
		foundation__select_print
		return 0
	done
}

# A setting of config/menu.conf as a whole number, or DEFAULT when it is missing or is none.
# Usage: foundation__menu_setting KEY DEFAULT
foundation__menu_setting() {
	local file value=''
	declare -F conf_value >/dev/null || foundation_load config || return 1
	file=$(conf_path menu.conf) && value=$(conf_value "$file" "$1")
	foundation_whole_number "$value" 0 999999 || value=$2
	printf '%s' "$((10#$value))"
}

# The options a typed REPLY names, as positions in FOUNDATION__SEL_PICKED, each once and in the
# order given. The whole line is tried as one name first, so a name with a space can be typed.
# Fails when an item names no option; those are in FOUNDATION__SEL_INVALID.
# Usage: foundation__select_answer REPLY
foundation__select_answer() {
	local reply items item existing duplicate
	reply=$(foundation_trim "$1")
	IFS=$', \t' read -r -a items <<<"$reply"
	[ ${#items[@]} -gt 1 ] && foundation__select_row "$reply" && items=("$reply")
	FOUNDATION__SEL_PICKED=()
	FOUNDATION__SEL_INVALID=()
	for item in "${items[@]}"; do
		[ -n "$item" ] || continue
		if ! foundation__select_row "$item"; then
			FOUNDATION__SEL_INVALID+=("$item")
			continue
		fi
		duplicate=0
		for existing in ${FOUNDATION__SEL_PICKED[@]+"${FOUNDATION__SEL_PICKED[@]}"}; do
			[ "${FOUNDATION__SEL_VALUES[existing]}" = "${FOUNDATION__SEL_VALUES[FOUNDATION__SEL_ROW]}" ] && duplicate=1
		done
		[ "$duplicate" -eq 1 ] || FOUNDATION__SEL_PICKED+=("$FOUNDATION__SEL_ROW")
	done
	[ ${#FOUNDATION__SEL_INVALID[@]} -eq 0 ]
}

# Prints the value of every option in FOUNDATION__SEL_PICKED. A group stands for everything below
# it, so an entry whose group is picked too is left out: it would be opened or updated twice.
foundation__select_print() {
	local row other depth i covered printed=$'\037'
	for row in "${FOUNDATION__SEL_PICKED[@]}"; do
		covered=0
		depth=${FOUNDATION__SEL_LINES[row]%%$'\t'*}
		# Up the tree from the option: the nearest line above with a lower depth is its group.
		for ((i = row - 1; i >= 0 && depth > 0; i--)); do
			[ "${FOUNDATION__SEL_LINES[i]%%$'\t'*}" -lt "$depth" ] || continue
			depth=${FOUNDATION__SEL_LINES[i]%%$'\t'*}
			for other in "${FOUNDATION__SEL_PICKED[@]}"; do [ "$other" -eq "$i" ] && covered=1; done
		done
		# Two options with one name are one answer.
		case $printed in *$'\037'"${FOUNDATION__SEL_VALUES[row]}"$'\037'*) covered=1 ;; esac
		[ "$covered" -eq 0 ] || continue
		printed=$printed${FOUNDATION__SEL_VALUES[row]}$'\037'
		printf '%s\n' "${FOUNDATION__SEL_VALUES[row]}"
	done
}

# The option ITEM names, as its position in FOUNDATION__SEL_ROW: the one with that number, else the
# one spelled exactly like it, else the first one spelled so in any case.
# Usage: foundation__select_row ITEM
foundation__select_row() {
	local item=$1 separator=$'\037' i restore=0 found=1
	case $item in *"$separator"*) return 1 ;; esac
	for ((i = 0; i < ${#FOUNDATION__SEL_KEYS[@]}; i++)); do
		[ "${FOUNDATION__SEL_KEYS[i]%%"$separator"*}" = "$item" ] || continue
		FOUNDATION__SEL_ROW=$i
		return 0
	done
	for ((i = 0; i < ${#FOUNDATION__SEL_KEYS[@]}; i++)); do
		case $separator${FOUNDATION__SEL_KEYS[i]}$separator in *"$separator$item$separator"*)
			FOUNDATION__SEL_ROW=$i
			return 0
			;;
		esac
	done
	shopt -q nocasematch || {
		shopt -s nocasematch
		restore=1
	}
	for ((i = 0; i < ${#FOUNDATION__SEL_KEYS[@]}; i++)); do
		[[ $separator${FOUNDATION__SEL_KEYS[i]}$separator == *"$separator$item$separator"* ]] || continue
		FOUNDATION__SEL_ROW=$i
		found=0
		break
	done
	[ "$restore" -eq 0 ] || shopt -u nocasematch
	return $found
}

# The value of the option ITEM names. Usage: foundation__select_resolve ITEM
foundation__select_resolve() {
	foundation__select_row "$1" || return 1
	printf '%s' "${FOUNDATION__SEL_VALUES[FOUNDATION__SEL_ROW]}"
}

# ---------------------------------------------------------------------------------------------
# Run directory: per-invocation scratch shared between an Open-Workspace and the commands it
# runs (pre-existing window snapshot, deferred terminal commands).
# ---------------------------------------------------------------------------------------------

foundation_run_dir() {
	if [ -z "${FOUNDATION_RUN_DIR:-}" ] || [ ! -d "$FOUNDATION_RUN_DIR" ]; then
		FOUNDATION_RUN_DIR=$(mktemp -d "${TMPDIR:-/tmp}/foundation.XXXXXX") || return 1
		export FOUNDATION_RUN_DIR
	fi
	printf '%s' "$FOUNDATION_RUN_DIR"
}
