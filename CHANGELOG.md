# Changelog

All notable changes to the DataReel System Monitor (DRSM) are listed here.

## Unreleased

### Planned

From the NHC dashboard port (their versions are in the NHC package,
DEVIATIONS.md D1, D3, D4, D6, D10, D14):

- Configured service group tiles for the Meters layout (groups such
  as phones or offsite backups fed by report files cut into items:
  blocks, lines, one item per file).
- Hosts page with sections by tier and platform (Linux PROD/DEV/QA,
  Windows laptops and other Windows, network, consoles).
- Report viewer: script report files and folders shown inside the
  dashboard layout, with a plain file link.
- Overview paging or lazy host cards for sites with hundreds of hosts.

## 1.36 - not released yet

### Added

- Host status. `STATUS=` in a host file, for every tier: `active` (the
  default), `standby`, `poweredoff` or `decommissioned`. The runner
  writes `STATUS:` and `STATUS_SINCE:` header lines and logs each
  change in `systems/<host>/status.log` (never purged, copied by
  `drsm_web_sync.sh`); it never changes host files. See PLUGINS.md
  "Host status".
  - Standby hosts run every check and keep their reports and metrics
    history but never alert, offline included. The report adds
    `INFO - <host> is in standby for 3d 4h: <note>` and the `-e` status
    report lists them. The dashboard shows their real colours with a
    "Standby 3d 4h" badge, outside the Error and Warning totals, with
    a Standby count.
  - Powered off hosts are tried every run. On: full checks, metrics
    history, `INFO - <host> is back on, powered off mode` and a
    "Powered off mode" badge. Off: no plugins, a short report each run
    with the days off; `POWEREDOFF_WARN_DAYS` (14) is a warning and
    `POWEREDOFF_ERROR_DAYS` (30) an error, "not patched", on the
    dashboard only. Never alerts (`POWEREDOFF_ALERTS=yes` alerts while
    it is on). A Powered off count.
  - Decommissioned hosts are not run. `bin/purge.sh` keeps their
    folders and `systems/.decommissioned/`. The dashboard hides them
    unless "Show decommissioned" is on (`decom=1`, kept in the
    `drsm_decom` cookie); their host and trends pages open with a
    "Decommissioned on <date>: <note>" banner, and an agent host that
    reports again after it was decommissioned says so.
- Offline hosts: a new dashboard state, Offline, ranked with Error,
  when the last run found the host down (ping, the collector cannot
  connect, an old agent report) or its report is older than
  `OFFLINE_HOURS` (default 4; `~/.drsm.sh`, site file, host file,
  `$OFFLINEhours` in `drsm.php`). Stale stays for reports between
  `STALE_MINUTES` and `OFFLINE_HOURS`. Alerts for active hosts are
  unchanged.
- Agent hosts (`wra`, `lra`) whose agent report is missing or older
  than `OFFLINE_HOURS`: the runner skips the `windows/*` or `linux/*`
  plugins (no checks on old data) and writes
  `ERROR - <host> is not reporting, agent report missing for 4h 10m`
  with the agent report age metric. **Active agent hosts now alert
  after `OFFLINE_HOURS` (4 hours)**, where before an old agent report
  warned at 48 hours and alerted at 15 days. Give a laptop or VM that
  is off overnight a larger `OFFLINE_HOURS` in its host file, or
  `STATUS=poweredoff`; `OFFLINE_HOURS=0` turns the check off. A host
  that never sent a report is still left to the checkin plugin.
- `utils/drsm_host_status.sh`: shows or sets a host's status (dry run
  unless `--apply`, backs up the host file to `etc/hosts/removed/`),
  `--note`, `--reuse` (a decommissioned name used again, same history),
  `--reuse --from org/site/host` (history from another site) and
  `--fresh` (old folder moved to `systems/.decommissioned/`).
- The trends page draws labelled dashed lines where a host was
  decommissioned or reused and does not join the line across them.
- `utils/drsm_preflight.sh` lists hosts by status and warns for hosts
  powered off for `POWEREDOFF_ERROR_DAYS` or more.
  `utils/drsm_remove_host.sh` points to decommissioning when the
  history should be kept.
- `site.json` has `offline_hours`, a `status` per host and offline,
  standby and powered off counts; `host_status.php` adds `status`,
  `offline`, `status_since` and `power`.
- `lib/drsm_status.sh`, `tests/host_status_test.sh`.
- Meters layout for the Organizations page, the default like the
  Overview and the Heat map, with the same Meters | Cards switch and
  cookie: an overall ring per organization in its heading (percent of
  its hosts and group checks that are OK, with a slice per state), and
  one meter tile per site (Check status), opening the site's list.
  Resource use shows a CPU, memory, disk and load meter per site, each
  at the site's busiest host for that resource and naming it; the tile
  lists the site's hosts, busiest first. The tier filter, the totals
  row and the Cards layout (the site cards) are unchanged.
- Push alerts replace the carriers' email to text (SMS) gateways. The
  new `lib/drsm_notify.sh` sends the alerts that used to be texts
  (errors on production hosts, same 4 hour throttle) to the
  `PUSH_PROVIDERS`: `pushover`, `ntfy`, `gotify`, `webhook` (Slack
  style JSON) and `smsgateway` (the old `TEXTlist` email).
- Settings and tokens are in `$ALERTdir/alert.push.conf`, mode 600,
  read as KEY=value lines and never sourced. See
  `etc/alert.push.conf_example`.
- Tokens and webhook URLs go to curl in a private config file, never
  on the command line, and are never printed.
- With no `PUSH_PROVIDERS`, a `TEXTlist` is still mailed as before.
- DEV and QA push hours: `PUSH_DEV_HOURS` and `PUSH_QA_HOURS` in
  `alert.push.conf` (or a site file), for example
  `"Mon-Fri 08:00-17:00"`, push DEV and QA host errors inside those
  hours, in the site's time zone, with their own 4 hour throttle so an
  error found before the hours pushes when they start. Unset, DEV and
  QA errors send email only, as before.
