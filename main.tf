# ---------------------------------------------------------------------------
# API の有効化
# ---------------------------------------------------------------------------
resource "google_project_service" "apis" {
  for_each = toset([
    "compute.googleapis.com",
    "iam.googleapis.com",
    "iap.googleapis.com", # IAP 経由の SSH に必要
    "storage.googleapis.com",
  ])

  service            = each.value
  disable_on_destroy = false
}

# ---------------------------------------------------------------------------
# ネットワーク
#   外部 IPv4 は無料枠に含まれない（使用中 1 時間あたり $0.005 ≒ 月 $3.6）ので付けない。
#   外部 IPv6 は無料なので、インターネットへの通信（apt / Docker Hub / Tailscale）は IPv6 で行う。
#   GCS などの Google API へは「限定公開の Google アクセス」で内部 IPv4 からも届く。
# ---------------------------------------------------------------------------
resource "google_compute_network" "vpc" {
  name                    = "vaultwarden-vpc"
  auto_create_subnetworks = false

  depends_on = [google_project_service.apis]
}

resource "google_compute_subnetwork" "subnet" {
  name                     = "vaultwarden-subnet"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range            = "10.10.0.0/24"
  stack_type               = "IPV4_IPV6"
  ipv6_access_type         = "EXTERNAL"
  private_ip_google_access = true
}

# SSH は IAP 経由のみ許可（22 番はインターネットに開けない）
resource "google_compute_firewall" "allow_iap_ssh" {
  name          = "vaultwarden-allow-iap-ssh"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["vaultwarden"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# Tailscale（WireGuard）の直接接続用。
# 認証済みの相手としか通信しないので開けても安全で、開けておくと中継（DERP）を通らずに速くつながりやすい。
resource "google_compute_firewall" "allow_tailscale" {
  name          = "vaultwarden-allow-tailscale-udp"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  source_ranges = ["::/0"]
  target_tags   = ["vaultwarden"]

  allow {
    protocol = "udp"
    ports    = ["41641"]
  }
}

# ---------------------------------------------------------------------------
# バックアップ用 GCS バケット
#   us-west1 のリージョン / Standard クラスなら 5 GB-月まで無料枠。
#   同じリージョンの VM との転送は無料。
# ---------------------------------------------------------------------------
resource "google_storage_bucket" "backup" {
  name                        = "${var.project_id}-backup"
  location                    = upper(var.region)
  storage_class               = "STANDARD"
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  # バックアップが残っているうちは terraform destroy でバケットを消せないようにしておく
  force_destroy = false

  lifecycle_rule {
    condition {
      age = var.backup_retention_days
    }
    action {
      type = "Delete"
    }
  }

  # 削除したオブジェクトを保持し続けて容量を食わないよう、ソフト削除は無効にする
  soft_delete_policy {
    retention_duration_seconds = 0
  }

  depends_on = [google_project_service.apis]
}

# ---------------------------------------------------------------------------
# VM 用サービスアカウント（バックアップのアップロードだけできる）
# ---------------------------------------------------------------------------
resource "google_service_account" "vm" {
  account_id   = "vaultwarden-vm"
  display_name = "Vaultwarden VM"

  depends_on = [google_project_service.apis]
}

# 書き込み専用。VM が乗っ取られても既存のバックアップの削除・上書きはできない
resource "google_storage_bucket_iam_member" "vm_backup_writer" {
  bucket = google_storage_bucket.backup.name
  role   = "roles/storage.objectCreator"
  member = "serviceAccount:${google_service_account.vm.email}"
}

# ---------------------------------------------------------------------------
# VM 本体
#   e2-micro / us-west1 / 標準永続ディスク 10 GB → すべて Always Free の範囲内
# ---------------------------------------------------------------------------
resource "google_compute_instance" "vaultwarden" {
  name                      = "vaultwarden"
  machine_type              = "e2-micro"
  zone                      = var.zone
  tags                      = ["vaultwarden"]
  allow_stopping_for_update = true

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-13"
      size  = 10
      type  = "pd-standard"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.subnet.id
    stack_type = "IPV4_IPV6"

    # 外部 IPv6 のみ付与（無料）。access_config を書かないので外部 IPv4 は付かない
    ipv6_access_config {
      network_tier = "PREMIUM"
    }
  }

  service_account {
    email  = google_service_account.vm.email
    scopes = ["cloud-platform"]
  }

  scheduling {
    # Spot / プリエンプティブルは無料枠の対象外
    provisioning_model  = "STANDARD"
    preemptible         = false
    automatic_restart   = true
    on_host_maintenance = "MIGRATE"
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata = {
    enable-oslogin = "TRUE"

    # metadata_startup_script ではなく metadata に入れる（変更しても VM が作り直されないように）
    startup-script = templatefile("${path.module}/scripts/startup.sh.tftpl", {
      tailscale_hostname = var.tailscale_hostname
      signups_allowed    = var.signups_allowed
      backup_bucket      = google_storage_bucket.backup.name
    })

    # Vaultwarden の compose.yaml（イメージのバージョンは Dependabot が更新する）
    vaultwarden-compose = file("${path.module}/vaultwarden/compose.yaml")

    tailscale-authkey = var.tailscale_auth_key
  }

  lifecycle {
    ignore_changes = [
      # Debian の新しいイメージが出るたびに VM（＝データの入ったディスク）が作り直されるのを防ぐ
      boot_disk[0].initialize_params[0].image,
      # 認証キーは最初の起動で一度使うだけ。GitHub Actions（キーなし）から apply しても消さない
      metadata["tailscale-authkey"],
    ]
  }

  depends_on = [google_storage_bucket_iam_member.vm_backup_writer]
}
