#!/usr/bin/env bash
# Reconcile route definitions into real AWS ELBv2 objects against Floci.
#
# For each route (name listen ns service target_port [path]) we:
#   - create a managed NodePort mirror service (reusing the target's selector, so
#     app manifests are never touched); missing target -> skip (reconcile to reality)
#   - create an ip target group and register the k3s node's IP + that NodePort
#   - attach the target group to a listener on the (loopback-published) listen
#     port, as the default action or as a path-pattern rule
#
# Datapath: client -> 127.0.0.1:<listen> -> ELB listener (in floci) ->
#           k3s IP:NodePort -> kube-proxy -> pod.
#
# Collisions (duplicate route name, or the same listen+path twice) fail closed.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
source "$HERE/lib.sh"
set -a; . "$ROOT/cluster/floci.env"; set +a
export AWS_ENDPOINT_URL="$(floci_endpoint)" AWS_DEFAULT_REGION="$(aws_region)"
export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-test}" AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-test}"
export KUBECONFIG="$ROOT/.kube/config"

aws_() { aws "$@"; }
tf_out() { terraform -chdir="$ROOT/cluster" output -raw "$1" 2>/dev/null; }

vpc_id="$(tf_out vpc_id)"
mapfile -t subnets < <(terraform -chdir="$ROOT/cluster" output -json subnet_ids 2>/dev/null | jq -r '.[]')
[ -n "$vpc_id" ] && [ "${#subnets[@]}" -ge 2 ] || { echo "cluster networking not found — run 'make cluster-up'" >&2; exit 1; }

k3s_ip="$(docker inspect "$(eks_container)" \
  --format '{{ (index .NetworkSettings.Networks "cluster_default").IPAddress }}' 2>/dev/null)"
[ -n "$k3s_ip" ] || { echo "k3s container '$(eks_container)' not found — run 'make cluster-up'" >&2; exit 1; }
echo "k3s target IP (floci network): $k3s_ip"

# --- parse + validate routes ------------------------------------------------
declare -A seen_name seen_listen_path
names=(); listens=(); nss=(); svcs=(); tports=(); paths=()
while read -r name listen ns svc tport path; do
  [ -n "$name" ] || continue
  path="${path:-/}"
  [ -z "${seen_name[$name]:-}" ] || { echo "duplicate route name '$name' — fail closed" >&2; exit 1; }
  listener_port_in_range "$listen" || { echo "route '$name': listen port $listen not a valid port in ${ELB_PORT_MIN}-${ELB_PORT_MAX} — fail closed" >&2; exit 1; }
  is_valid_port "$tport" || { echo "route '$name': bad target port '$tport' — fail closed" >&2; exit 1; }
  key="$listen $path"
  [ -z "${seen_listen_path[$key]:-}" ] || { echo "collision: listen $listen path '$path' defined twice — fail closed" >&2; exit 1; }
  seen_name[$name]=1; seen_listen_path[$key]=1
  names+=("$name"); listens+=("$listen"); nss+=("$ns"); svcs+=("$svc"); tports+=("$tport"); paths+=("$path")
done < <(route_sources "$ROOT" | while read -r f; do [ -f "$f" ] && cat "$f"; done | routes_clean)

[ "${#names[@]}" -gt 0 ] || { echo "no routes defined"; exit 0; }

# --- clean slate (idempotent reconcile) -------------------------------------
"$HERE/down.sh" >/dev/null

# --- ALB --------------------------------------------------------------------
lbarn="$(aws_ elbv2 create-load-balancer --name "$(elb_lb_name)" --type application \
  --scheme internet-facing --subnets "${subnets[@]}" \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)"
echo "created ALB $(elb_lb_name)"

# --- per-route: mirror svc + target group -----------------------------------
declare -A tg_of nodeport_of
active_names=()
for i in "${!names[@]}"; do
  name="${names[$i]}"; ns="${nss[$i]}"; svc="${svcs[$i]}"; tport="${tports[$i]}"
  sel="$(kubectl -n "$ns" get svc "$svc" -o jsonpath='{.spec.selector}' 2>/dev/null || true)"
  if [ -z "$sel" ] || [ "$sel" = "null" ]; then
    echo "route '$name': target svc $ns/$svc missing — skipping (reconcile to reality)"
    continue
  fi
  msvc="$(managed_svc "$name")"
  kubectl -n "$ns" get svc "$svc" -o json | jq \
    --arg n "$msvc" --arg ns "$ns" --arg rn "$name" --argjson tp "$tport" '{
      apiVersion:"v1", kind:"Service",
      metadata:{name:$n, namespace:$ns, labels:{"elb-managed":"true","elb-route":$rn}},
      spec:{type:"NodePort", selector:.spec.selector,
            ports:[{name:"http", port:$tp, targetPort:$tp, protocol:"TCP"}]}
    }' | kubectl apply -f - >/dev/null
  nodeport="$(kubectl -n "$ns" get svc "$msvc" -o jsonpath='{.spec.ports[0].nodePort}')"
  tgarn="$(aws_ elbv2 create-target-group --name "$(tg_name "$name")" \
    --protocol HTTP --port "$nodeport" --target-type ip --vpc-id "$vpc_id" \
    --health-check-path "${paths[$i]}" \
    --query 'TargetGroups[0].TargetGroupArn' --output text)"
  aws_ elbv2 register-targets --target-group-arn "$tgarn" --targets Id="$k3s_ip",Port="$nodeport" >/dev/null
  tg_of[$name]="$tgarn"; nodeport_of[$name]="$nodeport"; active_names+=("$name")
  echo "route '$name' -> $ns/$svc via NodePort $nodeport (tg $(tg_name "$name"))"
done

# --- listeners + path rules -------------------------------------------------
declare -A listener_done
for i in "${!names[@]}"; do
  name="${names[$i]}"; listen="${listens[$i]}"; path="${paths[$i]}"
  [ -n "${tg_of[$name]:-}" ] || continue   # skipped route
  if [ -z "${listener_done[$listen]:-}" ]; then
    # pick a default route for this listen port: the one with path "/", else this one
    def="$name"
    for j in "${!names[@]}"; do
      if [ "${listens[$j]}" = "$listen" ] && [ "${paths[$j]}" = "/" ] && [ -n "${tg_of[${names[$j]}]:-}" ]; then
        def="${names[$j]}"; break
      fi
    done
    lsarn="$(aws_ elbv2 create-listener --load-balancer-arn "$lbarn" --protocol HTTP --port "$listen" \
      --default-actions Type=forward,TargetGroupArn="${tg_of[$def]}" \
      --query 'Listeners[0].ListenerArn' --output text)"
    listener_done[$listen]="$lsarn"
    echo "listener :$listen default -> route '$def'"
    # add path rules for the non-default routes on this listen port
    prio=1
    for j in "${!names[@]}"; do
      rn="${names[$j]}"
      [ "${listens[$j]}" = "$listen" ] || continue
      [ -n "${tg_of[$rn]:-}" ] || continue
      [ "$rn" = "$def" ] && continue
      aws_ elbv2 create-rule --listener-arn "$lsarn" --priority "$prio" \
        --conditions Field=path-pattern,Values="${paths[$j]}*" \
        --actions Type=forward,TargetGroupArn="${tg_of[$rn]}" >/dev/null
      echo "  rule ${paths[$j]}* -> route '$rn'"
      prio=$((prio + 1))
    done
  fi
done

echo
echo "== exposure check =="
"$ROOT/scripts/audit-binds.sh" || true
echo
echo "reconcile complete. Reach the ALB at 127.0.0.1:<listen> once targets are healthy ('make status')."
