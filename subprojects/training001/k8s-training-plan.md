# Kubernetes Training Plan — ground-zero.eks (Floci-emulated EKS)

**Owner:** Robert
**Purpose:** A repeatable curriculum for learning Kubernetes in "large chunks" — enough
to be productive on EKS without absorbing the entire CNCF landscape first.
**Substrate:** the existing **`k8s.ground-zero.eks`** lab — a
[Floci](https://floci.io)-emulated AWS EKS control plane (`aws eks` / `elbv2` / `ecr` +
Terraform) sitting in front of a single `rancher/k3s` container on Docker/Colima. No UTM
VMs to build; the cluster is `make cluster-up` away.
**Secondary purpose:** Paste-able context for Claude. Starting a new conversation with
this file (or the Current State section) removes the need to re-explain the setup.

> **Where the lab lives:** `~/src/robertarles/k8s.ground-zero.eks/`. Every `make` command
> below is run from that directory. This training doc is also vendored there at
> `subprojects/training001/k8s-training-plan.md`.

---

## 0. How to use this

- The **Current State** block is the only part that changes often. Update it as you go.
- Each phase has **exercises** and a **done when** test. The done-when is the point —
  reading about a PVC and having deleted one are different states of knowledge.
- Run the whole thing more than once. Second pass should take about a fifth as long
  and is where the object model actually sets.
- Anything marked `[verify]` is a claim that may have drifted since this was written
  (2026-08). Check it before trusting it.
- **Honesty rule:** this substrate teaches the k8s object model and the *AWS
  control-plane paradigm* fully, and teaches EBS/CSI, autoscaling, multi-node
  scheduling, and IRSA **not at all**. Rows marked 📖 **reference-only** below are
  reading, not exercises — you can't run them here. Do not learn the wrong lesson from
  the emulator.

### Current State

```
Pass number:        1
Current phase:      0 (not started)
Lab substrate:      k8s.ground-zero.eks (Floci over Docker/Colima)
Cluster:            groundzero (emulated EKS API + 1 k3s node)
Cluster up:         no  (run: make cluster-up)
aws-env sourced:    no  (run: eval "$(make aws-env)")
Blocked on:         —
```

---

## 1. Scope

### In scope — the core object model

| Object             | What it is                                         | The one thing that surprises people                                            |
|--------------------|----------------------------------------------------|--------------------------------------------------------------------------------|
| Pod                | 1+ co-scheduled containers, shared netns + volumes | you almost never create one directly                                           |
| Deployment         | stateless replicas + rollout strategy              | rollbacks are cheap; use them                                                  |
| StatefulSet        | ordered, stable identity + per-replica PVC         | scaling down does **not** delete the PVCs                                      |
| DaemonSet          | 1 pod per node                                     | how agents/log shippers get deployed (one node here — see caveat)              |
| Job / CronJob      | run-to-completion                                  | `backoffLimit` and `ttlSecondsAfterFinished`                                   |
| Service            | stable virtual IP + DNS in front of pods           | ClusterIP / NodePort / LoadBalancer are three very different things            |
| Ingress            | L7 HTTP routing                                    | useless without a controller — so the emulated ELBv2 (`subprojects/elbv2`)     |
| ConfigMap / Secret | injected config                                    | Secrets are base64, not encrypted, by default                                  |
| PVC / StorageClass | storage request + how it gets fulfilled            | binds to a *place* that constrains scheduling; here it's `local-path`, not EBS |
| Namespace          | scope boundary                                     | not a security boundary on its own                                             |
| ServiceAccount     | pod identity                                       | on real EKS this becomes IRSA / Pod Identity — 📖 not enforced here            |

### Also in scope — the AWS paradigm this lab *does* teach

- `kubectl` — as a daily driver, not a lookup exercise
- **The real AWS control plane** — drive the cluster with `aws eks`, `aws elbv2`,
  `aws ecr`, and **Terraform** against the emulator. This is the lab's strongest reason
  to exist: the APIs and IaC are real even though the compute is a k3s container.