- Email hours: `EMAIL_DEV_HOURS` and `EMAIL_QA_HOURS` (and
  `EMAIL_PROD_HOURS`) in `alert.push.conf` or a site file, such as
  `"8x5"`, hold that tier's alert emails to those hours, with the push
  hours syntax and time zone. A held alert is logged and leaves the 4
  hour email throttle alone, so the first run inside the hours emails.
  Production errors still push at any time. Unset, email goes out at
  any time as before. `drsm_preflight.sh` checks them.
- `bin/test_alert.sh` takes `all` (the default), `email` or `push`.
- `utils/drsm_preflight.sh` names the push providers (not the keys)
  and warns when `alert.push.conf` can be read by other users or curl
  is missing.
- `tests/notify_test.sh`.

### Fixed

- `bin/purge.sh` keeps the alert throttle files (`email_alert*.timefile`,
  `.initfile`, `push_alert*.timefile`) in `VARdir` for a day. They were
  deleted with the other var files after `TEMPfile_age` (60 minutes),
  so an error that stayed emailed and pushed about every 2 hours, not
  every 4.

## 1.35 - 2026-11-20

### Added

- Meters layout, now the default for the Overview and the Heat map,
  from the NHC status tiles: one tile per group of reports (sites,
  host platforms, group checks, clusters, script reports, check
  categories) with a round meter of the percent OK and a ring slice
  per state, opening the list of its reports; host cards with round
  CPU, memory, disk and load meters; a heat map mosaic of every check
  grouped by check type, host or site, with a meter per group, that
  grows to fill a wall screen. The older layout stays as Cards. A
  Meters / Cards switch on both pages, kept per viewer in the
  drsm_layout cookie. With more than one site shown, the Overview
  shows one tile per site to drill down from, and the Heat map opens
  by site, each site's meter opening its own heat map; a Sites / Sites
  and hosts switch (drsm_view cookie) keeps the full view for small
  setups, and the heat map grouping is kept per viewer. New settings
  $PAGElayout, $METERtiles, $METERlabels, $METERsitesOnly and
  $METERsolidRed (www/php/drsm_meters.php).

### Fixed

- Windows and Linux agent hosts (wra and lra collectors) showed as
  reporting while their agent was off or offline: drsm_run.sh writes a
  new report every run from the agent's last report, so the dashboard
  saw a fresh report. A host now counts as not reporting when its
  agent's own report (the windows/checkin or linux/checkin report age)
  is older than the stale time ($STALEminutes or the site's
  STALE_MINUTES), with "No agent report for over ..." on the host.

## 1.34 - 2026-11-19

### Security

- New SECURITY.md: supported versions (1.34, 1.33), how to report a
  vulnerability privately through the DataReel contact page, and the
  security model in short (monitor host, SSH options, agents connect
  out, pages read files only, no path from a request, h() escaping, the
  login settings, hook uploads untrusted and sandboxed, dry run
  scripts). Linked from AGENTS.md, llms.txt, llms-full.txt,
  docs/ai/README.md, docs/ai/support.md, README.txt and docs/index.html;
  new Security section in docs/admin.html.

### AI-assisted guides

