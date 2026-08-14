# subprojects/neo4j

A 3-core Neo4j Enterprise causal cluster, GitOps-driven: **ArgoCD**
(bootstrapped by [`subprojects/gitops`](../gitops)) continuously reconciles
the Helm release from an in-cluster git server — Terraform doesn't apply the
release directly, and there's no `helm upgrade --install` loop.

This is **lab-only groundwork** for eventually driving real dev/prod EKS
deployments the same way — no dev/prod environments or `values/dev.yaml`
/`values/prod.yaml` exist yet; that's a later phase.

## Who owns what

- **Terraform** (this subproject): `kubernetes_namespace` + `kubernetes_secret`
  (pre-conditions the pods need), and one ArgoCD `Application` object per
  raft core (`neo4j.tf`) — applied via `null_resource` + `local-exec kubectl
  apply`, not the Kubernetes provider's `kubernetes_manifest` resource
  (which would need the `Application` CRD's schema at **plan time**, a
  cross-subproject sequencing hazard since `gitops` is a separate Terraform
  state with no native dependency link to this one).
- **ArgoCD** (`subprojects/gitops`): reconciles each `Application` — a
  **multi-source** spec combining the vendor chart (`https://helm.neo4j.com/neo4j`)
  with this subproject's own `values/base.yaml` + `values/lab.yaml`, read
  from the in-cluster Gitea repo (`ref: values` source). `syncPolicy.automated.prune`
  is on; `selfHeal` is deliberately left off (see "Confirmed in practice"
  below for why it's likely safe to enable, and what to check first).
- **You**: `make up`/`make down`/`make sync` in this subproject, and `git
  commit`/`git push gitops main` to actually change what's deployed (see
  "Day-2 workflow" below).

## What's still imperative, on purpose (`scripts/lab/*.sh`)

These are runtime *operations* against a live pod, not state declarations,
regardless of who applies the Helm release:

- `verify.sh` — kill a pod, assert the StatefulSet self-heals and no data
  was lost.
- `backup.sh` / `recover.sh` — `neo4j-admin`/`cypher-shell` exec'd into a
  pod, plus `kubectl cp` to/from the host. `recover.sh` is a **first cut**:
  synthesized from Neo4j's documented restore procedures, checked against
  current docs but not yet exercised end-to-end in this repo — run a real
  drill before trusting it in an actual incident.
- `forward.sh` — a long-running `kubectl port-forward` loop.

These scripts call `make up`/`make down` as black boxes when they need to
re-provision — both keep behaving the same from their point of view (3/3
StatefulSets ready after `up`; workload gone/data kept after `down`).

## Portability: what travels, what doesn't

This subproject's reusable payload — the content a real dev/prod gitops repo
would adopt, per an already-running ArgoCD pointed at it — is `values/*.yaml`
(+ future per-environment overlays), the chart reference/version, and
`manifests/application.yaml.tftpl` as a reference for the Application shape
an external ArgoCD needs (see the open issue on replacing this per-core
Terraform template with an ApplicationSet, and the issue documenting the
external-ArgoCD prerequisite contract).

