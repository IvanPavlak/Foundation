#!/usr/bin/env bats
# Install-CondaEnvironments against a stand-in for conda with environment files in the test folder:
# only missing environments are created and named after their file, env lines select files, NAME
# arguments replace them, --recreate removes and creates again, update-base is opt-in and skipped
# with NAME arguments, asks for the newest version by number and trusts only the version read
# afterwards, the output of a failed search reaches the session log, a Terms of Service refusal
# gets the hint, --list and --dry-run create nothing, a missing folder is skipped, no conda is
# skipped with a warning (hide_tool keeps the real conda out of reach).
#
# The stand-in reads: $CONDA_ENVS, its environments; $CONDA_VERSION_FILE, the file with its
# installed version; $CONDA_OFFERS, the versions it offers; $CONDA_FAIL, printed by the subcommands
# of $CONDA_FAIL_ON (default: every changing one), which then fail; $CONDA_STUCK, set when an
# install leaves the version alone; $CONDA_UPDATE_TO, the version an update moves to; $CONDA_TOS and
# $CONDA_INFO, the JSON of `conda tos` and `conda info`.

load ../../helpers

setup() {
	setup_foundation
	copy_fixture_config
	envs=$BATS_TEST_TMPDIR/envs
	mkdir -p "$envs"
	printf 'name: One\n' >"$envs/One.yml"
	printf 'name: Two\n' >"$envs/Two.yml"
	export CONDA_ENVS=''
	export CONDA_VERSION_FILE=$BATS_TEST_TMPDIR/conda-version CONDA_OFFERS='25.1.1 26.9.0 26.11.0'
	echo 25.1.1 >"$CONDA_VERSION_FILE"
	stub_tool conda 'fail() { case " ${CONDA_FAIL_ON:-env install update} " in *" $1 "*) [ -z "$CONDA_FAIL" ] || { echo "$CONDA_FAIL"; exit 1; } ;; esac; }
case "$1 $2" in
	"tos --json") printf "%s\n" "$CONDA_TOS" ;;
	"info --json") printf "%s\n" "$CONDA_INFO" ;;
	"--version "*) echo "conda $(cat "$CONDA_VERSION_FILE")" ;;
	"env list") printf "# conda environments:\n#\nbase                 /opt/conda\n%s\n" "$CONDA_ENVS" ;;
	"search "*)
		fail search
		printf "Loading channels: done\n# Name                       Version           Build  Channel\n"
		for offer in $CONDA_OFFERS; do printf "conda  %s  py312_0  pkgs/main\n" "$offer"; done
		;;
	"install "*)
		fail install
		[ -n "$CONDA_STUCK" ] || echo "${6#conda=}" >"$CONDA_VERSION_FILE"
		;;
	"update "*)
		fail update
		[ -z "$CONDA_UPDATE_TO" ] || echo "$CONDA_UPDATE_TO" >"$CONDA_VERSION_FILE"
		;;
	*) fail "$1" ;;
esac'
	[ "$(command -v conda)" = "$BATS_TEST_TMPDIR/tools/conda" ] || {
		echo "stub guard: conda resolves to $(command -v conda)" >&2
		return 1
	}
	cmd=$UNIX_DIR/modules/Bootstrap/bin/Install-CondaEnvironments
}

conf() { printf '%s\n' "$@" >"$FOUNDATION_CONFIG_DIR/conda-environments.conf"; }
changes() { grep -E '^conda (env create|env remove|install|update)' "$BATS_TEST_TMPDIR/tool.log" 2>/dev/null || true; }

@test "without env lines every file is created, an existing environment is left alone" {
	conf "directory $envs"
	CONDA_ENVS='one                  /opt/conda/envs/one' run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ "$(changes)" = "conda env create -n Two -f $envs/Two.yml" ]
}

@test "env lines select the files, a missing file is skipped with a warning" {
	conf "directory $envs" "env Two.yml" "env Missing"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ "$(changes)" = "conda env create -n Two -f $envs/Two.yml" ]
	[[ $output == *"No environment file, skipped"* ]]
}

