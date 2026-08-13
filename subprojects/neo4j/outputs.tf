output "namespace" {
  value       = kubernetes_namespace.neo4j.metadata[0].name
  description = "Namespace the raft cluster runs in."
}

# No release-status output anymore — ArgoCD owns the Helm releases, not
# Terraform. Check `kubectl -n argocd get application` / `make status`
# instead of a terraform output.
