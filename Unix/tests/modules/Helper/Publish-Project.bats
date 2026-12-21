#!/usr/bin/env bats
# Publish-Project: one package folder per profile holding the API and UI archives, every name and
# check from publish.conf. dotnet, npm, zip and open are stand-ins (tests/publish-project.bash): no
# real build runs. Covers several profiles, a profile the UI has no env file for, the re-run rules
# of --part, the ui-require check, appsettings pruning, {Environment} and {Version}, archive off and
# its collision refusal, an unknown token, name-transform, the Wrapped layout and the steps.

load ../../helpers
load ../../publish-project

setup() {
	setup_foundation
	export FOUNDATION_LOGGING=off
	cmd=$UNIX_DIR/modules/Helper/bin/Publish-Project
	publish_fixture
}

pp() { run "${BASH:-bash}" "$cmd" "$@" </dev/null; }

@test "a project's run writes <Profile>-package with the API and UI archives and leaves no staging behind" {
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	pkg=$DESKTOP/Staging-package
	[ "$(ls -A "$pkg" | LC_ALL=C sort | paste -sd' ' -)" = 'Staging-api.zip Staging-ui.zip' ]
	grep -qx './web.config' "$pkg/Staging-api.zip"
	grep -qx './index.html' "$pkg/Staging-ui.zip"
	grep -q "^dotnet publish $CSPROJ_DIR/MyProject.Api.csproj -p:PublishProfile=Staging -o $TMPDIR/" "$BATS_TEST_TMPDIR/tool.log"
	grep -q -- '-p:PublishProfile=Staging -o .* -c Release$' "$BATS_TEST_TMPDIR/tool.log"
	grep -qx 'npm ci' "$BATS_TEST_TMPDIR/tool.log"
	grep -qx 'npm run build -- --mode Staging' "$BATS_TEST_TMPDIR/tool.log"
	# OpenFolder is ask by default, and without a terminal nothing is asked or opened.
	[ "$(tool_calls open)" -eq 0 ]
	[ -z "$(ls -A "$TMPDIR")" ]
}

@test "the appsettings the profile does not use are pruned; --skip PruneAppSettings keeps them" {
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	api=$DESKTOP/Staging-package/Staging-api.zip
	grep -qx './appsettings.json' "$api"
	grep -qx './appsettings.Staging.json' "$api"
	! grep -q 'appsettings.Development.json' "$api" || false
	pp MyProject --profile Staging --skip PruneAppSettings
	[ "$status" -eq 0 ]
	grep -qx './appsettings.Development.json' "$api"
}

@test "pruning keeps appsettings.<Environment>.json: the EnvironmentName of the pubxml, not the profile name" {
	printf '%s
' '<Project><PropertyGroup><EnvironmentName>my-client-test</EnvironmentName></PropertyGroup></Project>' >"$CSPROJ_DIR/Properties/PublishProfiles/My Client Test.pubxml"
	export DOTNET_EXTRA='appsettings.my-client-test.json appsettings.Staging.json'
	pp MyProject --profile 'My Client Test'
	[ "$status" -eq 0 ]
	api="$DESKTOP/My Client Test-package/My Client Test-api.zip"
	grep -qx './appsettings.json' "$api"
	grep -qx './appsettings.my-client-test.json' "$api"
	! grep -q 'appsettings.My Client Test.json' "$api" || false
	! grep -q 'appsettings.Staging.json' "$api" || false
	! grep -q 'appsettings.Development.json' "$api" || false
	grep -q -- '-p:PublishProfile=My Client Test -o ' "$BATS_TEST_TMPDIR/tool.log"
}

@test "step PruneAppSettings off is the default a run's --include overrides" {
	publish_conf 'step PruneAppSettings off'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx './appsettings.Development.json' "$DESKTOP/Staging-package/Staging-api.zip"
	pp MyProject --profile Staging --include PruneAppSettings
	[ "$status" -eq 0 ]
	! grep -q 'appsettings.Development.json' "$DESKTOP/Staging-package/Staging-api.zip" || false
}