- **ELBv2 (ALB / target groups / listeners / path rules)** — via `subprojects/elbv2`.
  Real control plane + real HTTP forwarding.
- **ECR (push / pull / in-cluster pulls)** — via `subprojects/ecr`. A genuine OCI
  registry with a containerd mirror injected into the cluster.

### 📖 Reference-only (real EKS; **not runnable on this substrate**)

These are the pillars of real EKS Auto Mode. The emulator has none of them; read Phase 3
for *the diff*, but you cannot exercise these here.

- **EBS CSI driver** — the emulator uses k3s `local-path`. No CSI, no AZ-pinning, no
  snapshots/resize.
- **Karpenter / node autoscaling / nodegroups** — nodegroups are metadata; there is one
  k3s node. Nothing scales.
- **IRSA / Pod Identity** — the ServiceAccount→IAM hook is not enforced; the role ARN is
  a fake string.
- **EFS / RWX volumes**, **immutable Bottlerocket nodes**, **metrics-server**.
- **kubeadm** — read-only, deferred (see §8).

### Explicitly out of scope (pass 1)

Operators and CRDs, admission webhooks, service mesh, RBAC beyond "a ServiceAccount
exists", NetworkPolicy, HPA/VPA tuning, GitOps tooling, cluster upgrades.

---

## 2. Target architecture

No VMs to build. The substrate already exists in `k8s.ground-zero.eks`; you bring it up
and point your shell at it.

```mermaid
graph TB
  subgraph mac["terminus — macOS host"]
    shell["your shell + kubectl + aws CLI<br/>KUBECONFIG=./.kube/config<br/>AWS_ENDPOINT_URL=127.0.0.1:4566"]
    subgraph colima["Docker (Colima)"]
      floci["floci/floci server<br/>emulated EKS / ELBv2 / ECR / IAM<br/>loopback :4566"]
      k3s["rancher/k3s container<br/>the single 'node'<br/>local-path storage"]
      ecr["registry:2<br/>ECR store :5100"]
    end
  end

  shell -->|"aws eks / elbv2 / ecr, terraform"| floci
  shell -->|"kubectl via kubeconfig"| k3s
  floci -->|provisions / fronts| k3s
  floci -->|ELBv2 datapath: listener -> NodePort| k3s
  k3s -->|containerd mirror pulls| ecr
```

**Why this instead of UTM VMs:** the lab is already built, digest-pinned, and
reproducible. You trade real multi-node compute (which the plan never needed for the
object model) for the *real AWS API surface* and a one-command bring-up.

**Networking & safety:** Floci publishes the emulator on loopback only, but its child
containers (k3s API, ECR, ELB listeners) bind `0.0.0.0` and can't be configured
otherwise. On untrusted Wi-Fi run `make pf-protect` first; `make cluster-up` runs a
fail-closed `audit-binds` gate that refuses to proceed on an unmitigated exposure. `[verify]`

---

## 3. Phase 0 — Bring up the lab

Goal: a working cluster and a shell that talks to both the k8s API and the AWS API, in
under five minutes, with one recipe.

### 0.1 One-time setup

From `~/src/robertarles/k8s.ground-zero.eks/`:

```bash
make deps           # docker, aws, kubectl, floci image — asks before installing each
make deps-dev       # bats, kcov (Homebrew) — only needed to run the lab's own tests
make preflight      # verifies docker (Colima), aws/kubectl/jq, Floci reachability
```

If you're on untrusted Wi-Fi, install the firewall backstop once per boot:

```bash
make pf-protect     # macOS pf anchor dropping lab ports on non-loopback ifaces (sudo)
```

### 0.2 Bring the cluster up

```bash
make cluster-up          # Floci (loopback) + emulated EKS cluster + repo-local kubeconfig
eval "$(make aws-env)"   # point THIS shell's aws + kubectl at the emulator
```

