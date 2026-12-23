#!/usr/bin/env bats
# Bootstrap's questions first: what the enabled steps need to know is asked before the first step and
# handed to each step through stdin, only for steps that run, never in a dry run or without a
# terminal; a Yes to logging out is asked again after a failure. Shares tests/bootstrap-command.bash.

load ../../helpers
load ../../bootstrap-command

setup() {
	setup_foundation
	bootstrap_sandbox
	stub_tool conda
	# The commands with a question: --ask-only answers from $ASK_<Name> (none: status 1), --answers
	# logs what it reads.
	for name in Rename-Machine Install-CondaEnvironments Configure-NuGetConfig Configure-NpmConfig; do
		{
			printf '#!/bin/sh\necho "cmd %s $*" >>"%s/tool.log"\n' "$name" "$BATS_TEST_TMPDIR"
			printf 'case " $* " in\n*" --ask-only "*) [ -n "$ASK" ] || exit 1; printf "%%s\\n" "$ASK %s" ;;\n' "$name"
			printf '*" --answers "*) echo "answer %s: $(cat)" >>"%s/tool.log" ;;\nesac\n' "$name" "$BATS_TEST_TMPDIR"
		} >"$BOOTSTRAP_COMMAND_DIR/$name"
	done
	export ASK=secret
}

# Answers that every prompt reads on from, where a file would start over.
typed() {
	exec 7< <(printf '%s\n' "$@")
	export FOUNDATION_TTY=/dev/fd/7
}

@test "every question comes before the first step, and each step gets its own answer" {
	{
		all_off
		printf 'step %s on\n' DockPins CondaEnvironments NuGetConfig NpmConfig Logout
	} >"$FOUNDATION_CONFIG_DIR/bootstrap.conf"
	typed y
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ "$(calls cmd)" = $'cmd Install-CondaEnvironments --ask-only\ncmd Configure-NuGetConfig --ask-only\ncmd Configure-NpmConfig --ask-only\ncmd Set-DockPins \ncmd Install-CondaEnvironments --answers\ncmd Configure-NuGetConfig --answers\ncmd Configure-NpmConfig --answers' ]
	[ "$(calls answer)" = $'answer Install-CondaEnvironments: secret Install-CondaEnvironments\nanswer Configure-NuGetConfig: secret Configure-NuGetConfig\nanswer Configure-NpmConfig: secret Configure-NpmConfig' ]
	calls osascript | grep -q .
	# An answer may be a token: it is printed nowhere.
	[[ $output != *secret* ]]
}

@test "a step without an answer runs as it does on its own" {
	conf
	typed ''
	ASK='' run "${BASH:-bash}" "$cmd" --only NpmConfig
	[ "$status" -eq 0 ]
	[ "$(calls cmd)" = $'cmd Configure-NpmConfig --ask-only\ncmd Configure-NpmConfig ' ]
	[[ $output == *"Nothing to ask this time"* ]]
}

@test "nothing is asked at the start without a terminal or in a dry run" {
	conf
	run "${BASH:-bash}" "$cmd" --only NpmConfig
	[ "$(calls cmd)" = "cmd Configure-NpmConfig " ]
	: >"$BATS_TEST_TMPDIR/tool.log"
	typed ''
	run "${BASH:-bash}" "$cmd" --only NpmConfig --dry-run
	[ "$(calls cmd)" = "cmd Configure-NpmConfig --dry-run" ]
}

@test "the machine name is asked after Initialize-Configuration, and not when the password was refused" {
	{
		all_off
		echo "step Permissions off"
	} >"$FOUNDATION_CONFIG_DIR/bootstrap.conf"
	typed ''
	run "${BASH:-bash}" "$cmd" --with-initial-setup
	[ "$status" -eq 0 ]
	[ "$(calls cmd)" = $'cmd Initialize-Configuration \ncmd Rename-Machine --ask-only\ncmd Rename-Machine --answers' ]
	: >"$BATS_TEST_TMPDIR/tool.log"
	SUDO_REFUSE=1 run "${BASH:-bash}" "$cmd" --with-initial-setup
	[ "$(calls cmd)" = "cmd Initialize-Configuration " ]
}

