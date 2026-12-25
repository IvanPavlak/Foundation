# shellcheck shell=bash
# Window locks - what Lock-Windows keeps open through Kill-All and Close-Workspace for a while (the
# Get-WindowLock, Save-WindowLock and Get-LockedWindow of the Windows Window module). Needs
# lib/apps.sh and lib/drivers/aerospace.sh.
#
# File: $FOUNDATION_STATE_DIR/window-locks, each line starting with the number of its lock:
#   N<TAB>lock<TAB>UNTIL<TAB>END<TAB>TYPE<TAB>NAME
#   N<TAB>window<TAB>ROW    (a window it covered when it was made, as as_windows printed it)
# TYPE is `text` for a typed name, which also covers a matching window opened later, and `window`
# for one picked in the menu; NAME is that text or title. END is what windowlock_end printed when
# the lock was made: the lock holds while it still prints the same. Nothing runs when a lock ends:
# it is left out when the file is read and gone from it the next time locks are saved.
#
# Written to run under bash 3.2 too, like the rest of lib/, so the suites run on a stock macOS.

windowlock__file() {
	printf '%s/window-locks' "$FOUNDATION_STATE_DIR"
}

# What a lock made now lasts as long as: the user's sign-in on the screen for `login`, the shell
# PID (its id and start time, since an id is given out again) for `session`. Read in one time zone
# and locale, so travelling or another terminal does not end a lock. Fails when it cannot be read.
# Usage: windowlock_end login | windowlock_end session PID
windowlock_end() {
	local end=''
	case $1 in
		login)
			end=$(TZ=UTC0 LC_ALL=C who 2>/dev/null |
				awk -v user="$(id -un)" '$1 == user && $2 == "console" { $1 = $1; print; exit }')
			;;
		session)
			end=$(TZ=UTC0 LC_ALL=C ps -o lstart= -p "$2" 2>/dev/null | awk 'NF { $1 = $1; print; exit }')
			[ -z "$end" ] || end="$2 $end"
			;;
	esac
	[ -n "$end" ] || return 1
	printf '%s\n' "$end"
}

# The locks that still hold, in the format of the file. LIVE is what as_windows printed: a recorded
# window gets its row from there (the title it has by now). AeroSpace does not list a minimized
# window, so one it does not name is looked up in the window server and keeps its recorded row. A
# window that is gone is left out, and a picked window's lock with it; so is one whose id another
# app's window has by now. Usage: windowlock_read LIVE
windowlock_read() {
	local file lines number kind until end now holds=' ' missing found=' '
	file=$(windowlock__file)
	[ -e "$file" ] || return 0
	lines=$(cat "$file" 2>/dev/null) || {
		log_warning "The window locks could not be read, so no window is locked => $file" >&2
		return 0
	}
	while IFS=$'\t' read -r number kind until end _; do
		[ "$kind" = lock ] || continue
		# No answer about the sign-in is no new sign-in: a window closed by mistake is the worse one.
		now=$(windowlock_end "$until" "${end%% *}") || [ "$until" = login ] || continue
		[ -z "$now" ] || [ "$now" = "$end" ] || continue
		holds+="$number "
	done <<<"$lines"
	[ "$holds" != ' ' ] || return 0
	lines=$(printf '%s\n' "$lines" | awk -F'\t' -v holds="$holds" 'index(holds, " " $1 " ")')

	missing=$(awk -F'\t' 'FNR == NR { live[$1] = 1; next } $2 == "window" && !($3 in live) { print $3 }' \
		<(printf '%s\n' "$1") <(printf '%s\n' "$lines"))
	# shellcheck disable=SC2086 # one word per window id
	[ -z "$missing" ] || found=" $(as_window_frames $missing | cut -d' ' -f1 | tr '\n' ' ') "
	awk -F'\t' -v found="$found" '
		FNR == NR { live[$1] = $0; bundle[$1] = $3; next }
		$2 == "lock" { order[++count] = $1; line[$1] = $0; type[$1] = $5; next }
		$2 == "window" && ($3 in live) {
			if (bundle[$3] == $5) windows[$1] = windows[$1] "\n" $1 "\twindow\t" live[$3]
			next
		}
		$2 == "window" && index(found, " " $3 " ") { windows[$1] = windows[$1] "\n" $0 }
		END {
			for (i = 1; i <= count; i++) {
				n = order[i]
				if (type[n] != "window" || windows[n] != "") print line[n] windows[n]
			}
		}' <(printf '%s\n' "$1") <(printf '%s\n' "$lines")
}

