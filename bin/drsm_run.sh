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
# Plugin runner. Replaces the per-host loops in system_check.sh and
# system_report.sh. For each host it reads the host config, runs the
# probe plugins from this host, runs the remote plugins through the
# host's collector, and writes the same report files the web pages
# and alerts already use.
#
# Usage: drsm_run.sh [-s org/site] [-g group] [-H host] [-m all|probes] [-e] [-n] [-l] [-v]
#   -s  Site to run, default every site this collector runs, one
#       after the other
#   -g  Host group (tier) to run: production (or ops), dev, qa,
#       default production
#   -H  Run a single host, for testing: host, or org/site/host when
#       two sites have a host with that name
#   -m  all (default) runs probes and plugins and writes the health
#       reports, probes runs connectivity probes only
#   -e  Email a status report even when every check passes
#   -n  Do not send alerts
#   -l  List the hosts and plugins that would run, then exit
#   -v  Verbose output
#
# ----------------------------------------------------------- 
if [ "${BASEdir}" == "" ]; then export BASEdir="${HOME}/drsm"; fi

if [ -f "${DRSM_CONFIG:-${HOME}/.drsm.sh}" ]; then
    CONFIG_FILE="${DRSM_CONFIG:-${HOME}/.drsm.sh}"
else
    CONFIG_FILE="${BASEdir}/etc/drsm.sh"
fi

if [ ! -f "${CONFIG_FILE}" ]; then
    echo "Missing base config ${CONFIG_FILE}"
    exit 1
fi

# shellcheck source=etc/drsm.sh
source "${CONFIG_FILE}"
# shellcheck source=bin/system_functions.sh
source "${DRSMHOME}/bin/system_functions.sh"
# shellcheck source=lib/drsm_conf.sh
source "${DRSMHOME}/lib/drsm_conf.sh"
# shellcheck source=lib/drsm_history.sh
source "${DRSMHOME}/lib/drsm_history.sh"
# shellcheck source=lib/drsm_sites.sh
source "${DRSMHOME}/lib/drsm_sites.sh"
# shellcheck source=lib/drsm_ansible.sh
source "${DRSMHOME}/lib/drsm_ansible.sh"
# shellcheck source=lib/drsm_notify.sh
source "${DRSMHOME}/lib/drsm_notify.sh"
# shellcheck source=lib/drsm_status.sh
source "${DRSMHOME}/lib/drsm_status.sh"

if [ "${HOSTSdir}" == "" ]; then HOSTSdir="${DRSMHOME}/etc/hosts"; fi
if [ "${PLUGINSdir}" == "" ]; then PLUGINSdir="${DRSMHOME}/plugins"; fi
# Plugins used for hosts read from systems.dat, in the order of the
# old system_report.sh
if [ "${DRSM_DEFAULT_PLUGINS}" == "" ]; then
    DRSM_DEFAULT_PLUGINS="storage/disk storage/raid core/cpu core/load core/memory network/nics core/users"
fi

ORIGARGS=("$@")
group="production"
singletesthost=""
runsite=""
mode="all"
emailstatusreport="NO"
sendalerts="1"
listonly="0"
verbose="0"

while getopts "s:g:H:m:enlvh" opt
do
    case "${opt}" in
	s) runsite="${OPTARG,,}" ;;
	g) group=$(drsm_group_canon "${OPTARG}") ;;
	H) singletesthost="${OPTARG}" ;;
	m) mode="${OPTARG,,}" ;;
	e) emailstatusreport="YES" ;;
	n) sendalerts="0" ;;
	l) listonly="1" ;;
	v) verbose="1" ;;
	*) sed -n '/^# Usage:/,/^#   -v/p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
    esac
done

if [ "${mode}" != "all" ] && [ "${mode}" != "probes" ]; then
    echo "ERROR - Unknown mode ${mode}, use all or probes"
    exit 1
fi

function log() { if [ "${logfile}" != "" ]; then echo "$*" | tee -a "${logfile}"; else echo "$*"; fi; }
function vlog() { if [ "${verbose}" == "1" ]; then echo "$*"; fi; }

# ------------------------------------------------------------
# Host inventory
# ------------------------------------------------------------

declare -A HCONF

function load_host_file()
{
    # Merge _defaults.conf and a host file into HCONF
    # then the host's site file, then the host file
    local site k
    local -A sconf=()
    HCONF=()
    site=$(drsm_host_file_site "${1}")
    if [ -f "${HOSTSdir}/_defaults.conf" ]; then drsm_read_conf "${HOSTSdir}/_defaults.conf" HCONF; fi
    drsm_read_site "${site}" sconf
    for k in "${!sconf[@]}"; do
	if ! drsm_is_site_key "${k}"; then HCONF[${k}]="${sconf[${k}]}"; fi
    done
    drsm_read_conf "${1}" HCONF
    HCONF[SITE]="${site}"
    if [ "${HCONF[HOST]}" == "" ]; then HCONF[HOST]=$(basename "${1}" .conf); fi
    HCONF[GROUP]=$(drsm_group_canon "${HCONF[GROUP]}")
    if [ "${HCONF[PLATFORM]}" == "" ]; then HCONF[PLATFORM]="linux"; fi
    if [ "${HCONF[COLLECTOR]}" == "" ]; then HCONF[COLLECTOR]="ssh"; fi
    HCONF[SOURCE]="${1}"
}

function load_host_entry()
{
    # Map one systems.dat entry to HCONF, used until the hosts are
    # migrated with utils/migrate_systems_dat.sh
    HCONF=()
    if [ -f "${HOSTSdir}/_defaults.conf" ]; then drsm_read_conf "${HOSTSdir}/_defaults.conf" HCONF; fi
    ParseSystemEntry "${1}"
    HCONF[HOST]="${host}"
    HCONF[DESCRIPTION]="${description}"
    HCONF[IMPACT]="${impact}"
    HCONF[GROUP]="${group}"
    HCONF[PLATFORM]="other"
    if [ "${is_linux}" == "YES" ]; then HCONF[PLATFORM]="linux"; fi
    HCONF[COLLECTOR]="none"
    if [ "${can_ssh}" == "YES" ]; then HCONF[COLLECTOR]="ssh"; fi
    local probes="" p
    if [ "${can_ping}" == "YES" ]; then probes="network/ping"; fi
    if [ "${is_web_server}" == "YES" ]; then
	for p in ${WEBPROTOS}; do probes="${probes} network/${p,,}"; done
    fi
    HCONF[PROBES]="${probes# }"
    HCONF[PLUGINS]="${HCONF[PLUGINS]:-${DRSM_DEFAULT_PLUGINS}}"
    # Cluster addresses move between hosts, only probe them
    if [ "${is_cluser_ip}" == "YES" ]; then HCONF[PLUGINS]=""; fi
    HCONF[SITE]=$(drsm_default_site)
    HCONF[SOURCE]="${dbfile}"
}

