#!/usr/bin/env bash
# Copy a built module into gateway-modules/, with the approval record the test
# gateway needs to load it. Prints the module ID.
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 ]]; then
  echo "Usage: $0 <module_dir> [staging_dir]" >&2
  exit 1
fi

module_dir="$1"
staging_dir="${2:-gateway-modules}"
props_file="$module_dir/gradle.properties"

if [[ ! -f "$props_file" ]]; then
  echo "Error: '$props_file' not found." >&2
  exit 1
fi

module_id="$(sed -n 's/^moduleId=//p' "$props_file" | tail -n 1)"
license_file="$module_dir/$(sed -n 's/^moduleLicense=//p' "$props_file" | tail -n 1)"
if [[ ! "$module_id" =~ ^[a-zA-Z0-9_.-]+$ ]]; then
  echo "Error: moduleId '$module_id' in '$props_file' is missing or invalid." >&2
  exit 1
fi
if [[ ! -f "$license_file" ]]; then
  echo "Error: license file '$license_file' not found." >&2
  exit 1
fi

shopt -s nullglob
built=("$module_dir"/build/*.unsigned.modl)
if [[ ${#built[@]} -ne 1 ]]; then
  echo "Error: expected one '*.unsigned.modl' in '$module_dir/build', found ${#built[@]}. Run 'make module-build' first." >&2
  exit 1
fi

# Ignition identifies an accepted license by the CRC32 of its file. gzip stores
# that checksum in the first four of its last eight bytes, little-endian.
license_crc="$(gzip -c "$license_file" | tail -c 8 | od -An -tu1 -N4 \
  | awk '{ printf "%.0f", $1 + $2 * 256 + $3 * 65536 + $4 * 16777216 }')"

mkdir -p "$staging_dir"
cp "${built[0]}" "$staging_dir/$module_id.modl"
cat > "$staging_dir/$module_id.json" <<EOF2
{
  "$module_id": {
    "filename": "/usr/local/bin/ignition/user-lib/modules/devkit-$module_id.modl",
    "onStartup": "enabled",
    "certFingerprint": "",
    "licenseAgreementHash": $license_crc
  }
}
EOF2
chmod 644 "$staging_dir/$module_id.modl" "$staging_dir/$module_id.json"

echo "$module_id"
