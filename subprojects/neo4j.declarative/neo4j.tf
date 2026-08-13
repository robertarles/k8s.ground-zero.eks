# Each raft core is now an ArgoCD Application (subprojects/gitops), not a
# Terraform-applied helm_release — ArgoCD owns reconciling the Neo4j Helm
# release from git going forward. Terraform's job here shrinks to: render
# and apply the Application object itself.
#
# Applied via null_resource + local-exec kubectl, NOT the Kubernetes
# provider's kubernetes_manifest resource: kubernetes_manifest needs the
# Application CRD's OpenAPI schema at PLAN time, which means the CRD
# (installed by subprojects/gitops's helm_release.argocd, a separate state
# file with no native Terraform dependency here) would have to already exist
# before `terraform plan` even runs — a real cross-subproject sequencing
# hazard. Same "imperative for runtime, Terraform for state" idiom already
# used by scripts/verify.sh etc.
resource "local_file" "argocd_app" {
  for_each = toset(var.servers)
  filename = "${path.module}/.rendered/application-${each.key}.yaml"
  content = templatefile("${path.module}/manifests/application.yaml.tftpl", {
    server               = each.key
    argocd_namespace     = var.argocd_namespace
    chart_version        = var.chart_version
    cluster_name         = var.cluster_name
    namespace            = kubernetes_namespace.neo4j.metadata[0].name
    gitops_repo_url      = var.gitops_repo_url
    gitops_repo_revision = var.gitops_repo_revision
  })
}

resource "null_resource" "argocd_app_apply" {
  for_each = toset(var.servers)
  triggers = {
    rendered_sha     = sha256(local_file.argocd_app[each.key].content)
    kubeconfig_path  = local.kubeconfig_path
    application_name = "neo4j-declarative-${each.key}"
    argocd_namespace = var.argocd_namespace
  }

  provisioner "local-exec" {
    command = "kubectl --kubeconfig ${self.triggers.kubeconfig_path} apply -f ${local_file.argocd_app[each.key].filename}"
  }

  # Static delete-by-name (not `-f <file>`) — the rendered file isn't
  # guaranteed to still exist at destroy time.
  provisioner "local-exec" {
    when    = destroy
    command = "kubectl --kubeconfig ${self.triggers.kubeconfig_path} delete application ${self.triggers.application_name} -n ${self.triggers.argocd_namespace} --ignore-not-found"
  }

  depends_on = [kubernetes_secret.neo4j_auth, local_file.argocd_app]
}
