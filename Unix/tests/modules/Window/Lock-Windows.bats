#!/usr/bin/env bats
# Lock-Windows and lib/windowlock.sh against the platform stand-ins: what is locked by a menu pick
# and by a name, and when a lock ends - with its window, its shell or the sign-in. `locked` asks
# what Kill-All and Close-Workspace ask.

load ../../helpers
load ../../platform

setup() {
	setup_foundation
	platform_stubs
	foundation_load drivers/aerospace windowlock
	stub_window 100 com.github.wez.wezterm 1 WezTerm "YouTube notes"
	stub_window 300 org.mozilla.firefox 3 Firefox "YouTube"
	stub_window 301 org.mozilla.firefox 3 Firefox "Inbox"
	cmd=$UNIX_DIR/modules/Window/bin/Lock-Windows
	file=$FOUNDATION_STATE_DIR/window-locks
}

# The ids of the windows that are locked now, each followed by a space.
locked() { windowlock_windows "$(as_windows)" | cut -f1 | tr '\n' ' '; }

# Runs Lock-Windows ARGS... and answers its menu with ANSWER. Usage: pick ANSWER [ARGS...]
pick() {
	printf '%s\n' "$1" >"$BATS_TEST_TMPDIR/answers"
	shift
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd" "$@"
}

# Gives window ID the title TITLE. Usage: retitle ID TITLE
retitle() {
	awk -F'|' -v OFS='|' -v id="$1" -v title="$2" '$1 == id { $6 = title } { print }' "$STUB_WINDOWS" >"$STUB_WINDOWS.new"
	mv "$STUB_WINDOWS.new" "$STUB_WINDOWS"
}

# Takes window ID off AeroSpace's list. Usage: unlist ID
unlist() {
	grep -v "^$1|" "$STUB_WINDOWS" >"$STUB_WINDOWS.new"
	mv "$STUB_WINDOWS.new" "$STUB_WINDOWS"
}

@test "a picked window stays locked when its title changes, until it closes" {
	pick 1
	[ "$status" -eq 0 ]
	[ "$(locked)" = "300 " ]
	retitle 300 "Cooking"
	stub_window 302 org.mozilla.firefox 3 Firefox "YouTube"
	[ "$(locked)" = "300 " ]
	unlist 300
	[ -z "$(locked)" ]
	# A window of another app that got the same id is not the locked one.
	stub_window 300 com.microsoft.VSCode 1 Code "Notes"
	[ -z "$(locked)" ]
}

@test "a name locks what matches now, whatever the titles become, and what matches later" {
	run "${BASH:-bash}" "$cmd" YouTube
	[ "$status" -eq 0 ]
	[ "$(locked)" = "300 " ]
	retitle 300 "Cooking"
	[ "$(locked)" = "300 " ]
	stub_window 302 org.mozilla.firefox 3 Firefox "YouTube - music"
	[ "$(locked)" = "300 302 " ]
}

@test "a minimized window, which AeroSpace does not list, stays locked" {
	pick 2
	[ "$status" -eq 0 ]
	run "${BASH:-bash}" "$cmd" YouTube
	unlist 300
	unlist 301
	printf '300 0 0 800 600\n301 0 0 800 600\n' >"$STUB_FRAMES"
	[ "$(locked)" = "301 300 " ]
	: >"$STUB_FRAMES"
	[ -z "$(locked)" ]
}

@test "a name nothing matches yet is locked with a warning" {
	run "${BASH:-bash}" "$cmd" Spotify
	[ "$status" -eq 0 ]
	[[ $output == *"No open window matches [Spotify]"* ]]
	[ -z "$(locked)" ]
	stub_window 400 com.spotify.client 4 Spotify "Song"
	[ "$(locked)" = "400 " ]
}

@test "a comma separates names, -Windows may stand before them, an app matches by its token" {
	stub_window 200 com.microsoft.VSCode 1 "Visual Studio Code" "Notes"
	run "${BASH:-bash}" "$cmd" -Windows Code,Inbox
	[ "$status" -eq 0 ]
	[ "$(locked)" = "200 301 " ]
}

@test "a title that is no regex for itself matches as it was typed" {
	stub_window 302 org.mozilla.firefox 3 Firefox "Song (Live) - YouTube"
	run "${BASH:-bash}" "$cmd" "song (live)"
	[ "$status" -eq 0 ]
	[ "$(locked)" = "302 " ]
}

