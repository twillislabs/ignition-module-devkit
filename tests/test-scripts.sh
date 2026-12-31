#!/usr/bin/env bash
# Tests for the devkit's scripts. Needs make and jq; no network or containers.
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

# --- "latest" skips betas, release candidates, snapshots and 2027.x
mkdir -p "$tmp/bin"
cat > "$tmp/bin/curl" <<'EOF2'
#!/usr/bin/env bash
echo '<latest>2027.2.0-beta5</latest>
<release>2027.2.0-beta5</release>'
for v in 8.1.57 8.3.9 8.3.11 8.3.10 8.3.12-rc1 8.3.12-SNAPSHOT 2027.2.0-beta5 2027.2.0; do
  echo "<version>$v</version>"
done
EOF2
chmod +x "$tmp/bin/curl"
PATH="$tmp/bin:$PATH" ./scripts/scaffold-module.sh "$tmp/mod" com.example.test Test com.example.test latest > /dev/null
check "latest is the newest final 8.x" "ignitionVersion=8.3.11" "$(grep ^ignitionVersion "$tmp/mod/gradle.properties")"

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
check "gateway ports on 127.0.0.1" 2 "$(grep -cE '^ +- "127\.0\.0\.1:[0-9]+:[0-9]+"' docker-compose.yml)"
check "no ports on all interfaces" 0 "$(grep -cE '^ +- "[0-9]+:[0-9]+"' docker-compose.yml)"

echo
if ((failures)); then echo "$failures failed"; exit 1; fi
echo "All tests passed"
