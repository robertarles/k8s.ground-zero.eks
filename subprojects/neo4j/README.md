# subprojects/neo4j

A 3-core Neo4j Enterprise causal cluster, GitOps-driven: **ArgoCD**

This project directory is a self contained GitOps source. This should deploy given a cluster with the namespace created and ArgoCD pointed to it.

## Layers: Substrate → Bootstrap → Day-2

Three layers, each with a different owner, privilege level, and change frequency — named after vocabulary this repo already uses informally (the root README's "substrate," this doc's own "bootstrap sequence" and "Day-2 workflow" section headers), now made explicit as the design boundary:

- **Substrate** — the Kubernetes cluster itself. Raw compute: nodes and control plane, nothing workload-specific. It has no idea Neo4j (or anything else) will ever run on it.
- **Bootstrap** — the one-time plumbing a specific workload needs before GitOps can take over: the namespace, the auth secret, and the ArgoCD `ApplicationSet` object that starts watching git. Provisioned once per environment; touched again only after a full teardown.
- **Day-2** — the ordinary, ongoing change loop, entirely through git: edit `servers.yaml` or `values/*.yaml`, commit, push, ArgoCD reconciles. No kubeconfig, no Terraform, no kube-admin privilege — this is where almost all real work happens once Bootstrap is done.

