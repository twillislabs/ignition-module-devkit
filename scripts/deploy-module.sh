#!/usr/bin/env bash
# Stage a built module, restart the test gateway with it and check it started.
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <module_dir>" >&2
  exit 1
fi

timeout_seconds="${DEPLOY_TIMEOUT:-180}"
module_id="$("$(dirname "$0")/stage-module.sh" "$1")"

gateway_logs() {
  docker compose --profile gateway logs --no-log-prefix gateway 2>&1
}

# Recreating the container keeps the gateway's data volume.
docker compose --profile gateway up -d --force-recreate gateway

echo "Waiting for the gateway to start '$module_id'..."
deadline=$((SECONDS + timeout_seconds))
while ((SECONDS < deadline)); do
  logs="$(gateway_logs)"
  if grep -qF "Starting up module '$module_id'" <<< "$logs"; then
    echo "Module '$module_id' started. Gateway: http://localhost:18088"
    exit 0
  fi
  # Modules start before the gateway reports RUNNING, so it was not loaded.
  if grep -qF "ContextState = RUNNING" <<< "$logs"; then
    sleep 2
    grep -qF "Starting up module '$module_id'" <<< "$(gateway_logs)" && continue
    break
  fi
  sleep 2
done

echo "Error: the gateway did not start module '$module_id'. Warnings and errors from its log:" >&2
gateway_logs | grep -E '\| (W|E) \[' | tail -n 20 >&2 || true
exit 1
