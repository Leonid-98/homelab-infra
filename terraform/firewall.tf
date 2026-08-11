# DigitalOcean Cloud Firewall — the outer network boundary.
#
# Inbound: only 22 (SSH), 80 (HTTP) and 443 (HTTPS). Everything else —
# including the application's internal port 8000 and the Docker API — is
# denied by omission.
#
# Port 22 stays open to the Internet on purpose: GitHub-hosted Actions
# runners SSH in to deploy and have no static source IPs. See README.md
# ("Why port 22 is public") for the tradeoff and possible future
# improvements. Do NOT compensate by weakening SSH authentication.
#
# Outbound remains broadly allowed (apt, Docker pulls, ACME, DNS, ...).
resource "digitalocean_firewall" "web" {
  name        = "${var.droplet_name}-firewall"
  droplet_ids = [digitalocean_droplet.web.id]

  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = var.ssh_source_addresses
  }

  inbound_rule {
    protocol         = "tcp"
    port_range       = "80"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  inbound_rule {
    protocol         = "tcp"
    port_range       = "443"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}
