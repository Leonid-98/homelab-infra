output "droplet_ipv4" {
  description = "Public IPv4 of the Droplet. Use it for the Ansible inventory and the DEPLOY_HOST GitHub variable."
  value       = digitalocean_droplet.web.ipv4_address
}

output "domain_name" {
  description = "Domain served by this infrastructure."
  value       = digitalocean_domain.site.name
}

output "registrar_nameservers" {
  description = "Nameservers to configure MANUALLY at the external registrar."
  value = [
    "ns1.digitalocean.com",
    "ns2.digitalocean.com",
    "ns3.digitalocean.com",
  ]
}