`make aws-env` exports `AWS_ENDPOINT_URL`, region, fake creds, and
`KUBECONFIG=./.kube/config`. Source it in every new terminal you use for the lab —
without it, `kubectl` falls back to `~/.kube/config` (no context for this cluster) and
`aws` talks to real AWS.

### 0.3 Confirm it works

```bash
aws eks list-clusters                 # the emulated control plane answers
kubectl get nodes -o wide             # one Ready k3s node
make status                           # nodes + image-pinning warning
```

### 0.4 Teardown / reset

```bash
make cluster-down       # delete the emulated cluster + repo-local kubeconfig
make cluster-recreate   # down then up, from scratch
```

**Note:** `cluster-down`/`recreate` drops the `local-path` data volume. To carry PVC data
across a recreate, use `make backup` / `make restore` (see Phase 2).

### Done when

- `make cluster-up` + `eval "$(make aws-env)"` gives you a shell where **both**
  `kubectl get nodes` and `aws eks list-clusters` succeed.
- You can `cluster-down` and `cluster-up` back to a Ready node in under five minutes,
  no manual steps.

---

## 4. Phase 1 — Object model muscle memory

Everything here is raw YAML. No Helm, no Kustomize, no generators beyond
`kubectl create --dry-run=client -o yaml`. All of this runs unchanged on the single k3s
node.

### Exercises

1. `kubectl run` a single pod. Kill it. Observe that nothing brings it back.
2. Write a Deployment by hand. Scale it 1 → 5 → 2. Watch `kubectl get pods -w`.
3. Change the image tag. Watch the rollout. `kubectl rollout undo`. Do it again with a
   deliberately broken tag and watch the rollout stall rather than break the old pods.
4. Front it with a ClusterIP Service. Reach it from another pod by DNS name.
5. Change it to NodePort. Reach it from the host on the node's port. Change it to
   `type: LoadBalancer` and see what k3s's built-in servicelb does — then note that on
   *real* EKS this would provision an NLB, and that in this lab L7/ALB exposure is done
   deliberately through `subprojects/elbv2` instead (Phase 2, exercise 5).
6. Add a ConfigMap as env vars, then as a mounted file. Change it. Note which one
   updates live and which needs a pod restart.
7. Add liveness and readiness probes. Make the readiness probe fail on purpose and watch
   the pod leave the Service's endpoints while staying Running.
8. Set resource requests high enough that a pod can't be scheduled. Read the Pending
   event. This is the single most common real-world failure mode. (On one node, request
   more CPU/memory than the node has — `kubectl describe node` shows Allocatable.)
9. Deploy a DaemonSet. Confirm exactly one pod lands (one node). **Caveat:** the
   "add a node, watch it land" moment isn't available here — nodegroups are metadata and
   the cluster is a single container. That specific lesson is 📖 reference-only; see
   Phase 3.

### Commands to have in your fingers

`get -o wide`, `get -o yaml`, `describe`, `logs -f --previous`, `exec -it`,
`port-forward`, `get events --sort-by=.lastTimestamp`, `explain <resource>.<field>`,
`apply --dry-run=server`, `diff`.

`kubectl explain` and `kubectl get events` are the two that most people never learn and
then spend years guessing instead.

### Done when

You can write a Deployment + Service + ConfigMap from memory, without reference, and
diagnose a Pending pod and a CrashLoopBackOff from `describe` and `logs` alone.

---

## 5. Phase 2 — State, ingress, and deliberate breakage

The lab ships ready-made subprojects for the storage and ingress exercises. Run them
first for a known-good baseline, then reproduce the moves by hand.

### Exercises

1. Postgres (or any writer) as a **StatefulSet** with a `volumeClaimTemplate` using
   `storageClassName: local-path`. Write data. The lab's `subprojects/pvc-demo`
   (`make up` / `make verify` / `make down`) demonstrates the PVC → PV binding lifecycle
   end to end; `subprojects/notes-graph` is a fuller StatefulSet example.
