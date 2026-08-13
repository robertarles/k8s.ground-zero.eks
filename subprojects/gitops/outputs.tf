output "argocd_namespace" {
  value       = kubernetes_namespace.argocd.metadata[0].name
  description = "Namespace ArgoCD runs in."
}

output "git_namespace" {
  value       = kubernetes_namespace.git_server.metadata[0].name
  description = "Namespace Gitea runs in."
}

output "gitea_in_cluster_url" {
  value       = "http://gitea-http.${kubernetes_namespace.git_server.metadata[0].name}.svc.cluster.local:3000"
  description = "URL ArgoCD's repo-server (in-cluster) reaches Gitea at — use as the base for gitops_repo_url in subprojects/neo4j."
}
