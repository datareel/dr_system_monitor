#!/bin/bash
# -----------------------------------------------------------
# BASH Script
# Operating System(s): RHEL/CENTOS
# Run Level(s): 3, 5
# Shell: BASH shell
# Original Author(s): DataReel Software Development
# File Creation Date: 11/26/2026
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
# Tests for the host status (STATUS= in host files): standby, powered
# off and decommissioned hosts in bin/drsm_run.sh, offline hosts, agent
# hosts that stop reporting, bin/purge.sh keeping decommissioned hosts,
# utils/drsm_host_status.sh, and the dashboard pages for them. Runs
# without root, a Web server, or SSH.
#
# Usage: [KEEP=1] tests/host_status_test.sh   (KEEP=1 keeps the temp tree)
#
# -----------------------------------------------------------
TOPdir=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
if [ "${KEEP}" == "" ]; then trap 'rm -rf "${T}"' EXIT; else echo "Temp tree ${T}"; fi
failures=0

function pass() { echo "PASS - $*"; }
function fail() { echo "FAIL - $*"; failures=$((failures + 1)); }
function expect() {
    # $1 == description, $2 == file, $3 == fixed string that must be in it
    if grep -qF -- "${3}" "${2}" 2> /dev/null; then pass "${1}"; else fail "${1}: '${3}' not in ${2}"; fi
}
function reject() {
    # $1 == description, $2 == file, $3 == fixed string that must not be in it
    if grep -qF -- "${3}" "${2}" 2> /dev/null; then fail "${1}: '${3}' in ${2}"; else pass "${1}"; fi
}

W="${T}/www"
R="${W}/reports"
RPT="${T}/lra_reports"
mkdir -p "${T}/home" "${W}/config" "${T}/hosts" "${RPT}" "${T}/fake" "${T}/remote"
cp -r "${TOPdir}/www/php" "${TOPdir}/www/css" "${TOPdir}/www/js" "${TOPdir}/www/images" "${W}/"
cat > "${T}/home/.drsm.sh" <<CONF
export SITEID="DRSMTEST"
export WWWdir=${W}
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
export REPORTSfile_age=3
export DRSM_SSH_TRIES=1
CONF

# ssh stand in: hosts named down* do not answer, others run the command
# in the fake remote home
cat > "${T}/fakessh" <<FAKE
#!/bin/bash
while [ "\${1:0:1}" == "-" ]; do if [ "\${1}" == "-o" ]; then shift; fi; shift; done
case "\${1}" in down*) exit 255 ;; esac
shift
cd "${T}/remote" && HOME="${T}/remote" bash -c "\$*"
FAKE
chmod 755 "${T}/fakessh"
export DRSM_SSH="${T}/fakessh"
printf '#!/bin/bash\ncat > /dev/null\necho "$@" >> %s/fake/mail.log\n' "${T}" > "${T}/fake/mail"
chmod 755 "${T}/fake/mail"
printf 'export EMAILlist="ops@example.com"\nexport TEXTlist=""\n' > "${T}/alert.email.list"

# Alerts on, with a fake mail command
function run() { HOME="${T}/home" MAILcmd="${T}/fake/mail" bash "${TOPdir}/bin/drsm_run.sh" "$@" > "${T}/run.log" 2>&1; }
function hs() { HOME="${T}/home" bash "${TOPdir}/utils/drsm_host_status.sh" "$@" > "${T}/hs.log" 2>&1; }
now=$(date +%s)

printf 'PROBES=""\nCOLLECTOR=local\nPLUGINS="core/load"\n' > "${T}/hosts/_defaults.conf"

echo "== active host errors alert as before"
printf 'DESCRIPTION="Active"\ncore_load_CRIT=-1\n' > "${T}/hosts/act1.conf"
run
rc=$?
expect "active error in the errors report" "${R}/system_health_report_errors.txt" "ERROR - "
expect "active error sent an alert" "${T}/fake/mail.log" "ALERT"
if [ ${rc} -eq 2 ]; then pass "active error exits 2"; else fail "active error exit ${rc}, expected 2"; fi
expect "STATUS header" "${R}/systems/act1/act1_report.txt" "STATUS:active"
expect "OFFLINE_HOURS header" "${R}/systems/act1/act1_report.txt" "OFFLINE_HOURS:4"
expect "status in status.json" "${R}/systems/act1/status.json" '"status":"active"'
if [ ! -f "${R}/systems/act1/status.log" ]; then pass "active host gets no status.log"; else fail "active host has a status.log"; fi
rm -f "${T}/hosts/act1.conf" "${T}/fake/mail.log"
rm -rf "${R}/systems/act1" "${T}/tmp/var"

