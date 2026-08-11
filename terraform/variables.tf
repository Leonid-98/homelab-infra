variable "do_token" {
  description = "DigitalOcean API token. Prefer TF_VAR_do_token instead of writing it to disk."
  type        = string
  sensitive   = true
}

variable "droplet_name" {
  description = "DigitalOcean Droplet name."
  type        = string
}

variable "region" {
  description = "DigitalOcean region slug of the existing/new Droplet, for example fra1 or ams3."
  type        = string
}

variable "image" {
  description = "DigitalOcean image slug, for example ubuntu-24-04-x64. Match the OS you intend to reproduce."
  type        = string
}

variable "size" {
  description = "DigitalOcean Droplet size slug."
  type        = string
  default     = "s-1vcpu-1gb"
}

variable "ssh_key_fingerprints" {
  description = "SSH key fingerprints/IDs to install when creating a new Droplet."
  type        = list(string)
}

variable "domain_name" {
  description = "Public domain managed by DigitalOcean DNS."
  type        = string
  default     = "leonid98.eu"
}

variable "ssh_source_cidrs" {
  description = "CIDRs allowed to reach SSH. Current GitHub-hosted deployment requires broadly reachable SSH unless another access design is used."
  type        = list(string)
  default     = ["0.0.0.0/0", "::/0"]
}