@test "several profiles: one package each, the dependencies installed once" {
	pp MyProject --profile Staging,Production
	[ "$status" -eq 0 ]
	for profile in Staging Production; do
		[ -f "$DESKTOP/$profile-package/$profile-api.zip" ]
		[ -f "$DESKTOP/$profile-package/$profile-ui.zip" ]
		grep -qx "npm run build -- --mode $profile" "$BATS_TEST_TMPDIR/tool.log"
	done
	[ "$(tool_calls 'dotnet publish')" -eq 2 ]
	[ "$(tool_calls 'npm ci')" -eq 1 ]
}

@test "without --profile the menu takes several profiles" {
	printf '1 2\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd" MyProject --skip OpenFolder
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Production-package/Production-api.zip" ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
}

@test "a failed profile is reported, the others still run, and the status is 1" {
	export DOTNET_FAIL=Production
	pp MyProject --profile Production,Staging
	[ "$status" -eq 1 ]
	[ ! -e "$DESKTOP/Production-package" ]
	[ -f "$DESKTOP/Staging-package/Staging-api.zip" ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	# The failed profile's UI never builds.
	! grep -q -- '--mode Production' "$BATS_TEST_TMPDIR/tool.log" || false
}

@test "a profile the UI has no env file for packages the API only, with status 0" {
	add_api_profile Demo
	pp MyProject --profile Demo,Staging
	[ "$status" -eq 0 ]
	[[ $output == *partial* ]]
	[ "$(ls -A "$DESKTOP/Demo-package")" = Demo-api.zip ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	! grep -q -- '--mode Demo' "$BATS_TEST_TMPDIR/tool.log" || false
}

@test "a project without a path UI line packages the API only" {
	printf '\n[ApiOnly]\npath API %s\n' "$API" >>"$FOUNDATION_CONFIG_DIR/projects.conf"
	pp ApiOnly --profile Staging
	[ "$status" -eq 0 ]
	# An all run that packages no UI is partial, as a profile without an env file is.
	[[ $output == *partial* ]]
	[ "$(ls -A "$DESKTOP/Staging-package")" = Staging-api.zip ]
	[ "$(tool_calls npm)" -eq 0 ]
}

@test "a UI without env files and with one build script builds every profile with that script" {
	rm -rf "$UI/env" "$UI/.env"
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx 'npm run build' "$BATS_TEST_TMPDIR/tool.log"
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	[[ $output != *partial* ]]
}

@test "a UI without env files and with several build scripts and none for the profile asks which one" {
	rm -rf "$UI/env" "$UI/.env"
	printf '{ "scripts": { "build:dev": "vite build", "build:prod": "vite build" } }\n' >"$UI/package.json"
	# The menu reads the first line: 2 = build:prod (then No to opening the folder).
	printf '2\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd" MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx 'npm run build:prod' "$BATS_TEST_TMPDIR/tool.log"
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
}

@test "--part all empties the package folder first" {
	mkdir -p "$DESKTOP/Staging-package/old"
	: >"$DESKTOP/Staging-package/notes.txt"
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ "$(ls -A "$DESKTOP/Staging-package" | LC_ALL=C sort | paste -sd' ' -)" = 'Staging-api.zip Staging-ui.zip' ]
}

@test "--part api replaces only the API archive and keeps the UI one" {
	pkg=$DESKTOP/Staging-package
	mkdir -p "$pkg"
	printf 'old-api\n' >"$pkg/Staging-api.zip"
	printf 'old-ui\n' >"$pkg/Staging-ui.zip"
	pp MyProject --profile Staging --part api
	[ "$status" -eq 0 ]
	grep -qx './web.config' "$pkg/Staging-api.zip"
	[ "$(cat "$pkg/Staging-ui.zip")" = old-ui ]
	[ "$(tool_calls npm)" -eq 0 ]
}

@test "--part ui replaces only the UI archive and keeps the API one" {
	pkg=$DESKTOP/Staging-package
	mkdir -p "$pkg"
	printf 'old-api\n' >"$pkg/Staging-api.zip"
	printf 'old-ui\n' >"$pkg/Staging-ui.zip"
	pp MyProject --profile Staging --part ui
	[ "$status" -eq 0 ]
	grep -qx './index.html' "$pkg/Staging-ui.zip"
	[ "$(cat "$pkg/Staging-api.zip")" = old-api ]
	[ "$(tool_calls dotnet)" -eq 0 ]
}

# An earlier package the failed runs below must leave as it is.
old_package() {
	pkg=$DESKTOP/Staging-package
	mkdir -p "$pkg"
	printf 'old-api\n' >"$pkg/Staging-api.zip"
	printf 'old-ui\n' >"$pkg/Staging-ui.zip"
}

old_package_untouched() {
	[ "$(ls -A "$pkg" | LC_ALL=C sort | paste -sd' ' -)" = 'Staging-api.zip Staging-ui.zip' ]
	[ "$(cat "$pkg/Staging-api.zip")" = old-api ]
	[ "$(cat "$pkg/Staging-ui.zip")" = old-ui ]
}

@test "ui-require: the UI of a profile that lacks a required file is not built, its API is packaged alone (partial); the others build both" {
	publish_conf '[MyProject]' 'ui-require env/.env.{Profile}.local'
	: >"$UI/env/.env.Staging.local"
	pp MyProject --profile Production,Staging
	[ "$status" -eq 0 ]
	[[ $output == *"[Production] the UI build needs missing file(s) [env/.env.Production.local] in [$UI] - the UI is not built for this profile"* ]]
	[[ $output == *partial* ]]
	[ "$(ls -A "$DESKTOP/Production-package")" = Production-api.zip ]
	[ -f "$DESKTOP/Staging-package/Staging-api.zip" ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	! grep -q -- '--mode Production' "$BATS_TEST_TMPDIR/tool.log" || false
	[ "$(tool_calls 'npm ci')" -eq 1 ]
}

@test "a UI that is not built is not held to {Version}; an all run that builds no UI says the earlier UI archive goes" {
	printf '{ "scripts": { "build": "vite build" } }
' >"$UI/package.json"
	publish_conf '[MyProject]' 'ui-require env/.env.{Profile}.local' 'ui-name {Profile}-ui-{Version}'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[[ $output == *partial* ]]
	[ "$(ls -A "$DESKTOP/Staging-package")" = Staging-api.zip ]
	publish_conf '[MyProject]' 'ui-require env/.env.{Profile}.local'
	printf 'old-ui' >"$DESKTOP/Staging-package/Staging-ui.zip"
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[[ $output == *"[Staging] the existing UI output [Staging-ui.zip] is removed - this run built no UI"* ]]
	[ "$(ls -A "$DESKTOP/Staging-package")" = Staging-api.zip ]
}

@test "ui-require: when every profile lacks a file the dependencies are not installed and each API is still packaged" {
	publish_conf 'default ui-require env/.env.{Profile}.local' 'default ui-require certs/{Project}.pem'
	pp MyProject --profile Production,Staging
	[ "$status" -eq 0 ]
	[[ $output == *'[env/.env.Staging.local, certs/MyProject.pem]'* ]]
	[ "$(tool_calls npm)" -eq 0 ]
	[ "$(tool_calls 'dotnet publish')" -eq 2 ]
	[ "$(ls -A "$DESKTOP/Staging-package")" = Staging-api.zip ]
	[ "$(ls -A "$DESKTOP/Production-package")" = Production-api.zip ]
}

@test "ui-require: --skip UiRequire and step UiRequire off build without the files; --include checks again; --part api never checks" {
	publish_conf 'default ui-require env/.env.{Profile}.local'
	pp MyProject --profile Staging --skip UiRequire
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	grep -qx 'npm run build -- --mode Staging' "$BATS_TEST_TMPDIR/tool.log"
	rm "$BATS_TEST_TMPDIR/tool.log"
	publish_conf 'default ui-require env/.env.{Profile}.local' 'step UiRequire off'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	rm "$BATS_TEST_TMPDIR/tool.log"
	pp MyProject --profile Staging --include UiRequire
	[ "$status" -eq 0 ]
	[ "$(ls -A "$DESKTOP/Staging-package")" = Staging-api.zip ]
	[ "$(tool_calls npm)" -eq 0 ]
	publish_conf 'default ui-require env/.env.{Profile}.local'
	pp MyProject --profile Staging --part api
	[ "$status" -eq 0 ]
	[[ $output != *'missing file'* ]]
}

@test "{Environment} is the EnvironmentName of the pubxml in the UI build command and in ui-require" {
	add_api_profile_for 'My Client Test' my-client-test
	export DOTNET_EXTRA='appsettings.my-client-test.json'
	publish_conf '[MyProject]' 'ui-build npm run build -- --mode {Environment}' 'ui-require env/.env.{Environment}.local'
	pp MyProject --profile 'My Client Test'
	[ "$status" -eq 0 ]
	[[ $output == *'[env/.env.my-client-test.local]'* ]]
	[ "$(tool_calls npm)" -eq 0 ]
	: >"$UI/env/.env.my-client-test.local"
	pp MyProject --profile 'My Client Test'
	[ "$status" -eq 0 ]
	grep -qx 'npm run build -- --mode my-client-test' "$BATS_TEST_TMPDIR/tool.log"
	[ -f "$DESKTOP/My Client Test-package/My Client Test-ui.zip" ]
	grep -qx './appsettings.my-client-test.json' "$DESKTOP/My Client Test-package/My Client Test-api.zip"
}

@test "{Environment} in ui-build-for, and the profile name for a profile whose pubxml sets none" {
	add_api_profile_for Staging my-client-test
	publish_conf '[MyProject]' 'ui-build-for Staging npm run build -- --mode {Environment}' 'ui-build-for Production npm run build -- --mode {Environment}'
	pp MyProject --profile Staging,Production
	[ "$status" -eq 0 ]
	grep -qx 'npm run build -- --mode my-client-test' "$BATS_TEST_TMPDIR/tool.log"
	grep -qx 'npm run build -- --mode Production' "$BATS_TEST_TMPDIR/tool.log"
}

@test "{Version} names each part with its own version; the package folder takes the API's" {
	set_api_version 1.4.0
	set_ui_version 0.9.2
	publish_conf 'default package-folder {Profile}-{Version}' 'default api-name {Profile}-api-{Version}' 'default ui-name {Profile}-ui-{Version}'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ "$(ls -A "$DESKTOP/Staging-1.4.0" | LC_ALL=C sort | paste -sd' ' -)" = 'Staging-api-1.4.0.zip Staging-ui-0.9.2.zip' ]
	publish_conf 'default zip-layout Wrapped' 'default zip-root {Part}-{Version}'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx 'api-1.4.0/web.config' "$DESKTOP/Staging-package/Staging-api.zip"
	grep -qx 'ui-0.9.2/index.html' "$DESKTOP/Staging-package/Staging-ui.zip"
}

@test "{Version} in a name of a part without a version fails the profile before anything builds, and never takes the other part's" {
	set_ui_version 0.9.2
	publish_conf 'default api-name {Profile}-api-{Version}'
	pp MyProject --profile Staging,Production
	[ "$status" -eq 1 ]
	[[ $output == *"api-name uses {Version}, but $CSPROJ_DIR/MyProject.Api.csproj names no <Version>"* ]]
	# The dependency install runs first, once per run; nothing is built.
	[ "$(tool_calls dotnet)" -eq 0 ]
	[ "$(tool_calls 'npm run')" -eq 0 ]
	[ -z "$(ls -A "$DESKTOP")" ]
	# A Wrapped zip's root is a name of the part too; a Flat zip never uses it.
	publish_conf 'default zip-root {Part}-{Version}'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	rm "$BATS_TEST_TMPDIR/tool.log"
	publish_conf 'default zip-layout Wrapped' 'default zip-root {Part}-{Version}'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *'zip-root uses {Version}'* ]]
	[ "$(tool_calls dotnet)" -eq 0 ]
	[ "$(tool_calls 'npm run')" -eq 0 ]
	set_api_version 1.4.0
	printf '{ "scripts": { "build": "vite build" } }\n' >"$UI/package.json"
	publish_conf 'default ui-name {Profile}-ui-{Version}'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *"ui-name uses {Version}, but $UI/package.json names no version"* ]]
	[ "$(tool_calls dotnet)" -eq 0 ]
	[ "$(tool_calls 'npm run')" -eq 0 ]
}

