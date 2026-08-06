# subprojects/ecr

Real ECR against the Floci-emulated control plane. Replaces the sibling lab's
`gz-registry`. Floci runs a genuine `registry:2` and injects a `registries.yaml`
mirror into every k3s cluster at creation, so **in-cluster pulls of the
AWS-native ECR reference work with no retagging**.

## Use

```bash
make demo          # repo -> push -> in-cluster pull + digest match (the acceptance test)
# or step by step:
make repo          # aws ecr create-repository (idempotent)
make push          # aws ecr get-login-password | docker login ... ; docker push
make verify        # run a pod from <acct>.dkr.ecr.<region>.localhost:5100/<repo>:<tag>
make ls            # registry catalog for the repo
make down          # delete pod/namespace + repository
```

Knobs: `REPO` (default `notes-graph`), `TAG` (`dev`), `IMAGE` (local image to push,
`busybox:1.36`), `NS` (`ecr-demo`).

## Two verified facts about Floci's ECR

1. **Host push over HTTP.** Docker refuses HTTP to the DNS host
   `…dkr.ecr.<region>.localhost:5100` (real ECR is HTTPS, and Docker's
   `insecure-registries` CIDRs only match IP-literal hosts). We push to
   `localhost:5100` instead — the *same* `registry:2` store — via Docker's
   localhost exemption. Manifests still reference the AWS-native URI, which the
   in-cluster containerd mirror resolves. `make trust` enables the direct
   native-host push (edits Colima's Docker config; restarts Docker).
2. **The ECR API doesn't index registry-direct pushes.** `aws ecr
   describe-images` reflects control-plane metadata, which does not see images
   pushed straight to the registry. In-cluster pulls (the point) are unaffected.

## Caveat (carry forward)

The mirror set is snapshotted into each cluster at creation. If the registry is
recreated on a different port, existing clusters need the documented repair:
`docker cp registries.yaml <k3s-container>:/etc/rancher/k3s/registries.yaml && docker restart <k3s-container>`.

## Exposure

The `floci-ecr-registry` container self-publishes `5100` on `0.0.0.0` — covered
by the root `make audit-binds` guard.