echo "== standby"
printf 'DESCRIPTION="Spare"\ncore_load_CRIT=-1\nSTATUS=standby\nSTATUS_NOTE="cold spare"\n' > "${T}/hosts/sb1.conf"
run -e
rc=$?
S="${R}/systems/sb1/sb1_report.txt"
expect "standby checks still run" "${S}" "=== core/load [ERROR]"
expect "standby info line" "${S}" "INFO - sb1 is in standby for 0m: cold spare"
expect "standby STATUS header" "${S}" "STATUS:standby"
expect "standby STATUS_SINCE header" "${S}" "STATUS_SINCE:"
expect "standby logged in status.log" "${R}/systems/sb1/status.log" $'\tstandby\tcold spare'
expect "standby metrics history written" "${R}/systems/sb1/metrics_history.tsv" "load"
reject "standby not in the errors report" "${R}/system_health_report_errors.txt" "sb1"
expect "errors report is clean" "${R}/system_health_report_errors.txt" "did not report any WARNINGS or ERRORS"
expect "-e status report lists standby hosts" "${R}/system_health_report.txt" "INFO - Hosts in standby or powered off mode, no alerts:"
expect "-e status report has the standby time" "${R}/system_health_report.txt" "INFO - sb1 is in standby for"
reject "standby error never in the group report" "${R}/system_health_report.txt" "ERROR - "
if [ ${rc} -eq 0 ]; then pass "standby error exits 0"; else fail "standby error exit ${rc}"; fi
reject "standby sends no alert" "${T}/fake/mail.log" "ALERT"
expect "-e status mail still sent" "${T}/fake/mail.log" "Status Report"
lines=$(wc -l < "${R}/systems/sb1/status.log")
run -n
if [ "$(wc -l < "${R}/systems/sb1/status.log")" -eq "${lines}" ]; then pass "status.log line only on a change"; else fail "status.log grew without a change"; fi
# Standby for 3 days 4 hours
printf '%s\tstandby\tcold spare\n' "$((now - 3 * 86400 - 4 * 3600 - 60))" > "${R}/systems/sb1/status.log"
run -n
expect "standby time as 3d 4h" "${S}" "INFO - sb1 is in standby for 3d 4h: cold spare"
rm -f "${T}/fake/mail.log"

echo "== standby connect failure does not alert"
printf 'COLLECTOR=ssh\nSTATUS=standby\n' > "${T}/hosts/downsb.conf"
run
rc=$?
expect "standby offline host reported" "${R}/systems/downsb/downsb_report.txt" "cannot connect to downsb"
expect "standby offline in status.json" "${R}/systems/downsb/status.json" '"offline":"connect"'
if [ ${rc} -eq 0 ]; then pass "standby connect failure exits 0"; else fail "standby connect failure exit ${rc}"; fi
reject "standby connect failure sends no alert" "${T}/fake/mail.log" "ALERT"
rm -f "${T}/hosts/downsb.conf" "${T}/hosts/sb1.conf"

echo "== active host offline, connect failure alerts as before"
rm -rf "${T}/tmp/var"
printf 'COLLECTOR=ssh\n' > "${T}/hosts/down1.conf"
run
rc=$?
expect "connect failure is an error" "${R}/systems/down1/down1_report.txt" "ERROR - System report script cannot connect to down1"
expect "offline reason in status.json" "${R}/systems/down1/status.json" '"offline":"connect"'
if [ ${rc} -eq 2 ]; then pass "active connect failure exits 2"; else fail "active connect failure exit ${rc}"; fi
expect "active connect failure alerts" "${T}/fake/mail.log" "ALERT"
rm -f "${T}/hosts/down1.conf" "${T}/fake/mail.log"
rm -rf "${R}/systems/down1" "${R}/systems/downsb" "${T}/tmp/var"

