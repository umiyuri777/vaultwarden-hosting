output "tfstate_bucket" {
  description = "本体の tfstate を置くバケット"
  value       = google_storage_bucket.tfstate.name
}

output "workload_identity_provider" {
  description = "GitHub の変数 GCP_WORKLOAD_IDENTITY_PROVIDER に入れる値"
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "service_account" {
  description = "GitHub の変数 GCP_SERVICE_ACCOUNT に入れる値"
  value       = google_service_account.terraform_ci.email
}
