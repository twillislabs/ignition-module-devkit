#!/usr/bin/env bash
# Tests for the devkit's scripts. Needs git, make, jq and openssl; no network or containers.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
root="$PWD"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
failures=0

check() { # <description> <expected> <actual>
  if [[ "$2" == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1"$'\n'"     expected: $2"$'\n'"     actual:   $3"
    failures=$((failures + 1))
  fi
}
contains() { grep -qF -- "$2" <<< "$1" && echo yes || echo no; }

# --- "latest" skips betas, release candidates and snapshots
mkdir -p "$tmp/bin"
cat > "$tmp/bin/curl" <<'EOF2'
#!/usr/bin/env bash
echo '<latest>2027.2.0-beta5</latest>
<release>2027.2.0-beta5</release>'
for v in 8.1.57 8.3.9 8.3.11 8.3.10 8.3.12-rc1 8.3.12-SNAPSHOT 2027.2.0-beta5; do
  echo "<version>$v</version>"
done
EOF2
chmod +x "$tmp/bin/curl"
PATH="$tmp/bin:$PATH" ./scripts/scaffold-module.sh "$tmp/mod" com.example.test Test com.example.test latest > /dev/null
check "latest is the newest final release" "ignitionVersion=8.3.11" "$(grep ^ignitionVersion "$tmp/mod/gradle.properties")"

# --- Optional parts
part() { # <name> <ignition_version> <parts>
  ./scripts/scaffold-module.sh "$tmp/$1" com.example.parts "My Parts" com.example.parts "$2" "$3" > /dev/null 2>&1
}
exists() { [[ -e "$tmp/$1" ]] && echo yes || echo no; }
java=src/main/java/com/example/parts
check "no Designer or web code by default" "no no" "$(exists mod/designer) $(exists mod/web)"
part designer 8.3.11 designer
check "designer adds the hook" yes "$(exists designer/designer/$java/designer/MyPartsDesignerHook.java)"
check "designer adds no web code" no "$(exists designer/web)"
check "designer hook is in the build" yes "$(contains "$(cat "$tmp/designer/build.gradle.kts")" '"com.example.parts.designer.MyPartsDesignerHook" to "D"')"
part perspective 8.3.11 perspective
check "perspective registers in the Designer" yes "$(contains "$(cat "$tmp/perspective/designer/$java/designer/MyPartsDesignerHook.java")" "registerComponent(HelloComponent.DESCRIPTOR)")"
check "perspective depends on its module" yes "$(contains "$(cat "$tmp/perspective/build.gradle.kts")" 'moduleDependencies.put("com.inductiveautomation.perspective", "GD")')"
check "component IDs match in Java and TypeScript" "com.example.parts.hello com.example.parts.hello" \
  "$(sed -n 's/.* ID = "\(.*\)";/\1/p' "$tmp/perspective/common/$java/common/HelloComponent.java") $(sed -n 's/^const COMPONENT_TYPE = "\(.*\)";/\1/p' "$tmp/perspective/web/src/Hello.tsx")"
web_version() { jq -r '.devDependencies."@inductiveautomation/perspective-client"' "$tmp/$1/web/package.json"; }
part p81 8.1.53 perspective
part p2027 2027.2.0-beta5 designer,perspective
check "web packages match the Ignition version" "2.1.53 2.3.11 2027.2.0-beta5" "$(web_version p81) $(web_version perspective) $(web_version p2027)"
hook="$java/gateway/MyPartsGatewayHook.java"
part scripting 8.3.11 scripting
check "scripting works on the gateway and in the Designer" "yes yes" \
  "$(contains "$(cat "$tmp/scripting/gateway/$hook")" "MyPartsScripting.addTo(manager, rpc)") $(contains "$(cat "$tmp/scripting/designer/$java/designer/MyPartsDesignerHook.java")" "GatewayConnection.getRpcInterface")"
check "scripting adds no web code" no "$(exists scripting/web)"
check "the gateway can call the scripting functions" yes \
  "$(contains "$(cat "$tmp/scripting/gateway/$java/gateway/MyPartsRpcImpl.java")" "public final class")"
check "scripts only see functions" 1 \
  "$(grep -c '^    public' "$tmp/scripting/common/$java/common/MyPartsScriptModule.java")"
check "scripting functions are described" yes \
  "$(exists scripting/common/src/main/resources/com/example/parts/common/MyPartsScriptModule.properties)"
part page 8.3.11 gateway-page
check "gateway-page adds only web code" "yes no" "$(exists page/web/src/page/HelloPage.tsx) $(exists page/designer)"
check "gateway-page builds only the page" "tsc && node build-page.mjs" "$(jq -r .scripts.build "$tmp/page/web/package.json")"
check "gateway-page routes need a permission" yes \
  "$(contains "$(cat "$tmp/page/gateway/$java/gateway/MyPartsRoutes.java")" ".requirePermission(PermissionType.WRITE)")"
part all 8.3.11 perspective,scripting,gateway-page
check "parts can be combined" "yes yes yes" \
  "$(contains "$(cat "$tmp/all/gateway/$hook")" registerComponent) $(contains "$(cat "$tmp/all/gateway/$hook")" getRpcImplementation) $(contains "$(cat "$tmp/all/gateway/$hook")" mountRouteHandlers)"
check "combined parts share one web build" "tsc && node build.mjs && node build-page.mjs" \
  "$(jq -r .scripts.build "$tmp/all/web/package.json")"
part s81 8.1.53 scripting
check "scripting is refused before 8.3" "1 no" "$? $(exists s81)"
part p81page 8.1.53 gateway-page
check "gateway-page is refused before 8.3" "1 no" "$? $(exists p81page)"
./scripts/scaffold-module.sh "$tmp/tagmod" com.example.tag Tag com.example.tag 8.3.11 scripting > /dev/null
check "scripting does not replace a part of Ignition" yes \
  "$(contains "$(cat "$tmp/tagmod/common/src/main/java/com/example/tag/common/TagScripting.java")" '"system.tagmodule"')"
part bad 8.3.11 vision
check "unknown parts are refused before writing" "1 no" "$? $(exists bad)"

# --- One version for the SDK and the gateway
mkdir "$tmp/make"
dry() { env -u IGNITION_VERSION -u IGNITION_SDK_VERSION make --no-print-directory -n -C "$tmp/make" -f "$root/Makefile" "$@"; }
check "default SDK version" yes "$(contains "$(dry scaffold-module)" '"8.3.11"')"
echo "IGNITION_VERSION=8.3.6" > "$tmp/make/.env"
check "SDK version from .env" yes "$(contains "$(dry scaffold-module)" '"8.3.6"')"
check "gateway version from .env" yes "$(contains "$(dry gateway)" 'IGNITION_VERSION="8.3.6"')"

# --- gradle-reset leaves the gateway alone
reset="$(dry gradle-reset)"
check "gradle-reset removes no volumes" no "$(contains "$reset" --volumes)"
check "gradle-reset does not touch the gateway" no "$(contains "$reset" gateway)"

# --- The gateway is published on localhost only
check "gateway ports on 127.0.0.1" 4 "$(grep -cE '^ +- "127\.0\.0\.1:[0-9]+:[0-9]+"' docker-compose.yml)"
check "no ports on all interfaces" 0 "$(grep -cE '^ +- "[0-9]+:[0-9]+"' docker-compose.yml)"

# --- Staging
./scripts/stage-module.sh "$tmp/mod" "$tmp/staged" > /dev/null 2>&1
check "staging refuses an unbuilt module" 1 "$?"
mkdir "$tmp/mod/build"
echo module > "$tmp/mod/build/Test.unsigned.modl"
check "staging prints the module ID" com.example.test "$(./scripts/stage-module.sh "$tmp/mod" "$tmp/staged")"
check "license hash is the CRC32 of the file" 287781655 "$(jq '."com.example.test".licenseAgreementHash' "$tmp/staged/com.example.test.json")"

# --- Gateway entrypoint
ignition="$tmp/ignition"
mkdir -p "$ignition/user-lib/modules" "$ignition/data"
touch "$ignition/user-lib/modules/devkit-com.example.old.modl" "$ignition/user-lib/modules/Built-in.modl"
echo '{"com.example.other": {"onStartup": "enabled"}}' > "$ignition/data/modules.json"
# shellcheck disable=SC2016 # expands when the fake runs
printf '#!/usr/bin/env bash\necho "licenses=$ACCEPT_MODULE_LICENSES args=$*"\n' > "$tmp/bin/docker-entrypoint.sh"
chmod +x "$tmp/bin/docker-entrypoint.sh"
entry() { PATH="$tmp/bin:$PATH" DEV_MODULES_DIR="$tmp/staged" IGNITION_INSTALL_LOCATION="$ignition" ./scripts/gateway-entrypoint.sh -n test; }
output="$(entry)"
check "entrypoint passes approvals and arguments on" yes "$(contains "$output" 'licenses=com.example.test args=-n test')"
check "entrypoint installs staged and drops old modules" "Built-in.modl devkit-com.example.test.modl " \
  "$(cd "$ignition/user-lib/modules" && LC_ALL=C && printf '%s ' *)"
check "entrypoint keeps other approvals" "com.example.other,com.example.test" "$(jq -r 'keys | join(",")' "$ignition/data/modules.json")"
rm "$ignition/data/modules.json"
entry > /dev/null
check "entrypoint works before first-time setup" "0 no" "$? $([[ -e "$ignition/data/modules.json" ]] && echo yes || echo no)"

# --- The devkit command
cat > "$tmp/bin/docker" <<'EOF2'
#!/usr/bin/env bash
echo "docker $*" >> "$DOCKER_LOG"
EOF2
chmod +x "$tmp/bin/docker"
export DOCKER_LOG="$tmp/docker.log"
ln -s "$root/devkit" "$tmp/bin/devkit"
work="$tmp/my work"
mkdir "$work"
devkit() { # <folder> <arguments>...; runs through the link, as installed
  : > "$DOCKER_LOG"
  (cd "$1" && shift && PATH="$tmp/bin:$PATH" IGNITION_VERSION=8.3.6 command devkit "$@" 2>&1 < /dev/null)
}
prop() { sed -n "s/^$1=//p" "$work/my-module/gradle.properties"; }
devkit "$work" new my-module > /dev/null
check "new derives the module ID" com.example.mymodule "$(prop moduleId)"
check "new derives the name" MyModule "$(prop moduleName)"
check "new uses the devkit's Ignition version" 8.3.6 "$(prop ignitionVersion)"
check "new ignores build output in git" yes "$(contains "$(cat "$work/my-module/.gitignore")" build/)"
check "new adds the Gradle wrapper" yes "$(contains "$(cat "$DOCKER_LOG")" "gradle --no-daemon --quiet wrapper")"
check "builds take turns" yes "$(contains "$(cat "$DOCKER_LOG")" "devkit.lock")"
check "new refuses an existing folder" yes "$(contains "$(devkit "$work" new my-module)" "already exists")"
check "new refuses an option without a value" yes "$(contains "$(devkit "$work" new other --id)" "needs a value")"
devkit "$work/my-module/gateway" build > /dev/null
check "build mounts the module from a subfolder" yes "$(contains "$(cat "$DOCKER_LOG")" "-v $work/my-module:/module")"
check "build uses the devkit's compose file" yes "$(contains "$(cat "$DOCKER_LOG")" "--project-directory $root -f $root/docker-compose.yml")"
touch "$work/my-module/gradlew"
devkit "$work/my-module" gradle tasks > /dev/null
check "Gradle runs through the module's wrapper" yes "$(contains "$(cat "$DOCKER_LOG")" "./gradlew --no-daemon tasks")"
check "build refuses a folder that is no module" yes "$(contains "$(devkit "$work" build)" "not inside a module folder")"
check "undeploy refuses a module that is not deployed" yes "$(contains "$(devkit "$work/my-module" undeploy)" "is not deployed")"
check "unknown commands are refused" yes "$(contains "$(devkit "$work" nonsense)" "unknown command")"
devkit "$work/my-module" build > /dev/null
check "Ignition 8 builds with Java 17" yes "$(contains "$(cat "$DOCKER_LOG")" "JAVA_HOME=/opt/java/openjdk")"

# --- Ignition 2027
IGNITION_2027_VERSION=2027.2.0-beta5 devkit "$work" new next --ignition 2027 > /dev/null
check "--ignition 2027 uses the 2027 setting" "ignitionVersion=2027.2.0-beta5" "$(grep ^ignitionVersion "$work/next/gradle.properties")"
check "2027 builds with Java 25" yes "$(contains "$(cat "$DOCKER_LOG")" "JAVA_HOME=/opt/java/25")"
devkit "$work" gateway start 2027 > /dev/null
check "2027 has its own gateway" yes "$(contains "$(cat "$DOCKER_LOG")" "up -d gateway-2027")"
check "2027 has its own data" 1 "$(grep -c -- '- gateway-2027-data:/usr/local/bin/ignition/data' docker-compose.yml)"
check "unknown gateways are refused" yes "$(contains "$(devkit "$work" gateway start 9)" "unknown gateway")"
output="$(cd "$work" && PATH="$tmp/bin:$PATH" IGNITION_VERSION=2027.2.0 "$root/devkit" gateway start 2>&1)"
check "the Ignition 8 gateway refuses 2027" yes "$(contains "$output" "IGNITION_VERSION is for Ignition 8")"

devkit "$work" new parts --with designer --with perspective > /dev/null
check "--with adds parts" "yes yes" "$(contains "$(ls "$work/parts")" designer) $(contains "$(ls "$work/parts")" web)"

# --- The signing certificate, in a copy of the devkit so its certs/ stays out of this
copy="$tmp/copy"
mkdir "$copy"
cp -r devkit scripts docker-compose.yml .env.example "$copy"
cert() { env -u CERT_PASSWORD PATH="$tmp/bin:$PATH" "$copy/devkit" cert < /dev/null 2>&1; }
output="$(cert)"
check "cert creates a certificate" "yes yes" "$(exists copy/certs/module-signing.p12) $(exists copy/certs/module-signing.chain.p7b)"
check "cert leaves no unprotected key" no "$(exists copy/certs/module-signing.key.pem)"
check "the keystore is private" -rw------- "$(find "$copy/certs/module-signing.p12" -perm 600 -exec echo -rw------- \;)"
before="$(cksum "$copy/certs/module-signing.p12")"
output="$(cert)"
check "cert shows an existing certificate" yes "$(contains "$output" "Ignition Module Dev Signing")"
check "cert keeps an existing certificate" "$before" "$(cksum "$copy/certs/module-signing.p12")"
output="$(cd "$work/my-module" && CERT_PASSWORD=wrong-one PATH="$tmp/bin:$PATH" "$copy/devkit" sign 2>&1 < /dev/null)"
check "sign refuses a wrong password" yes "$(contains "$output" "CERT_PASSWORD is not the password")"
rm "$copy/certs/module-signing.chain.p7b"
check "an incomplete certificate is not overwritten" yes "$(contains "$(cert)" "has only one")"
rm -r "$copy/certs"
# script(1) gives the command a terminal to ask its questions on.
if script -qec true /dev/null > /dev/null 2>&1; then
  printf 'Acme Inc\nshort\nsecret-one\nsecret-two\nsecret-one\nsecret-one\n' \
    | env -u CERT_PASSWORD script -qec "'$copy/devkit' cert" /dev/null > "$tmp/asked"
  check "cert asks for a name" yes "$(contains "$(cert)" "Acme Inc")"
  check "cert asks again for a short or mistyped password" "yes yes" \
    "$(contains "$(cat "$tmp/asked")" "at least 6") $(contains "$(cat "$tmp/asked")" "are different")"
  check "cert uses the chosen password" yes \
    "$(openssl pkcs12 -in "$copy/certs/module-signing.p12" -passin pass:secret-one -nokeys -noout 2> /dev/null && echo yes)"
fi

# --- The Claude Code skill
skill=plugin/skills/ignition-module
unknown=""
while read -r command; do
  devkit "$work" "$command" x 2>&1 | grep -q "unknown command" && unknown="$unknown $command"
done < <(grep -rhoE '`devkit [a-z]+|^devkit [a-z]+' "$skill" | awk '{ print $2 }' | sort -u)
check "the skill only names commands that exist" "" "$unknown"
check "the skill names every part" "" \
  "$(for part in designer perspective scripting gateway-page; do grep -q "^| \`$part\`" "$skill/SKILL.md" || echo "$part"; done)"
# An unquoted YAML value ends at ": " or " #". GitHub shows an error for it.
check "the skill's front matter is valid YAML" "" \
  "$(awk '/^---$/ { n++; next } n == 1 { sub(/^[a-z-]+: /, ""); if (/: | #|:$/) print }' "$skill/SKILL.md")"
check "the plugin is published" ignition-module "$(jq -r '.plugins[0].name' .claude-plugin/marketplace.json)"
check "the plugin and skill have the same name" "ignition-module ignition-module" \
  "$(jq -r .name plugin/.claude-plugin/plugin.json) $(sed -n 's/^name: //p' "$skill/SKILL.md")"

# --- Installing
make -s install INSTALL_DIR="$tmp/installed" > /dev/null
check "install links the command" "$root/devkit" "$(readlink "$tmp/installed/devkit")"

# --- Commit messages
repo="$tmp/repo"
git init -q "$repo"
commit() {
  git -C "$repo" -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false \
    commit -q --allow-empty --cleanup=verbatim -m "$1"
}
accepts() { # <message>
  commit "$1"
  if (cd "$repo" && "$root/scripts/check-commits.sh" HEAD~1..HEAD) > /dev/null 2>&1; then echo yes; else echo no; fi
}
long="$(printf 'x%.0s' {1..80})"
commit "chore: start"
check "accepts a subject alone" yes "$(accepts "fix: a bug")"
check "accepts scope, ! and body" yes "$(accepts $'feat(api)!: add a thing\n\nWhy.')"
check "accepts a long URL" yes "$(accepts $'docs: link\n\n'"https://example.com/$long")"
check "refuses a subject without a type" no "$(accepts "Fix a bug")"
check "refuses a long subject" no "$(accepts "fix: $long")"
check "refuses a full stop" no "$(accepts "fix: a bug.")"
check "refuses a body on line 2" no "$(accepts $'fix: a bug\nWhy.')"
check "refuses a long body line" no "$(accepts $'fix: a bug\n\n'"a $long")"
check "refuses a co-author trailer" no "$(accepts $'fix: a bug\n\nCo-authored-by: A <a@example.com>')"

echo
if ((failures)); then echo "$failures failed"; exit 1; fi
echo "All tests passed"
