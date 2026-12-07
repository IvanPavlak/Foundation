# shellcheck shell=bash
# Deployment packages of Publish-Project (and its DotnetPublish / NpmRunBuild wrappers): the
# settings of Unix/config/publish.conf, name templates and their tokens, profile and npm discovery,
# a part's version, appsettings pruning, the files a UI build requires and the archive. The pure
# helpers of the Windows Helper module's Publish-Project, without console menus: the command asks,
# these answer.
#
# Settings are read once per run with publish_load [PROJECT]: the `default KEY VALUE` and
# `step NAME STATE` lines before the first section (base, then publish.local.conf, `-LINE` takes a
# base line back), then the project's `[Project]` section (an overlay section replaces the base
# one whole). A scalar key: the project's last line, else the last default line, else the built-in
# fallback (the base file's value). A list key (repeated lines): the project's lines when it has
# any, else the default lines, else the fallback list. Keys compare case-insensitively.
#
# Written to run under bash 3.2 too, like the rest of lib/. Needs lib/config.sh and lib/steps.sh.

PUBLISH_SCALAR_KEYS='output-root package-folder archive api-name ui-name zip-layout zip-root name-transform date-format ui-install ui-build ui-output api-marker ui-marker'
PUBLISH_LIST_KEYS='ui-profiles ui-exclude ui-require api-keep api-prune ui-build-for'
PUBLISH_STEP_NAMES='InstallDependencies PruneAppSettings UiRequire VerifyMarkers OpenFolder'
PUBLISH_TOKENS='{Profile} {Environment} {Project} {Part} {Date} {Desktop} {Downloads} {Dev} {User} {Home} {MachineType} {RepoRoot}'
# The keys whose value is a name: the only templates that take {Version} (publish_expand_name).
PUBLISH_NAME_KEYS='output-root package-folder api-name ui-name zip-root'

# shellcheck disable=SC2034 # PUBLISH_HAS_SECTION and PUBLISH_STEP_STATE are read by the commands that source this file
PUBLISH_CONF=''
PUBLISH__DEFAULTS=''
PUBLISH__SECTION=''
PUBLISH__STEPS=''
PUBLISH_HAS_SECTION=0

# The value a key has with no line anywhere: the base publish.conf's value.
publish__fallback() { # KEY
	case $(foundation_lower "$1") in
		output-root) printf '%s' '{Desktop}' ;;
		package-folder) printf '%s' '{Profile}-package' ;;
		archive) printf '%s' on ;;
		api-name) printf '%s' '{Profile}-api' ;;
		ui-name) printf '%s' '{Profile}-ui' ;;
		zip-layout) printf '%s' Flat ;;
		zip-root) printf '%s' '{Profile}-{Part}' ;;
		name-transform) printf '%s' None ;;
		date-format) printf '%s' yyyy_MM_dd ;;
		ui-install) printf '%s' 'npm ci' ;;
		ui-build) printf '%s' 'npm run build -- --mode {Profile}' ;;
		ui-output) printf '%s' dist ;;
		api-marker) printf '%s' web.config ;;
		ui-marker) printf '%s' index.html ;;
		ui-profiles) printf '%s\n' 'env/.env.*' '.env.*' ;;
		ui-exclude) printf '%s\n' e2e docs ;;
		api-keep) printf '%s\n' appsettings.json 'appsettings.{Environment}.json' ;;
		api-prune) printf '%s\n' 'appsettings*.json' ;;
	esac
}

# The default state of a step with no `step` line.
publish__step_fallback() { # NAME
	case $(foundation_lower "$1") in
		openfolder) printf '%s' ask ;;
		*) printf '%s' on ;;
	esac
}

# The key's spelling of PUBLISH_*_KEYS when KEY is one (case-insensitive); fails otherwise.
publish__known_key() { # KEY
	local known
	for known in $PUBLISH_SCALAR_KEYS $PUBLISH_LIST_KEYS; do
		if foundation_ieq "$known" "$1"; then
			printf '%s' "$known"
			return 0
		fi
	done
	return 1
}

