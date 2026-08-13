# Same pattern as subprojects/neo4j/providers.tf — both providers read the
# repo-local kubeconfig kubectl/helm already use (scripts/kubeconfig.sh).
locals {
  kubeconfig_path = "${path.module}/../../.kube/config"
}

provider "kubernetes" {
  config_path = local.kubeconfig_path
}

provider "helm" {
  kubernetes {
    config_path = local.kubeconfig_path
  }
}
