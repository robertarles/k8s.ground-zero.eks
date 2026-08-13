# subprojects/neo4j.declarative

The same 3-core Neo4j Enterprise causal cluster as
[`neo4j.enterprise`](../neo4j.enterprise), but GitOps-driven: **ArgoCD**
(bootstrapped by [`subprojects/gitops`](../gitops)) continuously reconciles
the Helm release from an in-cluster git server, not Terraform and not a
`helm upgrade --install` loop. Same chart (`neo4j/neo4j`), same values
overlays, same namespace shape, same data-lifecycle guarantees — only *what
applies the desired state* changes.

This is **lab-only groundwork** for eventually driving real dev/prod EKS
deployments the same way — no dev/prod environments or `values/dev.yaml`
/`values/prod.yaml` exist yet; that's a later phase.

## Why this exists alongside neo4j.enterprise

`neo4j.enterprise` proved the deployment shape (see its README). An earlier
revision of this subproject proved that shape could be expressed in
Terraform (`helm_release`) instead of a shell loop. This revision takes the
next step: Terraform now only bootstraps *pre-conditions* (namespace,
secret) and hands the actual Helm release off to ArgoCD, so it's reconciled
continuously from git instead of applied on-demand by a human running
`terraform apply`.

## Who owns what now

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
  is on; `selfHeal` is deliberately left off until it's confirmed ArgoCD's
  health check doesn't flag a StatefulSet "Degraded" during the 3-way raft
  formation window (`minimumClusterSize: 3` means no single core reports
  ready alone).
- **You**: `make up`/`make down`/`make sync` in this subproject, and `git
  commit`/`git push gitops main` to actually change what's deployed (see
  "Day-2 workflow" below).

## What's still imperative, on purpose (`scripts/*.sh`)

Unchanged from before — these are runtime *operations* against a live pod,
not state declarations, regardless of who applies the Helm release:

- `verify.sh` — kill a pod, assert the StatefulSet self-heals and no data
  was lost.
- `backup.sh` / `recover.sh` — `neo4j-admin`/`cypher-shell` exec'd into a
  pod, plus `kubectl cp` to/from the host. Same "first cut, not yet
  exercised end-to-end" caveat as `neo4j.enterprise/scripts/recover.sh`.
- `forward.sh` — a long-running `kubectl port-forward` loop.

These scripts call `make up`/`make down` as black boxes when they need to
re-provision — both keep behaving the same from their point of view (3/3
StatefulSets ready after `up`; workload gone/data kept after `down`), only
the mechanism behind those targets changed.

## One-time bootstrap sequence

**This lab is destroyed and recreated often** (`make cluster-recreate` at
the repo root) — this sequence is what gets a clean cluster back to "ArgoCD
reconciling Neo4j," and is the thing to re-run after every recreate (after
first restoring the k3s volume backup, if one was taken — see
[`subprojects/gitops`'s README](../gitops/README.md#durability-across-a-total-cluster-recreation)).

```bash
# 1. Cluster substrate (repo root)
make cluster-up

# 2. If a Neo4j workload from a PRIOR revision of this subproject is still
#    running Terraform-applied helm_release resources directly, remove it
#    first (data/backups PVCs survive):
make -C subprojects/neo4j.declarative down

# 3. Bring up the GitOps controllers (Gitea + ArgoCD)
make -C subprojects/gitops deps
make -C subprojects/gitops up

# 4. Expose Gitea to the laptop over the ALB
make -C subprojects/elbv2 apply

# 5. One-time: push this monorepo into Gitea (idempotent to re-run)
make -C subprojects/gitops bootstrap-repo

# 6. Apply the ArgoCD Application objects and wait for sync + raft formation
make -C subprojects/neo4j.declarative up

# 7. Confirm
make -C subprojects/neo4j.declarative status   # 3/3 Applications Synced, 3/3 StatefulSets Ready
make -C subprojects/neo4j.declarative verify    # full marker-replication + self-heal + ALB check
```

Step 6 works because the chart/values/release-name are byte-identical to
whatever was running before — new StatefulSets re-bind to the **same** PVC
names, so raft data survives the gap between steps 2 and 6, the same way a
plain `down && up` always has.

## Day-2 workflow (after bootstrap)

1. Edit `values/lab.yaml` (or `values/base.yaml`) in your normal working copy.
2. `git add subprojects/neo4j.declarative/values/lab.yaml && git commit -m "..."`.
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
make expose   # add the HTTP browser (server-1) to the ALB
make forward  # port-forward 7474 (browser) + 7687 (bolt) to the seed core
make status   # pods/services/statefulsets/PVCs + ArgoCD Application sync status + terraform state
make verify   # write+replicate a marker, kill one core (self-heal), down/up, check ALB
make sync     # force ArgoCD to re-check git now instead of waiting for its poll interval
make down     # cascade-delete via ArgoCD — KEEP data+backups PVCs
make destroy  # terraform destroy (everything) — deletes the namespace + all data
```

Default auth is `neo4j / labpassword` (`kubernetes_secret.neo4j_auth` in
`namespace.tf`). HTTP browser: http://127.0.0.1:8083/browser/ (a different
ALB port than `neo4j.enterprise`'s 8082, so both can run side by side).

`make status` intentionally no longer runs `helm list` — ArgoCD renders the
chart via `helm template` and applies plain manifests, it does not `helm
install`/`upgrade`, so releases never appear in `helm list` once ArgoCD owns
them. `kubectl -n argocd get application` is the source of truth now.

## Open risks not yet empirically confirmed

- Whether ArgoCD's health check ever reports a per-server `Application` as
  `Degraded` (not just `Progressing`) during the multi-minute window before
  all 3 raft members exist — `make up` never asks ArgoCD for "Healthy" as a
  precondition (it gates on `Synced` + the existing `kubectl rollout status`
  loop instead), so this mostly matters for whether `selfHeal` is ever safe
  to turn on.
- `repo-server`'s in-cluster reachability to Gitea, and its egress to
  `https://helm.neo4j.com` from inside the k3s pod network — both new as of
  this revision (previously the Terraform/Helm provider fetched from the
  laptop).

## Migrating a live `neo4j.enterprise` deployment into this instead

Don't run `make up` against a namespace that already has releases installed
by the `helm` CLI — ArgoCD will try to adopt/re-render and may collide with
resources it doesn't already own. Run `make -C ../neo4j.enterprise destroy`
first.

## Resource sizing, licensing, data-lifecycle guarantees

All identical to `neo4j.enterprise` — see that subproject's README, which
this one doesn't duplicate.
