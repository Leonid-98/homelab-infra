variable "droplet_name" {
  description = "Name of the Droplet. When importing, this must match the existing Droplet's name exactly (a mismatch shows as an in-place rename in the plan)."
  type        = string
}

variable "region" {
  description = "DigitalOcean region slug (e.g. fra1, ams3). No default on purpose: for the existing server, look it up with `doctl compute droplet list --format Name,Region` or in the control panel. Changing it would force Droplet replacement."
  type        = string
}

variable "size" {
  description = "Droplet size slug. s-1vcpu-1gb matches the current 1 vCPU / 1 GB / 25 GB server."
  type        = string
  default     = "s-1vcpu-1gb"
}

variable "ubuntu_image" {
  description = "Ubuntu image slug (e.g. ubuntu-24-04-x64). No default on purpose: when importing, this must match what the existing Droplet was created from, otherwise Terraform plans a destructive replacement. See IMPORT_EXISTING.md for how to find it."
  type        = string
}

variable "droplet_monitoring" {
  description = "Whether the DigitalOcean monitoring agent is enabled. Set to match the existing Droplet when importing (check the plan: a mismatch here can force replacement)."
  type        = bool
  default     = true
}

variable "domain_name" {
  description = "Public domain managed by DigitalOcean DNS."
  type        = string
  default     = "leonid98.eu"
}

variable "admin_ssh_key_name" {
  description = "Display name of the personal admin SSH key in DigitalOcean. When importing, match the existing key's name (`doctl compute ssh-key list`)."
  type        = string
  default     = "personal-admin-key"
}

variable "admin_ssh_public_key" {
  description = "Personal admin PUBLIC SSH key (one OpenSSH line, e.g. contents of ~/.ssh/id_ed25519.pub). DigitalOcean installs it for root on a freshly created Droplet. Never put a private key here."
  type        = string
}

variable "ssh_source_addresses" {
  description = <<-EOT
    CIDRs allowed to reach SSH (TCP 22). Deliberately open to the whole
    Internet by default: GitHub-hosted Actions runners deploy over SSH and
    have no static source IPs. Authentication still requires SSH keys
    (password and root login are disabled by Ansible). Tighten this only
    after the deployment path no longer needs public SSH (VPN, relay,
    self-hosted runner with a static IP, ...).
  EOT
  type        = list(string)
  default     = ["0.0.0.0/0", "::/0"]
}