# Reads publish.conf (and its overlay) for PROJECT (none: the defaults only). An unknown line kind,
# key or step name is an error naming the line, so a typo never silently falls back to a default.
# Sets PUBLISH_HAS_SECTION to 1 when PROJECT has a section. Usage: publish_load [PROJECT]
publish_load() {
	local project=${1:-} line kind key rest known section step known_step found
	PUBLISH__DEFAULTS=''
	PUBLISH__SECTION=''
	PUBLISH__STEPS=''
	PUBLISH_HAS_SECTION=0
	PUBLISH_CONF=$(conf_path publish.conf) || PUBLISH_CONF=''
	[ -n "$PUBLISH_CONF" ] || return 0
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		read -r kind key rest <<<"$line"
		case $kind in
			default)
				known=$(publish__known_key "$key") || {
					log_error "publish.conf: unknown key [$key] => $line"
					return 1
				}
				PUBLISH__DEFAULTS+="$known"$'\t'"$rest"$'\n'
				;;
			step)
				found=''
				for known_step in $PUBLISH_STEP_NAMES; do foundation_ieq "$known_step" "$key" && found=$known_step; done
				[ -n "$found" ] || {
					log_error "publish.conf: unknown step [$key] (expected $PUBLISH_STEP_NAMES) => $line"
					return 1
				}
				step=$(foundation_lower "$rest")
				case $step in
					true) step=on ;;
					false) step=off ;;
				esac
				case $found:$step in
					*:on | *:off | OpenFolder:ask) ;;
					*)
						log_error "publish.conf: step [$found] takes on|off$([ "$found" = OpenFolder ] && printf '|ask') => $line"
						return 1
						;;
				esac
				PUBLISH__STEPS+="$found"$'\t'"$step"$'\n'
				;;
			*)
				log_error "publish.conf: a line before the first section is \`default KEY VALUE\` or \`step NAME STATE\` => $line"
				return 1
				;;
		esac
	done < <(conf_lines "$PUBLISH_CONF")
	[ -n "$project" ] || return 0
	section=$(conf_section "$PUBLISH_CONF" "$project") || return 0
	# shellcheck disable=SC2034 # read by the commands that source this file
	PUBLISH_HAS_SECTION=1
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		read -r key rest <<<"$line"
		known=$(publish__known_key "$key") || {
			log_error "publish.conf [$project]: unknown key [$key] => $line"
			return 1
		}
		PUBLISH__SECTION+="$known"$'\t'"$rest"$'\n'
	done <<<"$section"
}

# The last value of KEY in LINES ("key<TAB>value" lines); fails when no line has it.
publish__last() { # LINES KEY
	local key value result='' found=1
	while IFS=$'\t' read -r key value; do
		[ "$key" = "$2" ] || continue
		result=$value
		found=0
	done <<<"$1"
	[ $found -eq 0 ] || return 1
	printf '%s' "$result"
}

# Every value of KEY in LINES, one per line; fails when no line has it.
publish__all() { # LINES KEY
	local key value found=1
	while IFS=$'\t' read -r key value; do
		[ "$key" = "$2" ] || continue
		printf '%s\n' "$value"
		found=0
	done <<<"$1"
	return $found
}

# A scalar setting: the project's line, else the default line, else the fallback. A bare `KEY`
# line is an empty value (an empty api-name writes the API straight into the package folder).
# Usage: publish_setting KEY
publish_setting() {
	local key
	key=$(publish__known_key "$1") || return 1
	publish__last "$PUBLISH__SECTION" "$key" || publish__last "$PUBLISH__DEFAULTS" "$key" || publish__fallback "$key"
}

# Succeeds when the project's own section sets KEY (an explicit ui-build, say).
publish_project_sets() { # KEY
	local key
	key=$(publish__known_key "$1") || return 1
	publish__last "$PUBLISH__SECTION" "$key" >/dev/null
}

# A list setting, one value per line: the project's lines, else the default lines, else the
# fallback list. Usage: publish_list KEY
publish_list() {
	local key
	key=$(publish__known_key "$1") || return 1
	publish__all "$PUBLISH__SECTION" "$key" || publish__all "$PUBLISH__DEFAULTS" "$key" || publish__fallback "$key"
}

