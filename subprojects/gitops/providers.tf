# Same pattern as neo4j.declarative/providers.tf — both providers read the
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
