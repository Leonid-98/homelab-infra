# leonid98.eu — homelab infrastructure

Infrastructure-as-code for **one small DigitalOcean Ubuntu Droplet** serving
the [budget-app](https://github.com/leonid-98/budget-app) behind Caddy with
automatic HTTPS. Deliberately boring, explicit and auditable — no modules,
no orchestrators, no secret-management stack. One VM.

Responsibility split:

| Layer | Tool | Lives in |
|---|---|---|
| Cloud resources (Droplet, firewall, DNS) | Terraform | [terraform/](terraform/) |
| Operating system / host configuration | Ansible | [ansible/](ansible/) |
| Application runtime | Docker Compose | rendered to `/srv/budget-app/` |
| Application CI/CD | GitHub Actions | the **separate** app repository |

Anything that cannot be automated from this repository is documented below as
a **manual** step. Nothing in this README assumes a manual step has already
happened.

## Architecture

```
                     Internet
                        |
             DigitalOcean Firewall
                        |
               +--------+--------+
               |        |        |
              22       80       443
               |        |        |
             SSH      Caddy    Caddy
               |        \       /
               |         \     /
               |          HTTPS
               |            |
               |         app:8000
               |       Docker network
               |
        +------+------+
        |             |
      leonid        deploy
        |             |
    normal sudo     only exact
                    deployment
                    sudo commands
```

* **Caddy is the only public web entry point.** It owns ports 80/443,
  redirects HTTP→HTTPS, terminates TLS (automatic Let's Encrypt issuance and
  renewal) and reverse-proxies to `app:8000` over the private compose
  network. The app container publishes **no** host ports.
* **Two SSH identities, no direct root.** `leonid` is the human
  administrator (key login, password-protected sudo). `deploy` exists only
  for GitHub Actions (restricted key, two exact sudo commands). Direct root
  SSH and all password SSH are disabled.
* **Denied by omission:** app port 8000, the Docker API, and every other
  inbound port are simply not opened at the cloud firewall.

DNS (DigitalOcean is authoritative): `leonid98.eu` A → Droplet IPv4
(derived from the Terraform resource, never hardcoded), `www` CNAME →
`leonid98.eu`.

## Repository layout

```
.
├── README.md                  ← you are here; manual steps live here too
├── .gitignore
├── Makefile                   ← local validation shortcuts only
├── terraform/
│   ├── versions.tf            ← Terraform/provider version constraints
│   ├── providers.tf           ← auth via DIGITALOCEAN_TOKEN env var
│   ├── variables.tf
│   ├── main.tf                ← SSH key + Droplet
│   ├── firewall.tf            ← cloud firewall (22/80/443 in, all out)
│   ├── dns.tf                 ← zone, apex A, www CNAME
│   ├── outputs.tf
│   ├── terraform.tfvars.example
│   └── IMPORT_EXISTING.md     ← adopt the CURRENT server without recreating it
└── ansible/
    ├── ansible.cfg
    ├── inventory.ini.example  ← copy to inventory.ini (gitignored)
    ├── requirements.yml       ← ansible.posix collection
    ├── site.yml               ← the entire host configuration, ordered
    ├── group_vars/all.yml     ← usernames, paths, key locations
    ├── handlers/main.yml      ← sshd validate → reload chain
    └── templates/
        ├── compose.yaml.j2    → /srv/budget-app/compose.yaml
        ├── Caddyfile.j2       → /srv/budget-app/Caddyfile
        ├── 99-hardening.conf.j2 → /etc/ssh/sshd_config.d/99-hardening.conf
        └── sudoers-budget-app-deploy.j2 → /etc/sudoers.d/budget-app-deploy
```

## What is automated, what is manual

**AUTOMATED BY TERRAFORM** — Droplet; cloud firewall (inbound 22/80/443,
outbound open); DNS zone + apex A + www CNAME (A record value comes from the
Droplet resource); registration of the admin public SSH key with
DigitalOcean.

**AUTOMATED BY ANSIBLE** — users `leonid` and `deploy` with their authorized
keys (deploy's key `restrict`-ed); Docker Engine + Compose plugin from
Docker's official apt repository; `/srv/budget-app/` runtime configuration
(compose.yaml, Caddyfile, empty release.env placeholder); the restricted
deploy sudoers policy; SSH hardening with validate-before-reload.

**AUTOMATED BY APPLICATION CI/CD** (in `leonid-98/budget-app`, not here) —
tests on push/PR; image build + push to GHCR on tag / manual dispatch;
writing `IMAGE_TAG=…` to `/srv/budget-app/release.env`; running the two
permitted `docker compose` commands over SSH.

**MANUAL ONE-TIME STEPS** — registering the domain; creating the
DigitalOcean API token; generating both SSH key pairs; setting `leonid`'s
sudo password hash at bootstrap; pointing the registrar at DigitalOcean's
nameservers; first-connection host key verification; running the first
release.

**MANUAL EXTERNAL SETTINGS** — GitHub repository secret `DEPLOY_SSH_KEY` and
variables `DEPLOY_HOST` / `DEPLOY_USER` / `DEPLOY_KNOWN_HOSTS` (details
[below](#github-configuration-manual-external-settings)); registrar
nameserver delegation.

## Prerequisites

On your machine: `terraform` (≥ 1.5), `ansible` (ansible-core ≥ 2.15),
`ssh`; optionally `doctl` (needed for the import lookups) and `ansible-lint`.
Plus: a DigitalOcean account, control of the domain at its external
registrar, and admin access to the `leonid-98/budget-app` GitHub repository.

## SSH identities (manual step)

Two conceptually separate key pairs. **Neither private key is ever committed
to any repository, and Ansible never reads the private halves at all.**

**A. Human admin key** — typically already exists:

```sh
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519        # if you don't have one
```

Private key stays on your machine. The public key goes (a) to DigitalOcean
via Terraform for initial root bootstrap, and (b) into `leonid`'s
`authorized_keys` via Ansible.

**B. GitHub Actions deployment key** — dedicated, never reused:

```sh
ssh-keygen -t ed25519 -C github-actions-deploy -f ~/.ssh/github_actions_deploy
```

Private key goes into the GitHub Actions secret `DEPLOY_SSH_KEY` (and may
stay on your machine, or be deleted after uploading). The public key is
installed by Ansible into `/home/deploy/.ssh/authorized_keys` with the
OpenSSH `restrict` option, which disables PTY allocation, agent forwarding,
port forwarding and X11 forwarding — command execution only, which is all a
deployment needs.

## Fresh-server bootstrap (complete sequence)

For adopting the **existing** server instead, see
[terraform/IMPORT_EXISTING.md](terraform/IMPORT_EXISTING.md) — and read its
warning before any `terraform apply`.

1. **Domain** (manual): register/hold `leonid98.eu` at the external registrar.
2. **API token** (manual): create a DigitalOcean API token (API → Tokens)
   and export it — never write it to a file in this repo:
   ```sh
   export DIGITALOCEAN_TOKEN="dop_v1_..."
   ```
3. **SSH keys** (manual): see [SSH identities](#ssh-identities-manual-step).
4. **Terraform:**
   ```sh
   cd terraform
   cp terraform.tfvars.example terraform.tfvars   # fill in real values
   terraform init
   terraform plan     # read it
   terraform apply
   terraform output -raw droplet_ipv4
   ```
5. **Wait for SSH** on the new Droplet:
   ```sh
   until nc -z <droplet_ipv4> 22; do sleep 5; done
   ```
6. **Host key trust** (manual, important): before the first connection,
   open the Droplet's web console (DigitalOcean control panel) and run
   `cat /etc/ssh/ssh_host_ed25519_key.pub`. When ssh/Ansible shows the
   fingerprint prompt, compare against
   `ssh-keygen -lf` of that value. This same value becomes
   `DEPLOY_KNOWN_HOSTS` later. Never bypass this with
   `StrictHostKeyChecking=no`.
7. **Ansible inventory:**
   ```sh
   cd ../ansible
   cp inventory.ini.example inventory.ini    # phase 1: ansible_user=root
   ansible-galaxy collection install -r requirements.yml
   ```
8. **Admin sudo password** (manual): `leonid` logs in with a key, but sudo
   asks for a password — so the account needs one. Generate a SHA-512 hash
   and put it in a gitignored file:
   ```sh
   openssl passwd -6        # prompts; prints $6$...
   cat > secrets.local.yml <<'EOF'
   admin_password_hash: "$6$PASTE_THE_HASH_HERE"
   EOF
   ```
   (`secrets.local.yml` is gitignored. The playbook refuses to disable root
   SSH if no usable admin password would exist — a lockout guard.)
9. **Run the playbook as root:**
   ```sh
   ansible-playbook site.yml -e @secrets.local.yml
   ```
   Ansible then, in order: creates `leonid` (sudo group, password set),
   installs their key; creates `deploy`, installs the restricted key;
   installs Docker; installs `/srv/budget-app` config; installs the deploy
   sudoers policy; installs SSH hardening, validates the full sshd config,
   and only then reloads sshd. Root SSH dies last, never first.
10. **Verify access** (expected results in parentheses):
    ```sh
    ssh leonid@<droplet_ipv4>          # works
    sudo whoami                        # asks for password → root
    ssh root@<droplet_ipv4>            # Permission denied
    ```
11. **Switch the inventory to phase 2**: edit `inventory.ini` to
    `ansible_user=leonid` (see the example file). From now on:
    ```sh
    ansible-playbook site.yml --ask-become-pass
    ```
    Delete `secrets.local.yml` if you like — the password is set.
12. **GitHub settings** (manual):
    [see below](#github-configuration-manual-external-settings).
13. **Registrar delegation** (manual): at the external registrar, set the
    nameservers to `ns1.digitalocean.com`, `ns2.digitalocean.com`,
    `ns3.digitalocean.com`. If email or other services were ever configured
    on this domain, export/preserve MX/TXT/etc. records **before** switching
    authoritative DNS (currently none are assumed).
14. **Verify DNS** (propagation can take up to the old NS TTL):
    ```sh
    dig NS leonid98.eu
    dig leonid98.eu          # → Droplet IPv4
    dig www.leonid98.eu      # → CNAME → Droplet IPv4
    ```
15. **First release**: run the release workflow in `leonid-98/budget-app`
    (push a tag like `v0.1.0`, or workflow_dispatch). This writes the first
    real `release.env` and starts the containers.
16. **Verify** `https://leonid98.eu` and run the
    [post-bootstrap checklist](#post-bootstrap-verification-checklist).

**Ordering dependency — DNS before TLS:** Caddy can only obtain
certificates once `leonid98.eu`/`www.leonid98.eu` resolve to the Droplet
and ports 80+443 are reachable. If the first release runs before the
registrar delegation has propagated (steps 13–14), the site serves TLS
errors until issuance succeeds — Caddy keeps retrying on its own; no
action needed beyond waiting. Starting the first release *after* DNS
verification avoids the noise.

## Ansible behaviour worth knowing

* **Idempotent:** re-running `ansible-playbook site.yml` against a correct
  host reports no changes.
* **`release.env` is CI-owned.** Ansible pre-creates it *empty*
  (`deploy:deploy`, `0600`) because `/srv/budget-app` is root-owned and
  `deploy` couldn't create files there; owning the file lets the pipeline
  rewrite its content. Ansible never overwrites it afterwards (`force:
  false`) — it records the currently deployed release, which is runtime
  state, not configuration. Until the first deployment, `IMAGE_TAG` is
  unset and compose fails fast with "IMAGE_TAG is required": expected.
* **Config changes don't restart the app.** If you change
  `compose.yaml.j2`/`Caddyfile.j2` and re-run Ansible, the new files land on
  the server but take effect at the next deployment — or immediately via
  `ssh leonid@… ` and `sudo docker compose --env-file /srv/budget-app/release.env
  -f /srv/budget-app/compose.yaml up -d --remove-orphans`.
* **sshd drop-in caveat:** sshd is first-match-wins and Ubuntu includes
  `sshd_config.d/*.conf` in lexical order, so an earlier drop-in (cloud-init
  writes `50-cloud-init.conf`) could shadow `99-hardening.conf`. The
  checklist below verifies the *effective* configuration with `sshd -T`
  rather than assuming.

## Security model — why it is the way it is

* **Why `deploy` is not in the `docker` group:** the Docker socket is
  root-equivalent (any member can mount `/` into a container). Group
  membership would silently turn the CI credential into full root.
* **Why `deploy` has exactly two sudo commands:** sudoers matches arguments
  verbatim, so the pipeline can pull and start *this* compose project and
  nothing else — no `docker ps`, no other flags, no shell as root. A leaked
  deploy key is then only worth "deploy the latest published image".
* **Why root SSH is disabled:** removes the most-attacked account from the
  network surface and forces every admin action through a personal,
  auditable account.
* **Why sudo stays available through `leonid`:** disabling *direct root
  SSH* is not meant to make Linux administration impossible — a root shell
  is still one `ssh leonid@server` + `sudo -i` away, gated by key + password.
* **Why password SSH is disabled:** keys are not brute-forceable;
  password-guessing noise on a public port 22 becomes irrelevant.
* **Why host-key verification stays on (everywhere, including CI):**
  it is the only thing authenticating the *server* to the client. With
  `StrictHostKeyChecking=no`, a network-position attacker can impersonate
  the server and capture whatever the pipeline does.
* **Why app port 8000 is not public:** the app serves plain HTTP with no
  TLS and no hardening; only Caddy (which adds HTTPS) may reach it, over the
  private compose network. There is no 8000 firewall rule and no compose
  `ports:` entry for the app — denied twice.
* **Why port 22 is open to the Internet (tradeoff):** GitHub-hosted Actions
  runners SSH in to deploy and have no static source IPs, so the baseline
  cannot pin port 22 to a home IP. Compensating controls: key-only auth, no
  root, no passwords, restricted deploy key, exact sudo. Possible later
  improvements — a VPN/bastion, a deployment relay, or a self-hosted runner
  with a static IP — are deliberately **not** part of this repo today.
* **Why Terraform state and private keys are never committed:** state files
  record everything Terraform knows (IPs, IDs, sometimes secrets) in plain
  text; private keys are credentials. `.gitignore` enforces both, and there
  is no remote state backend because a single-user learning repo doesn't
  need one — the local `terraform.tfstate` is sensitive, keep it that way.
* **No Ansible Vault, on purpose:** nothing secret needs to live in this
  repository (public keys are not secrets; the one sensitive input — the
  admin password hash — is passed from a gitignored local file).

## GitHub configuration (MANUAL external settings)

All of this lives in the **application** repository
(`leonid-98/budget-app`) → Settings. None of it can be automated from here.

**Secret** (Settings → Secrets and variables → Actions → Secrets):

| Name | Value |
|---|---|
| `DEPLOY_SSH_KEY` | contents of the **private** key `~/.ssh/github_actions_deploy` |

The private key exists in exactly two places: the machine where it was
generated (deletable afterwards) and GitHub's secret store. Never in git.

**Variables** (same page → Variables):

| Name | Value |
|---|---|
| `DEPLOY_HOST` | the Droplet IP (currently `46.101.99.191`) — `terraform output -raw droplet_ipv4` |
| `DEPLOY_USER` | `deploy` |
| `DEPLOY_KNOWN_HOSTS` | one full OpenSSH known_hosts line, see below |

**`DEPLOY_KNOWN_HOSTS`** must contain host, key type and host public key:

```
46.101.99.191 ssh-ed25519 AAAAC3NzaC1...rest-of-the-server-host-key
```

Obtain it from a session you *already trust* (an established `leonid` SSH
session, or the DigitalOcean web console — not a fresh network connection):

```sh
cat /etc/ssh/ssh_host_ed25519_key.pub
# prepend the DEPLOY_HOST value to that line (must match what ssh connects to)
```

**The trust triangle, spelled out:**

* `DEPLOY_SSH_KEY` (private, in GitHub) authenticates **GitHub Actions to
  the server**.
* `/home/deploy/.ssh/authorized_keys` (public, restricted, via Ansible)
  lets **the server authenticate that client**.
* `DEPLOY_KNOWN_HOSTS` lets **GitHub Actions authenticate the server** —
  without it the pipeline would either fail or be tempted into
  `StrictHostKeyChecking=no`, which this setup forbids.

**Not GitHub "Deploy Keys":** GitHub's Deploy Keys feature grants a machine
access *to a GitHub repository*. Our direction is the opposite — GitHub
Actions SSH-ing *to the production server* — so the private key belongs in
an Actions **secret**, not in the Deploy Keys page.

## Application CI/CD contract (documented, not implemented here)

The actual workflow lives in `leonid-98/budget-app`. What this
infrastructure expects of it:

* **Normal CI:** every push / pull request → tests only.
* **Release** (push of any git tag, or `workflow_dispatch`):
  `test → build → deploy`, where
  * build pushes to `ghcr.io/leonid-98/budget-app`, authenticated with the
    workflow's own `GITHUB_TOKEN`;
  * the image tag is `IMAGE_TAG=$GITHUB_REF_NAME` for tag pushes (e.g.
    `git tag v0.1.0` → `ghcr.io/leonid-98/budget-app:v0.1.0`) and
    `IMAGE_TAG=sha-$GITHUB_SHA` for manual dispatches — **never `latest`**;
  * deploy SSHes as `deploy@$DEPLOY_HOST` (key from `DEPLOY_SSH_KEY`,
    server verified against `DEPLOY_KNOWN_HOSTS`), writes
    `IMAGE_TAG=<exact tag>` to `/srv/budget-app/release.env`, then runs
    exactly:
    ```sh
    sudo docker compose --env-file /srv/budget-app/release.env -f /srv/budget-app/compose.yaml pull
    sudo docker compose --env-file /srv/budget-app/release.env -f /srv/budget-app/compose.yaml up -d --remove-orphans
    ```
    These must match the sudoers policy **byte for byte** — any deviation is
    denied by design.

After provisioning with this repo (which installs the `restrict` option on
the deploy key), **run one release and confirm the workflow still succeeds**
— `restrict` is the desired target state, and this verifies it doesn't
break the pipeline.

## GHCR (image registry) assumptions

The Droplet pulls `ghcr.io/leonid-98/budget-app:<exact-tag>` **anonymously**
— the current model assumes the GHCR package is public. If the package is
(or becomes) private, pulls from the server will fail; that would require a
deliberate registry-authentication design (scoped read token, stored
root-only on the host). Do not improvise one by putting tokens into
compose files, `release.env`, or git.

## Post-bootstrap verification checklist

Network (from your machine):

```sh
curl -I http://leonid98.eu       # 3xx redirect to https://
curl -I https://leonid98.eu      # HTTP/2 200 (or app's success response)
curl -I https://www.leonid98.eu  # same
nc -vz -w3 leonid98.eu 8000      # must FAIL / time out
```

SSH and sudo:

```sh
ssh leonid@leonid98.eu                  # succeeds (key)
sudo whoami                             # password prompt → root
ssh root@leonid98.eu                    # Permission denied
ssh -o PubkeyAuthentication=no leonid@leonid98.eu   # denied, NO password prompt
sudo sshd -T | grep -Ei 'permitrootlogin|passwordauthentication|allowusers'
# → permitrootlogin no / passwordauthentication no / allowusers leonid deploy
```

Deploy privileges (as `deploy` — e.g. `sudo -iu deploy` from leonid):

```sh
sudo -n docker compose --env-file /srv/budget-app/release.env -f /srv/budget-app/compose.yaml pull   # allowed
sudo -n docker ps                                                                                    # DENIED
id deploy    # groups contain NO docker, NO sudo
```

Docker/app (after the first release):

```sh
sudo docker compose --env-file /srv/budget-app/release.env -f /srv/budget-app/compose.yaml ps
# → app + caddy running
```

DNS:

```sh
dig +short NS leonid98.eu     # ns1..ns3.digitalocean.com
dig +short leonid98.eu        # Droplet IP
dig +short www.leonid98.eu    # leonid98.eu. → Droplet IP
```

GitHub: one release workflow run end-to-end green (this also proves the
`restrict`-ed deploy key works).

## Automatic security updates — NOT yet verified

Ubuntu usually ships `unattended-upgrades` enabled by default, but this was
**not confirmed on the current server and is deliberately not configured by
this repository** (it would be an untracked scope expansion, not a
reproduction of known state). Verify manually after bootstrap:

```sh
systemctl status apt-daily.timer
systemctl status apt-daily-upgrade.timer
systemctl list-timers | grep apt
apt-config dump APT::Periodic::Unattended-Upgrade   # "1" = enabled
```

If it turns out to be disabled, decide explicitly whether to enable it —
and if you automate that later, label it as an addition, not an import.

## Reproducibility is not backup

Terraform + Ansible can rebuild the *configuration* of this server from
nothing. They **cannot** recover data the application accumulates:
databases, uploads, user state. Today the app stores nothing critical; the
moment that changes, backups need their own design (snapshots, dumps,
off-site copies). Related: the `caddy_data` volume holds TLS/ACME state —
a rebuilt server simply re-issues certificates, so it needs no backup, just
awareness (rate limits) — and full byte-for-byte reproducibility would also
require pinning `caddy:2` to an exact version/digest (`caddy_image` in
`ansible/group_vars/all.yml`), which is intentionally not done today to
match the existing deployment.

## Things that must never be committed

DigitalOcean API tokens · private SSH keys (`id_ed25519`,
`github_actions_deploy`) · GitHub credentials/GHCR tokens · Terraform state
(`*.tfstate*` — contains sensitive infrastructure data) ·
`terraform.tfvars` · `ansible/inventory.ini` · `ansible/secrets.local.yml`
(password hash) · passwords of any kind. `.gitignore` covers all of these;
public SSH keys are fine to commit or paste.
