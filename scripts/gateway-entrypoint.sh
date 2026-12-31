#!/usr/bin/env bash
# Entrypoint wrapper for the test gateway. On every start it installs the
# modules that `make deploy` staged in gateway-modules/ (mounted at
# /dev-modules) and approves them, then runs the image's own entrypoint.
#
# Staged files, per module:
#   <module id>.modl  the unsigned module
#   <module id>.json  its approval record, in the format of data/modules.json
set -euo pipefail

source_dir="${DEV_MODULES_DIR:-/dev-modules}"
ignition_dir="${IGNITION_INSTALL_LOCATION:-/usr/local/bin/ignition}"
install_dir="$ignition_dir/user-lib/modules"
approvals="$ignition_dir/data/modules.json"
shopt -s nullglob

# Drop copies from an earlier start, so a module removed from gateway-modules/
# is also removed from the gateway.
rm -f "$install_dir"/devkit-*.modl

ids=""
for module in "$source_dir"/*.modl; do
  id="$(basename "$module" .modl)"
  cp "$module" "$install_dir/devkit-$id.modl"
  ids="${ids:+$ids,}$id"
  echo "devkit   | Installing module '$id'"
done

if [[ -n "$ids" ]]; then
  # Ignition reads these only during first-time setup.
  export ACCEPT_MODULE_LICENSES="${ACCEPT_MODULE_LICENSES:+$ACCEPT_MODULE_LICENSES,}$ids"
  export ACCEPT_MODULE_CERTS="${ACCEPT_MODULE_CERTS:+$ACCEPT_MODULE_CERTS,}$ids"

  # After that, approvals live in modules.json.
  records=("$source_dir"/*.json)
  if [[ ! -f "$approvals" || ${#records[@]} -eq 0 ]]; then
    :
  elif ! command -v jq > /dev/null; then
    # The 8.1 image has no jq.
    echo "devkit   | WARNING: no jq in this image; approve the modules in the gateway web UI"
  else
    jq -s 'add' "$approvals" "${records[@]}" > "$approvals.devkit"
    mv "$approvals.devkit" "$approvals"
  fi
fi

exec docker-entrypoint.sh "$@"
