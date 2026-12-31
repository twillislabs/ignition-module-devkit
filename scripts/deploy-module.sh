#!/usr/bin/env bash
# Stage a built module, restart its test gateway with it and check it started.
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "Usage: $0 <module_dir> [gateway|gateway-2027]" >&2
  exit 1
fi

service="${2:-gateway}"
case "$service" in
  gateway) staging_dir=gateway-modules port=18088 ;;
  gateway-2027) staging_dir=gateway-modules/2027 port=18089 ;;
  *)
    echo "Error: unknown gateway '$service'." >&2
    exit 1
    ;;
esac

timeout_seconds="${DEPLOY_TIMEOUT:-180}"
module_id="$("$(dirname "$0")/stage-module.sh" "$1" "$staging_dir")"

gateway_logs() {
  docker compose --profile gateway logs --no-log-prefix "$service" 2>&1
}

# Recreating the container keeps the gateway's data volume.
docker compose --profile gateway up -d --force-recreate "$service"

echo "Waiting for the gateway to start '$module_id'..."
deadline=$((SECONDS + timeout_seconds))
while ((SECONDS < deadline)); do
  logs="$(gateway_logs)"
  if grep -qF "Starting up module '$module_id'" <<< "$logs"; then
    echo "Module '$module_id' started. Gateway: http://localhost:$port"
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
