# Personal admin public key, registered with DigitalOcean so it can be
# injected for root on a freshly created Droplet. Only the PUBLIC key is
# handled here; the private key never leaves the admin machine.
resource "digitalocean_ssh_key" "admin" {
  name       = var.admin_ssh_key_name
  public_key = var.admin_ssh_public_key
}

resource "digitalocean_droplet" "web" {
  name       = var.droplet_name
  region     = var.region
  size       = var.size
  image      = var.ubuntu_image
  monitoring = var.droplet_monitoring

  # Installed for root at Droplet creation time only. All later SSH access
  # (leonid, deploy, disabling root) is managed by Ansible.
  ssh_keys = [digitalocean_ssh_key.admin.fingerprint]

  lifecycle {
    # ssh_keys only has an effect at creation time — DigitalOcean injects the
    # key once and never reconciles it afterwards. It is also not populated by
    # `terraform import`, so without this, importing the existing Droplet
    # would leave a permanent phantom diff that forces a destructive
    # replacement. Ignoring post-creation changes is semantically correct:
    # authorized_keys on the running server is Ansible's job.
    ignore_changes = [ssh_keys]
  }
}
