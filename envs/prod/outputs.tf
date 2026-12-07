output "alb_url" {
  description = "HTTP URL of the Application Load Balancer"
  value       = "http://${module.compute.alb_dns_name}"
}

output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer"
  value       = module.compute.alb_dns_name
}

output "asg_name" {
  description = "Name of the application Auto Scaling Group"
  value       = module.compute.asg_name
}

output "db_endpoint" {
  description = "Connection endpoint for the private RDS PostgreSQL instance"
  value       = module.database.db_endpoint
}

output "db_master_user_secret_arn" {
  description = "Secrets Manager ARN storing the RDS-managed master password"
  value       = module.database.master_user_secret_arn
}
