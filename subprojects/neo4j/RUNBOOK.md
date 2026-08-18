# subprojects/neo4j RUNBOOK

Incident-response reference for the neo4j-heimdall raft-of-3. Written for a **support team with no direct Kubernetes rights** — every recovery path here is git-only (edit, commit, `git push gitops main`) or read-only (ArgoCD UI, `make status`/`make info`), per this repo's Day-2 layer design. If a section says escalation is required, that means the fix genuinely needs `kubectl`/Terraform access and is out of this runbook's scope by design — see `README.md`'s "Layers" section for why.

This is the *what do I do* document. For *how this is built*, see `README.md` instead — this file assumes you've read that once already.

Tracking: [k8s.ground-zero.eks-sls9](.) (parent), one child bean per section below. Each section's `Status` line names its bean.

> ## ⚠ The one irreversible mistake — read this before §2 or §4
>
> **Never unbind or PVC-wipe a core while it's needed to *restore* quorum.** Per Neo4j's own documentation (confirmed live, [k8s.ground-zero.eks-inh8](.)): a core whose cluster state has been unbound can **never** be voted back into the cluster, and quorum cannot be restored by adding a "new" member — only by an *existing*, never-unbound member rejoining. If 2+ of 3 cores are down ([§2](#2-quorum-loss-2-of-3-cores-down)), the down cores are exactly what's needed to restore quorum — unbinding/wiping any of them turns a self-healing situation into a permanent one. It is not a "try again" mistake.
>
> **This is *not* the same as replacing one already-redundant core** ([§4](#4-corrupted-bad-on-disk-data)). When the *other* 2 cores already hold quorum on their own, wiping the third's PVC and letting it rejoin as a brand-new server is Neo4j's own documented fix for a corrupted core — confirmed live, 2026-08-17, [k8s.ground-zero.eks-y5vs](.): the fresh core got a new `serverId`, needed `ENABLE SERVER`/`DROP SERVER` to join cleanly, then caught up via raft with zero data loss. The distinction that matters: is this core *one of the votes needed to reach quorum right now*, or is quorum already held without it? Unbind/wipe is only ever safe in the second case.
>
> **You cannot cause either version of this by following this runbook.** Every recovery path here is git-only or read-only — `neo4j-admin unbind` and PVC deletion both require `kubectl` access, which this runbook's audience doesn't have. Staying inside the GitOps-only toolkit is inherently safe from this failure mode. This warning exists for the moment you (or someone you've escalated to) steps outside it.
>
> **If you escalate to someone with `kubectl` access** (§2's and §4's escalation steps require this): tell them which case you're in — quorum already lost (§2, hands off the down cores) or quorum still held (§4, safe to wipe/replace the one bad core) — before anything else. A kube-admin without this context is exactly the person likely to "helpfully" unbind or wipe the wrong core at the wrong time.

## Quick triage

| Symptom                                                                           | Likely failure mode          | Section                                                         |
|-----------------------------------------------------------------------------------|------------------------------|-----------------------------------------------------------------|
| One core's pod is restarting/not Ready in `make status`; other 2 fine             | Single-core crash            | [§1](#1-single-core-crash)                                      |
| 2 or 3 cores `NotReady`/`CrashLoopBackOff` at once; queries timing out            | Quorum loss                  | [§2](#2-quorum-loss-2-of-3-cores-down)                          |
| All 3 cores down, or `make status` shows nothing deployed                         | Total loss                   | [§3](#3-total-loss-all-3-down--make-destroy)                    |
| One core keeps crash-looping *after* a restart; other 2 stay healthy              | Corrupted/bad on-disk data   | [§4](#4-corrupted-bad-on-disk-data)                             |
| Everything shows `Healthy`/`Synced`, but one core's data looks stale              | Silent raft membership drift | [§5](#5-silent-raft-membership-drift)                           |
| ArgoCD shows **zero** Applications for neo4j, or the ApplicationSet itself errors | GitOps pipeline broken       | [§6](#6-gitops-pipeline-broken-applicationset-cant-reach-gitea) |
| All 3 Applications go `OutOfSync`/`Degraded` right after a git push               | Bad Day-2 config push        | [§7](#7-bad-day-2-config-push)                                  |
| Pods `Pending` or `OOMKilled` with no obvious raft/data cause                     | Host resource starvation     | [§8](#8-host-resource-starvation)                               |

---

## 1. Single-core crash

**Status**: done. Self-heal confirmed live via `make verify`. Health-check audit found and fixed a real gap: the chart's default probes only checked that TCP port 7687 accepted connections, which a hung-but-listening JVM would still pass — Kubernetes would never have restarted it. Fixed 2026-08-17 by switching all three probes to `httpGet` against the same discovery endpoint `verify.sh` already trusts (`values/base.yaml`). Verified live: pods picked up the new probe config, all 3 Applications stayed `Synced`/`Healthy` through the resulting rolling restart, data survived. See [k8s.ground-zero.eks-plk7](.).

- **Detection**: `make status` shows one core's pod not `Running`/`Ready`.
- **Diagnosis**: n/a — this is the case Kubernetes already handles.
- **Recovery**: none needed. The StatefulSet recreates the pod, it rejoins raft, and rebinds its existing PVC automatically. No data loss.
- **Escalation**: if the pod doesn't recover on its own within a few minutes (allow up to ~3-4 min — the liveness probe's own `failureThreshold: 40` × `periodSeconds: 5` window, deliberately generous to tolerate JVM GC pauses without false-positive restarts), this may actually be [§4](#4-corrupted-bad-on-disk-data) or [§8](#8-host-resource-starvation) instead — check those first.

## 2. Quorum loss (2+ of 3 cores down)

**Status**: done. Research finding (confirmed against Neo4j's own docs, then proven live): this is **not** a separate recovery mechanism from §1 — it's the *same* self-heal, just needing more members back before raft can re-elect a leader. Verified live 2026-08-17: killed 2 of 3 cores simultaneously, confirmed the survivor correctly refused a write (`not the leader`), waited for both to roll back out via their StatefulSets, and the cluster recovered fully on its own — same server identities (rejoined as themselves, not new members), replication confirmed on the recovered cores, zero data loss. No new automation needed; the existing Kubernetes/StatefulSet self-heal already covers this. See [k8s.ground-zero.eks-inh8](.).

- **Detection**: `make status` shows 2+ cores not `Ready`; writes against the survivor(s) fail with `08N07: not the leader` (this is the cluster correctly protecting itself, not a bug).
- **Diagnosis**: if you can still reach a core, `SHOW SERVERS YIELD name, address, state;` shows fewer than 3 `Enabled`. Otherwise, `make status` alone is enough — 2+ cores not `Ready` is the signal.
- **Recovery**: do nothing destructive — just wait. Kubernetes brings the down pods back via their StatefulSets, they rebind their **existing** PVCs, and raft automatically re-forms and re-elects a leader once enough members are reachable again. No manual raft/quorum command needed.
- **Escalation**: see the ⚠ warning at the top of this file before touching anything — it's exactly this scenario the warning exists for. If a down core's data is genuinely lost (not just offline), this isn't a quorum-loss recovery anymore — treat it as [§4](#4-corrupted-bad-on-disk-data) for that one core, or as [§3](#3-total-loss-all-3-down--make-destroy) if you can no longer trust any survivor's data.

## 3. Total loss (all 3 down / `make destroy`)

**Status**: done. `make recover` exercised end-to-end live for the first time, 2026-08-17: `make backup` → `make -C subprojects/neo4j destroy` (genuine namespace + PVC deletion) → `recover.sh`. Found and fixed two real bugs the script's own "first cut, never tested" caveat had warned about — neither is hypothetical, both reproduced live:

1. `CREATE DATABASE neo4j OPTIONS { existingData: 'use' }` alone is rejected by a clustered Neo4j with `51N41: ... expecting either existingDataSeedServer or seedURI to be present` — a cluster (unlike standalone) must be told *which* server's restored on-disk copy to seed the others from. Fixed: `recover.sh` now resolves the seed pod's `serverId` via `SHOW SERVERS` and passes `existingDataSeedServer`.
2. `DROP DATABASE neo4j;` (no `IF EXISTS`) made a retry after any failed recovery attempt fail immediately on that same step, since the first attempt had already dropped it. Fixed: added `IF EXISTS`.

After both fixes, a second live run restored all 3 cores from a single host-side backup and came back with `SHOW DATABASE neo4j` reporting `online` cluster-wide, with the pre-destroy data (2 `QuorumTestMarker` nodes) present and identical on all 3 cores. See [k8s.ground-zero.eks-4qgs](.).

- **Detection**: `make status` shows no cores; namespace may still exist but be empty.
- **Diagnosis**: n/a — by definition there's nothing left to diagnose, only to restore.
- **Recovery**:
  1. Confirm you have a backup: `ls ~/.local/share/floci-eks/neo4j-heimdall-backups/` (or wherever `ND_BACKUP_DIR` points) — each timestamped subdirectory holds one `neo4j-admin`-produced `.backup` artifact from `make backup`. There is no scheduled/automatic backup in this lab — if the newest one predates the loss by more than you can tolerate, say so when you escalate/report this.
  2. Run `make -C subprojects/neo4j recover`. This is safe to re-run if it fails partway — it always re-runs `make up` first (idempotent), and the DB-drop step tolerates "already dropped." To restore a specific (non-latest) backup instead of the newest one: `make -C subprojects/neo4j recover ARGS=<path-to-backup-dir>`.
  3. It prints a verification command at the end (`cypher-shell ... 'MATCH (n) RETURN count(n);'`) — run it and sanity check the count against what you'd expect from the backup's age.
- **Escalation**: if `make recover` fails on a step *other* than the two fixed above, or the restored data looks wrong, stop and escalate with the exact error — don't experiment with `neo4j-admin` commands not in this runbook (see the ⚠ warning at the top of this file).

## 4. Corrupted/bad on-disk data

**Status**: done. Confirmed **not** GitOps-only, and confirmed the actual fix, live, 2026-08-17: killed and wiped `neo4j-server-2`'s `data` PVC while the other 2 cores held quorum, then walked the real replace procedure — found two things worth knowing before you (or whoever you escalate to) tries this:

- The GitOps-only "remove from `servers.yaml`, re-add" trick genuinely does **not** fix this — confirmed by first reproducing it: `kubectl delete pvc` raced against the StatefulSet recreating the pod, which rebound to the *same* still-existing PVC before the delete's finalizer released. Data count came back unchanged (still the pre-wipe value). Deletion has to be scaled-down-and-confirmed-gone before scaling back up, or it silently no-ops — see recovery steps below.
- Once the wipe is done correctly, the fresh pod rejoins with a **new** `serverId` — the old one lingers as a dead `Enabled`/`Unavailable` ghost entry in `SHOW SERVERS`. It does **not** auto-join the database; three more admin commands are required before raft catch-up kicks in. All verified working, end to end, with the restored core's data confirmed identical to the other 2 afterward.

- **Detection**: `make status` shows one core repeatedly restarting (`CrashLoopBackOff`, or `Running` but never `Ready`) — specifically *after* it already came up healthy at least once. A core that's never been healthy since creation is more likely [§1](#1-single-core-crash) or a config problem; one that crash-loops *again* after Kubernetes already restarted it is the signal for on-disk corruption, not a transient crash.
- **Diagnosis**: `kubectl -n neo4j-heimdall logs <pod> --previous` for a store/index corruption or "unable to recover" error confirms it (this step alone needs `kubectl` — see escalation). The GitOps `servers.yaml` remove/re-add trick will *not* fix this and shouldn't be tried as a diagnostic — it burns a sync cycle and rebinds the same bad PVC.
- **Recovery** (requires `kubectl` — see escalation; this is what to hand the kube-admin, not something to run yourself): confirm first that the *other* 2 cores are healthy and hold quorum on their own — if not, this is [§2](#2-quorum-loss-2-of-3-cores-down) or [§3](#3-total-loss-all-3-down--make-destroy) instead, and the ⚠ warning above applies. Then, for the one bad core (`<server>` = e.g. `neo4j-server-2`):
  1. `kubectl -n neo4j-heimdall scale statefulset <server> --replicas=0`
  2. `kubectl -n neo4j-heimdall wait --for=delete pod/<server>-0 --timeout=60s`
  3. `kubectl -n neo4j-heimdall delete pvc data-<server>-0 --wait=true --timeout=60s` — **must** complete (PVC actually gone) before the next step, or the new pod races the finalizer and rebinds the corrupted volume instead of getting a fresh one (reproduced live — this is not a hypothetical failure mode).
  4. `kubectl -n neo4j-heimdall scale statefulset <server> --replicas=1`, then `kubectl -n neo4j-heimdall rollout status statefulset/<server>`
  5. `SHOW SERVERS YIELD serverId, name, address, state, health;` (via `cypher-shell` against any healthy core) — the fresh pod appears with a **new** `serverId`, state `Free`. Note it, and note the **old** `serverId` (now a dead `Enabled`/`Unavailable` entry with `address` `NULL`).
  6. `ENABLE SERVER '<new-serverId>';`
  7. `DEALLOCATE DATABASE FROM SERVER '<old-serverId>';` then `DROP SERVER '<old-serverId>';` — clears the dead identity.
  8. `REALLOCATE DATABASES;` — triggers raft to add the new server as a replica; it catches up automatically from the other 2, same mechanism as [§2](#2-quorum-loss-2-of-3-cores-down)'s self-heal, just admin-initiated instead of automatic.
  9. Verify: `SHOW DATABASE neo4j YIELD name, address, currentStatus;` shows `online` for all 3 addresses, and a row-count query against the replaced core matches the other 2.
- **Escalation**: this entire recovery requires `kubectl` access — it is **not achievable through `servers.yaml`/GitOps alone**, full stop. Hand the steps above to a kube-admin. Tell them explicitly: the other 2 cores already hold quorum, so wiping this one core is safe (see the ⚠ warning's distinction) — confirm that's still true before they start.

## 5. Silent raft membership drift

**Status**: done. The scary part of this failure mode is real and was caught on camera, not hypothetical: during [§4](#4-corrupted-bad-on-disk-data)'s live test, the instant the replaced core's pod passed its readiness probe (`Running`, `Ready`, ArgoCD `Synced`/`Healthy` — everything Kubernetes and ArgoCD can see), `SHOW SERVERS` showed it `state: Free` — not actually participating in the database. Neither `make status`'s `kubectl get` output nor ArgoCD had any way to know that. Confirmed, 2026-08-17, [k8s.ground-zero.eks-0el6](.).

- **Detection**: this check needs no `kubectl` — it's a plain read-only Cypher query, runnable from the neo4j Browser at the URL `make info` prints (`http://127.0.0.1:7474/browser/`, already reachable once `make up` has finished — no separate expose/forward step needed), logged in with the credentials `make info` also prints:

  ```cypher
  SHOW SERVERS YIELD name, address, state, health;
  ```

  Expect exactly 3 rows, one per `servers.yaml` entry, all `state: Enabled` and `health: Available`. Anything else — a 4th/stale row, `Free`, `Cordoned`, `Unavailable`, or a `NULL` address — is drift, even if `make status` shows all 3 pods `Running`/`Ready`.
- **Diagnosis**: what the extra `state`/`health` values mean:
  - `Enabled` / `Available`, but `SHOW DATABASE neo4j YIELD address, currentStatus, requestedStatus` shows a mismatch for that address — still catching up (normal right after a restart/replace). Not drift; just wait.
  - `Free` (or missing entirely) — a fresh identity that was never enabled, or was disabled and never re-enabled. This is what the §4 test caught live.
  - `Enabled` / `Unavailable` with `address: NULL` — a dead, stale identity left behind (e.g. from a core that was replaced without the old identity being dropped — see §4). Not itself a live core to fix; it's leftover bookkeeping from a *previous* incident that needs cleaning up so it stops showing as a false alarm.
- **Recovery**: for the `Free`/never-enabled case and the dead-identity case, the fix is the **same Cypher admin commands as [§4](#4-corrupted-bad-on-disk-data)'s steps 6-8** (`ENABLE SERVER`, `DEALLOCATE DATABASE FROM SERVER` + `DROP SERVER` for a dead identity, `REALLOCATE DATABASES`) — and unlike §4's PVC-wipe steps, **these commands alone need no `kubectl` access**. They're plain Cypher against the `system` database, runnable from the same Browser session used for detection above, with the same credentials `make info` already gives this runbook's audience. If the drifted core is otherwise healthy (no corruption, no crash-loop), this is fully GitOps-audience-actionable.
- **Escalation**: this lab's k3s/flannel networking doesn't enforce `NetworkPolicy`, so a true network-partition-style drift (raft ports blocked while the HTTP port 7474 that the readiness probe checks stays reachable) could not be reproduced or verified here — noted honestly as an untested gap, not silently assumed to be covered. If the Cypher fix above doesn't resolve a drifted core, or the same core keeps drifting repeatedly, escalate to a kube-admin to check pod-to-pod networking (raft ports 6000/7000 range) — this is now a networking/CNI question outside what Cypher can fix.

## 6. GitOps pipeline broken (ApplicationSet can't reach Gitea)

**Status**: done. Scope is intentionally narrow (by design, decided earlier this session): diagnosing/fixing *why* Gitea/ArgoCD itself is unhealthy belongs to `cluster-infra/gitops`'s own docs, not here — this section is only "how do I recognize this isn't a neo4j problem, and what's the one common self-service fix." Content below is straight from a real live incident this session (2026-08-17): after a full cluster wipe and rebuild, `make -C subprojects/neo4j up` failed because the Gitea repo the ApplicationSet reads from didn't exist yet (`bootstrap-repo` hadn't been re-run) — and the ApplicationSet's own error was a generic `authentication required: Unauthorized`, giving no hint that "the repo doesn't exist" was the actual cause. See [k8s.ground-zero.eks-1atr](.).

- **Detection**: ArgoCD shows **0** Applications for neo4j (`heimdall-*` never appear), or `make -C subprojects/neo4j up` times out waiting for them. This is your signal to stop looking at neo4j-specific symptoms — the workload manifests aren't even being generated yet.
- **Diagnosis**: `kubectl -n argocd get applicationset heimdall-neo4j -o yaml`'s `.status.conditions` will show an error — don't trust it at face value (it read `authentication required: Unauthorized` for us when the real cause was a missing repo, not a credentials problem). Instead run `make -C cluster-infra/gitops status` first — it's this exact class of problem's own health check (Gitea/ArgoCD reachability), and not this file's job to interpret further.
- **Recovery**: the one common self-service fix, and it's git-only (no `kubectl`): if `cluster-infra/gitops status` shows Gitea/ArgoCD themselves healthy but the repo the ApplicationSet needs is missing (fresh cluster, or Gitea's own storage was reset), run `make -C cluster-infra/gitops bootstrap-repo` — it's idempotent, pushes this repo to the in-cluster Gitea, and auto-creates the repo on first push. This was the actual fix for the live incident described above. For anything else `cluster-infra/gitops status` surfaces, see escalation.
- **Escalation**: root-causing *why* Gitea/ArgoCD itself is unhealthy (beyond "the repo doesn't exist yet") is `cluster-infra/gitops`'s concern — out of scope here by design. Take `cluster-infra/gitops status`'s output there.

## 7. Bad Day-2 config push

**Status**: done. Confirmed live, 2026-08-17, genuinely git-only — pushed two separate deliberately-broken commits (one to `values/base.yaml`, one to `servers.yaml`) and recovered both with `git revert` + push, no `kubectl` at any point. The two failure modes look **very different** in ArgoCD, and recovery has a real, non-obvious latency wrinkle — both matter for correctly recognizing and not panicking over this. See [k8s.ground-zero.eks-syog](.).

- **Detection** — the two cases look nothing alike:
  - **Bad `values/*.yaml` edit** (shared by all 3 releases): all 3 Applications show `SYNC: Unknown` — **not** `OutOfSync`/`Degraded` as might be assumed; ArgoCD can't even render the manifest to compare, so it reports "I don't know," not "it's wrong." `HEALTH` stays whatever it was *before* the bad push (stale, not re-evaluated) — a `Healthy`-looking Application is not proof the last push was good.
  - **Bad `servers.yaml` edit**: the Applications are untouched (still `Synced`/`Healthy` — a broken generator input doesn't retroactively break what's already deployed), but the **ApplicationSet itself** shows `ErrorOccurred: True`. `make status` alone won't show this; check `kubectl -n argocd get applicationset heimdall-neo4j -o yaml`'s `.status.conditions`.
- **Diagnosis**: the same `.status.conditions` read above names the exact file and, for `servers.yaml`, the exact line: e.g. `unable to parse file: error converting YAML to JSON: yaml: line 14: did not find expected '-' indicator`. For a bad `values/*.yaml`, the equivalent lives on each Application's own `.status.conditions` (`ComparisonError`/`failed to parse ...`).
- **Recovery**: `git revert <bad-commit>` + `git push gitops main` — fully git-only, confirmed live for both cases. Two things worth knowing before you trust it's actually fixed:
  1. **A revert only undoes *that* commit's diff — verify the result, don't just trust the command succeeded.** Hit this live: after a second bad commit landed on top of a first, `git revert HEAD` (reverting only the second) landed back on the *first* commit's still-broken content, not the true clean baseline — because that's genuinely what its diff pointed back to. If more than one bad commit has landed, either revert all of them (newest-first) or diff the post-revert file against a known-good copy before considering it fixed.
  2. **Recovery isn't instant even after the correct content is pushed.** For the `servers.yaml`/ApplicationSet case specifically, the fix took **~3 minutes** to clear after the push landed (confirmed via `git ls-remote gitops main` showing the fix commit immediately, but the ApplicationSet's `.status.conditions` staying on the old error for several more reconcile cycles) — this matches ArgoCD's repo-server cache TTL. `make sync` (which force-refreshes Applications) does **not** speed this up — it only touches Applications, not the ApplicationSet's own git generator, which has no equivalent manual-refresh path in this runbook's toolkit. Don't conclude the revert didn't work just because the error is still showing a minute later; wait it out first.
- **Escalation**: n/a — this one's fully self-service, confirmed live for both failure shapes.

## 8. Host resource starvation

**Status**: done. Lab-only concern, deliberately documentation-only per this bean's own scope — real alerting (Prometheus/Grafana-style) would be the right answer for a real dev/prod deployment, but is overkill to build for this single-laptop lab; noted as a call-out for `k8s.ground-zero.eks-2f2l`/`vo03` instead of built here. Found and fixed a real doc-staleness bug while scoping this: `README.md`'s "Resource sizing" section still described the *original* 2 CPU / 2GiB Colima cap as current, when the live VM has actually been running at 4 CPU / 10GiB for a while (confirmed via `colima list`, 2026-08-17) — comfortably above the 1.5 CPU / 6Gi three cores require. Fixed the README to describe the actual current state rather than a stale historical constraint. See [k8s.ground-zero.eks-n6bo](.).

- **Detection**: this masquerades as almost any other failure mode in this runbook — don't let it send you down a raft/data rabbit hole. The actual tell is in `make status`'s existing `kubectl get pods` output, just in a column easy to skim past: `STATUS: Pending` (never scheduled — no node had room) or `STATUS: OOMKilled` in the `RESTARTS`/last-state column (scheduled fine, then killed for exceeding its memory limit). Neither of those strings appears for a genuine raft/crash/corruption problem — those show `CrashLoopBackOff`, `Running` (with the *pod* healthy but raft not), or similar. `Pending`/`OOMKilled` specifically point at the host, not neo4j.
- **Diagnosis**: `kubectl -n neo4j-heimdall describe pod <pod>`'s `Events` section confirms it in plain language — `Insufficient memory` (from the scheduler, for `Pending`) or `OOMKilled` with the exit reason (for a pod that started then got killed). No neo4j-side (Cypher) diagnosis needed or useful here — this is entirely below the database's own view.
- **Recovery**: bump Colima's resources (disruptive — stops every container Floci runs, so warn before running it):

  ```bash
  colima stop && colima start --cpu 4 --memory 10
  ```

  After it restarts, re-run `make -C subprojects/neo4j up` — the previously `Pending`/`OOMKilled` pods should schedule and start cleanly against the larger VM; no data was lost (their PVCs persist across a Colima resize, this only touches the VM's own resource ceiling).
- **Escalation**: n/a — this one's self-service by design, and doesn't require `kubectl` write access, just running the `colima`/`make` commands above from a laptop that has them installed.
