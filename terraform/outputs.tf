output "droplet_ipv4" {
  value = digitalocean_droplet.web.ipv4_address
}

output "site_url" {
  value = "https://${var.domain_name}"
}