@test "a directory relative to the repository root and an @TYPE env line" {
	mkdir -p "$BATS_TEST_TMPDIR/root/Envs"
	cp "$envs/One.yml" "$envs/Two.yml" "$BATS_TEST_TMPDIR/root/Envs/"
	conf "directory Envs" "env One" "@Work env Two"
	DOTFILES_ROOT=$BATS_TEST_TMPDIR/root CONF_MACHINE_TYPE=Laptop run "${BASH:-bash}" "$cmd"
	[ "$(changes)" = "conda env create -n One -f $BATS_TEST_TMPDIR/root/Envs/One.yml" ]
}

@test "update-base on updates base first, off (the default) does not" {
	conf "directory $envs" "env One"
	run "${BASH:-bash}" "$cmd"
	[ "$(changes)" = "conda env create -n One -f $envs/One.yml" ]
	rm -f "$BATS_TEST_TMPDIR/tool.log"
	conf "directory $envs" "env One" "update-base on"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ "$(changes)" = $'conda install -n base -c defaults conda=26.11.0 -y\nconda env create -n One -f '"$envs/One.yml" ]
	[[ $output == *"Updated conda => 26.11.0"* ]]
}

@test "update-base on installs nothing when base has the newest conda or a newer one" {
	conf "directory $envs" "env One" "update-base on"
	for version in 26.11.0 26.12.1; do
		rm -f "$BATS_TEST_TMPDIR/tool.log"
		echo "$version" >"$CONDA_VERSION_FILE"
		run "${BASH:-bash}" "$cmd"
		[ "$status" -eq 0 ]
		[[ $output == *"already the newest version => $version"* ]]
		[ "$(changes)" = "conda env create -n One -f $envs/One.yml" ]
	done
}

@test "update-base on leaves out an offered version that is not plain numbers" {
	conf "directory $envs" "env One" "update-base on"
	CONDA_OFFERS='26.9.0 27.1.0rc1' run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[[ $(changes) == *"conda=26.9.0 -y"* ]]
}

@test "a conda install that fails falls back to conda update, and a base left behind fails the run" {
	conf "directory $envs" "env One" "update-base on"
	CONDA_FAIL='pin on python' CONDA_FAIL_ON=install run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	[[ $output == *"conda in base is 25.1.1, the newest is 26.11.0"* ]]
	[ "$(changes)" = $'conda install -n base -c defaults conda=26.11.0 -y\nconda update -n base -c defaults conda -y\nconda env create -n One -f '"$envs/One.yml" ]
}

@test "a conda update that reaches the newest version after a failed install is a success" {
	conf "directory $envs" "env One" "update-base on"
	CONDA_FAIL='connection lost' CONDA_FAIL_ON=install CONDA_UPDATE_TO=26.11.0 run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[[ $output == *"Updated conda => 26.11.0"* ]]
}

@test "a conda install that succeeds without moving the version fails the run" {
	conf "directory $envs" "env One" "update-base on"
	CONDA_STUCK=1 run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	[[ $output == *"conda in base is 25.1.1, the newest is 26.11.0"* ]]
	[ "$(changes)" = $'conda install -n base -c defaults conda=26.11.0 -y\nconda env create -n One -f '"$envs/One.yml" ]
}

@test "a conda version that cannot be read updates nothing and fails the run, the environments are still created" {
	conf "directory $envs" "env One" "update-base on"
	CONDA_FAIL='CondaToSNonInteractiveError: Terms of Service have not been accepted' CONDA_FAIL_ON=search run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	[[ $output == *"conda tos accept"*"Could not find the newest conda version"* ]]
	[ "$(changes)" = "conda env create -n One -f $envs/One.yml" ]
	rm -f "$BATS_TEST_TMPDIR/tool.log"
	CONDA_OFFERS='' run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	[[ $output == *"Could not find the newest conda version"* ]]
	[ "$(changes)" = "conda env create -n One -f $envs/One.yml" ]
	rm -f "$BATS_TEST_TMPDIR/tool.log"
	echo broken >"$CONDA_VERSION_FILE"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	[[ $output == *"Could not read the installed conda version"* ]]
	[ "$(changes)" = "conda env create -n One -f $envs/One.yml" ]
}

