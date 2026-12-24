output "cluster_name" {
  value = aws_eks_cluster.this.name
}

output "security_group_id" {
  description = "Group EKS attaches to the control plane and every managed node"
  value       = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
}
