# The raft's topology (how many cores, and their names) now lives in
# servers.yaml, watched directly by ArgoCD via an ApplicationSet git
# generator -- NOT in this Terraform config. Terraform's job here shrinks
# further: render and apply the ONE ApplicationSet object; ArgoCD generates
# and reconciles one Application per servers.yaml entry from there on,
# with zero further Terraform/kubectl involvement to add/remove a core.
#
# Applied via the kubectl_manifest resource (alekc/kubectl provider), which
# gives real drift detection -- a live read against the cluster on every
# plan/apply -- unlike a null_resource + local-exec kubectl apply (the
# previous approach here), which only remembers "I ran this once" and never
# notices if the object was deleted outside of Terraform. Confirmed live
# (2026-08-17): after a full cluster wipe+recreate, the null_resource
# version silently did nothing on 'make up' because Terraform's state still
# believed the ApplicationSet existed. Not the Kubernetes provider's own
# kubernetes_manifest resource: that needs the ApplicationSet CRD's OpenAPI
# schema at PLAN time, which would require cluster-infra/gitops's
# helm_release.argocd (a separate Terraform state) to have already run
# first -- a real cross-subproject sequencing hazard kubectl_manifest avoids
# by not validating against the live schema at plan time.
resource "kubectl_manifest" "argocd_applicationset" {
  yaml_body = templatefile("${path.module}/manifests/applicationset.yaml.tftpl", {
    argocd_namespace     = var.argocd_namespace
    chart_version        = var.chart_version
    cluster_name         = var.cluster_name
    namespace            = kubernetes_namespace.neo4j.metadata[0].name
    gitops_repo_url      = var.gitops_repo_url
    gitops_repo_revision = var.gitops_repo_revision
  })

  depends_on = [kubernetes_secret.neo4j_auth]
}
