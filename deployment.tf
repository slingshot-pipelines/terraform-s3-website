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