# The command of a `ui-build-for PROFILE COMMAND...` line (project, then defaults) for PROFILE,
# matched case-insensitively; fails when there is none. Usage: publish_ui_build_for PROFILE
publish_ui_build_for() {
	local lines line name command
	lines=$(publish__all "$PUBLISH__SECTION" ui-build-for) || lines=''
	lines=$lines$'\n'$(publish__all "$PUBLISH__DEFAULTS" ui-build-for || true)
	while IFS= read -r line; do
		[ -n "$line" ] || continue
		read -r name command <<<"$line"
		if foundation_ieq "$name" "$1"; then
			printf '%s' "$command"
			return 0
		fi
	done <<<"$lines"
	return 1
}

# The state of step NAME for this run into PUBLISH_STEP_STATE (on, off or ask): the fallback, then
# the `step` lines, then --include and --skip (STEP_INCLUDES / STEP_SKIPS of lib/steps.sh: --skip
# wins, with one warning when both name it). Call it in the command's own shell, not in $(...).
# Usage: publish_step NAME
publish_step() {
	# shellcheck disable=SC2034 # STEP_CONFIG is read by step_on
	local name=$1 state item forced=0 STEP_CONFIG=''
	state=$(publish__last "$PUBLISH__STEPS" "$name") || state=$(publish__step_fallback "$name")
	for item in ${STEP_INCLUDES[@]+"${STEP_INCLUDES[@]}"} ${STEP_SKIPS[@]+"${STEP_SKIPS[@]}"}; do
		foundation_ieq "$item" "$name" && forced=1
	done
	if [ "$forced" -eq 1 ]; then
		if step_on "$name" off; then state=on; else state=off; fi
	fi
	# shellcheck disable=SC2034 # read by the commands that source this file
	PUBLISH_STEP_STATE=$state
}

# ---------------------------------------------------------------------------------------------
# Names and tokens
# ---------------------------------------------------------------------------------------------

# A .NET date format (yyyy_MM_dd, the DateFormat of Windows) as a date(1) format: yyyy, yy, MM, dd,
# HH, mm and ss are converted, every other character is kept. Usage: publish_date_format FORMAT
publish_date_format() {
	local format=$1 out='' i=0 c
	while [ $i -lt ${#format} ]; do
		if [ "${format:$i:4}" = yyyy ]; then
			out+=%Y
			i=$((i + 4))
			continue
		fi
		case ${format:$i:2} in
			yy) out+=%y ;;
			MM) out+=%m ;;
			dd) out+=%d ;;
			HH) out+=%H ;;
			mm) out+=%M ;;
			ss) out+=%S ;;
			*)
				c=${format:$i:1}
				[ "$c" = % ] && c=%%
				out+=$c
				i=$((i + 1))
				continue
				;;
		esac
		i=$((i + 2))
	done
	printf '%s' "$out"
}

# NAME through name-transform MODE: None keeps it, Lower lowercases it, Kebab splits words
# (MyClientProd, My Client Prod and my_client_prod all give my-client-prod). An unknown MODE fails.
# Usage: publish_transform NAME MODE
publish_transform() {
	case $(foundation_lower "$2") in
		none) printf '%s' "$1" ;;
		lower) printf '%s' "$1" | tr '[:upper:]' '[:lower:]' ;;
		kebab) printf '%s' "$1" | sed -E 's/([a-z0-9])([A-Z])/\1-\2/g; s/[^A-Za-z0-9]+/-/g; s/^-+//; s/-+$//' | tr '[:upper:]' '[:lower:]' ;;
		*) return 1 ;;
	esac
}

