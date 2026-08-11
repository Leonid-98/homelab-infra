# Authentication: the DigitalOcean provider reads the API token from the
# DIGITALOCEAN_TOKEN environment variable. The token is never written to
# disk in this repository:
#
#   export DIGITALOCEAN_TOKEN="dop_v1_..."
#
# Create the token in the DigitalOcean control panel under
# API -> Tokens (it needs read+write scope for Droplets, Firewalls and DNS).
provider "digitalocean" {}