# LOCKS with the locks of NEW added, numbered from 1. A new lock takes the place of the one with the
# same text, or on the same picked window. Usage: windowlock_add LOCKS NEW
windowlock_add() {
	awk -F'\t' '
		FNR == 1 { part++ }
		{ id = part "." $1; rest = $0; sub(/^[^\t]*\t/, "", rest) }
		$2 == "lock" {
			order[++count] = id
			made[id] = part
			type[id] = $5
			key[id] = "text " tolower($6)
			body[id] = rest
		}
		$2 == "window" {
			if (type[id] == "window") key[id] = "window " $3
			body[id] = body[id] "\n" rest
		}
		END {
			for (i = 1; i <= count; i++) if (made[order[i]] == 2) replaced[key[order[i]]] = 1
			for (i = 1; i <= count; i++) {
				id = order[i]
				if (made[id] == 1 && (key[id] in replaced)) continue
				lines = split(body[id], line, "\n")
				number++
				for (j = 1; j <= lines; j++) print number "\t" line[j]
			}
		}' <(printf '%s\n' "$1") <(printf '%s\n' "$2")
}

# Makes the lines of stdin the window locks. Usage: ... | windowlock_save
windowlock_save() {
	local file tmp
	file=$(windowlock__file)
	mkdir -p "$FOUNDATION_STATE_DIR" || return 1
	tmp=$(mktemp "$FOUNDATION_STATE_DIR/.window-locks.XXXXXX") || return 1
	if cat >"$tmp" && mv -f "$tmp" "$file"; then return 0; fi
	rm -f "$tmp"
	return 1
}

# The rows of LIVE that can be locked: not the terminal, whose tabs Kill-All closes in a step of
# their own. Usage: windowlock_lockable LIVE
windowlock_lockable() {
	local row token
	while IFS= read -r row; do
		[ -n "$row" ] || continue
		IFS=$'\t' read -r _ token _ <<<"$row"
		app_matches Terminal "$token" || printf '%s\n' "$row"
	done <<<"$1"
}

# Does a window match TEXT? By the rules of Kill-All --exclude, and also when the title holds the
# text as it was typed: `Song (Live)` read as a regex does not match the title it was copied from.
# Usage: windowlock_matches TEXT TOKEN TITLE APP-NAME
windowlock_matches() {
	foundation_match_any "$2" "$3" "$1" && return 0
	[ -n "$4" ] && foundation_match_any "$4" '' "$1" && return 0
	case $(foundation_lower "$3") in *"$(foundation_lower "$1")"*) return 0 ;; esac
	return 1
}

# The rows of ROWS that match TEXT. Usage: windowlock_matching TEXT ROWS
windowlock_matching() {
	local row token name title
	while IFS= read -r row; do
		[ -n "$row" ] || continue
		IFS=$'\t' read -r _ token _ _ _ name title <<<"$row"
		windowlock_matches "$1" "$token" "$title" "$name" && printf '%s\n' "$row"
	done <<<"$2"
	return 0
}

# The rows of the windows that are locked right now, each once: the recorded ones and those a text
# matches by now. LOCKS are the locks to go by, by default every one that holds.
# Usage: windowlock_windows LIVE [LOCKS]
windowlock_windows() {
	local locks kind type name open
	if [ $# -gt 1 ]; then locks=$2; else locks=$(windowlock_read "$1"); fi
	[ -n "$locks" ] || return 0
	open=$(windowlock_lockable "$1")
	{
		printf '%s\n' "$locks" | awk -F'\t' '$2 == "window" { sub(/^[^\t]*\twindow\t/, ""); print }'
		while IFS=$'\t' read -r _ kind _ _ type name; do
			[ "$kind $type" = 'lock text' ] && windowlock_matching "$name" "$open"
		done <<<"$locks"
	} | awk -F'\t' '!seen[$1]++'
}

# Rows as list lines: "  - TITLE (APP)". Usage: windowlock_list ROWS
windowlock_list() {
	printf '%s\n' "$1" | awk -F'\t' 'NF { print "  - " ($7 == "" ? "(untitled)" : $7) " (" $6 ")" }'
}
