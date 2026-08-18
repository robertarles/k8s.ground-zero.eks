# Porting this lab to another machine

How to run `k8s.ground-zero.eks` on a different Mac (or evaluate other Docker
setups). This is a **planning and bootstrap guide** — not a promise that every
environment is supported without changes.

See [README.md](README.md) for what the lab is and [Safety](README.md#safety--network-exposure-default-deny)
for the exposure policy.

## Summary

| Scenario                                               | Verdict                                                                 |
| ---                                                    | ---                                                                     |
| Another mac, tools installed, Docker Desktop or Colima | **Works today** — clone, `pf-protect`, `cluster-up` (~15–30 min)        |
| Docker Desktop instead of Colima/Lima CLI              | **Works** — Colima appears in docs/errors but is not required           |
| Entire workflow inside a Docker container              | **Not supported** — Floci needs host `docker.sock` and host loopback    |
| Linux + Docker Engine                                  | **Mostly works** — replace macOS `pf-protect`; not a first-class target |

---

## Architecture (what must be true on the target)

Floci runs as a Docker container and uses the **host Docker socket** to spawn
sibling containers (k3s, ECR registry):

```
make / aws / kubectl / terraform  (host)
        │
        ▼ 127.0.0.1:4566
   floci container  ──docker.sock──►  floci-eks-groundzero (k3s)
                                   └──  floci-ecr-registry (:5100)
```

Hard requirements:

1. A reachable **Docker daemon** (`docker info` succeeds).
2. **`/var/run/docker.sock`** available to the Floci compose service (see
   `cluster/floci-compose.yaml`).
3. **Loopback reachability** at `127.0.0.1:4566` (Floci) and
   `127.0.0.1:8080–8099` (ELBv2 listener range) from wherever you run
   `aws`/`curl`/browser tests.
4. Pass the **exposure gate** at the end of `make cluster-up` (see below).

The `floci` CLI is **not** required — this repo starts Floci via
`docker compose` and a digest-pinned image in `cluster/floci.env`.

---

## What travels in git vs what is recreated locally

Gitignored paths (empty on a fresh clone):

| Path | Purpose |
| --- | --- |
| `.kube/config` | Repo-local kubeconfig |
| `.floci-data/` | Floci emulator persistence |
| `cluster/terraform.tfstate*` | Terraform VPC + EKS state |
| `reports/` | Test and coverage output |

A fresh clone plus `make cluster-up` rebuilds all of the above. No secrets are
committed (`AWS_ACCESS_KEY_ID=test`, etc., live in `cluster/floci.env`).

Optional host paths (outside the repo):

| Path | Purpose |
| --- | --- |
| `~/.aws/` profile `groundzero` | Written by `make aws-profile` |
| `~/.local/share/floci-eks/backups/` | k3s volume tarballs from `make backup` |

---

## Scenario A: Another Mac (dependencies already installed)

Assumption: `docker`, `docker compose`, `aws`, `kubectl`, `terraform`, `jq`,
`curl`, `make`, and `bash` are on `PATH`, and the Docker daemon is running.

### 1. Clone and align tool versions

```bash
git clone <repo-url> k8s.ground-zero.eks
cd k8s.ground-zero.eks
```

Pinned in [mise.toml](mise.toml) (optional but recommended):

```bash
mise install    # terraform 1.9, kubectl 1.29, jq 1.7
```

Runtime deps (docker, aws, kubectl, the pinned Floci image) — checks for each and
asks before installing anything missing:

```bash
make deps
```

Dev/test extras (Homebrew):

```bash
make deps-dev   # bats-core, kcov — needed for make test / make coverage
```

Verify before first bring-up:

```bash
docker info
aws --version
kubectl version --client
terraform version    # >= 1.6; repo pins 1.9 via mise
jq --version
```

**AWS CLI:** must support `endpoint_url` in profiles (`aws configure set
endpoint_url …`). AWS CLI v2 is fine.

**Architecture:** Terraform provider binaries are fetched for your platform on
`terraform init` (the lock file may have been generated on `darwin_arm64`).

### 2. Bootstrap the lab

```bash
make aws-profile          # idempotent; writes ~/.aws profile "groundzero"
sudo make pf-protect      # macOS pf backstop — see Exposure gate
make cluster-up
export AWS_PROFILE=groundzero
kubectl get nodes
```

Alternative shell wiring:

```bash
eval "$(make aws-env)"    # exports AWS_* + KUBECONFIG for this shell
```

The Makefile sets `KUBECONFIG` to `./.kube/config`. Run `make` targets from
the repo root, or export `KUBECONFIG=$(pwd)/.kube/config` yourself.

### 3. Exposure gate (will fail bring-up if ignored)

Floci child containers (k3s API `6500–6599`, ECR `5100`) publish on
`0.0.0.0`. The parent Floci container and ELB range are loopback-pinned in
compose; the children are not fixable by config.

`make cluster-up` runs `audit-binds` and **exits non-zero** unless:

- `make pf-protect` is loaded (recommended on untrusted networks), **or**
- `ALLOW_EXPOSED=1 make cluster-up` (explicit override — do not use on public
  Wi‑Fi)

On a new Mac, treat `sudo make pf-protect` as part of bootstrap, not an optional
extra.

### 4. Verify

```bash
aws --profile groundzero eks list-clusters
kubectl cluster-info
make test                 # live tests skip gracefully if cluster is down
```

Subprojects: `cd subprojects/<name> && make help` (e.g. `ecr`, `elbv2`,
`pvc-demo`, `notes-graph`).

### 5. Migrate state from an existing machine (optional)

For continuity instead of a fresh lab:

| What | From | How |
| --- | --- | --- |
| Floci emulator data | `.floci-data/` | Copy directory into repo root |
| k3s cluster data | Docker volume `floci-eks-groundzero` | Or tarball from `make backup` |
| Terraform state | `cluster/terraform.tfstate` | Copy before `terraform apply` on new host |

Restore workflow:

```bash
make cluster-down
make restore              # from ~/.local/share/floci-eks/backups/ tarball
make cluster-up
```

### 6. Resource sizing

Default Docker VM allocations may be too small for heavy subprojects.

| Workload | Suggested Docker VM |
| --- | --- |
| Core lab (cluster + ecr + elbv2) | 2 CPU / 4 GiB minimum |
| `subprojects/neo4j` (3 cores) | **4 CPU / 8 GiB** |

On Colima: `colima stop && colima start --cpu 4 --memory 8`  
On Docker Desktop: **Settings → Resources**.

### 7. Git hooks (optional)

Commits use [.githooks/pre-commit](.githooks/pre-commit) (requires `gitleaks`).
Hooks are not auto-installed:

```bash
git config core.hooksPath .githooks
brew install gitleaks
```

### Estimated time (deps already installed)

| Step | Time |
| --- | --- |
| Clone + tool check | ~5 min |
| First `make cluster-up` (pulls, terraform) | ~5–15 min |
| `pf-protect` + verify | ~2 min |
| **Total to working lab** | **~15–30 min** |

---

## Scenario B: Docker without Colima or Lima

macOS always runs Linux containers inside a VM. “Without Lima/Colima” means
**Docker Desktop** (or Rancher Desktop, etc.) — not “no VM.”

### B1. Docker Desktop on macOS (supported in practice)

Colima is the documented convention on the original host; the code checks
`docker info`, not `colima status`.

| Area | Colima-specific? | On Docker Desktop |
| --- | --- | --- |
| Floci + `docker.sock` | No | Same `/var/run/docker.sock` mount |
| Loopback binds | No | Same `127.0.0.1` semantics |
| `preflight.sh` error text | Says “start Colima” | Misleading only — start Docker Desktop |
| `subprojects/ecr/scripts/trust.sh` | **Yes** | Optional; default push uses `localhost:5100` |
| `neo4j` sizing docs | Colima commands | Use Docker Desktop → Resources |
| `audit-binds` | Mentions Colima forwarding | Still applies; exposure gate unchanged |

Bootstrap is identical to Scenario A:

```bash
make aws-profile
sudo make pf-protect
make cluster-up
```

**ECR push note:** the supported host push path is `localhost:5100` (see
`subprojects/ecr/README.md`). `make trust` in the ECR subproject edits Colima's
`daemon.json`; on Docker Desktop, add the registry to
`~/.docker/daemon.json` manually if you need the optional native-host push flow.

### B2. Running the lab from inside a Docker container (not supported)

Floci must mount the host Docker socket and spawn sibling containers. Running
`make cluster-up` from a dev container without re-plumbing networking breaks:

| Issue | Why |
| --- | --- |
| Loopback | `127.0.0.1:4566` inside the dev container ≠ host loopback |
| `pf-protect` | macOS `pf` on the host; ineffective from inside a container |
| ELBv2 demos | Assume the client hits `127.0.0.1:<listener>` on the same network namespace as the tools |
| `audit-binds` | Audits host listeners; diverges in a containerized workflow |

Supporting this would require a dedicated dev image, host `docker.sock` mount,
consistent in-container tooling, and likely revisiting the loopback-only safety
model — not a clone-and-go port.

### B3. Linux + Docker Engine (partial)

Most scripts are portable bash. Differences:

- `make pf-protect` is **macOS-only** — use host firewall rules or
  `ALLOW_EXPOSED=1` in controlled environments.
- Same `docker.sock` and loopback assumptions apply.
- Not documented or CI-tested as a first-class target in this repo.

---

## Dependency reference

### Required to run the lab

| Tool | Version / notes |
| --- | --- |
| Docker + Compose | Daemon reachable; pulls images on first run; `make deps` |
| AWS CLI v2 | Profile `endpoint_url` support; `make deps` |
| kubectl | 1.29 pinned in mise.toml; `make deps` |
| Floci image | Pinned digest in cluster/floci.env; `make deps` |
| terraform | >= 1.6; 1.9 pinned in mise.toml |
| jq | 1.7 pinned in mise.toml |
| curl, make, bash | Used by scripts and Makefile |

### Required for SDLC targets

| Tool | Install |
| --- | --- |
| bats-core | `make deps-dev` |
| kcov | `make deps-dev` |

### Not required for the lab substrate

| Tool | Notes |
| --- | --- |
| `floci` CLI | Compose + pinned image replaces it |
| `colima` / `lima` | Any Docker provider with a working socket |
| `beans` | Agent task tracker only |
| `gitleaks` | Commits only, if hooks enabled |

### Images pulled on first run (plan time/bandwidth)

- `floci/floci@sha256:eab36252…` (server v1.6.0, see `cluster/floci.env`)
- `rancher/k3s:v1.34.1-k3s1`
- `registry:2` (via Floci, for ECR)
- Subproject images as needed (`busybox`, Neo4j Enterprise, etc.)

---

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `cluster-up` fails at exposure check | Child containers on `0.0.0.0` | `sudo make pf-protect`, or `ALLOW_EXPOSED=1` (trusted network only) |
| `docker daemon not reachable` | Docker not running | Start Docker Desktop / Colima / your provider |
| `Floci not reachable at http://127.0.0.1:4566` | Floci not up | `make floci-up` or full `make cluster-up` |
| `kubectl` talks to wrong cluster | Wrong kubeconfig | `export KUBECONFIG=$(pwd)/.kube/config` or use `make` targets |
| Terraform provider errors on new arch | Stale `.terraform` | `terraform -chdir=cluster init -upgrade` |
| neo4j pods Pending / OOMKilled | Docker VM too small | Raise CPU/RAM (see Resource sizing) |
| ECR push to DNS host fails | Expected without `trust` | Push to `localhost:5100` (default path) |

---

## Quick bootstrap (copy-paste)

```bash
git clone <repo-url> k8s.ground-zero.eks
cd k8s.ground-zero.eks
mise install                    # optional
make aws-profile
sudo make pf-protect
make cluster-up
export AWS_PROFILE=groundzero
kubectl get nodes
```
