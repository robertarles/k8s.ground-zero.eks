variable "argocd_namespace" {
  type        = string
  default     = "argocd"
  description = "Namespace ArgoCD's controller/server/repo-server run in."
}

variable "git_namespace" {
  type        = string
  default     = "git-server"
  description = "Namespace the in-cluster Gitea instance runs in."
}

variable "gitea_chart_version" {
  type        = string
  default     = "12.7.0"
  description = "Pinned gitea-charts/gitea chart version."
}

variable "argocd_chart_version" {
  type        = string
  default     = "10.3.3"
  description = "Pinned argo/argo-cd chart version."
}

variable "gitea_admin_user" {
  type        = string
  default     = "gitops"
  description = "Gitea admin username — also the org/user namespace repos are pushed under."
}

variable "gitea_admin_password" {
  type        = string
  default     = "labpassword"
  sensitive   = true
  description = "Lab-only Gitea admin password — never rendered into a values file, only passed via set_sensitive."
}

variable "gitea_http_listen" {
  type        = number
  default     = 8084
  description = "ALB listen port (elbv2 range) Gitea's HTTP interface is reachable on from the laptop."
}
