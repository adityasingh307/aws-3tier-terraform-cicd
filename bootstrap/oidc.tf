variable "github_oidc_sub" {
  description = "Immutable GitHub OIDC subject pattern allowed to assume the role"
  type        = string
  default     = "repo:adityasingh307@58599892/aws-3tier-terraform-cicd@1485569345:*"
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]

  tags = {
    Project   = "aws-3tier-terraform-cicd"
    ManagedBy = "terraform-bootstrap"
  }
}

resource "aws_iam_role" "github_actions" {
  name = "github-actions-terraform-plan"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "token.actions.githubusercontent.com:sub" = var.github_oidc_sub
          }
        }
      }
    ]
  })

  tags = {
    Project   = "aws-3tier-terraform-cicd"
    ManagedBy = "terraform-bootstrap"
  }
}

resource "aws_iam_role_policy_attachment" "readonly" {
  role       = aws_iam_role.github_actions.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

resource "aws_iam_role_policy" "tfstate_access" {
  name = "terraform-state-s3-access"
  role = aws_iam_role.github_actions.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.tfstate.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.tfstate.arn}/*"
      }
    ]
  })
}

output "github_actions_role_arn" {
  description = "IAM Role ARN for GitHub Actions OIDC login"
  value       = aws_iam_role.github_actions.arn
}

resource "aws_iam_role" "github_actions_apply_dev" {
  name = "github-actions-terraform-apply-dev"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = "${trimsuffix(var.github_oidc_sub, "*")}environment:dev"
          }
        }
      }
    ]
  })

  tags = {
    Project   = "aws-3tier-terraform-cicd"
    ManagedBy = "terraform-bootstrap"
  }
}

resource "aws_iam_role_policy_attachment" "apply_dev_ec2" {
  role       = aws_iam_role.github_actions_apply_dev.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2FullAccess"
}

resource "aws_iam_role_policy_attachment" "apply_dev_rds" {
  role       = aws_iam_role.github_actions_apply_dev.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonRDSFullAccess"
}

resource "aws_iam_role_policy_attachment" "apply_dev_secrets" {
  role       = aws_iam_role.github_actions_apply_dev.name
  policy_arn = "arn:aws:iam::aws:policy/SecretsManagerReadWrite"
}

resource "aws_iam_role_policy_attachment" "apply_dev_ssm_read" {
  role       = aws_iam_role.github_actions_apply_dev.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMReadOnlyAccess"
}

resource "aws_iam_role_policy" "apply_dev_state_and_iam" {
  name = "terraform-apply-dev-state-and-iam"
  role = aws_iam_role.github_actions_apply_dev.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.tfstate.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.tfstate.arn}/*"
      },
      {
        Effect = "Allow"
        Action = [
          "iam:CreateRole",
          "iam:DeleteRole",
          "iam:GetRole",
          "iam:TagRole",
          "iam:UntagRole",
          "iam:ListRolePolicies",
          "iam:ListAttachedRolePolicies",
          "iam:AttachRolePolicy",
          "iam:DetachRolePolicy",
          "iam:ListInstanceProfilesForRole",
          "iam:PassRole",
          "iam:CreateInstanceProfile",
          "iam:DeleteInstanceProfile",
          "iam:GetInstanceProfile",
          "iam:TagInstanceProfile",
          "iam:UntagInstanceProfile",
          "iam:AddRoleToInstanceProfile",
          "iam:RemoveRoleFromInstanceProfile"
        ]
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/aws-3tier-dev-app-ssm-role",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:instance-profile/aws-3tier-dev-app-instance-profile"
        ]
      }
    ]
  })
}

output "github_actions_apply_dev_role_arn" {
  description = "IAM Role ARN for gated GitHub Actions dev apply/destroy"
  value       = aws_iam_role.github_actions_apply_dev.arn
}
