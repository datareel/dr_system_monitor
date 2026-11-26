#!/bin/bash
# DRSM config example for development and testing from my user account

# Name of your site
export SITEID="TEST"

# Internal Web server setup
# UNIX path of our Web directory
export WWWdir=${HOME}/public_html/sysadmin
# Web path
export WWWvpath="/$(basename $WWWdir)" 
export REPORTdir=${WWWdir}/reports
export REPORTvpath=${WWWvpath}/reports
export REPORTarchive=${WWWdir}/reports/archive
export REPORTarchivevpath=${WWWvpath}/reports/archive
export CONFIGdir=${WWWdir}/config
export SITEincludes=${WWWdir}/site

# Setup umask, user name, and group name for the sysadmin account
umask 0002
export SYSADMIN_USERNAME=$(whoami)
export SYSADMIN_GROUPNAME=$(id -gn)

# Set the timezone
export TZ=UTC

# Purge and archive settings
# Age off $VARdir files in minutes
export TEMPfile_age=60
# Age off report files in days
export REPORTSfile_age=3
# Days of metrics history kept for the trends page, see lib/drsm_history.sh
export HISTORYdays=730
# Host status (STATUS= in a host file, see PLUGINS.md "Host status"). A
# site file or a host file can set each of these for its hosts.
# Hours with no report before a host is offline on the dashboard
export OFFLINE_HOURS=4
# Days a powered off host can stay off before it is a warning, then an
# error (not patched), on the dashboard only, never an alert
export POWEREDOFF_WARN_DAYS=14
export POWEREDOFF_ERROR_DAYS=30
# Age off offline report files in days
export OFFLINEfile_age=30
# Age off database and system backups
export BACKUP_age=30

# Our DRSM home directory
export DRSMHOME=${HOME}/drsm
if [ "$(whoami)" != "${SYSADMIN_USERNAME}" ]; then
    export DRSMHOME=/home/${SYSADMIN_USERNAME}/drsm
fi

# Offline permanent archive location, to keep offline report backups
export OFFLINEarchive=${DRSMHOME}/report_archives
if [ ! -d ${OFFLINEarchive} ]; then mkdir -p ${OFFLINEarchive}; fi

# Offline report name prefix
export OFFLINEprefix="drsm_report_archive"

# Backup directory
export BACKUPdir=${HOME}/backups
if [ ! -d ${BACKUPdir} ]; then mkdir -p ${BACKUPdir}; fi

# Set DIRs for logs, temp and spool files
export TEMPdir="/tmp/${SYSADMIN_USERNAME}/drsm"
export LOGdir="${TEMPdir}/logs"
export VARdir="${TEMPdir}/var"
export SPOOLdir="${TEMPdir}/spool"

if [ ! -d ${TEMPdir} ]; then mkdir -p ${TEMPdir}; fi
if [ ! -d ${LOGdir} ]; then mkdir -p ${LOGdir}; fi
if [ ! -d ${VARdir} ]; then mkdir -p ${VARdir}; fi
if [ ! -d ${SPOOLdir} ]; then mkdir -p ${SPOOLdir}; fi

if [ "$(whoami)" != "${SYSADMIN_USERNAME}" ]; then
    for d in ${TEMPdir} ${LOGdir} ${VARdir} ${SPOOLdir} ${OFFLINEarchive} ${BACKUPdir}; do
	chown ${SYSADMIN_USERNAME}:${SYSADMIN_GROUPNAME} ${d}
    done 
fi

# Postgres utils settings
export PSQL="psql"
export PG_DUMP="pg_dump"
export PG_RESTORE="pg_restore"
export VACUUMDB="vacuumdb"
# NOTE: If you are using different versions of Postgres you can reset
# NOTE: the ENV vars above per process, for example, for 9.2 servers:
## export LD_LIBRARY_PATH="/usr/local/pgsql-9.2/lib"
## export PSQL="/usr/local/pgsql-9.2/bin/psql"
## export PG_DUMP="/usr/local/pgsql-9.2/bin/pg_dump"
## export PG_RESTORE="/usr/local/pgsql-9.2/bin/pg_restore"
## export VACUUMDB="/usr/local/pgsql-9.2/bin/vacuumdb"
