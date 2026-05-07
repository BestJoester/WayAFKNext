#!/usr/bin/env bash
# Patches the installed vesktop-wayafknext-bin to re-assert AFK state on gateway reconnect.
# This fixes "Always send push notifications" stopping after Discord reconnects.
#
# Run after every vesktop-wayafknext-bin update.
#
# Unlike a naive string-replace, this script dynamically discovers the minified
# variable names so it keeps working across Vencord rebuilds.

set -euo pipefail

RENDERER="/home/joey/.config/vesktop/sessionData/vencordFiles/vencordDesktopRenderer.js"

if [[ ! -f "$RENDERER" ]]; then
    echo "Error: Renderer file not found at $RENDERER"
    exit 1
fi

# Check if already patched
if grep -q 'Gateway reconnected, re-asserting AFK' "$RENDERER"; then
    echo "Already patched!"
    exit 0
fi

# Back up
cp "$RENDERER" "${RENDERER}.bak"

# Use python to dynamically find minified names from stable string literals,
# then inject the flux reconnect handler.
python3 << 'PYEOF'
import re, sys

renderer = "/home/joey/.config/vesktop/sessionData/vencordFiles/vencordDesktopRenderer.js"

with open(renderer, "r") as f:
    content = f.read()

# Find the Set Discord AFK function name.
# Pattern: function XX(e){YY&&console.log("[WayAFKNext] [Util] Set Discord AFK"
m = re.search(r'function (\w+)\(\w+\)\{(\w+)&&console\.log\("\[WayAFKNext\] \[Util\] Set Discord AFK"', content)
if not m:
    print("Error: Could not find Set Discord AFK function", file=sys.stderr)
    sys.exit(1)

afk_fn = m.group(1)     # e.g. Fb, _b
debug_var = m.group(2)   # e.g. Wo, jo
print(f"Found AFK function: {afk_fn}, debug var: {debug_var}")

# Find the start() insertion point.
# Pattern: async start(){if(await XX(ZZ.plugins.WayAFKNext.debug)
# ZZ is the minified plugin-settings namespace (e.g. F, ee) — discover it dynamically.
m2 = re.search(r'async start\(\)\{if\(await \w+\((\w+)\.plugins\.WayAFKNext\.debug\)', content)
if not m2:
    print("Error: Could not find start() insertion point", file=sys.stderr)
    sys.exit(1)

start_str = m2.group(0)
plugins_var = m2.group(1)   # e.g. F, ee
print(f"Found start pattern: {start_str}")
print(f"Found plugins namespace: {plugins_var}")

# Build the flux handler injection
flux_handler = (
    f'flux:{{CONNECTION_OPEN(){{let e={plugins_var}.plugins.WayAFKNext.alwaysSendPushNotifications;'
    f'e&&({debug_var}&&console.log("[WayAFKNext] Gateway reconnected, re-asserting AFK state"),'
    f'{afk_fn}(!0))}}}},'
)

patched = content.replace(start_str, flux_handler + start_str, 1)

with open(renderer, "w") as f:
    f.write(patched)

print("Patch applied successfully! Restart Vesktop for changes to take effect.")
PYEOF

# Verify
if grep -q 'Gateway reconnected, re-asserting AFK' "$RENDERER"; then
    echo "Verified: patch is in place."
else
    echo "Error: Patch failed, restoring backup"
    mv "${RENDERER}.bak" "$RENDERER"
    exit 1
fi