@test "{Version} in package-folder: the UI's when the API has none, the run stops when neither has one; never a token of a command" {
	publish_conf 'default package-folder {Profile}-{Version}'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *'package-folder uses {Version}'* ]]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
	set_ui_version 0.9.2
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-0.9.2/Staging-api.zip" ]
	[ -f "$DESKTOP/Staging-0.9.2/Staging-ui.zip" ]
	rm "$BATS_TEST_TMPDIR/tool.log"
	for line in 'default ui-build npm run build -- --mode {Version}' 'default api-keep appsettings.{Version}.json' 'default ui-require env/.env.{Version}' 'default api-marker {Version}.config'; do
		publish_conf "$line"
		pp MyProject --profile Staging
		[ "$status" -eq 1 ] || {
			echo "[$line] => $status"
			return 1
		}
	done
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
}

@test "an API without its marker fails unless VerifyMarkers is skipped" {
	export DOTNET_NO_MARKER=1
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ ! -e "$DESKTOP/Staging-package" ]
	pp MyProject --profile Staging --skip VerifyMarkers
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/Staging-api.zip" ]
}

@test "a failed UI build writes nothing for the profile" {
	export NPM_FAIL=1
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ ! -e "$DESKTOP/Staging-package" ]
}

@test "InstallDependencies: npm install without a lockfile, nothing with --skip" {
	rm "$UI/package-lock.json"
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx 'npm install' "$BATS_TEST_TMPDIR/tool.log"
	[ "$(tool_calls 'npm ci')" -eq 0 ]
	rm "$BATS_TEST_TMPDIR/tool.log"
	pp MyProject --profile Staging --skip InstallDependencies
	[ "$status" -eq 0 ]
	[ "$(tool_calls 'npm install')" -eq 0 ]
	grep -qx 'npm run build -- --mode Staging' "$BATS_TEST_TMPDIR/tool.log"
}

