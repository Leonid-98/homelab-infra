# homelab-infra

Minimal Ansible configuration for the current `leonid98.eu` DigitalOcean homelab.

It manages only what is currently used on the VM:

- `leonid` administrator account and SSH key
- restricted `deploy` account and GitHub Actions SSH key
- SSH hardening
- Docker Engine + Docker Compose plugin
- `/srv/homelab`
- Caddy + `budget` + `food` + `oauth2-proxy` Compose services
- Google OAuth protection for `budget.leonid98.eu`
- existing Caddy Docker volumes
- root-owned generic `deploy-app` command used by application CI
- restricted `sudoers` access to that deployment command
- host monitoring stack: Node Exporter, Prometheus, Grafana
- Tailscale on the host and the `home.leonid98.eu` reverse proxy to Home
  Assistant over the tailnet

It deliberately does **not** include Terraform, Semaphore, Authelia, databases, or Raspberry Pi configuration yet. Add those when they become real parts of the homelab.

## Repository layout

```text
.
├── CLAUDE.md
├── ansible.cfg
├── requirements.yml
├── secrets.local.example.yml
├── inventory/
│   ├── hosts.yml
│   └── group_vars/
│       └── all.yml
├── playbooks/
│   ├── bootstrap.yml
│   ├── backup.yml
│   └── site.yml
├── tasks/
│   ├── users.yml
│   ├── docker.yml
│   ├── homelab.yml
│   ├── monitoring.yml
│   ├── tailscale.yml
│   └── ssh.yml
├── templates/
│   ├── compose.yaml.j2
│   ├── Caddyfile.j2
│   ├── oauth2-proxy.cfg.j2
│   ├── allowed-emails.txt.j2
│   ├── deploy-app.j2
│   ├── homelab-deploy.sudoers.j2
│   ├── node-exporter.service.j2
│   ├── prometheus.service.j2
│   ├── prometheus.yml.j2
│   ├── grafana.ini.j2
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
- DNS: `home` A record -> Droplet IP (currently `home.leonid98.eu A 46.101.99.191`)
- DigitalOcean Cloud Firewall inbound: TCP 22, 80, 443 only (Tailscale needs
  no inbound rule)
- verify and add the new VM SSH host key to your local `known_hosts`

Update `inventory/hosts.yml` if the Droplet IP changed.

### 1. Create the replacement administrator

While initial root SSH still works:

```bash
ansible-playbook -i inventory/hosts.yml -u root playbooks/bootstrap.yml
```

Verify a second terminal can log in as `leonid` with the personal SSH key **before** disabling root SSH.

`leonid` needs a local sudo password before SSH hardening removes root
access. Preferred: set `admin_password_hash` in `secrets.local.yml`
(`openssl passwd -6`) and let `site.yml` apply it. Manual alternative while
the root session is still open:

```bash
passwd leonid
```

Either way, `site.yml` refuses to harden SSH while the administrator has no
usable password, so forgetting this cannot lock you out.

### 2. Apply the complete server state

For the first run, while root SSH is still available:

```bash
ansible-playbook -i inventory/hosts.yml -u root playbooks/site.yml
```

This creates the deploy user, installs Docker, joins the Tailscale network, starts the homelab Compose project, installs the restricted CI sudo policy, brings up the monitoring stack, and only then disables root/password SSH.

On a fresh VM the run stops at the Tailscale step unless the host can join the tailnet: either put a `tailscale_auth_key` into `secrets.local.yml` first, or let it stop, run `sudo tailscale up` on the server, finish the browser login and re-run the playbook. See [Home Assistant remote access](#home-assistant-remote-access).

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

Adding a future app such as `blog` requires its Compose service and a root-managed `BLOG_TAG=...` entry in `.env`; the deployment script itself does not need another app-specific branch. The meal planner (`food`, github.com/Leonid-98/meal-planner, `food.leonid98.eu`) was added exactly this way; see [Adding an app](#adding-an-app) for the order of operations. Infrastructure services without a corresponding `*_TAG` entry cannot be deployed through this command.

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
7. The Client ID and Secret go into the gitignored `secrets.local.yml`,
   never into Git.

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
google_oauth_client_secret: "<client secret>"
oauth2_proxy_allowed_emails:
  - you@example.com
budget_user1_email: you@example.com
budget_user2_email: partner@example.com
admin_password_hash: "<openssl passwd -6 output>"  # optional, see bootstrap
tailscale_auth_key: "tskey-auth-..."                # optional, fresh VM only
```

