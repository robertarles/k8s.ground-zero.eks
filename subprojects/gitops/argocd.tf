# ArgoCD itself — the GitOps controller that will own reconciling the Neo4j
# Helm release (see subprojects/neo4j.declarative) from the Gitea repo below,
# once bootstrapped. This is Terraform's last direct involvement in that
# release's lifecycle: from here on, Terraform provisions substrate and
# bootstraps the controller; the controller applies application state.
resource "helm_release" "argocd" {
  name       = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.argocd_chart_version
  namespace  = kubernetes_namespace.argocd.metadata[0].name
  timeout    = 300

  values = [file("${path.module}/values/argocd-lab.yaml")]
}
