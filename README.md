# homelab-infra

Minimal Ansible configuration for the current `leonid98.eu` DigitalOcean homelab.

It manages only what is currently used on the VM:

- `leonid` administrator account and SSH key
- restricted `deploy` account and GitHub Actions SSH key
- SSH hardening
- Docker Engine + Docker Compose plugin
- `/srv/homelab`
- Caddy + `budget` + `oauth2-proxy` Compose services
- Google OAuth protection for `budget.leonid98.eu`
- existing Caddy Docker volumes
- root-owned generic `deploy-app` command used by application CI
- restricted `sudoers` access to that deployment command

It deliberately does **not** include Terraform, Semaphore, Authelia, databases, monitoring, or Raspberry Pi configuration yet. Add those when they become real parts of the homelab.

## Repository layout

```text
.
├── ansible.cfg
├── requirements.yml
├── secrets.local.example.yml
├── inventory/
│   └── hosts.yml
├── group_vars/
│   └── all.yml
├── playbooks/
│   ├── bootstrap.yml
│   └── site.yml
├── tasks/
│   ├── users.yml
│   ├── docker.yml
│   ├── homelab.yml
│   └── ssh.yml
├── templates/
│   ├── compose.yaml.j2
│   ├── Caddyfile.j2
│   ├── oauth2-proxy.cfg.j2
│   ├── allowed-emails.txt.j2
│   ├── deploy-app.j2
│   ├── homelab-deploy.sudoers.j2
│   └── sshd-hardening.conf.j2
└── files/ssh/
    ├── leonid.pub.example
    └── deploy.pub.example
```

## Controller requirements

Install Ansible on your laptop/control host, then install the one collection used by this repo:

```bash
ansible-galaxy collection install -r requirements.yml
```

The managed VM needs Python, which a normal Ubuntu DigitalOcean image already provides.

## Add public keys

Public keys are intentionally not bundled because their exact contents were not available when this repo was generated.

```bash
cp files/ssh/leonid.pub.example files/ssh/leonid.pub
cp files/ssh/deploy.pub.example files/ssh/deploy.pub
```

Replace the placeholder lines with the actual public keys. Private keys must never be committed.

## Fresh VM bootstrap

Before using Ansible, create the DigitalOcean VM and configure the external network controls:

- DNS: `leonid98.eu` A record -> Droplet IP
- DNS: `www` CNAME -> `leonid98.eu`
- DNS: `budget` CNAME -> `leonid98.eu` (or an A record to the Droplet IP)
- DigitalOcean Cloud Firewall inbound: TCP 22, 80, 443 only
- verify and add the new VM SSH host key to your local `known_hosts`

Update `inventory/hosts.yml` if the Droplet IP changed.

### 1. Create the replacement administrator

While initial root SSH still works:

```bash
ansible-playbook -i inventory/hosts.yml -u root playbooks/bootstrap.yml
```

Verify a second terminal can log in as `leonid` with the personal SSH key **before** disabling root SSH.

Set a local sudo password for `leonid` on the fresh VM. One simple method while the root session is still open is:

```bash
passwd leonid
```

### 2. Apply the complete server state

For the first run, while root SSH is still available:

```bash
ansible-playbook -i inventory/hosts.yml -u root playbooks/site.yml
```

This creates the deploy user, installs Docker, starts the homelab Compose project, installs the restricted CI sudo policy, and only then disables root/password SSH.

### 3. Future Ansible runs

After SSH hardening, administer through `leonid` and normal sudo:

```bash
ansible-playbook -i inventory/hosts.yml -u leonid --ask-become-pass playbooks/site.yml
```

## Release state

On a fresh VM Ansible creates:

```text
/srv/homelab/.env
BUDGET_TAG=v0.0.1
```

Ansible creates this file only when it is missing, so later configuration runs do not roll back the release selected by CI. The file is root-owned and mode `0600`; the `deploy` account cannot edit it directly.

Application CI deploys through the root-owned command:

```bash
sudo -n /usr/local/sbin/deploy-app budget v0.1.0
```

`deploy-app` derives `BUDGET_TAG` from the service name, validates the service/tag, requires the matching `*_TAG` variable to already exist in the root-managed `.env`, locks concurrent deployments, pulls only that service, atomically updates only its tag, and recreates only that service.

Adding a future app such as `blog` requires its Compose service and a root-managed `BLOG_TAG=...` entry in `.env`; the deployment script itself does not need another app-specific branch. Infrastructure services without a corresponding `*_TAG` entry cannot be deployed through this command.

