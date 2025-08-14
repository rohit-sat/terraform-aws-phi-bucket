variable "bucket_name" {
  description = "Name of the S3 bucket (must be globally unique)."
  type        = string
}

variable "tags" {
  description = "Common tags to apply to all resources."
  type        = map(string)
  default     = {}
}

variable "trusted_principals" {
  description = "List of IAM principal ARNs allowed to access the bucket/objects."
  type        = list(string)
  default     = [] #update with trusted role
}

variable "kms_key_arn" {
  description = "Use CMK ARN for SSE-KMS. If empty, SSE-S3 (AES256) is used."
  type        = string
  default     = ""
}

variable "logging_bucket" {
  description = "Name of the separate bucket to receive server access logs."
  type        = string
}

variable "manage_logging_bucket_policy" {
  description = "If true, attach the required policy to the logging bucket from this module."
  type        = bool
  default     = false
}

variable "enable_object_lock" {
  description = "Enable S3 Object Lock (immutability). Must be set at bucket creation time."
  type        = bool
  default     = false
}

variable "object_lock_apply_default_retention" {
  description = "Whether to apply a default retention rule to all new objects."
  type        = bool
  default     = false
}

variable "object_lock_mode" {
  description = "Default retention mode when applied. One of GOVERNANCE or COMPLIANCE."
  type        = string
  default     = "GOVERNANCE"
  validation {
    condition     = contains(["GOVERNANCE", "COMPLIANCE"], var.object_lock_mode)
    error_message = "object_lock_mode must be GOVERNANCE or COMPLIANCE."
  }
}

variable "object_lock_days" {
  description = "Default retention in days (optional; use years instead if preferred)."
  type        = number
  default     = null
}

variable "object_lock_years" {
  description = "Default retention in years (optional; alternative to days)."
  type        = number
  default     = null
}