# Build the list of host sources: host files when any exist, else
# the systems.dat rows for this group
HOSTSOURCES=()
shopt -s nullglob
for f in "${HOSTSdir}"/*.conf
do
    if [ "$(basename "${f}" | cut -c1)" == "_" ]; then continue; fi
    HOSTSOURCES+=("file:${f}")
done
shopt -u nullglob

# Ansible Automation Platform (formerly Tower) or AWX: fetch the
# inventory (cached) and read it as a local one
if [ "${ANSIBLE_AAP_URL}${ANSIBLE_TOWER_URL}" != "" ]; then
    ANSIBLE_INVENTORY=$(drsm_aap_inventory) || exit 1
fi

# Ansible inventory: its hosts and tiers replace the host list. A host
# file of the same name (short or full name, or its HOST=) only adds
# settings. See lib/drsm_ansible.sh.
if [ "${ANSIBLE_INVENTORY}" != "" ]; then
    if [ ! -r "${ANSIBLE_INVENTORY}" ]; then
	echo "ERROR - ANSIBLE_INVENTORY ${ANSIBLE_INVENTORY} not found"
	exit 1
    fi
    declare -A FILEFOR=()
    for src in "${HOSTSOURCES[@]}"; do
	f="${src#file:}"
	b=$(basename "${f}" .conf)
	FILEFOR[${b,,}]="${f}"
	b="${b,,}"; FILEFOR[${b%%.*}]="${f}"
	hv=$(sed -n 's/^HOST=["]*\([^"]*\)["]*$/\1/p' "${f}" | head -1)
	if [ "${hv}" != "" ]; then FILEFOR[${hv,,}]="${f}"; FILEFOR[${hv%%.*}]="${f}"; fi
    done
    declare -A USED=()
    ANSIBLESOURCES=()
    while read -r ah at ag; do
	f="${FILEFOR[${ah}]}"
	if [ "${f}" != "" ]; then USED[${f}]=1; fi
	ANSIBLESOURCES+=("ansible:${ah}|${at}|${ag}|${f}")
    done < <(drsm_ansible_hosts "${ANSIBLE_INVENTORY}")
    # Host files of hosts Ansible does not list stay as they are, except
    # Linux ones with ANSIBLE_EXCLUSIVE=yes: then a Linux host leaves
    # monitoring when it leaves the inventory
    rest=()
    for src in "${HOSTSOURCES[@]}"; do
	f="${src#file:}"
	if [ "${USED[${f}]}" != "" ]; then continue; fi
	if [ "${ANSIBLE_EXCLUSIVE,,}" == "yes" ]; then
	    p=$(sed -n 's/^PLATFORM=["]*\([^"]*\)["]*$/\1/p' "${f}" | head -1)
	    if [ "${p}" == "" ] && [ -f "${HOSTSdir}/_defaults.conf" ]; then p=$(sed -n 's/^PLATFORM=["]*\([^"]*\)["]*$/\1/p' "${HOSTSdir}/_defaults.conf" | head -1); fi
	    # Probe only hosts (PLUGINS="" or COLLECTOR=none), such as cluster
	    # addresses, are not Ansible hosts and stay
	    if grep -qE '^(PLUGINS=""|COLLECTOR=none)' "${f}"; then p="probe"; fi
	    if [ "${p,,}" == "" ] || [ "${p,,}" == "linux" ]; then
		vlog "INFO - ${f} is a Linux host not in ${ANSIBLE_INVENTORY}, skipped (ANSIBLE_EXCLUSIVE)"
		continue
	    fi
	fi
	rest+=("${src}")
    done
    HOSTSOURCES=("${ANSIBLESOURCES[@]}" "${rest[@]}")
fi

if [ ${#HOSTSOURCES[@]} -eq 0 ]
then
    dbfile="${CONFIGdir}/systems.dat"
    if [ "${group}" != "production" ]; then dbfile="${CONFIGdir}/${group}_systems.dat"; fi
    if ! LoadSystemList "${dbfile}" 0; then
	echo "ERROR - No host files in ${HOSTSdir} and ${dbfile} not found"
	exit 1
    fi
    for entry in "${SYSTEMLIST[@]}"; do HOSTSOURCES+=("dat:${entry}"); done
fi

function load_host_ansible()
{
    # An Ansible inventory host: "host|tier|group|host file or empty"
    local h t g f fg
    IFS='|' read -r h t g f <<< "${1}"
    if [ "${f}" != "" ]; then
	load_host_file "${f}"
	fg=$(sed -n 's/^GROUP=["]*\([^"]*\)["]*$/\1/p' "${f}" | head -1)
	if [ "${fg}" != "" ] && [ "$(drsm_group_canon "${fg}")" != "${t}" ]; then
	    vlog "INFO - ${f} has GROUP=${fg}, Ansible puts ${h} in ${t}"
	fi
    else
	HCONF=()
	local site k
	local -A sconf=()
	site=$(drsm_default_site)
	if [ -f "${HOSTSdir}/_defaults.conf" ]; then drsm_read_conf "${HOSTSdir}/_defaults.conf" HCONF; fi
	drsm_read_site "${site}" sconf
	for k in "${!sconf[@]}"; do
	    if ! drsm_is_site_key "${k}"; then HCONF[${k}]="${sconf[${k}]}"; fi
	done
	HCONF[SITE]="${site}"
	HCONF[HOST]="${h}"
	if [ "${HCONF[PLATFORM]}" == "" ]; then HCONF[PLATFORM]="linux"; fi
	if [ "${HCONF[COLLECTOR]}" == "" ]; then HCONF[COLLECTOR]="ssh"; fi
	HCONF[SOURCE]="${ANSIBLE_INVENTORY}"
    fi
    HCONF[GROUP]=$(drsm_group_canon "${t}")
    if [ "${HCONF[DESCRIPTION]}" == "" ]; then HCONF[DESCRIPTION]="Ansible group ${g}"; fi
    if [ "${HCONF[IMPACT]}" == "" ]; then HCONF[IMPACT]="${h} is affected"; fi
    if [ "${HCONF[PLUGINS]}" == "" ] && [ "${f}" == "" ]; then HCONF[PLUGINS]="${DRSM_DEFAULT_PLUGINS}"; fi
}

function upload_name()
{
    # Name the host's agent sends hook uploads as: UPLOAD_NAME, else the agent
    # report name, else the host name in lower case without the domain
    local h="${HCONF[UPLOAD_NAME]:-${HCONF[LRA_NAME]:-${HCONF[WRA_NAME]:-${HCONF[HOST]%%.*}}}}"
    echo "${h,,}"
}

function add_upload_plugins()
{
    # UPLOADS="id ..." adds the plugins uploads/<id>, UPLOADS=auto every
    # installed uploads/<id> that has data for this host in UPLOADS_DIR
    local list="${HCONF[UPLOADS]}" d id name ids=""
    if [ "${list}" == "" ] || [ "${list,,}" == "none" ]; then return 0; fi
    if [ "${list,,}" == "auto" ]; then
	name=$(upload_name)
	for d in "${PLUGINSdir}"/uploads/*/plugin.conf; do
	    if [ ! -f "${d}" ]; then continue; fi
	    id=$(basename "$(dirname "${d}")")
	    if [ "${HCONF[UPLOADS_DIR]}" != "" ] && [ -f "${HCONF[UPLOADS_DIR]}/${name}/${id}/latest.meta" ]; then ids="${ids} ${id}"; fi
	done
    else
	ids="${list}"
    fi
    for id in ${ids}; do
	if [[ " ${HCONF[PLUGINS]} " != *" uploads/${id} "* ]]; then HCONF[PLUGINS]="${HCONF[PLUGINS]} uploads/${id}"; fi
    done
    HCONF[PLUGINS]="${HCONF[PLUGINS]# }"
}

