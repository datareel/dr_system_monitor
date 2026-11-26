# Maintain a DRSM site

For admins (and their AI assistants) who run DRSM for an organization.
Change configuration files, not the installed code. Everything below
is plain text; check a change with `drsm_run.sh -l` and test with
`drsm_run.sh -n -H <host> -v` (`-n` sends no alerts).
Read the "Before you use AI assistance" part and sections 0 and 1
of `AGENTS.md` first: the agent shows each step and the person runs
it or approves it.

## Find the install

```
$ echo "${DRSM_CONFIG:-$HOME/.drsm.sh}"     # the config every script reads
$ grep -E 'DRSMHOME|WWWdir|REPORTdir|CONFIGdir' "${DRSM_CONFIG:-$HOME/.drsm.sh}"
$ crontab -l | grep drsm                     # what runs and as whom
```

When a site runs two DRSM installs in one account (a new release
beside an older one), each new-DRSM cron line sets `DRSM_CONFIG`. Use
the same prefix when you run a script by hand.

## Hosts

- Three ways to check a host: Linux clientless (`COLLECTOR=ssh`, or
  `local`), Linux agent (`COLLECTOR=lra`, the DataReel Reporting Agent
  for Linux pushes reports), and Windows, agent only (`COLLECTOR=wra`;
  DRSM never connects to a Windows host). See PLUGINS.md "Clientless
  and agent monitoring".
- One file per host: `$DRSMHOME/etc/hosts/<host>.conf` with `HOST`,
  `DESCRIPTION`, `IMPACT`, `GROUP` (`production`/`ops`, `dev`, `qa` or
  your own, such as `windows`), `PLATFORM`, `COLLECTOR` (`ssh`,
  `local`, `wra`, `lra`, `none`), `PROBES`, `PLUGINS`, `ENABLED=no` to pause.
- Shared values go in `etc/hosts/_defaults.conf`; a host file lists only
  what differs.
- Plugin settings: `<category>_<name>_<SETTING>=value`, for example
  `storage_disk_WARN=85`, `storage_disk_SKIP="/mnt/scratch"`,
  `core_cpu_TIMEOUT=60`. The defaults and every setting are in
  `plugins/<category>/<name>/plugin.conf`.
- Linux hosts over SSH need the monitor account's key in the host's
  `authorized_keys`. The collector copies a small bundle to
  `~/drsm_agent` on the host.
- Windows hosts: `utils/wra_hosts.sh` (dry run, then `--apply`) makes a
  host file per agent report. Use `-g` for the group and `-p` for the
  plugins; leave out `windows/resources` for agents older than 3.3.
- Linux hosts DRSM cannot reach over SSH run the DataReel Reporting
  Agent for Linux: `utils/lra_hosts.sh` (dry run, then `--apply`)
  makes a host file per agent report with `COLLECTOR=lra` and the
  `linux/*` plugins. Set `LRA_REPORTS_DIR` in `_defaults.conf`. Keep
  `PLUGINS` in those host files, or the core plugins from
  `_defaults.conf` would check the monitor host.
- Remove a host and its reports: `utils/drsm_remove_host.sh <host>`
  (dry run), then `--apply`.
- From an old `systems.dat` setup: `utils/migrate_systems_dat.sh`.
- Sites that keep Linux hosts in Ansible: set `ANSIBLE_INVENTORY` and
  `ANSIBLE_TIERS` in the config. Then add or move a Linux host in the
  Ansible inventory, not with a host file; a host file only adds
  settings. With Ansible Automation Platform (formerly Tower) or AWX
  set `ANSIBLE_AAP_URL`, `ANSIBLE_AAP_INVENTORY` and
  `ANSIBLE_AAP_TOKEN_FILE` instead.
  `utils/drsm_ansible_hosts.sh` and `drsm_run.sh -l` show the result.

## Sites, tiers and links

- `etc/sites/<org>.org` (NAME, CONTACT, LINK) and
  `etc/sites/<org>/<site>.site` (NAME, LOCATION, TZ, ALERT_EMAIL,
  ALERT_EMAIL_<TIER>, STALE_MINUTES, OFFLINE_HOURS, POWEREDOFF_WARN_DAYS,
  POWEREDOFF_ERROR_DAYS, COLLECTOR_ID, LINK, and host defaults). A host joins a site with `SITE=<org>/<site>`.
- A single-site install uses `etc/sites/default/default.site` for its
  name and links.
- Links: `LINK="Menu/Submenu/Name|https://url|tier"`. Each `/` makes a
  submenu, http and https only, tier optional. They show in the Site
  links menu after the next run.

