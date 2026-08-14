# The raft's topology (how many cores, and their names) now lives in
# servers.yaml, watched directly by ArgoCD via an ApplicationSet git
# generator -- NOT in this Terraform config. Terraform's job here shrinks
# further: render and apply the ONE ApplicationSet object; ArgoCD generates
# and reconciles one Application per servers.yaml entry from there on,
# with zero further Terraform/kubectl involvement to add/remove a core.
#
# Applied via null_resource + local-exec kubectl, NOT the Kubernetes
# provider's kubernetes_manifest resource: kubernetes_manifest needs the
# ApplicationSet CRD's OpenAPI schema at PLAN time, which means the CRD
# (installed by subprojects/gitops's helm_release.argocd, a separate state
# file with no native Terraform dependency here) would have to already exist
# before `terraform plan` even runs — a real cross-subproject sequencing
# hazard. Same "imperative for runtime, Terraform for state" idiom already
# used by scripts/lab/verify.sh etc.
resource "local_file" "argocd_applicationset" {
  filename = "${path.module}/.rendered/applicationset-neo4j.yaml"
  content = templatefile("${path.module}/manifests/applicationset.yaml.tftpl", {
    argocd_namespace     = var.argocd_namespace
    chart_version        = var.chart_version
    cluster_name         = var.cluster_name
    namespace            = kubernetes_namespace.neo4j.metadata[0].name
    gitops_repo_url      = var.gitops_repo_url
    gitops_repo_revision = var.gitops_repo_revision
  })
}

resource "null_resource" "argocd_applicationset_apply" {
  triggers = {
    rendered_sha        = sha256(local_file.argocd_applicationset.content)
    kubeconfig_path     = local.kubeconfig_path
    applicationset_name = "heimdall-neo4j"
    argocd_namespace    = var.argocd_namespace
  }

  provisioner "local-exec" {
    command = "kubectl --kubeconfig ${self.triggers.kubeconfig_path} apply -f ${local_file.argocd_applicationset.filename}"
  }

  # Static delete-by-name (not `-f <file>`) — the rendered file isn't
  # guaranteed to still exist at destroy time. Deleting the ApplicationSet
  # cascades to its generated Applications (owner references), which in turn
  # cascade-delete the rendered Helm resources via their own finalizer —
  # same PVC-retention guarantee as before (StatefulSet-managed PVCs aren't
  # part of Helm's pruned resource set).
  provisioner "local-exec" {
    when    = destroy
    command = "kubectl --kubeconfig ${self.triggers.kubeconfig_path} delete applicationset ${self.triggers.applicationset_name} -n ${self.triggers.argocd_namespace} --ignore-not-found"
  }

  depends_on = [kubernetes_secret.neo4j_auth, local_file.argocd_applicationset]
}
