# subprojects/notes-graph

neo4j 5.20 as a StatefulSet, ported from the sibling kind lab. The reference
workload for the Floci-EKS substrate: real storage, real exposure through the
ELBv2 subproject.

## What changed from the kind port

- **Storage → `local-path`** (k3s built-in) via a `volumeClaimTemplate`, instead
  of the sibling's host-backed static `host-local` PV. No `__NODE__` rendering,
  no static PV object. ⚠️ This is node-local, **not** EBS — see
  [`../pvc-demo`](../pvc-demo). Durability across `delete-cluster` is via the
  root `make backup`/`restore`.
- **No `prep-storage` chown Job.** That existed only to fix Podman's virtiofs
  `nobody` squash on macOS host mounts. Floci's storage is the k3s container's
  Linux-native volume, so `securityContext.fsGroup: 7474` is sufficient
  (verified: the pod comes up and writes `/data` with no prep Job).
- **Exposure via ELBv2**, not haproxy. `elb-routes.conf` publishes the HTTP
  browser on ALB listener `8081` (inside the loopback range). Bolt is a binary
  protocol unsuited to an HTTP ALB — use `make forward`.

## Use

```bash
make up        # deploy neo4j (idempotent); first run pulls the image
make expose    # add neo4j to the ALB (curl http://127.0.0.1:8081/)
make forward   # port-forward 7474 (browser) + 7687 (bolt) to localhost
make verify    # write a marker node, down/up, assert data survived; check ALB
make down      # remove workload, KEEP data (PVC retained)
make destroy   # delete namespace + data
```

Default auth is `neo4j / notespassword` (see `manifests/secret.yaml`).

## Data lifecycle

`make down` deletes the StatefulSet but keeps its PVC `data-neo4j-0`, so
`down && up` preserves the graph (verified). `make destroy` deletes the
namespace and therefore the PVC and its data.
