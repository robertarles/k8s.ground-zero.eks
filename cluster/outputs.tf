output "cluster_name" {
  value       = aws_eks_cluster.gz.name
  description = "Name of the emulated EKS cluster."
}

output "cluster_endpoint" {
  value       = aws_eks_cluster.gz.endpoint
  description = "k3s API server endpoint Floci assigned (host port 6500-6599)."
}

output "cluster_status" {
  value       = aws_eks_cluster.gz.status
  description = "Cluster status (expected ACTIVE)."
}
