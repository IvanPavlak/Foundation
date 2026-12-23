#!/usr/bin/env bats
# bats file_tags=integration
# The shared menu driven with keys on a real pty (menu-terminal.py, a stand-in terminal that answers
# cursor requests and rewraps its lines on a resize): what is answered, what stays on the screen, and
# that the terminal is handed back as it was. Every step waits for the menu's next frame.

load helpers

setup() {
	setup_foundation
	command -v python3 >/dev/null 2>&1 || skip "python3 is required"
	unset FOUNDATION_TTY TERM_PROGRAM NO_COLOR
	[ "$(locale charmap)" = UTF-8 ] || export LC_ALL=en_US.UTF-8
	flat='foundation_resolve_selection "[Things]" "" 0 1 Alpha Beta Gamma'
	tree='foundation_resolve_tree_selection "[Groups]" Pick 1 1 AI AI.Claude GitHub $'"'GitHub.Repo\tRepo'"' GitHub.Work'
	long='foundation_resolve_selection "[Things]" "Enter the thing(s) by number or name" 1 1 "$(printf "long %.0s" 1 2 3 4 5 6 7 8 9 10 11 12)end" $(seq 101 120)'
}

# Runs SCRIPT in the terminal; STEPs as menu-terminal.py takes them. Usage: menu SIZE SCRIPT STEP...
menu() {
	local size=$1 script=$2
	shift 2
	run python3 "$UNIX_DIR/tests/menu-terminal.py" "$size" "$@" -- ". '$UNIX_DIR/lib/foundation.sh'; $script"
	echo "$output"
}

# The values the menu printed, joined by |. Usage: picked
picked() { printf '%s\n' "$output" | sed -n 's/^out //p' | paste -sd'|' -; }

# How many lines on the screen or in its scrollback are exactly LINE. Usage: count LINE
count() { printf '%s\n' "$output" | grep -cxF -- "screen $1" || true; }

@test "arrows and Enter pick one, Space ticks several, and the list stays as it was printed" {
	menu 80x24 "$flat" "key down" "key down" "key enter"
	[ "$(picked)" = Beta ]
	[[ $output == *"status 0"* ]]
	[[ $output == *"terminal restored"* ]]
	menu 80x24 "$flat" "key up" "key space" "key up" "key up" "key space" "key enter"
	[ "$(picked)" = "Alpha|Gamma" ]
	[ "$(count ' [1] Alpha')" -eq 1 ]
	[[ $output == *"(space/comma-separated): Alpha, Gamma"* ]]
	[[ $output != *"Up/Down"* ]]
}

@test "two ticked options that give the same value are one answer" {
	menu 80x24 'foundation_resolve_selection T "" 0 1 Same Same Other' "key down,space,down,space,down,space" "key enter"
	[ "$(picked)" = "Same|Other" ]
}

@test "a menu for one ignores Space and picks the highlight" {
	menu 80x24 'foundation_resolve_selection T "" 0 0 Alpha Beta Gamma' "key down" "key space" "key down" "key enter"
	[ "$(picked)" = Beta ]
}

@test "typing answers as before, and an arrow after an error brings the list back" {
	menu 80x24 "$flat" "type gamma 1" "key enter"
	[ "$(picked)" = "Gamma|Alpha" ]
	menu 80x24 "$flat" "type 9" "key enter" "key down" "key enter"
	[ "$(picked)" = Alpha ]
	[[ $output == *"Invalid selection => [9]"* ]]
	[ "$(count ' [1] Alpha')" -eq 1 ]
}

@test "Enter alone is the default, else an empty answer, else asked again" {
	menu 80x24 "FOUNDATION_SELECTION_DEFAULT=2 $flat" "key enter"
	[ "$(picked)" = Beta ]
	menu 80x24 "$tree" "key enter"
	[ -z "$(picked)" ]
	[[ $output == *"status 0"* ]]
	menu 80x24 "$flat" "key enter" "key down" "key enter"
	[[ $output == *"Empty input is not allowed"* ]]
	[ "$(picked)" = Alpha ]
}

