#!/usr/bin/env bash
# Lab-only helpers, layered on top of the neo4j subproject's portable config
# mirrors (../lib.sh). Everything in this file is Floci-lab-specific and does
# NOT travel with the reusable neo4j content (values/*.yaml, chart reference,
# Application/ApplicationSet template) into a real dev/prod deployment — see
# k8s.ground-zero.eks-6btr and k8s.ground-zero.eks-2f2l.
_ND_LAB_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib.sh
source "$_ND_LAB_LIB_DIR/../lib.sh"

# HTTP browser listener on the ALB (must be inside the loopback-published
# range). Lab-only: a real dev/prod EKS deployment has a real Ingress/ALB
# Controller, not Floci's emulated elbv2 stack.
nd_http_listen() { printf '%s' "${ND_HTTP_LISTEN:-8083}"; }

# Host-side backup destination — survives `make destroy` (namespace
# deletion), which the in-cluster `backups` PVC does not. Lab-only: this
# laptop-driven, host-filesystem backup flow is not how a real prod
# deployment does backup/recovery — see k8s.ground-zero.eks-4e90, which
# scopes that as a documented runbook (likely an in-cluster CronJob + real
# object storage), not a portable script.
nd_backup_dir() { printf '%s' "${ND_BACKUP_DIR:-$HOME/.local/share/floci-eks/neo4j-heimdall-backups}"; }
