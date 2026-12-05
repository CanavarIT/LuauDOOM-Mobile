#!/usr/bin/env bash
# Upload a .rbxlx to your Roblox place through Open Cloud and wait for the result.
#
# Usage:
#   export KEY='your-open-cloud-api-key'   # permissions: universe-places:write, universe:publish
#   export PLACE=1234567890                # Place ID of an experience you own
#   bash scripts/upload.sh dist/LuauDOOM-Mobile.rbxlx
#
# WARNING: this REPLACES the whole content of the place. Use a dedicated experience.

if [ -z "$KEY" ] || [ -z "$PLACE" ]; then
  echo "Set KEY and PLACE first (see the header of this script)."
  exit 1
fi

FILE="$1"
[ -f "$FILE" ] || { echo "File not found: $FILE"; exit 1; }

RESPONSE=$(curl -s --location --request PATCH "https://apis.roblox.com/assets/v1/assets/$PLACE" \
  --header "x-api-key: $KEY" \
  --form "request={\"assetId\": $PLACE, \"assetType\": \"Place\", \"published\": true}" \
  --form "fileContent=@$FILE;type=application/xml")

OP=$(echo "$RESPONSE" | sed -n 's/.*"operationId":"\([^"]*\)".*/\1/p')
[ -n "$OP" ] || { echo "Upload failed: $RESPONSE"; exit 1; }
echo "Operation: $OP"

for i in $(seq 1 40); do
  sleep 3
  STATUS=$(curl -s --header "x-api-key: $KEY" "https://apis.roblox.com/assets/v1/operations/$OP")
  if echo "$STATUS" | grep -q '"done":true'; then
    if echo "$STATUS" | grep -q '"error"'; then
      echo "FAILED: $STATUS"
      exit 1
    fi
    echo "DONE: published. $(echo "$STATUS" | sed -n 's/.*"revisionId":"\([^"]*\)".*/revision \1/p')"
    exit 0
  fi
  echo "waiting... ($i)"
done
echo "Timed out; check the operation manually: $OP"
exit 1
