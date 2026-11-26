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
# Show or set a host's status: active, standby, poweredoff or
# decommissioned (see PLUGINS.md "Host status"). Dry run unless --apply.
#
# Usage: drsm_host_status.sh [org/site/]host
#        drsm_host_status.sh [--apply] [--note "text"] [org/site/]host <status>
#        drsm_host_status.sh [--apply] [--note "text"] --reuse [--from org/site/host] [org/site/]host active
#        drsm_host_status.sh [--apply] [--note "text"] --fresh [org/site/]host active
#   host            Host file name in ${HOSTSdir} without .conf, or the
#                   HOST= value inside it. Use org/site/host when two
#                   sites have a host with that name. With no status,
#                   shows the host's status and since when.
#   status          active, standby, poweredoff or decommissioned:
#                   sets STATUS= in the host file and adds a line to
#                   systems/<host>/status.log
#   --apply         Make the change, default is to show what would change
#   --note "text"   Note kept in status.log, shown on the dashboard
#   --reuse         A decommissioned host name used again: logs reused
#                   and keeps the same reports folder and metrics history
#   --from o/s/host With --reuse, move the metrics history, archive and
#                   status.log from that host folder of another site
#                   (the host moved sites); what is left of that folder
#                   moves to its site's systems/.decommissioned/
#   --fresh         A new host with an old name: move the old reports
#                   folder aside to systems/.decommissioned/<host>_<date>/
#                   and start a new one. Nothing is deleted.
#
# The host file is saved to ${HOSTSdir}/removed/ before it is changed.
# drsm_run.sh never changes host files; it adds a status.log line when
# the host file's STATUS differs from the last one, so a host file
# edited by hand works too.
#
# -----------------------------------------------------------
if [ "${BASEdir}" == "" ]; then export BASEdir="${HOME}/drsm"; fi
if [ -f "${DRSM_CONFIG:-${HOME}/.drsm.sh}" ]; then CONFIG_FILE="${DRSM_CONFIG:-${HOME}/.drsm.sh}"; else CONFIG_FILE="${BASEdir}/etc/drsm.sh"; fi
if [ ! -f "${CONFIG_FILE}" ]; then echo "ERROR - Missing base config ${CONFIG_FILE}"; exit 1; fi
# shellcheck source=etc/drsm.sh
source "${CONFIG_FILE}"
# shellcheck source=lib/drsm_conf.sh
source "${DRSMHOME}/lib/drsm_conf.sh"
# shellcheck source=lib/drsm_sites.sh
source "${DRSMHOME}/lib/drsm_sites.sh"
# shellcheck source=lib/drsm_status.sh
source "${DRSMHOME}/lib/drsm_status.sh"

apply="0"
note=""
reuse="0"
fresh="0"
from=""
name=""
want=""
function usage() { sed -n '/^# Usage:/,/^#                   and start a new one/p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
while [ $# -gt 0 ]; do
    case "${1}" in
	--apply) apply="1" ;;
	--note) if [ $# -lt 2 ]; then usage; fi; note="${2}"; shift ;;
	--reuse) reuse="1" ;;
	--fresh) fresh="1" ;;
	--from) if [ $# -lt 2 ]; then usage; fi; from="${2}"; shift ;;
	-*) usage ;;
	*)
	    if [ "${name}" == "" ]; then name="${1}"
	    elif [ "${want}" == "" ]; then want="${1,,}"
	    else usage; fi
	    ;;
    esac
    shift
done
if [ "${name}" == "" ]; then usage; fi
if [ "${reuse}" == "1" ] && [ "${fresh}" == "1" ]; then echo "ERROR - Use --reuse or --fresh, not both"; exit 1; fi
if [ "${from}" != "" ] && [ "${reuse}" == "0" ]; then echo "ERROR - --from goes with --reuse"; exit 1; fi
if [ "${reuse}${fresh}" != "00" ] && [ "${want}" == "" ]; then echo "ERROR - --reuse and --fresh need the new status, such as active"; exit 1; fi
if [ "${want}" != "" ] && ! drsm_status_valid "${want}"; then
    echo "ERROR - ${want} is not a status: ${DRSM_STATUSES// /, }"
    exit 1
fi
if [ "${reuse}${fresh}" != "00" ] && [ "${want}" == "decommissioned" ]; then
    echo "ERROR - --reuse and --fresh start the host again, use active, standby or poweredoff"
    exit 1
fi

