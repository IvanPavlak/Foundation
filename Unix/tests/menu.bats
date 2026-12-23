#!/usr/bin/env bats
# The rules and the drawing of the menu keys (lib/menu.sh) without a terminal: what each key does to
# the highlight, the ticks, the open groups and the typed text, which options are in view, and how a
# row is cut to the window. menu-keys.bats runs the same menu on a terminal.

load helpers

setup() {
	setup_foundation
	foundation_load menu
	menu__cyan='' menu__green='' menu__reset=''
}

# A flat menu. Usage: flat MULTIPLE DEFAULT-ROW PAGE-SIZE OPTION...
flat() {
	local multiple=$1 default=$2 page=$3
	shift 3
	foundation__flat_options "$@"
	menu_load "$multiple" "$default" "$page" 1
}

# The menu of groups: 0 AI, 1 AI.Claude, 2 GitHub, 3 GitHub.Personal, 4 GitHub.Personal.Repo,
# 5 GitHub.Work, 6 Search. Usage: tree OPEN-LEVELS
tree() {
	foundation__tree_options AI AI.Claude GitHub GitHub.Personal GitHub.Personal.Repo GitHub.Work Search
	menu_load 1 -1 15 "$1"
}

# Presses keys: a KEY of menu_step, or a single character that is typed. Usage: press KEY...
press() {
	local key
	for key in "$@"; do
		case $key in ?) menu_step char "$key" 10 ;; *) menu_step "$key" '' 10 ;; esac
	done
}

# Prints the state: highlight, ticks, typed text. Usage: state
state() { printf '%s|%s|%s' "$menu__highlight" "$(printf '%s' "$menu__ticked" | xargs)" "$menu__typed"; }

lines() { printf '%s\n' "${menu__plain[@]}"; }