@test "a confirmation starts on No: Enter refuses, only Up and Enter or a typed yes confirm" {
	confirm='foundation_confirm T "Sure?" && echo confirmed'
	menu 80x24 "$confirm" "key enter"
	[ -z "$(picked)" ]
	menu 80x24 "$confirm" "key escape" "key enter"
	[ -z "$(picked)" ]
	menu 80x24 "$confirm" "type y" "key backspace" "key enter"
	[ -z "$(picked)" ]
	menu 80x24 "$confirm" "key up" "key enter"
	[ "$(picked)" = confirmed ]
	menu 80x24 "$confirm" "type y" "key enter"
	[ "$(picked)" = confirmed ]
}

@test "groups open and close, a picked group stands for what is in it, and the list ends folded" {
	menu 80x24 "$tree" "key down,down,right" "key down" "key enter"
	[ "$(picked)" = Repo ]
	[ "$(count ' + [2] GitHub (2)')" -eq 1 ]
	menu 80x24 "$tree" "key down,down,right" "key space" "key down,space" "key enter"
	[ "$(picked)" = GitHub ]
	menu 80x24 "$tree" "key down,down,right" "key escape" "show" "key enter"
	[[ $output == *"show  + [2] GitHub (2)"* ]]
	[ -z "$(picked)" ]
}

@test "one copy of the menu through every resize, whichever way the terminal treats the prompt" {
	local first
	for first in "key down" keep-cursor-line vscode; do
		if [ "$first" = vscode ]; then
			export TERM_PROGRAM=vscode
			first=keep-cursor-line
		fi
		menu 90x40 "printf 'above %s\n' 1 2 3 4 5 6 >&2; $long" "$first" "key down" "size 33x40" "size 80x40" "key down" "size 24x40" "size 70x24" "size 90x40" "key end" "key enter"
		[[ $output == *"status 0"* ]]
		[ "$(picked)" = 120 ]
		[ "$(count '[Things]')" -eq 1 ]
		# Nor does it paint over what stood above it.
		[ "$(printf '%s\n' "$output" | grep -c '^screen above')" -eq 6 ]
		[ "$(count 'above 6')" -eq 1 ]
		[ "$(count ' [2] 101')" -eq 1 ]
		[ "$(count ' ... 6 more')" -eq 1 ]
		[[ $output != *"Up/Down"* ]]
	done
}

@test "a window too low for the menu still shows the highlight and answers" {
	menu 80x24 "$long" "key end" "size 40x8" "show" "key up" "key enter"
	[[ $output == *"show >[ ] [21] 120"* ]]
	[ "$(picked)" = 119 ]
}

@test "keys that arrive in one piece, split up, or before the menu is there all count" {
	menu 80x24 "$flat" "split $(printf '\033[B\033[B')" "key enter"
	[ "$(picked)" = Beta ]
	menu 80x24 "sleep 0.3; $flat" "key down,down,down,enter"
	[ "$(picked)" = Gamma ]
	menu 80x24 "$flat" "key alt-x" "key down" "key enter"
	[ "$(picked)" = Alpha ]
}

@test "what is typed after Enter is left for the next menu" {
	menu 80x24 "$flat; $flat" "type 2" "key enter,down,down,down,enter"
	[ "$(picked)" = "Beta|Gamma" ]
}

@test "Ctrl+C ends the command as an interrupt, Ctrl+D cancels, and the terminal comes back" {
	menu 80x24 "$flat; echo went on" "key down" "key ctrl-c"
	[[ $output == *"status -2"* ]]
	[[ $output == *"terminal restored"* ]]
	[ -z "$(picked)" ]
	menu 80x24 "$flat || echo cancelled" "key down" "key ctrl-d"
	[ "$(picked)" = cancelled ]
	[[ $output == *"terminal restored"* ]]
}

@test "a terminal that gives no cursor position, or is too small, gets the typed menu" {
	menu 80x24 "$flat" mute "type 2" "key enter"
	[ "$(picked)" = Beta ]
	[[ $output != *"Up/Down"* ]]
	[[ $output == *"terminal restored"* ]]
	menu 80x6 "$flat" mute "type 3" "key enter"
	[ "$(picked)" = Gamma ]
}

@test "an answer typed ahead with its Enter needs no cursor position" {
	menu 80x24 "echo ready >&2; sleep 0.5; $flat" mute "split $(printf '2\r')"
	[ "$(picked)" = Beta ]
}

