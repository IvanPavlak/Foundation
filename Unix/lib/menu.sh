# shellcheck shell=bash
# foundation.sh reads and sets the state below, which shellcheck cannot see across the two files.
# shellcheck disable=SC2034,SC2154
#
# The keys of the shared menu (foundation__select of foundation.sh): moving, ticking and folding with
# the keyboard, and the drawing that goes with it - the Read-MenuSelection, Step-MenuState,
# Format-MenuView, Get-MenuRow, Split-ConsoleText and Test-MenuKeyInput of Windows. foundation.sh
# loads it for a menu that is read from a terminal; a menu that is not stays the typed one.
#
# The menu's state lives in the menu__* variables below, so a key press starts no process. The parts
# without a terminal (menu_load, menu_rows, menu_step, menu_list, menu_view, menu_split_text) also
# run under bash 3.2; reading keys needs 4.4.
#
#   menu__count, menu__depth, menu__label, menu__text, menu__inside   the options: how many, and per
#                    option its level, number, text and how many options lie below it
#   menu__grouped    1 when any option lies below another one
#   menu__multiple   1 when several options may be ticked
#   menu__default    the option Enter picks before any key, or -1
#   menu__page       how many options are shown at once
#   menu__open       the open groups as " 0 4 ", or all; menu__start_open is what the menu began with
#   menu__highlight  the highlighted option, or -1
#   menu__ticked     the ticked options as " 1 3 "
#   menu__typed      what was typed
#   menu__done       1 once Enter was pressed
#   menu__cyan, menu__green, menu__reset   the colours, set by foundation__select_loop

# Reads the options from FOUNDATION__SEL_LINES (DEPTH<TAB>LABEL<TAB>TEXT) and starts the state.
# DEFAULT-ROW is an option's position or -1; OPEN-LEVELS says how many levels show (0: all).
# Usage: menu_load MULTIPLE DEFAULT-ROW PAGE-SIZE OPEN-LEVELS
menu_load() {
	local line rest i j
	menu__multiple=$1
	menu__default=$2
	menu__page=$3
	menu__depth=() menu__label=() menu__text=() menu__inside=()
	menu__count=0
	menu__grouped=0
	for line in "${FOUNDATION__SEL_LINES[@]}"; do
		rest=${line#*$'\t'}
		menu__depth[menu__count]=${line%%$'\t'*}
		menu__label[menu__count]=${rest%%$'\t'*}
		rest=${rest#*$'\t'}
		# A line break or a tab inside a name would take up other cells than it is counted for.
		menu__text[menu__count]=${rest//[[:cntrl:]]/ }
		menu__inside[menu__count]=0
		[ "${menu__depth[menu__count]}" -eq 0 ] || menu__grouped=1
		menu__count=$((menu__count + 1))
	done
	[ "$menu__page" -gt 0 ] || menu__page=$menu__count

	menu__start_open=' '
	if [ "$menu__grouped" -eq 1 ]; then
		for ((i = 0; i < menu__count; i++)); do
			for ((j = i + 1; j < menu__count && menu__depth[j] > menu__depth[i]; j++)); do :; done
			menu__inside[i]=$((j - i - 1))
			[ "${menu__inside[i]}" -gt 0 ] || continue
			if [ "$4" -eq 0 ] || [ "${menu__depth[i]}" -lt $(($4 - 1)) ]; then menu__start_open="$menu__start_open$i "; fi
		done
	fi
	menu__open=$menu__start_open
	menu__highlight=$menu__default
	menu__ticked=' '
	menu__typed=''
	menu__done=0
}

# The options in view when the groups OPEN are open, into menu__rows. Usage: menu_rows OPEN
menu_rows() {
	local i closed=-1
	menu__rows=()
	for ((i = 0; i < menu__count; i++)); do
		((closed >= 0 && menu__depth[i] > closed)) && continue
		menu__rows+=("$i")
		closed=-1
		[ "$1" = all ] || [[ $1 == *" $i "* ]] || closed=${menu__depth[i]}
	done
}

# What one key does to the state. KEY is up, down, left, right, home, end, pageup, pagedown, tab,
# enter, escape, backspace, clear (Ctrl+U), word (Ctrl+W), or char with the CHARACTER; anything else does nothing.
# JUMP is how far a page key moves. Usage: menu_step KEY CHARACTER JUMP
menu_step() {
	local key=$1 character=$2 jump=$3 last current=-1 target='' i position closed

	case $key in
		up | down | home | end | pageup | pagedown)
			menu_rows "$menu__open"
			last=$((${#menu__rows[@]} - 1))
			for ((i = 0; i <= last; i++)); do
				((menu__rows[i] == menu__highlight)) && current=$i && break
			done
			case $key in
				up) target=$((current <= 0 ? last : current - 1)) ;;
				down) target=$((current >= last ? 0 : current + 1)) ;;
				home) target=0 ;;
				end) target=$last ;;
				pageup) target=$((current < 0 ? last : (current > jump ? current - jump : 0))) ;;
				pagedown) target=$((current < 0 ? 0 : (current + jump < last ? current + jump : last))) ;;
			esac
			menu__highlight=${menu__rows[target]}
			menu__typed=''
			;;
		tab)
			[ "$menu__grouped" -eq 1 ] || return 0
			position=$menu__highlight
			closed=0
			target=' '
			for ((i = 0; i < menu__count; i++)); do
				((menu__inside[i] > 0)) || continue
				target="$target$i "
				[[ $menu__open == *" $i "* ]] || closed=1
			done
			if [ "$closed" -eq 1 ]; then
				menu__open=$target
			else
				menu__open=' '
				# The highlight moves to the group that is still in view.
				while ((position > 0 && menu__depth[position] > 0)); do position=$((position - 1)); done
			fi
			menu__highlight=$position
			;;
		right)
			((menu__highlight >= 0 && menu__inside[menu__highlight] > 0)) || return 0
			[[ $menu__open == *" $menu__highlight "* ]] || menu__open="$menu__open$menu__highlight "
			;;
		left)
			((menu__highlight >= 0)) || return 0
			position=$menu__highlight
			if [[ $menu__open == *" $position "* ]]; then
				menu__open=${menu__open/" $position "/ }
			elif ((menu__depth[position] > 0)); then
				while ((menu__depth[position] >= menu__depth[menu__highlight])); do position=$((position - 1)); done
				menu__highlight=$position
			fi
			;;
		enter) menu__done=1 ;;
		escape)
			menu__start
			menu__open=$menu__start_open
			;;
		clear) menu__start ;;
		word)
			# The last word typed, with the separators behind it.
			menu__typed=${menu__typed%"${menu__typed##*[! ,]}"}
			menu__typed=${menu__typed%"${menu__typed##*[ ,]}"}
			[ -n "$menu__typed" ] || menu__start
			;;
		backspace)
			menu__typed=${menu__typed%?}
			[ -n "$menu__typed" ] || menu__start
			;;
		char)
			if [ "$character" = ' ' ] && [ -z "$menu__typed" ]; then
				((menu__multiple == 1 && menu__highlight >= 0)) || return 0
				if [[ $menu__ticked == *" $menu__highlight "* ]]; then
					menu__ticked=${menu__ticked/" $menu__highlight "/ }
				else
					menu__ticked="$menu__ticked$menu__highlight "
				fi
				return 0
			fi
			menu__typed=$menu__typed$character
			menu__ticked=' '
			menu__highlight=-1
			;;
	esac
	return 0
}

