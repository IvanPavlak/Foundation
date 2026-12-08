#!/usr/bin/env bats
# Get-VideoTranscript (transcript) against a yt-dlp stand-in that writes the metadata and caption files: what lands on the Desktop or on standard output, how a run is reported, which caption track is asked for, and that failures leave nothing behind.

load ../../helpers

setup() {
	setup_foundation
	export FOUNDATION_LOGGING=off
	cmd=$UNIX_DIR/modules/Helper/bin/Get-VideoTranscript
	url='https://video.example/watch?v=VIDEO_ID'
	# The Desktop and the working folder of the command are inside the test's own folder.
	export HOME=$BATS_TEST_TMPDIR/home
	export TMPDIR=$BATS_TEST_TMPDIR/tmp
	mkdir -p "$HOME" "$TMPDIR"
	desktop=$HOME/Desktop
	write_info '"language": "en", "subtitles": {}, "automatic_captions": {"en": [{"ext": "json3"}], "de": [{"ext": "json3"}]}'
	cat >"$BATS_TEST_TMPDIR/captions.json" <<'JSON'
{"events": [
	{"tStartMs": 1000, "dDurationMs": 1000, "segs": [{"utf8": "Hello there."}]},
	{"tStartMs": 2000, "dDurationMs": 1000, "segs": [{"utf8": "Good to\nsee you."}]},
	{"tStartMs": 9000, "dDurationMs": 1000, "segs": [{"utf8": ">> Later words."}]}
]}
JSON
	# The stand-in does what the real tool does: it writes the files next to the -o base, the
	# captions under the track --sub-langs matched (a regular expression, read back unescaped). Without
	# info.json it fails like an unavailable video; without captions.json it exits 0 and writes
	# nothing, like a language that has no captions.
	stub_tool yt-dlp 'fixtures="'"$BATS_TEST_TMPDIR"'"
base=; key=; mode=captions
while [ $# -gt 0 ]; do
	case "$1" in
		-o) base=$2; shift ;;
		--sub-langs) key=$(printf %s "$2" | tr -d "\\\\"); shift ;;
		--write-info-json) mode=info ;;
	esac
	shift
done
if [ "$mode" = info ]; then
	[ -f "$fixtures/info.json" ] || { echo "ERROR: [site] VIDEO_ID: This video is unavailable" >&2; exit 1; }
	cp "$fixtures/info.json" "$base.info.json"
	exit 0
fi
[ ! -f "$fixtures/captions.json" ] || cp "$fixtures/captions.json" "$base.$key.json3"
exit 0'
	stub_desktop_tools
}

# Stand-ins for the clipboard and the opener, so no test touches the real ones: what is copied
# lands in a file, and pasting reads that file back.
stub_desktop_tools() {
	stub_tool pbcopy 'cat >"'"$BATS_TEST_TMPDIR"'/clipboard"'
	stub_tool pbpaste 'cat "'"$BATS_TEST_TMPDIR"'/clipboard" 2>/dev/null; exit 0'
	stub_tool open 'exit 0'
	stub_tool xdg-open 'exit 0'
}

# The metadata of the video, with EXTRA as its language and caption fields.
write_info() { # EXTRA
	printf '{"id": "VIDEO_ID", "title": "My Video: Part 1/2?", "channel": "My Channel", "webpage_url": "https://video.example/watch?v=VIDEO_ID", "extractor_key": "Youtube", "chapters": [{"start_time": 0, "end_time": 5, "title": "Intro"}], %s}\n' "$1" >"$BATS_TEST_TMPDIR/info.json"
}

# Standard output alone, as a pipe would see it.
transcript() { "${BASH:-bash}" "$cmd" "$@" 2>/dev/null; }

# The caption language the stand-in was asked for in its last call.
asked_language() { grep -- '--sub-langs' "$BATS_TEST_TMPDIR/tool.log" | tail -n 1 | sed 's/.*--sub-langs \([^ ]*\).*/\1/'; }

no_working_folder_left() { [ -z "$(ls -A "$TMPDIR")" ]; }

