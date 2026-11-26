#!/bin/bash
# ----------------------------------------------------------- 
# BASH Script
# Operating System(s): RHEL/CENTOS
# Run Level(s): 3, 5
# Shell: BASH shell
# Original Author(s): DataReel Software Development
# File Creation Date: 10/23/2026
# Date Last Modified: 11/26/2026
#
# Version control: 1.00
#
# Contributor(s):
# ----------------------------------------------------------- 
# ------------- Program Description and Details ------------- 
# ----------------------------------------------------------- 
# This file is part of the DataReel system monitor distribution.
#
# Datareel is free software: you can redistribute it and/or modify it
# under the terms of the GNU General Public License as published by the
# Free Software Foundation, either version 3 of the License, or (at your
# option) any later version. 
#
# Datareel software is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
# General Public License for more details.
# 
# You should have received a copy of the GNU General Public License
# along with the DataReel software distribution.  If not, see
# <http://www.gnu.org/licenses/>.
#
# Tests for bin/drsm_run.sh, the plugin framework, and the systems.dat
# migration. Runs without root, a Web server, or SSH: a fake ssh
# command runs the remote side in a temporary home directory.
#
# Usage: tests/drsm_run_test.sh
#
# ----------------------------------------------------------- 
TOPdir=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "${T}"' EXIT
failures=0

function pass() { echo "PASS - $*"; }
function fail() { echo "FAIL - $*"; failures=$((failures + 1)); }
function expect() {
    # $1 == description, $2 == file, $3 == fixed string that must be in it
    if grep -qF -- "${3}" "${2}"; then pass "${1}"; else fail "${1}: '${3}' not in ${2}"; fi
}

mkdir -p "${T}/home" "${T}/remote" "${T}/www/config" "${T}/hosts"
cat > "${T}/home/.drsm.sh" <<CONF
export SITEID="DRSMTEST"
export WWWdir=${T}/www
export REPORTdir=\${WWWdir}/reports
export CONFIGdir=\${WWWdir}/config
export DRSMHOME=${TOPdir}
export ALERTdir=${T}
export TEMPdir=${T}/tmp
export LOGdir=\${TEMPdir}/logs
export VARdir=\${TEMPdir}/var
export HOSTSdir=${T}/hosts
export SITESdir=${T}/sites
export SYSADMIN_USERNAME=\$(whoami)
CONF

# ssh stand in: skips the options and the host name, runs the command
# in the fake remote home
cat > "${T}/fakessh" <<FAKE
#!/bin/bash
while [ "\${1:0:1}" == "-" ]; do if [ "\${1}" == "-o" ]; then shift; fi; shift; done
shift
cd "${T}/remote" && HOME="${T}/remote" bash -c "\$*"
FAKE
chmod 755 "${T}/fakessh"
export DRSM_SSH="${T}/fakessh"

function run() { HOME="${T}/home" bash "${TOPdir}/bin/drsm_run.sh" "$@" > "${T}/run.log" 2>&1; }
R="${T}/www/reports"

echo "== systems.dat fallback"
cat > "${T}/www/config/systems.dat" <<'DAT'
# test hosts
datbox,Dat test box,Testing,no,yes,no,no,yes
DAT
run -n
rc=$?
expect "systems.dat host gets a report" "${R}/systems/datbox/datbox_report.txt" "HOSTNAME:datbox"
expect "default plugin set runs over ssh" "${R}/systems/datbox/datbox_report.txt" "=== core/memory ["
expect "plugins were copied to the remote home" "${T}/remote/drsm_agent/.bundle_md5" ""
expect "health report written" "${R}/system_health_report.txt" "Start of datbox"
if [ ${rc} -le 2 ]; then pass "exit code ${rc} is 0, 1 or 2"; else fail "exit code ${rc}"; fi

echo "== host files, settings, timeouts, missing plugins"
cat > "${T}/hosts/_defaults.conf" <<'HOSTS'
PLUGINS="core/load core/memory"
PROBES=""
HOSTS
cat > "${T}/hosts/box1.conf" <<'HOSTS'
HOST=box1
DESCRIPTION="Box one"   # comment after a quoted value
COLLECTOR=ssh
PLUGINS="core/load storage/disk core/nosuch"
core_load_CRIT=-1
storage_disk_WARN=0
HOSTS
cat > "${T}/hosts/box2.conf" <<'HOSTS'
HOST=box2
COLLECTOR=local
GROUP=dev
HOSTS
run -n
rc=$?
B1="${R}/systems/box1/box1_report.txt"
expect "host file description parsed" "${B1}" "DESCRIPTION:Box one"
expect "host setting overrides manifest" "${B1}" "=== core/load [ERROR]"
expect "disk warning from WARN=0" "${B1}" "=== storage/disk [WARNING]"
expect "missing plugin reported" "${B1}" "Plugin core/nosuch for box1 is not installed"
expect "status.json written" "${R}/systems/box1/status.json" '{"id":"core/load","state":"ERROR"'
expect "host status header" "${B1}" "STATUS:active"
expect "offline hours header" "${B1}" "OFFLINE_HOURS:4"
expect "host status in status.json" "${R}/systems/box1/status.json" '"status":"active"'
if [ ! -f "${R}/systems/box1/status.log" ]; then pass "active host writes no status.log"; else fail "active host wrote a status.log"; fi
expect "errors file has the load error" "${R}/system_health_report_errors.txt" "15 minute load average"
if [ ${rc} -eq 2 ]; then pass "errors exit 2"; else fail "errors exit ${rc}, expected 2"; fi
if [ ! -f "${R}/systems/box2/box2_report.txt" ]; then pass "dev host skipped in production run"; else fail "dev host ran in production"; fi

run -n -g dev
expect "dev group uses the local collector" "${R}/systems/box2/box2_report.txt" "=== core/memory [OK]"
expect "dev group report name" "${R}/system_health_report_dev.txt" "Start of box2"

echo "== DEV push hours"
# box2 errors, alerts on, fake mail and curl
printf 'HOST=box2\nCOLLECTOR=local\nGROUP=dev\nPLUGINS="core/load"\ncore_load_CRIT=-1\n' > "${T}/hosts/box2.conf"
mkdir -p "${T}/fake"
printf '#!/bin/bash\ncat > /dev/null\necho "$@" >> %s/fake/mail.log\n' "${T}" > "${T}/fake/mail"
printf '#!/bin/bash\necho "$@" >> %s/fake/curl.log\necho -n 200\n' "${T}" > "${T}/fake/curl"
chmod 755 "${T}/fake/mail" "${T}/fake/curl"
printf 'PUSH_PROVIDERS=pushover\nPUSHOVER_TOKEN=t\nPUSHOVER_USER=u\nPUSH_DEV_HOURS="never"\n' > "${T}/alert.push.conf"
chmod 600 "${T}/alert.push.conf"
printf 'export EMAILlist="dev@example.com"\n' > "${T}/alert.email.list"
function arun() { HOME="${T}/home" MAILcmd="${T}/fake/mail" DRSM_CURL="${T}/fake/curl" bash "${TOPdir}/bin/drsm_run.sh" "$@" > "${T}/run.log" 2>&1; }
arun -g dev
expect "dev error emails" "${T}/fake/mail.log" "dev@example.com"
expect "dev error outside push hours does not push" "${T}/run.log" "Outside DEV push hours (never), no push alert"
if [ ! -f "${T}/fake/curl.log" ]; then pass "no push sent outside the hours"; else fail "push sent outside the hours"; fi
sed -i 's/PUSH_DEV_HOURS="never"/PUSH_DEV_HOURS="always"/' "${T}/alert.push.conf"
arun -g dev
expect "email throttled on the second run" "${T}/run.log" "INFO - No alert message will be sent."
expect "dev error inside push hours pushes despite the email throttle" "${T}/run.log" "Push alert sent with pushover (HTTP 200)"
expect "push logged in the site log" "${T}/tmp/logs/drsm_run_dev_all.log" "Push alert sent with pushover"
arun -g dev
expect "dev push throttled" "${T}/run.log" "INFO - DEV push alert sent 0 minutes ago"
if [ "$(grep -c . "${T}/fake/curl.log")" -eq 1 ]; then pass "one push in two runs"; else fail "pushes: $(grep -c . "${T}/fake/curl.log")"; fi
rm -rf "${T}/fake" "${T}/alert.push.conf" "${T}/alert.email.list" "${T}"/tmp/var/email_alert* "${T}"/tmp/var/push_alert*
printf 'HOST=box2\nCOLLECTOR=local\nGROUP=dev\n' > "${T}/hosts/box2.conf"

