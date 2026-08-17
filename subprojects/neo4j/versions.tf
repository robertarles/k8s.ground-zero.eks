terraform {
  required_version = ">= 1.6"
  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.33"
    }
    # Renders and applies the ArgoCD ApplicationSet manifest directly, with
    # real drift detection (a live read on every plan/apply) -- unlike
    # null_resource, which only remembers "I ran this once" and never
    # notices if the object was deleted outside of Terraform (e.g. a full
    # cluster wipe). Not the Kubernetes provider's own kubernetes_manifest
    # resource: that needs the ApplicationSet CRD's OpenAPI schema at PLAN
    # time, which would require cluster-infra/gitops's helm_release.argocd
    # (a separate Terraform state) to have already run first -- a real
    # cross-subproject sequencing hazard this provider avoids.
    kubectl = {
      source  = "alekc/kubectl"
      version = "~> 2.0"
    }
  }
}
