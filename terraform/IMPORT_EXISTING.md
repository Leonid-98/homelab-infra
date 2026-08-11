# Import the existing DigitalOcean resources

The Terraform configuration describes resources that already exist in your DigitalOcean account.
Import them before the first `terraform apply`.

## Prerequisites

```bash
cp terraform.tfvars.example terraform.tfvars
# Fill region/image/SSH key values from DigitalOcean.

export TF_VAR_do_token='YOUR_DIGITALOCEAN_API_TOKEN'
terraform init
```

Do not commit the token or `terraform.tfvars`.

## 1. Droplet

Find the existing Droplet ID in the DigitalOcean UI/API/`doctl`, then:

```bash
terraform import digitalocean_droplet.web DROPLET_ID
```

## 2. Cloud Firewall

Find the existing firewall UUID, then:

```bash
terraform import digitalocean_firewall.web FIREWALL_UUID
```

## 3. Domain

Domains import by domain name:

```bash
terraform import digitalocean_domain.site leonid98.eu
```

## 4. DNS records

DigitalOcean DNS records import as `domain,record-id`.
Find record IDs, for example with `doctl`:

```bash
doctl compute domain records list leonid98.eu
```

Then import the root A record and `www` CNAME:

```bash
terraform import digitalocean_record.root_a leonid98.eu,ROOT_A_RECORD_ID
terraform import digitalocean_record.www leonid98.eu,WWW_CNAME_RECORD_ID
```

## 5. Reconcile configuration

Now run:

```bash
terraform plan
```

Do not apply immediately if Terraform proposes destructive replacement of the Droplet. First adjust `terraform.tfvars` and the resource configuration until the plan accurately reflects the existing infrastructure.

Some Droplet properties can force replacement when changed, so the initial goal is a no-op or clearly understood plan.