# TEMPLATE with its {Token}s replaced (case-insensitive names): {Profile}, {Project}, {Part} and
# {Date} from PUBLISH_T_PROFILE, PUBLISH_T_PROJECT, PUBLISH_T_PART and PUBLISH_T_DATE, {Environment}
# from PUBLISH_T_ENVIRONMENT (the profile when unset), and the path
# tokens {Desktop} (~/Desktop), {Downloads}, {Dev} (the dev root), {User} and {Home} ($HOME),
# {MachineType} and {RepoRoot} ($DOTFILES_ROOT). An unknown token is an error naming it, and so
# is {Version}, which only a name takes (publish_expand_name).
# Usage: publish_expand TEMPLATE
publish_expand() {
	local rest=$1 out='' token value re='\{([A-Za-z]+)\}'
	while [[ $rest =~ $re ]]; do
		token=${BASH_REMATCH[0]}
		out+=${rest%%"$token"*}
		rest=${rest#*"$token"}
		case $(foundation_lower "${BASH_REMATCH[1]}") in
			profile) value=${PUBLISH_T_PROFILE:-} ;;
			environment) value=${PUBLISH_T_ENVIRONMENT:-${PUBLISH_T_PROFILE:-}} ;;
			project) value=${PUBLISH_T_PROJECT:-} ;;
			part) value=${PUBLISH_T_PART:-} ;;
			date) value=${PUBLISH_T_DATE:-} ;;
			desktop) value=$HOME/Desktop ;;
			downloads) value=$HOME/Downloads ;;
			dev) value=$(foundation_dev_root) ;;
			user | home) value=$HOME ;;
			machinetype) value=$(foundation_machine_type) ;;
			reporoot) value=$DOTFILES_ROOT ;;
			version)
				if [ "${PUBLISH__NAME:-0}" != 1 ]; then
					log_error "Token $token in [$1] is for names only ($PUBLISH_NAME_KEYS)"
					return 1
				fi
				value=${PUBLISH_T_VERSION:-}
				if [ -z "$value" ]; then
					log_error "Token $token in [$1] has no value - no <Version> in the .csproj, no version in package.json"
					return 1
				fi
				;;
			*)
				log_error "Unknown token $token in [$1] (known: $PUBLISH_TOKENS)"
				return 1
				;;
		esac
		out+=$value
	done
	printf '%s' "$out$rest"
}

# TEMPLATE of a name (the PUBLISH_NAME_KEYS) with its tokens replaced: publish_expand, plus {Version}
# from PUBLISH_T_VERSION, the version of the part being named. A name that uses {Version} while
# PUBLISH_T_VERSION is empty is an error, never a name with a hole in it.
# Usage: publish_expand_name TEMPLATE
publish_expand_name() {
	local PUBLISH__NAME=1
	publish_expand "$1"
}

# The version of a part, the source of {Version}: the first non-empty <Version> element of a
# .csproj, or the `version` of a package.json (jq). Nothing when PATH is missing or has none.
# Usage: publish_part_version PATH
publish_part_version() {
	[ -f "$1" ] || return 0
	case ${1##*/} in
		package.json) jq -r '.version // empty' "$1" 2>/dev/null | head -n 1 | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' ;;
		*) sed -n 's:.*<Version>[[:space:]]*\([^<]*[^<[:space:]]\)[[:space:]]*</Version>.*:\1:p' "$1" | head -n 1 ;;
	esac
	return 0
}

# ---------------------------------------------------------------------------------------------
# Discovery
# ---------------------------------------------------------------------------------------------

# The projects under ROOT that have publish profiles, as "CSPROJ<TAB>COUNT", sorted; bin, obj,
# node_modules and the folders whose name starts with a dot (.git, tool worktrees) are skipped.
# Usage: publish_api_projects ROOT
publish_api_projects() {
	local csproj count
	while IFS= read -r csproj; do
		count=$(find "$(dirname "$csproj")/Properties/PublishProfiles" -maxdepth 1 -name '*.pubxml' 2>/dev/null | wc -l | tr -d ' ')
		[ "$count" -gt 0 ] && printf '%s\t%s\n' "$csproj" "$count"
	done < <(find "$1" -mindepth 1 \( -type d \( -name bin -o -name obj -o -name node_modules -o -name '.*' \) -prune \) -o \( -type f -name '*.csproj' -print \) 2>/dev/null | LC_ALL=C sort)
	return 0
}

