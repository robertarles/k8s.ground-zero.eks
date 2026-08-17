# cluster-infra/gitops

Bootstraps the two controllers `subprojects/neo4j` needs to become
GitOps-driven: **Gitea** (an in-cluster git server) and **ArgoCD** (the
controller that continuously reconciles application state from it). Neither
is useful alone in this lab, so they're bootstrapped together rather than as
separate subprojects.

## Why an in-cluster git server, not a real GitHub remote

This repo has no git remote at all — everything so far has been a local
checkout. Rather than make an external hosting/account decision for what's
still lab work, Gitea runs **inside** the same k3s cluster ArgoCD runs in.
ArgoCD's `repo-server` then reaches it over ordinary in-cluster Service DNS —
the same kind of reachability the Neo4j pods already rely on to find each
other, so this introduces no new networking assumptions. The tradeoff: since
the actual repo content lives on the laptop, it has to be **pushed in** over
HTTP (through the `elbv2` ALB, port 8084) rather than mounted in — see
`scripts/bootstrap-repo.sh`.

## Why Gitea, not a hand-rolled git server

Prefer an official, vendor-maintained chart over re-deriving auth and repo
lifecycle handling that a real product already solved.

## Use

```bash
make deps            # install terraform + helm if missing
make up               # install Gitea + ArgoCD, wait for both rollouts
make expose           # (Re)reconcile the ELBv2 so Gitea + the ArgoCD UI are on the ALB
make bootstrap-repo   # push this monorepo into Gitea (one-time; idempotent to re-run)
make open             # open the ArgoCD UI (persistent, via the ALB) in the default browser
make forward          # port-forward the ArgoCD UI to localhost:8085 (foreground), prints the admin password
make info             # print the ArgoCD UI URL(s) + admin login -- no browser, no port-forward
make status           # gitea/argocd pods + services + ArgoCD Application sync status
```

Two ways to reach the ArgoCD UI, same `admin` login either way (password in
`argocd-initial-admin-secret`, printed by `open`, `forward`, and `info`):

- `make open` — persistent, via the ALB at `127.0.0.1:8086` (needs `make
  expose` to have run at least once). Leave it bookmarked; it stays up as
  long as the cluster does, no foreground process to babysit.
- `make forward` — a `kubectl port-forward` loop to `127.0.0.1:8085`,
  foreground-only, no dependency on `elbv2`. Useful if the ALB itself is
  what you're debugging.

`make bootstrap-repo` prints the in-cluster Gitea URL to use as
`subprojects/neo4j`'s `gitops_repo_url` Terraform variable — see
that subproject's README for the rest of the one-time bootstrap sequence
(it's recorded there since that's the config ArgoCD ends up reconciling).

`make down` removes Gitea + ArgoCD but keeps their namespaces/PVCs (their
git data and ArgoCD's own state survive). `make destroy` removes everything,
including Gitea's repo data — irreversible.

## Durability across a total cluster recreation

**This lab is destroyed and recreated often** (`make cluster-recreate` at the
repo root), so this matters: Gitea's PVC uses `storageClassName: local-path`,
the same node-local storage class Neo4j's PVCs use. That means Gitea's git
data physically lives in the same `floci-eks-<cluster>` Docker-managed
volume the root README already documents as **dropped on delete-cluster** —
nothing here is special-cased or more durable than what Neo4j already has.

The existing, unmodified root-level mechanism covers it automatically:

```bash
make backup     # (repo root) BEFORE cluster-down/cluster-recreate — tars the whole k3s volume
make cluster-down
scripts/restore.sh   # BEFORE cluster-up — untars into the fresh volume
make cluster-up
```

This is a **whole-cluster** snapshot — it restores Neo4j's PVCs and Gitea's
PVC together as one unit, not a Gitea-specific mechanism. Skipping it around
a recreate means starting from an empty Gitea (though ArgoCD's own
`Application` objects and ArgoCD itself are Terraform/cluster state, not
Gitea data, so they come back via the normal `make up` sequence regardless).

**Fallback if a backup was skipped**: the laptop's own monorepo checkout is
the actual source of truth being pushed *from* — Gitea is a relay ArgoCD
reads, not the origin. Worst case, re-run `make bootstrap-repo` to re-push
into a freshly empty Gitea. That recovers the deployed config, but not
Gitea's own operational history (commit metadata as Gitea recorded it,
etc.) — a fallback, not a substitute for the volume backup above.

## Known simplifications (lab-only)

- The **whole monorepo** is pushed into Gitea, not a slimmer subtree — harmless
  for a loopback-only, local-only git server. `git subtree split` is the
  alternative if a slimmer mirror is ever wanted.
- Gitea's admin password is a fixed lab default (`labpassword`), passed via
  `set_sensitive` so it's never rendered into a committed values file — but
  it is embedded in `.git/config`'s remote URL by `bootstrap-repo.sh`, same
  lab-only tradeoff already made for Neo4j's own auth secret.
- No TLS/ingress for either Gitea or ArgoCD — both serve plain HTTP, matching
  every other subproject's "no cloud LoadBalancer controller in Floci"
  constraint.