The playbook refuses to run while a required value is empty, so a fresh
checkout cannot overwrite a working server config with a blank one.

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
unprivileged host users cannot.

Both secret files are fully managed: the Google client secret is written
from `google_oauth_client_secret` in `secrets.local.yml`, and the cookie
secret is generated on the server (32 random bytes, base64) when the file is
missing. A fresh VM therefore comes up with working OAuth without manual
server-side steps; the new cookie secret just means everyone signs in again
once.

## Private local state and rebuilds

The gitignored repo-root `private/` folder carries application state that
belongs neither in Git nor in variables:

```text
private/
└── budget-data/    contents of /srv/homelab/budget/data (SQLite)
```

`playbooks/backup.yml` fills it from the running server, briefly stopping
`budget` so the SQLite copy is consistent:

```bash
ansible-playbook -i inventory/hosts.yml -u leonid --ask-become-pass playbooks/backup.yml
```

During `site.yml`, `private/budget-data/` seeds `/srv/homelab/budget/data`
only when the server directory is empty: a fresh VM starts from the backup,
and a live database is never overwritten by a stale copy. To force a
re-seed, empty the server directory first.

The folder is only the default. Any backup can be handed to Ansible
explicitly — point it at a directory containing the SQLite file(s):

```bash
ansible-playbook -i inventory/hosts.yml -u root playbooks/site.yml \
  -e budget_data_backup_dir=/path/to/db-backup
```

With no backup present at all, the app simply starts with a fresh empty
database.

### Fresh VM rebuild checklist

1. Run `playbooks/backup.yml` against the old VM (fills `private/budget-data/`).
2. Create the new Droplet (Ubuntu LTS image — the Docker APT suite follows
   the release codename) and a firewall allowing inbound TCP 22/80/443.
3. Point DNS (`@`, `www`, `budget`, `home`) at the new IP, update
   `inventory/hosts.yml`, replace the old host key in `~/.ssh/known_hosts`.
4. Run `playbooks/bootstrap.yml` as root, then `playbooks/site.yml` as root.
   `secrets.local.yml` supplies the OAuth values, the sudo password hash and
   optionally a Tailscale auth key; `private/` supplies the application data.
   Without an auth key the run stops once Tailscale is installed: run
   `sudo tailscale up` on the new VM, log in, re-run `site.yml`. Afterwards
   remove the old Droplet from the tailnet in the Tailscale admin console.
5. Update the `DEPLOY_KNOWN_HOSTS` GitHub Actions variable in the budget-app
   repo with the new host key (`ssh-keyscan <new-ip>`), or CI deploys will
   fail their strict host key check.
6. Verify `https://budget.leonid98.eu` end to end, then destroy the old
   Droplet.
