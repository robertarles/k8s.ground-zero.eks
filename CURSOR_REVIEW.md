# Cursor Review: `subprojects/neo4j` Deliverable Evaluation

**Date:** 2026-08-14  
**Scope:** Evaluation of `subprojects/neo4j` as a drop-in, configure, commit, deploy Neo4j solution for an existing EKS + GitOps environment.

---

## Verdict

`subprojects/neo4j` is a strong *lab prototype* with the right GitOps shape, but it is **not yet a drop-in deliverable** for an arbitrary EKS + GitOps host. It is ~70% of the way there architecturally; the remaining ~30% is packaging, path decoupling, and environment overlays — not rethinking the cluster design.

---

## What the Parent Repo Is

`k8s.ground-zero.eks` is a reproducible Floci-emulated EKS lab: real AWS CLI/Terraform/kubectl semantics against a laptop-local k3s substrate. Subprojects (`gitops`, `elbv2`, `neo4j`, etc.) are experiments that prove patterns you'd reuse on real EKS.

The Neo4j subproject sits at the top of that stack — it assumes GitOps (ArgoCD) already exists and treats Terraform as bootstrap-only.

---

## What Neo4j Gets Right (Aligned with Intent)

### 1. Correct Ownership Split

| Layer | Owner | Role |
|---|---|---|
| Day-2 config | Git (`values/*.yaml`) | Heap, storage, sizing, license mode |
| Reconciliation | ArgoCD | Helm render + apply |
| Bootstrap | Terraform | Namespace, auth secret, Application CRs |
| Operations | Scripts | Backup, verify, DR, port-forward |

Day-2 is genuinely **configure → commit → deploy**. No `terraform apply` in the change loop — exactly what was requested.

### 2. Portable vs Lab-Specific Values Are Separated Cleanly

`values/base.yaml` holds shared Enterprise cluster settings (edition, `minimumClusterSize: 3`, `disableLookups`, dynamic volumes for data and backups). `values/lab.yaml` holds every Floci-specific compromise (single-node anti-affinity off, `local-path`, eval license, disabled LoadBalancer Service).

That overlay pattern is the right deliverable structure — what's missing is a `values/prod.yaml` (or similar) alongside `lab.yaml`.

### 3. ArgoCD Multi-Source Application Is the Right Integration Point

The Application template (`manifests/application.yaml.tftpl`) uses:

- Vendor chart from `https://helm.neo4j.com/neo4j` (pinned version)
- Values from the consumer's git repo via `$values/...` ref source
- One Application per raft core (Neo4j chart requirement)

This is how a real GitOps consumer would wire it.

### 4. External Concerns Are Actually External

- **Backups:** `make backup` / `make recover` — imperative scripts, host-side artifact store, honest "first cut, not drill-tested" caveat on recover
- **Monitoring:** nothing baked in — correct for the stated scope; `ServiceMonitor` or PodMonitor would slot into `values/<env>.yaml` or a thin overlay
- **Exposure:** decoupled via `elb-routes.conf` (lab ALB) rather than baked into core deploy

### 5. Operational Maturity for a Lab

- `verify.sh` exercises raft replication, pod-kill self-heal, down/up PVC retention, ALB reachability
- `disableLookups: true` documents a real ArgoCD rendering gotcha and fixes it
- README is unusually honest about data lifecycle (minority loss vs quorum loss), licensing, and the `down`/terraform-state footgun that was actually fixed

Tests pass; Terraform validates.

---

## Gaps vs "Drop-In, Configure, Commit, Deployed"

### 1. Still Monorepo-Coupled, Not Extractable As-Is

The Application hardcodes paths inside *this* repo:

```
$values/subprojects/neo4j/values/base.yaml
$values/subprojects/neo4j/values/lab.yaml
```

A consumer copying only `subprojects/neo4j/` into their GitOps repo would need to either mirror that path or edit the Application template. A deliverable should expose paths as configuration (or ship plain YAML Applications with relative `$values/neo4j/values/...` from repo root).

Default `gitops_repo_url` points at in-cluster Gitea serving the whole monorepo — lab-correct, not portable.

### 2. Bootstrap Requires Terraform + This Repo's Kubeconfig Layout

For "presumes existing EKS + GitOps," a drop-in should need **zero Terraform** from the consumer:

- Namespace → plain manifest or ArgoCD `CreateNamespace=true`
- Auth secret → ExternalSecrets / SealedSecrets / Vault, not `kubernetes_secret` in Terraform with `labpassword`
- Applications → committed YAML in the GitOps repo (App-of-Apps or `applications/neo4j/`)

Current `null_resource` + `kubectl apply` is a pragmatic lab workaround (avoids CRD-at-plan-time), but it's operational debt for a reusable package.

### 3. No Environment Overlay Scaffold Beyond Lab

README acknowledges this explicitly — no `values/dev.yaml` / `values/prod.yaml`. For real EKS you'd need overlays covering at minimum:

- Storage class (EBS gp3, etc.)
- Ingress or NLB instead of disabled Service + elbv2
- Real Enterprise license (`acceptLicenseAgreement: "yes"` + license volume)
- Resource sizing for multi-node (anti-affinity *on*)
- Secret source (not Terraform-default password)

