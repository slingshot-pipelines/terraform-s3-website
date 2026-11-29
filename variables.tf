variable "name" {
  description = "Name of the website. Used for the bucket name (`<name>`) and resource names"
  type        = string
}

variable "build_path" {
  description = "Directory containing the built website files. Every file in it is uploaded to the bucket"
  type        = string

  validation {
    condition     = length(fileset(var.build_path, "**")) > 0
    error_message = "build_path must exist and contain at least one file. Was the website built before applying?"
  }
}

variable "aliases" {
  description = "Alternate domain names (CNAMEs) for the CloudFront distribution"
  type        = list(string)
  default     = []
}

variable "acm_certificate_arn" {
  description = "ARN of an ACM certificate in us-east-1. Required when `aliases` is set; otherwise the default CloudFront certificate is used"
  type        = string
  default     = null
}

variable "default_root_object" {
  description = "Object CloudFront serves for requests to the root"
  type        = string
  default     = "index.html"
}

variable "spa_fallback" {
  description = "When true, 403 and 404 responses are replaced with a 200 response serving `/<default_root_object>`, for single-page applications with client-side routing"
  type        = bool
  default     = true
}

variable "no_cache_files" {
  description = "Files (matched by name or glob against the path relative to `build_path`) uploaded with `max-age=0, must-revalidate` instead of a long-lived immutable cache header"
  type        = list(string)
  default     = ["*.html", "manifest.json"]
}

variable "invalidation_paths" {
  description = "Paths to invalidate in CloudFront when the bucket contents change"
  type        = list(string)
  default     = ["/*"]
}

variable "tags" {
  description = "Tags applied to all resources that support them"
  type        = map(string)
  default     = {}
}
