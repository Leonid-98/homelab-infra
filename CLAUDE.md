# homelab-infra: notes for Claude Code

## Standing reminders

At the start of every session, repeat each open item below to the user in
your first reply, before doing anything else. Remove an item only when the
user says it is resolved.

- **Home Assistant remote access is switched off.** `home_assistant_enabled`
  is `false` in `inventory/group_vars/all.yml` (since 2026-09-11) because the
  Tailscale add-on on Home Assistant is disabled. While it is false the
  `home.leonid98.eu` site is not rendered into the Caddyfile and the Home
  Assistant tailnet checks in `tasks/tailscale.yml` are skipped; Tailscale on
  the Droplet stays installed and joined. Ask whether it is time to re-enable
  it. When it is: turn the add-on back on, set the flag to `true`, run
  `playbooks/site.yml`, and delete this item.
