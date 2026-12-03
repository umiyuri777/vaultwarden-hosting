# GitHub Actions から本体（リポジトリ直下）を terraform apply するための土台。
#   - tfstate を置く GCS バケット
#   - Workload Identity 連携（GitHub の OIDC トークンで GCP にログインする。鍵ファイル不要）
#   - Actions が使うサービスアカウント
# 手元から一度だけ apply する。Actions 自身はここを変更しない（自分の権限を自分で広げられないようにするため）。

resource "google_project_service" "apis" {
  for_each = toset([
    "iam.googleapis.com",
    "iamcredentials.googleapis.com", # サービスアカウントの借用
    "sts.googleapis.com",            # OIDC トークンの交換
    "storage.googleapis.com",
    "cloudresourcemanager.googleapis.com", # google_project_service がプロジェクトを読むのに使う
  ])

  service            = each.value
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# tfstate 用バケット（数 KB なので無料枠内）
# ---------------------------------------------------------------------------
resource "google_storage_bucket" "tfstate" {
  name                        = "${var.project_id}-tfstate"
  location                    = upper(var.region)
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  # 壊したときに戻せるよう、過去の版を残す（古い版は 5 世代を超えたら削除）
  versioning {
    enabled = true
  }

  lifecycle_rule {
    condition {
      num_newer_versions = 5
      with_state         = "ARCHIVED"
    }
    action {
      type = "Delete"
    }
  }

  lifecycle {
    prevent_destroy = true
  }

  depends_on = [google_project_service.apis]
}

# ---------------------------------------------------------------------------
# Workload Identity 連携（GitHub Actions → GCP）
# ---------------------------------------------------------------------------
resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"

  depends_on = [google_project_service.apis]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github"
  display_name                       = "GitHub"

  attribute_mapping = {
    "google.subject"          = "assertion.sub"
    "attribute.repository"    = "assertion.repository"
    "attribute.repository_id" = "assertion.repository_id"
    "attribute.ref"           = "assertion.ref"
  }

  # このリポジトリの main ブランチで動いたワークフローだけを受け付ける。
  # リポジトリ名ではなく数値 ID で判定する（名前を消して同名で作り直されても通らないように）。
  # フォークからの PR は ref が refs/pull/... になるので通らない。
  attribute_condition = join(" && ", [
    "assertion.repository_id == '${var.github_repository_id}'",
    "assertion.repository_owner_id == '${var.github_owner_id}'",
    "assertion.ref == 'refs/heads/main'",
  ])

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

# ---------------------------------------------------------------------------
# Actions 用サービスアカウント
# ---------------------------------------------------------------------------
resource "google_service_account" "terraform_ci" {
  account_id   = "terraform-ci"
  display_name = "Terraform (GitHub Actions)"

  depends_on = [google_project_service.apis]
}

# 上の条件を満たしたワークフローだけが、このサービスアカウントになりすませる
resource "google_service_account_iam_member" "terraform_ci_wif" {
  service_account_id = google_service_account.terraform_ci.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository_id/${var.github_repository_id}"
}

# 本体の terraform apply に必要な権限。
# プロジェクトの IAM を変更する権限（projectIamAdmin / owner）は渡さない。
resource "google_project_iam_member" "terraform_ci" {
  for_each = toset([
    "roles/compute.admin",                  # VM・ネットワーク・ファイアウォール
    "roles/storage.admin",                  # バックアップ用バケットと tfstate
    "roles/iam.serviceAccountAdmin",        # VM 用サービスアカウントの作成
    "roles/iam.serviceAccountUser",         # VM にサービスアカウントを付ける
    "roles/serviceusage.serviceUsageAdmin", # API の有効化
  ])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.terraform_ci.email}"
}
