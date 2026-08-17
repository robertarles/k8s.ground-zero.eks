resource "kubernetes_namespace" "argocd" {
  metadata {
    name = var.argocd_namespace
  }
}

resource "kubernetes_namespace" "git_server" {
  metadata {
    name = var.git_namespace
  }
}
