#!/usr/bin/env bats
# foundation_require_tool of lib/foundation.sh, the Confirm-ExternalTool port: a tool that is there
# passes, a missing one from the catalog (external-tools.conf) is offered once and installed on
# Yes, and nothing is asked or installed on No, without a terminal, with `mode never`, without
# brew or for a tool the catalog does not list. brew is a stand-in that only records its call and,
# when told to, makes the tool appear; the tools are made-up names, so nothing is ever installed
# and an installed program can never answer for one.

load helpers

setup() {
	setup_foundation
	export FOUNDATION_LOGGING=off
	copy_fixture_config
	tools=$BATS_TEST_TMPDIR/tools
	mkdir -p "$tools"
	# BREW_STATUS is the status the stand-in exits with; BREW_APPEAR=0 keeps the tool missing.
	export BREW_STATUS=0 BREW_APPEAR=1
	stub_tool brew 'tools="'"$tools"'"
echo "brew is installing"
name=
case "$*" in
	*tool-one*) name=foundation-tool-one ;;
	*tool-two*) name=foundation-tool-two ;;
	*hinted*) name=foundation-hinted ;;
esac
if [ "$BREW_APPEAR" = 1 ] && [ -n "$name" ]; then
	printf "#!/bin/sh\nexit 0\n" >"$tools/$name"
	chmod +x "$tools/$name"
fi
exit "$BREW_STATUS"'
}

# The terminal answers, one line per prompt. Usage: answers LINE...
answers() {
	exec 7< <(printf '%s\n' "$@")
	export FOUNDATION_TTY=/dev/fd/7
}

# Asks for the tools in a subshell (a refusal exits): STATUS its exit status, OUT its standard
# output, ERR its standard error. Usage: require NAME...
require() {
	STATUS=0
	(foundation_require_tool "$@") >"$BATS_TEST_TMPDIR/out" 2>"$BATS_TEST_TMPDIR/err" || STATUS=$?
	OUT=$(cat "$BATS_TEST_TMPDIR/out")
	ERR=$(cat "$BATS_TEST_TMPDIR/err")
}

# How many times the brew stand-in was run.
brew_calls() {
	local count
	count=$(grep -c '^brew ' "$BATS_TEST_TMPDIR/tool.log" 2>/dev/null) || count=0
	printf '%s' "${count:-0}"
}

@test "a tool that is installed passes without a question, an install or a word" {
	stub_tool foundation-tool-one
	require foundation-tool-one
	[ "$STATUS" -eq 0 ]
	[ -z "$OUT" ]
	[ -z "$ERR" ]
	[ "$(brew_calls)" -eq 0 ]
}

@test "a missing tool is installed on Yes and the command carries on" {
	answers y
	require foundation-tool-one
	[ "$STATUS" -eq 0 ]
	grep -qx 'brew install tool-one' "$BATS_TEST_TMPDIR/tool.log"
	command -v foundation-tool-one
}

@test "a cask line installs with --cask" {
	answers yes
	require foundation-tool-two
	[ "$STATUS" -eq 0 ]
	grep -qx 'brew install --cask tool-two' "$BATS_TEST_TMPDIR/tool.log"
}

@test "nothing reaches standard output, not the question and not brew's own output" {
	answers y
	require foundation-tool-one
	[ "$STATUS" -eq 0 ]
	[ -z "$OUT" ]
	[[ $ERR == *"brew is installing"* ]]
}

@test "No installs nothing and fails with the brew command" {
	answers n
	require foundation-tool-one
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 0 ]
	[ -z "$OUT" ]
	[[ $ERR == *"brew install tool-one"* ]]
}

@test "Enter means No" {
	answers ''
	require foundation-tool-one
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 0 ]
}

@test "without a terminal nothing is asked and nothing is installed" {
	# setup_foundation points FOUNDATION_TTY at a file that does not exist.
	require foundation-tool-one
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 0 ]
	[ -z "$OUT" ]
	[[ $ERR == *"brew install tool-one"* ]]
	[[ $ERR != *"Install foundation-tool-one"* ]]
}

@test "mode never installs nothing, even with a terminal" {
	printf 'mode never\n' >"$FOUNDATION_CONFIG_DIR/external-tools.local.conf"
	answers y
	require foundation-tool-one
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 0 ]
}

@test "a mode that is neither ask nor never fails and installs nothing" {
	printf 'mode always\n' >"$FOUNDATION_CONFIG_DIR/external-tools.local.conf"
	answers y
	require foundation-tool-one
	[ "$STATUS" -ne 0 ]
	[ "$(brew_calls)" -eq 0 ]
}

@test "a tool the catalog does not list is never offered" {
	answers y
	require foundation-tool-unknown
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 0 ]
	[[ $ERR == *"foundation-tool-unknown is not installed"* ]]
}

@test "a tool with a hint and no tool line is reported with the hint, never offered" {
	answers y
	require foundation-hint-only
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 0 ]
	[[ $ERR == *"install it by hand"* ]]
}

@test "a hint line replaces the brew command in the report" {
	answers n
	require foundation-hinted
	[ "$STATUS" -eq 1 ]
	[[ $ERR == *"read the install page first"* ]]
	[[ $ERR != *"brew install hinted"* ]]
}

@test "a config without the file reports the tool and installs nothing" {
	rm -f "$FOUNDATION_CONFIG_DIR/external-tools.conf"
	answers y
	require foundation-tool-one
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 0 ]
}

@test "an overlay can take a tool line back" {
	printf -- '-tool foundation-tool-one brew tool-one\n' >"$FOUNDATION_CONFIG_DIR/external-tools.local.conf"
	answers y
	require foundation-tool-one
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 0 ]
}

@test "without brew nothing is asked" {
	hide_tool brew
	answers y
	require foundation-tool-one
	[ "$STATUS" -eq 1 ]
	[[ $ERR != *"Install foundation-tool-one"* ]]
}

@test "two missing tools get one question and are installed in order" {
	answers y
	require foundation-tool-one foundation-tool-two
	[ "$STATUS" -eq 0 ]
	[ "$(grep -c 'Install foundation-tool-one, foundation-tool-two' <<<"$ERR")" -eq 1 ]
	[ "$(paste -sd'|' - <"$BATS_TEST_TMPDIR/tool.log")" = 'brew install tool-one|brew install --cask tool-two' ]
}

@test "a tool that is already there is left alone, and a name given twice is installed once" {
	stub_tool foundation-tool-one
	answers y
	require foundation-tool-one foundation-tool-two foundation-tool-two
	[ "$STATUS" -eq 0 ]
	[ "$(brew_calls)" -eq 1 ]
}

@test "one tool that cannot be installed keeps the others from being installed too" {
	answers y
	require foundation-tool-one foundation-tool-unknown
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 0 ]
	[[ $ERR == *"foundation-tool-one is not installed"* ]]
	[[ $ERR == *"foundation-tool-unknown is not installed"* ]]
}

@test "a failed install ends the command and installs no further tool" {
	export BREW_STATUS=1 BREW_APPEAR=0
	answers y
	require foundation-tool-one foundation-tool-two
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 1 ]
}

@test "a tool that is found after a failing brew counts as installed" {
	export BREW_STATUS=1
	answers y
	require foundation-tool-one
	[ "$STATUS" -eq 0 ]
}

@test "a tool that brew installed but PATH does not show ends the command" {
	export BREW_APPEAR=0
	answers y
	require foundation-tool-one
	[ "$STATUS" -eq 1 ]
	[ "$(brew_calls)" -eq 1 ]
}
