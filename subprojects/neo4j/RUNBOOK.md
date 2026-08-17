# subprojects/neo4j RUNBOOK

Incident-response reference for the neo4j-heimdall raft-of-3. Written for a
**support team with no direct Kubernetes rights** — every recovery path
here is git-only (edit, commit, `git push gitops main`) or read-only
(ArgoCD UI, `make status`/`make info`), per this repo's Day-2 layer design.
If a section says escalation is required, that means the fix genuinely
needs `kubectl`/Terraform access and is out of this runbook's scope by
design — see `README.md`'s "Layers" section for why.

This is the *what do I do* document. For *how this is built*, see
`README.md` instead — this file assumes you've read that once already.

Tracking: [k8s.ground-zero.eks-sls9](.) (parent), one child bean per
section below. Each section's `Status` line names its bean.

> ## ⚠ The one irreversible mistake — read this before §2 or §4
>
> **Never run `neo4j-admin unbind`, and never delete a down core's PVC.**
> Per Neo4j's own documentation (confirmed live, [k8s.ground-zero.eks-inh8](.)):
> a core whose cluster state has been unbound can **never** be voted back
> into the cluster, and quorum cannot be restored by adding a "new" member
> — only by an *existing*, never-unbound member rejoining. This turns a
> self-healing situation into a permanent one. It is not a "try again"
> mistake.
>
> **You cannot cause this by following this runbook.** Every recovery path
> here is git-only or read-only — `neo4j-admin unbind` and PVC deletion both
> require `kubectl` access, which this runbook's audience doesn't have.
> Staying inside the GitOps-only toolkit is inherently safe from this
> specific failure mode. This warning exists for the moment you (or someone
> you've escalated to) steps outside it.
>
> **If you escalate to someone with `kubectl` access** (§2's and §4's
> escalation steps may require this): tell them this, first, before
> anything else. A kube-admin without this context is exactly the person
> likely to "helpfully" unbind a stuck-looking core or delete its PVC to
> force a clean rejoin — the two actions guaranteed to make it unrecoverable.

## Quick triage

| Symptom | Likely failure mode | Section |
|---|---|---|
| One core's pod is restarting/not Ready in `make status`; other 2 fine | Single-core crash | [§1](#1-single-core-crash) |
| 2 or 3 cores `NotReady`/`CrashLoopBackOff` at once; queries timing out | Quorum loss | [§2](#2-quorum-loss-2-of-3-cores-down) |
| All 3 cores down, or `make status` shows nothing deployed | Total loss | [§3](#3-total-loss-all-3-down--make-destroy) |
| One core keeps crash-looping *after* a restart; other 2 stay healthy | Corrupted/bad on-disk data | [§4](#4-corrupted-bad-on-disk-data) |
| Everything shows `Healthy`/`Synced`, but one core's data looks stale | Silent raft membership drift | [§5](#5-silent-raft-membership-drift) |
| ArgoCD shows **zero** Applications for neo4j, or the ApplicationSet itself errors | GitOps pipeline broken | [§6](#6-gitops-pipeline-broken-applicationset-cant-reach-gitea) |
| All 3 Applications go `OutOfSync`/`Degraded` right after a git push | Bad Day-2 config push | [§7](#7-bad-day-2-config-push) |
| Pods `Pending` or `OOMKilled` with no obvious raft/data cause | Host resource starvation | [§8](#8-host-resource-starvation) |

---

## 1. Single-core crash

**Status**: done. Self-heal confirmed live via `make verify`. Health-check
audit found and fixed a real gap: the chart's default probes only checked
that TCP port 7687 accepted connections, which a hung-but-listening JVM
would still pass — Kubernetes would never have restarted it. Fixed
2026-08-17 by switching all three probes to `httpGet` against the same
discovery endpoint `verify.sh` already trusts (`values/base.yaml`).
Verified live: pods picked up the new probe config, all 3 Applications
stayed `Synced`/`Healthy` through the resulting rolling restart, data
survived. See [k8s.ground-zero.eks-plk7](.).

- **Detection**: `make status` shows one core's pod not `Running`/`Ready`.
- **Diagnosis**: n/a — this is the case Kubernetes already handles.
- **Recovery**: none needed. The StatefulSet recreates the pod, it
  rejoins raft, and rebinds its existing PVC automatically. No data loss.
- **Escalation**: if the pod doesn't recover on its own within a few
  minutes (allow up to ~3-4 min — the liveness probe's own
  `failureThreshold: 40` × `periodSeconds: 5` window, deliberately
  generous to tolerate JVM GC pauses without false-positive restarts),
  this may actually be [§4](#4-corrupted-bad-on-disk-data) or
  [§8](#8-host-resource-starvation) instead — check those first.

## 2. Quorum loss (2+ of 3 cores down)

**Status**: done. Research finding (confirmed against Neo4j's own docs, then
proven live): this is **not** a separate recovery mechanism from
§1 — it's the *same* self-heal, just needing more members back before raft
can re-elect a leader. Verified live 2026-08-17: killed 2 of 3 cores
simultaneously, confirmed the survivor correctly refused a write
(`not the leader`), waited for both to roll back out via their StatefulSets,
and the cluster recovered fully on its own — same server identities
(rejoined as themselves, not new members), replication confirmed on the
recovered cores, zero data loss. No new automation needed; the existing
Kubernetes/StatefulSet self-heal already covers this. See
[k8s.ground-zero.eks-inh8](.).

- **Detection**: `make status` shows 2+ cores not `Ready`; writes against
  the survivor(s) fail with `08N07: not the leader` (this is the cluster
  correctly protecting itself, not a bug).
- **Diagnosis**: if you can still reach a core, `SHOW SERVERS YIELD name,
  address, state;` shows fewer than 3 `Enabled`. Otherwise, `make status`
  alone is enough — 2+ cores not `Ready` is the signal.
- **Recovery**: do nothing destructive — just wait. Kubernetes brings the
  down pods back via their StatefulSets, they rebind their **existing**
  PVCs, and raft automatically re-forms and re-elects a leader once enough
  members are reachable again. No manual raft/quorum command needed.
- **Escalation**: see the ⚠ warning at the top of this file before touching
  anything — it's exactly this scenario the warning exists for. If a down
  core's data is genuinely lost (not just offline), this isn't a
  quorum-loss recovery anymore — treat it as [§4](#4-corrupted-bad-on-disk-data)
  for that one core, or as [§3](#3-total-loss-all-3-down--make-destroy) if
  you can no longer trust any survivor's data.

## 3. Total loss (all 3 down / `make destroy`)

**Status**: done. `make recover` exercised end-to-end live for the first
time, 2026-08-17: `make backup` → `make -C subprojects/neo4j destroy`
(genuine namespace + PVC deletion) → `recover.sh`. Found and fixed two real
bugs the script's own "first cut, never tested" caveat had warned about —
neither is hypothetical, both reproduced live:
1. `CREATE DATABASE neo4j OPTIONS { existingData: 'use' }` alone is
   rejected by a clustered Neo4j with `51N41: ... expecting either
   existingDataSeedServer or seedURI to be present` — a cluster (unlike
   standalone) must be told *which* server's restored on-disk copy to seed
   the others from. Fixed: `recover.sh` now resolves the seed pod's
   `serverId` via `SHOW SERVERS` and passes `existingDataSeedServer`.
2. `DROP DATABASE neo4j;` (no `IF EXISTS`) made a retry after any failed
   recovery attempt fail immediately on that same step, since the first
   attempt had already dropped it. Fixed: added `IF EXISTS`.

After both fixes, a second live run restored all 3 cores from a single
host-side backup and came back with `SHOW DATABASE neo4j` reporting
`online` cluster-wide, with the pre-destroy data (2 `QuorumTestMarker`
nodes) present and identical on all 3 cores. See
[k8s.ground-zero.eks-4qgs](.).

- **Detection**: `make status` shows no cores; namespace may still exist
  but be empty.
- **Diagnosis**: n/a — by definition there's nothing left to diagnose,
  only to restore.
- **Recovery**:
  1. Confirm you have a backup: `ls ~/.local/share/floci-eks/neo4j-heimdall-backups/`
     (or wherever `ND_BACKUP_DIR` points) — each timestamped subdirectory
     holds one `neo4j-admin`-produced `.backup` artifact from `make backup`.
     There is no scheduled/automatic backup in this lab — if the newest one
     predates the loss by more than you can tolerate, say so when you
     escalate/report this.
  2. Run `make -C subprojects/neo4j recover`. This is safe to re-run if it
     fails partway — it always re-runs `make up` first (idempotent), and
     the DB-drop step tolerates "already dropped." To restore a specific
     (non-latest) backup instead of the newest one: `make -C
     subprojects/neo4j recover ARGS=<path-to-backup-dir>`.
  3. It prints a verification command at the end
     (`cypher-shell ... 'MATCH (n) RETURN count(n);'`) — run it and sanity
     check the count against what you'd expect from the backup's age.
- **Escalation**: if `make recover` fails on a step *other* than the two
  fixed above, or the restored data looks wrong, stop and escalate with the
  exact error — don't experiment with `neo4j-admin` commands not in this
  runbook (see the ⚠ warning at the top of this file).

## 4. Corrupted/bad on-disk data

**Status**: TODO — and a known trap: the GitOps-only "remove from
`servers.yaml`, re-add" restart trick does **not** fix this (it rebinds
the same corrupted PVC). See [k8s.ground-zero.eks-y5vs](.).

- **Detection**: TBD
- **Diagnosis**: TBD
- **Recovery**: TBD
- **Escalation**: TBD — see the ⚠ warning at the top of this file first;
  this section will almost certainly involve PVC-level intervention (may
  require kube-admin access — confirm before documenting a GitOps-only
  path that doesn't actually work), which is exactly the danger zone that
  warning covers.

## 5. Silent raft membership drift

**Status**: TODO — detection mechanism (`SHOW SERVERS` or equivalent) is
known to exist and work, full procedure not yet written. See
[k8s.ground-zero.eks-0el6](.).

- **Detection**: TBD
- **Diagnosis**: TBD
- **Recovery**: TBD
- **Escalation**: TBD

## 6. GitOps pipeline broken (ApplicationSet can't reach Gitea)

**Status**: diagnosis steps known from direct live experience
(2026-08-17), write-up pending. See [k8s.ground-zero.eks-1atr](.).
Scope is intentionally narrow — see below.

- **Detection**: ArgoCD shows 0 Applications for neo4j, or `kubectl get
  applicationset heimdall-neo4j -o yaml`'s `.status.conditions` shows an
  error (seen live as `authentication required: Unauthorized` when the
  underlying cause was actually "the repo doesn't exist yet").
- **Diagnosis**: check `make -C cluster-infra/gitops status` first —
  Gitea/ArgoCD's own health, not this file's job to diagnose further.
- **Recovery**: TBD
- **Escalation**: root-causing *why* gitops/Gitea itself is unhealthy is
  `cluster-infra/gitops`'s concern, out of scope here by design.

## 7. Bad Day-2 config push

**Status**: TODO. Expected to be a straightforward git-only fix — needs
live verification before being documented as such. See
[k8s.ground-zero.eks-syog](.).

- **Detection**: TBD
- **Diagnosis**: TBD
- **Recovery**: TBD (expected: `git revert` + `git push gitops main`)
- **Escalation**: TBD

## 8. Host resource starvation

**Status**: partially documented (README's "Resource sizing" section has
the Colima resize command) — symptom-recognition write-up pending. See
[k8s.ground-zero.eks-n6bo](.). Lab-only concern; a real deployment would
want real alerting instead (see `k8s.ground-zero.eks-2f2l`/`vo03`).

- **Detection**: TBD
- **Diagnosis**: TBD
- **Recovery**: bump Colima — `colima stop && colima start --cpu 4 --memory 8`
  (disruptive — stops every container Floci runs).
- **Escalation**: n/a — this one's self-service by design.