function load_host()
{
    case "${1}" in
	ansible:*) load_host_ansible "${1#ansible:}" ;;
	file:*) load_host_file "${1#file:}" ;;
	dat:*) load_host_entry "${1#dat:}" ;;
    esac
    add_upload_plugins
}

# ------------------------------------------------------------
# Sites
# ------------------------------------------------------------

if [ "${runsite}" != "" ] && ! drsm_valid_site "${runsite}"; then
    echo "ERROR - Site ${runsite} is not org/site, IDs use a-z, 0-9, _ and -"
    exit 1
fi

# -H org/site/host names the site as well
if [[ "${singletesthost}" == */*/* ]]; then
    hs="${singletesthost%/*}"
    hs="${hs,,}"
    if [ "${runsite}" != "" ] && [ "${runsite}" != "${hs}" ]; then
	echo "ERROR - Host ${singletesthost} is not in site ${runsite}"
	exit 1
    fi
    runsite="${hs}"
    singletesthost="${singletesthost##*/}"
fi

# Sites with hosts in this group, and the hosts -H matches
declare -A SITEHOSTS=()
HOSTMATCHES=()
for src in "${HOSTSOURCES[@]}"
do
    load_host "${src}"
    if ! drsm_valid_site "${HCONF[SITE]}"; then
	echo "WARNING - ${HCONF[SOURCE]} has SITE=${HCONF[SITE]}, not org/site, skipped" >&2
	continue
    fi
    if [ "${HCONF[GROUP]}" != "${group}" ]; then continue; fi
    if [ "${runsite}" != "" ] && [ "${HCONF[SITE]}" != "${runsite}" ]; then continue; fi
    if [ "${singletesthost}" != "" ]; then
	if [ "${HCONF[HOST]}" != "${singletesthost}" ]; then continue; fi
	HOSTMATCHES+=("${HCONF[SITE]}/${HCONF[HOST]}")
    fi
    SITEHOSTS[${HCONF[SITE]}]=1
done

if [ "${singletesthost}" != "" ]; then
    if [ ${#HOSTMATCHES[@]} -eq 0 ]; then
	echo "ERROR - Host ${singletesthost} not found in group ${group}"
	exit 1
    fi
    if [ ${#HOSTMATCHES[@]} -gt 1 ]; then
	echo "ERROR - Host ${singletesthost} is in more than one site, use -H org/site/host:"
	printf '  %s\n' "${HOSTMATCHES[@]}"
	exit 1
    fi
    runsite="${HOSTMATCHES[0]%/*}"
fi

# ------------------------------------------------------------
# Plugins
# ------------------------------------------------------------

declare -A MANIFEST

function load_manifest()
{
    # $1 == plugin ID, fills MANIFEST, returns 1 if not installed
    MANIFEST=()
    if [ ! -f "${PLUGINSdir}/${1}/plugin.conf" ]; then return 1; fi
    drsm_read_conf "${PLUGINSdir}/${1}/plugin.conf" MANIFEST
    if [ "${MANIFEST[MODE]}" == "" ]; then MANIFEST[MODE]="remote"; fi
    if [ "${MANIFEST[TIMEOUT]}" == "" ]; then MANIFEST[TIMEOUT]="60"; fi
    if [ "${MANIFEST[PLATFORMS]}" == "" ]; then MANIFEST[PLATFORMS]="linux"; fi
    return 0
}

function platform_ok()
{
    local p
    for p in ${MANIFEST[PLATFORMS]}; do
	if [ "${p}" == "any" ] || [ "${p}" == "${HCONF[PLATFORM]}" ]; then return 0; fi
    done
    return 1
}

function job_line()
{
    # Print the drsm_job_plugin call for plugin $1 on the current host,
    # with manifest defaults overridden by <prefix>_<KEY> host settings
    local id="${1}" entry="${2}" prefix k t args=()
    prefix=$(drsm_plugin_key "${id}")
    t="${HCONF[${prefix}_TIMEOUT]:-${MANIFEST[TIMEOUT]}}"
    for k in "${!MANIFEST[@]}"; do
	if drsm_is_manifest_key "${k}"; then continue; fi
	args+=("DRSM_${k}=${HCONF[${prefix}_${k}]-${MANIFEST[${k}]}}")
    done
    # Host settings for keys the manifest does not list
    for k in "${!HCONF[@]}"; do
	if [[ "${k}" == "${prefix}_"* ]]; then
	    k="${k#"${prefix}_"}"
	    if [ "${k}" == "TIMEOUT" ] || [ "${MANIFEST[${k}]+set}" == "set" ]; then continue; fi
	    args+=("DRSM_${k}=${HCONF[${prefix}_${k}]}")
	fi
    done
    args+=("DRSM_TARGET=${HCONF[HOST]}" "DRSM_HOST_DESCRIPTION=${HCONF[DESCRIPTION]}" "DRSM_HOST_IMPACT=${HCONF[IMPACT]}")
    args+=("DRSM_ORG=${HCONF[SITE]%%/*}" "DRSM_SITE=${HCONF[SITE]#*/}")
    # Upload plugins read the host's hook uploads on the monitor host
    if [[ "${id}" == uploads/* ]]; then
	args+=("DRSM_UPLOADS_DIR=${HCONF[UPLOADS_DIR]}" "DRSM_UPLOAD_NAME=$(upload_name)" "DRSM_UPLOAD_ID=${id#uploads/}")
    fi
    printf 'drsm_job_plugin %q %q %q %q' "${id}" "${t}" "${entry}" "${MANIFEST[REQUIRES]}"
    printf ' %q' "${args[@]}"
    echo ""
}

function job_start()
{
    # $1 == job file, $2 == DRSM_BASE on the target
    cat "${DRSMHOME}/lib/drsm_job.sh" > "${1}"
    printf 'DRSM_BASE=%q\ndrsm_job_base\n' "${2}" >> "${1}"
}

declare -A PSTATE PSECS
PLIST=()

function parse_job()
{
    # Turn the framed job output in $1 into report sections in $2.
    # The state of each plugin is its exit code, raised to WARNING or
    # ERROR when its output has those lines. $3.. == expected IDs, an
    # expected plugin with no result is an ERROR.
    local out="${1}" rpt="${2}"
    shift 2
    local line id="" rc secs state body="" e
    local -A seen=()
    while IFS= read -r line || [ -n "${line}" ]
    do
	if [[ "${line}" == "@@DRSM_BEGIN "* ]]; then
	    id="${line#@@DRSM_BEGIN }"
	    body=""
	    continue
	fi
	if [[ "${line}" == "@@DRSM_END "* ]]; then
	    read -r id rc secs <<< "${line#@@DRSM_END }"
	    case "${rc}" in
		0) state="OK" ;;
		1) state="WARNING" ;;
		2) state="ERROR" ;;
		*) state="UNKNOWN" ;;
	    esac
	    if [[ "${body}" == *"ERROR - "* ]]; then
		state="ERROR"
	    elif [[ "${body}" == *"WARNING - "* ]] && [ "${state}" != "ERROR" ]; then
		state="WARNING"
	    fi
	    record_section "${rpt}" "${id}" "${state}" "${secs}" "${body}"
	    seen[${id}]=1
	    id=""
	    continue
	fi
	if [ "${id}" != "" ]; then body+="${line}"$'\n'; fi
    done < "${out}"
    for e in "$@"; do
	if [ "${seen[${e}]}" == "" ]; then
	    record_section "${rpt}" "${e}" "ERROR" "0" "ERROR - ${HCONF[HOST]} plugin ${e} returned no result"$'\n'
	fi
    done
}

function record_section()
{
    # $1 == report file, $2 == ID, $3 == state, $4 == seconds, $5 == output
    {
	echo "=== ${2} [${3}] ${4}s ==="
	printf '%s' "${5}"
	echo ""
    } >> "${1}"
    PSTATE[${2}]="${3}"
    PSECS[${2}]="${4}"
    PLIST+=("${2}")
}

function write_status_json()
{
    # Per host plugin states for the web pages, $1 == output file
    local id sep=""
    {
	printf '{"host":"%s","group":"%s","time":%s,' "${HCONF[HOST]}" "${HCONF[GROUP]}" "${ETIME}"
	# Host status, see lib/drsm_status.sh: offline is ping, connect or
	# agent, power is on or off for a powered off host
	printf '"status":"%s","offline":"%s","power":"%s",' "${hstatus:-active}" "${offline}" "${power}"
	if [ "${STATUS_SINCE}" != "" ]; then printf '"status_since":%s,' "${STATUS_SINCE}"; fi
	if [ "${laston}" != "" ]; then printf '"last_on":%s,' "${laston}"; fi
	if [ "${agenttime}" != "" ]; then printf '"agent_time":%s,' "${agenttime}"; fi
	printf '"plugins":['
	for id in "${PLIST[@]}"; do
	    printf '%s{"id":"%s","state":"%s","secs":%s}' "${sep}" "${id}" "${PSTATE[${id}]}" "${PSECS[${id}]:-0}"
	    sep=","
	done
	echo "]}"
    } > "${1}"
}

function list_hosts()
{
    local src id owner
    for src in "${HOSTSOURCES[@]}"
    do
	load_host "${src}"
	if [ "${HCONF[GROUP]}" != "${group}" ]; then continue; fi
	if [ "${runsite}" != "" ] && [ "${HCONF[SITE]}" != "${runsite}" ]; then continue; fi
	if [ "${singletesthost}" != "" ] && [ "${HCONF[HOST]}" != "${singletesthost}" ]; then continue; fi
	echo "${HCONF[HOST]} (${HCONF[PLATFORM]}, collector ${HCONF[COLLECTOR]}) from ${HCONF[SOURCE]}"
	owner=""
	if ! drsm_site_owned "${HCONF[SITE]}"; then owner=", run by another collector, not $(drsm_collector_id)"; fi
	echo "  site:    ${HCONF[SITE]}${owner}"
	echo "  status:  ${HCONF[STATUS]:-active}"
	echo "  probes:  ${HCONF[PROBES]:-none}"
	echo "  plugins: ${HCONF[PLUGINS]:-none}"
	for id in ${HCONF[PROBES]} ${HCONF[PLUGINS]}; do
	    if ! load_manifest "${id}"; then echo "  WARNING - plugin ${id} is not installed in ${PLUGINSdir}"; fi
	done
    done
}

if [ "${listonly}" == "1" ]; then list_hosts; exit 0; fi

# The sites to run: the one asked for, else every site with hosts in
# this group that this collector runs
SITES=()
if [ "${runsite}" != "" ]; then
    if ! drsm_site_owned "${runsite}"; then
	sc=$(grep -m 1 '^COLLECTOR_ID=' "$(drsm_site_file "${runsite}")" | cut -d= -f2)
	echo "ERROR - Site ${runsite} is run by collector ${sc}, this is $(drsm_collector_id), set DRSM_COLLECTOR_ID"
	exit 1
    fi
    SITES=("${runsite}")
else
    for s in $(printf '%s\n' "${!SITEHOSTS[@]}" | sort); do
	if drsm_site_owned "${s}"; then SITES+=("${s}"); else vlog "Skipping site ${s}, it is run by another collector"; fi
    done
    if [ ${#SITEHOSTS[@]} -eq 0 ]; then
	# No hosts in this group: an empty run, as before sites
	SITES=("$(drsm_default_site)")
    elif [ ${#SITES[@]} -eq 0 ]; then
	echo "INFO - No sites in group ${group} for collector $(drsm_collector_id)"
	exit 0
    fi
fi

if [ ${#SITES[@]} -gt 1 ]
then
    # One run per site, each with its own lock, log, reports and alerts
    rv=0
    for s in "${SITES[@]}"; do
	bash "$0" "${ORIGARGS[@]}" -s "${s}"
	rc=$?
	if [ ${rc} -gt ${rv} ]; then rv=${rc}; fi
    done
    exit ${rv}
fi
runsite="${SITES[0]}"
SITEROOT=$(drsm_site_root "${runsite}")
declare -A SCONF=()
drsm_read_site "${runsite}" SCONF
if [ "${SCONF[TZ]}" != "" ]; then export TZ="${SCONF[TZ]}"; fi

# Report file names. Production keeps the names the web pages and
# older cron jobs use, other groups add the group name. Sites other
# than default/default add _<org>_<site> to the work, lock, log and
# alert files, and write their reports under ${REPORTdir}/orgs.
gsfx=""
if [ "${group}" != "production" ]; then gsfx="_${group}"; fi
ssfx=""
if [ "${runsite}" != "${DRSM_LEGACY_SITE}" ]; then ssfx="_${runsite%%/*}_${runsite#*/}"; fi
sfx="${ssfx}${gsfx}"
reportprefix="system_health_report${gsfx}"
checkprefix="system_check${gsfx}"

OUTPUTdir="${VARdir}/drsm_run${sfx}_${mode}.tmp"
LOCKfile="${VARdir}/drsm_run${sfx}_${mode}.lck"
logfile="${LOGdir}/drsm_run${sfx}_${mode}.log"
statusfile="${OUTPUTdir}/status.txt"
errorfile="${OUTPUTdir}/errors.txt"
checkfile="${OUTPUTdir}/check_status.txt"
checkerrors="${OUTPUTdir}/check_errors.txt"
quietfile="${OUTPUTdir}/quiet_hosts.txt"
PROGRAMname="$0"
MINold="30"
has_errors="0"
has_warning="0"
check_errors="0"

# ------------------------------------------------------------
# Run
# ------------------------------------------------------------

mkdir -p "${VARdir}" "${LOGdir}" "${OUTPUTdir}" "${SITEROOT}/systems" "${SITEROOT}/archive"
# shellcheck source=bin/process_lock.sh
source "${DRSMHOME}/bin/process_lock.sh"
LockFileCheck ${MINold}
CreateLockFile

: > "${statusfile}"
: > "${errorfile}"
: > "${checkfile}"
: > "${checkerrors}"
: > "${quietfile}"
: > "${logfile}"

DATEEXT=$(date +%Y%m%d_%H%M%S)
ETIME=$(date +%s)
datetime=$(date)

if [ "${mode}" == "all" ]; then
    echo "DRSM health check report, ${datetime}" | tee -a "${statusfile}"
    echo "Our report type is set to: ${group^^}" | tee -a "${statusfile}"
    if [ "${ssfx}" != "" ]; then echo "Site: ${runsite} ${SCONF[NAME]}" | tee -a "${statusfile}"; fi
fi
echo "DRSM status report, ${datetime}" >> "${checkfile}"
echo "Our report type is set to: ${group^^}" >> "${checkfile}"
if [ "${ssfx}" != "" ]; then echo "Site: ${runsite} ${SCONF[NAME]}" >> "${checkfile}"; fi

function host_setting()
{
    # Setting $1 for the current host: host file (or _defaults.conf),
    # else site file, else ~/.drsm.sh, else $2
    local v="${HCONF[${1}]}"
    if [ "${v}" == "" ]; then v="${SCONF[${1}]}"; fi
    if [ "${v}" == "" ]; then v="${!1}"; fi
    if [ "${v}" == "" ]; then v="${2}"; fi
    echo "${v}"
}

function host_number()
{
    # Whole number setting $1 for the current host, $2 when not set or
    # not a number
    local v
    v=$(host_setting "${1}" "${2}")
    if [[ ! "${v}" =~ ^[0-9]+$ ]]; then v="${2}"; fi
    echo "${v}"
}

function host_status_sync()
{
    # Compare the host file's STATUS ($1) with the last status line in
    # status.log ($2) and add a line when they differ. Sets STATUS_SINCE
    # and STATUS_NOTE. A host with no status.log is active.
    local want="${1}" log="${2}" last t s n
    STATUS_SINCE=""
    STATUS_NOTE=""
    if last=$(drsm_status_last "${log}"); then
	IFS=$'\t' read -r t s n <<< "${last}"
    else
	t=""; s="active"; n=""
    fi
    if [ "${s}" != "${want}" ]; then
	n="${HCONF[STATUS_NOTE]:-set in ${HCONF[SOURCE]##*/}}"
	t="${ETIME}"
	drsm_status_append "${log}" "${t}" "${want}" "${n}"
	log "INFO - ${host} status changed from ${s} to ${want}"
    fi
    STATUS_SINCE="${t}"
    STATUS_NOTE="${n}"
}

function json_field()
{
    # Number field $1 of JSON file $2, empty when missing
    if [ -f "${2}" ]; then grep -o "\"${1}\":[0-9]*" "${2}" | head -n 1 | cut -d: -f2; fi
}

for src in "${HOSTSOURCES[@]}"
do
    load_host "${src}"
    if [ "${HCONF[GROUP]}" != "${group}" ] || [ "${HCONF[SITE]}" != "${runsite}" ]; then continue; fi
    host="${HCONF[HOST]}"
    if [ "${singletesthost}" != "" ] && [ "${host}" != "${singletesthost}" ]; then continue; fi
    if [ "${HCONF[ENABLED],,}" == "no" ]; then log "INFO - ${host} is disabled, skipping"; continue; fi
    STATUS_SINCE=""
    STATUS_NOTE=""

    # Host status, see lib/drsm_status.sh
    hostreports="${SITEROOT}/systems/${host}"
    statuslog="${hostreports}/${DRSM_STATUS_LOG}"
    hstatus="${HCONF[STATUS],,}"
    badstatus=""
    if [ "${hstatus}" == "" ]; then hstatus="active"; fi
    if ! drsm_status_valid "${hstatus}"; then badstatus="${HCONF[STATUS]}"; hstatus="active"; fi
    if [ "${hstatus}" == "decommissioned" ]; then
	# Nothing runs and nothing is rewritten. A host with no reports
	# folder gets none.
	if [ -d "${hostreports}" ]; then host_status_sync "${hstatus}" "${statuslog}"; fi
	log "INFO - ${host} is decommissioned${STATUS_SINCE:+ since $(date -d "@${STATUS_SINCE}" '+%F')}, skipping"
	if [ -d "${hostreports}" ] && [ "${STATUS_SINCE}" != "" ]; then
	    # An agent that still sends reports: noted for the dashboard
	    collector="${HCONF[COLLECTOR]}"
	    unset -f collector_agent_report
	    if [ -f "${DRSMHOME}/collectors/${collector}.sh" ]; then
		# shellcheck source=collectors/wra.sh
		source "${DRSMHOME}/collectors/${collector}.sh"
	    fi
	    if declare -F collector_agent_report > /dev/null; then
		agentfile=$(collector_agent_report "${host}")
		at=$(sed -n 's/^ETIME: *//p' "${agentfile}" 2> /dev/null | head -1 | tr -d '\r')
		if [[ "${at}" =~ ^[0-9]+$ ]] && [ "${at}" -gt "${STATUS_SINCE}" ]; then
		    log "INFO - ${host} reported again after it was decommissioned"
		    echo "${at}" > "${hostreports}/agent_after_decommission"
		fi
	    fi
	fi
	continue
    fi
    if [ "${hstatus}" != "active" ] || [ -f "${statuslog}" ]; then host_status_sync "${hstatus}" "${statuslog}"; fi
    offlinehours=$(host_number OFFLINE_HOURS 4)
    offwarndays=$(host_number POWEREDOFF_WARN_DAYS 14)
    offerrdays=$(host_number POWEREDOFF_ERROR_DAYS 30)
    # Standby and powered off hosts never alert, a powered off host
    # with POWEREDOFF_ALERTS=yes alerts while it is on
    quiet="0"
    if [ "${hstatus}" == "standby" ] || [ "${hstatus}" == "poweredoff" ]; then quiet="1"; fi

    log "Starting checks on ${host} ${HCONF[DESCRIPTION]}"
    hostdir="${OUTPUTdir}/${host}"
    mkdir -p "${hostdir}"
    report="${hostdir}/${host}_report.txt"
    headf="${hostdir}/head.txt"
    body="${hostdir}/body.txt"
    notes="${hostdir}/notes.txt"
    PSTATE=()
    PSECS=()
    PLIST=()
    {
	echo "INFO - Start of ${host} system health check report"
	echo "REPORT_TIME:${datetime}"
	echo "ETIME:${ETIME}"
	echo "HOSTNAME:${host}"
	echo "DESCRIPTION:${HCONF[DESCRIPTION]}"
	echo "IMPACT:${HCONF[IMPACT]}"
	echo "GROUP:${HCONF[GROUP]}"
	echo "STATUS:${hstatus}"
	echo "STATUS_SINCE:${STATUS_SINCE}"
	echo "OFFLINE_HOURS:${offlinehours}"
	echo "PLATFORM:${HCONF[PLATFORM]}"
	echo "COLLECTOR:${HCONF[COLLECTOR]}"
	if [ "${ssfx}" != "" ]; then echo "SITE:${runsite}"; fi
	echo "PROBES:${HCONF[PROBES]}"
	echo "PLUGINS:${HCONF[PLUGINS]}"
	echo ""
    } > "${headf}"
    : > "${body}"
    : > "${notes}"
    if [ "${badstatus}" != "" ]; then
	echo "WARNING - ${host} STATUS=${badstatus} is not ${DRSM_STATUSES// /, }, run as active" >> "${notes}"
    fi
    if [ "${hstatus}" == "standby" ]; then
	echo "INFO - ${host} is in standby for $(drsm_span_text $((ETIME - ${STATUS_SINCE:-${ETIME}})))${STATUS_NOTE:+: ${STATUS_NOTE}}" >> "${notes}"
    fi

    # Sort the listed plugins by where they run
    probes=()
    remotes=()
    for id in ${HCONF[PROBES]} ${HCONF[PLUGINS]}
    do
	if ! load_manifest "${id}"; then
	    record_section "${body}" "${id}" "WARNING" "0" "WARNING - Plugin ${id} for ${host} is not installed in ${PLUGINSdir}"$'\n'
	    continue
	fi
	if ! platform_ok; then
	    vlog "Skipping ${id} on ${host}, it does not support platform ${HCONF[PLATFORM]}"
	    continue
	fi
	if [ "${MANIFEST[MODE]}" == "probe" ]; then probes+=("${id}"); else remotes+=("${id}"); fi
    done

    # Probes run here, against the host
    host_down="0"
    probeerr="0"
    if [ ${#probes[@]} -gt 0 ]
    then
	job="${hostdir}/probe_job.sh"
	job_start "${job}" "${DRSMHOME}"
	for id in "${probes[@]}"; do load_manifest "${id}"; job_line "${id}" probe.sh >> "${job}"; done
	bash "${job}" > "${hostdir}/probe_out.txt" 2>&1
	before=$(wc -l < "${body}")
	parse_job "${hostdir}/probe_out.txt" "${body}" "${probes[@]}"
	if [ "${PSTATE[network/ping]}" == "ERROR" ]; then host_down="1"; fi
	for id in "${probes[@]}"; do
	    if [ "${PSTATE[${id}]}" == "ERROR" ]; then probeerr="1"; break; fi
	done
	if [ "${quiet}" == "0" ]; then
	    tail -n +$((before + 1)) "${body}" >> "${checkfile}"
	    if [ "${probeerr}" == "1" ]; then
		check_errors="1"
		grep -h "^ERROR - \|^IMPACT - " "${hostdir}/probe_out.txt" >> "${checkerrors}"
	    fi
	fi
    elif [ "${quiet}" == "0" ]; then
	echo "INFO - Network connectivity skipped for ${host}, ${HCONF[DESCRIPTION]}" >> "${checkfile}"
    fi
    if [ "${quiet}" == "1" ]; then
	echo "INFO - ${host} is in $(drsm_status_label "${hstatus}") mode, connectivity checks not alerted" >> "${checkfile}"
    fi

    if [ "${mode}" == "probes" ]; then continue; fi

    # Can the remote plugins run: the collector connects, and an agent
    # host's agent report is recent
    collector="${HCONF[COLLECTOR]}"
    if [ "${collector}" == "ssh" ]; then collector="ssh-${HCONF[PLATFORM]}"; fi
    connect="none"
    offline=""
    agentnote=""
    agenttime=""
    if [ "${host_down}" == "1" ]; then offline="ping"; fi
    if [ ${#remotes[@]} -gt 0 ] && [ "${host_down}" == "0" ] && [ "${HCONF[COLLECTOR]}" != "none" ] && [ -f "${DRSMHOME}/collectors/${collector}.sh" ]; then
	unset -f collector_agent_report
	# shellcheck source=collectors/local.sh
	source "${DRSMHOME}/collectors/${collector}.sh"
	if collector_check "${host}"; then connect="ok"; else connect="fail"; offline="connect"; fi
	if [ "${connect}" == "ok" ] && declare -F collector_agent_report > /dev/null; then
	    # Agent hosts: the last agent report, or the last one seen
	    agentfile=$(collector_agent_report "${host}")
	    agenttime=$(sed -n 's/^ETIME: *//p' "${agentfile}" 2> /dev/null | head -1 | tr -d '\r')
	    if [[ ! "${agenttime}" =~ ^[0-9]+$ ]]; then agenttime=""; fi
	    seen="${agenttime}"
	    if [ "${seen}" == "" ]; then seen=$(json_field agent_time "${hostreports}/status.json"); fi
	    # A host that never sent a report is left to the checkin plugin
	    if [ "${seen}" != "" ] && [ $((ETIME - seen)) -gt $((offlinehours * 3600)) ]; then
		offline="agent"
		agentnote="${host} is not reporting, agent report missing for $(drsm_span_text $((ETIME - seen)))"
	    fi
	    if [ "${agenttime}" == "" ]; then agenttime="${seen}"; fi
	fi
    fi

    # Powered off hosts: on when nothing above failed
    power=""
    lastoff=""
    if [ "${hstatus}" == "poweredoff" ]; then
	prevpower=$(drsm_status_power_last "${statuslog}" | cut -f2)
	if [ "${offline}" == "" ]; then
	    power="on"
	    echo "INFO - ${host} is back on, powered off mode" >> "${notes}"
	    if [ "${HCONF[POWEREDOFF_ALERTS],,}" == "yes" ]; then quiet="0"; fi
	else
	    power="off"
	fi
	if [ "${prevpower}" != "${power}" ]; then
	    drsm_status_append "${statuslog}" "${ETIME}" "${power}" "${offline:+no answer, ${offline}}"
	    log "INFO - ${host} is ${power}, powered off mode"
	fi
	if [ "${power}" == "off" ]; then
	    # Days off from the last run that found it on, else from when it
	    # was set to powered off
	    lastoff="${STATUS_SINCE:-${ETIME}}"
	    laston=$(json_field last_on "${hostreports}/status.json")
	    if [ "${laston}" != "" ] && [ "${laston}" -gt "${lastoff}" ]; then lastoff="${laston}"; fi
	    days=$(((ETIME - lastoff) / 86400))
	    dword="days"
	    if [ "${days}" -eq 1 ]; then dword="day"; fi
	    if [ "${days}" -ge "${offerrdays}" ]; then
		echo "ERROR - ${host} has been powered off for ${days} ${dword} and is not patched." >> "${notes}"
	    elif [ "${days}" -ge "${offwarndays}" ]; then
		echo "WARNING - ${host} has been powered off for ${days} ${dword} and is not patched." >> "${notes}"
	    else
		echo "INFO - ${host} is powered off for ${days} ${dword}" >> "${notes}"
	    fi
	    # No plugins and no probe sections, a short report
	    : > "${body}"
	    PSTATE=()
	    PSECS=()
	    PLIST=()
	fi
    fi

    # Remote plugins run on the host through its collector
    if [ "${power}" == "off" ]; then
	:
    elif [ ${#remotes[@]} -eq 0 ]; then
	:
    elif [ "${host_down}" == "1" ]; then
	echo "INFO - Skipping plugins, ${host} did not answer ping" >> "${body}"
    elif [ "${HCONF[COLLECTOR]}" == "none" ]; then
	echo "INFO - Skipping SSH system checks" >> "${body}"
    elif [ ! -f "${DRSMHOME}/collectors/${collector}.sh" ]; then
	echo "INFO - No ${collector} collector yet, skipping plugins on ${host}" >> "${body}"
    elif [ "${connect}" == "fail" ]; then
	echo "ERROR - System report script cannot connect to ${host} with collector ${collector}, ${HCONF[DESCRIPTION]}" | tee -a "${body}" "${logfile}"
	if [ "${quiet}" == "0" ]; then has_errors="1"; fi
    elif [ "${agentnote}" != "" ] && [ "${hstatus}" != "active" ]; then
	# No checks on an old agent report. Active agent hosts still run
	# the plugins on it as before (windows/checkin and linux/checkin
	# warn at 48 hours and alert at 15 days), the dashboard shows them
	# offline.
	agentlevel="ERROR"
	echo "${agentlevel} - ${agentnote}" >> "${notes}"
	echo "INFO - Skipping plugins, the agent report is too old to check" >> "${body}"
	# The agent report age, as the checkin plugins give it, for the
	# dashboard and the DRCM takeover check (host_status.php)
	echo "METRIC ${HCONF[COLLECTOR]}_report_age_seconds=$((ETIME - seen))" >> "${body}"
    else
	if ! collector_sync "${host}" "${remotes[@]}"; then
	    echo "WARNING - Cannot copy plugins to ${host} with collector ${collector}" >> "${body}"
	fi
	job="${hostdir}/remote_job.sh"
	job_start "${job}" "${COLLECTOR_BASE}"
	for id in "${remotes[@]}"; do load_manifest "${id}"; job_line "${id}" check.sh >> "${job}"; done
	collector_exec "${host}" "${job}" > "${hostdir}/remote_out.txt" 2>&1
	parse_job "${hostdir}/remote_out.txt" "${body}" "${remotes[@]}"
    fi

    {
	cat "${headf}"
	if [ -s "${notes}" ]; then cat "${notes}"; echo ""; fi
	cat "${body}"
	echo "INFO - End of ${host} system health check report"
	echo ""
    } > "${report}"

    laston=""
    if [ "${power}" == "on" ]; then laston="${ETIME}"
    elif [ "${power}" == "off" ]; then laston=$(json_field last_on "${hostreports}/status.json"); fi
    mkdir -p "${hostreports}/archive"
    cat "${report}" > "${hostreports}/${host}_report.txt"
    cat "${report}" > "${hostreports}/archive/${host}_report_${DATEEXT}.txt"
    write_status_json "${hostreports}/status.json"
    if [ "${power}" != "off" ]; then drsm_history_append "${report}" "${hostreports}/${DRSM_HISTORY_FILE}"; fi
    if [ "${quiet}" == "0" ]; then
	cat "${report}" >> "${statusfile}"
    else
	# In the group report and the -e status report as one line, never
	# in the errors that alert
	sed -n 's/^\(ERROR\|WARNING\|INFO\) - /INFO - /p' "${notes}" >> "${quietfile}"
    fi
    log "Checks complete on ${host}"
done

# Connectivity reports, the same files system_check.sh writes
if [ "${check_errors}" == "0" ]; then echo "System check did not report any ERRORS" > "${checkerrors}"; fi
cat "${checkfile}" > "${SITEROOT}/${checkprefix}_report.txt"
cat "${checkfile}" > "${SITEROOT}/archive/${checkprefix}_report_${DATEEXT}.txt"
cat "${checkerrors}" > "${SITEROOT}/${checkprefix}_report_errors.txt"
cat "${checkerrors}" > "${SITEROOT}/archive/${checkprefix}_report_errors_${DATEEXT}.txt"

# Health reports, the same files system_report.sh writes
if [ "${mode}" == "all" ]
then
    if grep "ERROR - " "${statusfile}" >> "${errorfile}"; then has_errors="1"; fi
    if grep "WARNING - " "${statusfile}" >> "${errorfile}"; then has_warning="1"; fi
    # Standby and powered off hosts, after the error check so they never
    # alert
    if [ -s "${quietfile}" ]; then
	{
	    echo "INFO - Hosts in standby or powered off mode, no alerts:"
	    cat "${quietfile}"
	    echo ""
	} >> "${statusfile}"
    fi
    if [ "${has_errors}" == "0" ] && [ "${has_warning}" == "0" ]; then
	echo "System health check did not report any WARNINGS or ERRORS" > "${errorfile}"
    fi
    cat "${statusfile}" > "${SITEROOT}/${reportprefix}.txt"
    cat "${statusfile}" > "${SITEROOT}/archive/${reportprefix}_${DATEEXT}.txt"
    cat "${errorfile}" > "${SITEROOT}/${reportprefix}_errors.txt"
    cat "${errorfile}" > "${SITEROOT}/archive/${reportprefix}_errors_${DATEEXT}.txt"
else
    has_errors="${check_errors}"
    cat "${checkerrors}" > "${errorfile}"
    cat "${checkfile}" > "${statusfile}"
fi

# Site status for the Organizations page, written by every run so its
# time shows the collector is still reporting
if [ "${ssfx}" != "" ]; then
    drsm_write_site_json "${runsite}"
    drsm_write_org_json "${runsite%%/*}"
elif [ -f "$(drsm_site_file "${runsite}")" ]; then
    # A single-site install with etc/sites/default/default.site gets
    # site.json in ${REPORTdir} too, for its name and Site links
    drsm_write_site_json "${runsite}"
fi

function send_alert()
{
    # $1 == subject, $2 == body file, $3 == TRUE to also send texts
    if [ "${sendalerts}" == "0" ]; then log "Alerts are off, not sending: ${1}"; return 0; fi
    SUBJECT="${1}"
    BODY="${2}"
    TIMESPAN="4"
    SENDEMAIL="TRUE"
    SENDTEXT="${3}"
    local pushtier="" pushhours=""
    if [ "${group}" != "production" ]; then
	# DEV and QA errors send no texts with the email, they push on
	# their own inside PUSH_<TIER>_HOURS (site file, else alert.push.conf)
	if [ "${SENDTEXT}" == "TRUE" ]; then
	    pushtier=$(drsm_group_tier "${group}")
	    pushtier="${pushtier//[^A-Z0-9_]/_}"
	    pushhours=$(drsm_push_hours_spec "${pushtier}" "${SCONF[PUSH_${pushtier}_HOURS]}")
	fi
	SENDTEXT="FALSE"
    fi
    # Email hours, EMAIL_<TIER>_HOURS (site file, else alert.push.conf),
    # unset is any time. Outside them the email is held without touching
    # the 4 hour email throttle, so the first run inside the hours emails.
    # Production errors still push (the push shares the email throttle).
    local etier emailhours rv
    etier=$(drsm_group_tier "${group}")
    etier="${etier//[^A-Z0-9_]/_}"
    emailhours="${SCONF[EMAIL_${etier}_HOURS]}"
    if [ "${emailhours}" == "" ] && [ "${etier}" == "OPS" ]; then emailhours="${SCONF[EMAIL_PROD_HOURS]}"; fi
    emailhours=$(drsm_email_hours_spec "${etier}" "${emailhours}")
    if [ "${emailhours}" != "" ]; then
	# DRSM_NOW (epoch seconds) is for the tests only
	drsm_push_in_hours "${emailhours}" "${DRSM_NOW}" 2> /dev/null
	rv=$?
	if [ ${rv} -eq 2 ]; then
	    log "WARNING - EMAIL_${etier}_HOURS=\"${emailhours}\" not valid, emailing any time"
	elif [ ${rv} -eq 1 ]; then
	    if [ "${SENDTEXT}" == "TRUE" ]; then
		log "INFO - ${group} email held outside email hours (${emailhours}), push alert only"
		SENDEMAIL="FALSE"
	    else
		log "INFO - ${group} alert held outside email hours (${emailhours})"
		if [ "${pushhours}" != "" ]; then
		    drsm_push_tier_alert "${SUBJECT}" "${BODY}" "${pushtier}" "${pushhours}" \
			"${VARdir}/push_alert${sfx}.timefile" "${TIMESPAN}" | while IFS= read -r line; do log "${line}"; done
		fi
		return 0
	    fi
	fi
    fi
    if [ "${sfx}" != "" ]; then
	TIMEFILE="${VARdir}/email_alert${sfx}.timefile"
	INITFILE="${VARdir}/email_alert${sfx}.initfile"
    fi
    export SUBJECT BODY TIMESPAN SENDEMAIL SENDTEXT TIMEFILE INITFILE
    # shellcheck source=bin/text_email_alert.sh
    source "${DRSMHOME}/bin/text_email_alert.sh"
    # A site's ALERT_EMAIL_<TIER>, else its ALERT_EMAIL, replaces the
    # addresses in alert.email.list, texts still go to its TEXTlist
    email_alert "${SUBJECT}" "${BODY}" "$(drsm_site_alert_email SCONF "${group}")"
    if [ "${pushhours}" != "" ]; then
	drsm_push_tier_alert "${SUBJECT}" "${BODY}" "${pushtier}" "${pushhours}" \
	    "${VARdir}/push_alert${sfx}.timefile" "${TIMESPAN}" | while IFS= read -r line; do log "${line}"; done
    fi
}

what="Health Checks"
if [ "${mode}" == "probes" ]; then what="Connection Checks"; fi
groupname=""
if [ "${ssfx}" != "" ]; then groupname="${runsite} "; fi
if [ "${group}" == "qa" ]; then groupname="${groupname}QA Systems "
elif [ "${group}" != "production" ]; then groupname="${groupname}${group^} Systems "; fi
message="${VARdir}/drsm_run_message.$$"
{ cat "${errorfile}"; echo ""; cat "${statusfile}"; } > "${message}"

rv=0
if [ "${has_errors}" == "1" ]
then
    log "${what} reported errors, sending alert message"
    send_alert "[!ALERT!] ${SITEID} ${groupname}${what} Reported Errors" "${message}" "TRUE"
    rv=2
elif [ "${has_warning}" == "1" ]
then
    if [ "${emailstatusreport}" == "YES" ]; then
	log "${what} reported warnings, sending status message"
	send_alert "[!INFO!] ${SITEID} ${groupname}${what} Reported Warnings" "${message}" "FALSE"
    else
	log "${what} reported warnings, not sending any status messages"
    fi
    rv=1
elif [ "${emailstatusreport}" == "YES" ]
then
    log "All systems check good, sending status message"
    send_alert "[!INFO!] ${SITEID} ${groupname}${what} Status Report" "${statusfile}" "FALSE"
else
    log "All systems check good, not sending any status messages"
fi

rm -f "${message}"
RemoveLockFile
exit ${rv}
# ----------------------------------------------------------- 
# ******************************* 
# ********* End of File ********* 
# ******************************* 