2. Delete the pod. Confirm data survived and the same PVC re-attached. (`pvc-demo`'s
   `make verify` does exactly this: write a marker, restart, read it back.)
3. Scale the StatefulSet to 0, then back to 1. Note the PVC was **not** deleted.
4. The storage lesson that *does* transfer: `local-path` is node-local, hostPath-style
   storage pinned inside the k3s container. It survives pod restart but **not**
   `cluster-down` — the volume is dropped. This is the exact shape of the durability
   problem EBS solves on real EKS (network-attached, survives node loss). Practice the
   honest analog: `make backup` before a recreate, `make restore` after, to carry data
   across. That explicit out-of-band copy *is* the point — durability is not a property
   of `local-path` the way it is of EBS. 📖 The AZ-pinning / node-affinity behavior of
   real EBS is reference-only here.
5. Expose something HTTP through the **emulated ELBv2 ALB** — `subprojects/elbv2`
   (`make demo` for the full path, or `demo-up` → `apply` → `status` → `verify`). Add a
   second path rule by editing `routes.conf` (`<name> <listen_port> <ns> <svc>
   <target_port> [path]`) and re-running `make apply`. This is the real `aws elbv2`
   control plane driving listeners, target groups, and path-pattern rules — the closest
   thing to a real ALB you'll get on a laptop. (A plain k8s `Ingress` via k3s's Traefik
   also works, but the ELBv2 path is the one worth your time here.)
6. Delete a PVC while its pod is running. Observe the finalizer holding it in
   `Terminating` until the consumer goes away.
7. `kubectl drain` the node's workload with `--force`/`--ignore-daemonsets` and watch
   eviction; add a PodDisruptionBudget and observe how it constrains eviction.
   **Caveat:** with a single node there's nowhere to reschedule, so evicted pods go
   Pending rather than moving — you see the eviction and PDB *mechanics*, not a true
   rebalance. The multi-node drain-and-reschedule is 📖 reference-only.
8. Deploy a Job that fails. Watch `backoffLimit` exhaust.

### Done when

You can predict, before running it, what will survive: pod deletion, node drain, PVC
deletion, `make backup`/`restore`, and `kubectl delete -f` on the whole manifest — and
you know which survival properties are `local-path` artifacts vs. real EBS behavior.

---

## 6. Phase 3 — The EKS diff