@test "a Yes to logging out holds when every step passed and is asked again after a failure" {
	conf
	typed y n
	FAIL_COMMANDS=Set-DockPins run "${BASH:-bash}" "$cmd" --only DockPins,Logout
	[ "$status" -ne 0 ]
	[ "$(grep -o 'keyboard and trackpad settings apply? \[y/N\]' <<<"$output" | wc -l | tr -d ' ')" -eq 2 ]
	[ -z "$(calls osascript)" ]
	# A No holds after a failure too: one question.
	typed n y
	FAIL_COMMANDS=Set-DockPins run "${BASH:-bash}" "$cmd" --only DockPins,Logout
	[ "$(grep -o 'keyboard and trackpad settings apply? \[y/N\]' <<<"$output" | wc -l | tr -d ' ')" -eq 1 ]
	[ -z "$(calls osascript)" ]
	typed y
	run "${BASH:-bash}" "$cmd" --only DockPins,Logout
	[ "$status" -eq 0 ]
	calls osascript | grep -q .
}

@test "the Rosetta licence is asked once, before the first step, and only while Rosetta is missing" {
	{
		all_off
		printf 'step %s on\n' DockPins Rosetta
	} >"$FOUNDATION_CONFIG_DIR/bootstrap.conf"
	# One answer only: a second question would find none.
	typed y
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ "$(grep -c "Agree to Apple's software licence" <<<"$output")" -eq 1 ]
	[[ $output == *"Agree to Apple's software licence"*"18 Rosetta"* ]]
	[ "$(calls 'sudo softwareupdate')" = "sudo softwareupdate --install-rosetta --agree-to-license" ]
	typed n
	run "${BASH:-bash}" "$cmd" --only Rosetta
	[ "$status" -ne 0 ]
	[[ $output == *"Licence not agreed"* ]]
	stub_tool arch 'exit 0'
	typed y
	run "${BASH:-bash}" "$cmd" --only Rosetta
	[ "$status" -eq 0 ]
	[[ $output != *"Agree to Apple's"* ]]
}

@test "without conda the terms are asked only when a Brewfile of this run installs it" {
	hide_tool conda
	{
		all_off
		printf 'step %s on\n' Packages CondaEnvironments
		printf '[Packages]\nbrewfile %s\n' "$brewfile"
	} >"$FOUNDATION_CONFIG_DIR/bootstrap.conf"
	typed ''
	run "${BASH:-bash}" "$cmd"
	[ "$(calls cmd)" = "cmd Install-CondaEnvironments " ]
	: >"$BATS_TEST_TMPDIR/tool.log"
	echo 'cask "miniconda"' >>"$brewfile"
	run "${BASH:-bash}" "$cmd"
	[ "$(calls cmd)" = $'cmd Install-CondaEnvironments --ask-only\ncmd Install-CondaEnvironments --answers' ]
}

@test "a personal line whose command documents both flags is asked with its arguments, others are not" {
	conf "[PersonalSteps]" "Configure-NpmConfig --override" "Set-DockPins" "interactive Configure-NuGetConfig"
	# A file: an interactive line writes to its terminal too.
	: >"$BATS_TEST_TMPDIR/tty"
	export FOUNDATION_TTY=$BATS_TEST_TMPDIR/tty
	run "${BASH:-bash}" "$cmd" --only PersonalSteps
	[ "$status" -eq 0 ]
	[ "$(calls cmd)" = $'cmd Configure-NpmConfig --override --ask-only\ncmd Configure-NpmConfig --override --answers\ncmd Set-DockPins \ncmd Configure-NuGetConfig ' ]
}
