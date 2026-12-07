# aws-3tier-terraform-cicd

Terraform project that deploys a 3-tier web architecture on AWS (`ap-south-1` Mumbai) using reusable modules and GitHub Actions.

I built this to practice running infrastructure the way teams actually do it: no hardcoded AWS keys, no open SSH ports, automated lint/security/cost checks on every Pull Request, and a manual approval gate before anything is applied or destroyed.

**Contents:** [How It Works](#how-it-works) | [Design Choices](#design-choices) | [Dev vs Prod Cost](#dev-vs-prod-cost) | [CI/CD Workflows](#cicd-workflows) | [Repo Structure](#repo-structure) | [How to Run It Yourself](#how-to-run-it-yourself) | [Verification & Cleanup](#verification--cleanup)

---

## How It Works

The stack splits AWS networking into three separate layers across two Availability Zones (`ap-south-1a` and `ap-south-1b`):

```mermaid
---
config:
  htmlLabels: false
  flowchart:
    htmlLabels: false
---
flowchart LR
    User(["Browser / curl"]) -->|HTTP :80| ALB

    subgraph VPC["VPC (ap-south-1, 2 AZs)"]
        direction LR

        subgraph Public["Public Subnets"]
            direction TB
            ALB["Application<br/>Load Balancer"]
            NAT["NAT Gateway<br/>1 dev / 2 prod"]
        end

        subgraph PrivateApp["Private App Subnets"]
            direction TB
            ASG["EC2 Auto Scaling<br/>70% CPU target<br/>No public IP"]
        end

        subgraph PrivateDB["Private DB Subnets"]
            direction TB
            RDS[("RDS PostgreSQL 18<br/>Encrypted<br/>Private only")]
        end
    end

    ALB -->|HTTP| ASG
    ASG -->|TCP :5432| RDS
    ASG -.->|Outbound HTTPS| NAT

    SSM(["AWS SSM<br/>Session Manager"]) -.->|Shell access| ASG
    SM(["AWS Secrets<br/>Manager"]) -.->|DB password| RDS
```

**Request flow:**
1. Incoming traffic hits the **Application Load Balancer (ALB)** in the public subnets.
2. The ALB forwards traffic to EC2 instances running inside an **Auto Scaling Group (ASG)** in private subnets. The instances have no public IPs and only accept traffic from the ALB security group.
3. The application tier connects to **RDS PostgreSQL 18** on port `5432`. The database sits in its own private subnets and only accepts connections from the app security group.
4. Private EC2 instances reach the internet (for packages and the SSM agent) through a **NAT Gateway**.

---

## Design Choices

* **Keyless GitHub Actions ([AWS OIDC](https://docs.github.com/en/actions/concepts/security/openid-connect)):** Zero IAM access keys are stored in GitHub. Instead, `bootstrap/` creates two separate IAM roles:
  * `github-actions-terraform-plan` — read-only role used on Pull Requests to run `terraform plan`.
  * `github-actions-terraform-apply-dev` — write role restricted by its IAM trust policy so it can **only** be assumed when a workflow runs inside the `dev` GitHub Environment (after a human approves it).
* **No SSH or Bastion host ([SSM Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html)):** Port 22 is closed on every security group. EC2 instances attach the `AmazonSSMManagedInstanceCore` policy so you can open a shell or run commands directly through AWS.
* **No hardcoded database passwords ([RDS Secrets Manager Integration](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html)):** RDS generates and manages the master password inside AWS Secrets Manager automatically. Nothing sensitive ends up in `.tfvars` or Terraform code.
* **Native S3 state locking ([Terraform S3 Lockfile](https://developer.hashicorp.com/terraform/language/backend/s3#state-locking)):** Uses Terraform `>= 1.11.0` with `use_lockfile = true` in the S3 backend, removing the need to maintain a separate DynamoDB table just for state locks.
* **Auto Scaling on load:** A `TargetTrackingScaling` policy scales the EC2 group automatically whenever average CPU crosses **70%** (between 2 and 4 instances in `dev`, or 2 and 6 in `prod`).
* **Cost visibility & tag enforcement ([Infracost](https://www.infracost.io/docs/)):** Every Pull Request posts a monthly AWS cost diff and checks required FinOps tags (`Environment`, `Service`) applied via AWS provider `default_tags`.
* **Documented Trivy exceptions (`.trivyignore.yaml`):** [Trivy](https://trivy.dev/docs/latest/scanner/misconfiguration/) runs on every PR. Because this is a portfolio lab without a custom domain or ACM certificate, HTTP port 80 on the ALB and similar lab-specific exceptions are explicitly documented in `.trivyignore.yaml` rather than disabling the scanner.

---

## Dev vs Prod Cost

Both `envs/dev` and `envs/prod` call the exact same three modules (`network`, `compute`, `database`) with different input variables. `envs/prod` is kept as a plan/cost reference and is never deployed to avoid unnecessary AWS charges.

| Setting | `envs/dev` (Deployed via CD) | `envs/prod` (Plan & Cost Only) |
| :--- | :--- | :--- |
| **VPC CIDR** | `10.0.0.0/16` | `10.1.0.0/16` |
| **NAT Gateways** | `1` (`single_nat_gateway = true`) | `2` (`single_nat_gateway = false`, 1 per AZ) |
| **EC2 Instances** | `t3.micro` (`2 -> 4`) | `t3.small` (`2 -> 6`) |
| **RDS PostgreSQL 18** | `db.t4g.micro`, Single-AZ, `20 GB` | `db.t4g.small`, Multi-AZ, `50 GB`, deletion protection |
| **Backups** | Short non-prod retention | `14 days` + final snapshot enabled |
| **Infracost Monthly Estimate** | **$94 / month** | **$208 / month** |

* **Cost savings:** Switching off dual NAT Gateways, Multi-AZ RDS, and larger instance sizes in non-prod cuts the monthly estimate by **54.8%** (**$114/month** or **$1,368/year** per environment).
* **Live run result (`envs/dev`):** Deployed **39 AWS resources in 8m 18s** through the gated CD workflow, verified live HTTP responses and private networking, and destroyed all 39 resources right after to keep idle AWS spend at zero.

---

## CI/CD Workflows

| File | When It Runs | What It Checks / Does |
| :--- | :--- | :--- |
| [`.github/workflows/terraform-ci.yml`](.github/workflows/terraform-ci.yml) | Push / PR to `main` | Runs `terraform fmt -check`, `terraform validate`, [TFLint](https://github.com/terraform-linters/tflint), [Trivy](https://trivy.dev/) IaC scan, and a read-only `terraform plan` on `envs/dev`. |
| [`.github/workflows/infracost.yml`](.github/workflows/infracost.yml) | Pull Request to `main` | Comments the monthly cost diff for both `envs/dev` and `envs/prod` and validates FinOps tags. |
| [`.github/workflows/terraform-cd.yml`](.github/workflows/terraform-cd.yml) | Manual (`workflow_dispatch`) | Runs `apply` or `destroy` on `envs/dev` from `main`. Pauses for manual reviewer approval in the `dev` GitHub Environment before assuming the write IAM role. |

---

## Repo Structure

```text
aws-3tier-terraform-cicd/
├── .github/workflows/
│   ├── terraform-ci.yml        # fmt, validate, tflint, trivy, read-only plan
│   ├── infracost.yml           # PR cost diff and tag policy checks
│   └── terraform-cd.yml        # manual gated apply / destroy for dev
├── bootstrap/                  # one-time local setup: S3 state bucket + GitHub OIDC roles
├── modules/
│   ├── network/                # VPC, 6 subnets (2 AZs), IGW, NAT Gateway(s), route tables
│   ├── compute/                # ALB, Launch Template, ASG, 70% CPU scaling, SSM IAM role
│   └── database/               # private RDS PostgreSQL 18, DB subnet group, Secrets Manager
├── envs/
│   ├── dev/                    # cost-optimized dev stack
│   └── prod/                   # HA prod stack (validated and priced in CI)
├── .trivyignore.yaml           # scoped IaC scan exceptions with reasons
└── infracost.yml               # multi-environment Infracost project list
```

---

## How to Run It Yourself

### Prerequisites
* An AWS account with [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) configured locally (`aws configure`)
* [Terraform](https://developer.hashicorp.com/terraform/install) `>= 1.11.0`
* A GitHub fork/copy of this repository
* A free [Infracost API key](https://www.infracost.io/docs/#quick-start) (only needed if you want PR cost comments)

### Step 1: Update account-specific names
S3 bucket names must be globally unique and OIDC trust policies are tied to your GitHub username/repo:
1. Update the GitHub repository reference (`<your-github-user>/aws-3tier-terraform-cicd`) inside `bootstrap/`.
2. Replace the S3 state bucket name in `bootstrap/` and in the `backend "s3"` blocks inside `envs/dev/backend.tf` and `envs/prod/backend.tf`.

### Step 2: Run Bootstrap (local, one-time)
This creates the S3 remote state bucket, the GitHub OIDC provider in AWS, and both IAM roles:

```bash
terraform -chdir=bootstrap init
terraform -chdir=bootstrap apply
```

Copy the two IAM role ARNs printed in the outputs (`github_actions_plan_role_arn` and `github_actions_apply_dev_role_arn`).

### Step 3: Configure GitHub Secrets & Environment
1. Go to **Settings -> Secrets and variables -> Actions -> Repository secrets** and add:
   * `AWS_ROLE_ARN` = your read-only plan role ARN
   * `INFRACOST_API_KEY` = your Infracost API key
2. Go to **Settings -> Environments -> New environment** and name it **`dev`**:
   * Check **Required reviewers** and add your GitHub account.
   * Under **Environment secrets**, add `AWS_DEPLOY_ROLE_ARN` = your dev apply role ARN.

### Step 4: Test CI with a Pull Request
Create a feature branch, make a small edit (for example, changing a tag or instance setting), push it, and open a PR against `main`. GitHub Actions will automatically run TFLint, Trivy, `terraform plan`, and post the Infracost comment.

### Step 5: Deploy `dev` via GitHub Actions
1. Open the **Actions** tab -> **Terraform CD (dev)** -> **Run workflow**.
2. Keep Branch on **`main`**, select **`apply`**, and click **Run workflow**.
3. Open the running job, click **Review deployments**, check **`dev`**, and click **Approve and deploy**.
4. Deployment takes roughly 8–10 minutes (RDS takes most of that time). When finished, the run summary prints the **ALB URL**, **ASG Name**, and **RDS Endpoint**.

---

## Verification & Cleanup

### Quick live checks (optional)
Replace `<ALB_URL>` and `<RDS_ENDPOINT>` with the outputs from your GitHub Actions run summary:

```bash
# 1. Confirm ALB responds and rotates across instances
for i in {1..4}; do curl -s <ALB_URL>; echo ""; done

# 2. Confirm private EC2 instances registered with SSM (no SSH needed)
aws ssm describe-instance-information \
  --region ap-south-1 \
  --query "InstanceInformationList[*].[InstanceId,PingStatus,IPAddress]" \
  --output table

# 3. Confirm RDS is private and encrypted
aws rds describe-db-instances \
  --region ap-south-1 \
  --db-instance-identifier aws-3tier-dev-postgres \
  --query "DBInstances[0].{Engine:Engine,Version:EngineVersion,Public:PubliclyAccessible,Encrypted:StorageEncrypted}" \
  --output table
```

### Tear down to avoid AWS charges
NAT Gateways, ALBs, and RDS bill by the hour while running. Always destroy the stack when you are done testing:

1. Open **Actions -> Terraform CD (dev) -> Run workflow**.
2. Select **`destroy`** on `main` and click **Run workflow**.
3. Approve the **`dev`** deployment gate and wait for `Destroy complete! Resources: 39 destroyed.`

*(The S3 state bucket and OIDC roles from `bootstrap/` stay in place at $0/month so you can re-deploy anytime. Run `terraform -chdir=bootstrap destroy` only if you want to remove everything permanently.)*
