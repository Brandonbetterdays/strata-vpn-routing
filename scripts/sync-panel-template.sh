#!/usr/bin/env bash
# Sync the Xray subscription template from the `release` branch into the PasarGuard panel.
# Runs on the panel server (cron). Only `release` is used: CI publishes there only after
# `xray run -test` passed with this template, so a broken template never reaches the panel.
#
# Config: /etc/strata/sync-template.env (chmod 600), for example:
#   PANEL_URL=http://127.0.0.1:8000
#   API_KEY=...            # PasarGuard API key (Settings → API keys), header X-Api-Key
#   TEMPLATE_ID=1          # id of the xray_subscription template in client_templates
# Optional: SOURCE_URL (default: release branch on raw.githubusercontent.com)
set -euo pipefail

CONF=${SYNC_TEMPLATE_CONF:-/etc/strata/sync-template.env}
# shellcheck disable=SC1090
. "$CONF"
: "${PANEL_URL:?}" "${API_KEY:?}" "${TEMPLATE_ID:?}"
SOURCE_URL=${SOURCE_URL:-https://raw.githubusercontent.com/Brandonbetterdays/strata-vpn-routing/release/subscription-template.json}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

curl -fsS --retry 3 --max-time 30 -o "$tmp/new.json" "$SOURCE_URL"
python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["routing"]["rules"] and d["outbounds"]' "$tmp/new.json"

curl -fsS --max-time 30 -H "X-Api-Key: $API_KEY" "$PANEL_URL/api/client_template/$TEMPLATE_ID" -o "$tmp/cur.json"

rc=0
python3 -I - "$tmp/cur.json" "$tmp/new.json" "$tmp/body.json" <<'PY' || rc=$?
import json, sys
cur = json.load(open(sys.argv[1]))
if cur.get("template_type") != "xray_subscription":
    sys.exit(f"template {cur.get('id')} is {cur.get('template_type')}, not xray_subscription")
new = open(sys.argv[2]).read()
if json.loads(cur["content"]) == json.loads(new):
    print("template unchanged")
    sys.exit(3)
json.dump({"content": new}, open(sys.argv[3], "w"))
PY
[ "$rc" = 3 ] && exit 0
[ "$rc" = 0 ] || exit "$rc"

cp "$tmp/cur.json" "/var/backups/strata-template-$(date -u +%Y%m%d%H%M%S).json" 2>/dev/null || true
curl -fsS --max-time 30 -X PUT -H "X-Api-Key: $API_KEY" -H "Content-Type: application/json" \
  --data @"$tmp/body.json" "$PANEL_URL/api/client_template/$TEMPLATE_ID" >/dev/null
echo "template $TEMPLATE_ID updated from $SOURCE_URL"
