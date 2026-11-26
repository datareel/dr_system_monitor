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
# Host status. A host file's STATUS key is one of:
#
#   active          checks and alerts, the default
#   standby         checks and reports, never alerts
#   poweredoff      tried every run: full checks while it is on, a
#                   short report while it is off, never alerts
#   decommissioned  not run, its reports and history are kept
#
# Each host folder, <site reports>/systems/<host>, keeps the changes in
# status.log, one line each, never purged:
#
#   <epoch>\t<active|standby|poweredoff|decommissioned|on|off|reused>\t<note>
#
# on and off are the powered off host found on or off, reused is a
# decommissioned host name used again, which makes it active.
# -----------------------------------------------------------
DRSM_STATUSES="active standby poweredoff decommissioned"
DRSM_STATUS_LOG="status.log"

function drsm_status_valid()
{
    # True when $1 is a host status
    local s
    for s in ${DRSM_STATUSES}; do
	if [ "${1}" == "${s}" ]; then return 0; fi
    done
    return 1
}

function drsm_status_last()
{
    # Last status line of status log $1: prints "<epoch>\t<status>\t<note>",
    # a reused line as active. Returns 1 when the log has none.
    local t s n lt="" ls="" ln=""
    if [ ! -r "${1}" ]; then return 1; fi
    while IFS=$'\t' read -r t s n || [ -n "${t}" ]
    do
	if [[ ! "${t}" =~ ^[0-9]+$ ]]; then continue; fi
	if [ "${s}" == "reused" ]; then s="active"; fi
	if drsm_status_valid "${s}"; then lt="${t}"; ls="${s}"; ln="${n}"; fi
    done < "${1}"
    if [ "${ls}" == "" ]; then return 1; fi
    printf '%s\t%s\t%s\n' "${lt}" "${ls}" "${ln}"
    return 0
}

function drsm_status_power_last()
{
    # Last on or off line of status log $1 after its last status line:
    # prints "<epoch>\t<on|off>". Returns 1 when there is none.
    local t s n lt="" ls=""
    if [ ! -r "${1}" ]; then return 1; fi
    while IFS=$'\t' read -r t s n || [ -n "${t}" ]
    do
	if [[ ! "${t}" =~ ^[0-9]+$ ]]; then continue; fi
	case "${s}" in
	    on|off) lt="${t}"; ls="${s}" ;;
	    active|standby|poweredoff|decommissioned|reused) lt=""; ls="" ;;
	esac
    done < "${1}"
    if [ "${ls}" == "" ]; then return 1; fi
    printf '%s\t%s\n' "${lt}" "${ls}"
    return 0
}

function drsm_status_append()
{
    # Add a line to status log $1: $2 == epoch, $3 == kind, $4 == note.
    # Tabs and line breaks in the note become spaces.
    local note="${4}"
    note="${note//$'\t'/ }"
    note="${note//$'\r'/ }"
    note="${note//$'\n'/ }"
    mkdir -p "$(dirname "${1}")" || return 1
    printf '%s\t%s\t%s\n' "${2}" "${3}" "${note}" >> "${1}"
}

function drsm_status_decommissioned()
{
    # True when host folder $1 is decommissioned: its status.log ends
    # in a decommissioned status line
    local last
    last=$(drsm_status_last "${1}/${DRSM_STATUS_LOG}") || return 1
    [ "$(cut -f2 <<< "${last}")" == "decommissioned" ]
}

function drsm_span_text()
{
    # $1 seconds as "3d 4h", "4h 10m" or "10m"
    local s="${1:-0}"
    if [[ ! "${s}" =~ ^[0-9]+$ ]]; then s=0; fi
    if [ "${s}" -ge 86400 ]; then
	echo "$((s / 86400))d $(((s % 86400) / 3600))h"
    elif [ "${s}" -ge 3600 ]; then
	echo "$((s / 3600))h $(((s % 3600) / 60))m"
    else
	echo "$((s / 60))m"
    fi
}

function drsm_status_label()
{
    # Words for status $1
    case "${1}" in
	standby) echo "standby" ;;
	poweredoff) echo "powered off" ;;
	decommissioned) echo "decommissioned" ;;
	*) echo "active" ;;
    esac
}
# -----------------------------------------------------------
# *******************************
# ********* End of File *********
# *******************************
