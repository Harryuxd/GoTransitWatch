#!/usr/bin/env bash
# Batch-import secrets to Fly (stdin NAME=VALUE lines).
#
#   cp .env.fly-import.example .env.fly-import
#   cd live-activity-server && ./scripts/fly-secrets-import.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FILE="${1:-$ROOT/.env.fly-import}"
APP="${FLY_APP:-go-tracker-live-activity}"

if [[ ! -f "$FILE" ]]; then
  echo "Missing $FILE — copy .env.fly-import.example and fill secrets." >&2
  exit 1
fi

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

python3 - "$FILE" > "$TMP" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
values: dict[str, str] = {}

for raw in path.read_text().splitlines():
    line = raw.split("#", 1)[0].strip()
    if not line or "=" not in line:
        continue
    key, _, val = line.partition("=")
    key = key.strip()
    val = val.strip().strip('"').strip("'")
    values[key] = val

p8_path = values.pop("APNS_P8_PATH", "").strip()
if p8_path:
    p8 = Path(p8_path).expanduser()
    values.setdefault("APNS_KEY_ID", p8.stem.removeprefix("AuthKey_"))
    values["APNS_PRIVATE_KEY"] = p8.read_text().strip().replace("\n", "\\n")

for key in sorted(values):
    print(f"{key}={values[key]}")
PY

echo "Importing to Fly app: $APP"
fly secrets import -a "$APP" < "$TMP"
echo "Done. fly secrets list -a $APP"