echo "== powered off: off"
printf 'COLLECTOR=ssh\nSTATUS=poweredoff\n' > "${T}/hosts/downpo.conf"
run
rc=$?
P="${R}/systems/downpo/downpo_report.txt"
expect "powered off off: days line" "${P}" "INFO - downpo is powered off for 0 days"
reject "powered off off: no connect error" "${P}" "cannot connect"
reject "powered off off: no plugin sections" "${P}" "=== "
expect "powered off off: power in status.json" "${R}/systems/downpo/status.json" '"power":"off"'
expect "powered off logged" "${R}/systems/downpo/status.log" $'\tpoweredoff\t'
expect "powered off off logged" "${R}/systems/downpo/status.log" $'\toff\t'
if [ ${rc} -eq 0 ]; then pass "powered off host exits 0"; else fail "powered off host exit ${rc}"; fi
reject "powered off host sends no alert" "${T}/fake/mail.log" "ALERT"
if [ ! -s "${R}/systems/downpo/metrics_history.tsv" ]; then pass "powered off off: no metrics history"; else fail "powered off off wrote metrics history"; fi
# 15 and 31 days off
printf '%s\tpoweredoff\tlab\n' "$((now - 15 * 86400 - 60))" > "${R}/systems/downpo/status.log"
run
rc=$?
expect "15 days off is a warning" "${P}" "WARNING - downpo has been powered off for 15 days and is not patched."
reject "15 days off: not in the errors report" "${R}/system_health_report_errors.txt" "downpo"
printf '%s\tpoweredoff\tlab\n' "$((now - 31 * 86400 - 60))" > "${R}/systems/downpo/status.log"
run
rc=$?
expect "31 days off is an error" "${P}" "ERROR - downpo has been powered off for 31 days and is not patched."
if [ ${rc} -eq 0 ]; then pass "31 days off exits 0, no alert"; else fail "31 days off exit ${rc}"; fi
reject "31 days off sends no alert" "${T}/fake/mail.log" "ALERT"
expect "31 days off in the group report as info" "${R}/system_health_report.txt" "INFO - downpo has been powered off for 31 days"
# Site and host settings for the days
printf 'POWEREDOFF_ERROR_DAYS=40\n' >> "${T}/hosts/downpo.conf"
run -n
expect "host file POWEREDOFF_ERROR_DAYS" "${P}" "WARNING - downpo has been powered off for 31 days"
rm -f "${T}/hosts/downpo.conf"

echo "== powered off: on"
printf 'STATUS=poweredoff\ncore_load_CRIT=-1\n' > "${T}/hosts/po1.conf"
mkdir -p "${R}/systems/po1"
printf '%s\tpoweredoff\tlab\n%s\toff\t\n' "$((now - 20 * 86400))" "$((now - 20 * 86400))" > "${R}/systems/po1/status.log"
run
rc=$?
P1="${R}/systems/po1/po1_report.txt"
expect "powered off on: checks run" "${P1}" "=== core/load [ERROR]"
expect "powered off on: back on line" "${P1}" "INFO - po1 is back on, powered off mode"
expect "powered off on logged" "${R}/systems/po1/status.log" $'\ton\t'
expect "powered off on: metrics history" "${R}/systems/po1/metrics_history.tsv" "load"
expect "powered off on: last_on kept" "${R}/systems/po1/status.json" '"last_on":'
if [ ${rc} -eq 0 ]; then pass "powered off on exits 0, no alert"; else fail "powered off on exit ${rc}"; fi
reject "powered off on sends no alert" "${T}/fake/mail.log" "ALERT"
printf 'POWEREDOFF_ALERTS=yes\n' >> "${T}/hosts/po1.conf"
run
rc=$?
if [ ${rc} -eq 2 ]; then pass "POWEREDOFF_ALERTS=yes alerts while on"; else fail "POWEREDOFF_ALERTS=yes exit ${rc}, expected 2"; fi
expect "POWEREDOFF_ALERTS=yes alert sent" "${T}/fake/mail.log" "ALERT"
rm -f "${T}/hosts/po1.conf" "${T}/fake/mail.log"
rm -rf "${R}/systems/po1" "${R}/systems/downpo" "${T}/tmp/var"