@test "OpenFolder: --include opens each package, a step line too, --skip wins, ask takes a Yes" {
	pp MyProject --profile Staging,Production --include OpenFolder
	[ "$status" -eq 0 ]
	grep -qx "open $DESKTOP/Staging-package" "$BATS_TEST_TMPDIR/tool.log"
	grep -qx "open $DESKTOP/Production-package" "$BATS_TEST_TMPDIR/tool.log"
	rm "$BATS_TEST_TMPDIR/tool.log"
	publish_conf 'step OpenFolder on'
	pp MyProject --profile Staging
	[ "$(tool_calls open)" -eq 1 ]
	rm "$BATS_TEST_TMPDIR/tool.log"
	pp MyProject --profile Staging --skip OpenFolder --include OpenFolder
	[ "$status" -eq 0 ]
	[ "$(tool_calls open)" -eq 0 ]
	rm "$BATS_TEST_TMPDIR/tool.log"
	publish_conf 'step OpenFolder ask'
	printf 'Yes\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd" MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ "$(tool_calls open)" -eq 1 ]
}

@test "archive off writes each part as a folder" {
	publish_conf 'default archive off'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/Staging-api/web.config" ]
	[ -f "$DESKTOP/Staging-package/Staging-ui/index.html" ]
	[ ! -e "$DESKTOP/Staging-package/Staging-api/appsettings.Development.json" ]
	[ "$(tool_calls zip)" -eq 0 ]
}