# Back to the start, the groups as they are.
menu__start() {
	menu__typed=''
	menu__ticked=' '
	menu__highlight=$menu__default
}

# The cells a character takes, into menu__cells: 0 for a combining mark or a joiner (macOS file
# names hold accents as marks of their own), 2 for East Asian wide characters and emoji, else 1.
# Usage: menu__width_of CHARACTER
menu__width_of() {
	local code range
	printf -v code '%d' "'$1" 2>/dev/null || code=0
	menu__cells=1
	((code >= 768)) || return 0
	menu__cells=${menu__cell_cache[code]:-}
	[ -z "$menu__cells" ] || return 0
	menu__cells=1
	for range in $menu__zero_width; do
		((code >= ${range%-*} && code <= ${range#*-})) && menu__cells=0 && break
	done
	if [ "$menu__cells" -eq 1 ]; then
		for range in $menu__double_width; do
			((code >= ${range%-*} && code <= ${range#*-})) && menu__cells=2 && break
		done
	fi
	menu__cell_cache[code]=$menu__cells
}
menu__cell_cache=()
menu__zero_width='0x300-0x36f 0x483-0x489 0x591-0x5bd 0x610-0x61a 0x64b-0x65f 0x200b-0x200f 0x202a-0x202e 0x2060-0x2064 0x20d0-0x20f0 0xfe00-0xfe0f 0xfe20-0xfe2f 0xfeff-0xfeff 0xe0100-0xe01ef'
menu__double_width='0x1100-0x115f 0x231a-0x231b 0x23e9-0x23ec 0x23f0-0x23f0 0x23f3-0x23f3 0x25fd-0x25fe 0x2614-0x2615 0x2648-0x2653 0x267f-0x267f 0x2693-0x2693 0x26a1-0x26a1 0x26aa-0x26ab 0x26bd-0x26be 0x26c4-0x26c5 0x26ce-0x26ce 0x26d4-0x26d4 0x26ea-0x26ea 0x26f2-0x26f3 0x26f5-0x26f5 0x26fa-0x26fa 0x26fd-0x26fd 0x2705-0x2705 0x270a-0x270b 0x2728-0x2728 0x274c-0x274c 0x274e-0x274e 0x2753-0x2755 0x2757-0x2757 0x2795-0x2797 0x27b0-0x27b0 0x27bf-0x27bf 0x2b1b-0x2b1c 0x2b50-0x2b50 0x2b55-0x2b55 0x2e80-0x303e 0x3041-0x4dbf 0x4e00-0xa4cf 0xa960-0xa97f 0xac00-0xd7a3 0xf900-0xfaff 0xfe30-0xfe6f 0xff00-0xff60 0xffe0-0xffe6 0x16fe0-0x18dff 0x1b000-0x1b2ff 0x1f004-0x1f004 0x1f0cf-0x1f0cf 0x1f18e-0x1f18e 0x1f191-0x1f19a 0x1f200-0x1f320 0x1f32d-0x1f335 0x1f337-0x1f37c 0x1f37e-0x1f393 0x1f3a0-0x1f3ca 0x1f3cf-0x1f3d3 0x1f3e0-0x1f3f0 0x1f3f4-0x1f3f4 0x1f3f8-0x1f43e 0x1f440-0x1f440 0x1f442-0x1f4fc 0x1f4ff-0x1f53d 0x1f54b-0x1f54e 0x1f550-0x1f567 0x1f57a-0x1f57a 0x1f595-0x1f596 0x1f5a4-0x1f5a4 0x1f5fb-0x1f64f 0x1f680-0x1f6c5 0x1f6cc-0x1f6cc 0x1f6d0-0x1f6d2 0x1f6d5-0x1f6d7 0x1f6dc-0x1f6df 0x1f6eb-0x1f6ec 0x1f6f4-0x1f6fc 0x1f7e0-0x1f7eb 0x1f7f0-0x1f7f0 0x1f90c-0x1f93a 0x1f93c-0x1f945 0x1f947-0x1f9ff 0x1fa70-0x1faff 0x20000-0x3fffd'

# The rows a terminal WIDTH cells wide shows TEXT in, into menu__split. Usage: menu_split_text TEXT WIDTH
menu_split_text() {
	local text=$1 width=$2 row='' used=0 character i
	menu__split=()
	if [[ $text != *[![:ascii:]]* ]]; then
		while [ ${#text} -gt "$width" ]; do
			menu__split+=("${text:0:width}")
			text=${text:width}
		done
		menu__split+=("$text")
		return 0
	fi
	for ((i = 0; i < ${#text}; i++)); do
		character=${text:i:1}
		menu__cells=1
		[[ $character == [[:ascii:]] ]] || menu__width_of "$character"
		if ((used + menu__cells > width)); then
			menu__split+=("$row")
			row=''
			used=0
		fi
		row=$row$character
		used=$((used + menu__cells))
	done
	menu__split+=("$row")
}

# How many rows TEXT takes at WIDTH, into menu__row_count. Usage: menu__count_rows TEXT WIDTH
menu__count_rows() {
	if [[ $1 != *[![:ascii:]]* ]]; then
		menu__row_count=$((${#1} == 0 ? 1 : (${#1} + $2 - 1) / $2))
		return 0
	fi
	menu_split_text "$1" "$2"
	menu__row_count=${#menu__split[@]}
}

# How many rows the prompt TEXT takes above and at the cursor after a resize to WIDTH, into
# menu__row_count, when it was painted on PAINTED rows. Most terminals rewrap it like every other
# line, which puts the cursor behind its last character. The terminal of VS Code (xterm.js) leaves
# the line with the cursor as it was, so the rows are the painted ones; the column tells.
# Usage: menu__count_prompt_rows TEXT WIDTH PAINTED
menu__count_prompt_rows() {
	local last i used=0 character
	menu_split_text "$1" "$2"
	menu__row_count=${#menu__split[@]}
	last=${menu__split[menu__row_count - 1]}
	for ((i = 0; i < ${#last}; i++)); do
		character=${last:i:1}
		menu__cells=1
		[[ $character == [[:ascii:]] ]] || menu__width_of "$character"
		used=$((used + menu__cells))
	done
	if [ "${TERM_PROGRAM:-}" != vscode ]; then
		((menu__cursor_column == used + 1)) && return 0
		# A full last row leaves the cursor on it or below it.
		((used == $2 && (menu__cursor_column == 1 || menu__cursor_column == used))) && return 0
		# Terminals differ in where they put the cursor when wide characters move to the next row.
		[[ $1 != *[![:ascii:]]* ]] || return 0
	fi
	menu__row_count=$3
}

# TEXT without the spaces at its end, into menu__trimmed: a terminal drops them when it rewraps, and
# the row count would be off.
menu__trim_end() { menu__trimmed=${1%"${1##*[! ]}"}; }

# What stands in front of option I's number, into menu__indent, and what follows its text, into
# menu__suffix, when the groups OPEN are open. Usage: menu__decorate I OPEN
menu__decorate() {
	local i=$1 j ticks=0
	printf -v menu__indent '%*s' $((menu__depth[i] * 2)) ''
	menu__suffix=''
	[ "$menu__grouped" -eq 1 ] || return 0
	if ((menu__inside[i] == 0)); then
		menu__indent="$menu__indent  "
	elif [[ $2 == *" $i "* ]]; then
		menu__indent="$menu__indent- "
	else
		menu__indent="$menu__indent+ "
		for j in $menu__ticked; do ((j > i && j <= i + menu__inside[i])) && ticks=$((ticks + 1)); done
		menu__suffix=" (${menu__inside[i]})"
		[ "$ticks" -eq 0 ] || menu__suffix=" (${menu__inside[i]}, $ticks ticked)"
	fi
}

# Adds a line to the view: LINE as it reads, and as it is painted, its number coloured when FRONT
# and the number of option I are whole. Usage: menu__add_line LINE FRONT I
menu__add_line() {
	local head="$2[${menu__label[$3]}]"
	menu__plain+=("$1")
	if [ "${1#"$head"}" = "$1" ]; then
		menu__painted+=("$1")
	else
		menu__painted+=("$2${menu__cyan}[$menu__green${menu__label[$3]}${menu__cyan}]$menu__reset${1#"$head"}")
	fi
}

# The list as it is printed, with nothing highlighted and the groups OPEN open: a page of it, every
# option one line however long. Sets menu__plain and menu__painted. Usage: menu_list OPEN
menu_list() {
	# Ticks belong to the menu while it is moved in, not to the list that stays.
	local row i shown menu__ticked=' '
	menu__plain=() menu__painted=()
	menu_rows "$1"
	shown=$((${#menu__rows[@]} < menu__page ? ${#menu__rows[@]} : menu__page))
	for ((row = 0; row < shown; row++)); do
		i=${menu__rows[row]}
		menu__decorate "$i" "$1"
		menu__trim_end " ${menu__indent}[${menu__label[i]}] ${menu__text[i]}$menu__suffix"
		menu__add_line "$menu__trimmed" " $menu__indent" "$i"
	done
	[ "${#menu__rows[@]}" -le "$shown" ] || menu__add_hidden 0 $((${#menu__rows[@]} - shown))
}

# The row that counts the options out of view, cut to WIDTH when it is given.
# Usage: menu__add_hidden ABOVE BELOW [WIDTH]
menu__add_hidden() {
	local text=''
	[ "$1" -eq 0 ] || text="$1 above"
	[ "$2" -eq 0 ] || text="$text${text:+, }$2 more"
	text=" ... $text"
	[ -z "${3:-}" ] || text=${text:0:$(($3 > 3 ? $3 - 1 : 2))}
	menu__plain+=("$text")
	menu__painted+=("$menu__cyan$text$menu__reset")
}

# The options around the highlight, one row each and never more than HEIGHT rows. Sets menu__plain
# and menu__painted. Usage: menu_view WIDTH HEIGHT
menu_view() {
	local width=$1 height=$2 total shown first=0 row i front line
	menu__plain=() menu__painted=()
	[ "$height" -ge 1 ] || return 0
	menu_rows "$menu__open"
	total=${#menu__rows[@]}
	shown=$((total < menu__page ? total : menu__page))
	# A list that is cut has one row less for options: the last one counts what is hidden.
	if ((height > 1 && total > (shown < height ? shown : height))); then
		shown=$((shown < height - 1 ? shown : height - 1))
	else
		shown=$((shown < height ? shown : height))
	fi
	for ((row = 0; row < total; row++)); do ((menu__rows[row] == menu__highlight)) && first=$((row - shown / 2)) && break; done
	((first + shown <= total)) || first=$((total - shown))
	((first >= 0)) || first=0

	for ((row = first; row < first + shown; row++)); do
		i=${menu__rows[row]}
		menu__decorate "$i" "$menu__open"
		front=' '
		[ "$i" -ne "$menu__highlight" ] || front='>'
		if [ "$menu__multiple" -eq 1 ]; then
			if [[ $menu__ticked == *" $i "* ]]; then front="${front}[x] "; else front="${front}[ ] "; fi
		fi
		front=$front$menu__indent
		menu_split_text "${front}[${menu__label[i]}] ${menu__text[i]}$menu__suffix" $((width > 3 ? width - 1 : 2))
		menu__trim_end "${menu__split[0]}"
		line=$menu__trimmed
		if [ "$i" -eq "$menu__highlight" ]; then
			menu__plain+=("$line")
			menu__painted+=("$menu__cyan"$'\033[7m'"$line"$'\033[0m')
		else
			menu__add_line "$line" "$front" "$i"
		fi
	done
	((first > 0 || first + shown < total)) && ((shown < height)) && menu__add_hidden "$first" $((total - first - shown)) "$width"
	return 0
}

# ---------------------------------------------------------------------------------------------
# The terminal
# ---------------------------------------------------------------------------------------------

# Succeeds when the menu can be driven with keys: bash can wait for a part of a second, the menu is
# drawn on a terminal and read from one, and the window is at least 20 cells by 8.
menu_can_use_keys() {
	local version=$((${BASH_VERSINFO[0]:-0} * 100 + ${BASH_VERSINFO[1]:-0})) tty=${FOUNDATION_TTY:-/dev/tty}
	[ "$version" -ge 404 ] && [ -t 2 ] || return 1
	case ${TERM:-dumb} in dumb) return 1 ;; esac
	{ [ -t 0 ] && stty -g >/dev/null 2>&1; } <"$tty" || return 1
	menu__read_size <"$tty" && [ "$menu__width" -ge 20 ] && [ "$menu__height" -ge 8 ]
}

# The window's size, into menu__width and menu__height. Usage: menu__read_size <TTY
menu__read_size() {
	local size
	size=$(stty size 2>/dev/null) || return 1
	menu__height=${size% *}
	menu__width=${size#* }
	case $menu__height$menu__width in '' | *[!0-9]*) return 1 ;; esac
	[ "$menu__height" -gt 0 ] && [ "$menu__width" -gt 0 ]
}

# Takes the terminal for the menu: no echo, every key at once, Ctrl+Z off (the menu could not be
# drawn again after it). Ctrl+C stays an interrupt. The caller runs in a subshell, so the traps end
# with it. Fails, with everything put back, when the terminal does not say where its cursor is.
# Usage: menu_open_terminal
menu_open_terminal() {
	local tty=${FOUNDATION_TTY:-/dev/tty} name
	menu__saved='' menu__pending='' menu__cursor_row=0 menu__cursor_column=0 menu__resized=0
	shopt -u nocasematch
	exec 3<"$tty" || return 1
	# Characters, not bytes: an app started without LANG gives its shell the C locale.
	if [ "$(locale charmap 2>/dev/null)" != UTF-8 ]; then
		for name in en_US.UTF-8 C.UTF-8; do
			[ "$(LC_ALL=$name locale charmap 2>/dev/null)" = UTF-8 ] || continue
			LC_ALL=$name
			break
		done 2>/dev/null
	fi
	menu__saved=$(stty -g <&3) || return 1
	trap menu__close_terminal EXIT
	trap 'menu__stop INT' INT
	trap 'menu__stop QUIT' QUIT
	trap 'menu__stop TERM' TERM
	trap 'menu__stop HUP' HUP
	trap 'menu__resized=1' WINCH
	stty -echo -icanon -iexten min 1 time 0 susp undef <&3 2>/dev/null || return 1

	# What was typed before the menu came up answers it, up to Enter; the rest is for what comes next.
	local character
	while IFS= read -r -t 0 -u 3; do
		IFS= read -r -s -N 1 -t 1 -u 3 character || break
		menu__pending=$menu__pending$character
		[ "$character" != $'\n' ] || return 0
	done
	menu__ask_cursor 1 && return 0
	# A late reply would otherwise be taken for typed text.
	while IFS= read -r -s -N 1 -t 0.2 -u 3 character; do :; done
	return 1
}

menu__close_terminal() {
	[ -n "$menu__saved" ] || return 0
	stty "$menu__saved" <&3 2>/dev/null
	menu__saved=''
	printf '\033[?25h' >&2
}

# Ends the menu as the signal would have. Usage: menu__stop SIGNAL
menu__stop() {
	menu__close_terminal
	printf '\n' >&2
	trap - "$1" EXIT
	kill -s "$1" "$BASHPID"
	exit 1
}

# Asks the terminal where its cursor is: menu__cursor_row and menu__cursor_column, counted from 1.
# Keys that arrive before the reply are kept in menu__pending. Usage: menu__ask_cursor SECONDS
menu__ask_cursor() {
	local got='' character
	printf '\033[6n' >&2
	while IFS= read -r -s -N 1 -t "$1" -u 3 character; do
		got=$got$character
		[ "$character" = R ] || continue
		if [[ $got =~ $'\033['([0-9]+)\;([0-9]+)R$ ]]; then
			menu__cursor_row=${BASH_REMATCH[1]}
			menu__cursor_column=${BASH_REMATCH[2]}
			menu__pending=$menu__pending${got%$'\033['*}
			return 0
		fi
	done
	menu__pending=$menu__pending$got
	return 1
}

# The next character, into menu__character: a kept one first. Returns 1 when none comes within
# SECONDS and 2 when the terminal is gone. Usage: menu__next_character SECONDS
menu__next_character() {
	local status
	if [ -n "$menu__pending" ]; then
		menu__character=${menu__pending:0:1}
		menu__pending=${menu__pending:1}
		return 0
	fi
	IFS= read -r -s -N 1 -t "$1" -u 3 menu__character && return 0
	status=$?
	[ "$status" -gt 128 ] && return 1
	return 2
}

# Succeeds when a key waits to be read.
menu__has_key() { [ -n "$menu__pending" ] || IFS= read -r -t 0 -u 3; }

# The next key, into menu__key (a KEY of menu_step, eof for Ctrl+D, none for a key that means
# nothing here) and menu__character. Returns as menu__next_character does. Usage: menu_read_key SECONDS
menu_read_key() {
	local sequence=''
	menu__key=none
	menu__next_character "$1" || return $?
	case $menu__character in
		$'\n' | $'\r') menu__key=enter ;;
		$'\t') menu__key=tab ;;
		$'\177' | $'\b') menu__key=backspace ;;
		$'\025') menu__key=clear ;;
		$'\027') menu__key=word ;;
		$'\004') menu__key=eof ;;
		$'\033')
			# The rest of a key's sequence follows at once; after the Escape key nothing does.
			if ! menu__next_character 0.05; then
				menu__key=escape
				return 0
			fi
			case $menu__character in
				$'\033')
					menu__key=escape
					menu__pending=$'\033'$menu__pending
					return 0
					;;
				'[') while menu__next_character 0.05; do
					sequence=$sequence$menu__character
					case $menu__character in [[:alpha:]~@^\$]) break ;; esac
				done ;;
				O)
					menu__next_character 0.05 && sequence=$menu__character
					# Enter of the number pad
					[ "$sequence" != M ] || sequence=enter
					;;
			esac
			case $sequence in
				'') ;;
				*A) menu__key=up ;;
				*B) menu__key=down ;;
				*C) menu__key=right ;;
				*D) menu__key=left ;;
				*H | 1~ | 1\;*~ | 7~) menu__key=home ;;
				*F | 4~ | 4\;*~ | 8~) menu__key=end ;;
				5~ | 5\;*~) menu__key=pageup ;;
				6~ | 6\;*~) menu__key=pagedown ;;
				Z) menu__key=tab ;;
				enter) menu__key=enter ;;
			esac
			;;
		'') ;;
		[[:cntrl:]]) ;;
		*) menu__key=char ;;
	esac
	return 0
}