echo "== agent host not reporting"
fixture="${TOPdir}/tests/fixtures/web1_linux_report_agent.txt"
function agent_report() { sed "s/^ETIME: .*/ETIME: ${2}/; s/web1/${1}/g" "${fixture}" > "${RPT}/${1}_linux_report_agent.txt"; }
printf 'PLATFORM=linux\nCOLLECTOR=lra\nLRA_REPORTS_DIR=%s\nPLUGINS="linux/checkin linux/resources"\nSTATUS=standby\n' "${RPT}" > "${T}/hosts/ag1.conf"
agent_report ag1 "${now}"
run -n
A="${R}/systems/ag1/ag1_report.txt"
expect "fresh agent report: plugins run" "${A}" "=== linux/checkin [OK]"
agent_report ag1 "$((now - 4 * 3600 - 600))"
run -n
expect "old agent report: not reporting line" "${A}" "is not reporting, agent report missing for 4h 10m"
reject "old agent report: no linux plugins" "${A}" "=== linux/"
expect "old agent report: offline in status.json" "${R}/systems/ag1/status.json" '"offline":"agent"'
expect "old agent report: agent time kept" "${R}/systems/ag1/status.json" "\"agent_time\":$((now - 4 * 3600 - 600))"
expect "old agent report: age metric kept" "${A}" "METRIC lra_report_age_seconds="
rm -f "${RPT}/ag1_linux_report_agent.txt"
run -n
expect "missing agent report: not reporting line" "${A}" "is not reporting, agent report missing for 4h"
reject "missing agent report: no linux plugins" "${A}" "=== linux/"
agent_report ag1 "$((now - 3 * 3600))"
run -n
expect "agent report under OFFLINE_HOURS: plugins run" "${A}" "=== linux/checkin ["
printf 'OFFLINE_HOURS=2\n' >> "${T}/hosts/ag1.conf"
run -n
expect "host file OFFLINE_HOURS=2" "${A}" "is not reporting, agent report missing for 3h"
expect "OFFLINE_HOURS header from the host file" "${A}" "OFFLINE_HOURS:2"
# A new agent host that never reported is left to the checkin plugin
printf 'PLATFORM=linux\nCOLLECTOR=lra\nLRA_REPORTS_DIR=%s\nPLUGINS="linux/checkin"\nSTATUS=standby\n' "${RPT}" > "${T}/hosts/new1.conf"
run -n
expect "never reported: checkin plugin runs" "${R}/systems/new1/new1_report.txt" "=== linux/checkin [ERROR]"
rm -f "${T}/hosts/new1.conf"
rm -rf "${R}/systems/new1"
# An active agent host that stops reporting alerts like any active error
rm -rf "${T}/tmp/var"
rm -f "${T}/fake/mail.log"
run
expect "standby agent not reporting sends no alert" "${T}/run.log" "All systems check good"
printf 'PLATFORM=linux\nCOLLECTOR=lra\nLRA_REPORTS_DIR=%s\nPLUGINS="linux/checkin linux/resources"\n' "${RPT}" > "${T}/hosts/ag3.conf"
agent_report ag3 "$((now - 5 * 3600))"
run
rc=$?
expect "active agent: not reporting is an error" "${R}/systems/ag3/ag3_report.txt" "ERROR - ag3 is not reporting, agent report missing for 5h"
reject "active agent: no linux plugins" "${R}/systems/ag3/ag3_report.txt" "=== linux/"
if [ ${rc} -eq 2 ]; then pass "active agent not reporting exits 2"; else fail "active agent not reporting exit ${rc}, expected 2"; fi
expect "active agent not reporting alerts" "${T}/fake/mail.log" "ALERT"
printf 'OFFLINE_HOURS=12\n' >> "${T}/hosts/ag3.conf"
run -n
expect "larger OFFLINE_HOURS for a host off overnight: plugins run" "${R}/systems/ag3/ag3_report.txt" "=== linux/checkin ["
rm -f "${T}/hosts/ag3.conf" "${T}/fake/mail.log" "${RPT}/ag3_linux_report_agent.txt"
rm -rf "${R}/systems/ag3" "${T}/tmp/var"