@test "archive off with an empty api-name writes the API into the package folder beside the UI folder" {
	publish_conf 'default archive off' 'default api-name'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/web.config" ]
	[ -f "$DESKTOP/Staging-package/Staging-ui/index.html" ]
}

@test "a package folder that holds the sources or a git repository, and a part name that is a path, are refused before anything builds or is removed" {
	publish_conf "default output-root $(dirname "$UI")" "default package-folder $(basename "$UI")"
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *"is or holds [$UI]"* ]]
	[ -f "$UI/package.json" ]
	[ "$(tool_calls dotnet)" -eq 0 ]
	[ "$(tool_calls 'npm run')" -eq 0 ]
	rm -f "$BATS_TEST_TMPDIR/tool.log"
	publish_conf
	mkdir -p "$DESKTOP/Staging-package/.git"
	printf 'mine' >"$DESKTOP/Staging-package/notes.txt"
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *'holds a git repository'* ]]
	[ -f "$DESKTOP/Staging-package/notes.txt" ]
	[ "$(tool_calls dotnet)" -eq 0 ]
	[ "$(tool_calls 'npm run')" -eq 0 ]
	rm -f "$BATS_TEST_TMPDIR/tool.log"
	rm -rf "$DESKTOP/Staging-package"
	mkdir -p "$DESKTOP/Staging-api"
	printf 'mine' >"$DESKTOP/Staging-api/notes.txt"
	publish_conf 'default archive off' 'default api-name ../{Profile}-api'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *'api-name [../Staging-api] must be one file or folder name'* ]]
	[ -f "$DESKTOP/Staging-api/notes.txt" ]
	[ "$(tool_calls dotnet)" -eq 0 ]
	[ "$(tool_calls 'npm run')" -eq 0 ]
}