## Google OAuth for budget.leonid98.eu

`leonid98.eu` and `www.leonid98.eu` stay public. The whole `budget.leonid98.eu`
hostname is private by default: Caddy routes `/oauth2/*` to `oauth2-proxy` and
runs `forward_auth` against `oauth2-proxy:4180/oauth2/auth` for everything
else. Unauthenticated requests are redirected to
`/oauth2/sign_in?rd=<original URL>` (which sends the browser straight to
Google), and authenticated requests are proxied to `budget:8000`. Only Caddy
publishes host ports; `budget` and `oauth2-proxy` are reachable solely on the
Compose network. Authorization is the explicit allowlist in
`oauth2_proxy_allowed_emails`, not a Google Workspace domain.

### One-time Google Cloud setup (manual)

1. In Google Cloud Console, create/configure a **Google Auth Platform**
   application for the project.
2. Use an **External** audience.
3. Create an OAuth client of type **Web application**.
4. Configure it with:
   - Authorized JavaScript origin: `https://budget.leonid98.eu`
   - Authorized redirect URI: `https://budget.leonid98.eu/oauth2/callback`
5. Note the **Client ID** and **Client Secret**.
6. While the OAuth app is in **Testing** mode, every allowed account must also
   be added as a Google **test user**, or Google refuses the login before
   oauth2-proxy ever sees it.
7. The Client Secret goes only on the server (below), never into Git.

### Repo-side configuration

The OAuth client ID and the personal email addresses are kept out of Git.
`playbooks/site.yml` loads the gitignored `secrets.local.yml` from the repo
root (falling back to the committed `secrets.local.example.yml`):

```bash
cp secrets.local.example.yml secrets.local.yml
```

Then fill in the real values:

```yaml
google_oauth_client_id: "<client id>.apps.googleusercontent.com"
oauth2_proxy_allowed_emails:
  - you@example.com
budget_user1_email: you@example.com
budget_user2_email: partner@example.com
```

The playbook refuses to run while any value is empty, so a fresh checkout
cannot overwrite a working server config with a blank one.

### Server-side state

Ansible manages this layout:

```text
/srv/homelab/oauth2-proxy/
├── config/                       root:root  0755
│   ├── oauth2-proxy.cfg          root:root  0644 (templated)
│   └── allowed-emails.txt        root:root  0644 (templated)
└── secrets/                      root:65532 0750
    ├── google_client_secret      root:65532 0640 (manual content)
    └── cookie_secret             root:65532 0640 (generated once)
```

`65532` is the uid/gid of the distroless `nonroot` user the pinned
oauth2-proxy image runs as; the container can read the secrets while
unprivileged host users cannot. The cookie secret is generated on the server
(32 random bytes, base64) only if the file is missing. The Google client
secret file is pre-created empty (same pattern as `.env`); put the real value
in place manually:

```bash
printf '%s' '<client secret>' | sudo tee /srv/homelab/oauth2-proxy/secrets/google_client_secret > /dev/null
sudo docker compose -f /srv/homelab/compose.yaml restart oauth2-proxy
```

A subsequent Ansible run re-enforces ownership/permissions and never
overwrites the content. oauth2-proxy will crash-loop on a fresh VM until the
client secret is populated; that is expected and harmless.

## Existing Caddy volumes

The current server uses the historical Docker volume names:

```text
budget-app_caddy_data
budget-app_caddy_config
```

The playbook creates them if missing and the Compose template references them as external volumes. On the existing server this preserves the current TLS/certificate state. On a fresh VM they start empty and Caddy obtains certificates normally.

## Current CI privilege boundary

The `deploy` user is not added to the Docker group and cannot write `/srv/homelab/.env`. Its only passwordless sudo capability is the root-owned deployment entrypoint:

```text
/usr/local/sbin/deploy-app *
```

The application GitHub Actions workflow therefore needs only:

```bash
ssh ... 'sudo -n /usr/local/sbin/deploy-app budget "<image-tag>"'
```

The wrapper validates both inputs and operates only on Compose services that have a corresponding root-managed `*_TAG` entry.

## Semaphore later

Semaphore does not need a different Ansible layout. If/when you add it, point a Semaphore repository at this Git repo, configure the Droplet inventory/SSH credentials, and create a task template for `playbooks/site.yml`.

Keep direct `ansible-playbook` execution working from your laptop so Semaphore remains a convenience layer rather than a recovery dependency.