7. `site.yml` reinstalls the monitoring services, but not Grafana's database:
   redo the data source, dashboard and alert in the UI, and expect Prometheus
   history to start from zero (see [Monitoring](#monitoring)).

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

## Home Assistant remote access

`https://home.leonid98.eu` reaches the Home Assistant instance at home
without any port forwarding on the home router:

```text
Internet
  -> https://home.leonid98.eu          (DNS A record -> Droplet)
  -> Caddy on the Droplet              (public TLS, Docker)
  -> Tailscale private network         (tailscaled on the Ubuntu host)
  -> https://homeassistant.tail9607f6.ts.net   (Tailscale Serve on the HA device)
  -> Home Assistant
```

The Home Assistant Tailscale add-on publishes HA to the tailnet only, with
Tailscale Serve on HTTPS 443. Funnel is **not** enabled, HA's port 8123 is
never reachable from the internet, and the Droplet's public listening set is
unchanged (22, 80, 443). Tailscale itself needs no inbound firewall rule:
`tailscaled` dials out (UDP 41641, DERP relays over 443).

### Current state: switched off

`home_assistant_enabled` in `inventory/group_vars/all.yml` is the master
switch and is currently **`false`** (since 2026-09-11): the Tailscale add-on
on Home Assistant is disabled, so nothing answers behind the MagicDNS name.
While the flag is false, `site.yml` leaves the `home.leonid98.eu` site out of
the Caddyfile and skips the two Home Assistant checks; Tailscale on the
Droplet itself stays installed and joined, and the DNS record stays in place.

To re-enable: turn the add-on back on, set the flag to `true`, run
`site.yml` (Caddy is recreated with the site and obtains its certificate),
then remove the standing reminder from the repo-root `CLAUDE.md`.

### What Ansible manages

`tasks/tailscale.yml` (tag `tailscale`) installs Tailscale **natively on the
host**, not in Docker, the same way the monitoring stack is handled:

```text
/etc/apt/keyrings/tailscale.gpg               official noble keyring
/etc/apt/sources.list.d/tailscale.sources     deb822 pkgs.tailscale.com stable/noble
tailscale package                             installed, unpinned
tailscaled                                    enabled and started
```

The hand-installed `/etc/apt/sources.list.d/tailscale.list` is removed so apt
does not read the same suite twice; the keyring the installer left in
`/usr/share/keyrings/` is harmless and left alone.

The Caddy side is one more site in `templates/Caddyfile.j2`, driven by
`home_domain` and `home_assistant_upstream` in `inventory/group_vars/all.yml`:

```caddyfile
home.leonid98.eu {
    reverse_proxy https://homeassistant.tail9607f6.ts.net {
        header_up Host homeassistant.tail9607f6.ts.net
    }
}
```

The upstream is the **MagicDNS name**, never the `100.x` address: the address
can change, the name cannot. Caddy resolves it through the host's resolver,
which `tailscaled` configures via `systemd-resolved`.

### Tailnet authentication

Joining the tailnet is the one step that needs a human or a secret, and no
credential is committed. The playbook reads `tailscale status --json` and:

- **already joined** (the current Droplet): nothing happens;
- **not joined, `tailscale_auth_key` set** in the gitignored
  `secrets.local.yml`: runs `tailscale up --auth-key=...` once, with
  `no_log`, never writing the key to the server;
- **not joined, no key**: the play fails with instructions. Run
  `sudo tailscale up` on the server, finish the login in a browser, re-run.

Auth keys come from the Tailscale admin console (Settings -> Keys); a
single-use key is enough for one rebuild.

### Caddyfile and the single-file bind mount

`compose.yaml` mounts `./Caddyfile` read-only to `/etc/caddy/Caddyfile`. A
single-file bind mount is attached to the container **by inode**, and Ansible
replaces files atomically (write a temp file, rename). After a Caddyfile
change the running container therefore still sees the *old* inode, and
`caddy reload` or `docker compose restart caddy` keeps serving the old
config. The playbook handles this in three places:

1. `template ... validate:` runs `caddy validate` on the rendered file with
   the `caddy_image` container before it replaces the live file, so a broken
   edit fails the play and never reaches Caddy.
2. The `recreate caddy` handler does `docker compose up -d --force-recreate
   caddy` (`docker_compose_v2` with `recreate: always`), which is the only
   way the container picks up the new mount.
3. After flushing handlers, the play compares the Caddyfile's sha256 on the
   host with the one inside the container and fails if they differ, then runs
   `caddy validate` inside the running container.

### DNS

DNS is not managed by this repo (see the bootstrap section); the record was
created by hand in the DNS provider:

```text
home.leonid98.eu   A   46.101.99.191
```

### Verification

On the Droplet:

```bash
systemctl is-active tailscaled
tailscale status
getent hosts homeassistant.tail9607f6.ts.net
curl -fsS -o /dev/null -w '%{http_code}\n' https://homeassistant.tail9607f6.ts.net/

cd /srv/homelab
docker compose ps
docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile
sha256sum Caddyfile; docker compose exec caddy sha256sum /etc/caddy/Caddyfile
```

`site.yml` runs the same checks as tasks. The `getent` and `curl` lines, and
the external check below, only apply while `home_assistant_enabled` is true.
Externally, from any network:

```bash
curl -fsS -o /dev/null -w '%{http_code}\n' https://home.leonid98.eu/
```

Only Tailscale can be applied on its own:

```bash
ansible-playbook -i inventory/hosts.yml -u leonid --ask-become-pass \
  playbooks/site.yml --tags tailscale
```

## Monitoring

Node Exporter, Prometheus and Grafana run on the Droplet **natively via
systemd**, not in Docker, even though Docker is installed. They were installed
by hand first; `tasks/monitoring.yml` now owns them, so `site.yml` reproduces
the whole stack on a fresh VM.

Nothing about monitoring is publicly reachable. The public listening set is
unchanged:

```text
22   SSH
80   HTTP
443  HTTPS
```

Every monitoring service binds to loopback only and is reached through an SSH
tunnel:

```text
127.0.0.1:9100   node_exporter
127.0.0.1:9090   prometheus
127.0.0.1:3000   grafana
```

Do **not** open 3000, 9090 or 9100 in the DigitalOcean firewall.

### What Ansible manages

```text
Node Exporter 1.12.1   node_exporter system user
                       /usr/local/bin/node_exporter
                       /etc/systemd/system/node-exporter.service
                       service enabled and started

Prometheus 3.13.2      prometheus system user
                       /usr/local/bin/prometheus, /usr/local/bin/promtool
                       /etc/prometheus/prometheus.yml
                       /var/lib/prometheus (prometheus:prometheus 0750)
                       /etc/systemd/system/prometheus.service
                       service enabled and started

Grafana OSS            apt.grafana.com repository and signing key
                       grafana package, version-pinned
                       /etc/grafana/grafana.ini
                       grafana-server enabled and started
```

Versions, listen addresses, retention and scrape intervals are variables in
`inventory/group_vars/all.yml`. Runtime files stay in their conventional
locations, deliberately **not** under `/srv/homelab`, which remains the
Compose project directory:

```text
/usr/local/bin/node_exporter
/usr/local/bin/prometheus
/usr/local/bin/promtool
/etc/prometheus/
/etc/grafana/
/var/lib/prometheus/
/var/lib/grafana/
/etc/systemd/system/
```

Upgrading is a variable bump: change `node_exporter_version` or
`prometheus_version` together with the matching `*_sha256` (from the release's
`sha256sums.txt`), or `grafana_version`, then re-run `site.yml`. Both tarballs
are checksum-verified and the pins are amd64-only, like the Droplet. Ansible
compares `--version` output first, so a run that is already on the pinned
version downloads nothing.

Prometheus' config is rendered through `promtool check config` before it
replaces the live file, so a broken edit fails the play rather than the
service.

The tasks are tagged, so monitoring can be applied on its own without touching
Docker, Compose or SSH:

```bash
ansible-playbook -i inventory/hosts.yml -u leonid --ask-become-pass \
  playbooks/site.yml --tags monitoring
```

Two pins worth knowing about:

- **Grafana 13.1.4, not 13.1.2.** The server was installed by hand at 13.1.2,
  which `apt.grafana.com` no longer publishes — its stable suite jumps 13.1.1
  to 13.1.4 — so pinning the installed version would break a rebuild. The first
  Ansible run therefore upgrades Grafana once.
- **`grafana.ini` becomes a minimal override file** holding only the `[server]`
  block; everything else falls back to `/usr/share/grafana/conf/defaults.ini`,
  and the packaged paths come from the unit and `/etc/default/grafana-server`.
  The template keeps a timestamped backup the first time it replaces the
  hand-edited file.

### What Ansible does not manage

Grafana's own database, `/var/lib/grafana/grafana.db`: the admin password, the
Prometheus data source, the imported dashboard and the alert rule all live
there, outside Git and outside any backup. A rebuilt VM comes up with all three
services running and metrics collecting, but with an empty Grafana — redo
[Grafana state](#grafana-state) by hand. Prometheus' TSDB in
`/var/lib/prometheus` is not backed up either, so history restarts from zero.

### Verification

```bash
/usr/local/bin/node_exporter --version
/usr/local/bin/prometheus --version
sudo systemctl status node-exporter prometheus grafana-server --no-pager

sudo ss -lntp | grep -E '9100|9090|3000'

curl -fsS http://127.0.0.1:9100/metrics | head
curl -fsS http://127.0.0.1:9090/-/healthy
curl -fsS 'http://127.0.0.1:9090/api/v1/query?query=up'
curl -fsS http://127.0.0.1:3000/api/health
```

Both scrape targets should report `up=1`:

```text
job="prometheus"  instance="127.0.0.1:9090"
job="node"        instance="127.0.0.1:9100"
```

Grafana's health response reports `"database": "ok"` and its version.

### Access over SSH

From the workstation:

```bash
ssh -N \
  -L 3000:127.0.0.1:3000 \
  -L 9090:127.0.0.1:9090 \
  leonid@leonid98.eu
```

Then browse `http://localhost:3000` (Grafana) and `http://localhost:9090`
(Prometheus).

The boundary was tested, not assumed: `curl --connect-timeout 3
http://leonid98.eu:9090` fails while the tunneled request on the same port
succeeds.

### Grafana state

Configured through the UI, stored only in `grafana.db`:

- admin password changed from the default `admin/admin`
- Prometheus data source `Prometheus` -> `http://127.0.0.1:9090`, no
  authentication, because Prometheus is loopback-only
- imported dashboard **Node Exporter Full** (dashboard ID `1860`), verified
  showing CPU, RAM, disk, load, uptime and network metrics

Provisioning these from `/etc/grafana/provisioning/` would put them under
Ansible too, but a provisioned data source clashes with the existing
hand-created one of the same name, so that is a deliberate follow-up rather
than part of this takeover.

### Alerting

One Grafana-managed alert exists, in folder `Homelab`: **root filesystem >
80%**.

```promql
100 * (
  1 -
  node_filesystem_avail_bytes{
    mountpoint="/",
    fstype!~"tmpfs|overlay"
  }
  /
  node_filesystem_size_bytes{
    mountpoint="/",
    fstype!~"tmpfs|overlay"
  }
)
```

```text
Condition:            Last value > 80
Evaluation interval:  1m
Pending period:       10m
```

Evaluation itself was proven with a throwaway rule (`vector(1)`, last value
> 0, pending 0s) that reached `Alerting` and was then deleted.

No contact point is configured yet, so the alert currently only changes state
in the Grafana UI — nothing is delivered anywhere.

## Semaphore later

Semaphore does not need a different Ansible layout. If/when you add it, point a Semaphore repository at this Git repo, configure the Droplet inventory/SSH credentials, and create a task template for `playbooks/site.yml`.

Keep direct `ansible-playbook` execution working from your laptop so Semaphore remains a convenience layer rather than a recovery dependency.

## Adding an app

What it took to add `food` (github.com/Leonid-98/meal-planner), in the order
that avoids chicken-and-egg problems between CI and this repo:

1. **App repo.** Copy `release.yml` from budget-app, change the image name and
   the service name in `deploy-app <service> "$image_tag"`. Add the same
   Actions secret (`DEPLOY_SSH_KEY`) and variables (`DEPLOY_KNOWN_HOSTS`,
   `DEPLOY_USER`, `DEPLOY_HOST`) as budget-app. Push a tag: the `build` job
   pushes `ghcr.io/leonid-98/<image>:<tag>`; the `deploy` job fails once with
   `Service is not CI-deployable`, because the server does not know the
   service yet. Make the GHCR package **public** (Packages → package →
   Package settings → Change visibility): the server pulls anonymously.
2. **DNS.** `A` record `<app>.leonid98.eu` → the Droplet. Caddy fetches the
   certificate on the first request.
3. **This repo.** `<app>_domain` and `<app>_bootstrap_tag` (the tag built in
   step 1) in `inventory/group_vars/all.yml`; a Compose service; a Caddy site
   `{{ <app>_domain }} { import google_auth <service>:<port> }`; the data
   directory, `.env` bootstrap entry and backup tasks (grep for `food` in
   `tasks/homelab.yml` and `playbooks/backup.yml`). Apply it the usual way:

   ```sh
   ansible-playbook -i inventory/hosts.yml -u leonid --ask-become-pass playbooks/site.yml
   ```

   It appends `<APP>_TAG=` to `.env` only when missing and starts the service.
4. From now on a tag push in the app repo deploys through `deploy-app`.

One oauth2-proxy protects every host. Its `redirect_url` stays on
`budget.leonid98.eu`, so the Google client needs no new redirect URI; the
session and CSRF cookies are set for `.leonid98.eu` (`cookie_domains`) and the
post-login redirect to another subdomain is allowed by `whitelist_domains`.
Signing in on one app signs in on all of them. If a login ever loops on a new
host, the fallback is to add `https://<host>/oauth2/callback` to the Google
client and drop `redirect_url` so oauth2-proxy derives it per host.
