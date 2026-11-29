locals {
  files = fileset(var.build_path, "**")

  mime_types = {
    css         = "text/css"
    csv         = "text/csv"
    gif         = "image/gif"
    html        = "text/html"
    ico         = "image/x-icon"
    jpeg        = "image/jpeg"
    jpg         = "image/jpeg"
    js          = "application/javascript"
    json        = "application/json"
    map         = "application/json"
    mjs         = "application/javascript"
    otf         = "font/otf"
    pdf         = "application/pdf"
    png         = "image/png"
    svg         = "image/svg+xml"
    ttf         = "font/ttf"
    txt         = "text/plain"
    webmanifest = "application/manifest+json"
    webp        = "image/webp"
    woff        = "font/woff"
    woff2       = "font/woff2"
    xml         = "application/xml"
  }

  # Files that must be revalidated on every request, matching names or globs
  # against the path relative to build_path (and its basename)
  no_cache = toset([
    for f in local.files : f
    if anytrue([
      for pattern in var.no_cache_files :
      can(regex("^${replace(replace(replace(pattern, ".", "\\."), "*", "[^/]*"), "?", "[^/]")}$", f)) ||
      can(regex("^${replace(replace(replace(pattern, ".", "\\."), "*", "[^/]*"), "?", "[^/]")}$", basename(f)))
    ])
  ])
}

# --- Hosting -----------------------------------------------------------------

# Private bucket that stores the website files
resource "aws_s3_bucket" "site" {
  bucket = var.name
  tags   = var.tags
}

# Blocks all public access so the bucket is only reachable through CloudFront
resource "aws_s3_bucket_public_access_block" "site" {
  bucket = aws_s3_bucket.site.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Encrypts objects at rest with S3-managed keys
resource "aws_s3_bucket_server_side_encryption_configuration" "site" {
  bucket = aws_s3_bucket.site.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Lets CloudFront sign requests to the private S3 bucket
resource "aws_cloudfront_origin_access_control" "site" {
  name                              = var.name
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# AWS-managed cache policy that honours the Cache-Control headers set on the objects
data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

# CDN that serves the website over HTTPS from the bucket
resource "aws_cloudfront_distribution" "site" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = var.default_root_object
  aliases             = var.aliases
  comment             = var.name
  price_class         = "PriceClass_100"
  tags                = var.tags

  origin {
    domain_name              = aws_s3_bucket.site.bucket_regional_domain_name
    origin_id                = "s3"
    origin_access_control_id = aws_cloudfront_origin_access_control.site.id
  }

  default_cache_behavior {
    target_origin_id       = "s3"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD", "OPTIONS"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true

    cache_policy_id = data.aws_cloudfront_cache_policy.caching_optimized.id
  }

  dynamic "custom_error_response" {
    for_each = var.spa_fallback ? [403, 404] : []

    content {
      error_code            = custom_error_response.value
      response_code         = 200
      response_page_path    = "/${var.default_root_object}"
      error_caching_min_ttl = 0
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = var.acm_certificate_arn == null
    acm_certificate_arn            = var.acm_certificate_arn
    ssl_support_method             = var.acm_certificate_arn == null ? null : "sni-only"
    minimum_protocol_version       = var.acm_certificate_arn == null ? null : "TLSv1.2_2021"
  }

  lifecycle {
    precondition {
      condition     = length(var.aliases) == 0 || var.acm_certificate_arn != null
      error_message = "acm_certificate_arn is required when aliases are set."
    }
  }
}

data "aws_iam_policy_document" "site" {
  statement {
    sid       = "AllowCloudFrontRead"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.site.arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.site.arn]
    }
  }
}

# Grants the CloudFront distribution read access to the bucket objects
resource "aws_s3_bucket_policy" "site" {
  bucket = aws_s3_bucket.site.id
  policy = data.aws_iam_policy_document.site.json

  depends_on = [aws_s3_bucket_public_access_block.site]
}

# --- Deployment --------------------------------------------------------------

# Uploads one object per build file; files no longer built are deleted from the bucket
resource "aws_s3_object" "site" {
  for_each = local.files

  bucket        = aws_s3_bucket.site.id
  key           = each.value
  source        = "${var.build_path}/${each.value}"
  etag          = filemd5("${var.build_path}/${each.value}")
  content_type  = lookup(local.mime_types, lower(element(reverse(split(".", each.value)), 0)), "application/octet-stream")
  cache_control = contains(local.no_cache, each.value) ? "public, max-age=0, must-revalidate" : "public, max-age=31536000, immutable"
  tags          = var.tags

  depends_on = [aws_s3_bucket_policy.site]
}

# Invalidates the CloudFront cache when the bucket contents (hash of etags and cache headers) change
resource "terraform_data" "invalidation" {
  triggers_replace = sha256(join(",", [
    for key in sort(keys(aws_s3_object.site)) :
    "${key}:${aws_s3_object.site[key].etag}:${aws_s3_object.site[key].cache_control}"
  ]))

  provisioner "local-exec" {
    command = "aws cloudfront create-invalidation --distribution-id \"$DISTRIBUTION_ID\" --paths $INVALIDATION_PATHS"

    environment = {
      DISTRIBUTION_ID    = aws_cloudfront_distribution.site.id
      INVALIDATION_PATHS = join(" ", var.invalidation_paths)
    }
  }

  depends_on = [aws_s3_object.site]
}
