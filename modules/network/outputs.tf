output "vpc_id" {
  value = aws_vpc.this.id
}

output "private_subnet_ids" {
  value = [for az in var.azs : aws_subnet.private[az].id]
}

output "database_subnet_ids" {
  value = [for az in var.azs : aws_subnet.database[az].id]
}