@test "the output of a failed conda search reaches the session log and the console" {
	export FOUNDATION_LOG_FILE=$BATS_TEST_TMPDIR/session.log
	: >"$FOUNDATION_LOG_FILE"
	conf "directory $envs" "env One" "update-base on"
	CONDA_FAIL='CondaHTTPError: HTTP 000 CONNECTION FAILED' CONDA_FAIL_ON=search run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	[[ $output == *"CondaHTTPError: HTTP 000 CONNECTION FAILED"* ]]
	grep -qx 'CondaHTTPError: HTTP 000 CONNECTION FAILED' "$FOUNDATION_LOG_FILE"
}

@test "NAME arguments take only those files, in any case, whatever the env lines say" {
	conf "directory $envs" "env One"
	run "${BASH:-bash}" "$cmd" two.yml
	[ "$status" -eq 0 ]
	[ "$(changes)" = "conda env create -n Two -f $envs/Two.yml" ]
}

@test "a NAME without a file is an error and the other names still run" {
	conf "directory $envs"
	run "${BASH:-bash}" "$cmd" Missing,Two
	[ "$status" -ne 0 ]
	[[ $output == *"No environment file for [Missing]"* ]]
	[ "$(changes)" = "conda env create -n Two -f $envs/Two.yml" ]
}

@test "--recreate removes an existing environment and creates it again, without it the environment is left alone" {
	conf "directory $envs"
	CONDA_ENVS='One                  /opt/conda/envs/One' run "${BASH:-bash}" "$cmd" One
	[ "$status" -eq 0 ]
	[ -z "$(changes)" ]
	CONDA_ENVS='One                  /opt/conda/envs/One' run "${BASH:-bash}" "$cmd" One -Recreate
	[ "$status" -eq 0 ]
	[ "$(changes)" = $'conda env remove -n One -y\nconda env create -n One -f '"$envs/One.yml" ]
}

@test "--recreate of a missing environment only creates it, --dry-run prints the remove and the create" {
	conf "directory $envs"
	run "${BASH:-bash}" "$cmd" Two --recreate
	[ "$(changes)" = "conda env create -n Two -f $envs/Two.yml" ]
	rm -f "$BATS_TEST_TMPDIR/tool.log"
	CONDA_ENVS='One                  /opt/conda/envs/One' run "${BASH:-bash}" "$cmd" One --recreate --dry-run
	[[ $output == *"conda env remove -n One -y"*"conda env create -n One -f $envs/One.yml"* ]]
	[ -z "$(changes)" ]
}

@test "update-base on is skipped on a run with NAME arguments" {
	conf "directory $envs" "update-base on"
	run "${BASH:-bash}" "$cmd" One
	[ "$(changes)" = "conda env create -n One -f $envs/One.yml" ]
}

@test "a refused Terms of Service fails the run with the accept command" {
	conf "directory $envs" "env One"
	CONDA_FAIL='CondaToSNonInteractiveError: Terms of Service have not been accepted' run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	[[ $output == *"conda tos accept"* ]]
}

@test "--list and --dry-run create nothing" {
	conf "directory $envs" "update-base on"
	CONDA_ENVS='One                  /opt/conda/envs/One' run "${BASH:-bash}" "$cmd" --list
	[[ $output == *"One"*"exists"* ]]
	[[ $output == *"Two"*"missing"* ]]
	run "${BASH:-bash}" "$cmd" --dry-run
	[ "$status" -eq 0 ]
	[[ $output == *"conda install -n base -c defaults conda=26.11.0 -y"* ]]
	[[ $output == *"conda env create -n Two -f $envs/Two.yml"* ]]
	[ -z "$(changes)" ]
}

@test "a missing folder is skipped with nothing created, a missing config and an unknown argument are errors" {
	conf "directory $BATS_TEST_TMPDIR/nowhere" "env One"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ -z "$(changes)" ]
	run "${BASH:-bash}" "$cmd" --bogus
	[ "$status" -ne 0 ]
	rm -f "$FOUNDATION_CONFIG_DIR/conda-environments.conf"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
}