@test "a package folder that is Documents, or holds the home folder, is refused before anything builds or is removed" {
	mkdir -p "$HOME/Documents"
	printf 'mine' >"$HOME/Documents/notes.txt"
	publish_conf "default output-root $HOME" 'default package-folder Documents'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *'is not a folder of its own'* ]]
	[ -f "$HOME/Documents/notes.txt" ]
	[ "$(tool_calls dotnet)" -eq 0 ]
	[ "$(tool_calls 'npm run')" -eq 0 ]
	rm -f "$BATS_TEST_TMPDIR/tool.log"
	publish_conf "default output-root $(dirname "$(dirname "$HOME")")" "default package-folder $(basename "$(dirname "$HOME")")"
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *"is or holds [$HOME]"* ]]
	[ -f "$HOME/Documents/notes.txt" ]
	[ "$(tool_calls dotnet)" -eq 0 ]
	[ "$(tool_calls 'npm run')" -eq 0 ]
	rm -f "$BATS_TEST_TMPDIR/tool.log"
}

@test "a FileSystem publish profile is packaged whatever the case of its method" {
	printf '<Project><PropertyGroup><WebPublishMethod>filesystem</WebPublishMethod></PropertyGroup></Project>\n' >"$CSPROJ_DIR/Properties/PublishProfiles/Staging.pubxml"
	pp MyProject --profile Staging --part api
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/Staging-api.zip" ]
}

@test "a publish profile that deploys (MSDeploy, FTP) is never run: its profile fails, the others are packaged" {
	printf '<Project><PropertyGroup><WebPublishMethod>MSDeploy</WebPublishMethod></PropertyGroup></Project>\n' >"$CSPROJ_DIR/Properties/PublishProfiles/Staging.pubxml"
	pp MyProject --profile Staging,Production
	[ "$status" -eq 1 ]
	[[ $output == *'[Staging] the publish profile uses the publish method [MSDeploy] - only FileSystem profiles are packaged'* ]]
	! grep -q -- 'PublishProfile=Staging' "$BATS_TEST_TMPDIR/tool.log" || false
	[ ! -e "$DESKTOP/Staging-package" ]
	[ -f "$DESKTOP/Production-package/Production-api.zip" ]
}

@test "both names empty with archive off is refused for --part all before anything runs" {
	publish_conf 'default archive off' 'default api-name' 'default ui-name'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
	[ ! -e "$DESKTOP/Staging-package" ]
}

@test "an empty api-name with archive on is refused: a zip needs a name" {
	publish_conf 'default api-name'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
}

@test "an unknown token in a name or command stops the run before anything builds" {
	publish_conf 'default package-folder {Profil}-package'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
	publish_conf '[MyProject]' 'ui-build npm run build -- --mode {Enviroment}'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
}

@test "an unknown key or step in publish.conf stops the run" {
	publish_conf 'default zip-format Flat'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	# The former forbidden key is unknown like any other.
	publish_conf 'default forbidden appsettings.*.local.json'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	publish_conf 'step Deploy on'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
}

@test "name-transform Kebab changes {Profile} in the names only, never the profile dotnet and npm get" {
	add_api_profile MyClientTest
	add_ui_profile MyClientTest
	publish_conf 'default name-transform Kebab'
	pp MyProject --profile MyClientTest
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/my-client-test-package/my-client-test-api.zip" ]
	[ -f "$DESKTOP/my-client-test-package/my-client-test-ui.zip" ]
	grep -q -- '-p:PublishProfile=MyClientTest ' "$BATS_TEST_TMPDIR/tool.log"
	grep -qx 'npm run build -- --mode MyClientTest' "$BATS_TEST_TMPDIR/tool.log"
}

