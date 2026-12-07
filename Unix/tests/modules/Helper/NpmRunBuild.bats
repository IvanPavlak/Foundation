#!/usr/bin/env bats
# NpmRunBuild: Publish-Project --part ui. Builds and checks the UI, writes <Profile>-ui.zip into the
# package folder and keeps the API archive there; the profiles are the UI's env files, else its
# build:<Profile> scripts; a profile whose UI lacks a ui-require file fails before anything runs.
# npm, zip and dotnet are stand-ins (tests/publish-project.bash).

load ../../helpers
load ../../publish-project

setup() {
	setup_foundation
	export FOUNDATION_LOGGING=off
	cmd=$UNIX_DIR/modules/Helper/bin/NpmRunBuild
	publish_fixture
}

nrb() { run "${BASH:-bash}" "$cmd" "$@" </dev/null; }

@test "builds the UI part only and keeps the API archive of the package" {
	pkg=$DESKTOP/Staging-package
	mkdir -p "$pkg"
	printf 'old-api\n' >"$pkg/Staging-api.zip"
	nrb MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx './index.html' "$pkg/Staging-ui.zip"
	[ "$(cat "$pkg/Staging-api.zip")" = old-api ]
	grep -qx 'npm ci' "$BATS_TEST_TMPDIR/tool.log"
	grep -qx 'npm run build -- --mode Staging' "$BATS_TEST_TMPDIR/tool.log"
	[ "$(tool_calls dotnet)" -eq 0 ]
}

@test "the profiles are the env files: .env, .env.development and .env.local never are, so one env file needs no --profile" {
	rm "$UI/env/.env.Production"
	nrb MyProject
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	[ "$(ls -A "$DESKTOP")" = Staging-package ]
}

@test "a UI without env files builds the build:<Profile> script of the profile" {
	rm -rf "$UI/env"
	printf '{ "scripts": { "build:dev": "vite build", "build:prod": "vite build" } }\n' >"$UI/package.json"
	nrb MyProject --profile prod
	[ "$status" -eq 0 ]
	grep -qx 'npm run build:prod' "$BATS_TEST_TMPDIR/tool.log"
	[ -f "$DESKTOP/prod-package/prod-ui.zip" ]
	# A name that is neither an env file nor a script is refused.
	nrb MyProject --profile demo
	[ "$status" -eq 1 ]
}

@test "a failed build or a build without its ui-output folder writes nothing" {
	export NPM_FAIL=1
	nrb MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ ! -e "$DESKTOP/Staging-package" ]
	unset NPM_FAIL
	publish_conf 'default ui-output build'
	nrb MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ ! -e "$DESKTOP/Staging-package" ]
}

@test "a UI without its marker fails unless VerifyMarkers is skipped" {
	publish_conf 'default ui-marker app.html'
	nrb MyProject --profile Staging
	[ "$status" -eq 1 ]
	[ ! -e "$DESKTOP/Staging-package" ]
	nrb MyProject --profile Staging --skip VerifyMarkers
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
}

@test "ui-require: a profile whose UI lacks a required file fails with the names before the install; the others build" {
	publish_conf 'default ui-require env/.env.{Profile}.local' 'default ui-require certs/{Project}-{Environment}.pem'
	nrb MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *"[Staging] the UI build needs missing file(s) [env/.env.Staging.local, certs/MyProject-Staging.pem] in [$UI] - the UI is not built for this profile"* ]]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
	[ ! -e "$DESKTOP/Staging-package" ]
	mkdir -p "$UI/certs"
	touch "$UI/env/.env.Staging.local" "$UI/certs/MyProject-Staging.pem"
	nrb MyProject --profile Production,Staging
	[ "$status" -eq 1 ]
	[ -f "$DESKTOP/Staging-package/Staging-ui.zip" ]
	[ ! -e "$DESKTOP/Production-package" ]
	[ "$(tool_calls 'npm ci')" -eq 1 ]
	! grep -q -- '--mode Production' "$BATS_TEST_TMPDIR/tool.log" || false
	nrb MyProject --profile Production --skip UiRequire
	[ "$status" -eq 0 ]
	[ -f "$DESKTOP/Production-package/Production-ui.zip" ]
}

@test "{Environment} in the UI build command is the profile when the run has no API project" {
	add_api_profile_for Staging my-client-test
	publish_conf '[MyProject]' 'ui-build npm run build -- --mode {Environment}'
	nrb MyProject --profile Staging
	[ "$status" -eq 0 ]
	grep -qx 'npm run build -- --mode Staging' "$BATS_TEST_TMPDIR/tool.log"
}

@test "{Version} is the UI's own in ui-name; the API archive it keeps is named with the API's, read from the project's API folder" {
	set_api_version 1.4.0
	set_ui_version 0.9.2
	publish_conf 'default package-folder {Profile}-{Version}' 'default api-name {Profile}-api-{Version}' 'default ui-name {Profile}-ui-{Version}'
	pkg=$DESKTOP/Staging-1.4.0
	mkdir -p "$pkg"
	printf 'old-api\n' >"$pkg/Staging-api-1.4.0.zip"
	nrb MyProject --profile Staging
	[ "$status" -eq 0 ]
	[ -f "$pkg/Staging-ui-0.9.2.zip" ]
	[ "$(cat "$pkg/Staging-api-1.4.0.zip")" = old-api ]
	[[ $output == *"Kept the API of "*"$pkg/Staging-api-1.4.0.zip"* ]]
	[ "$(tool_calls dotnet)" -eq 0 ]
}

@test "{Version} in ui-name without a version in package.json fails before the build" {
	set_api_version 1.4.0
	publish_conf 'default ui-name {Profile}-ui-{Version}'
	nrb MyProject --profile Staging
	[ "$status" -eq 1 ]
	[[ $output == *"ui-name uses {Version}, but $UI/package.json names no version"* ]]
	[ "$(tool_calls 'npm run')" -eq 0 ]
	[ ! -e "$DESKTOP/Staging-package" ]
}

@test "a project without a UI folder stops it: the UI is the whole run" {
	printf '\n[ApiOnly]\npath API %s\n' "$API" >>"$FOUNDATION_CONFIG_DIR/projects.conf"
	nrb ApiOnly --profile Staging
	[ "$status" -eq 1 ]
	[ "$(tool_calls npm)" -eq 0 ]
}

@test "--part is its own: passing one stops it before anything runs" {
	nrb MyProject --part api
	[ "$status" -eq 1 ]
	nrb MyProject -Part ui
	[ "$status" -eq 1 ]
	[ ! -e "$BATS_TEST_TMPDIR/tool.log" ]
}
