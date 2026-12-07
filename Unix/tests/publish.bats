#!/usr/bin/env bats
# lib/publish.sh, the pure helpers of Publish-Project: reading publish.conf (defaults, steps,
# project sections, the overlay, fallbacks), name templates and their tokens, name-transform, the
# date format, a part's version, profile and npm discovery, appsettings pruning, the ui-require
# file check and the archive call. zip and git are stand-ins; nothing builds.

load helpers

setup() {
	setup_foundation
	foundation_load steps publish
	copy_fixture_config
	conf=$FOUNDATION_CONFIG_DIR/publish.conf
	STEP_SKIPS=()
	STEP_INCLUDES=()
}

# --- publish.conf ---------------------------------------------------------------------------

@test "without publish.conf every key is the fallback, which is the base file's value" {
	publish_load
	[ "$(publish_setting output-root)" = '{Desktop}' ]
	[ "$(publish_setting archive)" = on ]
	[ "$(publish_setting ui-build)" = 'npm run build -- --mode {Profile}' ]
	[ "$(publish_list ui-exclude | paste -sd' ' -)" = 'e2e docs' ]
	[ "$(publish_list api-keep | paste -sd' ' -)" = 'appsettings.json appsettings.{Environment}.json' ]
	[ -z "$(publish_list ui-require)" ]
	[ "$PUBLISH_HAS_SECTION" -eq 0 ]
}

@test "a default line beats the fallback, a project's line beats the default; keys in any case" {
	printf '%s\n' 'default zip-layout Wrapped' 'default ZIP-ROOT {Project}' 'default api-name first' 'default api-name {Profile}-backend' \
		'[MyProject]' 'Zip-Layout Flat' 'ui-output build' >"$conf"
	publish_load
	[ "$(publish_setting zip-layout)" = Wrapped ]
	[ "$(publish_setting zip-root)" = '{Project}' ]
	[ "$(publish_setting api-name)" = '{Profile}-backend' ]
	publish_load myproject
	[ "$PUBLISH_HAS_SECTION" -eq 1 ]
	[ "$(publish_setting zip-layout)" = Flat ]
	[ "$(publish_setting ui-output)" = build ]
	[ "$(publish_setting zip-root)" = '{Project}' ]
	publish_project_sets ui-output
	run publish_project_sets ui-build
	[ "$status" -ne 0 ]
}

@test "a bare key line is an empty value, not the fallback" {
	printf '%s\n' 'default api-name' '[MyProject]' 'ui-name' >"$conf"
	publish_load MyProject
	[ -z "$(publish_setting api-name)" ]
	[ -z "$(publish_setting ui-name)" ]
	publish_setting api-name >/dev/null
}

@test "a project's lines of a list key replace the default list whole" {
	printf '%s\n' 'default ui-exclude e2e' 'default ui-exclude storybook' '[MyProject]' 'ui-exclude tools' >"$conf"
	publish_load
	[ "$(publish_list ui-exclude | paste -sd' ' -)" = 'e2e storybook' ]
	publish_load MyProject
	[ "$(publish_list ui-exclude)" = tools ]
	[ "$(publish_list api-prune)" = 'appsettings*.json' ]
}

@test "ui-require is a list key, empty until a line sets it" {
	printf '%s\n' 'default ui-require env/.env.{Profile}.local' '[MyProject]' 'ui-require env/.env.{Environment}.local' 'ui-require certs/{Project}.pem' >"$conf"
	publish_load
	[ "$(publish_list ui-require)" = 'env/.env.{Profile}.local' ]
	publish_load MyProject
	[ "$(publish_list ui-require | paste -sd' ' -)" = 'env/.env.{Environment}.local certs/{Project}.pem' ]
}

@test "the overlay: its defaults come after the base ones, -LINE takes one back, its section replaces the base one" {
	printf '%s\n' 'default archive off' 'default date-format yyyyMMdd' '[MyProject]' 'ui-output build' 'zip-layout Wrapped' >"$conf"
	printf '%s\n' '-default archive off' 'default date-format dd.MM.yyyy' '[MyProject]' 'ui-output out' >"${conf%.conf}.local.conf"
	publish_load MyProject
	[ "$(publish_setting archive)" = on ]
	[ "$(publish_setting date-format)" = dd.MM.yyyy ]
	[ "$(publish_setting ui-output)" = out ]
	[ "$(publish_setting zip-layout)" = Flat ]
}

