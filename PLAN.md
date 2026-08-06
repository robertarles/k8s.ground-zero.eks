# PLAN — `k8s.ground-zero.eks`: a ground-zero laboratory on Floci AWS EKS

**Working dir:** `~/src/robertarles/k8s.ground-zero.eks/`
**Audience:** robert + an AI agent working the plan
**Status:** plan only. Nothing here has been executed.
**Relationship to `k8s.ground-zero`:** sibling, not successor. The kind-on-Podman lab stays as-is.

---

## 1. Goal

A reproducible local laboratory whose substrate is a **Floci-emulated AWS EKS cluster**, so that
experiments are driven through the **real AWS control plane** — `aws eks`, `aws elbv2`, `aws ecr`,
Terraform — instead of bespoke local tooling.

The point is the **paradigm**: learn AWS load balancing, registries, IAM-shaped auth, and IaC by
using the actual APIs, against something free that runs on a laptop.

`./subprojects/<name>/` keeps the same contract as the original ground-zero: self-contained, own
Makefile, own namespace, must not add config to the substrate.

### Non-goals

- Replacing `k8s.ground-zero`. Both exist. That one is the kind lab; this one is the AWS lab.
- Multi-node scheduling. Not available (see §3). Don't design for it.
- Learning EBS/CSI. Not available (see §3). Explicitly out of scope.
- Running Floci's EC2 emulation as k8s nodes. Investigated and rejected.

---

## 2. Verified ground truth

Read from the Floci source tree and docs. An agent should **not** re-litigate these.

| Fact | Source |
|---|---|
| EKS real mode starts one `rancher/k3s` container per cluster; API server on a host port from 6500–6599 | `docs/services/eks.md` |
| k3s is launched with `server --disable=traefik --tls-san=localhost`, `--privileged` | `EksClusterManager.java:267` |
| k3s data lives on a **named Docker volume** at `/var/lib/rancher/k3s` — **no host bind mount** | `EksClusterManager.java:120` |
| Volume/container name is `floci-eks-<clusterName>` (plus optional resource namespace) | `ContainerStorageHelper.resourceName()` |
| `aws eks update-kubeconfig` + `aws eks get-token` work via a TokenReview webhook Floci wires into k3s, mapping to `system:masters` | `docs/services/eks.md` |
| ECR is a **real `registry:2`** container; Floci auto-injects `registries.yaml` into each new k3s cluster so in-cluster pulls work | `docs/services/ecr.md`, `docs/services/eks.md` |
| ELBv2 control plane is real (ALB/NLB, target groups, listeners, rules) and **HTTP listeners actually forward traffic** | `docs/services/elb.md` |
| ELBv2 target resolution: for `targetType=instance` it maps instance-id → container bridge IP; **for any other target type it passes the target ID through verbatim** | `ElbV2TargetResolver.java` |
| **ELBv2 listeners bind `0.0.0.0` — hardcoded, no config knob** | `ElbV2DataPlane.java:167` |
| Child containers are published with `Ports.Binding.bindPort(hostPort)` — no host IP ⇒ Docker default `0.0.0.0`. No bind-address setting exists anywhere in the codebase | `ContainerLifecycleManager.java:550` |
| `CreateNodegroup` is **metadata only** — no compute is created | `docs/services/eks.md` |
| Not implemented: `UpdateClusterConfig`/`Version`, addons, identity providers, access entries, encryption config | `docs/services/eks.md` |
| Floci runs under rootless Podman; documented path is Linux + SELinux socket relabel (`:z`) | `docs/configuration/docker.md` |

## 3. Honest capability boundary — write this into the README verbatim

The agent must not oversell this lab. What it does and does not teach:

| Concern | Reality | Verdict |
|---|---|---|
| EKS **control plane API** (create/describe/delete, kubeconfig, IAM-shaped token auth) | Real, works end to end | ✅ teaches the paradigm |
| **ELBv2** — ALB/NLB, target groups, listeners, path rules, health checks | Real control plane + real HTTP forwarding | ✅ **the strongest reason to build this** |
| **ECR** — push/pull, lifecycle policies, in-cluster pulls | Real OCI registry | ✅ |
| **Terraform / IaC** against all of the above | Standard SDK surface | ✅ |
| **PVCs / StorageClasses** | k3s built-in `local-path` provisioner only | ⚠️ teaches k8s PVC mechanics, **not** EBS/CSI |
| **EBS CSI driver** | Does not exist. No CSI implementation in Floci | ❌ out of scope |
| **Multi-node scheduling, nodegroups, autoscaling** | Nodegroups are metadata; the cluster is one k3s container | ❌ out of scope |
| **Host-backed durable storage** (ground-zero's original invariant) | Named Docker volume, no host bind | ⚠️ see Phase 3 |
| **Exposure policy** (`AGENTS.md`: never bind `0.0.0.0`) | Floci violates it in at least two places, unfixable by config | 🚨 see Phase 1 |

---

## 4. Architecture

```mermaid
graph TD
  tf["Terraform / aws CLI"] -->|":4566"| floci["Floci emulator"]
  floci -->|CreateCluster| k3s["floci-eks-groundzero<br/>rancher/k3s, privileged"]
  floci -->|CreateRepository| ecr["floci-ecr-registry<br/>real registry:2"]
  floci -->|CreateLoadBalancer / listener| elb["ELBv2 data plane<br/>⚠ binds 0.0.0.0"]
  ecr -.->|"auto-injected registries.yaml"| k3s
  elb -->|"target-type=ip → k3s IP:NodePort"| k3s
  k3s --> ns["subprojects/* namespaces"]
  guard["make audit-binds<br/>fail-closed check"] -.->|audits| elb
  guard -.->|audits| ecr
```

Layout mirrors the original ground-zero:

```
k8s.ground-zero.eks/
  Makefile                 # help default; cluster-up/down/recreate/status/test/coverage
  cluster/
    floci-compose.yaml     # Floci itself — loopback-published only
    floci.env              # FLOCI_SERVICES_* pins
    cluster.tf             # aws_eks_cluster (or CLI equivalent)
  scripts/
    lib.sh                 # pure helpers — unit-tested, coverage-gated
    preflight.sh
    audit-binds.sh         # THE exposure guard — fails closed
    kubeconfig.sh          # aws eks update-kubeconfig into repo-local ./.kube/config
  subprojects/
    ecr/                   # registry subproject (replaces gz-registry)
    elbv2/                 # replaces the haproxy elb subproject
    notes-graph/           # neo4j, ported
  test/
    lib.bats
    cluster.bats
  reports/
```

---

## 5. Phases

### Phase 0 — Preflight

1. Install the Floci CLI (`floci start`) **or** pin a compose file. Prefer compose — it is
   version-controllable, which the CLI's implicit state is not.
2. Podman socket wiring. Floci needs a Docker-compatible socket. Documented Podman support is
   rootless **Linux**; macOS `podman machine` is undocumented for this.
   **VERIFY V1:** does Floci reach `podman machine`'s socket on macOS ARM?
   Fallback: run Floci inside a Lima VM with the podman socket local to that VM.
3. Repo-local kubeconfig at `./.kube/config`, never `~/.kube/config` — same as ground-zero.

**Accept:** `make preflight` verifies socket reachability, `aws` CLI present, Floci responds on
`127.0.0.1:4566`.

### Phase 1 — Exposure guard (do this BEFORE any cluster exists)

Non-negotiable. This laptop joins untrusted Wi-Fi and Floci does not respect the policy.

1. Publish Floci itself loopback-only: `-p 127.0.0.1:4566:4566`. Never a bare `-p 4566:4566`.
2. Disable the self-publishing surfaces that have config knobs:
   - `FLOCI_SERVICES_EC2_PUBLISH_SECURITY_GROUP_PORTS=false` (kills the socat sidecars)
   - Do not use Floci EC2 at all in this lab.
3. Accept that two surfaces **cannot** be fixed by config:
   - ELBv2 listeners (`setHost("0.0.0.0")`, hardcoded)
   - every Floci-created child container's published port (k3s API 6500–6599, ECR registry)
4. Therefore write `scripts/audit-binds.sh`:
   - enumerate `podman ps --format '{{.Names}} {{.Ports}}'`
   - enumerate host listeners (`lsof -nP -iTCP -sTCP:LISTEN`)
   - **exit non-zero** on any `0.0.0.0` / `*:` / `[::]` binding attributable to a `floci-*`
     container or an ELBv2 listener port
   - print exactly which resource is exposed and how to shut it
5. Wire `audit-binds` as a prerequisite of `cluster-up` **and** of `test`, so the lab cannot come
   up in a non-compliant state without an explicit `ALLOW_EXPOSED=1` override.
6. Document the belt-and-braces option: a macOS `pf` rule blocking inbound to 4566, 5100,
   6500–6599 and the ELB listener ports on non-loopback interfaces.

**Accept:** `make audit-binds` fails on a deliberately exposed test container and passes on a
clean lab. This is the single most important test in the repo.

### Phase 2 — Substrate up

```bash
export AWS_ENDPOINT_URL=http://127.0.0.1:4566 AWS_DEFAULT_REGION=us-east-1
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test

aws eks create-cluster --name groundzero \
  --role-arn arn:aws:iam::000000000000:role/eks-role \
  --resources-vpc-config subnetIds=[],securityGroupIds=[] \
  --kubernetes-version 1.29
aws eks update-kubeconfig --name groundzero --kubeconfig ./.kube/config
kubectl get nodes
```

Pin in `cluster/floci.env`: the Floci image tag, `FLOCI_SERVICES_EKS_DEFAULT_IMAGE` (**pin the
k3s tag — do not leave `rancher/k3s:latest`**, it defeats reproducibility the same way an
unpinned node image would), `FLOCI_SERVICES_DOCKER_NETWORK`, the API server port range.

Prefer expressing the cluster in Terraform (`cluster/cluster.tf`) over the CLI — IaC practice is
half the point of this lab.

**Accept:** `make cluster-up` is idempotent; `make status` shows a Ready node;
`make cluster-recreate` yields an identical cluster.

### Phase 3 — Storage, honestly

Ground-zero's original invariant — durable data on a host persistence root, surviving cluster
deletion — **does not carry over unchanged**. Floci gives the k3s container a named volume and
provides no mount hook.

Two candidate approaches, in order:

- **A (preferred, VERIFY V2):** pre-create the named volume Floci will claim, backed by a host
  path, *before* `create-cluster`:
  ```bash
  podman volume create --opt type=none --opt o=bind \
    --opt device=$HOST_DATA_DIR/groundzero-eks floci-eks-groundzero
  ```
  Floci calls `removeIfExists` on the **container**, and removes the volume only on
  `delete-cluster` — so confirm whether a pre-existing volume is reused or clobbered.
- **B (fallback):** accept named-volume durability (survives container restart and Floci restart,
  **not** `aws eks delete-cluster`), and keep a `make backup` / `make restore` pair that
  `podman volume export`s to the host persistence root. Less elegant, entirely reliable.

Either way, in-cluster storage is k3s `local-path`. Write a `subprojects/pvc-demo/` that
exercises PVC → StorageClass → PV binding so the k8s mechanics are still learned, and state
plainly in its README that this is **not** how EBS works.

**Accept:** a PVC binds and data survives `make cluster-recreate` under whichever approach won.

### Phase 4 — `subprojects/ecr/` (replaces `gz-registry`)

```bash
aws ecr create-repository --repository-name notes-graph
aws ecr get-login-password | podman login --username AWS --password-stdin \
  000000000000.dkr.ecr.us-east-1.localhost:5100
podman push 000000000000.dkr.ecr.us-east-1.localhost:5100/notes-graph:dev
```

Floci injects `registries.yaml` into each k3s cluster at creation, so in-cluster pulls work with
no retagging. **Caveat to encode:** the mirror set is snapshotted at cluster creation — if the
registry is recreated on a different port, existing clusters need the documented
`podman cp registries.yaml … && podman restart` repair.

The ECR registry container self-publishes its port — Phase 1's audit must cover it.

**Accept:** an image pushed from the host is pulled by a pod in-cluster, digest matching.

### Phase 5 — `subprojects/elbv2/` (replaces the haproxy `elb`)

**This is the highest-value subproject.** It replaces hand-rolled haproxy + `routes.conf` with
the actual AWS control plane, while keeping the same datapath shape.

The mechanism, from `ElbV2TargetResolver`: target types other than `instance` are passed through
verbatim. So register the k3s container's IP and the Service's NodePort as an **`ip` target**:

```bash
aws elbv2 create-load-balancer --name gz-alb --type application --scheme internet-facing
aws elbv2 create-target-group --name notes-graph-tg \
  --protocol HTTP --port 7474 --target-type ip
aws elbv2 register-targets --target-group-arn <arn> \
  --targets Id=<k3s-container-ip>,Port=<nodePort>
aws elbv2 create-listener --load-balancer-arn <arn> --protocol HTTP --port 7474 \
  --default-actions Type=forward,TargetGroupArn=<tg-arn>
```

Datapath: `client → ELBv2 listener → k3s container IP:NodePort → kube-proxy → pod` — the same
shape as the haproxy version, now driven by real AWS objects.

Carry forward the good parts of the old `elb` subproject:
- routes owned by each subproject via `subprojects/<name>/elb-routes.conf`, reconciled by `apply`
- reconcile-to-reality: missing target Service ⇒ skip the route and prune its NodePort
- collisions (duplicate name or reused listen port) **fail closed**

Add path-based rules (`Field=path-pattern`) — something haproxy-by-hand never taught you.

🚨 **Every listener binds `0.0.0.0`.** Phase 1's audit must run after every `apply`. Make
`subprojects/elbv2/Makefile`'s `apply` target depend on `audit-binds`.

**Accept:** `curl 127.0.0.1:<port>` reaches a pod through the ALB; a path rule routes two paths to
two target groups; `audit-binds` runs and reports the exposure state.

### Phase 6 — Port `subprojects/notes-graph/`

Bring neo4j across. Changes from the original:
- StorageClass becomes `local-path`, not `host-local`
- the virtiofs ownership workaround (`prep-storage` Job) may be unnecessary — the k3s named
  volume is Linux-native, not a macOS virtiofs share. **Test before porting the workaround.**
- exposure via the ELBv2 subproject instead of haproxy

**Accept:** `make -C subprojects/notes-graph up` gives a working neo4j reachable through the ALB;
`down && up` preserves data.

### Phase 7 — Tests, coverage, docs

- `test/lib.bats` — unit, no cluster
- `test/cluster.bats` — live smoke: cluster Ready, ECR round-trip, ALB reachability
- **bind-safety tests are first-class**, not an afterthought
- `make coverage` — kcov over a plain-bash exerciser, gate 90% (same rationale as ground-zero)
- README leads with §3's capability boundary table, unedited

---

## 6. VERIFY-FIRST list

| # | Question | Blocks | Fallback |
|---|---|---|---|
| V1 | Does Floci reach `podman machine`'s socket on macOS ARM? | everything | run Floci inside a Lima VM |
| V2 | Is a pre-created named volume reused by Floci, or clobbered? | Phase 3 | approach B (export/import backup) |
| V3 | Does ELBv2 `target-type=ip` actually forward to an arbitrary container IP:port? | Phase 5 | `target-type=instance` with a throwaway Floci EC2 instance as a proxy hop |
| V4 | Does k3s `local-path` survive `delete-cluster` under approach A? | Phase 3 | approach B |
| V5 | Which ports does an ELBv2 listener actually open, and can `pf` cover them predictably? | Phase 1 | pin listener ports in config; block the whole range |

## 7. Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| `0.0.0.0` exposure on untrusted Wi-Fi | **high, confirmed** | Phase 1 before anything else; `pf` as backstop; never run the lab on public Wi-Fi |
| Podman-on-macOS unsupported by Floci | medium | V1 early; Lima fallback |
| Floci is a young project; EKS features move | medium | pin the Floci image tag **and** the k3s image tag; treat upgrades as deliberate events |
| Learning the wrong lesson (thinking this is how EKS storage/scaling works) | medium | §3 table in the README, and in every subproject README that touches storage |
| Scope creep into the kind lab | low | this repo never touches `k8s.ground-zero` |

## 8. Conventions (from AGENTS.md — carry these over)

- SDLC in a Makefile; `help` default; `##` comments on every target.
- `beans prime` before starting work; beans is the source of truth for what's in flight.
- Reproducibility: pin **everything** by tag or digest — Floci image, k3s image, Terraform
  provider versions.
- Idempotency: `up` targets apply, never blind-recreate; `down` is safe when nothing is deployed.
- Subprojects are self-contained, own namespace, own Makefile, and **must not** add config under
  `cluster/`.
- Exposure is default-deny and explicit. Tooling **must refuse** `0.0.0.0` and fail closed —
  and in this repo that rule has to be enforced *against a dependency that ignores it*.