@test "zip-layout Wrapped puts each archive under one folder, zip-root names it" {
	publish_conf 'default zip-layout Wrapped'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx 'Staging-api/web.config' "$DESKTOP/Staging-package/Staging-api.zip"
	grep -qx 'Staging-ui/index.html' "$DESKTOP/Staging-package/Staging-ui.zip"
	! grep -q '^\./' "$DESKTOP/Staging-package/Staging-api.zip" || false
	publish_conf 'default zip-layout Wrapped' 'default zip-root {Project}'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx 'MyProject/web.config' "$DESKTOP/Staging-package/Staging-api.zip"
}

@test "a project's section overrides the defaults; ui-build-for sets one profile's UI command" {
	publish_conf 'default output-root {Desktop}/Packages' \
		'[MyProject]' 'package-folder {Project}-{Profile}' 'api-name {Profile}-{Part}-{Date}' 'ui-build-for staging npm run build:staging'
	pp MyProject --profile Staging,Production
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Packages/MyProject-Staging/Staging-api-$(date +%Y_%m_%d).zip" ]
	[ -f "$DESKTOP/Packages/MyProject-Staging/Staging-ui.zip" ]
	grep -qx 'npm run build:staging' "$BATS_TEST_TMPDIR/tool.log"
	grep -qx 'npm run build -- --mode Production' "$BATS_TEST_TMPDIR/tool.log"
}

@test "a project's ui-build is its command for every profile: one without the script it names fails its UI build" {
	rm -rf "$UI/env"
	printf '{ "scripts": { "build:Staging": "vite build --mode staging" } }\n' >"$UI/package.json"
	publish_conf '[MyProject]' 'ui-build npm run build:{Profile}'
	# The stand-in npm fails the script the UI does not have, as npm does.
	stub_tool npm 'case "$1 $2" in "run build:Staging") mkdir -p dist && printf "%s\n" "$*" >dist/index.html ;; run\ *) exit 1 ;; esac'
	pp MyProject --profile Staging,Production
	[ "$status" -eq 1 ]
	grep -qx 'npm run build:Staging' "$BATS_TEST_TMPDIR/tool.log"
	grep -qx 'npm run build:Production' "$BATS_TEST_TMPDIR/tool.log"
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	[ ! -e "$DESKTOP/Production-package" ]
}

@test "an unknown profile among several is reported and dropped; the others are published" {
	pp MyProject --profile Nope,Staging
	[ "$status" -eq 0 ]
	[[ $output == *"Unknown profile [Nope]"* ]]
	[ "$(ls -A "$DESKTOP")" = Staging-package ]
}

@test "a failed dependency install publishes nothing: it runs once, before anything builds" {
	stub_tool npm 'case $1 in ci | install) exit 1 ;; esac'
	pp MyProject --profile Staging,Production
	[ "$status" -eq 1 ]
	[[ $output == *"nothing was published"* ]]
	[ "$(tool_calls 'npm ci')" -eq 1 ]
	[ "$(tool_calls dotnet)" -eq 0 ]
	[ "$(tool_calls 'npm run')" -eq 0 ]
	[ -z "$(ls -A "$DESKTOP")" ]
	[[ $output == *"--skip InstallDependencies"* ]]
}

@test "a failed npm ci is retried once as npm install --no-save, and the run publishes when that succeeds" {
	mkdir -p "$UI/node_modules"
	stub_tool npm 'case $1 in
	ci) exit 255 ;;
	run)
		rm -rf dist
		mkdir -p dist
		printf "%s\n" "$*" >dist/index.html
		;;
esac
exit 0'
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ "$(tool_calls 'npm ci')" -eq 1 ]
	grep -qx 'npm install --no-save' "$BATS_TEST_TMPDIR/tool.log"
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
}

@test "an npm ci that npm refused (exit 1, a lockfile out of sync) or that ran without node_modules is not retried" {
	mkdir -p "$UI/node_modules"
	stub_tool npm 'case $1 in ci) exit 1 ;; esac'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ "$(tool_calls 'npm install')" -eq 0 ]
	rm -rf "$UI/node_modules"
	stub_tool npm 'case $1 in ci) exit 255 ;; esac'
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ "$(tool_calls 'npm install')" -eq 0 ]
	[ -z "$(ls -A "$DESKTOP")" ]
}

