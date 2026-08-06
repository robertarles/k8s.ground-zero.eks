# subprojects/pvc-demo

Exercises the Kubernetes PVC → StorageClass → PV binding lifecycle so the
mechanics are learned — **not** because this is how EBS works.

## ⚠️ This is NOT EBS

Floci has no EBS CSI driver. The default StorageClass is k3s's built-in
**`local-path`** provisioner: node-local, hostPath-style storage living inside
the k3s container's `/var/lib/rancher/k3s` volume. What it does and does not
teach:

| | local-path (this) | real EBS/CSI |
|---|---|---|
| PVC → PV binding lifecycle | ✅ same API | ✅ |
| survives pod restart | ✅ (verified here) | ✅ |
| survives node loss | ❌ node-local | ✅ network-attached |
| survives `delete-cluster` | ❌ volume is dropped | ✅ (EBS is independent) |
| dynamic provisioning, resize, snapshots | partial / no | ✅ |

## Use

```bash
make up       # namespace + PVC (local-path) + keeper pod
make verify   # write a marker, restart the pod, read it back (survives pod restart)
make down
```

## Durability across cluster recreation

local-path data lives in the `floci-eks-<cluster>` Docker volume, which Floci
**removes on `delete-cluster`**. To carry data across a recreate, use the root
`make backup` / `make restore` (they tar that volume to/from a host persistence
root). That is the honest analog of EBS durability here — an explicit,
out-of-band copy, not a property of the storage class.
