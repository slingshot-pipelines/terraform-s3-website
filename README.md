# terraform-s3-website

Terraform module for a static website on S3 behind CloudFront. It hosts the site **and deploys it**: the files in a build directory are uploaded as part of `terraform apply`, and the CloudFront cache is invalidated when they change. Used by the `s3-website` component type of [slingshot-pipelines](https://slingshot-pipelines.github.io/docs/concepts/reference/types-of-components/s3-website).

Because the content is uploaded by Terraform, it can never be deployed before the bucket and distribution exist.

## What it creates

- A private S3 bucket (public access blocked, SSE-S3) readable only by the CloudFront distribution through origin access control
- A CloudFront distribution (HTTPS only, optional aliases and ACM certificate, optional SPA fallback)
- A `terraform_data` resource that, whenever the contents of `build_path` change, runs `aws s3 sync` and then `aws cloudfront create-invalidation`. An unchanged build does nothing. Files are not tracked as individual Terraform resources, so large sites don't bloat the state or slow down plans.
  - `*.html` and `manifest.json` (configurable): `public, max-age=0, must-revalidate`
  - everything else: `public, max-age=31536000, immutable`

Files removed from the build are deleted from the bucket (`--delete`). Content types are guessed by the AWS CLI from the file extension. Changes made to the bucket outside Terraform are not detected until the build content changes.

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
- The AWS CLI and AWS credentials in the environment where Terraform runs (used for the sync and invalidation `local-exec`). The apply role needs `s3:ListBucket`, `s3:PutObject` and `s3:DeleteObject` on the bucket, and `cloudfront:CreateInvalidation` on the distribution.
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
| `no_cache_files` | `aws s3 sync` filter patterns (relative to `build_path`) uploaded with `max-age=0, must-revalidate` | `["*.html", "manifest.json"]` |
| `invalidation_paths` | Paths invalidated when content changes | `["/*"]` |
| `tags` | Tags for all resources | `{}` |

## Outputs

`bucket_name`, `distribution_id`, `distribution_domain_name`

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 5.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 5.0 |
| <a name="provider_terraform"></a> [terraform](#provider\_terraform) | n/a |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [aws_cloudfront_distribution.site](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudfront_distribution) | resource |
| [aws_cloudfront_origin_access_control.site](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudfront_origin_access_control) | resource |
| [aws_s3_bucket.site](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket) | resource |
| [aws_s3_bucket_policy.site](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_policy) | resource |
| [aws_s3_bucket_public_access_block.site](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_public_access_block) | resource |
| [aws_s3_bucket_server_side_encryption_configuration.site](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_bucket_server_side_encryption_configuration) | resource |
| [aws_s3_object.site](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/s3_object) | resource |
| [terraform_data.invalidation](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [aws_cloudfront_cache_policy.caching_optimized](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/cloudfront_cache_policy) | data source |
| [aws_iam_policy_document.site](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/iam_policy_document) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_acm_certificate_arn"></a> [acm\_certificate\_arn](#input\_acm\_certificate\_arn) | ARN of an ACM certificate in us-east-1. Required when `aliases` is set; otherwise the default CloudFront certificate is used | `string` | `null` | no |
| <a name="input_aliases"></a> [aliases](#input\_aliases) | Alternate domain names (CNAMEs) for the CloudFront distribution | `list(string)` | `[]` | no |
| <a name="input_build_path"></a> [build\_path](#input\_build\_path) | Directory containing the built website files. Every file in it is uploaded to the bucket | `string` | n/a | yes |
| <a name="input_default_root_object"></a> [default\_root\_object](#input\_default\_root\_object) | Object CloudFront serves for requests to the root | `string` | `"index.html"` | no |
| <a name="input_invalidation_paths"></a> [invalidation\_paths](#input\_invalidation\_paths) | Paths to invalidate in CloudFront when the bucket contents change | `list(string)` | <pre>[<br/>  "/*"<br/>]</pre> | no |
| <a name="input_name"></a> [name](#input\_name) | Name of the website. Used for the bucket name (`<name>`) and resource names | `string` | n/a | yes |
| <a name="input_no_cache_files"></a> [no\_cache\_files](#input\_no\_cache\_files) | Files (matched by name or glob against the path relative to `build_path`) uploaded with `max-age=0, must-revalidate` instead of a long-lived immutable cache header | `list(string)` | <pre>[<br/>  "*.html",<br/>  "manifest.json"<br/>]</pre> | no |
| <a name="input_spa_fallback"></a> [spa\_fallback](#input\_spa\_fallback) | When true, 403 and 404 responses are replaced with a 200 response serving `/<default_root_object>`, for single-page applications with client-side routing | `bool` | `true` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to all resources that support them | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_bucket_name"></a> [bucket\_name](#output\_bucket\_name) | Name of the S3 bucket holding the website |
| <a name="output_distribution_domain_name"></a> [distribution\_domain\_name](#output\_distribution\_domain\_name) | Domain name of the CloudFront distribution |
| <a name="output_distribution_id"></a> [distribution\_id](#output\_distribution\_id) | ID of the CloudFront distribution |
<!-- END_TF_DOCS -->