#!/usr/bin/env bats
# Show-ManualApps against fake apps in the test folder: only the missing ones are named, with their
# link; nothing is printed when none is missing; --all shows the installed ones; @TYPE lines and the
# overlay apply; a broken line is reported and skipped with status 1, the others still checked.

load ../../helpers

setup() {
	setup_foundation
	copy_fixture_config
	apps=$BATS_TEST_TMPDIR/Applications
	mkdir -p "$apps/One.app" "$apps/Two Words.app"
	cmd=$UNIX_DIR/modules/Application/bin/Show-ManualApps
}

conf() { printf '%s\n' "$@" >"$FOUNDATION_CONFIG_DIR/manual-apps.conf"; }
overlay() { printf '%s\n' "$@" >"$FOUNDATION_CONFIG_DIR/manual-apps.local.conf"; }

@test "a missing app is named with its link, an installed one is not; the status stays 0" {
	conf "app https://example.com/one $apps/One.app" "app https://example.com/gone $apps/Gone Away.app"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[[ $output == *"Gone Away: https://example.com/gone"* ]]
	[[ $output != *One* ]]
}

@test "nothing is printed when every app is installed or none is listed" {
	conf "app https://example.com/one $apps/One.app" "app https://example.com/two $apps/Two Words.app"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ -z "$output" ]
	conf "# no apps"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ -z "$output" ]
}

@test "--all, or -All, shows the installed apps too, and says when none is listed" {
	conf "app https://example.com/two $apps/Two Words.app" "app https://example.com/gone $apps/Gone.app"
	for flag in --all -All; do
		run "${BASH:-bash}" "$cmd" "$flag"
		[ "$status" -eq 0 ]
		[[ $output == *"Installed => Two Words"* ]]
		[[ $output == *"Gone: https://example.com/gone"* ]]
	done
	conf "# no apps"
	run "${BASH:-bash}" "$cmd" --all
	[ "$status" -eq 0 ]
	[[ $output == *"No manual apps are listed"* ]]
}

@test "a path may be a plain file" {
	: >"$BATS_TEST_TMPDIR/MyFont.otf"
	conf "app https://example.com/font $BATS_TEST_TMPDIR/MyFont.otf"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[ -z "$output" ]
}

@test "a line for another machine type is left out" {
	conf "@Work app https://example.com/work $apps/WorkOnly.app" "@Laptop app https://example.com/laptop $apps/LaptopOnly.app"
	CONF_MACHINE_TYPE=Work run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[[ $output == *WorkOnly* ]]
	[[ $output != *LaptopOnly* ]]
}

@test "the overlay adds apps and takes a base line back" {
	conf "app https://example.com/base $apps/Base.app" "app https://example.com/kept $apps/Kept.app"
	overlay "-app https://example.com/base $apps/Base.app" "app https://example.com/mine $apps/Mine.app"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	[[ $output == *Kept* ]]
	[[ $output == *Mine* ]]
	[[ $output != *Base* ]]
}

@test "a path expands ~ and \$NAME" {
	export HOME=$BATS_TEST_TMPDIR/home MY_APPS=$apps
	mkdir -p "$HOME/Applications/Home.app"
	conf 'app https://example.com/home ~/Applications/Home.app' 'app https://example.com/one $MY_APPS/One.app' 'app https://example.com/gone $MY_APPS/Gone.app'
	run "${BASH:-bash}" "$cmd" --all
	[ "$status" -eq 0 ]
	[[ $output == *"Installed => Home"* ]]
	[[ $output == *"Installed => One"* ]]
	[[ $output == *"Gone: https://example.com/gone"* ]]
}

@test "a broken line is reported and skipped with status 1; the others are still checked" {
	# Another kind, no path, a link without a scheme, the fields in the wrong order, a relative path.
	for line in "item https://example.com/bad $apps/One.app" "app https://example.com/bad" "app example.com/bad $apps/One.app" "app $apps/One.app https://example.com/bad" "app https://example.com/bad Applications/One.app"; do
		conf "$line" "app https://example.com/gone $apps/Gone.app"
		run "${BASH:-bash}" "$cmd"
		[ "$status" -eq 1 ]
		[[ $output == *"skipped => $line"* ]]
		[[ $output == *"Gone: https://example.com/gone"* ]]
		[ "$(grep -c 'by hand' <<<"$output")" -eq 1 ]
	done
}

@test "only broken lines: reported under the title, and --all does not call the list empty" {
	conf "app https://example.com/bad"
	run "${BASH:-bash}" "$cmd" --all
	[ "$status" -eq 1 ]
	[[ $output == *"Manual Apps"*"skipped => app https://example.com/bad"* ]]
	[[ $output != *"No manual apps"* ]]
}

@test "an unknown argument and a missing manual-apps.conf are errors" {
	conf "app https://example.com/gone $apps/Gone.app"
	run "${BASH:-bash}" "$cmd" --bogus
	[ "$status" -ne 0 ]
	[[ $output != *example.com* ]]
	rm "$FOUNDATION_CONFIG_DIR/manual-apps.conf"
	run "${BASH:-bash}" "$cmd"
	[ "$status" -ne 0 ]
	[[ $output == *"Missing Unix/config/manual-apps.conf"* ]]
}
