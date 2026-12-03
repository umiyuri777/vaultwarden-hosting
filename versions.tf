terraform {
  required_version = ">= 1.6"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.12"
    }
  }

  # tfstate はローカル保存（terraform.tfstate）。
  # Tailscale の認証キーなども平文で入るので、Git にはコミットしないこと（.gitignore 済み）。
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}