echo "== email hours"
# box2 (dev) and box1 (production) error, alerts on, fake mail and curl.
# 2026-11-24 is a Tuesday, DRSM_NOW sets the time the hours are checked at.
printf 'HOST=box2\nCOLLECTOR=local\nGROUP=dev\nPLUGINS="core/load"\ncore_load_CRIT=-1\n' > "${T}/hosts/box2.conf"
mkdir -p "${T}/fake"
printf '#!/bin/bash\ncat > /dev/null\necho "$@" >> %s/fake/mail.log\n' "${T}" > "${T}/fake/mail"
printf '#!/bin/bash\necho "$@" >> %s/fake/curl.log\necho -n 200\n' "${T}" > "${T}/fake/curl"
chmod 755 "${T}/fake/mail" "${T}/fake/curl"
printf 'export EMAILlist="dev@example.com"\n' > "${T}/alert.email.list"
tue2007=$(TZ=America/New_York date -d "2026-11-24 20:07" +%s)
tue1000=$(TZ=America/New_York date -d "2026-11-24 10:00" +%s)
wed0300=$(TZ=America/New_York date -d "2026-11-25 03:00" +%s)
function erun() { TZ=America/New_York DRSM_NOW="${1}" HOME="${T}/home" MAILcmd="${T}/fake/mail" DRSM_CURL="${T}/fake/curl" bash "${TOPdir}/bin/drsm_run.sh" "${@:2}" > "${T}/run.log" 2>&1; }
function mails() { if [ -f "${T}/fake/mail.log" ]; then grep -c . "${T}/fake/mail.log"; else echo 0; fi; }
# Unset: no change, dev errors email at 20:07
erun "${tue2007}" -g dev
if [ "$(mails)" -eq 1 ]; then pass "no email hours: dev error at Tue 20:07 emails"; else fail "no email hours: $(mails) emails"; fi
rm -rf "${T}/fake/mail.log" "${T}"/tmp/var/email_alert*
printf 'PUSH_PROVIDERS=pushover\nPUSHOVER_TOKEN=t\nPUSHOVER_USER=u\nEMAIL_DEV_HOURS="8x5"\nEMAIL_QA_HOURS="8x5"\n' > "${T}/alert.push.conf"
chmod 600 "${T}/alert.push.conf"
erun "${tue2007}" -g dev
expect "dev error at Tue 20:07 held" "${T}/run.log" "INFO - dev alert held outside email hours (8x5)"
expect "held alert logged in the site log" "${T}/tmp/logs/drsm_run_dev_all.log" "alert held outside email hours"
if [ "$(mails)" -eq 0 ]; then pass "dev error at Tue 20:07 sends no email"; else fail "dev email sent outside the hours"; fi
if ! ls "${T}"/tmp/var/email_alert*_dev.timefile > /dev/null 2>&1; then pass "held alert leaves the email throttle alone"; else fail "email timefile written outside the hours"; fi
expect "reports still written outside the hours" "${R}/system_health_report_dev_errors.txt" "15 minute load average"
erun "${tue1000}" -g dev
if [ "$(mails)" -eq 1 ]; then pass "dev error at Tue 10:00 emails"; else fail "dev at Tue 10:00: $(mails) emails"; fi
erun "${wed0300}"
expect "production error at 03:00 still emails" "${T}/run.log" "Emailing message to: dev@example.com"
expect "production error at 03:00 still pushes" "${T}/run.log" "Push alert sent with pushover (HTTP 200)"
printf 'EMAIL_PROD_HOURS="8x5"\n' >> "${T}/alert.push.conf"
rm -rf "${T}/fake/curl.log" "${T}/fake/mail.log" "${T}"/tmp/var/email_alert.*
erun "${wed0300}"
expect "EMAIL_PROD_HOURS holds the production email" "${T}/run.log" "INFO - production email held outside email hours (8x5), push alert only"
if [ "$(mails)" -eq 0 ] && [ -f "${T}/fake/curl.log" ]; then pass "production push still sent outside its email hours"; else fail "production: $(mails) emails, push $(test -f "${T}/fake/curl.log" && echo sent || echo missing)"; fi
rm -rf "${T}/fake" "${T}/alert.push.conf" "${T}/alert.email.list" "${T}"/tmp/var/email_alert* "${T}"/tmp/var/push_alert*
printf 'HOST=box2\nCOLLECTOR=local\nGROUP=dev\n' > "${T}/hosts/box2.conf"

echo "== probes"
cat > "${T}/hosts/box1.conf" <<'HOSTS'
HOST=box1
PROBES="network/http"
network_http_URL=http://127.0.0.1:9/
network_http_RETRIES=0
network_http_CONNECT_TIMEOUT=2
PLUGINS="core/load"
HOSTS
run -n -m probes
expect "failed probe in check report" "${R}/system_check_report.txt" "ERROR - HTTP connectivity failed on box1"
expect "failed probe in check errors" "${R}/system_check_report_errors.txt" "IMPACT - box1 web service down"

echo "== timeout"
mkdir -p "${TOPdir}/plugins/local/zz_test_slow"
printf 'MODE=remote\nTIMEOUT=1\n' > "${TOPdir}/plugins/local/zz_test_slow/plugin.conf"
printf 'sleep 5\n' > "${TOPdir}/plugins/local/zz_test_slow/check.sh"
printf 'HOST=box3\nCOLLECTOR=local\nPLUGINS="local/zz_test_slow"\n' > "${T}/hosts/box3.conf"
run -n -H box3
rm -rf "${TOPdir}/plugins/local/zz_test_slow"
expect "slow plugin is stopped" "${R}/systems/box3/box3_report.txt" "plugin local/zz_test_slow timed out after 1 seconds"