@test "an @TYPE line applies on that machine type only" {
	printf '%s\n' '@Test default ui-output build' '@Work default ui-output www' >"$conf"
	CONF_MACHINE_TYPE=Test publish_load
	[ "$(publish_setting ui-output)" = build ]
	CONF_MACHINE_TYPE=Work publish_load
	[ "$(publish_setting ui-output)" = www ]
	CONF_MACHINE_TYPE=Laptop publish_load
	[ "$(publish_setting ui-output)" = dist ]
}

@test "an unknown line kind, key, step or step state fails the load" {
	for lines in 'default zip-format Flat' 'default forbidden *.pfx' 'step Deploy on' 'step VerifyMarkers ask' 'step UiRequire ask' 'step OpenFolder maybe' 'output-root ~/Desktop' $'[MyProject]\nzip-format Flat' $'[MyProject]\nforbidden *.pfx'; do
		printf '%s\n' "$lines" >"$conf"
		run publish_load MyProject
		[ "$status" -ne 0 ] || {
			echo "loaded => $lines"
			return 1
		}
	done
	printf '%s\n' 'step OpenFolder ask' 'step VerifyMarkers false' 'step PruneAppSettings TRUE' 'step UiRequire off' >"$conf"
	publish_load
}

@test "an unknown key is not a setting" {
	publish_load
	run publish_setting zip-format
	[ "$status" -ne 0 ]
}

@test "ui-build-for: the project's line, then the default line, the profile in any case" {
	printf '%s\n' 'default ui-build-for Demo npm run build:demo' 'default ui-build-for Staging npm run build:default-staging' \
		'[MyProject]' 'ui-build-for staging npm run build:staging -- --base /app/' >"$conf"
	publish_load MyProject
	[ "$(publish_ui_build_for Staging)" = 'npm run build:staging -- --base /app/' ]
	[ "$(publish_ui_build_for DEMO)" = 'npm run build:demo' ]
	run publish_ui_build_for Production
	[ "$status" -ne 0 ]
}

@test "steps: the fallbacks, the step lines, then --include and --skip, --skip winning" {
	publish_load
	publish_step OpenFolder
	[ "$PUBLISH_STEP_STATE" = ask ]
	publish_step PruneAppSettings
	[ "$PUBLISH_STEP_STATE" = on ]
	publish_step UiRequire
	[ "$PUBLISH_STEP_STATE" = on ]
	printf '%s\n' 'step OpenFolder on' 'step PruneAppSettings off' 'step InstallDependencies false' 'step OpenFolder off' 'step UiRequire off' >"$conf"
	publish_load
	publish_step UiRequire
	[ "$PUBLISH_STEP_STATE" = off ]
	STEP_INCLUDES=(uirequire)
	publish_step UiRequire
	[ "$PUBLISH_STEP_STATE" = on ]
	STEP_INCLUDES=()
	publish_step OpenFolder
	[ "$PUBLISH_STEP_STATE" = off ]
	publish_step InstallDependencies
	[ "$PUBLISH_STEP_STATE" = off ]
	STEP_INCLUDES=(pruneappsettings OpenFolder)
	publish_step PruneAppSettings
	[ "$PUBLISH_STEP_STATE" = on ]
	STEP_SKIPS=(OpenFolder)
	publish_step OpenFolder
	[ "$PUBLISH_STEP_STATE" = off ]
	STEP_SKIPS=(VerifyMarkers)
	STEP_INCLUDES=()
	publish_step VerifyMarkers
	[ "$PUBLISH_STEP_STATE" = off ]
}

# --- names and tokens ------------------------------------------------------------------------

@test "the date format: yyyy, yy, MM, dd, HH, mm and ss convert, everything else is kept" {
	[ "$(publish_date_format yyyy_MM_dd)" = %Y_%m_%d ]
	[ "$(publish_date_format 'yyMMdd-HHmmss')" = %y%m%d-%H%M%S ]
	[ "$(publish_date_format 'dd.MM.yyyy 100%')" = '%d.%m.%Y 100%%' ]
}