echo "== decommissioned"
mkdir -p "${R}/systems/old2/archive"
printf 'ETIME:%s\nHOSTNAME:old2\n' "$((now - 86400))" > "${R}/systems/old2/old2_report.txt"
printf 'STATUS=decommissioned\nSTATUS_NOTE="retired"\n' > "${T}/hosts/old2.conf"
before=$(md5sum < "${R}/systems/old2/old2_report.txt")
run
if [ "$(md5sum < "${R}/systems/old2/old2_report.txt")" == "${before}" ]; then pass "decommissioned report not rewritten"; else fail "decommissioned report was rewritten"; fi
expect "decommissioned log line" "${T}/run.log" "INFO - old2 is decommissioned"
expect "decommissioned logged in status.log" "${R}/systems/old2/status.log" $'\tdecommissioned\tretired'
reject "decommissioned not in the group report" "${R}/system_health_report.txt" "old2"
# An agent host that sends a report after it was decommissioned
printf 'PLATFORM=linux\nCOLLECTOR=lra\nLRA_REPORTS_DIR=%s\nSTATUS=decommissioned\n' "${RPT}" > "${T}/hosts/ag2.conf"
mkdir -p "${R}/systems/ag2"
printf 'ETIME:%s\nHOSTNAME:ag2\nCOLLECTOR:lra\n' "$((now - 2 * 86400))" > "${R}/systems/ag2/ag2_report.txt"
printf '%s\tdecommissioned\tgone\n' "$((now - 86400))" > "${R}/systems/ag2/status.log"
agent_report ag2 "${now}"
run -n
expect "agent reported again noted in the log" "${T}/run.log" "ag2 reported again after it was decommissioned"
expect "agent reported again noted for the dashboard" "${R}/systems/ag2/agent_after_decommission" "${now}"
reject "agent reported again: no report written" "${R}/systems/ag2/status.json" "status"
rm -f "${T}/hosts/ag2.conf"

echo "== purge keeps decommissioned hosts and status.log"
mkdir -p "${R}/systems/act2/archive" "${R}/systems/.decommissioned/gone_20260101/archive"
for f in "${R}/systems/act2/archive/act2_report_1.txt" "${R}/systems/old2/archive/old2_report_1.txt" \
    "${R}/systems/.decommissioned/gone_20260101/archive/gone_report_1.txt" "${R}/systems/act2/status.log"; do
    echo "x" > "${f}"
    touch -d "10 days ago" "${f}"
done
touch -d "10 days ago" "${R}/systems/old2/status.log"
HOME="${T}/home" bash "${TOPdir}/bin/purge.sh" > "${T}/purge.log" 2>&1
if [ ! -f "${R}/systems/act2/archive/act2_report_1.txt" ]; then pass "purge removes old active reports"; else fail "purge kept old active reports"; fi
if [ -f "${R}/systems/old2/archive/old2_report_1.txt" ]; then pass "purge keeps decommissioned reports"; else fail "purge removed decommissioned reports"; fi
if [ -f "${R}/systems/.decommissioned/gone_20260101/archive/gone_report_1.txt" ]; then pass "purge keeps systems/.decommissioned"; else fail "purge removed systems/.decommissioned"; fi
if [ -f "${R}/systems/act2/status.log" ]; then pass "purge never removes status.log"; else fail "purge removed a status.log"; fi
rm -rf "${R}/systems/act2"

