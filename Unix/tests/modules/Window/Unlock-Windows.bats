#!/usr/bin/env bats
# Unlock-Windows against the platform stand-ins: a lock is released by the text it was made with, by
# the title of its window now, from the menu, or all at once; the other locks stay.

load ../../helpers
load ../../platform

setup() {
	setup_foundation
	platform_stubs
	foundation_load drivers/aerospace windowlock
	stub_window 300 org.mozilla.firefox 3 Firefox "YouTube"
	stub_window 301 org.mozilla.firefox 3 Firefox "Inbox"
	cmd=$UNIX_DIR/modules/Window/bin/Unlock-Windows
	"${BASH:-bash}" "$UNIX_DIR/modules/Window/bin/Lock-Windows" YouTube,Inbox >/dev/null
}

# The ids of the windows that are locked now, each followed by a space.
locked() { windowlock_windows "$(as_windows)" | cut -f1 | tr '\n' ' '; }

@test "a name releases the lock made with it and closes nothing" {
	[ "$(locked)" = "300 301 " ]
	run "${BASH:-bash}" "$cmd" youtube
	[ "$status" -eq 0 ]
	[ "$(locked)" = "301 " ]
	! stub_called 'close --window-id|quit app id' || false
}

@test "a name releases the lock of the window that has that title now" {
	awk -F'|' -v OFS='|' '$1 == 300 { $6 = "Cooking" } { print }' "$STUB_WINDOWS" >"$STUB_WINDOWS.new"
	mv "$STUB_WINDOWS.new" "$STUB_WINDOWS"
	run "${BASH:-bash}" "$cmd" -Windows Cooking
	[ "$status" -eq 0 ]
	[ "$(locked)" = "301 " ]
}

@test "a comma separates names; one without a lock is named and releases nothing" {
	run "${BASH:-bash}" "$cmd" Elsewhere
	[ "$status" -eq 0 ]
	[[ $output == *"No lock matches [Elsewhere]"* ]]
	[ "$(locked)" = "300 301 " ]
	run "${BASH:-bash}" "$cmd" YouTube,Inbox
	[ -z "$(locked)" ]
}

@test "without a name the picked lock is released, an empty answer releases nothing" {
	printf '\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ "$(locked)" = "300 301 " ]
	printf '2\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ "$(locked)" = "300 " ]
}

@test "--all releases every lock without asking" {
	run "${BASH:-bash}" "$cmd" --all
	[ "$status" -eq 0 ]
	[ -z "$(locked)" ]
	run "${BASH:-bash}" "$cmd" --all
	[ "$status" -eq 0 ]
	[[ $output == *"No windows are locked"* ]]
}

@test "it works while AeroSpace is not running and does not start it" {
	touch "$BATS_TEST_TMPDIR/aerospace-down"
	run "${BASH:-bash}" "$cmd" YouTube
	[ "$status" -eq 0 ]
	! stub_called '^open' || false
	rm "$BATS_TEST_TMPDIR/aerospace-down"
	[ "$(locked)" = "301 " ]
}

@test "an unknown flag releases nothing" {
	run "${BASH:-bash}" "$cmd" YouTube --al
	[ "$status" -eq 1 ]
	[ "$(locked)" = "300 301 " ]
}
