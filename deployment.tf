locals {
  files = fileset(var.build_path, "**")

  # Changes whenever any built file, the no-cache patterns or the target change
  content_hash = sha256(join(",", concat(
    [for f in sort(tolist(local.files)) : "${f}:${filesha256("${var.build_path}/${f}")}"],
    var.no_cache_files,
    [aws_s3_bucket.site.id, aws_cloudfront_distribution.site.id],
  )))
}

# Syncs the build output to the bucket, then invalidates the CloudFront cache, whenever the build content changes
resource "terraform_data" "deployment" {
  triggers_replace = local.content_hash

  # Static assets get a long-lived cache header; files matching no_cache_files must be revalidated.
  # --delete removes files that are no longer in the build.
  provisioner "local-exec" {
    interpreter = ["/bin/bash", "-c"]
    command     = <<-EOT
      set -euo pipefail

      excludes=()
      includes=()
      while IFS= read -r pattern; do
        [[ -n "$pattern" ]] || continue
        excludes+=(--exclude "$pattern")
        includes+=(--include "$pattern")
      done <<< "$NO_CACHE_PATTERNS"

      aws s3 sync "$BUILD_PATH" "s3://$BUCKET/" --delete \
        --cache-control "public, max-age=31536000, immutable" \
        "$${excludes[@]}"

      if (( $${#includes[@]} > 0 )); then
        aws s3 sync "$BUILD_PATH" "s3://$BUCKET/" --delete \
          --cache-control "public, max-age=0, must-revalidate" \
          --exclude "*" "$${includes[@]}"
      fi

      # read does not glob, so a path like /* is passed through as is
      read -ra paths <<< "$INVALIDATION_PATHS"

      aws cloudfront create-invalidation \
        --distribution-id "$DISTRIBUTION_ID" \
        --paths "$${paths[@]}"
    EOT

    environment = {
      BUILD_PATH         = var.build_path
      BUCKET             = aws_s3_bucket.site.id
      DISTRIBUTION_ID    = aws_cloudfront_distribution.site.id
      INVALIDATION_PATHS = join(" ", var.invalidation_paths)
      NO_CACHE_PATTERNS  = join("\n", var.no_cache_files)
    }
  }

  depends_on = [aws_s3_bucket_policy.site]
}