@test "an npm install that names a package runs even when node_modules is current" {
	publish_conf 'default ui-install npm install my-package'
	mkdir -p "$UI/node_modules"
	touch -t 202001010000 "$UI/package.json" "$UI/package-lock.json"
	: >"$UI/node_modules/.package-lock.json"
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ "$(tool_calls 'npm install my-package')" -eq 1 ]
}

@test "the dependency install is skipped when node_modules is newer than package.json and the lockfile" {
	mkdir -p "$UI/node_modules"
	touch -t 202001010000 "$UI/package.json" "$UI/package-lock.json"
	: >"$UI/node_modules/.package-lock.json"
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ "$(tool_calls 'npm ci')" -eq 0 ]
	[ "$(tool_calls 'npm install')" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	# A lockfile changed after the install brings it back.
	touch "$UI/package-lock.json"
	touch -t 202101010000 "$UI/node_modules/.package-lock.json"
	pp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ "$(tool_calls 'npm ci')" -eq 1 ]
}

@test "a UI output folder the build did not write is stale: the profile fails and nothing is written" {
	mkdir -p "$UI/dist"
	: >"$UI/dist/index.html"
	touch -t 202001010000 "$UI/dist/index.html"
	stub_tool npm
	pp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *"holds no file from this build (stale output)"* ]]
	[ ! -e "$DESKTOP/Staging-package" ]
}

@test "the env file of a profile is matched whatever its case" {
	add_api_profile DEMO
	: >"$UI/env/.env.demo"
	pp MyProject --profile DEMO
	[ "$status" -eq 0 ]
	grep -qx 'npm run build -- --mode DEMO' "$BATS_TEST_TMPDIR/tool.log"
	[ -f "$DESKTOP/DEMO-package/DEMO-ui.zip" ]
}

@test "an unknown profile, project, step, part or flag stops the command before anything runs" {
	for arguments in 'MyProject --profile Nope' 'NoSuchProject' 'MyProject --skip Deploy' 'MyProject --part web' 'MyProject --bogus' 'MyProject Other'; do
		# shellcheck disable=SC2086 # the words are the arguments
		pp $arguments
		[ "$status" -eq 1 ] || {
			echo "[$arguments] => $status"
			return 1
		}
	done
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
	[ -z "$(ls -A "$DESKTOP")" ]
}

@test "without a project, outside a repository: the UI is searched from the current folder" {
	: >"$BATS_TEST_TMPDIR/repo/MyProject.sln"
	stub_tool git 'exit 128'
	cd "$BATS_TEST_TMPDIR/repo"
	pp --profile Staging
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/Staging-api.zip" ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
}

@test "without a project: a .slnx here wins over a .sln of a sibling folder further up" {
	mkdir -p "$BATS_TEST_TMPDIR/other/Properties/PublishProfiles"
	touch "$BATS_TEST_TMPDIR/other/Other.sln" "$BATS_TEST_TMPDIR/other/Other.csproj" "$BATS_TEST_TMPDIR/other/Properties/PublishProfiles/Staging.pubxml"
	: >"$API/MyProject.slnx"
	stub_tool git "printf '%s\\n' '$BATS_TEST_TMPDIR/repo'"
	cd "$API"
	pp --profile Staging
	[ "$status" -eq 0 ]
	grep -q '^dotnet publish .*/repo/api/src/MyProject.Api/MyProject.Api.csproj ' "$BATS_TEST_TMPDIR/tool.log"
	! grep -q 'Other.csproj' "$BATS_TEST_TMPDIR/tool.log" || false
}

@test "without a project: the solution near the current folder, the UI searched from the git root" {
	: >"$API/MyProject.sln"
	# Not candidates: a dependency's package.json and an ui-exclude folder (any case).
	mkdir -p "$UI/node_modules/some-lib" "$UI/E2E"
	printf '{ "scripts": { "build": "tsc" } }\n' | tee "$UI/node_modules/some-lib/package.json" >"$UI/E2E/package.json"
	stub_tool git "printf '%s\\n' '$BATS_TEST_TMPDIR/repo'"
	cd "$API/src"
	pp --profile Staging
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/Staging-api.zip" ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	grep -qx 'npm run build -- --mode Staging' "$BATS_TEST_TMPDIR/tool.log"
}