@test "name-transform: None keeps the name, Lower lowercases it, Kebab splits words; another mode fails" {
	[ "$(publish_transform MyClientTest None)" = MyClientTest ]
	[ "$(publish_transform MyClientTest lower)" = myclienttest ]
	[ "$(publish_transform MyClientTest Kebab)" = my-client-test ]
	[ "$(publish_transform 'My Client Test' Kebab)" = my-client-test ]
	[ "$(publish_transform my_client__test Kebab)" = my-client-test ]
	[ "$(publish_transform my-client-test Kebab)" = my-client-test ]
	run publish_transform MyClientTest Snake
	[ "$status" -ne 0 ]
}

@test "tokens expand in any case, the path tokens too; text without tokens is kept" {
	PUBLISH_T_PROFILE=my-client-test PUBLISH_T_PROJECT=MyProject PUBLISH_T_PART=api PUBLISH_T_DATE=2026_01_31
	[ "$(publish_expand '{Profile}-{part}_{PROJECT}_{Date}.zip')" = my-client-test-api_MyProject_2026_01_31.zip ]
	[ "$(publish_expand '{Desktop}/{Profile}')" = "$HOME/Desktop/my-client-test" ]
	[ "$(publish_expand '{Downloads}')" = "$HOME/Downloads" ]
	[ "$(publish_expand '{User}|{Home}')" = "$HOME|$HOME" ]
	[ "$(publish_expand 'npm run build -- --mode x')" = 'npm run build -- --mode x' ]
	[ "$(publish_expand '{Profile}{Profile}')" = my-client-testmy-client-test ]
}

@test "{Environment} is the profile's EnvironmentName, else the profile" {
	PUBLISH_T_PROFILE='My Client Test'
	unset PUBLISH_T_ENVIRONMENT
	[ "$(publish_expand 'appsettings.{Environment}.json')" = 'appsettings.My Client Test.json' ]
	PUBLISH_T_ENVIRONMENT=my-client-test
	[ "$(publish_expand 'appsettings.{environment}.json')" = appsettings.my-client-test.json ]
}

@test "an unknown token fails the expansion" {
	run publish_expand '{Profile}-{Enviroment}'
	[ "$status" -ne 0 ]
	[[ $output == *'{Enviroment}'* ]]
}

@test "{Version} is a token of names only, and a name never gets an empty one" {
	PUBLISH_T_PROFILE=my-client-test PUBLISH_T_PART=api PUBLISH_T_VERSION=1.4.0
	[ "$(publish_expand_name '{Profile}-{Part}-{version}')" = my-client-test-api-1.4.0 ]
	[ "$(publish_expand_name '{Profile}-{Part}')" = my-client-test-api ]
	# Not a token of a command or a file pattern, whatever PUBLISH_T_VERSION holds.
	run publish_expand 'npm run build -- --mode {Version}'
	[ "$status" -ne 0 ]
	[[ $output == *'{Version}'* ]]
	PUBLISH_T_VERSION=''
	run publish_expand_name '{Profile}-{Version}'
	[ "$status" -ne 0 ]
	[[ $output == *'{Version}'* ]]
	[ "$(publish_expand_name '{Profile}-{Part}')" = my-client-test-api ]
	run publish_expand_name '{Profile}-{Versoin}'
	[ "$status" -ne 0 ]
}

@test "the version of a part: the first non-empty <Version> of a .csproj, the version of a package.json; nothing without one" {
	dir=$BATS_TEST_TMPDIR/version
	mkdir -p "$dir/ui" "$dir/plain"
	printf '%s\n' '<Project Sdk="Microsoft.NET.Sdk.Web">' '  <PropertyGroup>' '    <PackageVersion>9.9.9</PackageVersion>' '    <Version></Version>' \
		'    <Version>  1.4.0  </Version>' '    <Version>2.0.0</Version>' '  </PropertyGroup>' '</Project>' >"$dir/Api.csproj"
	printf '%s\n' '<Project><PropertyGroup><TargetFramework>net9.0</TargetFramework></PropertyGroup></Project>' >"$dir/Plain.csproj"
	printf '{ "name": "my-project-ui", "version": "0.9.2", "scripts": {} }\n' >"$dir/ui/package.json"
	printf '{ "name": "my-project-ui" }\n' >"$dir/plain/package.json"
	[ "$(publish_part_version "$dir/Api.csproj")" = 1.4.0 ]
	[ "$(publish_part_version "$dir/ui/package.json")" = 0.9.2 ]
	for path in "$dir/Plain.csproj" "$dir/plain/package.json" "$dir/Missing.csproj" "$dir/missing/package.json"; do
		run publish_part_version "$path"
		[ "$status" -eq 0 ]
		[ -z "$output" ] || {
			echo "$path => $output"
			return 1
		}
	done
}

