# terraform-s3-website

Terraform module for a static website on S3 behind CloudFront. It hosts the site **and deploys it**: the files in a build directory are uploaded as part of `terraform apply`, and the CloudFront cache is invalidated when they change. Used by the `s3-website` component type of [slingshot-pipelines](https://slingshot-pipelines.github.io/docs/concepts/reference/types-of-components/s3-website).

Because the content is uploaded by Terraform, it can never be deployed before the bucket and distribution exist.

## What it creates

- A private S3 bucket (public access blocked, SSE-S3) readable only by the CloudFront distribution through origin access control
- A CloudFront distribution (HTTPS only, optional aliases and ACM certificate, optional SPA fallback)
- One `aws_s3_object` per file in `build_path`, with a content type and a cache header:
  - `*.html` and `manifest.json` (configurable): `public, max-age=0, must-revalidate`
  - everything else: `public, max-age=31536000, immutable`
- A `terraform_data` resource that runs `aws cloudfront create-invalidation` whenever the content or cache headers of any object change. An unchanged build does not invalidate.

Files removed from the build are deleted from the bucket on the next apply.

## Usage

```hcl
module "site" {
  source = "git::https://github.com/slingshot-pipelines/terraform-s3-website.git?ref=<tag>"

  name       = "my-site"
  build_path = "${path.root}/../../../dist"
}
```

The site must be built before `plan`/`apply`; `build_path` is validated to exist and contain files. In the slingshot-pipelines `deploy-s3-website` workflow the build output is restored on the runner before Terragrunt runs.

## Requirements

- Terraform >= 1.9, AWS provider >= 5.0
- The AWS CLI and AWS credentials in the environment where Terraform runs (used for the invalidation `local-exec`). The apply role needs `cloudfront:CreateInvalidation` on the distribution.
- ACM certificates for `aliases` must be in `us-east-1`.

## Inputs

| Name | Description | Default |
|------|-------------|---------|
| `name` | Website name; used as the bucket name | required |
| `build_path` | Directory of built files to upload | required |
| `aliases` | Alternate domain names for the distribution | `[]` |
| `acm_certificate_arn` | ACM certificate (us-east-1); required with `aliases` | `null` |
| `default_root_object` | Object served for `/` | `"index.html"` |
| `spa_fallback` | Serve the root object with a 200 for 403/404 responses | `true` |
| `no_cache_files` | Names or globs uploaded with `max-age=0, must-revalidate` | `["*.html", "manifest.json"]` |
| `invalidation_paths` | Paths invalidated when content changes | `["/*"]` |
| `tags` | Tags for all resources | `{}` |

## Outputs

`bucket_name`, `distribution_id`, `distribution_domain_name`