- AGENTS.md, GEMINI.md, CLAUDE.md, .github/copilot-instructions.md,
  llms.txt and docs/ai now follow the DataReel AI-assisted guide
  (https://datareel.com/drcm/ai_assisted_guide.php) and the AI-assisted
  use parts of the datareel.com terms, privacy, about and contact pages:
  written management approval and approved enterprise AI models
  first, no endorsement of any AI tool, the entire risk with the user,
  human in the loop (advisory mode by default, one approved command at
  a time, no auto-approve modes, no unattended runs), rules for agents,
  a support summary and a report back at the end of every task.
  GEMINI.md and CLAUDE.md import AGENTS.md.
- New task guides in docs/ai: new-install.md, upgrade.md,
  build-and-release.md, fork-and-contribute.md and support.md, in
  llms.txt, llms-full.txt and docs/ai/README.md. maintain-a-site.md
  points to upgrade.md.
- New utils/drsm_preflight.sh: a read-only check of a monitor host for
  new installs, upgrades (--source=DIR compares a new release with the
  install) and support. It writes nothing, contacts no host and prints
  counts, not host names or alert addresses. tests/preflight_test.sh.
- README.txt "Support and Bug Tracking": contact page topics, reply
  time, privacy, the pre-flight output, AI-assisted support.
- docs/ai-assistants.html: the AI usage policy, human in the loop and
  the new guides.
- docs/index.html, install.html, admin.html: an "AI-assisted use" note
  with the policy and a link to ai-assistants.html; index lists every
  guide; install and upgrade steps check the SHA-256 checksum and run
  the pre-flight check; admin.html has a Support section (contact page,
  reply time, what to attach). plugins.html links the plugin and fork
  guides.
- drsm_preflight.sh also reads /etc/cron.d (and says when the DRSM
  lines there are all commented out) and the organization and site
  report folders under REPORTdir/orgs.

### Fixed

- network/http, https and ftp probes: a server that answered but made
  curl retry failed with "curl exit code 23" (the retry cannot
  truncate -o /dev/null). The body now goes to stdout. New helper
  drsm_web_answers in lib/drsm_plugin.sh.

### Changed

- linux/vulnerabilities: scans run by hand on the agent (Linux agent
  1.1.1, [scan] enabled=0, report line mode=manual) no longer warn as
  old after 3 days; new setting MANUAL_SCAN_MAX_AGE_DAYS (0 = never).
  A host with no scan yet says to run "sudo drra scan".
- Top bar with extra menu items (nav-wide): below 1800px the menu moves
  to its own row and keeps its names instead of showing icons only.
  NHC users on Windows, at 125 to 150% display scaling, did not see the
  icons as a menu.

### Added

- windows/vulnerabilities: the security updates a Windows host still
  needs (KB number, MSRC severity, CVEs) from the DataReel Reporting
  Agent for Windows 3.5 Windows Update scan (drra_svc.exe scan, by
  hand unless [scan] enabled=1). Prints the linux/vulnerabilities VULN
  lines plus VULN other for non-security updates, so Windows hosts
  show on the Vulnerabilities page, with Microsoft support and MSRC
  links. Unrated security updates count as UNRATED_SEVERITY
  (Important). Not in the default Windows plugin list. New
  tests/wra_vuln_test.sh, wra_kv in plugins/windows/wra_report.sh.
- Vulnerabilities page: says "agent hosts" instead of "Linux agent
  hosts", names the scan command for each OS, Windows Update source,
  Other updates table on a Windows host's page.

- cluster/drcm shows DRCM 1.43 standby: a node in Standby or Releasing
  is a warning with its own message (STANDBY_STATE, WARNING, INFO or
  ERROR), not Down; resources its peers run meanwhile say so;
  drcm_nodes_standby metric, standby periods in the keep alive
  timeline and standby events. The Clusters page, Overview and Heat
  map show "Standby" nodes.
- Report hooks for Linux agent hosts: the agent (1.0-beta2) runs the
  site checks in /etc/drra/report.d with each report and sends their
  output in a HOOKS section. A plugin with LRA_HOOK=<name> in its
  manifest shows that hook as its own check on COLLECTOR=lra hosts
  (lib/drsm_plugin.sh), new linux/hooks plugin shows every hook, and
  utils/lra_hook_bundle.sh writes a plugin as one hook file.
  cluster/drcm has LRA_HOOK=drcm, so the Clusters page, Overview and
  Heat map cluster status work when DRSM runs off site.
- Hook uploads (beta): reports from other sources, such as a scan run
  by hand, a custom application or a backup job, that the DataReel
  Reporting Agent sends to the report server's hook.php (drra submit).
  New uploads/<id> plugins (plugin.conf manifest with FORMAT, TITLE,
  DISPLAY, WARN_IF, CRIT_IF, MAX_AGE_HOURS, METRICS, and
  plugins/uploads/upload_probe.sh), host file keys UPLOADS (auto or a
  list), UPLOADS_DIR and UPLOAD_NAME, UPLOAD data lines, table, kv,
  text and html displays and site display plug-ins in the host page's
  Checks panel (www/php/drsm_uploads.php), upload_view.php (sandboxed
  viewer, $UPLOADSdir), example uploads openscap_manual and backup_job,
  tests/uploads_test.sh. Example uploads/defender_scan for the Windows
  agent (3.3-beta2).
- Docs: "Clientless and agent monitoring" in PLUGINS.md, plugins.html
  and the overview page: Linux hosts can be checked clientless over SSH
  or with the Linux agent, Windows hosts with the Windows agent only.
- Linux agent hosts (beta): Linux hosts that run the DataReel
  Reporting Agent for Linux (drra 1.0-beta1, RHEL 8, 9 and 10) push a
  report every 15 minutes over HTTPS, so DRSM can monitor hosts it
  cannot reach over SSH. The SSH plugins stay the clientless mode.
  New lra collector (COLLECTOR=lra, LRA_REPORTS_DIR, LRA_NAME),
  plugins linux/checkin, linux/resources (core and storage metric
  names, so trends work unchanged), linux/updates, linux/security and
  linux/vulnerabilities, utils/lra_hosts.sh (dry run unless --apply)
  and etc/hosts/linux_agent.conf_example. See PLUGINS.md "Linux agent
  hosts".
- Vulnerabilities page (vulnerabilities.php, drsm_vulns.php): the
  security advisories and CVEs from each Linux agent host's daily
  OpenSCAP OVAL (RHEL 8, 9), CSAF/VEX (RHEL 10) or dnf scan, fleet and
  host views, severity filter, CVEs with no fix yet, compliance
  results. The menu item shows once a host runs linux/vulnerabilities;
  an older $NAVextra entry for the page is dropped. scap_report.php
  serves the agent's OpenSCAP HTML reports with a sandbox
  Content-Security-Policy where $LRAreportsDir is set, only for hosts
  in the visitor's sites. "VULN kind|..." plugin lines are page data
  and are hidden on the host page. Hosts whose agent has the scan
  turned off (the agent default) are named in a notice on the page.
  Tests in tests/lra_test.sh.
- cluster/drcm plugin for DataReel Cluster Manager (DRCM) clusters, run
  on every node: drcm_server and tunnel units running, cm_stat nodes
  Down, failed over resources, one resource on two owners (split
  cluster), each peer's cluster link, and from the cluster log the
  isolated state, missed or stale keep alives, failover events and
  resource script errors. Read only; see PLUGINS.md "DRCM clusters".
- Clusters page (clusters.php, drsm_clusters.php): each DRCM cluster
  as a diagram of its nodes and keep alive links, the nodes and
  resources as each node sees them, a 24 hour keep alive timeline per
  link, missed keep alives over 7 to 90 days from the metrics history,
  the cluster log events and each node's CM status report. The menu
  item shows once a host runs cluster/drcm, and cluster nodes get a
  Cluster tag on their host cards. "DRCM kind|..." plugin lines are
  page data and are hidden on the host page.
- Cluster status on the Overview (a Clusters panel beside the group
  checks) and the Heat map (a row per cluster above the host map, in
  both views: nodes, keep alive links, drops in 24 hours,
  resources and CM status). drsm_cluster_summary() in
  drsm_clusters.php.
- network/http setting HTTPS_FALLBACK=yes: a host with port 80 closed
  that answers https://<host> passes, for web servers that now serve
  HTTPS only. Found at NHC, where the old DRSM 1.2 HTTP check never
  failed (it tested $? after another test) and hid closed ports.

## 1.33 - 2026-10-28

Release 1.33 is 1.32 with the Admin guide. It replaces every earlier
release download.

### Added

- Admin guide on the dashboard Help page (help.php?p=admin, a tab next
  to the Users guide): where things are, adding and removing hosts,
  thresholds, status messages, your own scripts, upgrades,
  troubleshooting and AI assistants, with links to the full docs.
  $DOCSurl sets where the docs links go, $HELPadmin = false hides the
  guide, and a site's own ${SITEincludes}/help_admin.php replaces it.

## 1.32 - 2026-10-28

Release 1.32 includes 1.32-beta1 and 1.32-beta2 (below) and these
changes, most of them from moving a production dashboard (about 130
Linux and 135 Windows hosts) to DRSM.

### Dashboard

#### Added

- The top bar has an Org links menu when the site picker shows All
  sites or a whole organization: the org links of each organization
  the user may see, by tier. The Site links menu for one site is
  unchanged.
- Reports from your own scripts: list text reports in a file named by
  `$EXTreports` and they show on a new page (extreports.php), in the
  top bar and in an Overview panel, with the ERROR, FAILED and WARNING
  rule of the older dashboard includes and an optional max age.
- `$METRICSskip`, for example `array("windows")`, names platforms or
  groups that send no resource metrics: their hosts get no gauges and
  are left off the trends page and the resource use heat map.
- Status messages: notices posted with `utils/drsm_message.sh` (info,
  warning, critical, optional link, end time and pin) scroll across the
  top of every page, in large type in wall display mode; `messages.php`
  lists them. Ended messages drop off by themselves.
- `$NAVhome` adds your own main page as the first menu item and the
  brand link; `$NAVurl` sends built in menu items to your own pages and
  `$NAVsub` replaces their submenus.
- `$SITEfooter` names the site in the footer, and the footer has a Help
  link to a new Users guide (php/help.php, replace it with
  `site/help_users.php`, or set `$SITEhelp` to your own page or '').
- `$SITElogo` puts a logo in the top bar and `$NAVextra` adds your own
  top bar menu items with optional submenus.
- A single-site install shows the Site links menu when
  `etc/sites/default/default.site` has LINK lines; drsm_run.sh writes
  them to `$REPORTdir/site.json`.

### Documentation

#### Added

- Day-to-day admin (docs/admin.html) and AI assistants
  (docs/ai-assistants.html: GitHub Copilot, Gemini and Claude setup,
  approved services, good requests) pages.

- Guides for AI coding assistants: `AGENTS.md`, with
  `.github/copilot-instructions.md`, `GEMINI.md` and `CLAUDE.md`
  pointing to it, `llms.txt`, `llms-full.txt`, and task guides in
  `docs/ai` (maintain a site, write a plugin, change the dashboard),
  linked from the docs Overview page. `docs/ai/make_llms.sh` rebuilds
  `llms-full.txt`; `tests/docs_test.sh` checks it is current.

### Scripts

#### Added

- Ansible inventory as the host list: with `ANSIBLE_INVENTORY` and
  `ANSIBLE_TIERS` in the config, `drsm_run.sh` checks the Linux hosts
  of an Ansible INI inventory in the tiers of their groups (nested
  `:children` and host ranges included). Host files only add settings
  for those hosts; other host files work as before (`lib/drsm_ansible.sh`).
  `ANSIBLE_EXCLUSIVE=yes` skips Linux host files of hosts not in the
  inventory, so a host removed from Ansible leaves monitoring.
- Ansible Automation Platform (formerly Ansible Tower) and AWX
  inventories: `ANSIBLE_AAP_URL`, `ANSIBLE_AAP_INVENTORY` (ID or name)
  and a token file (`ANSIBLE_TOWER_*` names also accepted). The
  inventory is fetched with curl and jq from `/api/controller/v2`
  (AAP 2.5 and later) or `/api/v2`, cached, and the last good copy is
  used when the platform is down. `utils/drsm_ansible_hosts.sh` lists the
  hosts and tiers from either source.

- `DRSM_CONFIG` names the config file in place of `~/.drsm.sh`, so a
  second DRSM install can run from the same account, for example a new
  release beside an older one other scripts still source.
  utils/install.sh keeps a config in `$DRSMHOME/etc/drsm.sh` that
  `DRSM_CONFIG` names.
- utils/migrate_systems_dat.sh reads `<host>_profile.sh` from the dat
  file's folder first, so an old install's files can be converted with
  a new install's config.
- utils/wra_hosts.sh `-p` sets the plugins of the new host files, for
  agents older than 3.3 that send no PERFORMANCE section.

### Fixed

- site.json no longer carries a 60 minute stale limit for sites whose
  site file sets none, which overrode the dashboard's `$STALEminutes`
  (hosts checked hourly showed as not reporting).
- Other script reports read the report time from `REPORT_ETIME:` lines
  as well as `ETIME:`.
- A host with a report folder but no report yet shows as Unknown,
  "Waiting for the first report", not as an error.
- The Windows host page names the agent from its report's first line,
  so other and older agents are not called DataReel Reporting Agent.
- utils/drsm_remove_host.sh `-f list` removes every host in a file.

## 1.32-beta2 - 2026-10-27

Second 1.32 beta: complete Windows host pages. Release 1.31 stays the
stable release until 1.32 is final.

### Windows hosts

#### Changed

- Windows host pages show the whole agent report: each check starts
  with a one line summary, and lists the IP addresses, user profiles,
  service tag, every installed program, the Windows Update history,
  hotfixes and all Defender events. Uptime under a day is shown in
  hours, and the plugins say DataReel Reporting Agent.
- `drsm_detail name value` (`DETAIL name=value` lines) puts host facts
  in the Details panel of the host page. The Windows plugins use it
  for the agent version, IP address, service tag, user profiles,
  hardware, drives, uptime, newest patch and Defender definitions.
- The memory, load and swap gauges fall back to the `mem_total_mb`,
  `cpu_count` and `swap_total_mb` metrics, so Windows hosts get a
  memory gauge.
- The Windows plugins work on DRSM 1.31 installs from the agent's
  `drsm/install.sh`, which has no `drsm_detail` helper.

## 1.32-beta1 - 2026-10-26

Beta release of 1.32: organizations and sites, tiers and site links,
trends, Windows hosts and the fixes below. Release 1.31 stays the
stable release until 1.32 is final.

### Organizations and sites

#### Added

- Organizations and sites: organization > site > group > host, for
  monitoring several customers or offices from one dashboard. Site
  files in `etc/sites` (`<org>.org`, `<org>/<site>.site`) with name,
  location, time zone, alert addresses, stale limit, collector ID and
  host defaults. Hosts join a site with `SITE=<org>/<site>`, or every
  host of a monitor host with `DRSM_SITE` in `~/.drsm.sh`. Two sites
  may have a host with the same name.
- `drsm_run.sh` runs each site in turn with its own lock, log, alert
  throttle and alert subject, or one site with `-s org/site`. `-H`
  takes `org/site/host`. Site reports go to `reports/orgs/<org>/<site>`
  with a `site.json`, plus `reports/orgs/<org>/org.json`. Plugins get
  `DRSM_ORG` and `DRSM_SITE`.
- Several monitor hosts per dashboard: `DRSM_COLLECTOR_ID` and the
  site's `COLLECTOR_ID` decide which monitor host runs a site.
- Organizations page (`www/php/orgs.php`): a card per site with its
  worst state, host counts, a heat map tile per host (check status or
  resource use), its monitor host, and a "Collector not reporting"
  banner when the monitor host stops. It leads the menu when there is
  more than one site.
- Site picker in the page header for all sites, one organization or
  one site. Hosts has Organization and Site columns, the heat map can
  group by site, the Overview lists the sites, and Trends groups the
  capacity table by site with site totals.
- `$AUTHscopes` and `$AUTHnetworkscopes` limit users and networks to
  organizations or sites, in every page and in `host_status.php`.
- `utils/drsm_migrate_sites.sh` moves hosts and reports into a site,
  `utils/drsm_remove_site.sh` removes a site, and
  `utils/drsm_add_collector.sh` prints an `rrsync` limited SSH key
  line for a site's monitor host. All are dry run or print only.
- `host_status.php` (from the DRCM takeover check work) takes
  `site=`, or `n=<org>/<site>/<host>`, and answers 409 for a host name
  found in two sites.
- The Web only demo (`make_web_demo.sh -s`) has two organizations with
  two sites each, one with a monitor host that stopped reporting.
- Tiers: `GROUP` values `dev`, `qa` and `ops`, shown as DEV, QA and
  OPS. `ops` is another name for `production`: ops hosts run with the
  production hosts and keep the production report names, and
  `drsm_run.sh -g ops` is the production run. `GROUP` may be set in a
  site file for every host of the site. The Organizations, Heat map and
  Hosts pages have a tier filter (`tier=`, remembered in the
  `drsm_tier` cookie), site cards count hosts by tier, and the heat map
  and host table show each host's tier. The Hosts page tier buttons
  replace its group list.
- `ALERT_EMAIL_<TIER>` in a site file (`ALERT_EMAIL_DEV`,
  `ALERT_EMAIL_QA`, `ALERT_EMAIL_OPS`) sends that tier's alerts to its
  own addresses, falling back to `ALERT_EMAIL`. QA alert subjects say
  "QA Systems".

- Site links: `LINK="Menu/Submenu/Name|https://url|tier"` lines in
  site and org files fill a Site links menu, in the top bar when the
  site picker shows one site and on each Organizations site card. Each
  `/` in the name makes a submenu, the optional tier shows the link
  only with that tier filter (or All), and org links appear for every
  site of the org. Only http and https URLs are kept, checked when
  `drsm_run.sh` writes them into `site.json` and again on the
  dashboard. Links open in a new tab with `rel="noopener noreferrer"`.
  The menus are `<details>` elements, so they open by click, tap or
  keyboard without the script; the script closes them on Escape or a
  click elsewhere.
- Organizations, Heat map and Connectivity in the main menu have
  submenus for their views. The main menu shows icons only below
  1440 pixels wide so the top bar fits with the site picker and the
  Site links menu. The Web only demo has example site and org links.

- Documentation: the HTML docs, README and PLUGINS.md cover
  organizations and sites, tiers, site links, the main menu submenus,
  several monitor hosts feeding one dashboard, scoped logins and per
  site and per tier alert addresses. The screenshots in `docs/images`
  were retaken from the new demo, with a new Site links image.

#### Changed

- `drsm_web_sync.sh` copies each site to `orgs/<org>/<site>` on the
  dashboard with its own `--delete`, so other monitor hosts' sites are
  kept. A reports folder with no sites is copied as before.
  `WEBSYNC_RRSYNC=1` for a dashboard that limits the key with rrsync.
- `drsm_remove_host.sh` takes `org/site/host`, `wra_hosts.sh` and
  `drsm_metrics_backfill.sh` take `-s org/site`.
- `purge.sh` keeps `site.json` and `org.json`.
- The Organizations menu item, the brand logo and the Overview
  "Organizations" link now always open every organization and site,
  and set the site picker back to "All sites". Before, a site picked in
  the picker kept the Organizations page filtered. A filtered
  Organizations page names its scope and has a "Show all
  organizations" link.

### Trends and capacity planning

#### Added

- Trends page (`www/php/trends.php`): capacity by host with what each
  host has and needs (oversized, right-sized, undersized), averages,
  95th percentiles and peaks, disk growth and time to 90% full,
  network traffic per 30 days, disk IOPS and throughput, and charts
  with a normal range learned per hour of the day. Values outside the
  range are flagged and listed. `$TRENDheadroom`, `$TRENDsigma` and
  `$TRENDshared` in `config/drsm.php`.
- AWS panel for EC2 hosts: instance type, EBS volumes, data transfer
  out, EBS I/O and public IPv4 beside the measured need, with a list
  of billed items DRSM cannot measure.
- Metrics history, `reports/systems/<host>/metrics_history.tsv`, one
  line per report written by `bin/drsm_run.sh` (`lib/drsm_history.sh`),
  kept `HISTORYdays` days (730). `bin/purge.sh` keeps it.
- `utils/drsm_metrics_backfill.sh` builds the history from archived
  and offline reports, dry run unless `--apply`.
- `storage/diskio` plugin (disk I/O counters) and `cloud/aws` plugin
  (EC2 instance metadata). Neither alerts.
- New metrics: `cpu_count` and `cpu_ticks_*` counters (`core/cpu`),
  `mem_total_mb` and `swap_total_mb` (`core/memory`), `disk_size_mb`
  and `disk_used_mb` (`storage/disk`).
- The Web only demo (`make_web_demo.sh -s`) has 30 days of sample
  history.

### Windows hosts

#### Added

- `windows/checkin`, `windows/defender`, `windows/patches` and
  `windows/apps` plugins for Windows hosts that run the Windows
  Reporting Agent. They read the report the agent sends to the monitor
  side, so DRSM never connects to the Windows host.
- `collectors/wra.sh` (`COLLECTOR=wra`, `PLATFORM=windows`), with the
  `WRA_REPORTS_DIR` and `WRA_NAME` host keys.
- `utils/wra_hosts.sh` creates host files from the agent reports
  directory, dry run unless `--apply`.
- `etc/hosts/windows.conf_example` and tests in
  `tests/drsm_run_test.sh`.
- `windows/resources` plugin: CPU, memory, commit charge, disk space
  per drive and network counters from agent 3.3 reports, with the
  Linux metric names so Windows hosts appear on the gauges and the
  trends page. The trends page times rates by the report's
  `sample_etime`, because the agent and `drsm_run.sh` run on their
  own schedules.

### Hosted dashboard

#### Added

- `utils/drsm_web_sync.sh` copies ${REPORTdir} to a Web only dashboard
  on another server (WEBSYNC_DEST in ~/.drsm.sh) with rsync over SSH.
  Dry run unless --apply, retries, one run at a time, never touches
  the remote pages, config or .htaccess files.
- www/php/host_status.php returns one host's last report time, age,
  state and stale flag as JSON (php/host_status.php?n=<host>), for
  scripts on other servers such as the DRCM takeover check
  (drsm_report_check.sh). Same login as the other pages, so the
  reading server goes in $AUTHnetworks.

### Removing hosts

- `utils/drsm_remove_host.sh` removes a host file (backed up to
  `etc/hosts/removed`), its `${REPORTdir}/systems/<host>` folder, and
  its old profile and `systems.dat` lines. Dry run unless `--apply`;
  `--remote` also deletes the DRSM files on the host.

### Fixes

- `network/nics` reads `/proc/net/dev` on hosts without
  `/sys/class/net`, such as HostGator jailed shells, where it used to
  report OK with no interfaces. It now warns when it finds none.
- The SSH collector tries the connection test 3 times, 10 seconds
  apart (`DRSM_SSH_TRIES`, `DRSM_SSH_WAIT`), and the docs show SSH
  connection sharing for hosts that throttle login bursts.
- The page footer shows the date and time the page was generated, in
  the viewer's time zone, instead of "just now".

## 1.31 - 2026-10-25

Release 1.31 includes the plugin framework, the Web interface redesign,
the HTML documentation and the dashboard login below.

### Dashboard login

Optional login for dashboard access from the internet. Written by
[Claude Code](https://claude.com/claude-code) at the request of the
project owner. Off by default, so existing sites and the public demo
are unchanged.

#### Added

- `$AUTHenable` in `config/drsm.php`: requests from the internal
  networks in `$AUTHnetworks` (CIDRs, IPv4 and IPv6) get open access,
  everyone else gets a login page in the dashboard style. Plain PHP,
  works on shared hosting.
- Bcrypt password hashes in `$AUTHusers`, made with
  `utils/drsm_password.php`.
- Secure sessions (HttpOnly, SameSite, Secure on HTTPS, new id at
  login, idle and absolute timeouts), CSRF tokens on the login and
  sign out forms, and failed login lockouts per address and per user.
  Logins need HTTPS unless `$AUTHhttps` is 0.
- `X-Forwarded-For` is ignored unless the connection comes from a
  proxy listed in `$AUTHproxies`.
- `www/php/archive.php` reads archived reports through PHP, so the
  login covers them. `make_web_demo.sh -a` builds a package with
  login on and the report folder blocked.

### HTML documentation

#### Added

- `docs/`, an HTML documentation set styled like the dashboard, with
  light and dark themes and no external fonts or scripts: overview,
  install, deployment setups (3 node production cluster, workstation
  with a dashboard on a PHP hosting account, the public live demo,
  cloud servers), Web dashboard, plugins, thresholds and alerts, MySQL
  and Postgres, and what's new. Screenshots are of the live demo.
- `tests/docs_test.sh`, run in CI, checks every local link, image and
  anchor in the docs.

#### Changed

- `utils/install.sh` installs the docs to `${DRSMHOME}/docs`.

### Web interface redesign

A new look for the Web interface. Written by
[Claude Code](https://claude.com/claude-code) at the request of the
project owner. The pages read the same report files as before, so
`system_report.sh`, `system_check.sh` and `drsm_run.sh` reports all
show.

#### Added

- Overview page for situational awareness: overall state banner, host
  counts, group connectivity and health checks, a "Needs attention"
  list of every current error and warning linked to its plugin, a host
  matrix, and a card per host with CPU, memory and disk bars and plugin
  states. Search and filter by state and host group.
- Heat map page: hosts against plugin checks colored by state, or
  against CPU, memory, disk, load per CPU and swap use.
- Host report page with resource gauges and a collapsible panel per
  plugin, problems first, with error and warning lines highlighted.
- Hosts table, sortable by any column. Connectivity page covers the
  connectivity and health reports for every host group.
- Light and dark themes, auto refresh with pause, wall display mode,
  relative report times, and stale host detection (`$STALEminutes`).
- Works on phones, tablets and desktops, under any URL path (for
  example `/drsm/dashboard`), with no fonts or scripts loaded from the
  internet.
- `www/php/drsm_lib.php`, shared report parsing and page layout.
  `site/custom.css` and `$SITEtitle` for site branding.
- `utils/make_web_demo.sh` builds a Web only copy of the dashboard for
  shared hosting such as HostGator, unpacked into any directory, with
  optional made up sample reports (`-s`) for a public live demo.
- `tests/www_test.sh` renders every page from real `drsm_run.sh`
  reports. CI lints and tests the pages with PHP 7.2 and 8.3.

#### Changed

- The Web pages need PHP 7.2 or higher.
- A custom `site/page_header.php` must print `drsm_head_assets()` to
  get the new styles, see README.txt.

### Plugin framework

Plugin framework, phase 1 of the plugin module design. Written by
[Claude Code](https://claude.com/claude-code) at the request of the
project owner. Nothing existing is removed: `system_check.sh`,
`system_report.sh` and the `bin/*_checks.sh` scripts work as before
while sites move over.

#### Added

- `bin/drsm_run.sh`, a plugin runner that replaces the per-host loops in
  `system_check.sh` and `system_report.sh`. It writes the same report
  files, so the Web pages and email/text alerts need no changes, plus a
  per-host `status.json` with each plugin's state. `-m probes` runs the
  connectivity checks only, `-g` picks a host group, `-H` one host, `-n`
  turns alerts off, `-l` lists what would run.
- Plugin contract: each check is `plugins/<category>/<name>/` with a
  `plugin.conf` manifest and a `check.sh` (runs on the host) or
  `probe.sh` (runs on the monitor host). Settings reach the script as
  `DRSM_<KEY>` environment variables instead of positional arguments.
  Exit codes follow the Nagios convention (0 OK, 1 WARNING, 2 ERROR,
  3 UNKNOWN). Output keeps the `INFO - / WARNING - / ERROR -` lines and
  adds optional `METRIC` lines. See PLUGINS.md.
- Plugins ported from the existing checks with the same messages and
  thresholds: `core/cpu`, `core/load`, `core/memory`, `core/users`,
  `storage/disk`, `storage/raid`, `network/nics`, and the probes
  `network/ping`, `network/http`, `network/https`, `network/ftp`.
- Collectors: `local` for the monitor host and `ssh-linux`, which copies
  only the plugins a host uses to `~/drsm_agent` (skipped when unchanged)
  and runs them all in one SSH session.
- The runner enforces each plugin's `TIMEOUT`, reports a plugin with a
  missing required command as UNKNOWN instead of failing, and reports a
  plugin that returns nothing as an ERROR.
- Host files in `etc/hosts/<host>.conf` replace `systems.dat` rows and
  generated `<host>_profile.sh` scripts. They are parsed, never sourced.
  `etc/hosts/_defaults.conf` holds shared settings. Until host files
  exist the runner reads `systems.dat` directly.
- `utils/migrate_systems_dat.sh` converts `systems.dat`,
  `dev_systems.dat` and the custom arguments in profile scripts into
  host files.
- `utils/new_plugin.sh` creates a plugin from a template. Site plugins
  go in `plugins/local/`, which updates never overwrite.
- `tests/drsm_run_test.sh`, run in CI, tests the runner, settings,
  timeouts, probes, groups and migration without SSH or root.

#### Changed

- `utils/install.sh` installs `lib`, `collectors`, `plugins` and
  PLUGINS.md, and creates `etc/hosts/_defaults.conf` once.

## 1.30 - 2026-10-23

This release is a full code review and modernization pass. The code was
reviewed and updated by [Claude Code](https://claude.com/claude-code), with
the changes made at the request of the project owner. The goal is to run
DRSM on current Linux distributions (RHEL/Rocky/Alma 8, 9, and 10, Fedora,
Debian 11+, Ubuntu 20.04+), PHP 7.2 through 8, and cloud servers.

### Fixed: monitoring did not work or reported wrong results

- `system_report.sh` had no `#!/bin/bash` line. Run from cron on Debian or
  Ubuntu it ran under `dash` and failed.
- `system_report.sh` never detected a failed SSH login, because the exit code
  of `SSHCheck | tee` was the exit code of `tee`.
- `system_report.sh` did not initialize `has_warning`, so the "no warnings or
  errors" message was never written.
- `system_report.sh` reused the previous run's results when a remote check
  failed. Stale output is now deleted before each run, and a check that
  returns nothing is reported as an ERROR.
- `HTTPCheck` always passed, even when the web server was down. The exit
  code it tested had already been overwritten. HTTP, HTTPS, and FTP checks
  now share one check that uses `curl` (RHEL 10 replaced `wget` with
  `wget2`). A server that answers with an error or redirect still counts as
  up, and an invalid HTTPS certificate counts as a failure.
- The web checks saved every downloaded page to disk. They no longer do.
- `cpu_checks.sh` reported the average CPU usage since boot, not the current
  usage. It now samples `/proc/stat` twice. On hosts with 10 or more CPUs the
  per-CPU lines (`cpu1`, `cpu10`, ...) also matched each other and broke the
  math. Hypervisor steal time is now reported, which matters on cloud VMs.
- `load_checks.sh` reported load warnings as errors, and used `bc`, which is
  not installed on many minimal and cloud images. It now reads
  `/proc/loadavg`. Default levels now scale with the CPU count (warning at 2x,
  error at 4x) instead of a fixed 35/50, which never fired on small VMs.
- `memory_checks.sh` now uses the kernel's `MemAvailable` value and no longer
  needs `bc`. The low memory error message printed the wrong number.
- `network_checks.sh` never re-read the counters after its retry wait, so
  the retry logic compared a value with itself. It now reads
  `/sys/class/net/*/statistics` over a 5 second sample and alerts on the
  increase. Interface names such as `eth0@if12` and `veth*`/`docker*`
  devices are handled.
- `disk_checks.sh` only checked file systems listed in `/etc/fstab` and only
  ext2/3/4 and xfs. It now checks every mounted local file system (including
  btrfs, the Fedora default) and also warns on inode usage. The RAID
  check's exit code was read after it had been overwritten.
- `user_checks.sh` matched user names as substrings (`bob` matched `bobby`),
  and the logged in user count was parsed from `w` output in a way that
  broke depending on the uptime format.
- `raid_checks.sh` reported predictive drive failures but exited 0. It now
  also checks Linux software RAID (`/proc/mdstat`) for degraded, inactive,
  failed, and rebuilding arrays.
- `read_cpu_temps.sh` and the CPU temperature check required
  `/etc/sysconfig/lm_sensors`, which only exists on RHEL. Temperatures are
  now parsed for Intel (`Core N`, `Package id N`) and AMD (`Tctl`, `Tdie`)
  sensors, and sensors without high/critical limits no longer cause errors.
- `process_lock.sh` matched PIDs as substrings of `ps` output. A stale lock
  could make it kill unrelated processes whose PID contained the same digits.
  It now checks the exact PID and kills only that process and its children.
  Lock files are no longer world writable.
- `text_email_alert.sh` hard coded `/bin/mail` and needed `bc`. It now finds
  `mail`, `mailx`, or `s-nail`, or uses `MAILcmd` from the config.
- `purge.sh` wrote the report purge log twice to the same file, so the first
  log was lost.
- The crontab examples said "every 30 minutes" but ran once an hour.
- `install.sh` did not install the `postgres` directory and only worked when
  run from the `utils` directory.
- `drsm_dev.sh` could pick the wrong group name for the current user.

### Fixed: web interface (PHP 8)

- `default_header.php` had a raw `<meta>` tag inside a PHP block. This was a
  parse error, so every page failed unless a custom site header was
  installed.
- `"${var}"` string interpolation, deprecated in PHP 8.2, was changed to
  `"{$var}"` in all PHP files.
- `reports.php` parsed the report time from a date string that contains
  colons, so every "last report" time showed as 1970. It now uses the
  `ETIME` epoch field. Descriptions that contain colons are no longer cut
  off.
- `readreport.php` and `checks.php` used `include()` to print report text.
  Reports contain remote command output, so any `<?php` in that output would
  run as code on the web server, and any HTML in it was rendered. Reports are
  now escaped and printed as text.
- `readreport.php` accepted `../` in the host name. It now only accepts a
  plain host name, and shows the site header and footer.
- `index.php`: `CheckServerStatus()` used config variables without
  `global`.

### Fixed: MySQL and Postgres utilities

- `collect_mysql_stats.php` used the `mysql_*` functions, which were removed
  in PHP 7. It now uses `mysqli`.
- MySQL passwords were passed on the command line, visible to every user in
  `ps`. The scripts now use a temporary private option file.
- Saved credential files broke on passwords containing quotes. Values are
  now quoted with `printf %q`.
- `mysql_backup.sh` now skips the `information_schema`,
  `performance_schema`, and `sys` schemas and uses `--single-transaction`
  for consistent InnoDB backups without locking. Routines and triggers are
  included.
- `mysql_defragment.sh` skipped the system schemas, no longer misreads
  table status columns that contain spaces, and no longer divides by zero
  on empty tables.
- `mysql_dbflush.sh` no longer fails on MySQL 8, which removed the query
  cache.
- The Postgres scripts now list databases with a SQL query instead of
  parsing `psql -l` output, and `postgres_backup.sh` now writes `pg_dump`
  and `gzip` errors to its log instead of losing them.

### Changed

- Shared SSH options in `SSH_OPTS`/`SCP_OPTS`: `BatchMode`, a 15 second
  connect timeout so a down host cannot hang a cron run, and
  `StrictHostKeyChecking=accept-new` instead of `no`, so a changed host key
  is refused.
- Health check scripts are copied to `REMOTEdir` on each host, by default
  `drsm/health_check_scripts` relative to the remote user's home directory.
  This works when the remote SSH user is different, as on cloud images
  (`ubuntu`, `ec2-user`). For a standard install this is the same directory
  as before.
- When `can_ping` is `no` and `can_ssh` is `yes`, `system_check.sh` tests
  connectivity with an SSH login, since most cloud providers block ping.
- Connection alert emails now include the IMPACT line for each failure.
- `systems.dat` is parsed without generating and sourcing a shell script,
  which also handles Windows line endings and spaces around commas.
- `install.sh` can run without the EULA prompt with `DRSM_ACCEPT_EULA=yes`.
- `pingscan.sh` uses `ip neigh` and `getent` instead of the deprecated
  `arp` and `host` commands.
- README updated for Debian/Ubuntu, `dnf`, ed25519 SSH keys (DSA keys are
  no longer supported by OpenSSH), cloud servers, protecting the web
  reports, and email-to-text gateways that carriers have shut down.
- Added a GitHub Actions lint workflow (bash syntax, ShellCheck errors, PHP
  syntax).

### Known issues not changed in this release

- `postgres_optimize.sh` runs `vacuumdb --full`, which takes exclusive table
  locks while it runs.
- `postgres_stats.sh` only lists databases; stat collection is still to do.
- Saved database credentials in `$DRSMHOME/.auth` are plain text files
  protected by file permissions (mode 600).
