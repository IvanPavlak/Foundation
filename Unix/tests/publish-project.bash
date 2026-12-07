# A throwaway project for the Publish-Project suites (Publish-Project, DotnetPublish, NpmRunBuild):
# an API with publish profiles, a UI with env files, a [MyProject] section in a writable copy of the
# fixture projects.conf, and stand-ins for every tool a run reaches. No real build ever runs. Load
# after helpers, then call publish_fixture in setup.
#
# The stand-ins, each logging to $BATS_TEST_TMPDIR/tool.log (stub_tool):
#   dotnet  writes web.config (holding the profile) and appsettings.json, appsettings.Development.json
#           and appsettings.<Profile>.json into the -o folder. DOTNET_FAIL="P1 P2" fails those
#           profiles, DOTNET_NO_MARKER=1 leaves web.config out, DOTNET_EXTRA="NAME..." adds those
#           top-level files
#   npm     `npm run ...` writes dist/index.html (holding its arguments); NPM_FAIL=1 fails it;
#           install and ci do nothing
#   zip     writes the archive as a text file: the sorted list of the files it would hold, as
#           zip names them (./web.config for Flat, <Root>/web.config for Wrapped)
#   open    does nothing (the OpenFolder step)

# Sets HOME (its Desktop is the default output root), TMPDIR (the staging folders), FOUNDATION_CONFIG_DIR
# (a writable fixture copy), API (the API folder of projects.conf), CSPROJ_DIR, UI and DESKTOP.
# Profiles: Production and Staging (pubxml and env file each); the UI also has the env files
# that are never profiles (.env, .env.development, .env.local). Neither part has a version
# (set_api_version, set_ui_version). Usage: publish_fixture
publish_fixture() {
	export HOME=$BATS_TEST_TMPDIR/home TMPDIR=$BATS_TEST_TMPDIR/tmp
	DESKTOP=$HOME/Desktop
	mkdir -p "$DESKTOP" "$TMPDIR"
	copy_fixture_config
	API=$BATS_TEST_TMPDIR/repo/api
	CSPROJ_DIR=$API/src/MyProject.Api
	UI=$BATS_TEST_TMPDIR/repo/ui
	mkdir -p "$CSPROJ_DIR/Properties/PublishProfiles" "$UI/env"
	: >"$CSPROJ_DIR/MyProject.Api.csproj"
	add_api_profile Production
	add_api_profile Staging
	printf '{ "name": "my-project-ui", "scripts": { "dev": "vite", "build": "vite build" } }\n' >"$UI/package.json"
	: >"$UI/package-lock.json"
	add_ui_profile Production
	add_ui_profile Staging
	: >"$UI/.env"
	: >"$UI/env/.env.development"
	: >"$UI/env/.env.local"
	printf '\n[MyProject]\npath API %s\npath UI %s\n' "$API" "$UI" >>"$FOUNDATION_CONFIG_DIR/projects.conf"
	stub_publish_tools
}

# A publish profile of the API. Usage: add_api_profile NAME
add_api_profile() { : >"$CSPROJ_DIR/Properties/PublishProfiles/$1.pubxml"; }

# An env file of the UI. Usage: add_ui_profile NAME
add_ui_profile() { : >"$UI/env/.env.$1"; }

# A publish profile of the API that sets an EnvironmentName. Usage: add_api_profile_for NAME ENVIRONMENT
add_api_profile_for() {
	printf '%s\n' "<Project><PropertyGroup><EnvironmentName>$2</EnvironmentName></PropertyGroup></Project>" >"$CSPROJ_DIR/Properties/PublishProfiles/$1.pubxml"
}

# The <Version> of the API project. Usage: set_api_version VERSION
set_api_version() {
	printf '%s\n' "<Project><PropertyGroup><Version>$1</Version></PropertyGroup></Project>" >"$CSPROJ_DIR/MyProject.Api.csproj"
}

# The version of the UI's package.json. Usage: set_ui_version VERSION
set_ui_version() {
	printf '{ "name": "my-project-ui", "version": "%s", "scripts": { "dev": "vite", "build": "vite build" } }\n' "$1" >"$UI/package.json"
}

# Lines of Unix/config/publish.conf for this test (replaces the file). Usage: publish_conf LINE...
publish_conf() { printf '%s\n' "$@" >"$FOUNDATION_CONFIG_DIR/publish.conf"; }

stub_publish_tools() {
	stub_tool dotnet 'out=; prev=; profile=
for a in "$@"; do
	case $a in -p:PublishProfile=*) profile=${a#-p:PublishProfile=} ;; esac
	[ "$prev" = -o ] && out=$a
	prev=$a
done
case " ${DOTNET_FAIL:-} " in *" $profile "*) exit 1 ;; esac
[ -n "$out" ] || exit 0
mkdir -p "$out"
[ -n "${DOTNET_NO_MARKER:-}" ] || printf "%s\n" "$profile" >"$out/web.config"
for f in appsettings.json appsettings.Development.json "appsettings.$profile.json" ${DOTNET_EXTRA:-}; do : >"$out/$f"; done
exit 0'
	stub_tool npm 'case $1 in
	run)
		[ -z "${NPM_FAIL:-}" ] || exit 1
		rm -rf dist
		mkdir -p dist
		printf "%s\n" "$*" >dist/index.html
		;;
esac
exit 0'
	stub_tool zip 'find "$5" -type f | LC_ALL=C sort >"$4"'
	stub_tool open
}

# The lines of tool.log that start with PREFIX, counted. Usage: tool_calls PREFIX
tool_calls() {
	local count
	count=$(grep -c -- "^$1" "$BATS_TEST_TMPDIR/tool.log" 2>/dev/null) || true
	printf '%s' "${count:-0}"
}