function split_name()
{
    # $1 == [org/site/]host, sets SPLIT_SITE (empty when not given) and
    # SPLIT_HOST
    SPLIT_SITE=""
    SPLIT_HOST="${1}"
    if [[ "${1}" == */*/* ]]; then
	SPLIT_SITE="${1%/*}"
	SPLIT_SITE="${SPLIT_SITE,,}"
	SPLIT_HOST="${1##*/}"
	if ! drsm_valid_site "${SPLIT_SITE}"; then echo "ERROR - Not a site: ${SPLIT_SITE}"; exit 1; fi
    fi
    if ! [[ "${SPLIT_HOST}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then echo "ERROR - Not a host name: ${SPLIT_HOST}"; exit 1; fi
}

split_name "${name}"
wantsite="${SPLIT_SITE}"
name="${SPLIT_HOST}"
if [ "${HOSTSdir}" == "" ]; then HOSTSdir="${DRSMHOME}/etc/hosts"; fi

# The host file, as drsm_remove_host.sh finds it
declare -A FOUND=()
for f in "${HOSTSdir}"/*.conf; do
    [ -f "${f}" ] || continue
    case "$(basename "${f}")" in _*) continue ;; esac
    declare -A H=()
    drsm_read_conf "${f}" H
    if [ "${H[HOST]}" == "${name}" ] || [ "$(basename "${f}" .conf)" == "${name}" ]; then
	fs=$(drsm_host_file_site "${f}")
	if [ "${wantsite}" == "" ] || [ "${wantsite}" == "${fs}" ]; then FOUND[${fs}]="${f}"; fi
    fi
    unset H
done
if [ ${#FOUND[@]} -gt 1 ]; then
    echo "ERROR - ${name} is in more than one site, use org/site/host:"
    for fs in $(printf '%s\n' "${!FOUND[@]}" | sort); do echo "  ${fs}/${name}"; done
    exit 1
fi
site="${wantsite:-$(drsm_default_site)}"
hostfile=""
if [ ${#FOUND[@]} -eq 1 ]; then
    site="${!FOUND[*]}"
    hostfile="${FOUND[${site}]}"
fi
host="${name}"
if [ "${hostfile}" != "" ]; then
    declare -A HCONF=()
    drsm_read_conf "${hostfile}" HCONF
    if [ "${HCONF[HOST]}" != "" ]; then host="${HCONF[HOST]}"; fi
fi
if ! [[ "${host}" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then echo "ERROR - Not a host name: ${host}"; exit 1; fi
systems="$(drsm_site_root "${site}")/systems"
hostreports="${systems}/${host}"
statuslog="${hostreports}/${DRSM_STATUS_LOG}"
label="${host}"
if [ "${site}" != "${DRSM_LEGACY_SITE}" ]; then label="${site}/${host}"; fi
now=$(date +%s)
stamp=$(date +%Y%m%d_%H%M%S)

# Show
filestatus="${HCONF[STATUS],,}"
if [ "${filestatus}" == "" ]; then filestatus="active"; fi
echo "Host:        ${label}"
echo "Host file:   ${hostfile:-none}"
echo "Reports:     ${hostreports}$([ -d "${hostreports}" ] || echo ", none yet")"
echo "Host file STATUS: ${filestatus}"
if last=$(drsm_status_last "${statuslog}"); then
    IFS=$'\t' read -r lt ls ln <<< "${last}"
    echo "Status:      ${ls} since $(date -d "@${lt}" '+%F %R') ($(drsm_span_text $((now - lt))))${ln:+, ${ln}}"
    if pw=$(drsm_status_power_last "${statuslog}"); then
	IFS=$'\t' read -r pt ps <<< "${pw}"
	echo "Power:       ${ps} since $(date -d "@${pt}" '+%F %R')"
    fi
    if [ "${ls}" != "${filestatus}" ]; then echo "INFO - The next drsm_run.sh run logs the host file's status, ${filestatus}"; fi
else
    echo "Status:      active, no ${DRSM_STATUS_LOG} yet"
fi
if [ "${want}" == "" ]; then exit 0; fi

# Change
if [ "${hostfile}" == "" ]; then
    echo "ERROR - ${label} has no host file in ${HOSTSdir}, add one with STATUS=${want} (an Ansible host can have one too)"
    exit 1
fi
echo ""
if [ "${apply}" == "1" ]; then echo "Setting ${label} to ${want}"; else echo "Dry run, add --apply to set ${label} to ${want}"; fi

function run() {
    # Show, and with --apply run, one command
    echo "  $*"
    if [ "${apply}" == "1" ]; then "$@" || { echo "ERROR - Failed: $*"; exit 1; }; fi
}

function move_aside() {
    # $1 == host folder, $2 == its systems folder: move it to
    # .decommissioned/<host>_<date>
    local to="${2}/.decommissioned/$(basename "${1}")_$(date +%Y%m%d)"
    if [ -e "${to}" ]; then to="${to}_$(date +%H%M%S)"; fi
    run mkdir -p "${2}/.decommissioned"
    run mv -- "${1}" "${to}"
    MOVED_TO="${to}"
}

kind="${want}"
if [ "${fresh}" == "1" ]; then
    if [ -d "${hostreports}" ]; then
	echo "Old reports folder moved aside, nothing deleted:"
	move_aside "${hostreports}" "${systems}"
	note="${note:-fresh start, old reports in .decommissioned/$(basename "${MOVED_TO}")}"
    else
	echo "INFO - No reports folder yet, nothing to move aside"
    fi
fi
if [ "${reuse}" == "1" ]; then
    kind="reused"
    if [ "${ls:-active}" != "decommissioned" ] && [ "${from}" == "" ]; then
	echo "WARNING - ${label} is ${ls:-active}, not decommissioned"
    fi
fi
if [ "${from}" != "" ]; then
    split_name "${from}"
    if [ "${SPLIT_SITE}" == "" ]; then SPLIT_SITE=$(drsm_default_site); fi
    fsys="$(drsm_site_root "${SPLIT_SITE}")/systems"
    fdir="${fsys}/${SPLIT_HOST}"
    if [ "${fdir}" == "${hostreports}" ]; then echo "ERROR - --from is the same folder as ${label}"; exit 1; fi
    if [ ! -d "${fdir}" ]; then echo "ERROR - No reports folder ${fdir}"; exit 1; fi
    echo "History from ${SPLIT_SITE}/${SPLIT_HOST}:"
    run mkdir -p "${hostreports}/archive"
    # Merged by time when this folder already has some
    for f in "${DRSM_HISTORY_FILE:-metrics_history.tsv}" "${DRSM_STATUS_LOG}"; do
	if [ ! -f "${fdir}/${f}" ]; then continue; fi
	if [ -f "${hostreports}/${f}" ]; then
	    echo "  merge ${fdir}/${f} into ${hostreports}/${f}"
	    if [ "${apply}" == "1" ]; then
		sort -s -n -t $'\t' -k1,1 "${fdir}/${f}" "${hostreports}/${f}" > "${hostreports}/.${f}.tmp" \
		    && mv -f "${hostreports}/.${f}.tmp" "${hostreports}/${f}" && rm -f -- "${fdir}/${f}"
	    fi
	else
	    run mv -- "${fdir}/${f}" "${hostreports}/${f}"
	fi
    done
    if [ -d "${fdir}/archive" ]; then
	n=$(find "${fdir}/archive" -type f | wc -l)
	echo "  move ${n} archived reports from ${fdir}/archive to ${hostreports}/archive"
	if [ "${apply}" == "1" ]; then
	    find "${fdir}/archive" -maxdepth 1 -type f -exec mv -n -- {} "${hostreports}/archive/" \;
	fi
    fi
    echo "What is left of ${fdir}:"
    move_aside "${fdir}" "${fsys}"
    note="${note:-moved from ${SPLIT_SITE}}"
fi

echo "Host file (backup in ${HOSTSdir}/removed):"
run mkdir -p "${HOSTSdir}/removed"
run cp -p "${hostfile}" "${HOSTSdir}/removed/$(basename "${hostfile}").${stamp}"
if grep -q '^[[:space:]]*\(export \)\{0,1\}STATUS=' "${hostfile}"; then
    echo "  set STATUS=${want} in ${hostfile}"
    if [ "${apply}" == "1" ]; then
	sed -i "s/^[[:space:]]*\(export \)\{0,1\}STATUS=.*/STATUS=${want}/" "${hostfile}" || exit 1
    fi
else
    echo "  add STATUS=${want} to ${hostfile}"
    if [ "${apply}" == "1" ]; then
	if [ -s "${hostfile}" ] && [ "$(tail -c 1 "${hostfile}")" != "" ]; then echo "" >> "${hostfile}"; fi
	echo "STATUS=${want}" >> "${hostfile}"
    fi
fi
echo "Status log:"
echo "  add \"$(date -d "@${now}" '+%F %R') ${kind}${note:+ ${note}}\" to ${statuslog}"
if [ "${apply}" == "1" ]; then
    drsm_status_append "${statuslog}" "${now}" "${kind}" "${note}" || exit 1
    # A reused host's new status when it is not active
    if [ "${kind}" == "reused" ] && [ "${want}" != "active" ]; then drsm_status_append "${statuslog}" "${now}" "${want}" "${note}"; fi
    echo "Done. The next drsm_run.sh run uses status ${want}."
fi
exit 0
# -----------------------------------------------------------
# *******************************
# ********* End of File *********
# *******************************
