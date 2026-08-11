# DigitalOcean is the authoritative DNS for the zone. Registrar delegation
# is NOT managed here: the registrar is external, and pointing it at
#   ns1.digitalocean.com / ns2.digitalocean.com / ns3.digitalocean.com
# is a manual step (see README.md).
resource "digitalocean_domain" "site" {
  name = var.domain_name
}

# Apex record takes its value from the Droplet resource — the IP is never
# hardcoded, so a rebuilt Droplet automatically updates DNS.
resource "digitalocean_record" "root_a" {
  domain = digitalocean_domain.site.id
  type   = "A"
  name   = "@"
  value  = digitalocean_droplet.web.ipv4_address
}

resource "digitalocean_record" "www" {
  domain = digitalocean_domain.site.id
  type   = "CNAME"
  name   = "www"
  value  = "${var.domain_name}."
}