# Lets the user pick with the keys. The list was just printed right above when ATTACHED is 1; asked
# again below an error message it is 0, and the list comes back with the first key that moves.
# Leaves menu__picked (the options picked, as " 1 3 ") and menu__typed (what was typed instead), the
# prompt and the answer standing under the list. Fails on Ctrl+D and when the terminal is gone.
# Usage: menu_read_selection PROMPT COLOR ATTACHED
menu_read_selection() {
	local prompt=${1//[[:cntrl:]]/ } color=$2 attached=$3
	local hint=' Up/Down move, ' list_painted=0 cancelled=0 moved=0
	local width height i text show_highlight regrouped repainted has_hint room jump
	local prompt_rows cursor_row reach kept rows_up below_prompt list_rows area frame shown needed skip top rows
	local lines view_plain view_painted prompt_now=1 prompt_painted=1 was_moved=0 printed=()
	# What stands on the screen, line by line: the list with whatever was painted over it, then the
	# hint and the prompt. A resized terminal rewraps these lines, so counting them again at the new
	# width finds the top of the menu.
	local list_lines=() prompt_lines=() new_lines

	[ "$menu__grouped" -eq 0 ] || hint="${hint}Right/Left open/close, Tab all, "
	[ "$menu__multiple" -eq 0 ] || hint="${hint}Space tick, "
	hint="${hint}Enter select"
	if [ "$attached" -eq 1 ]; then
		menu_list "$menu__start_open"
		list_lines=("${menu__plain[@]}")
	fi

	# Keys that wait already are taken before anything is painted.
	menu__pressed=0
	menu__take_keys "$menu__page" || cancelled=1

	while :; do
		width=$menu__width
		height=$menu__height
		# Never more than fits: a window too low for the hint does without it, and one too low for the
		# prompt shows its end, where the answer is typed.
		menu_split_text "$prompt$menu__typed" "$width"
		prompt_rows=${#menu__split[@]}
		text=''
		for ((i = prompt_rows > height ? prompt_rows - height : 0; i < prompt_rows; i++)); do text=$text${menu__split[i]}; done
		((prompt_rows <= height)) || prompt_rows=$height
		has_hint=$((height >= prompt_rows + 3))
		room=$((height > prompt_rows + 3 ? height - prompt_rows - 3 : 0))
		show_highlight=$((menu__done == 0 && cancelled == 0 && menu__highlight >= 0 && (attached == 1 || menu__pressed == 1)))
		regrouped=0
		if ((menu__done == 0 && cancelled == 0)); then menu__same_groups "$menu__open" "$menu__start_open" || regrouped=1; fi
		repainted=$((show_highlight == 1 || list_painted == 1 || regrouped == 1))

		# Asked for every frame, so a character that is wider than counted cannot shift the next one.
		# Not once the menu is answered: keys typed after Enter are for what comes next.
		if ((moved == 1 || (menu__done == 0 && cancelled == 0))); then
			menu__ask_cursor 1 || ((menu__cursor_row > 0)) || menu__cursor_row=$height
			was_moved=$moved
			moved=0
		fi

		# Counted up from the cursor, which stands on the last row of the prompt, or below the list when
		# there is no prompt yet. Lines that scrolled out of reach stay as they are until they are back
		# in the window. Whole lines only: a wrapped one is rewrapped as one, and a row written over its
		# end would become part of it.
		cursor_row=$((${#prompt_lines[@]} > 0))
		if ((cursor_row == 1 && was_moved == 1)); then
			menu__count_prompt_rows "${prompt_lines[${#prompt_lines[@]} - 1]}" "$width" "$prompt_painted"
			prompt_now=$menu__row_count
		else
			prompt_now=$prompt_painted
		fi
		was_moved=0
		if ((cursor_row == 1 && menu__cursor_column == 1)); then
			# A prompt rewrapped to exactly the width of the window leaves the cursor below it.
			menu_split_text "${prompt_lines[${#prompt_lines[@]} - 1]}" "$width"
			[ ${#menu__split[${#menu__split[@]} - 1]} -le 1 ] || cursor_row=0
		fi
		rows=$(((menu__cursor_row < height ? menu__cursor_row : height) - 1 + cursor_row))
		lines=()
		[ "$repainted" -eq 0 ] || lines=(${list_lines[@]+"${list_lines[@]}"})
		lines+=(${prompt_lines[@]+"${prompt_lines[@]}"})
		reach=0
		kept=${#lines[@]}
		while [ "$kept" -gt 0 ]; do
			if ((kept == ${#lines[@]} && ${#prompt_lines[@]} > 0)); then
				menu__row_count=$prompt_now
			else
				menu__count_rows "${lines[kept - 1]}" "$width"
			fi
			((reach + menu__row_count <= rows)) || break
			kept=$((kept - 1))
			reach=$((reach + menu__row_count))
		done
		rows_up=$((reach > cursor_row ? reach - cursor_row : 0))
		below_prompt=$((cursor_row == 1 && reach == 0))

		view_plain=() view_painted=()
		if [ "$repainted" -eq 0 ]; then
			# Part of the hint or the prompt is out of reach: the list is painted again once it is back.
			for ((i = 0; i < kept; i++)); do
				list_lines+=("${lines[i]}")
				list_painted=1
			done
		else
			# Without a highlight an option is one line, however long, for the terminal to wrap: rows cut
			# here would stay apart, or be joined, when the width changes again.
			menu__plain=() menu__painted=()
			[ "$attached" -eq 0 ] || menu_list "$menu__start_open"
			printed=(${menu__plain[@]+"${menu__plain[@]}"})
			# Lines out of reach that are the start of the list are not painted a second time.
			new_lines=()
			skip=$kept
			for ((i = 0; i < kept; i++)); do
				new_lines+=("${lines[i]}")
				[ "$i" -lt "${#printed[@]}" ] && [ "${lines[i]}" = "${printed[i]}" ] || skip=0
			done
			if [ "$show_highlight" -eq 1 ]; then
				# As high as the printed list, so the prompt stands still, or higher for opened groups.
				list_rows=0
				for ((i = skip; i < ${#menu__plain[@]}; i++)); do
					menu__count_rows "${menu__plain[i]}" "$width"
					list_rows=$((list_rows + menu__row_count))
				done
				menu_rows "$menu__open"
				shown=${#menu__rows[@]}
				needed=$((shown > menu__page ? menu__page + 1 : shown))
				area=$room
				if [ "$attached" -eq 1 ]; then
					area=$((list_rows > needed ? list_rows : needed))
					((area <= room)) || area=$room
				fi
				menu_view "$width" "$area"
				view_plain=(${menu__plain[@]+"${menu__plain[@]}"})
				view_painted=(${menu__painted[@]+"${menu__painted[@]}"})
				# Wrapped options take one row each while moving; the rest of the area is blank.
				while ((attached == 1 && ${#view_plain[@]} < area)); do
					view_plain+=('')
					view_painted+=('')
				done
			else
				if [ "$regrouped" -eq 1 ]; then
					menu_list "$menu__open"
					skip=0
				fi
				if ((menu__done == 0 && cancelled == 0)); then
					# The end of a list that does not fit.
					list_rows=0
					for ((i = ${#menu__plain[@]}; i > skip; i--)); do
						menu__count_rows "${menu__plain[i - 1]}" "$width"
						list_rows=$((list_rows + menu__row_count))
						((list_rows <= room)) || break
					done
					skip=$i
				fi
				for ((i = skip; i < ${#menu__plain[@]}; i++)); do
					view_plain+=("${menu__plain[i]}")
					view_painted+=("${menu__painted[i]}")
				done
			fi
			for ((i = 0; i < ${#view_plain[@]}; i++)); do
				new_lines+=("${view_plain[i]}")
			done
			list_lines=(${new_lines[@]+"${new_lines[@]}"})
			# Painted over until exactly the printed list stands there again.
			list_painted=$((${#list_lines[@]} != ${#printed[@]}))
			for ((i = 0; list_painted == 0 && i < ${#printed[@]}; i++)); do
				[ "${list_lines[i]}" = "${printed[i]}" ] || list_painted=1
			done
		fi

		frame=$'\033[?25l\r'
		[ "$rows_up" -eq 0 ] || frame="$frame"$'\033['"${rows_up}A"
		[ "$below_prompt" -eq 0 ] || frame="$frame"$'\n'
		if [ "$show_highlight" -eq 0 ]; then
			# tmux keeps a window that is cleared from its first cell in the history and can bring it back
			# on a resize, so the first row is cleared on its own.
			if ((menu__cursor_row - rows_up + below_prompt < height)); then
				frame="$frame"$'\033[2K\n\033[J\033[A'
			else
				frame="$frame"$'\033[J'
			fi
		fi
		for ((i = 0; i < ${#view_painted[@]}; i++)); do frame="$frame"$'\033[2K'"${view_painted[i]}"$'\r\n'; done
		frame="$frame"$'\033[J'
		if ((menu__done == 1 || cancelled == 1)); then
			printf '%s\033[?25h' "$frame" >&2
			break
		fi

		prompt_lines=()
		if [ "$has_hint" -eq 1 ]; then
			menu_split_text "$hint" $((width > 3 ? width - 1 : 2))
			menu__trim_end "${menu__split[0]}"
			frame="$frame"$'\r\n\033[2m'"$menu__trimmed"$'\033[0m\r\n\r\n'
			prompt_lines=('' "$menu__trimmed" '')
		fi
		prompt_lines+=("$text")
		prompt_painted=$prompt_rows
		printf '%s%s%s%s\033[?25h' "$frame" "$color" "$text" "$menu__reset" >&2

		# Where that leaves the cursor, for the frame after Enter.
		top=$((menu__cursor_row - rows_up + below_prompt))
		for ((i = 0; i < ${#view_plain[@]}; i++)); do
			menu__count_rows "${view_plain[i]}" "$width"
			top=$((top + menu__row_count))
		done
		top=$((top + has_hint * 3 + prompt_rows - 1))
		menu__cursor_row=$((top < height ? top : height))
		menu__cursor_column=2

		# Waits for a key; a resize ends the wait, and the menu is painted again once the window has
		# stopped changing.
		jump=$((menu__page < room - 1 ? menu__page : room - 1))
		((jump >= 1)) || jump=1
		menu__key=none
		while [ "$menu__resized" -eq 0 ]; do
			menu_read_key 0.2
			case $? in
				0) break ;;
				2)
					cancelled=1
					break
					;;
			esac
		done
		if [ "$menu__resized" -eq 1 ] && [ "$cancelled" -eq 0 ]; then
			menu__settle_size
			moved=1
			# A key can have come with it.
			menu__apply_key "$jump" || cancelled=1
			continue
		fi
		[ "$cancelled" -eq 0 ] || continue
		menu__apply_key "$jump" && menu__take_keys "$jump" || cancelled=1
	done

	[ "$cancelled" -eq 0 ] || {
		printf '\n%s%s%s\n' "$color" "$prompt" "$menu__reset" >&2
		return 1
	}
	menu__picked=' '
	text=$menu__typed
	if [ -z "$menu__typed" ]; then
		if [ "$menu__ticked" != ' ' ]; then
			for ((i = 0; i < menu__count; i++)); do
				[[ $menu__ticked != *" $i "* ]] || menu__picked="$menu__picked$i "
			done
		elif [ "$menu__highlight" -ge 0 ]; then
			menu__picked=" $menu__highlight "
		fi
		for i in $menu__picked; do text="$text${text:+, }${menu__text[i]}"; done
	fi
	printf '\n%s%s%s%s\n' "$color" "$prompt" "$menu__reset" "$text" >&2
}

# Applies menu__key; fails for Ctrl+D on an empty line. Usage: menu__apply_key JUMP
menu__apply_key() {
	if [ "$menu__key" = eof ]; then
		[ -n "$menu__typed" ]
		return
	fi
	[ "$menu__key" = none ] || menu__pressed=1
	menu_step "$menu__key" "$menu__character" "$1"
}

# Applies every key that waits already, up to Enter. Usage: menu__take_keys JUMP
menu__take_keys() {
	while [ "$menu__done" -eq 0 ] && menu__has_key; do
		menu_read_key 0.05 || return 0
		menu__apply_key "$1" || return 1
	done
	return 0
}

# Waits until the window has kept one size for a moment.
menu__settle_size() {
	local before=''
	while [ "$before" != "$menu__width $menu__height" ]; do
		before="$menu__width $menu__height"
		menu__resized=0
		sleep 0.1
		menu__read_size <&3 || return 0
	done
}

# Succeeds when both lists name the same groups, in any order. Usage: menu__same_groups OPEN OPEN
menu__same_groups() {
	local i
	[ ${#1} -eq ${#2} ] || return 1
	for i in $1; do [[ $2 == *" $i "* ]] || return 1; done
	return 0
}
