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

**Status**: TODO — research + decision pending. See
[k8s.ground-zero.eks-inh8](.).

- **Detection**: TBD
- **Diagnosis**: TBD
- **Recovery**: TBD
- **Escalation**: TBD

## 3. Total loss (all 3 down / `make destroy`)

**Status**: partially documented (see README's "Data lifecycle") — the
existing `make backup`/`make recover` scripts exist but `recover.sh` is
flagged as a first cut, not yet exercised end-to-end. See
[k8s.ground-zero.eks-4qgs](.).

- **Detection**: `make status` shows no cores; namespace may still exist
  but be empty.
- **Diagnosis**: n/a — by definition there's nothing left to diagnose,
  only to restore.
- **Recovery**: TBD (validate `make recover` against a real backup first)
- **Escalation**: TBD

## 4. Corrupted/bad on-disk data

**Status**: TODO — and a known trap: the GitOps-only "remove from
`servers.yaml`, re-add" restart trick does **not** fix this (it rebinds
the same corrupted PVC). See [k8s.ground-zero.eks-y5vs](.).

- **Detection**: TBD
- **Diagnosis**: TBD
- **Recovery**: TBD
- **Escalation**: TBD (may require kube-admin PVC deletion — confirm
  before documenting a GitOps-only path that doesn't actually work)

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