# --- discovery -------------------------------------------------------------------------------

@test "env profiles: the .env.<Profile> names of the globs, sorted and once; .env, .env.development, .env.local and *.local never" {
	ui=$BATS_TEST_TMPDIR/ui
	mkdir -p "$ui/env"
	touch "$ui/env/.env.Staging" "$ui/env/.env.Production" "$ui/env/.env.development" "$ui/env/.env.local" \
		"$ui/env/.env.Staging.local" "$ui/.env" "$ui/.env.Demo" "$ui/.env.Staging" "$ui/env/notes.txt"
	run publish_env_profiles "$ui" 'env/.env.*' '.env.*'
	[ "$output" = $'Demo\nProduction\nStaging' ]
	run publish_env_profiles "$ui" 'config/.env.*'
	[ -z "$output" ]
	[ "$(publish_env_file "$ui" Production 'env/.env.*' '.env.*')" = env/.env.Production ]
	[ "$(publish_env_file "$ui" Demo 'env/.env.*' '.env.*')" = .env.Demo ]
	run publish_env_file "$ui" Missing 'env/.env.*' '.env.*'
	[ "$status" -ne 0 ]
}

@test "the npm script of a UI command, {Profile} as a glob" {
	[ "$(publish_template_script 'npm run build -- --mode {Profile}')" = build ]
	[ "$(publish_template_script 'npm run build:{Profile}')" = 'build:*' ]
	[ "$(publish_template_script 'npm run-script compile')" = compile ]
	[ "$(publish_template_script 'pnpm run build:prod')" = build:prod ]
	[ "$(publish_template_script 'yarn build')" = build ]
	[ "$(publish_template_script 'yarn install')" = '' ]
	[ "$(publish_template_script 'npx vite build')" = '' ]
}

@test "the npm scripts of a UI: build:* suffixes and a matching script" {
	ui=$BATS_TEST_TMPDIR/ui
	mkdir -p "$ui"
	printf '{ "scripts": { "dev": "vite", "build:dev": "x", "build:prod": "x", "build:": "x" } }\n' >"$ui/package.json"
	[ "$(publish_build_suffixes "$ui" | paste -sd' ' -)" = 'dev prod' ]
	publish_has_script "$ui" 'build:*'
	publish_has_script "$ui" dev
	run publish_has_script "$ui" build
	[ "$status" -ne 0 ]
	# No package.json: no scripts.
	[ -z "$(publish_npm_scripts "$BATS_TEST_TMPDIR")" ]
}

@test "npm candidates: a package.json with a matching script, never under node_modules, a dot-folder or an excluded folder" {
	root=$BATS_TEST_TMPDIR/repo
	for dir in ui admin node_modules/lib ui/node_modules/lib .git/x .tool/copy/ui E2E/app docs ui/tools; do
		mkdir -p "$root/$dir"
		printf '{ "scripts": { "build": "x" } }\n' >"$root/$dir/package.json"
	done
	printf '{ "scripts": { "lint": "x" } }\n' >"$root/ui/tools/package.json"
	run publish_npm_candidates "$root" build 'build:*' -- e2e docs
	[ "$output" = "$root/admin"$'\n'"$root/ui" ]
	# No script globs: every package.json outside the skipped folders.
	run publish_npm_candidates "$root" -- e2e docs
	[ "$output" = "$root/admin"$'\n'"$root/ui"$'\n'"$root/ui/tools" ]
}

