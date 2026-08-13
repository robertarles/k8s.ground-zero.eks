resource "kubernetes_namespace" "neo4j" {
  metadata {
    name = var.namespace
  }
}

# Mirrors neo4j.enterprise/manifests/secret.yaml — same NEO4J_AUTH shape the
# chart's neo4j.passwordFromSecret (values/base.yaml) expects. Inline here
# for the lab; a real cluster would source this from a sealed/external
# secret instead.
resource "kubernetes_secret" "neo4j_auth" {
  metadata {
    name      = "neo4j-declarative-auth"
    namespace = kubernetes_namespace.neo4j.metadata[0].name
    labels    = { app = "neo4j-declarative" }
  }

  data = {
    NEO4J_AUTH = "neo4j/${var.neo4j_password}"
  }

  type = "Opaque"
}