@test "keys: every row of the table gives its highlight, ticks and text" {
	local failed=0 multiple default keys expected
	while IFS=';' read -r multiple default keys expected; do
		flat "$multiple" "$default" 15 A B C D E
		# shellcheck disable=SC2086
		press ${keys//_/ }
		[ "$(state)" = "$expected" ] || {
			echo "[$keys] multiple $multiple default $default: got [$(state)], expected [$expected]"
			failed=1
		}
	done <<'ROWS'
1;-1;;-1||
1;-1;down;0||
1;-1;up;4||
1;-1;down_down_up_up;4||
1;-1;up_down;0||
1;-1;end_home;0||
1;-1;pagedown;0||
1;-1;pageup;4||
1;-1;down_pagedown;4||
1;-1;end_pageup;0||
1;2;;2||
1;2;escape;2||
0;2;down;3||
1;-1;1_2;-1||12
1;-1;down_x;-1||x
1;-1;x_down;0||
1;-1;x_y_backspace;-1||x
1;1;x_backspace;1||
1;1;down_backspace;1||
1;1;x_y_clear;1||
1;-1;x_y_word;-1||
1;-1;x_,_y_word;-1||x,
1;-1;x_,_y_,_word;-1||x,
1;1;word;1||
1;-1;right;-1||
1;-1;tab;-1||
ROWS
	[ "$failed" -eq 0 ]
}

@test "Space ticks and unticks on a menu for several, separates once something is typed, and does nothing else" {
	flat 1 -1 15 A B C
	menu_step char ' ' 10
	[ "$(state)" = "-1||" ]
	press down
	menu_step char ' ' 10
	press down down
	menu_step char ' ' 10
	[ "$(state)" = "2|0 2|" ]
	menu_step char ' ' 10
	[ "$(state)" = "2|0|" ]
	press x
	menu_step char ' ' 10
	press y
	[ "$(state)" = "-1||x y" ]
	flat 0 1 15 A B C
	menu_step char ' ' 10
	[ "$(state)" = "1||" ]
}

@test "groups: Right opens, Left closes or goes to the group, Tab does all, Escape restores the start" {
	tree 1
	menu_rows "$menu__open"
	[ "${menu__rows[*]}" = "0 2 6" ]
	press down down right down right down
	[ "$menu__highlight" -eq 4 ]
	menu_rows "$menu__open"
	[ "${menu__rows[*]}" = "0 2 3 4 5 6" ]
	press left
	[ "$menu__highlight" -eq 3 ]
	press left
	[ "$menu__highlight" -eq 3 ]
	menu_rows "$menu__open"
	[ "${menu__rows[*]}" = "0 2 3 5 6" ]
	press tab
	menu_rows "$menu__open"
	[ "${menu__rows[*]}" = "0 1 2 3 4 5 6" ]
	press tab
	[ "$menu__highlight" -eq 2 ]
	menu_rows "$menu__open"
	[ "${menu__rows[*]}" = "0 2 6" ]
	press right escape
	[ "$menu__highlight" -eq -1 ]
	menu_rows "$menu__open"
	[ "${menu__rows[*]}" = "0 2 6" ]
}

@test "open-levels: how many levels show at the start, 0 being all" {
	tree 2
	menu_rows "$menu__open"
	[ "${menu__rows[*]}" = "0 1 2 3 5 6" ]
	tree 0
	menu_rows "$menu__open"
	[ "${menu__rows[*]}" = "0 1 2 3 4 5 6" ]
}

@test "the printed list: a page of the options, folded groups with their size, no ticks" {
	tree 1
	press down down right down
	menu_step char ' ' 10
	menu_list "$menu__start_open"
	[ "$(lines)" = " + [1] AI (1)
 + [2] GitHub (3)
   [3] Search" ]
	flat 1 -1 2 One Two Three Four
	menu_list all
	[ "$(lines)" = " [1] One
 [2] Two
 ... 2 more" ]
	flat 1 -1 0 One Two Three Four
	menu_list all
	[ "${#menu__plain[@]}" -eq 4 ]
}

@test "the view: pointer, ticks inside a closed group, and what is hidden above and below" {
	tree 1
	press down down right down
	menu_step char ' ' 10
	press left left
	menu_view 60 10
	[ "$(lines)" = " [ ] + [1] AI (1)
>[ ] + [2] GitHub (3, 1 ticked)
 [ ]   [3] Search" ]
	flat 0 5 5 1 2 3 4 5 6 7 8 9 10
	menu_view 60 5
	[ "${#menu__plain[@]}" -eq 5 ]
	[[ $(lines) == *">[6] 6"* ]]
	[ "${menu__plain[4]}" = " ... 3 above, 3 more" ]
	menu_view 60 1
	[ "$(lines)" = ">[6] 6" ]
	menu_view 60 0
	[ "${#menu__plain[@]}" -eq 0 ]
}

@test "a row never reaches the last column, the count of hidden options included" {
	local width line
	flat 1 20 15 $(seq 1000 1040)
	for width in 12 20 21 24; do
		menu_view "$width" 6
		for line in "${menu__plain[@]}"; do [ ${#line} -lt "$width" ]; done
	done
}

@test "text is split by the cells it takes: wide characters two, combining marks none" {
	[ "${BASH_VERSINFO[0]}" -ge 4 ] || skip "bash 3.2 has no code points"
	[ "$(locale charmap)" = UTF-8 ] || LC_ALL=en_US.UTF-8
	menu_split_text abcdef 3
	[ "${menu__split[*]}" = "abc def" ]
	menu_split_text '日本語' 5
	[ "${menu__split[*]}" = "日本 語" ]
	menu_split_text $'c\314\214ab' 3
	[ "${#menu__split[@]}" -eq 1 ]
	menu_split_text '' 5
	[ "${#menu__split[@]}" -eq 1 ]
}

@test "spaces at the end of a line are dropped, the others stay" {
	menu__trim_end " a  b   "
	[ "$menu__trimmed" = " a  b" ]
	menu__trim_end "   "
	[ -z "$menu__trimmed" ]
}

@test "a tab or a line break in a name becomes a space" {
	flat 1 -1 15 $'a\tb' $'c\nd'
	[ "${menu__text[0]}" = "a b" ]
	[ "${menu__text[1]}" = "c d" ]
}

@test "menu.conf: the overlay wins, and what is no whole number counts as no line" {
	copy_fixture_config
	[ "$(foundation__menu_setting page-size 15)" = 15 ]
	printf 'page-size 007\nopen-levels many\n' >"$FOUNDATION_CONFIG_DIR/menu.local.conf"
	[ "$(foundation__menu_setting page-size 15)" = 7 ]
	[ "$(foundation__menu_setting open-levels 1)" = 1 ]
	rm "$FOUNDATION_CONFIG_DIR"/menu*.conf
	[ "$(foundation__menu_setting page-size 15)" = 15 ]
}

@test "without a terminal the keys stay off" {
	run menu_can_use_keys
	[ "$status" -ne 0 ]
	: >"$BATS_TEST_TMPDIR/file"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/file run menu_can_use_keys
	[ "$status" -ne 0 ]
}