echo "== windows reporting agent"
rm -f "${T}/hosts/"*.conf
W="${T}/wra"
mkdir -p "${W}"
now=$(date +%s)
today=$(date -u +%Y-%m-%d)
# Report in the agent's format: $1 == host, $2 == ETIME, $3 == newest
# patch date, $4 == extra Defender event lines
function wra_fixture() {
    cat > "${W}/${1}_windows_report_agent.txt" <<REPORT
Windows report agent from host ${1}
VERSION: 3.2
HOSTNAME: ${1}
ETIME: ${2}
DATETIME: $(date -d "@${2}")

PERFORMANCE:
cpu_count=4
cpu_used_pct=12.5
cpu_sample_seconds=5
mem_total_mb=16000
mem_available_mb=9000
mem_used_pct=43.8
commit_limit_mb=20000
commit_used_mb=8000
process_count=180
thread_count=2000
uptime_seconds=90000
END PERFORMANCE
DISK USAGE:
drive=C: size_mb=500000 used_mb=475000 free_mb=25000 used_pct=95.0
drive=D: size_mb=100000 used_mb=10000 free_mb=90000 used_pct=10.0
END DISK USAGE
NETWORK:
adapter="Wi-Fi \\"Office\\"" if_index=12 speed_mbps=866 rx_bytes=123456789 tx_bytes=2345678 rx_packets=1000 tx_packets=900 rx_errors=0 tx_errors=0 rx_discards=3 tx_discards=0
END NETWORK

ALL INSTALLED PROGRAMS:
--- 64-bit / Default Hive ---
Name: 7-Zip 25.01 (x64) | Version: 25.01
Name: Mozilla Firefox (x64 en-US) | Version: 140.0
END ALL INSTALLED PROGRAMS

WINDOWS DEFENDER ALERTS:
<Event xmlns='x'><System><EventID>1002</EventID><TimeCreated SystemTime='${today}T01:00:00.0Z'/></System></Event>
${4}
END WINDOWS DEFENDER ALERTS

INSTALLED WINDOWS PATCHES:
Date:  ${today}
 Patch: Security Intelligence Update for Microsoft Defender Antivirus - KB2267602
Date:  ${3}
 Patch: 2026-09 Cumulative Update for Windows 11
END INSTALLED WINDOWS PATCHES

HOT FIXES:
Installed On:   9/9/2026
END HOT FIXES
REPORT
}
wra_fixture good1 "$((now - 600))" "$(date -d "-60 days" +%Y-%m-%d)" ""
old_day=$(date -u -d "-10 days" +%Y-%m-%d)
wra_fixture old1 "$((now - 20 * 86400))" "2026-1-5" "<Event><System><EventID>1116</EventID><TimeCreated SystemTime='${today}T02:00:00.0Z'/></System><EventData><Data Name='Threat Name'>Trojan:Win32/Fixture</Data></EventData></Event>
<Event><System><EventID>5001</EventID><TimeCreated SystemTime='${old_day}T03:00:00.0Z'/></System></Event>
<Event><System><EventID>1116</EventID><TimeCreated SystemTime='${old_day}T04:00:00.0Z'/></System><EventData><Data Name='Threat Name'>Old:Win32/Fixture</Data></EventData></Event>"
cat > "${T}/hosts/_defaults.conf" <<HOSTS
PLUGINS="core/load"
PROBES="network/ping"
WRA_REPORTS_DIR=${W}
windows_apps_FORBIDDEN="firefox"
HOSTS
HOME="${T}/home" bash "${TOPdir}/utils/wra_hosts.sh" > "${T}/wra.log" 2>&1
expect "wra_hosts.sh dry run lists hosts" "${T}/wra.log" "2 host files would be written"
if [ ! -f "${T}/hosts/good1.conf" ]; then pass "dry run writes nothing"; else fail "dry run wrote a host file"; fi
HOME="${T}/home" bash "${TOPdir}/utils/wra_hosts.sh" --apply > "${T}/wra.log" 2>&1
expect "wra_hosts.sh writes host files" "${T}/hosts/good1.conf" "COLLECTOR=wra"
printf 'HOST=never1\nPLATFORM=windows\nCOLLECTOR=wra\nPROBES=""\nPLUGINS="windows/checkin"\n' > "${T}/hosts/never1.conf"
# OFFLINE_HOURS=0: the plugins still check the 20 day old report
echo "OFFLINE_HOURS=0" >> "${T}/hosts/old1.conf"
run -n
G="${R}/systems/good1/good1_report.txt"
O="${R}/systems/old1/old1_report.txt"
expect "fresh report checks in" "${G}" "=== windows/checkin [OK]"
expect "linux plugins skipped on windows" "${G}" "PLATFORM:windows"
if ! grep -q "core/load\|network/ping" "${G}"; then pass "no ping or linux plugins for windows hosts"; else fail "ping or linux plugin ran on good1"; fi
expect "definition updates do not count as patches" "${G}" "=== windows/patches [WARNING]"
expect "routine Defender events ignored" "${G}" "=== windows/defender [OK]"
expect "forbidden program found" "${G}" "forbidden program installed: Mozilla Firefox"
expect "old report is an error" "${O}" "ERROR - old1 has not reported for 20 days"
expect "threat is an error" "${O}" "Defender threat detected ${today}T02:00:00Z Trojan:Win32/Fixture"
expect "protection off alerts past the 7 day window" "${O}" "Defender real-time protection turned off ${old_day}T03:00:00Z"
if ! grep -q "ERROR - .*Old:Win32/Fixture" "${O}"; then pass "threats older than 7 days do not alert"; else fail "old threat alerted"; fi
expect "old threat still listed" "${O}" "${old_day}T04:00:00Z  1116  threat detected  Old:Win32/Fixture"
expect "check in summary first" "${G}" "Agent 3.2 reported 10 minutes ago"
expect "host details from plugins" "${G}" "DETAIL Hardware=4 CPUs, 15.6 GB memory"
expect "agent named by its report" "${G}" "DETAIL Agent=Windows report agent"
expect "program list" "${G}" "  Mozilla Firefox (x64 en-US) 140.0"
expect "hotfix list" "${G}" "  2026-09-09"
expect "uptime under a day in hours" "${G}" "up 1 day"
expect "old patches are an error" "${O}" "=== windows/patches [ERROR]"
expect "resources from the report" "${G}" "=== windows/resources [WARNING]"
expect "full drive warns" "${G}" "WARNING - good1:C: is at 95.0% capacity."
expect "linux disk metric name" "${G}" 'METRIC disk_used_pct{mount="D:"}=10.0'
expect "quoted adapter name" "${G}" "METRIC nic_rx_bytes{nic=\"Wi-Fi 'Office'\"}=123456789"
expect "sample time for rates" "${G}" "METRIC sample_etime="
expect "old report values not checked" "${O}" "resource use not checked"
expect "host with no report" "${R}/systems/never1/never1_report.txt" "never1 has never sent a Windows agent report"
# Active agent host past OFFLINE_HOURS: one error, no plugins, an alert
sed -i '/^OFFLINE_HOURS=0$/d' "${T}/hosts/old1.conf"
run -n
rc=$?
expect "old report: active agent host is not reporting" "${O}" "ERROR - old1 is not reporting, agent report missing for 20d"
if ! grep -q "=== windows/" "${O}"; then pass "old report: windows plugins skipped"; else fail "old report: windows plugins ran on old data"; fi
expect "old report: in the errors report" "${R}/system_health_report_errors.txt" "old1 is not reporting"
if [ ${rc} -eq 2 ]; then pass "old report: active agent host error exits 2"; else fail "old report: exit ${rc}, expected 2"; fi
expect "never reported: still left to checkin" "${R}/systems/never1/never1_report.txt" "never1 has never sent a Windows agent report"

