# subprojects/neo4j.enterprise

A Neo4j **Enterprise** causal cluster — 3 cores, raft-replicated — deployed
via the official Neo4j Helm charts. Phase 0: lab-only, running on the
Floci-emulated EKS cluster this repo already runs everything else on. The
goal is a deployment shape (charts + values overlay) that reproduces on real
AWS EKS dev/prod later, not a one-off lab hack — see "Reproducing on real
EKS" below.

## Why Helm, unlike the other subprojects

Every other subproject here is raw `kubectl apply -f manifests/`. This one
isn't: Neo4j's own documented path for clustering on Kubernetes today is
their official Helm chart family (`neo4j/neo4j`, one release per core, tied
together by a shared `neo4j.name` and Kubernetes-native discovery). Hand-
rolling raft/discovery config from scratch would be re-deriving what the
vendor already ships and tests — not appropriate for something meant to
reach production.

## Licensing

Runs with `neo4j.acceptLicenseAgreement: eval` (see `values/lab.yaml`) — no
real Enterprise license key, evaluation/lab use only. Before pointing this
at anything beyond this lab, get a real commercial key and switch to
`acceptLicenseAgreement: "yes"` with the key mounted via the chart's
`licenses` volume (see `values/eks.yaml`) — never commit it.

## Resource sizing — read this before `make up`

This host's Colima VM is capped at **2 CPU / 2GiB** total, shared with k3s
itself and everything else Floci runs. 3 Enterprise cores is a lot to ask of
that. `values/lab.yaml` sizes each core down to a 256Mi heap / 128Mi
pagecache / 512Mi memory limit specifically to fit — this proves the cluster
forms, replicates, and self-heals; it is not a performance test. If pods sit
`Pending` or get `OOMKilled`, bump Colima's memory first (disruptive — stops
every container Floci runs):

```bash
colima stop && colima start --cpu 4 --memory 8
```

## Use

```bash
make deps     # install helm if missing
make up       # deploy all 3 cores (idempotent); first run pulls the enterprise image
make expose   # add the HTTP browser (server-1) to the ALB
make forward  # port-forward 7474 (browser) + 7687 (bolt) to the seed core
make status   # pods/services/statefulsets/PVCs + helm releases
make verify   # write+replicate a marker, kill one core (self-heal), down/up, check ALB
make down     # remove the workload, KEEP data+backups PVCs
make destroy  # delete the namespace + all data (irreversible)
```

Default auth is `neo4j / labpassword` (see `manifests/secret.yaml`).

## Connecting

- **Neo4j Browser (web UI):** http://127.0.0.1:8082/browser/ — note the
  `/browser/` path. The bare root (`http://127.0.0.1:8082/`, what `make
  verify` curls) always returns Neo4j's JSON discovery document, by design;
  the actual Browser app is served at `/browser/`. If the Browser's
  auto-connect banner shows an unreachable internal address for Bolt
  (`172.x.x.x:7687` — the pod's own advertised address), run `make forward`
  and manually set the connect URL to `bolt://localhost:7687`.
- **A driver / cypher-shell / Neo4j Desktop:** run `make forward` (foreground;
  port-forwards 7474 + 7687 from core `server-1`), then connect to
  `bolt://localhost:7687` with `neo4j` / `labpassword`. Only `server-1` is
  reachable this way — a `neo4j://` routing driver can discover the other 2
  cores once connected, but they aren't independently forwarded.

## Data lifecycle — two different guarantees

- **Pod / node loss (minority of cores):** self-heals automatically. Raft
  re-elects, the StatefulSet reschedules the pod, it rejoins the cluster on
  its own — no data loss, no manual step. `make verify` kills `server-3`'s
  pod and asserts this.
- **Total loss (quorum gone, or `make destroy`):** raft *cannot* self-heal
  from this — Neo4j's own docs are direct: "you must create a new cluster
  and restore the databases." That's what `make backup` / `make recover`
  are for (see below). `make down` keeps every core's `data`/`backups` PVC,
  so a routine `down && up` never needs this path.

## Backup and recovery

`make backup` runs an online `neo4j-admin database backup` on the seed core
and copies the artifact **out of the cluster** to
`~/.local/share/floci-eks/neo4j-enterprise-backups/` — the in-cluster
`backups` PVC survives a pod restart or `make down`, but not `make destroy`
or a total cluster loss, so it alone isn't a disaster-recovery story.

`make recover [ARGS=<backup-dir>]` rebuilds `neo4j` on a fresh 3-core cluster
from that host-side backup (defaults to the latest one). **This is a first
cut** — the restore sequencing (`scripts/recover.sh`) is synthesized from
Neo4j's documented standalone- and clustered-restore procedures but has not
yet been exercised end-to-end in this repo. Run a real drill and fix
whatever breaks before trusting it in an actual incident.

What's deliberately out of scope here, and belongs in real production
operations work instead: backup retention/scheduling, shipping backups
off-cluster (S3), and alerting on backup-job failure.

## Exposure

HTTP browser only, through the existing `elbv2` subproject
(`elb-routes.conf`, listener `8082`, targeting core `server-1`) — same
constraint as `notes-graph`: Bolt is a binary protocol an HTTP ALB can't
carry, and a cluster-aware driver needs to see all 3 cores for routing
anyway. Use `make forward` for Bolt.

## Reproducing on real EKS (later, not wired up yet)

`values/eks.yaml` is a documented placeholder — no `make` target applies it.
It sketches: a real EBS-CSI storage class, restored (default) pod
anti-affinity across nodes, a real license key, and an AWS NLB pinned to
Elastic IPs (`values/eks.yaml`'s `service.beta.kubernetes.io/aws-load-balancer-*`
annotations) as the "stable, configurable public address" mechanism —
Floci has no cloud LoadBalancer controller, so that story can't be proven
here, only in the placeholder. When that phase starts: split it into
`values/dev.yaml` / `values/prod.yaml`, fill in the storage-class and EIP
TODOs, and wire real Makefile targets.