| Layer         | What                                                                                                                           | Owned/touched by                                                | Tool                                                                                                                                              | Frequency                                                            |
|---------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|-----------------------------------------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------------------------------------------------------------------|
| **Substrate** | The Kubernetes cluster itself — nodes, control plane                                                                           | Kube-admin / platform / cloud team                              | `cluster/` (this lab's own Terraform state, separate from this subproject)                                                                        | Rare — cluster lifecycle only (`make cluster-up`/`cluster-recreate`) |
| **Bootstrap** | The namespace, the auth secret, and the ArgoCD `ApplicationSet` object itself — the "docking point" Day-2 changes flow into | Platform/GitOps team (in this lab: whoever runs `make up` here) | This subproject's own Terraform (`neo4j.tf`/`namespace.tf`/`providers.tf`), plus `cluster-infra/gitops` bootstrapping ArgoCD+Gitea themselves | Rare — once per environment, re-run only after a full teardown       |
| **Day-2**     | Raft topology (`servers.yaml`) and Helm config (`values/*.yaml`)                                                               | Anyone with `git push` access — no kube-admin privilege needed  | Git + ArgoCD only                                                                                                                                 | Routine — this is where ongoing work happens                         |

In a real (non-lab) deployment, Substrate is not, and Bootstrap is largely **not this repo's job**

## LAB: Who owns what in this environment

- **Terraform** (this subproject, the **Bootstrap** layer): `kubernetes_namespace` + `kubernetes_secret` (pre-conditions the pods need), and the one ArgoCD `ApplicationSet` object (`neo4j.tf`) — applied via the `kubectl_manifest` resource (`alekc/kubectl` provider), which gives real drift detection (a live read on every plan/apply). Not the Kubernetes provider's own `kubernetes_manifest` resource: that needs the `ApplicationSet` CRD's schema at **plan time**, a cross-subproject sequencing hazard since `gitops` is a separate Terraform state with no native dependency link to this one — `kubectl_manifest` avoids that by not validating against the live schema at plan time. (A `null_resource` + `local-exec kubectl apply` was used here originally; confirmed live on 2026-08-17 that it has no drift detection — after a full cluster wipe+recreate, `make up` silently created nothing because Terraform's state still believed the `ApplicationSet` existed. `kubectl_manifest` fixes this: verified that deleting the live object out-of-band now makes `terraform plan` correctly show it needs to be recreated, instead of reporting no changes.)
- **ArgoCD** (`cluster-infra/gitops`, bridging **Bootstrap** to **Day-2**): its ApplicationSet controller watches `servers.yaml` (a git `files` generator) and generates one `Application` per entry — each a **multi-source** spec combining the vendor chart (`https://helm.neo4j.com/neo4j`) with this subproject's own `values/base.yaml` + `values/lab.yaml`, read from the in-cluster Gitea repo (`ref: values` source). `syncPolicy.automated.prune` is on; `selfHeal` is deliberately left off (see "Confirmed in practice" below for why it's likely safe to enable, and what to check first).
- **You** (the **Day-2** layer): edit `servers.yaml` (topology) or `values/*.yaml` (config), `git commit`/`git push gitops main` to actually change what's deployed — no `make up`/kubeconfig/Terraform needed for either (see "Day-2 workflow" below). `make up`/`make down`/`make sync` in this subproject are Bootstrap-layer operations.

## LAB: What's still imperative, on purpose (`scripts/lab/*.sh`)

These are runtime *operations* against a live pod, not state declarations, regardless of who applies the Helm release:

- `verify.sh` — kill a pod, assert the StatefulSet self-heals and no data was lost.
- `backup.sh` / `recover.sh` — `neo4j-admin`/`cypher-shell` exec'd into a pod, plus `kubectl cp` to/from the host. `recover.sh` was exercised end-to-end live, 2026-08-17 (`make backup` → genuine `make destroy` → `recover.sh`) — found and fixed two real bugs in the process (a clustered restore needs `existingDataSeedServer`, and `DROP DATABASE` needed `IF EXISTS` for retry-safety); see `RUNBOOK.md` §3 for the full drill and current, corrected procedure.
- `forward.sh` — a long-running `kubectl port-forward` loop; `make up` starts it in the background (`--daemon`, PID-tracked under `.state/`) so the cluster is on localhost with no manual step, `make down`/`make destroy` stop it, and `--stop`/foreground modes are available for manual control.

These scripts call `make up`/`make down` as black boxes when they need to re-provision — both keep behaving the same from their point of view (3/3 StatefulSets ready after `up`; workload gone/data kept after `down`).

## DEV/PROD/etc.: Portability: what travels, what doesn't

Mapped onto the "Layers" section above: **Day-2 content is the reusable payload; Bootstrap and Substrate are not.**

This subproject's reusable payload — the content a real dev/prod gitops repo would adopt, per an already-running ArgoCD pointed at it — is `values/*.yaml` (+ future per-environment overlays), `servers.yaml`, the chart reference/version, and `manifests/applicationset.yaml.tftpl` as a reference for the shape an external ArgoCD's own ApplicationSet/Application needs (see the open issue documenting the external-ArgoCD prerequisite contract, k8s.ground-zero.eks-2f2l).

Everything else here is Bootstrap or Substrate, and none of it is meant to be copied into a real deployment: `neo4j.tf`/`namespace.tf`/`providers.tf` (this lab's own Terraform-applies-directly-to-the-cluster Bootstrap, standing in for a platform team that doesn't exist in this lab) and **all** of `scripts/` (ALB exposure via `cluster-infra/elbv2`, laptop-driven backup/recover, the self-heal test harness, and the config-mirror helpers in `scripts/lab/lib.sh`) are Floci-lab operational tooling. A real platform already has its own namespace/secret/ApplicationSet provisioning (Bootstrap), a real ALB/Ingress controller, and its own backup/recovery strategy (see the prod backup/recovery runbook issue — that's real-deployment backup, and it's explicitly a different, real design, not a portable version of `backup.sh`).

There's no partial exception here: nothing in a final deployment ever executes any bash from this repo — ArgoCD reconciles `values/*.yaml` and `servers.yaml` directly. An earlier version of this doc carved out `scripts/lib.sh` (formerly top-level, outside `scripts/lab/`) as a "middle case" because its helpers had no Floci-specific literal values — but every actual consumer of it was itself lab-only tooling or a unit test, so that was a real distinction (generic vs. Floci-flavored *values*) being overstated as a portability boundary it didn't have. It's since been collapsed into `scripts/lab/lib.sh` — one file, one honest classification.

## One-time bootstrap sequence

**This lab is destroyed and recreated often** (`make cluster-recreate` at the repo root) — this sequence is what gets a clean cluster back to "ArgoCD reconciling Neo4j," and is the thing to re-run after every recreate (after first restoring the k3s volume backup, if one was taken — see [`cluster-infra/gitops`'s README](../../cluster-infra/gitops/README.md#durability-across-a-total-cluster-recreation)).

```bash
# 1. Cluster substrate (repo root)
make cluster-up

# 2. If a Neo4j workload from a prior revision of this subproject is still
#    running Terraform-applied helm_release resources directly, remove it
#    first (data/backups PVCs survive):
make -C subprojects/neo4j down

# 3. Bring up the GitOps controllers (Gitea + ArgoCD)
make -C cluster-infra/gitops deps
make -C cluster-infra/gitops up

# 4. Expose Gitea to the laptop over the ALB
make -C cluster-infra/elbv2 apply

# 5. One-time: push this monorepo into Gitea (idempotent to re-run)
make -C cluster-infra/gitops bootstrap-repo

# 6. Apply the ArgoCD ApplicationSet (Bootstrap) and wait for it to generate
#    + sync Applications and for raft formation (Day-2, driven from
#    servers.yaml — see "Layers" above)
make -C subprojects/neo4j up

# 7. Confirm
make -C subprojects/neo4j status   # 3/3 Applications Synced, 3/3 StatefulSets Ready
make -C subprojects/neo4j verify    # full marker-replication + self-heal + ALB check
```

Step 6 works because the chart/values/release-name are byte-identical to whatever was running before — new StatefulSets re-bind to the **same** PVC names, so raft data survives the gap between steps 2 and 6, the same way a plain `down && up` always has.

## Day-2 workflow (after bootstrap)

**Config change** (tune an existing core — memory, storage, license mode):

1. Edit `values/lab.yaml` (or `values/base.yaml`) in your normal working copy.
2. `git add subprojects/neo4j/values/lab.yaml && git commit -m "..."`.
3. `git push gitops main`.
4. Either wait for ArgoCD's default poll interval to pick it up (`prune` is on), or force it now: `make sync` (wraps `kubectl annotate application ... argocd.argoproj.io/refresh=hard`).
5. `make status` to watch convergence.

**Topology change** (add/remove a core):

1. Edit `servers.yaml` — add or remove a `- server: <name>` entry.
2. `git add subprojects/neo4j/servers.yaml && git commit -m "..."`.
3. `git push gitops main`.
4. The ApplicationSet's git generator picks it up on its own (polls every 30s in this lab — `requeueAfterSeconds` in `manifests/applicationset.yaml.tftpl`) and creates/deletes the corresponding `Application`.
5. `make status` to watch convergence.

No `terraform apply` is involved in either loop — that's the point of the handoff; Terraform's (Bootstrap-layer) job stopped at "the `ApplicationSet` object exists and points at the right repo/paths." Neither loop needs kubeconfig or kubectl access either — see "Layers" above.

## Use

```bash
make deps     # install terraform if missing
make up       # apply the ApplicationSet, wait for ArgoCD to generate+sync Applications and raft formation,
              #   then start a background port-forward so the cluster is reachable on localhost right away
make status   # pods/services/statefulsets/PVCs + ArgoCD Application sync status + terraform state + forward status
make sync     # force ArgoCD to re-check git now instead of waiting for its poll interval
make down     # cascade-delete via ArgoCD — KEEP data+backups PVCs (also stops the background port-forward)
make destroy  # terraform destroy (everything) — deletes the namespace + all data (also stops the port-forward)

# lab-only (scripts/lab/) — see "Portability" below
make open     # open the neo4j browser (localhost, already forwarded by 'make up') in the default browser
make info     # print connection info -- URLs + default login (no browser)
make unforward  # stop the background port-forward without tearing down the cluster
make forward    # port-forward 7474 (browser) + 7687 (bolt) to the seed core in the foreground (troubleshooting/watching reconnects)
make expose   # [optional] also add the HTTP browser (neo4j-server-1) to the ALB — not needed for localhost access
make verify   # write+replicate a marker, kill one core (self-heal), down/up, check ALB
make backup   # online backup of the 'neo4j' database, copied to the host
make recover  # DR runbook: rebuild 'neo4j' on a fresh cluster from the latest host backup
```

Default auth is `neo4j / labpassword` (`kubernetes_secret.neo4j_auth` in `namespace.tf`). HTTP browser: `http://127.0.0.1:7474/browser/` — reachable as soon as `make up` finishes, no separate expose/forward step required.

`make status` intentionally doesn't run `helm list` — ArgoCD renders the chart via `helm template` and applies plain manifests, it does not `helm install`/`upgrade`, so releases never appear in `helm list` once ArgoCD owns them. `kubectl -n argocd get application` is the source of truth now.

## Resource sizing

This host's Colima VM was originally capped at 2 CPU / 2GiB total, shared with k3s itself and everything else Floci runs — tight enough that 3 Enterprise cores (each hard-floored at 0.5 CPU / 2Gi by the chart itself, `values/lab.yaml`) genuinely didn't fit. `values/lab.yaml` sizes each core down to a 512Mi heap / 256Mi pagecache within that 2Gi memory limit specifically to fit as much as possible — this proves the cluster forms, replicates, and self-heals; it is not a performance test. Colima has since been bumped to **4 CPU / 10GiB** (confirmed live via `colima list`, 2026-08-17) — comfortably above the 1.5 CPU / 6Gi floor 3 cores require — so `Pending`/`OOMKilled` from host resource pressure shouldn't recur under normal lab use (see `RUNBOOK.md` §8 for how to recognize it if it does). If it ever does (e.g. after a fresh `colima delete` + default `colima start` resets this), bump it again (disruptive — stops every container Floci runs):

```bash
colima stop && colima start --cpu 4 --memory 10
```

## Licensing

Runs with `neo4j.acceptLicenseAgreement: eval` (see `values/lab.yaml`) — no real Enterprise license key, evaluation/lab use only. Before pointing this at anything beyond this lab, get a real commercial key and switch to `acceptLicenseAgreement: "yes"` with the key mounted via the chart's `licenses` volume — never commit it.

## Data lifecycle — two different guarantees

- **Pod/node loss (minority of cores):** self-heals automatically. Raft re-elects, the StatefulSet reschedules the pod, it rejoins the cluster on its own — no data loss, no manual step. `make verify` kills one core's pod (whichever `servers.yaml` currently lists last) and asserts this.
- **Total loss (quorum gone, or `make destroy`):** raft *cannot* self-heal from this — Neo4j's own docs are direct: "you must create a new cluster and restore the databases." That's what `make backup` / `make recover` are for. `make down` keeps every core's `data`/`backups` PVC, so a routine `down && up` never needs this path.

These two guarantees are the tip of the iceberg — for the full failure-mode catalogue (quorum loss, corrupted data, silent raft drift, bad Day-2 pushes, and more) with step-by-step diagnosis/recovery for a support team with no direct cluster access, see [`RUNBOOK.md`](RUNBOOK.md).

## Confirmed in practice

Empirically verified against a live Floci lab (not just designed):

- ArgoCD's health check tracks `Progressing` (not `Degraded`) throughout the multi-minute window before all 3 raft members exist and `minimumClusterSize: 3` is satisfied — `selfHeal` is still left off out of caution, but nothing observed so far argues against enabling it.
- `repo-server`'s in-cluster reachability to Gitea, and its egress to `https://helm.neo4j.com` from inside the k3s pod network, both work with no extra networking configuration.
- A full `down` → `up` cycle preserves data correctly (this required a real fix: `down` must remove the `Application`/`ApplicationSet` object from Terraform *state*, not just the cluster, via `terraform destroy -target` — `null_resource` has no drift detection, so a plain `kubectl delete` left Terraform thinking it still existed, and a subsequent `up` did nothing).
- The ApplicationSet controller generates its child `Application` objects **asynchronously** after the `ApplicationSet` itself is applied — a `kubectl wait` issued immediately against a not-yet-existing `Application` errors instead of waiting. `make up` accounts for this with a poll-for-existence loop before the sync-status wait.
- Migrating from Terraform's per-core `for_each` to a single ApplicationSet is itself a safe, zero-data-loss `down`/`up` cycle (same PVC-retention guarantee as any other `down`/`up`) — verified live: tore down the old per-core `Application`s, pushed the new ApplicationSet-based code to Gitea, brought it back up, and confirmed pre-existing data and all raft members survived intact.
- `null_resource` has no drift detection resurfaced as a bigger problem than the `down`-must-target-state fix above covered: a **full cluster wipe+recreate** (not going through this subproject's own `make down` first) also left Terraform's state believing the `ApplicationSet` existed — `make up` silently created nothing, no error, just a confusing timeout. Fixed by switching to the `kubectl_manifest` resource (`alekc/kubectl` provider), which does a live read on every plan/apply instead of trusting stale state. Verified live: deleted the `ApplicationSet` out-of-band, confirmed `terraform plan` now correctly reports it needs to be recreated — under the old `null_resource`, that same test showed no changes.
- When editing a resource block's `.tf` definition and destroying it in the same session, order matters: destroy-time provisioners are read from the resource's *current* config, so removing the block first and then destroying the orphaned state entry silently skips the provisioner. Tear down using the code as it stands, *then* edit — same lesson as the ApplicationSet migration's own safe-sequencing pattern, re-confirmed here the hard way.
