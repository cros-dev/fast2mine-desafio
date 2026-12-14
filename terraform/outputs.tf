output "artifact_registry_url" {
  value = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.repo.repository_id}"
}

output "gke_cluster_name" {
  value = google_container_cluster.primary.name
}

output "gke_cluster_zone" {
  value = google_container_cluster.primary.location
}

output "get_credentials_cmd" {
  value = "gcloud container clusters get-credentials ${google_container_cluster.primary.name} --zone ${var.zone} --project ${var.project_id}"
}
