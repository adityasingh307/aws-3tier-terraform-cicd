output "db_endpoint" {
  description = "Connection endpoint for the PostgreSQL instance"
  value       = aws_db_instance.main.endpoint
}

output "db_port" {
  description = "Port on which the PostgreSQL instance accepts connections"
  value       = aws_db_instance.main.port
}

output "db_security_group_id" {
  description = "Security group ID of the database tier"
  value       = aws_security_group.db.id
}

output "master_user_secret_arn" {
  description = "Secrets Manager ARN storing the RDS-managed master password"
  value       = aws_db_instance.main.master_user_secret[0].secret_arn
}
