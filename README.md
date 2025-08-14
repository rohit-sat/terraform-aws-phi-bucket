# terraform-aws-phi-bucket

A secure, “secure-by-default” S3 bucket module with:
- Public access blocked
- TLS-only access (deny non-HTTPS)
- Default server-side encryption (SSE-S3 or optional SSE‑KMS with a CMK you provide)
- Policy-enforced encrypted uploads (and optional CMK pinning)
- Versioning
- Server access logging to a separate bucket
- Least‑privilege bucket policy (allow only trusted principals you specify)
- Optional **S3 Object Lock** (immutability) with default retention
- Ownership controls set to **BucketOwnerEnforced** (ACLs off)

This guide shows how to consume the module using **`terraform.tfvars`**, so deployers don’t need to pass `-var` flags or environment variables.

---

## Requirements

- **Terraform** v1.4+ (1.5+ recommended)
- **AWS provider** ~> 5.0
- AWS credentials available to Terraform (e.g., via `aws configure`, `AWS_PROFILE`, SSO/role, etc.)
- An **existing logging bucket** (e.g., `acme-central-logs`) to receive server access logs (must be different from the target bucket).

> If you enable **Object Lock**, it must be set **at bucket creation time**. You cannot enable it later without recreating the bucket.

---

## Repo layout (example)

```
your-root-project/
├─ main.tf               # calls the module
├─ providers.tf          # AWS provider
├─ variables.tf          # declares root variables
└─ terraform.tfvars      # provides values (this guide)
```
The module itself lives elsewhere (e.g., `../modules/phi-bucket` or a Git URL).

---

## Inputs (summary)

| Name | Type | Default | Required | Description |
|---|---|---:|:---:|---|
| `bucket_name` | `string` | n/a | **Yes** | Globally unique S3 bucket name. |
| `logging_bucket` | `string` | n/a | **Yes** | Existing bucket to receive **server access logs**. |
| `trusted_principals` | `list(string)` | `[]` | No | IAM principal ARNs (or 12‑digit account IDs) granted access. |
| `kms_key_arn` | `string` | `""` | No | Optional CMK ARN for SSE‑KMS; empty ⇒ use SSE‑S3 (`AES256`). |
| `manage_logging_bucket_policy` | `bool` | `false` | No | If true, module attaches the log‑delivery policy to the logging bucket (same account). |
| `enable_object_lock` | `bool` | `false` | No | Enable **S3 Object Lock** (immutability). Must be set at create time. |
| `object_lock_apply_default_retention` | `bool` | `false` | No | Apply default retention to all new objects. |
| `object_lock_mode` | `string` | `"GOVERNANCE"` | No | One of `GOVERNANCE` or `COMPLIANCE`. |
| `object_lock_days` | `number` | `null` | No | Retention in days (mutually exclusive with years). |
| `object_lock_years` | `number` | `null` | No | Retention in years (mutually exclusive with days). |
| `tags` | `map(string)` | `{}` | No | Tags applied to resources (module also sets `Name = bucket_name`). |

> The module also assumes you have an AWS region/profile configured at the root (see `providers.tf` below).

---

## Step‑by‑step: consume the module with `terraform.tfvars`

### 1) Root `providers.tf`
```hcl
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Bind provider settings to variables so we can set them in terraform.tfvars
provider "aws" {
  region  = var.region
  profile = var.aws_profile
}
```

### 2) Root `variables.tf`
```hcl
# Provider/config variables
variable "region" {
  description = "AWS region for the deployment."
  type        = string
  default     = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile to use (optional)."
  type        = string
  default     = null
}

# Module input variables (mirrors the module interface)
variable "bucket_name"            { type = string }
variable "logging_bucket"         { type = string }
variable "trusted_principals"     { type = list(string) default = [] }
variable "kms_key_arn"            { type = string default = "" }
variable "manage_logging_bucket_policy" { type = bool default = false }

variable "enable_object_lock"                   { type = bool   default = false }
variable "object_lock_apply_default_retention"  { type = bool   default = false }
variable "object_lock_mode"                     { type = string default = "GOVERNANCE" }
variable "object_lock_days"                     { type = number default = null }
variable "object_lock_years"                    { type = number default = null }

variable "tags" {
  type        = map(string)
  default     = {}
  description = "Tags applied to created resources."
}
```

