# k8s.ground-zero.eks

A reproducible local laboratory whose substrate is a **[Floci](https://floci.io)-emulated AWS EKS
cluster**. Experiments are driven through the **real AWS control plane** — `aws eks`, `aws elbv2`,
`aws ecr`, Terraform — instead of bespoke local tooling. The point is the *paradigm*: learn AWS
load balancing, registries, IAM-shaped auth, and IaC by using the actual APIs, against something
free that runs on a laptop.

Sibling to [`k8s.ground-zero`](../k8s.ground-zero) (the kind-on-Podman lab). Both exist; that one
is the kind lab, this one is the AWS lab.

> **Substrate:** Floci runs over **Docker (provided by Colima)** on this machine — there is no
> Podman here. `floci 0.2.0` CLI, `floci/floci` server v1.6.0.

## Honest capability boundary

This emulator teaches some things fully and others not at all. Do not learn the wrong lesson from it.

| Concern | Reality | Verdict |
|---|---|---|
| EKS **control plane API** (create/describe/delete, kubeconfig, IAM-shaped token auth) | Real, works end to end | ✅ teaches the paradigm |
| **ELBv2** — ALB/NLB, target groups, listeners, path rules, health checks | Real control plane + real HTTP forwarding | ✅ **the strongest reason to build this** |
| **ECR** — push/pull, lifecycle policies, in-cluster pulls | Real OCI registry (`registry:2`) | ✅ |
| **Terraform / IaC** against all of the above | Standard SDK surface | ✅ |
| **PVCs / StorageClasses** | k3s built-in `local-path` provisioner only | ⚠️ teaches k8s PVC mechanics, **not** EBS/CSI |
| **EBS CSI driver** | Does not exist in Floci | ❌ out of scope |
| **Multi-node scheduling, nodegroups, autoscaling** | Nodegroups are metadata; the cluster is one k3s container | ❌ out of scope |
| **Host-backed durable storage** | Named Docker volume, no host bind hook | ⚠️ see storage notes |
| **Exposure policy** (never bind `0.0.0.0`) | Floci violates it in child containers, unfixable by config | 🚨 see Safety |

## Safety — network exposure (default deny)

This laptop joins untrusted Wi-Fi. Every host-published port must bind a **specific** address,
never all-interfaces. Floci does not respect this: its child containers (k3s API `6500-6599`, ECR
registry `5100`, ELBv2 listeners) publish on `0.0.0.0`, and there is no config knob to stop them.

The lab responds two ways:

1. The emulator itself (`4566`) is published **loopback-only** via `cluster/floci-compose.yaml`.
2. `make audit-binds` is a **fail-closed** guard: it enumerates every Floci-owned container's
   published binds and the host's LISTEN sockets, and refuses to proceed on any all-interfaces
   exposure — unless `ALLOW_EXPOSED=1` (explicit override) or the pf backstop is installed.
3. `make pf-protect` installs a macOS `pf` anchor that drops inbound to the lab's ports on every
   non-loopback interface — the real mitigation for the child ports Floci won't let us pin.

**Never run the lab on public Wi-Fi without the pf backstop.**

## Quickstart

```bash
make deps           # bats, kcov (Homebrew)
make cluster-up     # Floci (loopback) + emulated EKS cluster + repo-local kubeconfig
eval "$(make aws-env)"   # point your shell's aws CLI at the emulator
aws eks list-clusters
kubectl --kubeconfig ./.kube/config get nodes
make cluster-down
```

`make help` lists every target.

## Layout

```
Makefile                 # help default; SDLC interface
cluster/
  floci.env              # pinned image digests, region, ports
  floci-compose.yaml     # Floci itself — loopback-published, digest-pinned
  cluster.tf             # (P2) Terraform aws_eks_cluster
scripts/
  lib.sh                 # pure helpers — unit-tested, 90% coverage-gated
  preflight.sh           # tool + docker + Floci reachability
  audit-binds.sh         # THE exposure guard — fail-closed
  floci-up.sh / -down.sh # manage the emulator via compose
  cluster-up.sh / -down.sh
  kubeconfig.sh          # aws eks update-kubeconfig -> ./.kube/config
  pf-protect.sh          # macOS pf backstop
  coverage.sh / coverage-exercise.sh
subprojects/             # (P3-P6) ecr, elbv2, pvc-demo, notes-graph
test/
  lib.bats               # unit
  cluster.bats           # (P7) live smoke
reports/                 # generated (gitignored)
```

## SDLC

- `make test` — unit suite, JUnit XML → `reports/testing/`.
- `make coverage` — `scripts/lib.sh` under kcov, lcov → `reports/coverage/`, **fails below 90%**.

## Verified findings

Established by building the lab against a live Floci v1.6.0 (details in the memory notes and
each subproject README):

- **Runs on Docker/Colima**, not Podman — `PLAN.md`'s Podman premise (V1) is retired.
- **ELBv2 `target-type=ip` forwards real HTTP** (V3): register the k3s container's IP on
  *Floci's own* network (not the k8s InternalIP) + a Service NodePort.
- **ELB listeners are made loopback-safe** by pre-publishing the listener range on the Floci
  container in compose — resolving PLAN's "ELB binds 0.0.0.0, unfixable" risk.
- **Storage is `local-path`**, node-local, dropped on `delete-cluster`; durability is via
  `make backup`/`restore` of the k3s named volume — not EBS.
- **ECR**: in-cluster pulls of the AWS-native URI work via Floci's injected containerd mirror;
  host pushes go via `localhost:5100` (Docker's HTTP exemption) to the same store.

## Status

Full build complete (PLAN.md Phases 0–7), each phase verified live. The cluster, ECR, ELBv2,
pvc-demo, and notes-graph subprojects all work end to end. Work is tracked in `beans`
(run `beans prime`). Run `make help` and each `subprojects/*/` `make help` to explore.