@test "API projects: those with publish profiles, with their count; bin, obj and dot-folders are skipped; profiles sorted" {
	root=$BATS_TEST_TMPDIR/sol
	mkdir -p "$root/src/Api/Properties/PublishProfiles" "$root/src/Lib" "$root/src/Api/bin/Release/Properties/PublishProfiles"
	touch "$root/src/Api/Api.csproj" "$root/src/Lib/Lib.csproj" "$root/src/Api/bin/Release/Copy.csproj"
	touch "$root/src/Api/Properties/PublishProfiles/Staging.pubxml" "$root/src/Api/Properties/PublishProfiles/My Client Test.pubxml"
	touch "$root/src/Api/bin/Release/Properties/PublishProfiles/Old.pubxml"
	mkdir -p "$root/.tool/copy/src/Api/Properties/PublishProfiles"
	touch "$root/.tool/copy/src/Api/Api.csproj" "$root/.tool/copy/src/Api/Properties/PublishProfiles/Staging.pubxml"
	run publish_api_projects "$root"
	[ "$output" = "$root/src/Api/Api.csproj"$'\t'2 ]
	run publish_pubxml_profiles "$root/src/Api/Api.csproj"
	[ "$output" = $'My Client Test\nStaging' ]
}

@test "the publish method of a publish profile: the first WebPublishMethod, trimmed; nothing without a file or an element" {
	csproj=$BATS_TEST_TMPDIR/sol/Api/Api.csproj
	profiles=$BATS_TEST_TMPDIR/sol/Api/Properties/PublishProfiles
	mkdir -p "$profiles"
	: >"$csproj"
	printf '<Project><PropertyGroup><WebPublishMethod> MSDeploy </WebPublishMethod></PropertyGroup></Project>
' >"$profiles/Deploys.pubxml"
	printf '<Project />
' >"$profiles/Plain.pubxml"
	[ "$(publish_pubxml_method "$csproj" Deploys)" = MSDeploy ]
	printf '<Project>\n<PropertyGroup>\n<!-- <WebPublishMethod>FileSystem</WebPublishMethod> -->\n<WebPublishMethod>\n  MSDeploy\n</WebPublishMethod>\n</PropertyGroup>\n</Project>\n' >"$profiles/Formatted.pubxml"
	[ "$(publish_pubxml_method "$csproj" Formatted)" = MSDeploy ]
	[ -z "$(publish_pubxml_method "$csproj" Plain)" ]
	[ -z "$(publish_pubxml_method "$csproj" Missing)" ]
}

@test "the build configuration of a publish profile: the first LastUsedBuildConfiguration, trimmed; nothing without a file or an element" {
	csproj=$BATS_TEST_TMPDIR/sol/Api/Api.csproj
	profiles=$BATS_TEST_TMPDIR/sol/Api/Properties/PublishProfiles
	mkdir -p "$profiles"
	: >"$csproj"
	printf '<Project><PropertyGroup><LastUsedBuildConfiguration> Staging </LastUsedBuildConfiguration></PropertyGroup></Project>
' >"$profiles/Named.pubxml"
	printf '<Project />
' >"$profiles/Plain.pubxml"
	[ "$(publish_pubxml_configuration "$csproj" Named)" = Staging ]
	[ -z "$(publish_pubxml_configuration "$csproj" Plain)" ]
	[ -z "$(publish_pubxml_configuration "$csproj" Missing)" ]
}

@test "the EnvironmentName of a publish profile: the first element, trimmed; nothing without a file or an element" {
	csproj=$BATS_TEST_TMPDIR/sol/Api/Api.csproj
	profiles=$BATS_TEST_TMPDIR/sol/Api/Properties/PublishProfiles
	mkdir -p "$profiles"
	: >"$csproj"
	printf '%s
' '<Project>' '  <PropertyGroup>' '    <EnvironmentName>my-client-test</EnvironmentName>' '    <EnvironmentName>second</EnvironmentName>' '  </PropertyGroup>' '</Project>' >"$profiles/My Client Test.pubxml"
	printf '%s
' '<Project><PropertyGroup><EnvironmentName>  Staging  </EnvironmentName></PropertyGroup></Project>' >"$profiles/Padded.pubxml"
	printf '%s
' '<Project><PropertyGroup><PublishUrl>bin/out</PublishUrl></PropertyGroup></Project>' >"$profiles/Plain.pubxml"
	[ "$(publish_pubxml_environment "$csproj" 'My Client Test')" = my-client-test ]
	[ "$(publish_pubxml_environment "$csproj" Padded)" = Staging ]
	run publish_pubxml_environment "$csproj" Plain
	[ "$status" -eq 0 ]
	[ -z "$output" ]
	run publish_pubxml_environment "$csproj" Missing
	[ "$status" -eq 0 ]
	[ -z "$output" ]
}

