#!/usr/bin/env bats
# DotnetPublish: Publish-Project --part api. Publishes the API with a publish profile, writes
# <Profile>-api.zip into the package folder and keeps the UI archive there; without a project it
# finds the solution near the current folder, and the menus pick the project and profile. The
# former ~/Desktop/<Project>_<Profile>_<date> folder is a publish.conf setting. dotnet, zip and
# open are stand-ins (tests/publish-project.bash).

load ../../helpers
load ../../publish-project

setup() {
	setup_foundation
	export FOUNDATION_LOGGING=off
	cmd=$UNIX_DIR/modules/Helper/bin/DotnetPublish
	publish_fixture
}

dnp() { run "${BASH:-bash}" "$cmd" "$@" </dev/null; }

@test "publishes the API part only into <Profile>-package and keeps the UI archive there" {
	pkg=$DESKTOP/Staging-package
	mkdir -p "$pkg"
	printf 'old-ui\n' >"$pkg/Staging-ui.zip"
	dnp MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx './web.config' "$pkg/Staging-api.zip"
	grep -qx './appsettings.Staging.json' "$pkg/Staging-api.zip"
	! grep -q 'appsettings.Development.json' "$pkg/Staging-api.zip" || false
	[ "$(cat "$pkg/Staging-ui.zip")" = old-ui ]
	grep -q "^dotnet publish $CSPROJ_DIR/MyProject.Api.csproj -p:PublishProfile=Staging -o " "$BATS_TEST_TMPDIR/tool.log"
	[ "$(tool_calls npm)" -eq 0 ]
}

@test "the former Desktop folder layout: archive off, package-folder {Project}_{Profile}_{Date}, a bare api-name" {
	publish_conf '[MyProject]' 'archive off' 'package-folder {Project}_{Profile}_{Date}' 'api-name'
	dnp MyProject --profile Staging
	[ "$status" -eq 0 ]
	out=$DESKTOP/MyProject_Staging_$(date +%Y_%m_%d)
	[ -f "$out/web.config" ]
	[ -f "$out/appsettings.Staging.json" ]
	[ ! -e "$out/appsettings.Development.json" ]
	[ "$(tool_calls zip)" -eq 0 ]
}

@test "{Version} is the API's own in api-name; the UI archive it keeps is named with the UI's, read from the project's UI folder" {
	set_api_version 1.4.0
	set_ui_version 0.9.2
	publish_conf 'default api-name {Profile}-api-{Version}' 'default ui-name {Profile}-ui-{Version}'
	pkg=$DESKTOP/Staging-package
	mkdir -p "$pkg"
	printf 'old-ui\n' >"$pkg/Staging-ui-0.9.2.zip"
	dnp MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx './web.config' "$pkg/Staging-api-1.4.0.zip"
	[ "$(cat "$pkg/Staging-ui-0.9.2.zip")" = old-ui ]
	[[ $output == *"Kept the UI of "*"$pkg/Staging-ui-0.9.2.zip"* ]]
}

@test "{Version} in ui-name with no UI version known: no line about the UI, and an API written straight into the package folder does not empty it" {
	set_api_version 1.4.0
	publish_conf 'default archive off' 'default api-name' 'default ui-name {Profile}-ui-{Version}'
	pkg=$DESKTOP/Staging-package
	mkdir -p "$pkg/Staging-ui-0.9.2"
	: >"$pkg/Staging-ui-0.9.2/index.html"
	: >"$pkg/notes.txt"
	dnp MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ -f "$pkg/web.config" ]
	[ -f "$pkg/Staging-ui-0.9.2/index.html" ]
	[ -f "$pkg/notes.txt" ]
	[[ $output == *'the package folder is not emptied first'* ]]
	[[ $output != *'Kept the UI'* ]]
	[[ $output != *'has no UI yet'* ]]
}

@test "{Version} in api-name without a <Version> in the project fails before dotnet runs" {
	publish_conf 'default api-name {Profile}-api-{Version}'
	dnp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *"api-name uses {Version}, but $CSPROJ_DIR/MyProject.Api.csproj names no <Version>"* ]]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
}

# A solution with two projects that have publish profiles: Api (Folder) and Web (A and B).
two_projects() {
	mkdir -p "$BATS_TEST_TMPDIR/sol/src/Api/Properties/PublishProfiles" "$BATS_TEST_TMPDIR/sol/src/Web/Properties/PublishProfiles" "$BATS_TEST_TMPDIR/sol/src/Lib"
	touch "$BATS_TEST_TMPDIR/sol/My.sln" "$BATS_TEST_TMPDIR/sol/src/Api/Api.csproj" "$BATS_TEST_TMPDIR/sol/src/Web/Web.csproj" "$BATS_TEST_TMPDIR/sol/src/Lib/Lib.csproj"
	touch "$BATS_TEST_TMPDIR/sol/src/Api/Properties/PublishProfiles/Folder.pubxml"
	touch "$BATS_TEST_TMPDIR/sol/src/Web/Properties/PublishProfiles/A.pubxml" "$BATS_TEST_TMPDIR/sol/src/Web/Properties/PublishProfiles/B.pubxml"
	cd "$BATS_TEST_TMPDIR/sol/src"
}

@test "without a project: the solution nearby, the menus pick project and profile: answer 2 publishes Web with B" {
	two_projects
	# Every menu reads the first line: 2 = Web, then its profile B, then No to opening the folder.
	printf '2\n' >"$BATS_TEST_TMPDIR/answers"
	FOUNDATION_TTY=$BATS_TEST_TMPDIR/answers run "${BASH:-bash}" "$cmd"
	[ "$status" -eq 0 ]
	# Find-Item may print the physical path (/private/var on macOS): only the tail is compared.
	grep -q '^dotnet publish .*/sol/src/Web/Web.csproj -p:PublishProfile=B -o ' "$BATS_TEST_TMPDIR/tool.log"
	! grep -q 'PublishProfile=Folder' "$BATS_TEST_TMPDIR/tool.log" || false
	[ -f "$DESKTOP/B-package/B-api.zip" ]
	[ "$(tool_calls open)" -eq 0 ]
}

@test "without a solution nearby it fails" {
	# Deep enough that every level Find-Item climbs (the start and 4 parents, each searched with its
	# whole subtree, as on Windows) stays inside this test's folder, away from other tests' files.
	mkdir -p "$BATS_TEST_TMPDIR/a/b/c/d/empty"
	cd "$BATS_TEST_TMPDIR/a/b/c/d/empty"
	dnp
	[ "$status" -ne 0 ]
	[ "$(tool_calls dotnet)" -eq 0 ]
}

@test "a failed dotnet publish fails the command and writes nothing" {
	export DOTNET_FAIL=Staging
	dnp MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ "$(tool_calls 'dotnet publish')" -eq 1 ]
	[ ! -e "$DESKTOP/Staging-package" ]
}

@test "--part is its own: passing one stops it before anything runs" {
	dnp MyProject --part ui
	[ "$status" -eq 1 ]
	dnp MyProject -Part api
	[ "$status" -eq 1 ]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
}
