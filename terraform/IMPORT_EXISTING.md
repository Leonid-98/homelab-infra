# Importing the existing DigitalOcean infrastructure

The server, firewall, domain and DNS records **already exist**. This Terraform
configuration describes them, but Terraform does not know that yet: an empty
state means `terraform apply` would try to **create duplicates** (and fail on
the domain, which is globally unique).

> **DO NOT run `terraform apply` against the existing account before importing
> every resource that Terraform believes it should create.**

Work through this file once, then use the normal `plan`/`apply` workflow.

## 0. Prerequisites

```sh
export DIGITALOCEAN_TOKEN="dop_v1_..."   # API -> Tokens in the control panel
cd terraform
cp terraform.tfvars.example terraform.tfvars
terraform init
```

Fill `terraform.tfvars` with values that **match reality** (see the lookup
commands below). Import adopts existing resources into state; it does not fix
a configuration that disagrees with them. A mismatch in `region`,
`ubuntu_image` or `size` shows up in the plan as a **destroy/recreate** — that
is exactly what we must avoid.

The lookups below use [`doctl`](https://docs.digitalocean.com/reference/doctl/)
(`doctl auth init` first). Everything can also be read from the control panel
UI or the HTTP API if you prefer.

## 1. Find the real IDs and attribute values

```sh
# Droplet ID, name, region, size:
doctl compute droplet list --format ID,Name,Region,"Size Slug",PublicIPv4

# Image slug the Droplet was created from:
doctl compute droplet get <DROPLET_ID> --output json | python3 -c \
  'import json,sys; print(json.load(sys.stdin)[0]["image"]["slug"])'

# Monitoring agent enabled? ("monitoring" appears in features if so)
doctl compute droplet get <DROPLET_ID> --format Features

# Firewall ID (a UUID):
doctl compute firewall list --format ID,Name

# SSH key ID and exact stored public key:
doctl compute ssh-key list --format ID,Name
doctl compute ssh-key get <KEY_ID> --format PublicKey

# DNS record IDs for the zone:
doctl compute domain records list leonid98.eu --format ID,Type,Name,Data
```

Set `terraform.tfvars` accordingly: `region`, `size`, `ubuntu_image`,
`droplet_name`, `droplet_monitoring`, and paste the SSH key **exactly as
DigitalOcean stores it** into `admin_ssh_public_key` (the key's name into
`admin_ssh_key_name`). `public_key` is create-time-only: if it differs from
what DigitalOcean has, the plan will want to replace the key.

## 2. Import each resource

Replace the `<...>` placeholders with the IDs from step 1.

```sh
terraform import digitalocean_ssh_key.admin   <KEY_ID>
terraform import digitalocean_droplet.web     <DROPLET_ID>
terraform import digitalocean_firewall.web    <FIREWALL_UUID>
terraform import digitalocean_domain.site     leonid98.eu

# DNS records are imported as <domain>,<record-id>:
terraform import digitalocean_record.root_a   leonid98.eu,<A_RECORD_ID>
terraform import digitalocean_record.www      leonid98.eu,<CNAME_RECORD_ID>
```

## 3. Review the plan — do not skip this

```sh
terraform plan
```

Read the plan line by line before any apply:

* **`-/+` or `+/-` (replace) on the Droplet, domain or SSH key: STOP.**
  A variable does not match reality — fix `terraform.tfvars`, don't apply.
  * If `image` diffs even with the right slug (old images sometimes lose
    their slug), copy whatever `terraform state show digitalocean_droplet.web`
    reports as `image` into `ubuntu_image`.
  * `ssh_keys` never diffs — the config deliberately ignores post-creation
    changes to it (see the comment in `main.tf`), because DigitalOcean only
    uses it at creation time and import does not populate it.
* **`~` (in-place update)** on cosmetic fields (firewall name, SSH key name)
  is harmless but should still be understood before applying.
* The goal state is **`No changes.`** — then configuration and reality agree.

Only when the plan is clean (or every line is understood and intended):

```sh
terraform apply
```

## Fresh server instead?

If you are building a brand-new Droplet rather than adopting the current one,
skip this file entirely: fill `terraform.tfvars`, then
`terraform init && terraform plan && terraform apply`. The complete
fresh-machine sequence (Terraform → Ansible → GitHub settings → registrar)
is in the top-level [README](../README.md).