echo "== metrics history"
printf 'HOST=box1\nCOLLECTOR=local\nPROBES=""\nPLUGINS="core/memory core/cpu storage/disk"\ncore_cpu_SAMPLE_SECS=1\n' > "${T}/hosts/box1.conf"
H1="${R}/systems/box1/metrics_history.tsv"
rm -f "${H1}"
run -n -H box1
lines=$(wc -l < "${H1}")
expect "history has the run's metrics" "${H1}" "mem_available_mb="
expect "memory size metric" "${H1}" "mem_total_mb="
expect "cpu tick counters" "${H1}" "cpu_ticks_total="
expect "disk size metric" "${H1}" "disk_size_mb{mount="
sleep 1
run -n -H box1
if [ "$(wc -l < "${H1}")" -gt "${lines}" ]; then pass "each run adds a history line"; else fail "history did not grow"; fi
# Backfill from the archive: drop the history and rebuild it
archived=$(ls "${R}/systems/box1/archive/" | wc -l)
rm -f "${H1}"
HOME="${T}/home" bash "${TOPdir}/utils/drsm_metrics_backfill.sh" --no-offline box1 > "${T}/backfill.log" 2>&1
expect "backfill dry run says what it would add" "${T}/backfill.log" "box1: ${archived} archived reports, 0 lines in history, ${archived} to add"
if [ ! -f "${H1}" ]; then pass "backfill dry run writes nothing"; else fail "backfill dry run wrote ${H1}"; fi
HOME="${T}/home" bash "${TOPdir}/utils/drsm_metrics_backfill.sh" --apply --no-offline box1 > "${T}/backfill.log" 2>&1
if [ "$(wc -l < "${H1}")" -eq "${archived}" ]; then pass "backfill wrote one line per report"; else fail "backfill wrote $(wc -l < "${H1}") lines for ${archived} reports"; fi
HOME="${T}/home" bash "${TOPdir}/utils/drsm_metrics_backfill.sh" --apply --no-offline box1 > "${T}/backfill.log" 2>&1
expect "second backfill adds nothing" "${T}/backfill.log" "${archived} lines in history, 0 to add"
# Old lines age off
old=$(( $(date +%s) - 800 * 86400 ))
{ echo -e "${old}\tcpu_used_pct=1"; cat "${H1}"; } > "${T}/h.tmp" && cat "${T}/h.tmp" > "${H1}"
( source "${TOPdir}/lib/drsm_history.sh"; HISTORYdays=730 drsm_history_trim "${H1}" )
if grep -q "^${old}" "${H1}"; then fail "history older than HISTORYdays kept"; else pass "history older than HISTORYdays dropped"; fi
touch -d "10 days ago" "${H1}"
HOME="${T}/home" bash "${TOPdir}/bin/purge.sh" > /dev/null 2>&1
if [ -f "${H1}" ]; then pass "purge.sh keeps the metrics history"; else fail "purge.sh deleted the metrics history"; fi
# The alert throttle files outlive TEMPfile_age (the 4 hour throttle)
V="${T}/tmp/var"; mkdir -p "${V}"
for f in email_alert_dev.timefile email_alert_dev.initfile push_alert_dev.timefile old_email_alert.timefile scratch.tmp; do date +%s > "${V}/${f}"; done
touch -d "3 hours ago" "${V}"/email_alert_dev.* "${V}/push_alert_dev.timefile" "${V}/scratch.tmp"
touch -d "2 days ago" "${V}/old_email_alert.timefile"
HOME="${T}/home" TEMPfile_age=60 bash "${TOPdir}/bin/purge.sh" > /dev/null 2>&1
if [ -f "${V}/email_alert_dev.timefile" ] && [ -f "${V}/email_alert_dev.initfile" ] && [ -f "${V}/push_alert_dev.timefile" ]; then pass "purge.sh keeps 3 hour old alert throttle files"; else fail "purge.sh deleted alert throttle files: $(ls "${V}")"; fi
if [ ! -f "${V}/scratch.tmp" ]; then pass "purge.sh still ages off other var files"; else fail "purge.sh kept an old var file"; fi
if [ ! -f "${V}/old_email_alert.timefile" ]; then pass "purge.sh ages off day old throttle files"; else fail "purge.sh kept a 2 day old throttle file"; fi
rm -f "${V}"/*_alert*.timefile "${V}"/*_alert*.initfile

echo "== migration"
rm -f "${T}/hosts/"*.conf
cat > "${T}/www/config/systems.dat" <<'DAT'
web1,Web server,Site down,yes:HTTP HTTPS,yes,no,yes,yes
DAT
cat > "${T}/www/config/web1_profile.sh" <<'PROFILE'
    ssh ${SSH_OPTS} ${host} \
	"${REMOTEdir}/disk_checks.sh '/archive /usr1' 85 95" > ${OUTPUTdir}/${host}/disk.txt
    ssh ${SSH_OPTS} ${host} "${REMOTEdir}/user_checks.sh" NONE 'bob alice' > ${OUTPUTdir}/${host}/user.txt
#    ssh ${SSH_OPTS} ${host} "${REMOTEdir}/load_checks.sh" > ${OUTPUTdir}/${host}/load.txt
PROFILE
HOME="${T}/home" bash "${TOPdir}/utils/migrate_systems_dat.sh" > "${T}/migrate.log" 2>&1
W="${T}/hosts/web1.conf"
expect "probes from web protocols" "${W}" 'PROBES="network/ping network/http network/https"'
expect "plugins from the profile" "${W}" 'PLUGINS="storage/disk storage/raid core/users"'
expect "quoted profile argument" "${W}" 'storage_disk_SKIP="/archive /usr1"'
expect "profile threshold" "${W}" 'storage_disk_CRIT="95"'
expect "NONE becomes empty" "${W}" 'core_users_ERROR_USERS=""'
HOME="${T}/home" bash "${TOPdir}/bin/drsm_run.sh" -l > "${T}/list.log" 2>&1
expect "migrated host lists" "${T}/list.log" "web1 (linux, collector ssh)"

echo "== remove host"
mkdir -p "${R}/systems/web1/archive" "${T}/remote/drsm_agent"
echo "x" > "${R}/systems/web1/web1_report.txt"
echo "x" > "${R}/systems/web1/metrics_history.csv"
function remove() { HOME="${T}/home" bash "${TOPdir}/utils/drsm_remove_host.sh" "$@" > "${T}/remove.log" 2>&1; }
remove web1
expect "remove dry run lists the host file" "${T}/remove.log" "remove ${T}/hosts/web1.conf"
expect "remove dry run lists the reports" "${T}/remove.log" "remove ${R}/systems/web1"
if [ -f "${W}" ] && [ -d "${R}/systems/web1" ] && grep -q "^web1," "${T}/www/config/systems.dat"; then pass "remove dry run changes nothing"; else fail "remove dry run changed files"; fi
remove --apply --remote web1
if [ ! -e "${W}" ] && ls "${T}/hosts/removed/web1.conf."* > /dev/null 2>&1; then pass "host file removed and saved"; else fail "host file not removed or not saved"; fi
if [ ! -e "${R}/systems/web1" ]; then pass "reports and metrics history removed"; else fail "web1 reports still there"; fi
if ! grep -q "^web1," "${T}/www/config/systems.dat" && [ ! -e "${T}/www/config/web1_profile.sh" ]; then pass "old systems.dat line and profile removed"; else fail "old setup still has web1"; fi
if [ ! -e "${T}/remote/drsm_agent" ]; then pass "remote plugin bundle removed"; else fail "remote drsm_agent still there"; fi
remove --apply good1
if [ ! -e "${R}/systems/good1" ]; then pass "reports removed for a host with no host file"; else fail "good1 reports still there"; fi
if remove ../web1; then fail "path accepted as a host name"; else pass "path refused as a host name"; fi
if remove nosuchhost; then fail "unknown host accepted"; else pass "unknown host is an error"; fi
mkdir -p "${R}/systems/gone1" "${R}/systems/gone2"
printf '# retired\ngone1\n\ngone2  # old box\n' > "${T}/gone.txt"
remove -f "${T}/gone.txt"
if [ -d "${R}/systems/gone1" ] && grep -q "== gone2" "${T}/remove.log"; then pass "remove -f dry run lists every host"; else fail "remove -f dry run: $(head -3 "${T}/remove.log")"; fi
remove --apply -f "${T}/gone.txt"
if [ ! -e "${R}/systems/gone1" ] && [ ! -e "${R}/systems/gone2" ]; then pass "remove -f removes every host in the list"; else fail "remove -f left reports"; fi

echo "== organizations and sites"
rm -f "${T}/hosts/"*.conf
mkdir -p "${T}/sites/acme" "${T}/sites/beta" "${TOPdir}/plugins/local/zz_test_site"
printf 'MODE=remote\nPLATFORMS=any\n' > "${TOPdir}/plugins/local/zz_test_site/plugin.conf"
printf 'echo "INFO - site ${DRSM_ORG}/${DRSM_SITE}"\n' > "${TOPdir}/plugins/local/zz_test_site/check.sh"
printf 'PLUGINS="core/memory"\nPROBES=""\n' > "${T}/hosts/_defaults.conf"
printf 'NAME="Acme Corp"\nCONTACT="ops@acme.test"\n' > "${T}/sites/acme.org"
printf 'NAME="Head office"\nLOCATION="Springfield"\n' > "${T}/sites/acme/hq.site"
printf 'NAME="Branch"\nPLUGINS="core/load"\nSTALE_MINUTES=30\n' > "${T}/sites/acme/branch.site"
printf 'NAME="Lab"\nCOLLECTOR_ID=othermon\n' > "${T}/sites/beta/lab.site"
printf 'HOST=web\nCOLLECTOR=local\nSITE=acme/hq\nPLUGINS="core/memory local/zz_test_site"\n' > "${T}/hosts/web_hq.conf"
printf 'HOST=web\nCOLLECTOR=local\nSITE=acme/branch\n' > "${T}/hosts/web_branch.conf"
printf 'HOST=lab1\nCOLLECTOR=local\nSITE=beta/lab\n' > "${T}/hosts/lab1.conf"
printf 'HOST=legacy1\nCOLLECTOR=local\n' > "${T}/hosts/legacy1.conf"
rm -rf "${R}/systems" "${R}"/system_*.txt
run -n
HQ="${R}/orgs/acme/hq"
BR="${R}/orgs/acme/branch"
expect "default site keeps the flat layout" "${R}/systems/legacy1/legacy1_report.txt" "HOSTNAME:legacy1"
if ! grep -q "^SITE:" "${R}/systems/legacy1/legacy1_report.txt"; then pass "default site report has no SITE line"; else fail "default site report has a SITE line"; fi
expect "site host report" "${HQ}/systems/web/web_report.txt" "SITE:acme/hq"
expect "plugins get the org and site" "${HQ}/systems/web/web_report.txt" "INFO - site acme/hq"
expect "same host name in a second site" "${BR}/systems/web/web_report.txt" "SITE:acme/branch"
expect "site file sets host defaults" "${BR}/systems/web/web_report.txt" "=== core/load ["
if ! grep -q "=== core/memory" "${BR}/systems/web/web_report.txt"; then pass "site default replaces _defaults.conf"; else fail "branch ran the _defaults.conf plugins"; fi
expect "site group report" "${HQ}/system_health_report.txt" "Start of web"
expect "site group report names the site" "${HQ}/system_check_report.txt" "Site: acme/hq Head office"
if ! grep -q "Start of web" "${R}/system_health_report.txt"; then pass "default site report has only its hosts"; else fail "site host in the default site report"; fi
expect "site.json names the site" "${HQ}/site.json" '"org":"acme","site":"hq","name":"Head office","location":"Springfield"'
expect "site.json lists the host" "${HQ}/site.json" '"host":"web","group":"production"'
expect "site.json stale limit" "${BR}/site.json" '"stale_minutes":30'
expect "site.json with no stale limit leaves the dashboard's" "${HQ}/site.json" '"stale_minutes":0'
expect "org.json" "${R}/orgs/acme/org.json" '{"org":"acme","name":"Acme Corp","contact":"ops@acme.test","sites":["branch","hq"]}'
if [ ! -d "${R}/orgs/beta/lab" ]; then pass "another collector's site is skipped"; else fail "beta/lab ran on this collector"; fi
if [ -f "${T}/tmp/logs/drsm_run_acme_hq_all.log" ] && [ -f "${T}/tmp/logs/drsm_run_all.log" ]; then pass "log file per site"; else fail "no per site log files"; fi
if run -n -H web; then fail "ambiguous host name accepted"; else pass "ambiguous host name refused"; fi
expect "ambiguous host lists the sites" "${T}/run.log" "acme/branch/web"
rm -rf "${BR}/systems/web"
run -n -H acme/branch/web
expect "org/site/host runs one host" "${BR}/systems/web/web_report.txt" "HOSTNAME:web"
if run -n -s beta/lab; then fail "ran a site of another collector"; else pass "site of another collector refused"; fi
expect "refusal names the collector" "${T}/run.log" "run by collector othermon"
DRSM_COLLECTOR_ID=othermon run -n -s beta/lab
expect "collector ID runs its site" "${R}/orgs/beta/lab/systems/lab1/lab1_report.txt" "SITE:beta/lab"
HOME="${T}/home" bash "${TOPdir}/bin/drsm_run.sh" -l > "${T}/list.log" 2>&1
expect "list shows the site" "${T}/list.log" "site:    acme/hq"
expect "list shows the owner" "${T}/list.log" "site:    beta/lab, run by another collector"
touch -d "10 days ago" "${HQ}/site.json" "${R}/orgs/acme/org.json"
HOME="${T}/home" bash "${TOPdir}/bin/purge.sh" > /dev/null 2>&1
if [ -f "${HQ}/site.json" ] && [ -f "${R}/orgs/acme/org.json" ]; then pass "purge.sh keeps site.json and org.json"; else fail "purge.sh deleted site.json or org.json"; fi
rm -rf "${TOPdir}/plugins/local/zz_test_site"

echo "== migrate to sites"
function migrate() { HOME="${T}/home" bash "${TOPdir}/utils/drsm_migrate_sites.sh" "$@" > "${T}/migrate.log" 2>&1; }
run -n
migrate -n "New site" -c "$(hostname -s)" acme/new
expect "migrate dry run lists the host" "${T}/migrate.log" "legacy1: set SITE=acme/new"
expect "migrate dry run lists the reports" "${T}/migrate.log" "legacy1: move ${R}/systems/legacy1"
if [ ! -f "${T}/sites/acme/new.site" ] && [ -d "${R}/systems/legacy1" ] && ! grep -q SITE= "${T}/hosts/legacy1.conf"; then pass "migrate dry run changes nothing"; else fail "migrate dry run changed files"; fi
migrate --apply -n "New site" -c "$(hostname -s)" acme/new
expect "migrate writes the site file" "${T}/sites/acme/new.site" 'NAME="New site"'
expect "migrate sets SITE" "${T}/hosts/legacy1.conf" "SITE=acme/new"
if [ -f "${R}/orgs/acme/new/systems/legacy1/legacy1_report.txt" ] && [ ! -e "${R}/systems/legacy1" ]; then pass "migrate moves the reports"; else fail "reports not moved"; fi
if [ -f "${R}/orgs/acme/new/system_health_report.txt" ] && [ ! -e "${R}/system_health_report.txt" ]; then pass "migrate moves the group reports"; else fail "group reports not moved"; fi
if grep -q "web_hq.conf" "${T}/migrate.log"; then fail "migrate touched a host in another site"; else pass "hosts in other sites left alone"; fi
run -n
expect "migrated host runs in its site" "${R}/orgs/acme/new/systems/legacy1/legacy1_report.txt" "SITE:acme/new"
if [ ! -e "${R}/systems/legacy1" ]; then pass "migrated host no longer in the default site"; else fail "migrated host written to the default site"; fi
if migrate --apply default/default; then fail "migrate to default/default accepted"; else pass "migrate to default/default refused"; fi

echo "== sites: web sync, collectors, remove"
D="${T}/dash"
function websync() { HOME="${T}/home" bash "${TOPdir}/utils/drsm_web_sync.sh" -d "${D}" "$@" > "${T}/sync.log" 2>&1; }
websync
rc=$?
if [ ${rc} -eq 0 ]; then pass "web sync dry run to a new dashboard exit 0"; else fail "web sync dry run exit ${rc}: $(grep -m 2 'ERROR\|rsync' "${T}/sync.log")"; fi
if [ ! -e "${D}/orgs" ]; then pass "web sync dry run copies nothing"; else fail "web sync dry run wrote ${D}"; fi
mkdir -p "${D}/orgs/other/x" "${D}/orgs/acme/hq" "${D}/orgs/acme/zz"
echo '{}' > "${D}/orgs/other/x/site.json"
echo '{}' > "${D}/orgs/acme/zz/site.json"
echo old > "${D}/orgs/acme/hq/junk.txt"
echo old > "${D}/system_health_report.txt"
websync --apply
rc=$?
if [ ${rc} -eq 0 ]; then pass "web sync exit 0"; else fail "web sync exit ${rc}: $(tail -3 "${T}/sync.log")"; fi
expect "site copied" "${D}/orgs/acme/hq/systems/web/web_report.txt" "SITE:acme/hq"
expect "new site folder created" "${D}/orgs/acme/new/site.json" '"site":"new"'
expect "org.json copied" "${D}/orgs/acme/org.json" '"name":"Acme Corp"'
if [ ! -e "${D}/orgs/acme/hq/junk.txt" ]; then pass "files gone from the site are deleted"; else fail "old file left in the site copy"; fi
if [ -f "${D}/orgs/other/x/site.json" ] && [ -f "${D}/orgs/acme/zz/site.json" ]; then pass "other monitor hosts' sites are kept"; else fail "web sync deleted another site"; fi
if [ ! -e "${D}/orgs/beta/lab" ]; then pass "another collector's site is not copied"; else fail "beta/lab copied"; fi
expect "skip names the other collector's site" "${T}/sync.log" "Skipping beta/lab"
if [ -f "${D}/system_health_report.txt" ]; then pass "default site files kept with no default site hosts here"; else fail "default site files deleted"; fi
WEBSYNC_RRSYNC=1 websync
expect "rrsync mode needs one site" "${T}/sync.log" "WEBSYNC_RRSYNC=1 copies one site"

ssh-keygen -q -t ed25519 -N "" -C "drsm@mon2" -f "${T}/key" > /dev/null 2>&1
function addcol() { HOME="${T}/home" bash "${TOPdir}/utils/drsm_add_collector.sh" "$@" > "${T}/add.log" 2>&1; }
addcol -u dash@web.example -r /srv/dash/reports -k "${T}/key.pub" -c mon2 acme/hq
expect "rrsync key line" "${T}/add.log" "command=\"/usr/bin/rrsync /srv/dash/reports/orgs/acme/hq\",restrict ssh-ed25519 "
expect "collector settings" "${T}/add.log" "export WEBSYNC_RRSYNC=1"
expect "site file setting" "${T}/add.log" "COLLECTOR_ID=mon2"
if addcol -u dash@web.example -r 'reports",no-pty' acme/hq; then fail "unsafe reports folder accepted"; else pass "unsafe reports folder refused"; fi
printf 'ssh-ed25519 AAAA x",command="sh\n' > "${T}/bad.pub"
addcol -u dash@web.example -r /srv/dash/reports -k "${T}/bad.pub" acme/hq
if grep -q 'command="sh' "${T}/add.log"; then fail "key with options copied into the line"; else pass "key with options refused"; fi

if remove web; then fail "ambiguous host removed"; else pass "ambiguous host name refused"; fi
expect "ambiguous remove lists the sites" "${T}/remove.log" "acme/branch/web"
remove acme/branch/web
expect "site host dry run lists its reports" "${T}/remove.log" "remove ${R}/orgs/acme/branch/systems/web"
expect "site host dry run lists its host file" "${T}/remove.log" "remove ${T}/hosts/web_branch.conf"
remove --apply acme/branch/web
if [ ! -e "${R}/orgs/acme/branch/systems/web" ] && [ ! -e "${T}/hosts/web_branch.conf" ]; then pass "site host removed"; else fail "site host not removed"; fi
if [ -d "${R}/orgs/acme/hq/systems/web" ]; then pass "same name in another site kept"; else fail "removed web from the wrong site"; fi

function rmsite() { HOME="${T}/home" bash "${TOPdir}/utils/drsm_remove_site.sh" "$@" > "${T}/rmsite.log" 2>&1; }
rmsite acme/hq
expect "remove site dry run lists the site file" "${T}/rmsite.log" "remove ${T}/sites/acme/hq.site"
expect "remove site dry run lists the reports" "${T}/rmsite.log" "remove ${R}/orgs/acme/hq"
expect "remove site dry run lists the hosts" "${T}/rmsite.log" "Host web:"
if [ -f "${T}/sites/acme/hq.site" ] && [ -d "${R}/orgs/acme/hq" ] && [ -f "${T}/hosts/web_hq.conf" ]; then pass "remove site dry run changes nothing"; else fail "remove site dry run changed files"; fi
rmsite --apply acme/hq
if [ ! -e "${T}/sites/acme/hq.site" ] && ls "${T}/sites/removed/acme_hq.site."* > /dev/null 2>&1; then pass "site file removed and saved"; else fail "site file not removed or not saved"; fi
if [ ! -e "${R}/orgs/acme/hq" ] && [ ! -e "${T}/hosts/web_hq.conf" ]; then pass "site hosts and reports removed"; else fail "site hosts or reports left"; fi
if [ -f "${R}/orgs/acme/org.json" ]; then pass "org kept while it has other sites"; else fail "org.json removed with sites left"; fi
if rmsite default/default; then fail "default site removal accepted"; else pass "default site removal refused"; fi

NEWH="${R}/orgs/acme/new/systems/legacy1"
narch=$(ls "${NEWH}/archive" | wc -l)
rm -f "${NEWH}/metrics_history.tsv"
HOME="${T}/home" bash "${TOPdir}/utils/drsm_metrics_backfill.sh" --no-offline -s acme/new > "${T}/backfill.log" 2>&1
expect "backfill -s finds the site's hosts" "${T}/backfill.log" "legacy1: ${narch} archived reports, 0 lines in history, ${narch} to add"
HOME="${T}/home" bash "${TOPdir}/utils/drsm_metrics_backfill.sh" --apply --no-offline -s acme/new legacy1 > "${T}/backfill.log" 2>&1
if [ "$(wc -l < "${NEWH}/metrics_history.tsv")" -eq "${narch}" ]; then pass "backfill -s writes the site host's history"; else fail "backfill -s history: $(cat "${T}/backfill.log")"; fi

HOME="${T}/home" bash "${TOPdir}/utils/wra_hosts.sh" --apply -s beta/lab -d "${T}/wra" > "${T}/wra.log" 2>&1
expect "wra_hosts.sh -s names the site" "${T}/hosts/beta_lab_good1.conf" "SITE=beta/lab"
HOME="${T}/home" bash "${TOPdir}/bin/drsm_run.sh" -l > "${T}/list.log" 2>&1
expect "Windows host lists in its site" "${T}/list.log" "site:    beta/lab"

echo "== tiers"
rm -f "${T}/hosts/"*.conf
rm -rf "${R}/orgs/acme/qa"
printf 'PLUGINS="core/memory"\nPROBES=""\nCOLLECTOR=local\n' > "${T}/hosts/_defaults.conf"
printf 'NAME="QA lab"\nGROUP=qa\nALERT_EMAIL="all@acme.test"\nALERT_EMAIL_QA="qa@acme.test"\n' > "${T}/sites/acme/qa.site"
printf 'HOST=qa1\nSITE=acme/qa\n' > "${T}/hosts/qa1.conf"
printf 'HOST=ops1\nSITE=acme/qa\nGROUP=OPS\n' > "${T}/hosts/ops1.conf"
run -n
QA="${R}/orgs/acme/qa"
expect "GROUP=OPS runs with production" "${QA}/systems/ops1/ops1_report.txt" "GROUP:production"
if [ ! -f "${QA}/systems/qa1/qa1_report.txt" ]; then pass "site GROUP=qa default keeps qa1 out of production"; else fail "qa1 ran in the production run"; fi
if ! ls "${QA}"/*ops* > /dev/null 2>&1; then pass "ops writes the production file names"; else fail "ops report files: $(ls "${QA}")"; fi
run -n -g QA
expect "site GROUP default puts qa1 in qa" "${QA}/systems/qa1/qa1_report.txt" "GROUP:qa"
expect "qa group report name" "${QA}/system_health_report_qa.txt" "Start of qa1"
expect "qa in site.json" "${QA}/site.json" '"host":"qa1","group":"qa"'
run -n -g ops
expect "-g ops is the production run" "${QA}/system_health_report.txt" "Start of ops1"
echo "== site links"
cat >> "${T}/sites/acme/qa.site" <<'LINKS'
LINK="Wiki|https://wiki.acme.test/qa"
LINK="Apps / OSA / Admin|https://osa.acme.test/admin|QA"
LINK="Bad|javascript:alert(1)"
LINK="Apps//Empty|https://x.acme.test/"
LINKS
printf 'LINK="Help desk|https://help.acme.test/"\n' >> "${T}/sites/acme.org"
run -n -g qa
expect "site links in site.json" "${QA}/site.json" '"links":[{"path":"Wiki","url":"https://wiki.acme.test/qa","tier":""},{"path":"Apps/OSA/Admin","url":"https://osa.acme.test/admin","tier":"qa"}]'
expect "org links in site.json" "${QA}/site.json" '"org_links":[{"path":"Help desk","url":"https://help.acme.test/","tier":""}]'
expect "non http link reported" "${T}/run.log" "LINK Bad is not an http or https URL, skipped"
expect "empty menu level reported" "${T}/run.log" "Menu/Name with no empty level, skipped"
if ! grep -q "javascript" "${QA}/site.json"; then pass "javascript link left out"; else fail "javascript link in site.json"; fi

out=$(cd "${TOPdir}" && bash -c 'source lib/drsm_conf.sh; source lib/drsm_sites.sh
  declare -A S=([ALERT_EMAIL]="all@x" [ALERT_EMAIL_DEV]="dev@x" [ALERT_EMAIL_OPS]="ops@x")
  echo "$(drsm_group_tier Production) $(drsm_group_tier ops) $(drsm_group_tier qa) $(drsm_group_canon OPS)"
  echo "$(drsm_site_alert_email S dev) $(drsm_site_alert_email S production) $(drsm_site_alert_email S qa)"
  drsm_is_site_key ALERT_EMAIL_QA && echo sitekey' 2>&1)
if [ "${out}" == $'OPS OPS QA production\ndev@x ops@x all@x\nsitekey' ]; then pass "tier names and ALERT_EMAIL_<TIER> fallback"; else fail "tier helpers: ${out}"; fi

echo "== status messages"
M="${T}/www/config/messages.conf"
function msg() { HOME="${T}/home" bash "${TOPdir}/utils/drsm_message.sh" "$@" > "${T}/msg.log" 2>&1; }
msg add critical "Core switch down" --pin
if [ ! -f "${M}" ] && grep -q "Dry run" "${T}/msg.log"; then pass "message add is a dry run"; else fail "message add wrote without --apply"; fi
msg --apply add critical "Core switch down" --pin
msg --apply add info "Maintenance tonight" --link /maint.html --until "2099-01-01 00:00"
msg --apply add warning "Old notice" --until "2000-01-01 00:00"
expect "message saved" "${M}" "critical | Core switch down |  |  | pin"
if msg --apply add info "a|b"; then fail "message with | accepted"; else pass "message with | refused"; fi
if msg --apply add info "x" --link "javascript:alert(1)"; then fail "bad link accepted"; else pass "bad link refused"; fi
msg list
expect "message list ended" "${T}/msg.log" "ended"
msg --apply clean
if grep -q "Old notice" "${M}"; then fail "clean kept an ended message"; else pass "clean removes ended messages"; fi
msg --apply remove 1
if grep -q "Core switch" "${M}"; then fail "remove 1 kept the message"; else pass "remove by number"; fi
rm -f "${M}" "${M}.bak"

echo "== ansible inventory"
rm -f "${T}/hosts/"*.conf
rm -rf "${T}/sites.ans"; mv "${T}/sites" "${T}/sites.ans"; mkdir -p "${T}/sites"
printf 'PLUGINS="core/memory"\nPROBES=""\nCOLLECTOR=local\n' > "${T}/hosts/_defaults.conf"
cat > "${T}/inventory" <<'INV'
# test inventory
[web]
web1.example.com ansible_python_interpreter=/usr/bin/python3
app[01:02].example.com
[db_dev]
db1.example.com
[lab]
lab1
[prod:children]
web
[dev:children]
db_dev
[dev_all:children]
dev
[all:vars]
ansible_user=admin
INV
printf 'DESCRIPTION="Main web server"\nGROUP=dev\n' > "${T}/hosts/web1.conf"
printf 'HOST=win1\nPLATFORM=windows\nCOLLECTOR=none\nGROUP=windows\n' > "${T}/hosts/win1.conf"
cp "${T}/home/.drsm.sh" "${T}/home/.drsm.sh.noans"
printf 'export ANSIBLE_INVENTORY=%s\nexport ANSIBLE_TIERS="production=prod dev=dev_all"\n' "${T}/inventory" >> "${T}/home/.drsm.sh"
HOME="${T}/home" bash -c "source ${TOPdir}/lib/drsm_ansible.sh; source ${T}/home/.drsm.sh; drsm_ansible_hosts" > "${T}/ans.txt"
expect "ansible: child group tier" "${T}/ans.txt" "web1 production web"
expect "ansible: host range" "${T}/ans.txt" "app02 production web"
expect "ansible: nested children" "${T}/ans.txt" "db1 dev db_dev"
if grep -q '^lab1 ' "${T}/ans.txt"; then fail "ansible: host in no tier listed"; else pass "ansible: host in no tier left out"; fi
if grep -q 'ansible_user' "${T}/ans.txt"; then fail "ansible: vars read as hosts"; else pass "ansible: vars skipped"; fi
run -n -l
expect "ansible: -l lists inventory hosts" "${T}/run.log" "app01"
run -n
expect "ansible: host file adds settings" "${R}/systems/web1/web1_report.txt" "DESCRIPTION:Main web server"
expect "ansible: tier from Ansible, not the host file" "${R}/systems/web1/web1_report.txt" "GROUP:production"
if [ -f "${R}/systems/db1/db1_report.txt" ]; then fail "ansible: dev host in the production run"; else pass "ansible: dev host not in the production run"; fi
run -n -g dev
expect "ansible: dev run" "${R}/systems/db1/db1_report.txt" "DESCRIPTION:Ansible group db_dev"
run -n -g windows
expect "ansible: host files for other hosts still run" "${R}/systems/win1/win1_report.txt" "HOSTNAME:win1"
printf 'DESCRIPTION="Retired"\n' > "${T}/hosts/old1.conf"
run -n -l
expect "ansible: Linux host file not in Ansible still runs by default" "${T}/run.log" "old1 (linux"
printf 'DESCRIPTION="Cluster address"\nPLUGINS=""\n' > "${T}/hosts/vip1.conf"
printf 'export ANSIBLE_EXCLUSIVE=yes\n' >> "${T}/home/.drsm.sh"
run -n -l
if grep -q "old1 (linux" "${T}/run.log"; then fail "ansible: ANSIBLE_EXCLUSIVE kept a Linux host not in Ansible"; else pass "ansible: ANSIBLE_EXCLUSIVE drops Linux hosts not in Ansible"; fi
expect "ansible: ANSIBLE_EXCLUSIVE keeps probe only hosts" "${T}/run.log" "vip1 (linux"
run -n -l -g windows
expect "ansible: ANSIBLE_EXCLUSIVE keeps other platforms" "${T}/run.log" "win1 (windows"
echo "== ansible automation platform inventory (old ANSIBLE_TOWER_* names)"
cp "${T}/home/.drsm.sh.noans" "${T}/home/.drsm.sh"
printf 'secret-token\n' > "${T}/tower_token"; chmod 600 "${T}/tower_token"
cat > "${T}/tower.json" <<'JSON'
{"all": {"children": ["ungrouped", "linux_prod", "linux_dev"]},
 "linux_prod": {"hosts": ["tw1.example.com", "tw2.example.com"]},
 "linux_dev": {"children": ["lab"]},
 "lab": {"hosts": ["twdev1"]},
 "_meta": {"hostvars": {}}}
JSON
# curl stand in: answers the name lookup and the inventory script, logs its arguments
cat > "${T}/fakecurl" <<FAKE
#!/bin/bash
echo "\$*" >> "${T}/curl.log"
out=""; url=""; hdr=""
while [ \$# -gt 0 ]; do case "\$1" in -o) out="\$2"; shift ;; -H) case "\$2" in @*) hdr="\${2#@}" ;; esac; shift ;; --cacert|--max-time) shift ;; -*) ;; *) url="\$1" ;; esac; shift; done
grep -q "Bearer secret-token" "\${hdr}" || exit 22
[ -f "${T}/tower_down" ] && exit 7
case "\${url}" in *"/api/controller/"*) [ -f "${T}/old_api" ] && exit 22 ;; esac
case "\${url}" in
  *"inventories/?name=NHC%20Linux"*) echo '{"results":[{"id":5}]}' > "\${out}" ;;
  *"inventories/5/script/"*) cp "${T}/tower.json" "\${out}" ;;
  *) exit 22 ;;
esac
FAKE
chmod 755 "${T}/fakecurl"
cat >> "${T}/home/.drsm.sh" <<CONF
export ANSIBLE_TOWER_URL=https://tower.example.com/
export ANSIBLE_TOWER_INVENTORY="NHC Linux"
export ANSIBLE_TOWER_TOKEN_FILE=${T}/tower_token
export ANSIBLE_TOWER_CACHE_MINUTES=0
export ANSIBLE_TIERS="production=linux_prod dev=linux_dev"
CONF
export DRSM_CURL="${T}/fakecurl"
run -n -l
expect "tower: hosts from the inventory script" "${T}/run.log" "tw2 (linux"
expect "tower: name looked up" "${T}/curl.log" "inventories/?name=NHC%20Linux"
if grep -q "secret-token" "${T}/curl.log"; then fail "tower: token on the command line"; else pass "tower: token not on the command line"; fi
run -n -l -g dev
expect "tower: nested group tier" "${T}/run.log" "twdev1 (linux"
touch "${T}/tower_down"
run -n -l
expect "tower: last good copy when Tower is down" "${T}/run.log" "tw1 (linux"
expect "tower: warning when Tower is down" "${T}/run.log" "could not be read"
rm -f "${T}/tower_down" "${T}/tmp/var/ansible_aap_inventory.ini"
touch "${T}/tower_down"
run -n -l
expect "tower: error with no copy" "${T}/run.log" "ERROR - Ansible Automation Platform inventory"
rm -f "${T}/tower_down"
expect "aap: AAP 2.5 API path tried first" "${T}/curl.log" "/api/controller/v2/inventories/"
# AAP names, an older platform that only has /api/v2
cp "${T}/home/.drsm.sh.noans" "${T}/home/.drsm.sh"
cat >> "${T}/home/.drsm.sh" <<CONF
export ANSIBLE_AAP_URL=https://aap.example.com
export ANSIBLE_AAP_INVENTORY=5
export ANSIBLE_AAP_TOKEN_FILE=${T}/tower_token
export ANSIBLE_AAP_CACHE_MINUTES=0
export ANSIBLE_TIERS="production=linux_prod dev=linux_dev"
CONF
touch "${T}/old_api"; : > "${T}/curl.log"
run -n -l
expect "aap: inventory by ID on the /api/v2 path" "${T}/run.log" "tw1 (linux"
expect "aap: fell back to /api/v2" "${T}/curl.log" "aap.example.com/api/v2/inventories/5/script/"
DRSM_CONFIG="${T}/home/.drsm.sh" HOME="${T}/home" bash "${TOPdir}/utils/drsm_ansible_hosts.sh" > "${T}/ah.log" 2>&1
expect "aap: drsm_ansible_hosts.sh lists the tiers" "${T}/ah.log" "production: 2 hosts"
rm -f "${T}/old_api"
unset DRSM_CURL
mv "${T}/home/.drsm.sh.noans" "${T}/home/.drsm.sh"
rm -f "${T}/hosts/"*.conf
rm -rf "${T}/sites"; mv "${T}/sites.ans" "${T}/sites"

echo "== cluster/drcm plugin"
C="${T}/drcm"
mkdir -p "${C}"
me=$(hostname)
cat > "${C}/cm.cfg" <<CFG
[CM_SERVER]
tcpport = 9
log_dir = ${C}
logfile = drcm.log

[CM_NODE]
nodename = node1
hostname = ${me}
keep_alive_ip = 127.0.0.1

[CM_NODE]
nodename = node2
hostname = other.example.com
keep_alive_ip = 127.0.0.1
CFG
# drcm_server stand in: prints the cm_stat file
cat > "${C}/drcm_server" <<FAKE
#!/bin/bash
if [ "\${1}" == "--version" ]; then echo "Datareel Cluster Manager version 1.42"; exit 0; fi
cat "${C}/cm_stat.txt"
FAKE
chmod 755 "${C}/drcm_server"
# $1 == node2 Up or Down, $2 == resource lines
function cm_stat_fixture() {
    printf '\nCluster Manager Status Monitor\n\n========================= M e m b e r   S t a t u s ===========================\n\n' > "${C}/cm_stat.txt"
    printf '  node1\t%s\tUp  \t127.0.0.1\n  node2\tother.example.com\t%s\t127.0.0.1\n\n' "${me}" "${1}" >> "${C}/cm_stat.txt"
    printf '======================== R e s o u r c e   S t a t u s ========================\n\n%b\n' "${2}" >> "${C}/cm_stat.txt"
    printf '======================== C l u s t e r   H e a l t h  =========================\n\n  Cluster status: %s\n' "${3:-HEALTHY}" >> "${C}/cm_stat.txt"
}
function drcm() {
    DRSM_CM_CONFIG="${C}/cm.cfg" DRSM_DRCM_SERVER="${C}/drcm_server" DRSM_SERVICE=NONE DRSM_LINK_TIMEOUT=2 \
	"$@" bash "${TOPdir}/plugins/cluster/drcm/check.sh" > "${C}/out.txt" 2>&1
}
stamp=$(date '+%b %e %T')
printf '%s drcm_server: Node node2 is alive\n' "${stamp}" > "${C}/drcm.log"
cm_stat_fixture "Up  " '   Crontab:\tjob1\t'"${me}"'\tOK-Normal\tOct 27 20:36:56\n'
drcm env DRSM_LINK_CHECK=no
rc=$?
expect "drcm: healthy cluster" "${C}/out.txt" "cluster status is HEALTHY, 2 nodes up, 1 resources"
expect "drcm: this node found by host name" "${C}/out.txt" "DETAIL DRCM node=node1"
if [ ${rc} -eq 0 ]; then pass "drcm: healthy exits 0"; else fail "drcm: healthy exit ${rc}: $(grep -E '^(WARNING|ERROR|UNKNOWN)' "${C}/out.txt" | head -2)"; fi

cm_stat_fixture "Down" '   Crontab:\tjob1\t'"${me}"'\tOK-Backup\tOct 27 20:36:56\n' "DOWN nodes FAILEDOVER resources"
drcm env DRSM_LINK_CHECK=no
rc=$?
expect "drcm: down node is an error" "${C}/out.txt" "ERROR - $(hostname -s) cluster node node2 (127.0.0.1) is Down"
expect "drcm: failed over resource warns" "${C}/out.txt" "WARNING - $(hostname -s) cluster Crontab job1 is failed over, running on backup ${me}"
expect "drcm: failed over metric" "${C}/out.txt" "METRIC drcm_resources_failed_over=1"
if [ ${rc} -eq 2 ]; then pass "drcm: down node exits 2"; else fail "drcm: down node exit ${rc}"; fi

cm_stat_fixture "Standby" '   Crontab:\tjob1\t'"${me}"'\tOK-Backup\tOct 29 16:25:56\n' " FAILEDOVER resources"
drcm env DRSM_LINK_CHECK=no
rc=$?
expect "drcm: standby node is shown as standby" "${C}/out.txt" "WARNING - $(hostname -s) cluster node node2 is in STANDBY, its resources run on its peers"
if ! grep -q "node2 (127.0.0.1) is Down" "${C}/out.txt"; then pass "drcm: standby is not Down"; else fail "drcm: standby reported as Down"; fi
expect "drcm: resource on a peer during standby" "${C}/out.txt" "cluster Crontab job1 runs on ${me} while node2 is in standby"
expect "drcm: standby metric" "${C}/out.txt" "METRIC drcm_nodes_standby=1"
expect "drcm: standby line for the page" "${C}/out.txt" "DRCM standby|node2"
expect "drcm: node line keeps the standby state" "${C}/out.txt" "DRCM node|node2|other.example.com|Standby|127.0.0.1"
if [ ${rc} -eq 1 ]; then pass "drcm: standby is a warning"; else fail "drcm: standby exit ${rc}"; fi
drcm env DRSM_LINK_CHECK=no DRSM_STANDBY_STATE=INFO
rc=$?
if [ ${rc} -eq 0 ]; then pass "drcm: STANDBY_STATE=INFO keeps the check OK"; else fail "drcm: STANDBY_STATE=INFO exit ${rc}: $(grep -E '^(WARNING|ERROR)' "${C}/out.txt" | head -2)"; fi
cm_stat_fixture "Up  " '   Crontab:\tjob1\t'"${me}"'\tOK-Normal\tOct 27 20:36:56\n   Crontab:\tjob1\tother.example.com\tOK-Backup\tOct 28 01:00:00\n' "FAILEDOVER resources"
drcm env DRSM_LINK_CHECK=no
expect "drcm: one resource on two owners is a split cluster" "${C}/out.txt" "split cluster, Crontab job1 on ${me} and other.example.com"

cm_stat_fixture "Up  " ""
{
    printf '%s drcm_server: Node node2 failed keep alive check\n' "${stamp}" "${stamp}" "${stamp}"
    printf '%s drcm_server: Node node2 is dead, signaling cluster resource failover to active nodes\n' "${stamp}"
    printf '%s drcm_server: ERROR - All peers unreachable and the isolation check failed, this node is isolated, stopping its resources\n' "${stamp}"
    printf 'Jan  1 00:00:00 drcm_server: Node node2 is alive\n'
} > "${C}/drcm.log"
drcm env DRSM_EVENT_MINUTES=10 DRSM_KEEPALIVE_STALE=60
expect "drcm: missed keep alives" "${C}/out.txt" "WARNING - $(hostname -s) 3 missed cluster keep alives in the last 10 minutes"
expect "drcm: failover events" "${C}/out.txt" "cluster failover events in the last 10 minutes"
expect "drcm: isolated node is an error" "${C}/out.txt" "this node is isolated from the cluster since"
expect "drcm: stale keep alive" "${C}/out.txt" "last keep alive from node2 was"
expect "drcm: closed peer port is a link error" "${C}/out.txt" "cluster link to node2 at 127.0.0.1:9 does not connect"
expect "drcm: cluster name from the node names" "${C}/out.txt" "DRCM cluster|node1+node2"
expect "drcm: link line for the page" "${C}/out.txt" "DRCM link|node2|FAIL"
if grep -qE '^DRCM strip\|node2\|[0-9]+\|300\|[omdi.]{287}[mi]$' "${C}/out.txt"; then pass "drcm: strip ends with the missed keep alives"; else fail "drcm: strip: $(grep '^DRCM strip' "${C}/out.txt" | rev | cut -c1-20)"; fi
expect "drcm: dropout event for the page" "${C}/out.txt" "|miss|Node node2 failed keep alive check"
expect "drcm: per peer missed count" "${C}/out.txt" 'METRIC drcm_keepalive_missed{peer="node2"}=3'
printf '%s drcm_server: A peer is reachable again, this node is no longer isolated, resuming its resources\n' "${stamp}" >> "${C}/drcm.log"
drcm env DRSM_LINK_CHECK=no
if ! grep -q "this node is isolated from" "${C}/out.txt"; then pass "drcm: isolation cleared by the log"; else fail "drcm: still isolated after the resume line"; fi
printf '%s drcm_server: Node node2 is dead, signaling cluster resource failover to active nodes\n' "${stamp}" > "${C}/drcm.log"
drcm env DRSM_LINK_CHECK=no
if grep -qE '^DRCM strip\|node2\|[0-9]+\|300\|\.{287}d$' "${C}/out.txt"; then pass "drcm: strip marks the peer down"; else fail "drcm: down strip: $(grep '^DRCM strip' "${C}/out.txt" | rev | cut -c1-20)"; fi
printf '%s drcm_server: Standby requested, stopping all resources on this node so peers can take them over\n%s drcm_server: Node node2 is alive\n' "${stamp}" "${stamp}" > "${C}/drcm.log"
drcm env DRSM_LINK_CHECK=no
if grep -qE '^DRCM strip\|node2\|[0-9]+\|300\|\.{287}s$' "${C}/out.txt"; then pass "drcm: strip marks this node in standby"; else fail "drcm: standby strip: $(grep '^DRCM strip' "${C}/out.txt" | rev | cut -c1-20)"; fi
expect "drcm: standby event for the page" "${C}/out.txt" "|standby|Standby requested"
if ! grep -q "cluster failover events" "${C}/out.txt"; then pass "drcm: standby is not a failover event"; else fail "drcm: standby counted as failover"; fi

printf 'Oct 28 22:57:42 drcm_client: ERROR - CM config file load error.\n' > "${C}/cm_stat.txt"
drcm env DRSM_LINK_CHECK=no
expect "drcm: no auth key access is unknown" "${C}/out.txt" "UNKNOWN - $(hostname -s) $(whoami) cannot read the DRCM auth key"

# DRSM_CONFIG names the config in place of ~/.drsm.sh, for a second
# install in the same account
mkdir -p "${T}/home2"
cp "${T}/home/.drsm.sh" "${T}/drsm2.sh"
if HOME="${T}/home2" DRSM_CONFIG="${T}/drsm2.sh" bash "${TOPdir}/bin/drsm_run.sh" -l > "${T}/run2.log" 2>&1 && ! grep -q "Missing base config" "${T}/run2.log"; then
    pass "DRSM_CONFIG used when ~/.drsm.sh is missing"
else
    fail "DRSM_CONFIG not used: $(head -2 "${T}/run2.log")"
fi
if HOME="${T}/home2" bash "${TOPdir}/bin/drsm_run.sh" -l 2>&1 | grep -q "Missing base config"; then
    pass "no config without DRSM_CONFIG"
else
    fail "a config was found without DRSM_CONFIG"
fi

echo ""
if [ ${failures} -eq 0 ]; then echo "All tests passed"; exit 0; fi
echo "${failures} test(s) failed"
exit 1
# ----------------------------------------------------------- 
# ******************************* 
# ********* End of File ********* 
# ******************************* 
