variable "namespace" {
  type        = string
  default     = "neo4j-heimdall"
  description = "Namespace for the 3-core Neo4j Enterprise raft."
}

variable "cluster_name" {
  type        = string
  default     = "neo4j-heimdall"
  description = "Shared neo4j.name tying the 3 releases' discovery together."
}

variable "chart_version" {
  type = string
  # Pinned deliberately, matching this repo's pin-everything convention
  # (see cluster/floci.env's k3s pin).
  default     = "2026.7.1"
  description = "neo4j/neo4j chart version."
}

variable "neo4j_password" {
  type        = string
  default     = "labpassword"
  sensitive   = true
  description = "Lab-only password baked into the NEO4J_AUTH secret."
}

variable "servers" {
  type        = list(string)
  default     = ["neo4j-server-1", "neo4j-server-2", "neo4j-server-3", "neo4j-testserver-4"]
  description = "One Helm release per raft core."
}

variable "argocd_namespace" {
  type        = string
  default     = "argocd"
  description = "Namespace ArgoCD (subprojects/gitops) runs in — where the Application objects are created."
}

variable "gitops_repo_url" {
  type = string
  # Deterministic from subprojects/gitops's own defaults (git_namespace,
  # gitea_admin_user, repo name) — override only if those were changed.
  default     = "http://gitea-http.git-server.svc.cluster.local:3000/gitops/k8s.ground-zero.eks.git"
  description = "In-cluster Gitea URL ArgoCD's repo-server reads values/*.yaml from — see subprojects/gitops's 'gitea_in_cluster_url' output."
}

variable "gitops_repo_revision" {
  type        = string
  default     = "main"
  description = "Git revision of gitops_repo_url ArgoCD tracks."
}