@test "writes the transcript to the Desktop and reports the run: title, video and track, saved file" {
	out=$(transcript "$url")
	file=$(ls "$desktop"/*.md)
	[ "$out" = "$(printf '%s\n' '' '[Video Transcript]' '' 'Fetching [My Video: Part 1/2?] (en, automatic captions)' '' "=> Saved [$file] (8 words)")" ]
	[[ $file == "$desktop/My Video Part 12_"*.md ]]
	no_working_folder_left
}

@test "--pass-thru prints only the path, and the report goes to standard error" {
	out=$(transcript "$url" --pass-thru)
	[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ]
	[[ $out == "$desktop/My Video Part 12_"*.md ]]
	[ -f "$out" ]
	expected=$(printf '%s\n' '# My Video: Part 1/2?' '' '- Channel: My Channel' '- URL: https://video.example/watch?v=VIDEO_ID' '- Video ID: VIDEO_ID' '' '## Intro' '' 'Hello there. Good to see you.' '' 'Later words.')
	[ "$(cat "$out")" = "$expected" ]
	no_working_folder_left
	run "${BASH:-bash}" "$cmd" "$url" -PassThru
	[ "$status" -eq 0 ]
	[[ $output == *'[Video Transcript]'*'=> Saved ['* ]]
}

@test "the header carries the upload date and the saved line the length of the video" {
	write_info '"language": "en", "upload_date": "20260102", "duration": 3725.5, "subtitles": {}, "automatic_captions": {"en": [{"ext": "json3"}]}'
	out=$(transcript "$url")
	[[ $out == *'(8 words, 1:02:05)' ]]
	grep -qx -- '- Uploaded: 2026-01-02' "$desktop"/*.md
	write_info '"language": "en", "upload_date": "soon", "duration": 59, "subtitles": {}, "automatic_captions": {"en": [{"ext": "json3"}]}'
	out=$(transcript "$url" --print)
	[[ $out != *'Uploaded'* ]]
	[[ $(transcript "$url") == *'(8 words, 0:59)' ]]
}

@test "--copy puts the transcript on the clipboard, with --print too, and says so" {
	out=$(transcript "$url" --copy)
	[ "$(printf '%s\n' "$out" | tail -n 1)" = '=> Copied to the clipboard' ]
	[ "$(cat "$BATS_TEST_TMPDIR/clipboard")" = "$(cat "$desktop"/*.md)" ]
	rm "$BATS_TEST_TMPDIR/clipboard"
	out=$(transcript "$url" --print --no-header -Copy)
	[ "$(cat "$BATS_TEST_TMPDIR/clipboard")" = "$out" ]
	[[ $out != *'Copied'* ]]
}

@test "--open opens the saved file, and nothing without it or with --print" {
	transcript "$url" >/dev/null
	transcript "$url" --print --open >/dev/null
	run grep -qE '^(xdg-)?open ' "$BATS_TEST_TMPDIR/tool.log"
	[ "$status" -ne 0 ]
	[ ! -e "$BATS_TEST_TMPDIR/clipboard" ]
	out=$(transcript "$url" --open --pass-thru)
	# open on macOS, xdg-open elsewhere: one of the two, once.
	opener=xdg-open
	[ "$(uname -s)" != Darwin ] || opener=open
	grep -qxF -- "$opener $out" "$BATS_TEST_TMPDIR/tool.log"
	[ "$(grep -cE '^(xdg-)?open ' "$BATS_TEST_TMPDIR/tool.log")" -eq 1 ]
}

@test "never overwrites: every run writes a file of its own" {
	transcript "$url" >/dev/null
	transcript "$url" >/dev/null
	transcript "$url" >/dev/null
	[ "$(ls "$desktop" | wc -l | tr -d ' ')" = 3 ]
}

@test "--print prints the transcript alone and writes no file; --no-header drops the header" {
	run "${BASH:-bash}" "$cmd" "$url" --print --pass-thru
	[ "$status" -eq 0 ]
	[ "${lines[0]}" = '# My Video: Part 1/2?' ]
	[[ $output != *'Video Transcript'* ]]
	[[ $output != *'Saved'* ]]
	out=$(transcript "$url" --print)
	[ "$(printf '%s\n' "$out" | head -n 1)" = '# My Video: Part 1/2?' ]
	[ "$(printf '%s\n' "$out" | tail -n 1)" = 'Later words.' ]
	[ ! -e "$desktop" ]
	out=$(transcript "$url" --print --no-header)
	[ "$out" = "$(printf '%s\n' '## Intro' '' 'Hello there. Good to see you.' '' 'Later words.')" ]
	no_working_folder_left
}

@test "the Windows spellings -Print, -NoHeader and -Language work" {
	write_info '"language": "en", "subtitles": {"de": [{"ext": "json3"}]}, "automatic_captions": {}'
	out=$(transcript "$url" -Print -NoHeader -Language de)
	[ "$(printf '%s\n' "$out" | head -n 1)" = '## Intro' ]
	[ "$(asked_language)" = de ]
}

@test "settings come from transcript.conf, a site section beats the top, --language beats both" {
	copy_fixture_config
	write_info '"language": "en", "subtitles": {"de": [{"ext": "json3"}], "fr": [{"ext": "json3"}], "it": [{"ext": "json3"}]}, "automatic_captions": {}'
	printf 'language it\ninclude-header false\noutput-root Transcripts\n\n[YouTube]\nlanguage de\n' >"$FOUNDATION_CONFIG_DIR/transcript.local.conf"
	out=$(transcript "$url" --pass-thru)
	[[ $out == "$desktop/Transcripts/"*.md ]]
	[ "$(head -n 1 "$out")" = '## Intro' ]
	[ "$(asked_language)" = de ]
	transcript "$url" --print --language fr >/dev/null
	[ "$(asked_language)" = fr ]
	# Another site reads the top of the file.
	sed 's/"Youtube"/"Othersite"/' "$BATS_TEST_TMPDIR/info.json" >"$BATS_TEST_TMPDIR/info.new" && mv "$BATS_TEST_TMPDIR/info.new" "$BATS_TEST_TMPDIR/info.json"
	transcript "$url" --print >/dev/null
	[ "$(asked_language)" = it ]
}

@test "an absolute output-root is used as it is" {
	copy_fixture_config
	printf 'output-root %s\n' "$BATS_TEST_TMPDIR/elsewhere" >"$FOUNDATION_CONFIG_DIR/transcript.local.conf"
	out=$(transcript "$url" --pass-thru)
	[[ $out == "$BATS_TEST_TMPDIR/elsewhere/"*.md ]]
	[ ! -e "$desktop" ]
}

@test "a manual track is asked for with --write-subs, a regional one by its own code" {
	write_info '"language": "en", "subtitles": {"en-US": [{"ext": "json3"}]}, "automatic_captions": {"en": [{"ext": "json3"}]}'
	transcript "$url" --print >/dev/null
	[ "$(asked_language)" = en-US ]
	grep -- '--sub-langs' "$BATS_TEST_TMPDIR/tool.log" | grep -q -- '--write-subs'
	[[ $(transcript "$url") == *'(en-US, manual captions)'* ]]
}

@test "a track whose code holds a dot is asked for as a literal" {
	write_info '"language": "en", "subtitles": {"en-x.y": [{"ext": "json3"}]}, "automatic_captions": {}'
	out=$(transcript "$url" --print --no-header)
	[ "$(printf '%s\n' "$out" | tail -n 1)" = 'Later words.' ]
	[ "$(asked_language)" = 'en-x\.y' ]
}

@test "the automatic track is asked for with --write-auto-subs, the -orig one first" {
	transcript "$url" --print >/dev/null
	[ "$(asked_language)" = en ]
	grep -- '--sub-langs' "$BATS_TEST_TMPDIR/tool.log" | grep -q -- '--write-auto-subs'
	write_info '"language": "en-US", "subtitles": {}, "automatic_captions": {"en": [{"ext": "json3"}], "en-orig": [{"ext": "json3"}]}'
	transcript "$url" --print >/dev/null
	[ "$(asked_language)" = en-orig ]
}

@test "a machine translation is refused: nothing is fetched or written" {
	run "${BASH:-bash}" "$cmd" "$url" --language de
	[ "$status" -ne 0 ]
	[ "$(grep -c '^yt-dlp ' "$BATS_TEST_TMPDIR/tool.log")" = 1 ]
	[ ! -e "$desktop" ]
	no_working_folder_left
	# Nor is an automatic track taken when the video's own language is unknown.
	write_info '"language": null, "subtitles": {}, "automatic_captions": {"en": [{"ext": "json3"}]}'
	run "${BASH:-bash}" "$cmd" "$url"
	[ "$status" -ne 0 ]
}

@test "captions that are not json3 are reported, not fetched" {
	write_info '"language": "en", "subtitles": {}, "automatic_captions": {"en": [{"ext": "vtt"}]}'
	run "${BASH:-bash}" "$cmd" "$url"
	[ "$status" -ne 0 ]
	[ "$(grep -c '^yt-dlp ' "$BATS_TEST_TMPDIR/tool.log")" = 1 ]
}

@test "an unavailable video and a missing caption file fail and leave nothing behind" {
	rm "$BATS_TEST_TMPDIR/captions.json"
	run "${BASH:-bash}" "$cmd" "$url"
	[ "$status" -ne 0 ]
	[ ! -e "$desktop" ]
	no_working_folder_left
	rm "$BATS_TEST_TMPDIR/info.json"
	run "${BASH:-bash}" "$cmd" "$url"
	[ "$status" -ne 0 ]
	[[ $output == *"This video is unavailable"* ]]
	no_working_folder_left
}

@test "captions without text fail and write nothing" {
	printf '{"events": [{"tStartMs": 0, "dDurationMs": 100, "segs": [{"utf8": "\\n"}]}]}\n' >"$BATS_TEST_TMPDIR/captions.json"
	run "${BASH:-bash}" "$cmd" "$url"
	[ "$status" -ne 0 ]
	[ ! -e "$desktop" ]
}

@test "paragraphs: the word limit ends at a sentence end, a pause of 0 never splits" {
	copy_fixture_config
	printf 'paragraph-max-words 3\nparagraph-gap-seconds 0\n' >"$FOUNDATION_CONFIG_DIR/transcript.local.conf"
	printf '{"events": [{"tStartMs": 0, "dDurationMs": 9000, "segs": [{"utf8": "a"}, {"utf8": " b.", "tOffsetMs": 200}, {"utf8": " c", "tOffsetMs": 400}, {"utf8": " d", "tOffsetMs": 600}, {"utf8": " e.", "tOffsetMs": 800}, {"utf8": " f", "tOffsetMs": 60000}]}]}\n' >"$BATS_TEST_TMPDIR/captions.json"
	out=$(transcript "$url" --print --no-header)
	[ "$out" = "$(printf '%s\n' '## Intro' '' 'a b. c d e.' '' 'f')" ]
}

@test "paragraphs: a question mark, an exclamation mark and a closing bracket end a sentence" {
	copy_fixture_config
	printf 'paragraph-max-words 4\nparagraph-gap-seconds 0\n' >"$FOUNDATION_CONFIG_DIR/transcript.local.conf"
	for word in 'e?' 'e!' 'e!)'; do
		printf '{"events": [{"tStartMs": 0, "dDurationMs": 9000, "segs": [{"utf8": "a"}, {"utf8": " b", "tOffsetMs": 200}, {"utf8": " c", "tOffsetMs": 400}, {"utf8": " d", "tOffsetMs": 600}, {"utf8": " %s", "tOffsetMs": 800}, {"utf8": " f", "tOffsetMs": 1000}, {"utf8": " g", "tOffsetMs": 1200}]}]}\n' "$word" >"$BATS_TEST_TMPDIR/captions.json"
		out=$(transcript "$url" --print --no-header)
		[ "$out" = "$(printf '%s\n' '## Intro' '' "a b c d $word" '' 'f g')" ]
	done
}

@test "a bad setting stops the run before anything is fetched or written" {
	copy_fixture_config
	for line in 'paragraph-max-words 0' 'paragraph-gap-seconds 5000' 'include-header maybe'; do
		printf '%s\n' "$line" >"$FOUNDATION_CONFIG_DIR/transcript.local.conf"
		run "${BASH:-bash}" "$cmd" "$url"
		[ "$status" -ne 0 ]
		[ "$(grep -c -- '--sub-langs' "$BATS_TEST_TMPDIR/tool.log" || true)" = 0 ]
	done
	[ ! -e "$desktop" ]
}

@test "without a link it asks for one on the terminal; an empty answer is an error" {
	printf '  %s  \n' "$url" >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd" --print --no-header
	[ "$status" -eq 0 ]
	[[ $output == *'Enter the video link: '* ]]
	[[ $output == *'Later words.' ]]
	grep -q -- "--write-info-json.* $url\$" "$BATS_TEST_TMPDIR/tool.log"
	printf '\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	[[ $output == *'No video link given'* ]]
	[ ! -e "$desktop" ]
}

@test "a link on the clipboard is offered as the default: Enter takes it, a typed link wins" {
	printf '  %s\n' "$url" >"$BATS_TEST_TMPDIR/clipboard"
	printf '\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd" --print --no-header
	[ "$status" -eq 0 ]
	[[ $output == *"Enter the video link (default: $url): "* ]]
	grep -q -- "--write-info-json.* $url\$" "$BATS_TEST_TMPDIR/tool.log"
	printf 'https://video.example/watch?v=TYPED\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd" --print --no-header
	[ "$status" -eq 0 ]
	grep -q -- '--write-info-json.* https://video.example/watch?v=TYPED$' "$BATS_TEST_TMPDIR/tool.log"
	# Anything else than one link is not offered.
	printf 'see %s\n' "$url" >"$BATS_TEST_TMPDIR/clipboard"
	printf '\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	[[ $output == *'Enter the video link: '* ]]
	[[ $output == *'No video link given'* ]]
}

@test "an unknown flag, no link and two links are errors before the tool runs" {
	run "${BASH:-bash}" "$cmd" --bogus "$url"
	[ "$status" -ne 0 ]
	run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	run "${BASH:-bash}" "$cmd" "$url" "$url"
	[ "$status" -ne 0 ]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
}

@test "without yt-dlp it stops with the install command" {
	hide_tool yt-dlp
	run "${BASH:-bash}" "$cmd" "$url"
	[ "$status" -ne 0 ]
	[[ $output == *"brew install yt-dlp"* ]]
	[[ $output != *'Saved'* ]]
	[ ! -e "$desktop" ]
}

@test "without yt-dlp and without a terminal nothing is installed and standard output stays empty" {
	hide_tool yt-dlp
	stub_tool brew
	run transcript "$url" --print
	[ "$status" -ne 0 ]
	[ -z "$output" ]
	! grep -q '^brew ' "$BATS_TEST_TMPDIR/tool.log" 2>/dev/null || false
}