Everything else here — `neo4j.tf`/`namespace.tf`/`providers.tf` (this lab's
own Terraform-applies-directly-to-the-cluster bootstrap, standing in for a
platform team that doesn't exist in this lab) and everything under
`scripts/lab/` (ALB exposure via `subprojects/elbv2`, laptop-driven
backup/recover, the self-heal test harness) — is Floci-lab operational
tooling. None of it is meant to be copied into a real deployment: a real
platform already has its own namespace/secret/Application provisioning, a
real ALB/Ingress controller, and its own backup/recovery strategy (see the
prod backup/recovery runbook issue — that's real-deployment backup, and it's
explicitly a different, real design, not a portable version of `backup.sh`).

`scripts/lib.sh` (top-level, outside `scripts/lab/`) is a middle case: its
helpers (`nd_ns`, `nd_servers`, `nd_chart_version`, etc.) mirror
`variables.tf`'s defaults with no Floci-specific literals. They're not part
of the portable payload either — a real deployment defines its own
equivalents — but they're kept separate from `scripts/lab/`'s Floci-only
additions (`nd_http_listen`, `nd_backup_dir`, layered on top in
`scripts/lab/lib.sh`) so the boundary is visible at a glance.

## One-time bootstrap sequence

**This lab is destroyed and recreated often** (`make cluster-recreate` at
the repo root) — this sequence is what gets a clean cluster back to "ArgoCD
reconciling Neo4j," and is the thing to re-run after every recreate (after
first restoring the k3s volume backup, if one was taken — see
[`subprojects/gitops`'s README](../gitops/README.md#durability-across-a-total-cluster-recreation)).

```bash
# 1. Cluster substrate (repo root)
make cluster-up

# 2. If a Neo4j workload from a prior revision of this subproject is still
#    running Terraform-applied helm_release resources directly, remove it
#    first (data/backups PVCs survive):
make -C subprojects/neo4j down

# 3. Bring up the GitOps controllers (Gitea + ArgoCD)
make -C subprojects/gitops deps
make -C subprojects/gitops up

# 4. Expose Gitea to the laptop over the ALB
make -C subprojects/elbv2 apply

# 5. One-time: push this monorepo into Gitea (idempotent to re-run)
make -C subprojects/gitops bootstrap-repo

# 6. Apply the ArgoCD Application objects and wait for sync + raft formation
make -C subprojects/neo4j up

# 7. Confirm
make -C subprojects/neo4j status   # 3/3 Applications Synced, 3/3 StatefulSets Ready
make -C subprojects/neo4j verify    # full marker-replication + self-heal + ALB check
```

Step 6 works because the chart/values/release-name are byte-identical to
whatever was running before — new StatefulSets re-bind to the **same** PVC
names, so raft data survives the gap between steps 2 and 6, the same way a
plain `down && up` always has.

## Day-2 workflow (after bootstrap)

1. Edit `values/lab.yaml` (or `values/base.yaml`) in your normal working copy.
2. `git add subprojects/neo4j/values/lab.yaml && git commit -m "..."`.
3. `git push gitops main`.
4. Either wait for ArgoCD's default poll interval to pick it up (`prune` is
   on), or force it now: `make sync` (wraps `kubectl annotate application ...
   argocd.argoproj.io/refresh=hard`).
5. `make status` to watch convergence.

No `terraform apply` is involved in this loop — that's the point of the
handoff; Terraform's job stopped at "the `Application` object exists and
points at the right repo/paths."

## Use

```bash
make deps     # install terraform if missing
make up       # apply the Application objects, wait for ArgoCD sync + raft formation
make status   # pods/services/statefulsets/PVCs + ArgoCD Application sync status + terraform state
make sync     # force ArgoCD to re-check git now instead of waiting for its poll interval
make down     # cascade-delete via ArgoCD — KEEP data+backups PVCs
make destroy  # terraform destroy (everything) — deletes the namespace + all data

# lab-only (scripts/lab/) — see "Portability" below
make expose   # add the HTTP browser (neo4j-server-1) to the ALB
make open     # open the neo4j browser (ALB) in the default browser
make forward  # port-forward 7474 (browser) + 7687 (bolt) to the seed core
make verify   # write+replicate a marker, kill one core (self-heal), down/up, check ALB
make backup   # online backup of the 'neo4j' database, copied to the host
make recover  # DR runbook: rebuild 'neo4j' on a fresh cluster from the latest host backup
```

Default auth is `neo4j / labpassword` (`kubernetes_secret.neo4j_auth` in
`namespace.tf`). HTTP browser: `http://127.0.0.1:8083/browser/`.

`make status` intentionally doesn't run `helm list` — ArgoCD renders the
chart via `helm template` and applies plain manifests, it does not `helm
install`/`upgrade`, so releases never appear in `helm list` once ArgoCD owns
them. `kubectl -n argocd get application` is the source of truth now.

## Resource sizing

This host's Colima VM is capped at **2 CPU / 2GiB** total, shared with k3s
itself and everything else Floci runs. 3 Enterprise cores is a lot to ask of
that. `values/lab.yaml` sizes each core down to a 512Mi heap / 256Mi
pagecache / 2Gi memory limit specifically to fit — this proves the cluster
forms, replicates, and self-heals; it is not a performance test. If pods sit
`Pending` or get `OOMKilled`, bump Colima's memory first (disruptive — stops
every container Floci runs):

```bash
colima stop && colima start --cpu 4 --memory 8
```

## Licensing

Runs with `neo4j.acceptLicenseAgreement: eval` (see `values/lab.yaml`) — no
real Enterprise license key, evaluation/lab use only. Before pointing this
at anything beyond this lab, get a real commercial key and switch to
`acceptLicenseAgreement: "yes"` with the key mounted via the chart's
`licenses` volume — never commit it.

## Data lifecycle — two different guarantees

- **Pod/node loss (minority of cores):** self-heals automatically. Raft
  re-elects, the StatefulSet reschedules the pod, it rejoins the cluster on
  its own — no data loss, no manual step. `make verify` kills `neo4j-server-3`'s
  pod and asserts this.
- **Total loss (quorum gone, or `make destroy`):** raft *cannot* self-heal
  from this — Neo4j's own docs are direct: "you must create a new cluster
  and restore the databases." That's what `make backup` / `make recover`
  are for. `make down` keeps every core's `data`/`backups` PVC, so a routine
  `down && up` never needs this path.

## Confirmed in practice

Empirically verified against a live Floci lab (not just designed):

- ArgoCD's health check tracks `Progressing` (not `Degraded`) throughout the
  multi-minute window before all 3 raft members exist and `minimumClusterSize: 3`
  is satisfied — `selfHeal` is still left off out of caution, but nothing
  observed so far argues against enabling it.
- `repo-server`'s in-cluster reachability to Gitea, and its egress to
  `https://helm.neo4j.com` from inside the k3s pod network, both work with
  no extra networking configuration.
- A full `down` → `up` cycle preserves data correctly (this required a real
  fix: `down` must remove the `Application` objects from Terraform *state*,
  not just the cluster, via `terraform destroy -target` — `null_resource`
  has no drift detection, so a plain `kubectl delete` left Terraform
  thinking they still existed, and a subsequent `up` did nothing).