@test "the git root of a folder, else of the fallback folder, else the folder itself" {
	stub_tool git "printf '%s\\n' /some/root"
	[ "$(publish_git_root "$BATS_TEST_TMPDIR")" = /some/root ]
	stub_tool git 'exit 128'
	[ "$(publish_git_root "$BATS_TEST_TMPDIR")" = "$(cd "$BATS_TEST_TMPDIR" && pwd -P)" ]
	# Outside a repository a FALLBACK folder answers: its git root, else the folder itself.
	mkdir -p "$BATS_TEST_TMPDIR/elsewhere"
	[ "$(publish_git_root "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/elsewhere")" = "$(cd "$BATS_TEST_TMPDIR/elsewhere" && pwd -P)" ]
}

# --- package checks and archive ----------------------------------------------------------------

@test "pruning removes the top-level files a prune glob matches and no keep glob does" {
	out=$BATS_TEST_TMPDIR/out
	mkdir -p "$out/config"
	touch "$out/appsettings.json" "$out/appsettings.Staging.json" "$out/appsettings.Development.json" \
		"$out/appsettings.Staging.local.json" "$out/web.config" "$out/config/appsettings.Development.json"
	run publish_prune "$out" $'appsettings.json\nappsettings.Staging.json' 'appsettings*.json'
	[ "$(printf '%s\n' "$output" | LC_ALL=C sort | paste -sd' ' -)" = 'appsettings.Development.json appsettings.Staging.local.json' ]
	[ "$(cd "$out" && ls -A | LC_ALL=C sort | paste -sd' ' -)" = 'appsettings.Staging.json appsettings.json config web.config' ]
	[ -f "$out/config/appsettings.Development.json" ]
}

@test "the ui-require check names the files a UI lacks, relative as given; a folder is no file, an absolute path is checked as it is" {
	ui=$BATS_TEST_TMPDIR/ui
	mkdir -p "$ui/env/.env.Demo.local" "$BATS_TEST_TMPDIR/certs"
	touch "$ui/env/.env.Staging.local" "$BATS_TEST_TMPDIR/certs/MyProject.pem"
	run publish_missing_files "$ui" env/.env.Staging.local "$BATS_TEST_TMPDIR/certs/MyProject.pem"
	[ "$status" -eq 0 ]
	[ -z "$output" ]
	run publish_missing_files "$ui" env/.env.Staging.local env/.env.Production.local '' env/.env.Demo.local "$BATS_TEST_TMPDIR/certs/Other.pem"
	[ "$output" = "env/.env.Production.local"$'\n'"env/.env.Demo.local"$'\n'"$BATS_TEST_TMPDIR/certs/Other.pem" ]
	run publish_missing_files "$ui"
	[ -z "$output" ]
}

@test "zip: Flat archives the folder's contents, Wrapped moves them under one root first; a bad root or layout zips nothing" {
	stub_tool zip 'printf "%s|%s\n" "$PWD" "$*" >>"'"$BATS_TEST_TMPDIR"'/zip.calls"'
	src=$BATS_TEST_TMPDIR/stage/api
	mkdir -p "$src"
	touch "$src/web.config"
	publish_zip "$src" "$BATS_TEST_TMPDIR/flat.zip" Flat
	grep -qx "$src|-r -X -q $BATS_TEST_TMPDIR/flat.zip . -x \\*.DS_Store" "$BATS_TEST_TMPDIR/zip.calls"
	publish_zip "$src" "$BATS_TEST_TMPDIR/wrapped.zip" wrapped Staging-api
	[ -f "$src.wrap/Staging-api/web.config" ]
	grep -qx "$src.wrap|-r -X -q $BATS_TEST_TMPDIR/wrapped.zip Staging-api -x \\*.DS_Store" "$BATS_TEST_TMPDIR/zip.calls"
	mkdir -p "$BATS_TEST_TMPDIR/stage/ui"
	for root in '' a/b . ..; do
		run publish_zip "$BATS_TEST_TMPDIR/stage/ui" "$BATS_TEST_TMPDIR/bad.zip" Wrapped "$root"
		[ "$status" -ne 0 ]
	done
	run publish_zip "$BATS_TEST_TMPDIR/stage/ui" "$BATS_TEST_TMPDIR/bad.zip" Nested
	[ "$status" -ne 0 ]
	[ "$(wc -l <"$BATS_TEST_TMPDIR/zip.calls" | tr -d ' ')" -eq 2 ]
}