@test "no conda is skipped with a warning, not a failure, and nothing is created" {
	conf "directory $envs"
	hide_tool conda
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[[ $output == *"conda is not installed"* ]]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
}

# One channel of `conda tos --json`. Usage: terms NAME ACCEPTED OUTDATED
terms() { printf '  "https://repo.example.invalid/%s": {\n    "text": "TERMS {1}",\n    "tos_accepted": %s,\n    "outdated": %s\n  },\n' "$1" "$2" "$3"; }
accepted() { sed -n 's/^conda tos accept .*--channel //p' "$BATS_TEST_TMPDIR/tool.log"; }
info_of() {
	printf '{\n  "channels": [\n'
	printf '    "https://repo.example.invalid/%s/noarch",\n' "$@"
	printf '    "https://conda.example.invalid/x/noarch"\n  ],\n  "other": 1\n}\n'
}

@test "pending terms: Yes accepts them for the channels in use only, then creates" {
	conf "directory $envs" "env One"
	CONDA_TOS=$(printf '{\n%s\n%s\n%s\n%s\n}' "$(terms new false false)" "$(terms updated true true)" "$(terms fine true false)" "$(terms unused false false)")
	CONDA_INFO=$(info_of new updated fine)
	export CONDA_TOS CONDA_INFO
	echo y >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ "$(accepted)" = $'https://repo.example.invalid/new\nhttps://repo.example.invalid/updated' ]
	[ "$(changes)" = "conda env create -n One -f $envs/One.yml" ]
	# Channels that cannot be read: every pending one counts.
	rm -f "$BATS_TEST_TMPDIR/tool.log"
	CONDA_INFO=broken FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd"
	[ "$(accepted | wc -l | tr -d ' ')" -eq 3 ]
}

@test "pending terms: No, Enter or no terminal creates nothing and leaves conda alone" {
	conf "directory $envs" "env One" "update-base on"
	CONDA_TOS=$(terms new false false)
	export CONDA_TOS
	for answer in n ''; do
		printf '%s\n' "$answer" >"$BATS_TEST_TMPDIR/answers"
		FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd"
		[ "$status" -eq 0 ]
		[[ $output == *"Terms of Service not accepted"* ]]
	done
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[[ $output == *"Terms of Service not accepted"* ]]
	[ -z "$(changes)" ]
	[ -z "$(accepted)" ]
}

@test "pending terms are not asked about when there is nothing to create or in a dry run" {
	conf "directory $envs" "env One"
	CONDA_TOS=$(terms new false false)
	export CONDA_TOS
	CONDA_ENVS='One                  /opt/conda/envs/One' run "${BASH:-bash}" "$cmd"
	[[ $output == *"already exists"* ]]
	[[ $output != *"Terms of Service"* ]]
	run "${BASH:-bash}" "$cmd" --dry-run
	[[ $output == *"conda env create -n One"* ]]
}

@test "--ask-only prints only the answer and changes nothing, --answers takes it from stdin" {
	conf "directory $envs" "env One"
	CONDA_TOS=$(terms new false false)
	export CONDA_TOS
	echo y >"$BATS_TEST_TMPDIR/answers"
	answer=$(FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers "${BASH:-bash}" "$cmd" --ask-only 2>/dev/null)
	[ "$answer" = Yes ]
	[ -z "$(changes)" ]
	[ -z "$(accepted)" ]
	run "${BASH:-bash}" "$cmd" --answers <<<No
	[ "$status" -eq 0 ]
	[ -z "$(changes)" ]
	run "${BASH:-bash}" "$cmd" --answers <<<Yes
	[ "$status" -eq 0 ]
	[ "$(accepted)" = https://repo.example.invalid/new ]
	[ "$(changes)" = "conda env create -n One -f $envs/One.yml" ]
	# Nothing pending: no question. No conda yet: asked for the one the run installs.
	CONDA_TOS=$(terms new true false) FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd" --ask-only
	[ "$status" -eq 1 ]
	[ -z "$output" ]
	hide_tool conda
	answer=$(FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers "${BASH:-bash}" "$cmd" --ask-only 2>/dev/null)
	[ "$answer" = Yes ]
}
