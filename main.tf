terraform {
  required_version = ">= 1.4.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

#############################
# Bucket (created securely)
#############################

resource "aws_s3_bucket" "phi_bucket" {
  bucket              = var.bucket_name
  tags                = merge(var.tags, { Name = var.bucket_name })
  # IMPORTANT: must be set at create time if using Object Lock
  object_lock_enabled = var.enable_object_lock
}

# Disable ACLs and make the bucket owner the owner of all objects
resource "aws_s3_bucket_ownership_controls" "phi_owner" {
  bucket = aws_s3_bucket.phi_bucket.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Block ALL forms of public access
resource "aws_s3_bucket_public_access_block" "phi_block" {
  bucket = aws_s3_bucket.phi_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

#############################
# Encryption at rest (default)
#############################

resource "aws_s3_bucket_server_side_encryption_configuration" "phi_enc" {
  bucket = aws_s3_bucket.phi_bucket.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = var.kms_key_arn != null && var.kms_key_arn != "" ? "aws:kms" : "AES256"
      kms_master_key_id = var.kms_key_arn
    }
  }
}

#############################
# Versioning
#############################

resource "aws_s3_bucket_versioning" "phi_versioning" {
  bucket = aws_s3_bucket.phi_bucket.id

  versioning_configuration {
    status = "Enabled"
  }
}

#############################
# Server access logging
#############################

resource "aws_s3_bucket_logging" "phi_logging" {
  bucket        = aws_s3_bucket.phi_bucket.id
  target_bucket = var.logging_bucket
  target_prefix = "logs/${var.bucket_name}/"
}

# OPTIONAL helper policy for the logging bucket (if you manage it here).
# If the logging bucket is managed elsewhere, set manage_logging_bucket_policy = false
data "aws_caller_identity" "current" {}

resource "aws_s3_bucket_policy" "logging_bucket_policy" {
  count  = var.manage_logging_bucket_policy ? 1 : 0
  bucket = var.logging_bucket

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Sid      = "S3ServerAccessLogsPolicy",
        Effect   = "Allow",
        Principal = { Service = "logging.s3.amazonaws.com" },
        Action   = "s3:PutObject",
        Resource = "arn:aws:s3:::${var.logging_bucket}/logs/${var.bucket_name}/*",
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          },
          ArnLike = {
            "aws:SourceArn" = aws_s3_bucket.phi_bucket.arn
          }
        }
      }
    ]
  })
}

#############################
# Bucket policy (TLS + SSE enforcement + least-privilege allow)
#############################

locals {
  encryption_algorithm = var.kms_key_arn != null && var.kms_key_arn != "" ? "aws:kms" : "AES256"

  # Deny non-TLS to bucket
  deny_insecure_bucket = {
    Sid      = "DenyInsecureTransportBucket"
    Effect   = "Deny"
    Principal= "*"
    Action   = "s3:*"
    Resource = aws_s3_bucket.phi_bucket.arn
    Condition = {
      Bool = { "aws:SecureTransport" = "false" }
    }
  }

  # Deny non-TLS to objects
  deny_insecure_objects = {
    Sid      = "DenyInsecureTransportObjects"
    Effect   = "Deny"
    Principal= "*"
    Action   = "s3:*"
    Resource = "${aws_s3_bucket.phi_bucket.arn}/*"
    Condition = {
      Bool = { "aws:SecureTransport" = "false" }
    }
  }

  # Deny uploads missing SSE header
  deny_unencrypted_put = {
    Sid      = "DenyUnEncryptedObjectUploads"
    Effect   = "Deny"
    Principal= "*"
    Action   = "s3:PutObject"
    Resource = "${aws_s3_bucket.phi_bucket.arn}/*"
    Condition = {
      StringNotEquals = {
        "s3:x-amz-server-side-encryption" = local.encryption_algorithm
      }
    }
  }

  # When using CMK, also deny if wrong key id is used
  deny_wrong_kms = var.kms_key_arn != null && var.kms_key_arn != "" ? [{
    Sid      = "DenyWrongKmsKey"
    Effect   = "Deny"
    Principal= "*"
    Action   = "s3:PutObject"
    Resource = "${aws_s3_bucket.phi_bucket.arn}/*"
    Condition = {
      StringNotEquals = {
        "s3:x-amz-server-side-encryption-aws-kms-key-id" = var.kms_key_arn
      }
    }
  }] : []

  # Least-privilege allow for trusted principals
  allow_trusted_bucket = {
    Sid       = "AllowTrustedPrincipalsBucket"
    Effect    = "Allow"
    Principal = { AWS = var.trusted_principals }
    Action    = [
      "s3:ListBucket",
      "s3:GetBucketLocation"
    ]
    Resource = aws_s3_bucket.phi_bucket.arn
  }

  allow_trusted_objects = {
    Sid       = "AllowTrustedPrincipalsObjects"
    Effect    = "Allow"
    Principal = { AWS = var.trusted_principals }
    Action    = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject"
    ]
    Resource = "${aws_s3_bucket.phi_bucket.arn}/*"
  }

  policy_statements = concat(
    [
      local.deny_insecure_bucket,
      local.deny_insecure_objects,
      local.deny_unencrypted_put
    ],
    local.deny_wrong_kms,
    [
      local.allow_trusted_bucket,
      local.allow_trusted_objects
    ]
  )
}

resource "aws_s3_bucket_policy" "phi_policy" {
  bucket = aws_s3_bucket.phi_bucket.id

  # Ensure public-access-block and ownership controls exist first
  depends_on = [
    aws_s3_bucket_public_access_block.phi_block,
    aws_s3_bucket_ownership_controls.phi_owner
  ]

  policy = jsonencode({
    Version   = "2012-10-17",
    Statement = local.policy_statements
  })
}

#############################
# Object Lock (immutability)
#############################

# Only valid if the bucket was created with object_lock_enabled = true
resource "aws_s3_bucket_object_lock_configuration" "phi_object_lock" {
  count  = var.enable_object_lock ? 1 : 0
  bucket = aws_s3_bucket.phi_bucket.id

  object_lock_enabled = "Enabled"

  dynamic "rule" {
    for_each = var.object_lock_apply_default_retention ? [1] : []
    content {
      default_retention {
        mode  = var.object_lock_mode   # "GOVERNANCE" or "COMPLIANCE"
        days  = var.object_lock_days   # one of days or years
        years = var.object_lock_years
      }
    }
  }
}
