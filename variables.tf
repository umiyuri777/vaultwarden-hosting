variable "project_id" {
  description = "GCP プロジェクト ID"
  type        = string
}

variable "region" {
  description = "リージョン（無料枠の対象は us-west1 / us-central1 / us-east1 のみ）"
  type        = string
  default     = "us-west1"
}

variable "zone" {
  description = "ゾーン"
  type        = string
  default     = "us-west1-b"
}

variable "tailscale_auth_key" {
  description = <<-EOT
    Tailscale の認証キー（tskey-auth-...）。VM を新しく作るときに一度だけ使う。
    作成後の変更は無視するので、GitHub Actions からの apply では空のままでよい。
    VM を作り直すときは、手元から新しいキーを渡して apply すること。
  EOT
  type        = string
  default     = ""
  sensitive   = true
}

variable "tailscale_hostname" {
  description = "tailnet 上のマシン名。https://<この名前>.<tailnet名>.ts.net でアクセスする"
  type        = string
  default     = "vaultwarden"
}

variable "signups_allowed" {
  description = "新規アカウント登録を許可するか。最初の自分のアカウントを作ったら false にする"
  type        = bool
  default     = true
}

variable "backup_versions" {
  description = "GCS に残すバックアップの世代数（最新を含む）。これより古い世代は新しい版が上がったときに消える"
  type        = number
  default     = 3

  validation {
    condition     = var.backup_versions >= 1
    error_message = "backup_versions は 1 以上にしてください。"
  }
}
