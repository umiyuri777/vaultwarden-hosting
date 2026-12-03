terraform {
  required_version = ">= 1.6"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.12"
    }
  }

  # tfstate は GCS（bootstrap/ で作るバケット）に置く。手元と GitHub Actions で共有し、同時実行はロックされる。
  # バケット名はプロジェクト ID を含むので、ここには書かずに init 時に渡す:
  #   terraform init -backend-config="bucket=<プロジェクトID>-tfstate"
  backend "gcs" {
    prefix = "vaultwarden"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}
