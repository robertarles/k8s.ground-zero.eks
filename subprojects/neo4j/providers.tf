# Reads the same repo-local kubeconfig the rest of this repo's kubectl CLI
# usage already does (scripts/kubeconfig.sh) — no separate auth story to
# build: this cluster is Floci-emulated EKS, reached entirely via the
# exec-plugin kubeconfig checked out at <repo-root>/.kube/config. Also used
# directly by the kubectl_manifest resource in neo4j.tf.
locals {
  kubeconfig_path = "${path.module}/../../.kube/config"
}

provider "kubernetes" {
  config_path = local.kubeconfig_path
}

provider "kubectl" {
  config_path = local.kubeconfig_path
}