## Host status

- `STATUS=` in a host file: `active` (default), `standby` (checks, no
  alerts), `poweredoff` (tried every run, no alerts, warning at 14 and
  error at 30 days off on the dashboard) or `decommissioned` (not run,
  history kept). Each change is a line in
  `systems/<host>/status.log`, never purged.
- Set it with `utils/drsm_host_status.sh [--note "text"] <host>
  <status>` (dry run), then with `--apply`; it backs up the host file
  to `etc/hosts/removed/`. `utils/drsm_host_status.sh <host>` shows
  the status and since when. A decommissioned name used again:
  `--reuse <host> active` (same history), `--reuse --from
  org/site/host` (history from another site) or `--fresh <host>
  active` (old folder moved to `systems/.decommissioned/`).
- To stop monitoring a host but keep its history, decommission it
  rather than `drsm_remove_host.sh`.
- `OFFLINE_HOURS` (default 4) in `~/.drsm.sh`, a site file or a host
  file: hours with no report before a host is Offline on the
  dashboard.
- Active Windows and Linux agent hosts alert (ERROR, not reporting)
  when their agent report is older than `OFFLINE_HOURS`. Give a laptop
  or VM that is off overnight a larger `OFFLINE_HOURS` in its host
  file (such as `OFFLINE_HOURS=72`), or `STATUS=poweredoff`.
- `utils/drsm_preflight.sh` lists hosts by status and warns for hosts
  powered off for 30 days or more.

## Status messages

`utils/drsm_message.sh --apply add <info|warning|critical> "<text>"
[--link URL] [--until "YYYY-MM-DD HH:MM"] [--pin]` posts a notice that
scrolls across the top of every page; `list`, `remove <n>` and `clean`
manage them (file `$CONFIGdir/messages.conf`).

## Alerts

- Addresses: `$ALERTdir/alert.email.list` (`EMAILlist`), or
  `ALERT_EMAIL` / `ALERT_EMAIL_<TIER>` in a site file.
- Text alerts: `$ALERTdir/alert.push.conf` (`PUSH_PROVIDERS`, see
  `etc/alert.push.conf_example`). It holds API tokens: the person fills
  it in and sets mode 600; the agent never reads or prints it. Test
  with `bin/test_alert.sh push`.
- Alert hours (in `alert.push.conf` or a site file, not secret):
  `PUSH_DEV_HOURS` / `PUSH_QA_HOURS` (when DEV and QA errors push,
  unset: never) and `EMAIL_DEV_HOURS` / `EMAIL_QA_HOURS` /
  `EMAIL_PROD_HOURS` (when alerts email, unset: any time), such as
  `"8x5"`, `"24x7"` or `"Mon-Fri 08:00-17:00"`, in the site's `TZ`.
  A held email is logged as `alert held outside email hours` and the
  first run inside the hours emails. `utils/drsm_preflight.sh` checks them.
- `drsm_run.sh` alerts on ERROR; `-n` turns alerts off for a run (use
  it in cron for groups that should only show on the dashboard).

## Dashboard settings

In `$CONFIGdir/drsm.php` (see `change-the-dashboard.md`): `$SITEtitle`,
`$SITElogo`, `$REFRESHseconds`, `$STALEminutes`, `$NAVextra` (own menu
items), `$EXTreports` (reports from your own scripts), `$AUTH...`
(login). Colors in `$WWWdir/site/custom.css`.

## Why is a host red?

1. Open the host page (Hosts, then the host). Each plugin section shows
   its own lines; the first ERROR line is the cause.
2. "Waiting for the first report": the host has a host file but no run has written
   its report yet, or the group's cron line is missing.
3. "Not reporting" / Stale: the report is older than `$STALEminutes`
   (or the site's `STALE_MINUTES`). Check cron and the run log in
   `$LOGdir/drsm_run*.log`.
   Offline: the last run found it down (ping, SSH, an old agent
   report) or the report is older than `OFFLINE_HOURS` (default 4).
   A Standby or Powered off badge means it never alerts (see Host
   status).
4. Run it by hand: `drsm_run.sh -n -H <host> -v`.
5. A plugin is UNKNOWN when a command in its `REQUIRES` is missing on
   the host.

## Upgrade

See `upgrade.md`: read-only check with `utils/drsm_preflight.sh
--source=<new source>`, back up, `utils/install.sh <new source>`,
compare `drsm.php_install_new` with `drsm.php`, then `drsm_run.sh -l`
and one run with `-n`. Problems: `support.md`.
