# k8s.ground-zero.eks

A reproducible local laboratory whose substrate is a **[Floci](https://floci.io)-emulated AWS EKS
cluster**. Experiments are driven through the **real AWS control plane** — `aws eks`, `aws elbv2`,
`aws ecr`, Terraform — instead of bespoke local tooling. The point is the *paradigm*: learn AWS
load balancing, registries, IAM-shaped auth, and IaC by using the actual APIs, against something
free that runs on a laptop.

Sibling to [`k8s.ground-zero`](../k8s.ground-zero) (the kind-on-Podman lab). Both exist; that one
is the kind lab, this one is the AWS lab.

## Safety — network exposure (default deny)

Floci does not run on loopback: its child containers (k3s API `6500-6599`, ECR
registry `5100`, ELBv2 listeners) publish on `0.0.0.0`, and there is no config knob to stop them.

The project responds two ways:

1. The emulator itself (`4566`) is published **loopback-only** via `cluster/floci-compose.yaml`.
2. `sudo` required: `make pf-protect` installs a macOS `pf` anchor that drops inbound to the lab's ports on every
   non-loopback interface — the real mitigation for the child ports Floci won't let us pin.

**Never run this lab on public Wi-Fi without the pf backstop.**

## Quickstart

```bash
make deps           # docker, aws, kubectl, floci image — asks before installing each
make deps-dev       # bats, kcov (Homebrew) — only needed to run this lab's own tests
make cluster-up     # Floci (loopback) + emulated EKS cluster + repo-local kubeconfig
eval "$(make aws-env)"   # point your shell's aws CLI at the emulator
make aws-profile # setup local access to lab
make kubeconfig  # setup local access to lab
aws eks list-clusters
kubectl get nodes
make cluster-down
```

`make help` lists every target.

## Layout

```pre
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
cluster-infra/            # lab-only Bootstrap infra, standing in for a platform team: elbv2, gitops
subprojects/              # deployable workloads/training: ecr, neo4j, notes-graph, pvc-demo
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

- **Should run on Docker and Colima** Colima is the tested base.
- **ELBv2 `target-type=ip` forwards real HTTP** Makes the cluster ports available to your localhost (V3): register the k3s container's IP on
  *Floci's own* network (not the k8s InternalIP) + a Service NodePort.
- **ELB listeners are made loopback-safe** by pre-publishing the listener range on the Floci
  container in compose — resolving PLAN's "ELB binds 0.0.0.0, unfixable" risk.
- **Storage is `local-path`**, node-local, dropped on `delete-cluster`; durability is via
  `make backup`/`restore` of the k3s named volume — not EBS.
- **ECR**: in-cluster pulls of the AWS-native URI work via Floci's injected containerd mirror;
  host pushes go via `localhost:5100` (Docker's HTTP exemption) to the same store.