@test "the terminal is neither offered nor matched" {
	run "${BASH:-bash}" "$cmd" "YouTube notes"
	[ "$status" -eq 0 ]
	[ -z "$(locked)" ]
	pick ''
	[[ $output == *"Inbox (Firefox)"* ]]
	[[ $output != *"YouTube notes (WezTerm)"* ]]
}

@test "two windows with one title are picked apart" {
	stub_window 302 org.mozilla.firefox 3 Firefox "Inbox"
	pick 3
	[ "$status" -eq 0 ]
	[ "$(locked)" = "302 " ]
}

@test "an empty answer locks nothing" {
	pick ''
	[ "$status" -eq 0 ]
	[ ! -e "$file" ]
}

@test "locking the same name or window again replaces its lock" {
	run "${BASH:-bash}" "$cmd" YouTube
	pick 2
	"${BASH:-bash}" "$cmd" youtube --until session >/dev/null
	printf '2\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers "${BASH:-bash}" "$cmd" --until session >/dev/null 2>&1
	[ "$(awk -F'\t' '$2 == "lock" { print $3 }' "$file" | tr '\n' ' ')" = "session session " ]
	[ "$(locked)" = "300 301 " ]
}

@test "a login lock ends with the next sign-in" {
	run "${BASH:-bash}" "$cmd" YouTube
	[ "$(locked)" = "300 " ]
	export STUB_SIGN_IN="Dec 25 08:30"
	[ -z "$(locked)" ]
	# Gone from the file too, once locks are saved again.
	run "${BASH:-bash}" "$cmd" Inbox
	[ "$(grep -c 'lock' "$file")" -eq 1 ]
}

@test "a session lock ends with the shell it was made in" {
	"${BASH:-bash}" "$cmd" YouTube --until session >/dev/null
	[ "$(locked)" = "300 " ]
	# The same process id, given to a process that started at another time.
	awk -F'\t' -v OFS='\t' '$2 == "lock" { sub(/ .*/, " Mon Jan 1 00:00:00 2001", $4) } { print }' "$file" >"$file.new"
	mv "$file.new" "$file"
	[ -z "$(locked)" ]
	"${BASH:-bash}" -c '"${BASH:-bash}" "$1" Inbox --until session >/dev/null; exit 0' _ "$cmd"
	[ -z "$(locked)" ]
}

@test "without a sign-in to hold to, nothing is locked and a lock already made holds" {
	run "${BASH:-bash}" "$cmd" YouTube
	printf '#!/bin/sh\nexit 0\n' >"$STUB_BIN/who"
	[ "$(locked)" = "300 " ]
	rm "$file"
	run "${BASH:-bash}" "$cmd" YouTube
	[ "$status" -eq 1 ]
	[ ! -e "$file" ]
}

@test "--until takes login or session in any case; anything else locks nothing" {
	run "${BASH:-bash}" "$cmd" YouTube -Until LOGIN
	[ "$status" -eq 0 ]
	[ "$(locked)" = "300 " ]
	rm "$file"
	run "${BASH:-bash}" "$cmd" YouTube --until forever
	[ "$status" -eq 1 ]
	run "${BASH:-bash}" "$cmd" YouTube --until
	[ "$status" -eq 1 ]
	run "${BASH:-bash}" "$cmd" YouTube --untill login
	[ "$status" -eq 1 ]
	[ ! -e "$file" ]
}

@test "a line of the lock file that is none is skipped, the others hold" {
	run "${BASH:-bash}" "$cmd" YouTube
	printf 'broken\n\n9\tlock\tforever\tx\ttext\tInbox\n9\twindow\n' >>"$file"
	[ "$(locked)" = "300 " ]
}

@test "the sign-in at the screen of this Mac is read, the same each time" {
	[ "$(uname)" = Darwin ] || skip "only macOS has a console sign-in"
	[ "$(stat -f %Su /dev/console)" = "$(id -un)" ] || skip "this user is not signed in at the screen"
	rm "$STUB_BIN/who"
	hash -r
	first=$(windowlock_end login)
	[ -n "$first" ]
	[ "$(windowlock_end login)" = "$first" ]
}
