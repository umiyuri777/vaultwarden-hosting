variable "project_id" {
  description = "GCP プロジェクト ID"
  type        = string
}

variable "region" {
  description = "tfstate 用バケットのリージョン（GCS の無料枠は us-west1 / us-central1 / us-east1）"
  type        = string
  default     = "us-west1"
}

variable "github_repository_id" {
  description = "GitHub リポジトリの数値 ID（gh api repos/<owner>/<repo> --jq .id）"
  type        = string
}

variable "github_owner_id" {
  description = "GitHub リポジトリ所有者の数値 ID（gh api repos/<owner>/<repo> --jq .owner.id）"
  type        = string
}