# The API profiles of a project: its Properties/PublishProfiles/*.pubxml names, sorted.
# Usage: publish_pubxml_profiles CSPROJ
publish_pubxml_profiles() {
	local pubxml name
	while IFS= read -r pubxml; do
		name=${pubxml##*/}
		printf '%s\n' "${name%.pubxml}"
	done < <(find "$(dirname "$1")/Properties/PublishProfiles" -maxdepth 1 -name '*.pubxml' 2>/dev/null | LC_ALL=C sort)
	return 0
}

# The text of the first <ELEMENT> of the publish profile PROFILE of CSPROJ, trimmed, or nothing
# when the .pubxml is missing or has no such element. The file is read as a whole and its
# comments are dropped first, so a value on a line of its own is found and a commented-out
# element is not. Usage: publish_pubxml_element CSPROJ PROFILE ELEMENT
publish_pubxml_element() {
	local pubxml
	pubxml="$(dirname "$1")/Properties/PublishProfiles/$2.pubxml"
	[ -f "$pubxml" ] || return 0
	awk -v el="$3" '
		BEGIN { RS = "\001" }
		{
			gsub(/[\r\n]/, " ")
			while ((i = index($0, "<!--")) > 0) {
				j = index(substr($0, i), "-->")
				if (j == 0) { $0 = substr($0, 1, i - 1); break }
				$0 = substr($0, 1, i - 1) substr($0, i + j + 2)
			}
			open = "<" el ">"
			i = index($0, open)
			if (i == 0) exit
			rest = substr($0, i + length(open))
			j = index(rest, "</" el ">")
			if (j == 0) exit
			value = substr(rest, 1, j - 1)
			gsub(/^[ \t]+|[ \t]+$/, "", value)
			if (value != "") print value
			exit
		}
	' "$pubxml"
	return 0
}

# The EnvironmentName the publish profile PROFILE of CSPROJ sets (its first <EnvironmentName>
# element), or nothing when the .pubxml is missing or sets none. A profile's name and the
# environment it publishes for may differ ("My Client Test" for "my-client-test"); the environment
# names the appsettings.<Environment>.json file the app reads. Usage: publish_pubxml_environment CSPROJ PROFILE
publish_pubxml_environment() {
	publish_pubxml_element "$1" "$2" EnvironmentName
}

# The WebPublishMethod the publish profile PROFILE of CSPROJ sets (FileSystem, MSDeploy, FTP...),
# or nothing when the .pubxml is missing or sets none. Publish-Project packages FileSystem
# profiles only: dotnet publish runs a profile's own method, and an output folder does not stop
# a Web Deploy. Usage: publish_pubxml_method CSPROJ PROFILE
publish_pubxml_method() {
	publish_pubxml_element "$1" "$2" WebPublishMethod
}

# The build configuration the publish profile PROFILE of CSPROJ names (its first
# <LastUsedBuildConfiguration> element), or nothing when the .pubxml is missing or names none.
# The dotnet CLI does not read it from the profile, and its own default is Debug for a project
# that targets a framework older than net8.0. Usage: publish_pubxml_configuration CSPROJ PROFILE
publish_pubxml_configuration() {
	publish_pubxml_element "$1" "$2" LastUsedBuildConfiguration
}

# The UI profiles of DIR: the files the GLOBs (relative to DIR, the ui-profiles lines) match,
# named after their .env. suffix, without .env, .env.development, .env.local and the *.local
# files; sorted, each once. Usage: publish_env_profiles DIR GLOB...
publish_env_profiles() {
	local dir=$1 glob file name profile
	shift
	(
		shopt -s nullglob
		cd "$dir" 2>/dev/null || exit 0
		for glob in "$@"; do
			# shellcheck disable=SC2206 # the glob is meant to expand
			for file in $glob; do
				[ -f "$file" ] || continue
				name=${file##*/}
				case $name in .env.*) ;; *) continue ;; esac
				profile=${name#.env.}
				case $profile in '' | development | local | *.local) continue ;; esac
				printf '%s\n' "$profile"
			done
		done
	) | LC_ALL=C sort -u
}

# The env file of PROFILE in DIR through the GLOBs, the first match (the name compared
# case-insensitively, as on Windows); fails when none.
# Usage: publish_env_file DIR PROFILE GLOB...
publish_env_file() {
	local dir=$1 profile=$2 glob file
	shift 2
	(
		shopt -s nullglob
		cd "$dir" 2>/dev/null || exit 1
		for glob in "$@"; do
			# shellcheck disable=SC2206 # the glob is meant to expand
			for file in $glob; do
				if [ -f "$file" ] && foundation_ieq "${file##*/}" ".env.$profile"; then
					printf '%s' "$file"
					exit 0
				fi
			done
		done
		exit 1
	)
}

# The npm scripts of DIR/package.json, one name per line (jq).
publish_npm_scripts() { # DIR
	[ -f "$1/package.json" ] || return 0
	jq -r '(.scripts // {}) | keys[]' "$1/package.json" 2>/dev/null || true
}