The *pattern* exists; the *artifacts* don't.

### 4. Preflight Checks Are Lab-Specific

`scripts/preflight.sh` requires `local-path` StorageClass and references `subprojects/gitops` for ArgoCD install. Fine for ground-zero; a deliverable's preflight should be optional or env-parameterized.

### 5. "Heimdall" Naming Is Baked In Everywhere

`neo4j-heimdall`, `heimdall-neo4j-server-1`, etc. — workable as a product codename, but a reusable module needs a single `cluster_name` / `release_prefix` that flows through values, Applications, secrets, and labels without manual find-replace.

### 6. Backup/DR Is Script-Grade, Not Platform-Grade

Appropriate for "easy to add externally," but worth noting:

- `recover.sh` is documented as untested end-to-end
- No CronJob, Velero annotation, or S3 upload hook — consumer must wire their own
- Host backup path (`~/.local/share/floci-eks/neo4j-heimdall-backups`) is lab-local

### 7. Three Applications to Manage

One ArgoCD Application per raft core is correct for the Neo4j Helm chart model, but a deliverable should document that explicitly and optionally provide an App-of-Apps wrapper so consumers add one parent Application.

---

## Architecture (Current vs Target Deliverable)

```mermaid
flowchart TB
  subgraph lab["Today (ground-zero lab)"]
    TF[Terraform bootstrap]
    TF --> NS[Namespace + Secret]
    TF --> APP[3x ArgoCD Application]
    GIT[Gitea monorepo] --> ARGO[ArgoCD]
    APP --> ARGO
    ARGO --> NEO[3x Neo4j StatefulSet]
    ELB[elbv2 subproject] --> NEO
  end

  subgraph target["Target deliverable"]
    GIT2[Consumer GitOps repo]
    GIT2 --> |"values/base + values/prod"| ARGO2[Existing ArgoCD]
    GIT2 --> |"applications/neo4j/*.yaml"| ARGO2
    ARGO2 --> NEO2[3x Neo4j on real EKS]
    EXT[ExternalSecrets / Ingress / Velero / Prometheus] -.-> NEO2
  end
```

The arrow from lab → target is mostly **repackaging**, not redesign.

---

## Scorecard Against Requirements

| Requirement | Status | Notes |
|---|---|---|
| Presumes existing EKS | Partial | Works conceptually; bootstrap still assumes this repo's cluster + kubeconfig |
| Presumes existing GitOps | Partial | ArgoCD Application pattern is correct; still ships lab Gitea defaults |
| Drop-in configure/commit/deploy | Partial | Day-2 loop works; day-0 bootstrap and path coupling block true drop-in |
| Backups easy to add externally | Yes | Script + separate backup PVC; no conflicting opinions baked in |
| Monitoring easy to add externally | Yes | Nothing to rip out; chart supports metrics config when ready |
| Reusable / supportable | Good foundation | README, verify, pinned chart, clear lifecycle docs |
| Deliverable subdirectory | Not yet | Still a subproject *of* ground-zero, not a standalone module |

---

## Weakest Assumption

That consumers will run this repo's Terraform bootstrap once, with the monorepo checked into *their* Gitea at the same path. Real EKS teams will expect: copy a folder → set values → commit Application YAML → done. Terraform + `null_resource` + monorepo path assumptions fight that.

---

## Recommendations to Make It a Real Deliverable

Minimal diff, highest leverage:

1. **Add `values/prod.yaml.example`** (or `values/eks.yaml.example`) — Ingress, gp3 storage, anti-affinity on, license placeholder, realistic resources. Keep `lab.yaml` as-is.

2. **Ship committed Application YAML** under `manifests/applications/` (not only `.tftpl`) with parameterized value file paths documented in README. Terraform becomes optional lab convenience.

3. **Extract auth to a documented ExternalSecret/SealedSecret manifest**; keep Terraform secret as lab-only fallback.

4. **Add `INSTALL.md`** with two paths: "I have ArgoCD + GitHub" (no Terraform) vs "I'm in ground-zero lab" (current Makefile flow).

5. **App-of-Apps parent** — single `neo4j-heimdall.yaml` that references the three core Applications.

6. **Drill-test `recover.sh`** or mark it explicitly out-of-scope for v1 deliverable.

7. **Extension points doc** — where to add ServiceMonitor, Velero backup annotation, NetworkPolicy — without implementing them.

---

## Bottom Line

The **design is sound**: Enterprise 3-core raft, GitOps-owned Helm, portable base values, lab overlay, operational scripts with honest limits, and a verified day-2 workflow. That's the hard part done well.

It is **not yet a deliverable** in the sense described — it's a well-documented lab implementation that *demonstrates* the deliverable pattern. The gap is packaging (path decoupling, env overlays, Terraform-free bootstrap path), not architecture.

The highest-value single change is a **Terraform-free "install from GitOps repo" path** with example `prod` values and plain Application YAML — everything else is incremental polish on top of what already exists.
