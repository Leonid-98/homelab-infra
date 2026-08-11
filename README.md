# leonid98.eu infrastructure

This repository describes the infrastructure around `leonid98.eu`.

It deliberately separates three responsibilities:

- **Terraform**: DigitalOcean resources (Droplet, Cloud Firewall, DNS).
- **Ansible**: Ubuntu host configuration (deploy user, Docker, `/srv/budget-app`, Compose/Caddy config, restricted sudo permissions).
- **Docker Compose**: runtime containers (Caddy + the application image).

The application source code and Docker build remain in the separate `budget-app` repository.

## Repository layout

```text
.
├── ansible/
│   ├── ansible.cfg
│   ├── inventory.ini
│   ├── requirements.yml
│   ├── site.yml
│   ├── group_vars/
│   │   └── all.yml
│   └── templates/
│       ├── Caddyfile.j2
│       ├── compose.yaml.j2
│       └── sudoers-budget-app-deploy.j2
└── terraform/
    ├── versions.tf
    ├── variables.tf
    ├── main.tf
    ├── outputs.tf
    ├── terraform.tfvars.example
    └── IMPORT_EXISTING.md
```

## 1. Reproduce the current Ubuntu host with Ansible

Install Ansible on your laptop, then install the collection used by the playbook:

```bash
cd ansible
ansible-galaxy collection install -r requirements.yml
```

The inventory currently points at the existing Droplet:

```text
46.101.99.191
```

The initial inventory uses `root` because this server was bootstrapped manually as root. After creating a normal administrator account and hardening SSH, change `ansible_user` in `inventory.ini`.

The playbook expects the GitHub deployment public key to exist on the laptop at:

```text
~/.ssh/github_actions_deploy.pub
```

Preview changes:

```bash
ansible-playbook site.yml --check --diff
```

Apply:

```bash
ansible-playbook site.yml
```

The playbook intentionally does **not** write `release.env`. That file represents the currently deployed application version and remains owned by the deployment pipeline. On a brand-new host, the first release workflow creates it.

## 2. Application runtime

Ansible installs this runtime definition at `/srv/budget-app/compose.yaml`:

```text
Internet -> Caddy :80/:443 -> app:8000 on Docker's private network
```

The app container has no published host port. Caddy is the only web-facing container.

The deployed application image is selected by `/srv/budget-app/release.env`, for example:

```text
IMAGE_TAG=v0.1.0
```

The application repository's GitHub Actions release workflow owns that value.

## 3. Terraform

Terraform describes the DigitalOcean layer:

- Droplet
- Cloud Firewall
- `leonid98.eu` DNS zone
- root `A` record
- `www` CNAME

### Important: the resources already exist

Do **not** run `terraform apply` against the existing account before importing the current resources into Terraform state. Otherwise Terraform will treat the configuration as instructions to create new resources.

Read `terraform/IMPORT_EXISTING.md` first.

After the existing resources are imported, the normal workflow becomes:

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars
export TF_VAR_do_token='...'
terraform init
terraform plan
terraform apply
```

Never commit `terraform.tfvars`, Terraform state, DigitalOcean tokens, private SSH keys, or GitHub credentials.

## Security boundaries preserved by this repo

- `deploy` is not placed in the `docker` group.
- `deploy` gets passwordless sudo only for the two exact Compose commands used by deployment.
- `/srv/budget-app/compose.yaml` and `Caddyfile` are root-owned.
- `/srv/budget-app/release.env` is deployment-owned and contains only the selected image tag.
- The app port `8000` is not published on the host.
- Public web ingress is only through Caddy on ports 80 and 443.

SSH hardening is intentionally not included yet because it should be added only after testing a non-root administrator login and lockout recovery path.
