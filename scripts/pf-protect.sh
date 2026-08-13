#!/usr/bin/env bash
# macOS pf backstop for the lab's unfixable exposures.
#
# Floci's child containers (k3s API 6500-6599, ECR registry) publish on
# 0.0.0.0 and cannot be pinned to loopback (checked exhaustively: no CLI
# flag, config file, or documented env var controls this). This appends a
# marked, idempotent block directly into /etc/pf.conf — the actual root
# ruleset pf evaluates — that DROPS inbound TCP to those ports on every
# non-loopback interface, so even though the sockets bind all-interfaces,
# nothing off-host can reach them.
#
# Earlier version of this script loaded the rules into a separate named
# anchor via `pfctl -a`, which is only evaluated if something in the active
# ruleset references it — /etc/pf.conf only references "com.apple/*", so
# that anchor was populated but never attached (confirmed via `pfctl -s
# rules` showing no reference to it, while `pfctl -a ... -s rules` showed
# the rules sitting there, inert). Appending directly to /etc/pf.conf avoids
# that whole class of bug: whoever reloads pf.conf (us, or any other macOS
# feature that touches pf) always gets our rules too, since they're part of
# the file itself, not a dangling reference.
#
# Requires sudo (modifies the host packet filter). Run it yourself:
#   make pf-protect      # load
#   make pf-unprotect    # remove
#
# Loaded rules survive sleep/wake, only a full reboot resets /etc/pf.conf to
# stock. If sudo is friction for you (e.g. an admin-on-demand/PIM flow), see
# `make pf-protect-persist` — a one-time install that reapplies this on
# every boot automatically, no sudo needed again after that.
set -euo pipefail

PFCONF="/etc/pf.conf"
MARK_BEGIN="# BEGIN floci-groundzero-pf-protect (auto-generated, see scripts/pf-protect.sh)"
MARK_END="# END floci-groundzero-pf-protect"
# The child containers Floci publishes on 0.0.0.0 (unfixable): ECR + k3s API.
# The emulator (4566) and ELB listeners (8080-8099) are already loopback-only
# via cluster/floci-compose.yaml, so they need no backstop.
PORTS="5100, 6500:6599"
# Stale artifact from the old (broken) anchor-based version — clean it up if
# present so it doesn't sit around confusing future debugging.
OLD_ANCHOR="floci.groundzero"
OLD_ANCHOR_FILE="/etc/pf.anchors/${OLD_ANCHOR}"

remove_block() {
  sudo sed -i.bak "\%$MARK_BEGIN%,\%$MARK_END%d" "$PFCONF"
}

if [ "${1:-}" = "--remove" ]; then
  remove_block
  sudo pfctl -a "$OLD_ANCHOR" -F all 2>/dev/null || true
  sudo rm -f "$OLD_ANCHOR_FILE"
  sudo pfctl -f "$PFCONF"
  echo "pf backstop removed from $PFCONF; reloaded stock ruleset"
  exit 0
fi

sudo pfctl -a "$OLD_ANCHOR" -F all 2>/dev/null || true
sudo rm -f "$OLD_ANCHOR_FILE"

# Idempotent: drop any previous copy of our block first, so re-running this
# (e.g. on every boot via pf-protect-persist) never duplicates it or leaves
# a stale port list from an earlier version of this script.
remove_block

sudo tee -a "$PFCONF" >/dev/null <<EOF

$MARK_BEGIN
# Blocks Floci's all-interfaces lab ports on any non-loopback interface.
# Loopback traffic (make forward, kubectl, etc.) is unaffected.
#
# ORDER MATTERS: both rules use quick, so pf stops at the FIRST match. The
# loopback exception has to come before the general block, or it never gets
# reached — the block has no interface restriction, so it matches lo0 too,
# and being first+quick it would win over the pass rule every time (this
# broke local kubectl/docker access entirely until this reorder — the
# pfctl -n dry-run check only validates syntax, it can't catch a rule-order
# logic bug like this).
pass  in quick on lo0 proto tcp from any to any port { $PORTS } flags S/SA keep state
block drop in quick proto tcp from any to any port { $PORTS }
$MARK_END
EOF

# Dry-run parse check BEFORE actually loading — pfctl -n doesn't need root
# and doesn't touch the live ruleset, so a bad edit here is caught and
# rolled back instead of leaving /etc/pf.conf broken on disk (as an earlier
# version of this script did: a rule with `quick` in the wrong position
# passed silently through `tee` and only failed at the real `-f` load).
if ! pfctl -n -f "$PFCONF" >/tmp/pf-protect-dryrun.log 2>&1; then
  echo "REFUSING to load — $PFCONF now has a syntax error:" >&2
  cat /tmp/pf-protect-dryrun.log >&2
  echo "rolling back the appended block..." >&2
  remove_block
  exit 1
fi

sudo pfctl -f "$PFCONF" -e 2>/dev/null || sudo pfctl -f "$PFCONF"

# Behavioral self-check: syntax validity says nothing about rule ORDER bugs
# (exactly what broke loopback access previously — both rules were valid,
# quick, and in the wrong order). For any of our ports that already has a
# listener, confirm loopback can still reach it; if not, roll back
# immediately instead of leaving the host cut off from its own containers.
for p in 5100 6500; do
  lsof -nP -iTCP:"$p" -sTCP:LISTEN >/dev/null 2>&1 || continue
  nc -z -w2 127.0.0.1 "$p" 2>/dev/null && continue
  echo "REFUSING — port $p has a listener but is no longer reachable via loopback (rule-order bug?). Rolling back." >&2
  remove_block
  sudo pfctl -f "$PFCONF"
  exit 1
done

echo "pf backstop loaded directly in $PFCONF: lab ports blocked on non-loopback interfaces"
echo "verify: sudo pfctl -s rules   (look for the block/pass lines, not just an anchor reference)"