### 3) Root `main.tf` (calls the module)
```hcl
module "phi_bucket" {
  # Local path or Git source (examples):
  # source = "../modules/phi-bucket"
  # source = "github.com/your-org/terraform-aws-phi-bucket?ref=v1.0.0"
  source = "../modules/phi-bucket"

  bucket_name                  = var.bucket_name
  logging_bucket               = var.logging_bucket
  trusted_principals           = var.trusted_principals
  kms_key_arn                  = var.kms_key_arn
  manage_logging_bucket_policy = var.manage_logging_bucket_policy

  enable_object_lock                   = var.enable_object_lock
  object_lock_apply_default_retention  = var.object_lock_apply_default_retention
  object_lock_mode                     = var.object_lock_mode
  object_lock_days                     = var.object_lock_days
  object_lock_years                    = var.object_lock_years

  tags = var.tags
}
```

### 4) Root `terraform.tfvars` (your values go here)
> **This file is loaded automatically** by Terraform in the root folder. Do **not** commit secrets.

```hcl
# Provider
region      = "us-east-1"
aws_profile = "myprofile"    # or leave null and rely on env/STS/SSO

# Module inputs
bucket_name    = "acme-phi-prod-001"
logging_bucket = "acme-central-logs"

trusted_principals = [
  "arn:aws:iam::111122223333:role/app-prod-role",
  "arn:aws:iam::111122223333:user/security-ops"
]

# KMS CMK for SSE-KMS (leave empty for AES256)
kms_key_arn = "arn:aws:kms:us-east-1:111122223333:key/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"

# let the module attach the logging bucket policy (same account)
manage_logging_bucket_policy = true

# Object Lock (immutability) — must be set at creation time
enable_object_lock                  = true
object_lock_apply_default_retention = true
object_lock_mode                    = "GOVERNANCE"
object_lock_years                   = 7

# Optional tags
tags = {
  Environment = "prod"
  Owner       = "security"
  Project     = "phi-storage"
}
```

> **Tip:** You can also use `*.auto.tfvars` (e.g., `prod.auto.tfvars`). Terraform loads them automatically as well.

---

## Run it

```bash
terraform init      # downloads providers and the module
terraform validate  # optional sanity check
terraform plan      # shows the changes using values from terraform.tfvars
terraform apply     # creates the bucket
```

---

## Verify (CLI checks)

```bash
# If you use profiles/region:
export AWS_PROFILE=myprofile
export AWS_REGION=us-east-1

## Troubleshooting

- **Invalid principal in policy**  
  Ensure every entry in `trusted_principals` is a valid IAM ARN (user/role/root) or a 12‑digit account ID. Try using your account root ARN as a quick test: `arn:aws:iam::<acct-id>:root`.

- **AccessDenied on PutObject**  
  The policy enforces SSE. Uploads must include the correct SSE header (and correct CMK when `kms_key_arn` is set).

- **KMS errors**  
  Update the CMK policy/grants to let your principals use `Encrypt/Decrypt`. Confirm region/account are correct.

- **Object Lock won’t enable**  
  It must be enabled at **bucket creation**. To add later, recreate the bucket (migrate data first).

- **Logging bucket issues**  
  Ensure `logging_bucket` exists and is different from `bucket_name`. If `manage_logging_bucket_policy = true`, the module adds the correct log‑delivery policy (same account).

---

## Security notes

- Prefer **Object Lock** (GOVERNANCE/COMPLIANCE) over S3 **MFA Delete** (root‑only, not Terraform‑friendly).
- Restrict deletes to specific roles and require MFA in **role trust policies** for destructive operations.
- Consider SCPs to prevent disabling versioning or deleting buckets, and alert on sensitive S3/KMS events via CloudTrail.

---

## Using the module from GitHub

```hcl
module "phi_bucket" {
  source = "git::https://github.com/rohit-sat/terraform-aws-phi-bucket.git?ref=v1.0.0"

  bucket_name    = var.bucket_name
  logging_bucket = var.logging_bucket
  # ... other inputs ...
}
```

With the above root files in place and values in `terraform.tfvars`, you can simply run `terraform plan/apply` without any `-var` flags.