# The suffixes of DIR's build:* scripts (build:dev gives dev), the profiles of a script-per-env UI.
publish_build_suffixes() { # DIR
	local script
	while IFS= read -r script; do
		case $script in build:?*) printf '%s\n' "${script#build:}" ;; esac
	done < <(publish_npm_scripts "$1")
	return 0
}

# Succeeds when DIR has an npm script matching GLOB (build:* or an exact name).
publish_has_script() { # DIR GLOB
	local script
	while IFS= read -r script; do
		# shellcheck disable=SC2053 # GLOB is a pattern
		[[ $script == $2 ]] && return 0
	done < <(publish_npm_scripts "$1")
	return 1
}

# The npm script a UI build command runs, as a glob ({Profile} becomes *): the word after
# `npm run` / `npm run-script` / `pnpm run` / `bun run`, or after a plain `yarn` / `pnpm`; empty when
# the command runs no script. Usage: publish_template_script COMMAND
publish_template_script() {
	local words=() script=''
	read -r -a words <<<"$1"
	case ${words[0]:-}:${words[1]:-} in
		npm:run | npm:run-script | pnpm:run | yarn:run | bun:run) script=${words[2]:-} ;;
		yarn:* | pnpm:*) case ${words[1]:-} in -* | install | ci | add | exec | dlx | '') ;; *) script=${words[1]} ;; esac ;;
	esac
	script=${script//\{Profile\}/*}
	script=${script//\{profile\}/*}
	printf '%s' "$script"
}

# The npm projects under START that can build: a package.json outside node_modules, the folders
# whose name starts with a dot (.git, tool worktrees) and the EXCLUDE folder names
# (case-insensitive) whose scripts hold one of the GLOBs (none: any). One folder per line,
# sorted. Usage: publish_npm_candidates START GLOB... -- EXCLUDE...
publish_npm_candidates() {
	local start=$1 globs=() expr=() name manifest dir glob
	shift
	while [ $# -gt 0 ] && [ "$1" != -- ]; do
		[ -n "$1" ] && globs+=("$1")
		shift
	done
	[ $# -eq 0 ] || shift
	expr=(-name node_modules -o -name '.*')
	for name in "$@"; do
		[ -n "$name" ] && expr+=(-o -iname "$name")
	done
	while IFS= read -r manifest; do
		dir=$(dirname "$manifest")
		if [ ${#globs[@]} -eq 0 ]; then
			printf '%s\n' "$dir"
			continue
		fi
		for glob in "${globs[@]}"; do
			if publish_has_script "$dir" "$glob"; then
				printf '%s\n' "$dir"
				break
			fi
		done
	done < <(find "$start" -mindepth 1 \( -type d \( "${expr[@]}" \) -prune \) -o \( -type f -name package.json -print \) 2>/dev/null | LC_ALL=C sort)
	return 0
}

# The git root of DIR; outside a repository the git root of FALLBACK, else FALLBACK itself
# (FALLBACK defaults to DIR). Usage: publish_git_root DIR [FALLBACK]
publish_git_root() {
	git -C "$1" rev-parse --show-toplevel 2>/dev/null && return 0
	if [ -n "${2:-}" ]; then
		git -C "$2" rev-parse --show-toplevel 2>/dev/null && return 0
	fi
	(cd "${2:-$1}" && pwd -P)
}

# ---------------------------------------------------------------------------------------------
# Package checks and archive
# ---------------------------------------------------------------------------------------------

# Deletes the files at the top of DIR that match a PRUNE glob and no KEEP glob (each a
# newline-separated list), printing each name removed. Usage: publish_prune DIR KEEP PRUNE
publish_prune() {
	local dir=$1 keep=$2 prune=$3 file name pattern pruned kept
	for file in "$dir"/*; do
		[ -f "$file" ] || continue
		name=${file##*/}
		pruned=0
		kept=0
		while IFS= read -r pattern; do
			# shellcheck disable=SC2053 # a glob
			[ -n "$pattern" ] && [[ $name == $pattern ]] && pruned=1
		done <<<"$prune"
		[ "$pruned" -eq 1 ] || continue
		while IFS= read -r pattern; do
			# shellcheck disable=SC2053 # a glob
			[ -n "$pattern" ] && [[ $name == $pattern ]] && kept=1
		done <<<"$keep"
		[ "$kept" -eq 0 ] || continue
		rm -f -- "$file" && printf '%s\n' "$name"
	done
	return 0
}

# The files a UI build requires that DIR lacks: each NAME (the expanded ui-require lines, relative
# to DIR, or absolute) that is no file, one per line as given; prints nothing when all are there.
# Usage: publish_missing_files DIR NAME...
publish_missing_files() {
	local dir=$1 name
	shift
	for name in "$@"; do
		[ -n "$name" ] || continue
		case $name in
			/*) [ -f "$name" ] || printf '%s\n' "$name" ;;
			*) [ -f "$dir/$name" ] || printf '%s\n' "$name" ;;
		esac
	done
	return 0
}

# Archives the contents of SOURCE into ZIP (an absolute path that must not exist yet) with zip -r -X
# (no extra attributes, no __MACOSX): Flat puts them at the top of the archive, Wrapped under one
# folder ROOT. SOURCE is moved by Wrapped. .DS_Store files are left out.
# Usage: publish_zip SOURCE ZIP Flat|Wrapped [ROOT]
publish_zip() {
	local source=$1 zip=$2 layout=$3 root=${4:-} wrap
	case $(foundation_lower "$layout") in
		flat) (cd "$source" && zip -r -X -q "$zip" . -x '*.DS_Store') ;;
		wrapped)
			case $root in '' | */* | . | ..)
				log_error "zip-root [$root] must be one folder name"
				return 1
				;;
			esac
			wrap=$source.wrap
			mkdir -p "$wrap" && mv "$source" "$wrap/$root" || return 1
			(cd "$wrap" && zip -r -X -q "$zip" "$root" -x '*.DS_Store')
			;;
		*)
			log_error "zip-layout [$layout] must be Flat or Wrapped"
			return 1
			;;
	esac
}

# ---------------------------------------------------------------------------------------------
# External processes: the only places Publish-Project starts dotnet, the UI's own commands and
# Finder (zip is started by publish_zip, git by publish_git_root, jq by publish_npm_scripts and
# publish_part_version)
# ---------------------------------------------------------------------------------------------

# dotnet publish of CSPROJ with publish profile PROFILE into OUTPUT (the pubxml PublishUrl is
# ignored), built as CONFIGURATION (default Release; always passed, see
# publish_pubxml_configuration). Usage: publish_dotnet_publish CSPROJ PROFILE OUTPUT [CONFIGURATION]
publish_dotnet_publish() {
	dotnet publish "$1" -p:PublishProfile="$2" -o "$3" -c "${4:-Release}"
}

# Runs COMMAND (its words, no shell) in DIR: the dependency install and the UI build.
# Usage: publish_run_in DIR COMMAND [ARGUMENT...]
publish_run_in() {
	local dir=$1
	shift
	(cd "$dir" && "$@")
}

# Opens DIR in Finder. Usage: publish_open_folder DIR
publish_open_folder() {
	foundation_launch open "$1"
}

# Writes the file STAMP dated two seconds ago (slack for filesystems that round write times): the
# start of a UI build, for publish_fresh_output. Usage: publish_stamp STAMP
publish_stamp() {
	local started
	started=$(($(date +%s) - 2))
	mkdir -p "$(dirname "$1")" || return 1
	# BSD date takes the epoch with -r, GNU date with -d @.
	touch -t "$(date -r "$started" +%Y%m%d%H%M.%S 2>/dev/null || date -d "@$started" +%Y%m%d%H%M.%S)" "$1"
}

# Succeeds when DIR holds a file written after STAMP (publish_stamp): the output of this build,
# not a folder an earlier build left. Usage: publish_fresh_output DIR STAMP
publish_fresh_output() {
	[ -n "$(find "$1" -type f -newer "$2" 2>/dev/null | head -n 1)" ]
}

# The modification time of PATH as YYYY-MM-DD HH:MM (BSD stat, else GNU stat).
publish_mtime() { # PATH
	stat -f '%Sm' -t '%Y-%m-%d %H:%M' "$1" 2>/dev/null || stat -c '%y' "$1" 2>/dev/null | cut -c1-16
}
