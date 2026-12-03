terraform {
  required_version = ">= 1.6"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.12"
    }
  }

  # ここは手元から一度 apply するだけなので、tfstate はローカル（bootstrap/terraform.tfstate）に置く
}

provider "google" {
  project = var.project_id
  region  = var.region
}