The payoff phase. On this substrate it has two halves: what you **can** exercise (the AWS
control-plane paradigm) and what you can only **read** (the real Auto Mode compute/storage
behavior the emulator doesn't implement). Knowing which is which *is* the lesson.

### 6a. What you exercise here — the AWS control plane is real

You are already driving the cluster through genuine AWS APIs against the emulator:

```bash
eval "$(make aws-env)"
aws eks describe-cluster --name groundzero
aws elbv2 describe-load-balancers      # after subprojects/elbv2 make apply
aws ecr describe-repositories          # after subprojects/ecr make repo
terraform -chdir=cluster plan          # the cluster itself is IaC
```

Exercises:

1. **ECR round-trip** — `subprojects/ecr` `make demo`: create a repo, push an image,
   run a pod that pulls the AWS-native `…dkr.ecr.<region>…` URI via the injected
   containerd mirror, digest-match. Note the two verified quirks (host push goes via
   `localhost:5100`; `aws ecr describe-images` doesn't index registry-direct pushes).
2. **ELBv2 as control plane** — re-read `subprojects/elbv2` `make status`: ALB,
   listeners, target-group health, and the managed NodePort "mirror" services it creates
   (`elb-managed=true`) rather than editing your app manifests. This is how a real ALB
   controller reconciles, minus the in-cluster controller.
3. **IaC** — read `cluster/cluster.tf`. Note it declares `aws_eks_cluster`, a VPC, and
   subnets against the emulator endpoint. `terraform plan` a trivial change. This is the
   real Terraform AWS provider surface.

### 6b. The diff you can only read (📖 reference — real EKS Auto Mode)

Apply your Phase 1–2 manifests unchanged and catalog what would differ on real EKS. The
right-hand column is **not** what this lab does — it's the target you're being honest
about not having.

| What changes | This lab (Floci + k3s) | Real EKS Auto Mode |
|---|---|---|
| StorageClass | `local-path`, hostPath, node-pinned, dropped on recreate | EBS CSI, real volume, **AZ**-pinned, independent lifecycle |
| RWX volumes | not available | EFS, separate driver, separate cost |
| `type: LoadBalancer` | k3s servicelb (host port); ALB via emulated ELBv2 | provisions a real NLB / ALB |
| Ingress / L7 | emulated `aws elbv2` driven from CLI, loopback datapath | ALB provisioned by a controller **outside** your cluster |
| Nodes | one k3s container; nodegroups are metadata | Karpenter provisions on demand from Pending pods |
| Node access | it's a container you can `docker exec` into | none — immutable Bottlerocket AMIs |
| Pod identity | fake role ARN, not enforced | ServiceAccount → IAM role (IRSA / Pod Identity) |
| Pod IPs | flannel overlay inside the container | real VPC IPs, consume subnet address space |

### 6c. If you want the *compute* half for real

The emulator can't teach Karpenter, EBS AZ-pinning, or IRSA. When you want those, spin up
a genuine cluster, do just those exercises, and tear it down:

```bash
eksctl create cluster --name learn --region us-west-2 --enable-auto-mode   # [verify] flag/config
# ... 30-replica scale-up to watch nodes appear; read NodePool/NodeClass ...
eksctl delete cluster --name learn --region us-west-2
```

`[verify]` — eksctl exposes Auto Mode via an `autoModeConfig` block in the cluster config
file; the CLI flag may differ by version. **Cost discipline:** Auto Mode compute carries a
per-vCPU premium and NLBs/ALBs bill hourly; delete the cluster at the end of every session
and verify no orphaned load balancers or EBS volumes remain. This is the only part of the
plan that costs money — everything else runs free on the ground-zero.eks lab.

### Done when

You can explain, for each row of the 6b table, *why* it differs — and for each you can say
whether you exercised it here (6a) or only read it (6b), and why the emulator can't do the
latter.

---

## 7. Phase 4 — Helm, as a consumer only

Runs against the k3s node like any other manifests.

1. `helm install` a chart you didn't write (ingress-nginx, or Postgres).
2. `helm template` it and **read the rendered YAML**. Recognize every object in it.
   If you can't, go back to Phase 1 — that recognition is the whole test.
3. `helm get values`, `helm diff upgrade`, `helm rollback`.
4. Do **not** author a chart this pass.

### Done when

`helm template <chart> | kubectl apply -f -` feels like an obvious thing you could do,
rather than a magic incantation.

---

## 8. Deferred: kubeadm

After Phase 4, if you still want it. One raw EC2 or local VM, `kubeadm init`, install a
CNI by hand, join a worker. The value is understanding what k3s and EKS are hiding: etcd,
the API server / scheduler / controller-manager split, certificate rotation, and why CNI
is a separate install at all.

This teaches you nothing you will use on EKS Auto Mode, and nothing the ground-zero.eks
lab exercises. It's a "how does the machine work" exercise, not an on-ramp.

---

## 9. Progress log

Append one line per session. Terse is fine.

```
DATE        PHASE  WHAT HAPPENED / WHAT BROKE
----------  -----  --------------------------
```

---

## 10. Open questions

- [ ] Does `make pf-protect` need re-running each boot, or does the pf anchor persist?
- [ ] Is running the lab on the target Wi-Fi safe with pf-protect, or should it stay
      off-network entirely?
- [ ] Worth standing up a real `eksctl --enable-auto-mode` cluster (Phase 6c) at least
      once to make the reference-only rows concrete?
- [ ] Is a shared registry mirror already covered by `subprojects/ecr`, or worth
      extending?
- [ ] Which of these lessons transfer to the Harness delegate/kubeconfig story at work?