@test "menu.conf reaches the menu: the page size and the open levels" {
	copy_fixture_config
	printf 'page-size 2\nopen-levels 0\n' >"$FOUNDATION_CONFIG_DIR/menu.local.conf"
	menu 80x24 "$flat" "key end" "key enter"
	[ "$(picked)" = Gamma ]
	[ "$(count ' ... 1 more')" -eq 1 ]
	menu 80x24 "$tree" "key down" "key down" "key enter"
	[ "$(picked)" = AI.Claude ]
}

@test "names with accents, wide characters and marks of their own keep the menu in one piece" {
	menu 60x24 'foundation_resolve_selection "[Things]" "" 0 1 "日本語テスト" $'"'c\\314\\214aj'"' "emoji 😀"' "key down" "size 30x24" "key down" "size 60x24" "key down" "key enter"
	[ "$(picked)" = "emoji 😀" ]
	[ "$(count '[Things]')" -eq 1 ]
	[ "$(count ' [1] 日本語テスト')" -eq 1 ]
}

@test "a menu that fills the window is not left in the scrollback when Escape or Enter clears it" {
	# The stand-in terminal keeps what is cleared from its first cell, as tmux does.
	menu 90x45 "$long" "key end" "size 24x24" "key escape" "key down" "key escape" "size 90x45" "key down" "key enter"
	[ "$(count ' [2] 101')" -eq 1 ]
	[ "$(count '[Things]')" -eq 1 ]
	[[ $output != *"Up/Down"* ]]
}

@test "VS Code keeps the prompt's rows even where its last row would be as long at both widths" {
	export TERM_PROGRAM=vscode
	menu 60x40 "printf 'above %s\n' 1 2 3 >&2; $long" keep-cursor-line "key down" "size 20x40" "size 60x40" "key down" "key enter"
	[ "$(picked)" = 101 ]
	[ "$(count '[Things]')" -eq 1 ]
	[ "$(count 'above 3')" -eq 1 ]
	[[ $output != *"Up/Down"* ]]
}

@test "a window under 20 columns or 8 rows, a dumb terminal and a pipe get the typed menu" {
	local size script
	while IFS='|' read -r size script; do
		menu "$size" "$script" typed "type 2" "key enter"
		[ "$(picked)" = Beta ]
		[[ $output == *"requests 0"* ]]
	done <<ROWS
19x24|$flat
80x7|$flat
80x24|TERM=dumb; $flat
80x24|$flat 2> >(cat >&2)
ROWS
	# The smallest window with keys.
	menu 20x8 "$flat" "key down" "key down" "key enter"
	[ "$(picked)" = Beta ]
}

@test "a cursor position that comes too late is not taken for an answer" {
	menu 80x24 "$flat" late "type 2" "key enter"
	[ "$(picked)" = Beta ]
	[[ $output != *"Invalid"* ]]
}

@test "Ctrl+U clears what is typed, Ctrl+W its last word, and Ctrl+Z is off while the menu is open" {
	menu 80x24 "$flat" "type 9 9" "key ctrl-u" "type 2" "key enter"
	[ "$(picked)" = Beta ]
	menu 80x24 "$flat" "type gamma 9" "key ctrl-w" "key enter"
	[ "$(picked)" = Gamma ]
	menu 80x24 "$flat" "key down" show "key enter"
	[[ $output == *"suspend off"* ]]
	[[ $output == *"terminal restored"* ]]
}

@test "a menu that is ended from outside puts the terminal back" {
	local name
	for name in TERM HUP QUIT; do
		menu 80x24 "$flat; echo went on" "key down" "signal $name"
		[[ $output == *"terminal restored"* ]]
		# bash itself ignores QUIT, so only the menu ends and the script goes on.
		[ "$name" = QUIT ] || [ -z "$(picked)" ]
		[[ $(picked) != *Alpha* ]]
	done
}

@test "a command started in the C locale still counts characters, not bytes" {
	menu 40x24 'export LC_ALL=C; foundation_resolve_selection "[Things]" "" 0 1 "日本語テスト日本語テスト日本語" Beta' "key down" show "key down" "key enter"
	[[ $output == *"show >[ ] [1] 日本語テスト日本語テスト日本"* ]]
	[ "$(picked)" = Beta ]
	[ "$(count '[Things]')" -eq 1 ]
}
