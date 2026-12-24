output "endpoint" {
  value = aws_db_instance.this.endpoint
}

output "secret_arn" {
  description = "Secrets Manager entry with the generated password"
  value       = aws_db_instance.this.master_user_secret[0].secret_arn
}