echo "== drsm_host_status.sh"
printf 'DESCRIPTION="Box three"\n' > "${T}/hosts/box3.conf"
run -n
hs box3
expect "show: status" "${T}/hs.log" "Status:      active, no status.log yet"
cp "${T}/hosts/box3.conf" "${T}/box3.before"
hs --note "summer" box3 standby
expect "dry run says so" "${T}/hs.log" "Dry run, add --apply"
if cmp -s "${T}/hosts/box3.conf" "${T}/box3.before" && [ ! -f "${R}/systems/box3/status.log" ]; then pass "dry run changes nothing"; else fail "dry run changed files"; fi
hs bogus
expect "unknown host has no host file" "${T}/hs.log" "Host file:   none"
hs box3 sleeping
expect "bad status refused" "${T}/hs.log" "is not a status"
hs --apply --note "summer" box3 standby
expect "apply sets STATUS" "${T}/hosts/box3.conf" "STATUS=standby"
expect "apply logs the status" "${R}/systems/box3/status.log" $'\tstandby\tsummer'
if ls "${T}/hosts/removed/box3.conf."* > /dev/null 2>&1; then pass "host file backed up to removed/"; else fail "no host file backup"; fi
run -n
if [ "$(grep -c standby "${R}/systems/box3/status.log")" -eq 1 ]; then pass "runner adds no second line after the util"; else fail "runner logged the status again"; fi
hs box3
expect "show: standby since" "${T}/hs.log" "Status:      standby since"
hs --apply box3 decommissioned
expect "decommission sets STATUS" "${T}/hosts/box3.conf" "STATUS=decommissioned"
hs --apply --reuse box3 active
expect "reuse sets active" "${T}/hosts/box3.conf" "STATUS=active"
expect "reuse logs reused" "${R}/systems/box3/status.log" $'\treused\t'
run -n
expect "reused host runs again in the same folder" "${R}/systems/box3/box3_report.txt" "STATUS:active"
if [ -s "${R}/systems/box3/metrics_history.tsv" ] && [ -f "${R}/systems/box3/archive/$(ls "${R}/systems/box3/archive" | head -1)" ]; then pass "reused host keeps its metrics history"; else fail "reused host lost its metrics history"; fi
hs --apply box3 decommissioned
hs --apply --fresh box3 active
d=$(ls -d "${R}/systems/.decommissioned/box3_"* 2> /dev/null | head -1)
if [ -d "${d}" ] && [ -f "${d}/metrics_history.tsv" ]; then pass "fresh moves the old folder to .decommissioned"; else fail "fresh did not move the old folder"; fi
expect "fresh starts a new status.log" "${R}/systems/box3/status.log" $'\tactive\tfresh start'
if [ ! -f "${R}/systems/box3/metrics_history.tsv" ]; then pass "fresh starts a new history"; else fail "fresh kept the history"; fi
# Reuse with the history of another site
mkdir -p "${T}/sites/acme"
printf 'NAME="HQ"\n' > "${T}/sites/acme/hq.site"
O="${R}/orgs/acme/hq/systems/box4"
mkdir -p "${O}/archive"
printf '%s\tload_1m=0.5\n' "$((now - 86400))" > "${O}/metrics_history.tsv"
printf '%s\tdecommissioned\tmoved\n' "$((now - 3600))" > "${O}/status.log"
echo "old" > "${O}/archive/box4_report_20260101_000000.txt"
echo "old" > "${O}/box4_report.txt"
printf 'DESCRIPTION="Box four"\n' > "${T}/hosts/box4.conf"
hs --reuse --from acme/hq/box4 box4 active
if [ -d "${O}" ] && [ ! -d "${R}/systems/box4" ]; then pass "reuse --from dry run moves nothing"; else fail "reuse --from dry run moved files"; fi
hs --apply --reuse --from acme/hq/box4 box4 active
expect "reuse --from moves the history" "${R}/systems/box4/metrics_history.tsv" "load_1m=0.5"
expect "reuse --from moves status.log" "${R}/systems/box4/status.log" $'\tdecommissioned\tmoved'
expect "reuse --from logs reused" "${R}/systems/box4/status.log" $'\treused\t'
if [ -f "${R}/systems/box4/archive/box4_report_20260101_000000.txt" ]; then pass "reuse --from moves the archive"; else fail "reuse --from did not move the archive"; fi
if [ ! -d "${O}" ] && ls -d "${R}/orgs/acme/hq/systems/.decommissioned/box4_"* > /dev/null 2>&1; then pass "reuse --from moves the rest aside"; else fail "reuse --from left the old folder"; fi
rm -rf "${T}/sites" "${R}/orgs"

echo "== preflight lists hosts by status"
printf 'STATUS=poweredoff\n' > "${T}/hosts/po2.conf"
mkdir -p "${R}/systems/po2"
printf '{"host":"po2","group":"production","time":%s,"status":"poweredoff","offline":"connect","power":"off","status_since":%s,"plugins":[]}\n' "${now}" "$((now - 40 * 86400))" > "${R}/systems/po2/status.json"
HOME="${T}/home" bash "${TOPdir}/utils/drsm_preflight.sh" > "${T}/pre.log" 2>&1
expect "preflight lists standby hosts" "${T}/pre.log" "status standby: 1 (ag1)"
expect "preflight lists powered off hosts" "${T}/pre.log" "status poweredoff: 1 (po2)"
expect "preflight warns for 30+ days off" "${T}/pre.log" "WARN  po2 has been powered off for 40 days and is not patched"
rm -f "${T}/hosts/po2.conf"

