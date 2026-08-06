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

output "vpc_id" {
  value       = aws_vpc.gz.id
  description = "VPC id for ELBv2 target groups."
}

output "subnet_ids" {
  value       = [aws_subnet.a.id, aws_subnet.b.id]
  description = "Subnet ids for the load balancer."
}
