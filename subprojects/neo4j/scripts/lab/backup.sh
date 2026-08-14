#!/usr/bin/env bash
# Online backup of the `neo4j` database from the seed core, then copied OUT of
# the cluster to the host. The in-cluster `backups` PVC survives a pod
# restart or `make down`, but not `make destroy` (namespace deletion) or a
# total loss of the cluster — so it alone is not a disaster-recovery story.
# This host-side copy is what `make recover` restores from.
#
# This stays an imperative script deliberately — `kubectl exec` and `kubectl
# cp` are runtime operations against a live pod, not infrastructure state, so
# there's nothing here for Terraform to declare.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
source "$HERE/lib.sh"
export KUBECONFIG="$ROOT/.kube/config"
ns="$(nd_ns)"; seed="$(nd_seed)"; pod="${seed}-0"

kubectl -n "$ns" get pod "$pod" >/dev/null 2>&1 || { echo "$pod not found — run 'make up'" >&2; exit 1; }

stamp="$(kubectl -n "$ns" exec "$pod" -- date -u +%Y%m%dT%H%M%SZ)"
echo "backing up database 'neo4j' from $pod (online, cluster stays up)..."
# --expand-commands: neo4j.conf has $(...)-style value expansions (resolved by
# the main entrypoint at container start); neo4j-admin needs telling to do the
# same when invoked standalone via exec.
kubectl -n "$ns" exec "$pod" -- neo4j-admin database backup --expand-commands --to-path=/backups neo4j

# The artifact is named <database><neo4j-admin's-own-timestamp>.backup — not
# something we control — so find what was actually just produced rather than
# guessing the filename.
artifact_name="$(kubectl -n "$ns" exec "$pod" -- sh -c 'ls -t /backups/*.backup' | head -1)"
[ -n "$artifact_name" ] || { echo "backup ran but no .backup artifact found in /backups" >&2; exit 1; }

dest="$(nd_backup_dir)/$stamp"
mkdir -p "$dest"
kubectl -n "$ns" cp "$ns/$pod:${artifact_name}" "$dest/$(basename "$artifact_name")"
echo "backup copied to host: $dest/$(basename "$artifact_name")"
echo "(this directory is what 'make recover' restores from — it survives 'make destroy')"