echo "== dashboard"
cat > "${W}/config/drsm.php" <<PHPCONF
<?php
\$WWWdir = '${W}';
\$WWWvpath = '/drsm/dashboard';
\$REPORTdir = '${W}/reports';
\$REPORTvpath = '/drsm/dashboard/reports';
\$REPORTarchive = '${W}/reports/archive';
\$REPORTarchivevpath = '/drsm/dashboard/reports/archive';
\$CONFIGdir = '${W}/config';
\$SITEincludes = '${W}/site';
\$PAGElayout = 'cards';
?>
PHPCONF
function render() {
    # $1 == page, $2 == query string, $3 == optional cookie string
    (cd "${W}/php" && php -d error_reporting=-1 -d display_errors=stderr -r '
      parse_str($argv[2], $_GET);
      if(isset($argv[3])) parse_str($argv[3], $_COOKIE);
      include $argv[1];' "$1" "$2" ${3:+"$3"} > "${T}/page.html" 2> "${T}/page.err")
    if [ -s "${T}/page.err" ]; then fail "$1?$2 PHP messages: $(head -3 "${T}/page.err")"; else pass "$1?$2 renders without PHP messages"; fi
}
P="${T}/page.html"
# A standby host in error, a host that stopped reporting 5 hours ago
printf 'STATUS=standby\ncore_load_CRIT=-1\n' > "${T}/hosts/sb2.conf"
printf 'DESCRIPTION="Quiet"\n' > "${T}/hosts/q1.conf"
run -n
mkdir -p "${R}/systems/late1"
printf 'ETIME:%s\nHOSTNAME:late1\nGROUP:production\nOFFLINE_HOURS:4\n=== core/load [OK] 0s ===\nINFO - fine\n' "$((now - 5 * 3600))" > "${R}/systems/late1/late1_report.txt"
render index.php ""
expect "standby badge" "${P}" '<span class="hstatus standby"'
expect "offline host shown offline" "${P}" "Offline</span>"
expect "standby count" "${P}" '<span class="kpi-label">Standby</span>'
reject "decommissioned hidden by default" "${P}" ">old2</"
expect "decommissioned toggle" "${P}" "Show decommissioned (2)"
render index.php "decom=1"
expect "decommissioned shown with the toggle" "${P}" ">old2</"
expect "decommissioned state" "${P}" 'Decommissioned on '
render index.php "" "drsm_decom=1"
expect "decommissioned toggle kept in the cookie" "${P}" "Hide decommissioned"
render heatmap.php ""
reject "heat map hides decommissioned" "${P}" ">old2<"
render reports.php ""
reject "host list hides decommissioned" "${P}" ">old2<"
render readreport.php "n=old2"
expect "decommissioned banner" "${P}" "Decommissioned on "
expect "decommissioned banner note" "${P}" ": retired"
render readreport.php "n=ag2"
expect "reported again note" "${P}" "ag2 reported again after it was decommissioned"
render readreport.php "n=late1"
expect "offline after OFFLINE_HOURS" "${P}" "Offline, no report for 5h"
render readreport.php "n=sb2"
expect "standby banner" "${P}" "In standby for"
render host_status.php "n=late1"
expect "host_status.php offline" "${P}" '"state":"OFFLINE"'
render host_status.php "n=ag1"
expect "host_status.php agent age for an agent not reporting" "${P}" '"agent_age_secs":'
render trends.php "h=box3"
render orgs.php ""
# Reports at 2 hours: stale, not offline
printf 'ETIME:%s\nHOSTNAME:late1\nGROUP:production\n=== core/load [OK] 0s ===\nINFO - fine\n' "$((now - 2 * 3600))" > "${R}/systems/late1/late1_report.txt"
render readreport.php "n=late1"
expect "stale before OFFLINE_HOURS" "${P}" "Last report is over"
reject "not offline before OFFLINE_HOURS" "${P}" "Offline, "
# Trend markers
mkdir -p "${R}/systems/tr1"
printf 'ETIME:%s\nHOSTNAME:tr1\n=== core/load [OK] 0s ===\nINFO - fine\n' "${now}" > "${R}/systems/tr1/tr1_report.txt"
: > "${R}/systems/tr1/metrics_history.tsv"
for i in 10 9 8 7 3 2 1; do printf '%s\tcpu_used_pct=20\tmem_used_pct=40\n' "$((now - i * 86400))" >> "${R}/systems/tr1/metrics_history.tsv"; done
printf '%s\tdecommissioned\told\n%s\treused\tnew rack\n' "$((now - 6 * 86400))" "$((now - 4 * 86400))" > "${R}/systems/tr1/status.log"
render trends.php "h=tr1"
expect "trend marker for the decommission" "${P}" '<g class="mark decommissioned">'
expect "trend marker for the reuse" "${P}" '<g class="mark reused">'

echo ""
if [ ${failures} -eq 0 ]; then echo "All tests passed"; exit 0; fi
echo "${failures} test(s) failed"
exit 1
# -----------------------------------------------------------
# *******************************
# ********* End of File *********
# *******************************
