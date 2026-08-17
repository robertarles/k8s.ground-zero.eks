# cluster-infra/elbv2

The highest-value subproject. Replaces the sibling lab's hand-rolled haproxy +
`routes.conf` with the **real AWS ELBv2 control plane** (ALB, target groups,
listeners, path-pattern rules) while keeping the same datapath shape.

## Datapath (verified, V3)

```
client -> 127.0.0.1:<listen> -> ELB listener (in the floci container)
       -> k3s node IP:NodePort -> kube-proxy -> pod
```

Floci's ELBv2 forwards real HTTP. A target group with `target-type=ip` is
registered with the **k3s container's IP on Floci's own docker network** (not the
k8s InternalIP) plus a Service NodePort. See [[floci-elbv2-datapath]].

## Use

```bash
make demo          # deploy 2 backends -> reconcile -> curl through the ALB (acceptance)
# or:
make demo-up       # whoami-a, whoami-b (ClusterIP)
make apply         # routes.conf -> ALB + target groups + listener + path rules
make status        # ALB, listeners, target health, managed mirror services
make verify        # wait healthy, curl :8080/ (whoami-a) and :8080/b (whoami-b)
make down          # remove ALB/target groups/managed services
```

## Routes

`routes.conf`: `<name> <listen_port> <namespace> <service> <target_port> [path]`.
Routes sharing a listen port become one listener (path `/` is the default action,
others become path-pattern rules). Each subproject may drop its own
`<subproject>/elb-routes.conf` fragment, auto-included here.

Guarantees carried over from the sibling:
- **Reconcile to reality** — a missing target service is skipped.
- **Fail closed** on collisions (duplicate route name, or the same
  listen_port+path twice).
- **App manifests are never touched** — a managed NodePort *mirror* service
  (`elb-<name>`, labelled `elb-managed=true`) is created from the target's
  selector.

## Exposure — this is where PLAN's "unfixable" risk gets fixed

Floci binds ELB listeners to `0.0.0.0` *inside* the floci container. Because the
listener port range is pre-published **loopback-only** on that container
(`cluster/floci-compose.yaml`, `ELB_PORT_MIN..ELB_PORT_MAX`), listeners are
reachable at `127.0.0.1:<port>` but never on another interface. Listen ports
outside the range fail closed. `apply` runs the root `audit-binds` guard.
