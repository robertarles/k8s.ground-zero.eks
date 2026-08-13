# In-cluster git server ArgoCD's repo-server reads from. Runs inside the
# same k3s cluster as ArgoCD (not a sibling Floci-network container) so
# reachability is ordinary in-cluster Service DNS — no new networking
# assumptions beyond what the Neo4j pods already rely on to find each other.
#
# Content gets IN via `git push` from the laptop, over HTTP, through the
# elbv2 ALB route in elb-routes.conf (port 8084) — see scripts/bootstrap-repo.sh.
# The official chart is used deliberately, not a hand-rolled git-http-backend
# container — same "prefer a vendor chart over re-deriving a solved problem"
# reasoning as neo4j.enterprise's README ("Why Helm, unlike the other subprojects").
resource "helm_release" "gitea" {
  name       = "gitea"
  repository = "https://dl.gitea.com/charts/"
  chart      = "gitea"
  version    = var.gitea_chart_version
  namespace  = kubernetes_namespace.git_server.metadata[0].name
  timeout    = 300

  values = [file("${path.module}/values/gitea-lab.yaml")]

  set {
    name  = "gitea.admin.username"
    value = var.gitea_admin_user
  }

  set_sensitive {
    name  = "gitea.admin.password"
    value = var.gitea_admin_password
  }
}
