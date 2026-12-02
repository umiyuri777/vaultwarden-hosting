output "ssh_command" {
  description = "IAP 経由で VM に SSH する"
  value       = "gcloud compute ssh ${google_compute_instance.vaultwarden.name} --zone ${var.zone} --project ${var.project_id} --tunnel-through-iap"
}

output "startup_log_command" {
  description = "起動スクリプトのログを見る"
  value       = "gcloud compute ssh ${google_compute_instance.vaultwarden.name} --zone ${var.zone} --project ${var.project_id} --tunnel-through-iap -- sudo journalctl -u google-startup-scripts.service --no-pager"
}

output "backup_bucket" {
  description = "バックアップ先のバケット"
  value       = "gs://${google_storage_bucket.backup.name}"
}

output "vaultwarden_url_hint" {
  description = "アクセス先 URL（tailnet 名は Tailscale 管理画面の DNS ページで確認）"
  value       = "https://${var.tailscale_hostname}.<tailnet名>.ts.net"
}
