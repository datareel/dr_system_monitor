<?php
// ------------------------------- //
// -------- Start of File -------- //
// ------------------------------- //
// ----------------------------------------------------------- //
// PHP Source Code File
// PHP Version: 7.2 or higher, tested with PHP 8
// Original Author(s): DataReel Software Development
// File Creation Date: 10/23/2026
// Date Last Modified: 11/26/2026
//
// Version control: 1.00
//
// Contributor(s):
// ----------------------------------------------------------- //
// ------------- Program Description and Details ------------- //
// ----------------------------------------------------------- //
/*
This file is part of the DataReel system monitor distribution.

Datareel is free software: you can redistribute it and/or modify it
under the terms of the GNU General Public License as published by the
Free Software Foundation, either version 3 of the License, or (at your
option) any later version.

Datareel software is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
General Public License for more details.

You should have received a copy of the GNU General Public License
along with the DataReel software distribution.  If not, see
<http://www.gnu.org/licenses/>.

Shared functions for the DRSM Web pages: report parsing, host
states, metrics, and the page layout. Reads the report files written
by bin/drsm_run.sh (plugin sections and status.json) and by the
older system_report.sh and system_check.sh scripts.

Keep this file PHP 7.2 compatible: no arrow functions, no ??=, no
str_contains(), no match, no trailing commas in calls.

Optional settings, set them in config/drsm.php:

$SITEtitle      = 'DR System Monitor';  // Name in the page header
$REFRESHseconds = 60;   // Page auto refresh, 0 turns it off
$STALEminutes   = 60;   // Host report age that counts as stale, 0 off
$OFFLINEhours   = 4;    // Host report age that counts as offline, 0 off;
                        // a site file or host file OFFLINE_HOURS wins
$DEMObuilt      = 0;    // Sample data build time, set by
                        // utils/make_web_demo.sh so report times
                        // stay recent on a live demo
$SITElogo       = '';   // Logo image URL shown before the site name
$SITEfooter     = 'DataReel System Monitor'; // Name in the page footer
$SITEhelp       = null; // Footer Help link: unset is the built in
                        // users guide (php/help.php), '' hides it, or
                        // your own page
$NAVextra       = array(); // Your own main menu items, each
                        // array("label" => "Windows", "url" => "/windows/",
                        //       "icon" => "windows", "sub" => array(
                        //       array("Name", "/url"), ...))
                        // icon and sub are optional
$NAVhome        = array(); // Your own main page as the first menu item
                        // and the brand link: array("label" => "Status",
                        // "url" => "/dashboard/status.php", "icon" => "check");
                        // its page uses drsm_page_start($title, "home")
$NAVurl         = array(); // Send built in menu items elsewhere, by key:
                        // overview, heatmap, hosts, trends, checks, ext
                        // array("hosts" => "/dashboard/myhosts.php")
$NAVsub         = array(); // Replace a built in submenu, by key:
                        // array("heatmap" => array(array("Wall", "/wall.php")))
$EXTreports     = '';   // Other script reports, see drsm_ext.php
$MESSAGESfile   = '';   // Status messages, default ${CONFIGdir}/messages.conf,
                        // see drsm_messages.php
$METRICSskip    = array(); // Platforms or groups with no resource
                        // metrics, such as array("windows") for Windows
                        // agents that send none: their hosts get no
                        // gauges and are left off the trends page and
                        // the resource use heat map
$LRAreportsDir  = '';   // Linux agent report server reports_dir, only
                        // on the server that receives the agent
                        // uploads: links the OpenSCAP HTML reports on
                        // the Vulnerabilities page (scap_report.php)
$UPLOADSdir     = '';   // Report server [hooks] dir, only on the
                        // server that receives the agent uploads:
                        // text and html hook uploads (upload_view.php)
$UPLOADdisplayDir = ''; // Site display plug-ins for hook uploads,
                        // default php/uploads, see drsm_uploads.php
$PAGElayout     = 'meters'; // Overview, Heat map, Organizations: meters
                        // (round percentage meters and the heat map
                        // mosaic) or cards (host cards and the host by
                        // check table); viewers can switch, see
                        // drsm_meters.php for the $METER settings

Login for access from outside the internal networks is off by
default, see drsm_auth.php for the $AUTH settings.
*/
// ----------------------------------------------------------- //
// SCRIPT CONTENT STARTS BELOW.

if(!isset($SITEtitle) || $SITEtitle == "") $SITEtitle = "DR System Monitor";
if(!isset($REFRESHseconds)) $REFRESHseconds = 60;
if(!isset($STALEminutes)) $STALEminutes = 60;
if(!isset($OFFLINEhours)) $OFFLINEhours = 4;
if(!isset($DEMObuilt)) $DEMObuilt = 0;
if(!isset($REPORTvpath)) $REPORTvpath = "{$WWWvpath}/reports";
if(!isset($REPORTarchivevpath)) $REPORTarchivevpath = "{$REPORTvpath}/archive";

// Report times are stored as UNIX epoch seconds
date_default_timezone_set(@date_default_timezone_get());

// Largest report file we will read, bigger files are cut
define("DRSM_MAX_REPORT_BYTES", 4194304);

// Sample data keeps its age relative to now instead of its build time
function drsm_demo_time($t)
{
  global $DEMObuilt;
  if($DEMObuilt > 0 && $t > 0) return $t + (time() - (int)$DEMObuilt);
  return $t;
}

function h($s)
{
  return htmlspecialchars((string)$s, ENT_QUOTES, "UTF-8");
}

function drsm_url($page, $args = array())
{
  global $WWWvpath;
  $url = "{$WWWvpath}/php/{$page}";
  if(count($args) > 0) $url .= "?" . http_build_query($args);
  return $url;
}

// Archived reports. With login on they are read through archive.php,
// since the report folder itself is not covered by the login.
function drsm_archive_url($host = "", $prefix = "", $site = DRSM_LEGACY_SITE)
{
  global $REPORTvpath, $REPORTarchivevpath, $AUTHenable;
  // Login, or visitors limited to some sites: the folders are not covered
  if(!empty($AUTHenable) || drsm_auth_scoped()) {
    $args = array();
    if($host != "") $args["h"] = $host;
    if($prefix != "") $args["p"] = $prefix;
    if($site != DRSM_LEGACY_SITE) $args["site"] = $site;
    return drsm_url("archive.php", $args);
  }
  if($host != "") return drsm_site_vpath($site) . "/systems/" . rawurlencode($host) . "/archive/";
  if($site != DRSM_LEGACY_SITE) return drsm_site_vpath($site) . "/archive/";
  return "{$REPORTarchivevpath}/";
}

// Severity order used to pick the worst state. OFFLINE ranks with ERROR,
// DECOMMISSIONED below everything
function drsm_state_rank($state)
{
  $ranks = array("DECOMMISSIONED" => -1, "OK" => 0, "UNKNOWN" => 1, "WARNING" => 2, "STALE" => 3, "ERROR" => 4, "OFFLINE" => 4);
  return isset($ranks[$state]) ? $ranks[$state] : 1;
}

function drsm_worst($a, $b)
{
  return (drsm_state_rank($b) > drsm_state_rank($a)) ? $b : $a;
}

function drsm_state_class($state)
{
  $classes = array("OK" => "ok", "WARNING" => "warn", "ERROR" => "err", "UNKNOWN" => "unk", "STALE" => "stale",
                   "OFFLINE" => "err", "DECOMMISSIONED" => "decom", "STANDBY" => "standby", "POWEREDOFF" => "poweredoff");
  return isset($classes[$state]) ? $classes[$state] : "unk";
}

function drsm_state_label($state)
{
  $labels = array("OK" => "OK", "WARNING" => "Warning", "ERROR" => "Error", "UNKNOWN" => "Unknown", "STALE" => "Stale",
                  "OFFLINE" => "Offline", "DECOMMISSIONED" => "Decommissioned", "STANDBY" => "Standby",
                  "POWEREDOFF" => "Powered off");
  return isset($labels[$state]) ? $labels[$state] : $state;
}

function drsm_badge($state, $extra = "")
{
  $cls = drsm_state_class($state);
  return "<span class=\"badge {$cls}\"><span class=\"dot\"></span>" . h(drsm_state_label($state)) . h($extra) . "</span>";
}

// Level of one report line: ERROR, WARNING, UNKNOWN, INFO or ""
function drsm_line_level($line)
{
  if(strpos($line, "ERROR - ") !== false) return "ERROR";
  if(strpos($line, "WARNING - ") !== false) return "WARNING";
  if(strpos($line, "IMPACT - ") === 0) return "ERROR";
  if(strpos($line, "UNKNOWN - ") === 0) return "UNKNOWN";
  if(strpos($line, "INFO - ") === 0) return "INFO";
  if(strpos($line, "METRIC ") === 0) return "METRIC";
  if(strpos($line, "DETAIL ") === 0) return "DETAIL";
  // Page data from plugins, such as cluster/drcm and linux/vulnerabilities, not for people
  if(preg_match('/^(DRCM|VULN|UPLOAD) [a-z]+\|/', $line)) return "DATA";
  return "";
}

function drsm_read_lines($fname)
{
  if(!is_readable($fname)) return false;
  $data = @file_get_contents($fname, false, null, 0, DRSM_MAX_REPORT_BYTES);
  if($data === false) return false;
  return preg_split('/\r\n|\n|\r/', rtrim($data, "\r\n"));
}

/*
Parse a host or group report. Returns:
  fields   header NAME:value pairs (first value wins)
  sections plugin sections from drsm_run.sh, each with id, state,
           secs, lines
  pre      lines before the first section
  messages ERROR, WARNING and UNKNOWN lines with their plugin
  metrics  name => list of array(labels, value)
  details  host facts from DETAIL name=value lines, name => value
  state    worst state found in the lines and sections
*/
function drsm_parse_report($fname)
{
  $r = array("fields" => array(), "sections" => array(), "pre" => array(),
             "messages" => array(), "metrics" => array(), "details" => array(), "state" => "OK",
             "exists" => false, "mtime" => 0);
  $lines = drsm_read_lines($fname);
  if($lines === false) return $r;
  $r["exists"] = true;
  $r["mtime"] = drsm_demo_time((int)@filemtime($fname));

  $cur = -1;
  foreach($lines as $line) {
    if(preg_match('/^=== (\S+) \[([A-Z]+)\] (\d+)s ===$/', $line, $m)) {
      $r["sections"][] = array("id" => $m[1], "state" => $m[2], "secs" => (int)$m[3], "lines" => array());
      $cur = count($r["sections"]) - 1;
      $r["state"] = drsm_worst($r["state"], $m[2]);
      continue;
    }
    $plugin = ($cur >= 0) ? $r["sections"][$cur]["id"] : "";
    if($cur >= 0) {
      $r["sections"][$cur]["lines"][] = $line;
    }
    else {
      $r["pre"][] = $line;
      // Header fields are NAME:value, split on the first colon only
      // since values such as descriptions can contain colons
      if(preg_match('/^([A-Z_]+):(.*)$/', $line, $m) && !isset($r["fields"][$m[1]])) {
        $r["fields"][$m[1]] = trim($m[2]);
      }
    }
    $level = drsm_line_level($line);
    if($level == "ERROR" || $level == "WARNING" || $level == "UNKNOWN") {
      $r["messages"][] = array("level" => $level, "text" => $line, "plugin" => $plugin);
      if($level != "UNKNOWN") $r["state"] = drsm_worst($r["state"], $level);
    }
    else if($level == "METRIC" && preg_match('/^METRIC ([A-Za-z0-9_.]+)(\{.*\})?=(-?[0-9.]+)/', $line, $m)) {
      $r["metrics"][$m[1]][] = array($m[2], (float)$m[3]);
    }
    else if($level == "DETAIL" && preg_match('/^DETAIL ([^=]{1,64})=(.*)$/', $line, $m)) {
      if(!isset($r["details"][$m[1]])) $r["details"][$m[1]] = trim($m[2]);
    }
  }
  return $r;
}

function drsm_metric_max($metrics, $name, &$labels)
{
  $labels = "";
  if(!isset($metrics[$name])) return null;
  $best = null;
  foreach($metrics[$name] as $mv) {
    if($best === null || $mv[1] > $best) {
      $best = $mv[1];
      $labels = $mv[0];
    }
  }
  return $best;
}

// First number on a "Label: N" line in a plugin section
function drsm_section_number($sections, $id, $label)
{
  foreach($sections as $s) {
    if($s["id"] != $id) continue;
    foreach($s["lines"] as $line) {
      if(strpos($line, $label) === 0 && preg_match('/(-?[0-9.]+)/', substr($line, strlen($label)), $m)) {
        return (float)$m[1];
      }
    }
  }
  return null;
}

// The heat map metrics, all as percentages
function drsm_metric_columns()
{
  return array(
    "cpu"  => array("label" => "CPU",    "title" => "CPU used"),
    "mem"  => array("label" => "Memory", "title" => "Memory used"),
    "disk" => array("label" => "Disk",   "title" => "Fullest file system"),
    "load" => array("label" => "Load",   "title" => "15 minute load per CPU"),
    "swap" => array("label" => "Swap",   "title" => "Swap used")
  );
}

function drsm_host_metrics($rep)
{
  $out = array();
  $m = $rep["metrics"];
  $s = $rep["sections"];
  $labels = "";

  $v = drsm_metric_max($m, "cpu_used_pct", $labels);
  if($v !== null) $out["cpu"] = array("pct" => $v, "text" => round($v) . "%");

  $avail = drsm_metric_max($m, "mem_available_mb", $labels);
  $total = drsm_section_number($s, "core/memory", "Total physical:");
  if(!$total) $total = drsm_metric_max($m, "mem_total_mb", $labels);
  if($avail !== null && $total) {
    $pct = max(0, min(100, 100 - ($avail / $total * 100)));
    $out["mem"] = array("pct" => $pct, "text" => round($pct) . "%", "detail" => round($avail) . " MB free of " . round($total) . " MB");
  }

  $v = drsm_metric_max($m, "disk_used_pct", $labels);
  if($v !== null) {
    $mount = "";
    if(preg_match('/mount="([^"]*)"/', $labels, $mm)) $mount = $mm[1];
    $out["disk"] = array("pct" => $v, "text" => round($v) . "%", "detail" => $mount);
  }

  $v = drsm_metric_max($m, "load_15m", $labels);
  $cpus = drsm_section_number($s, "core/load", "Number of CPUs:");
  if(!$cpus) $cpus = drsm_metric_max($m, "cpu_count", $labels);
  if($v !== null && $cpus) {
    $out["load"] = array("pct" => $v / $cpus * 100, "text" => (string)$v, "detail" => "{$v} on {$cpus} CPUs");
  }

  $v = drsm_metric_max($m, "swap_used_mb", $labels);
  $total = drsm_section_number($s, "core/memory", "Total SWAP:");
  if(!$total) $total = drsm_metric_max($m, "swap_total_mb", $labels);
  if($v !== null && $total) {
    $pct = $v / $total * 100;
    $out["swap"] = array("pct" => $pct, "text" => round($pct) . "%", "detail" => round($v) . " MB of " . round($total) . " MB");
  }
  return $out;
}

// Heat level 0 to 5 for a percentage
function drsm_heat_level($pct)
{
  if($pct === null) return -1;
  if($pct >= 95) return 5;
  if($pct >= 85) return 4;
  if($pct >= 70) return 3;
  if($pct >= 50) return 2;
  if($pct >= 25) return 1;
  return 0;
}

function drsm_valid_host($n)
{
  return (bool)(preg_match('/^[A-Za-z0-9][A-Za-z0-9._-]*$/', $n) && strpos($n, "..") === false);
}

/*
Load one host from <site reports>/systems/<host>, ${REPORTdir}/systems
for the default site. Plugin states come from status.json when
drsm_run.sh wrote one, otherwise from the report text.
*/
function drsm_load_host($hostdir, $site = DRSM_LEGACY_SITE)
{
  global $STALEminutes, $OFFLINEhours;
  $dir = drsm_site_dir($site) . "/systems/{$hostdir}";
  $rep = drsm_parse_report("{$dir}/{$hostdir}_report.txt");
  $f = $rep["fields"];
  $sites = drsm_all_sites();
  $stale = isset($sites[$site]) ? $sites[$site]["stale_minutes"] : $STALEminutes;
  // Offline hours: the host's own (drsm_run.sh writes OFFLINE_HOURS:
  // from the host file, site file or ~/.drsm.sh), else the site's, else
  // $OFFLINEhours
  $offh = isset($sites[$site]["offline_hours"]) && $sites[$site]["offline_hours"] !== null ? $sites[$site]["offline_hours"] : (int)$OFFLINEhours;
  if(isset($f["OFFLINE_HOURS"]) && ctype_digit($f["OFFLINE_HOURS"])) $offh = (int)$f["OFFLINE_HOURS"];
  $host = array(
    "name" => $hostdir,
    "site" => $site,
    "key" => drsm_host_key($hostdir, $site),
    "description" => isset($f["DESCRIPTION"]) ? $f["DESCRIPTION"] : "",
    "impact" => isset($f["IMPACT"]) ? $f["IMPACT"] : "",
    "group" => drsm_group_canon(isset($f["GROUP"]) ? $f["GROUP"] : ""),
    "platform" => isset($f["PLATFORM"]) ? $f["PLATFORM"] : "",
    "collector" => isset($f["COLLECTOR"]) ? $f["COLLECTOR"] : "",
    "time" => (isset($f["ETIME"]) && ctype_digit($f["ETIME"])) ? drsm_demo_time((int)$f["ETIME"]) : $rep["mtime"],
    "plugins" => array(),
    "report" => $rep,
    "state" => $rep["state"],
    "stale" => false,
    "offline" => false,
    "offline_hours" => $offh,
    "note" => "",
    "status" => "active",
    "status_since" => 0,
    "status_note" => "",
    "status_events" => array(),
    "power" => "",
    "reported_again" => 0
  );

  // Host status: status.log, else the report's STATUS: header
  $json = @file_get_contents("{$dir}/status.json");
  $status = ($json !== false) ? json_decode($json, true) : null;
  if(!is_array($status)) $status = array();
  $host["status_events"] = drsm_status_events($dir);
  $cur = drsm_status_current($host["status_events"]);
  if($cur !== null) {
    $host["status"] = $cur["status"];
    $host["status_since"] = $cur["time"];
    $host["status_note"] = $cur["note"];
  }
  else if(isset($f["STATUS"]) && in_array($f["STATUS"], drsm_statuses())) {
    $host["status"] = $f["STATUS"];
    $host["status_since"] = (isset($f["STATUS_SINCE"]) && ctype_digit($f["STATUS_SINCE"])) ? drsm_demo_time((int)$f["STATUS_SINCE"]) : 0;
  }
  if($host["status"] == "poweredoff" && isset($status["power"])) $host["power"] = (string)$status["power"];

  if($host["status"] == "decommissioned") {
    // Kept for its history, never stale or offline, in no counts
    $host["state"] = "DECOMMISSIONED";
    foreach($rep["sections"] as $s) $host["plugins"][$s["id"]] = array("state" => $s["state"], "secs" => $s["secs"], "msgs" => array());
    $host["note"] = "Decommissioned" . ($host["status_since"] ? " on " . date("M j, Y", $host["status_since"]) : "") . ($host["status_note"] != "" ? ": " . $host["status_note"] : "");
    $again = @file_get_contents("{$dir}/agent_after_decommission");
    if($again !== false && ctype_digit(trim($again)) && (int)trim($again) > $host["status_since"]) {
      $host["reported_again"] = drsm_demo_time((int)trim($again));
    }
    $host["metrics"] = array();
    $host["nometrics"] = true;
    return $host;
  }

  if(!$rep["exists"]) {
    // A new host before its first run, or a report folder left behind
    $host["state"] = "UNKNOWN";
    $host["note"] = "Waiting for the first report";
    return $host;
  }

  $secs = array();
  foreach($rep["sections"] as $s) $secs[$s["id"]] = $s;

  if(isset($status["plugins"]) && is_array($status["plugins"])) {
    foreach($status["plugins"] as $p) {
      if(!isset($p["id"]) || !isset($p["state"])) continue;
      $host["plugins"][$p["id"]] = array("state" => (string)$p["state"], "secs" => isset($p["secs"]) ? (int)$p["secs"] : 0);
      $host["state"] = drsm_worst($host["state"], (string)$p["state"]);
    }
    if(isset($status["group"]) && $status["group"] != "") $host["group"] = drsm_group_canon((string)$status["group"]);
  }
  else {
    foreach($secs as $id => $s) $host["plugins"][$id] = array("state" => $s["state"], "secs" => $s["secs"]);
  }

  // Count each plugin's problem lines for the tooltips
  foreach($host["plugins"] as $id => $p) {
    $host["plugins"][$id]["msgs"] = array();
  }
  foreach($rep["messages"] as $msg) {
    if($msg["plugin"] != "" && isset($host["plugins"][$msg["plugin"]])) {
      $host["plugins"][$msg["plugin"]]["msgs"][] = $msg["text"];
    }
  }

  // Agent hosts (wra and lra collectors): drsm_run.sh writes a new
  // report every run from the agent's last report, so the host is only
  // as current as that agent report. Its age is the windows/checkin or
  // linux/checkin metric (drsm_run.sh writes it too when it skips the
  // plugins), else the agent time in status.json; a host whose agent
  // stopped reporting (powered off, offline, agent stopped) is not
  // reporting.
  foreach(array("wra_report_age_seconds", "lra_report_age_seconds") as $mn) {
    $lab = "";
    $age = drsm_metric_max($rep["metrics"], $mn, $lab);
    if($age !== null && $host["time"] > 0) {
      $host["agent_time"] = $host["time"] - max(0, (int)$age);
      break;
    }
  }
  if(!isset($host["agent_time"]) && isset($status["agent_time"]) && (int)$status["agent_time"] > 0) {
    $host["agent_time"] = drsm_demo_time((int)$status["agent_time"]);
  }
  $agent = isset($host["agent_time"]);
  $seen = $agent ? $host["agent_time"] : $host["time"];
  $why = isset($status["offline"]) ? (string)$status["offline"] : "";
  if($host["status"] == "poweredoff" && $host["power"] == "off") {
    // Off: a short report every run, only stale when the runs stop
    $agent = false;
    $seen = $host["time"];
    $why = "";
  }
  $whys = array("ping" => "did not answer ping", "connect" => "the collector cannot connect", "agent" => "agent report missing");
  if($why != "" && isset($whys[$why])) {
    // The last run found it offline
    $host["offline"] = true;
    $host["note"] = "Offline, " . $whys[$why] . (($agent && $seen > 0) ? " for " . drsm_span_text(time() - $seen) : "");
  }
  else if($offh > 0 && $seen > 0 && (time() - $seen) > ($offh * 3600)) {
    $host["offline"] = true;
    $host["note"] = "Offline, " . ($agent ? "no agent report" : "no report") . " for " . drsm_span_text(time() - $seen);
  }
  if($host["offline"]) {
    $host["stale"] = true;
    $host["state"] = "OFFLINE";
  }
  else if($stale > 0 && $agent && (time() - $host["agent_time"]) > ($stale * 60)) {
    $host["stale"] = true;
    $host["state"] = drsm_worst($host["state"], "STALE");
    $host["note"] = "No agent report for over " . drsm_age_text($stale * 60) . ", last one " . drsm_age_text(time() - $host["agent_time"]) . " ago";
  }
  else if($stale > 0 && $host["time"] > 0 && (time() - $host["time"]) > ($stale * 60)) {
    $host["stale"] = true;
    $host["state"] = drsm_worst($host["state"], "STALE");
    $host["note"] = "Last report is over " . drsm_age_text($stale * 60) . " old";
  }
  $host["metrics"] = drsm_host_metrics($rep);
  $host["nometrics"] = drsm_metrics_skipped($host);
  if($host["nometrics"]) $host["metrics"] = array();
  return $host;
}

/*
Host status, see lib/drsm_status.sh: active, standby, poweredoff or
decommissioned, from systems/<host>/status.log lines
"<epoch>\t<status|on|off|reused>\t<note>".
*/
function drsm_statuses()
{
  return array("active", "standby", "poweredoff", "decommissioned");
}

// The lines of a host folder's status.log, oldest first: time, kind, note
function drsm_status_events($dir)
{
  $out = array();
  $lines = drsm_read_lines("{$dir}/status.log");
  if($lines === false) return $out;
  $kinds = array_merge(drsm_statuses(), array("on", "off", "reused"));
  foreach($lines as $line) {
    $p = explode("\t", $line, 3);
    if(count($p) < 2 || !ctype_digit($p[0]) || !in_array($p[1], $kinds)) continue;
    $out[] = array("time" => drsm_demo_time((int)$p[0]), "kind" => $p[1], "note" => isset($p[2]) ? trim($p[2]) : "");
  }
  return $out;
}

// The last status of status.log events, reused is active; null for none
function drsm_status_current($events)
{
  $cur = null;
  foreach($events as $e) {
    if($e["kind"] == "on" || $e["kind"] == "off") continue;
    $cur = array("status" => ($e["kind"] == "reused") ? "active" : $e["kind"], "time" => $e["time"], "note" => $e["note"]);
  }
  return $cur;
}

// Seconds as "3d 4h", "4h 10m" or "10m", as lib/drsm_status.sh
function drsm_span_text($secs)
{
  $s = max(0, (int)$secs);
  if($s >= 86400) return floor($s / 86400) . "d " . floor(($s % 86400) / 3600) . "h";
  if($s >= 3600) return floor($s / 3600) . "h " . floor(($s % 3600) / 60) . "m";
  return floor($s / 60) . "m";
}

// Status badge text for a host that is not active, "" for active
function drsm_status_text($hst)
{
  if(!isset($hst["status"])) return "";
  if($hst["status"] == "standby") return "Standby" . ($hst["status_since"] ? " " . drsm_span_text(time() - $hst["status_since"]) : "");
  if($hst["status"] == "poweredoff") return ($hst["power"] == "off") ? "Powered off" : "Powered off mode";
  if($hst["status"] == "decommissioned") return "Decommissioned" . ($hst["status_since"] ? " " . date("M j, Y", $hst["status_since"]) : "");
  return "";
}

// Status badge for a host that is not active, "" for active
function drsm_status_badge($hst)
{
  $t = drsm_status_text($hst);
  // The state badge already says Decommissioned, its note and banner
  // give the date
  if($hst["status"] == "decommissioned") return "";
  if($t == "") return "";
  $cls = array("standby" => "standby", "poweredoff" => "poweredoff", "decommissioned" => "decom");
  $tip = ($hst["status_note"] != "") ? " title=\"" . h($hst["status_note"]) . "\"" : "";
  return "<span class=\"hstatus " . h($cls[$hst["status"]]) . "\"{$tip}>" . h($t) . "</span>";
}

/*
The state a host counts as in totals and in the worst state of a page,
site or tile: "" for standby and decommissioned hosts, which count in
none, ERROR for an offline host. Pages still show the host's own state.
*/
function drsm_count_state($hst)
{
  if(isset($hst["status"]) && ($hst["status"] == "standby" || $hst["status"] == "decommissioned")) return "";
  return ($hst["state"] == "OFFLINE") ? "ERROR" : $hst["state"];
}

/*
Show decommissioned hosts on the Overview, Heat map, Organizations and
host lists: decom=1 or decom=0 in the URL, then the drsm_decom cookie,
like the tier filter. Off by default.
*/
function drsm_show_decom()
{
  global $WWWvpath;
  static $v = null;
  if($v !== null) return $v;
  if(isset($_GET["decom"]) && ($_GET["decom"] === "1" || $_GET["decom"] === "0")) {
    $v = ($_GET["decom"] === "1");
    if(!headers_sent()) {
      $path = ($WWWvpath != "") ? "{$WWWvpath}/" : "/";
      if($v) header("Set-Cookie: drsm_decom=1; Path={$path}; Max-Age=31536000; SameSite=Lax", false);
      else header("Set-Cookie: drsm_decom=; Path={$path}; Max-Age=0; SameSite=Lax", false);
    }
    return $v;
  }
  $v = (isset($_COOKIE["drsm_decom"]) && $_COOKIE["drsm_decom"] === "1");
  return $v;
}

// Decommissioned hosts drsm_load_hosts() left out, and shown
$DRSM_DECOM = array("hidden" => 0, "shown" => 0);

// "Show decommissioned" link for $page, only when there are some
function drsm_decom_toggle($page, $args = array())
{
  global $DRSM_DECOM;
  if($DRSM_DECOM["hidden"] + $DRSM_DECOM["shown"] == 0) return "";
  $on = drsm_show_decom();
  $n = $on ? $DRSM_DECOM["shown"] : $DRSM_DECOM["hidden"];
  $label = ($on ? "Hide decommissioned" : "Show decommissioned") . " ({$n})";
  return "<a class=\"decom-toggle\" href=\"" . h(drsm_url($page, $args + array("decom" => $on ? "0" : "1"))) . "\"" . ($on ? " aria-pressed=\"true\"" : " aria-pressed=\"false\"") . ">" . h($label) . "</a>";
}

// "2 in standby, 1 powered off." for a page's subline
function drsm_status_counts_text($c)
{
  $p = array();
  if(!empty($c["STANDBY"])) $p[] = (int)$c["STANDBY"] . " in standby";
  if(!empty($c["POWEREDOFF"])) $p[] = (int)$c["POWEREDOFF"] . " powered off";
  return (count($p) > 0) ? ucfirst(implode(", ", $p)) . ", no alerts." : "";
}

// Banner for the host and trends pages of a host that is not active
function drsm_status_banner($hst)
{
  if(!isset($hst["status"]) || $hst["status"] == "active") return "";
  if($hst["status"] == "decommissioned") {
    $t = "Decommissioned" . ($hst["status_since"] ? " on " . date("M j, Y", $hst["status_since"]) : "") . ($hst["status_note"] != "" ? ": " . $hst["status_note"] : "");
    if($hst["reported_again"]) $t .= ". " . $hst["name"] . " reported again after it was decommissioned, " . date("M j, Y g:i A", $hst["reported_again"]);
    return "<div class=\"callout decom\">" . drsm_icon("archive") . "<span>" . h($t) . "</span></div>";
  }
  if($hst["status"] == "standby") {
    $t = "In standby" . ($hst["status_since"] ? " for " . drsm_span_text(time() - $hst["status_since"]) : "") . ($hst["status_note"] != "" ? ": " . $hst["status_note"] : "") . ". Checks run, no alerts.";
    return "<div class=\"callout standby\">" . drsm_icon("pause") . "<span>" . h($t) . "</span></div>";
  }
  $t = ($hst["power"] == "off") ? "Powered off. No checks while it is off, no alerts." : "Powered off mode, the host is on. Checks run, no alerts.";
  if($hst["status_note"] != "") $t = rtrim($t, ".") . ". " . $hst["status_note"];
  return "<div class=\"callout poweredoff\">" . drsm_icon("pause") . "<span>" . h($t) . "</span></div>";
}

// True for a host whose platform or group is in $METRICSskip
function drsm_metrics_skipped($host)
{
  global $METRICSskip;
  if(!isset($METRICSskip) || !is_array($METRICSskip) || count($METRICSskip) == 0) return false;
  $skip = array_map("strtolower", $METRICSskip);
  return in_array(strtolower($host["platform"]), $skip) || in_array(strtolower($host["group"]), $skip);
}

/*
Every host in a scope, keyed by drsm_host_key(): "" for every visible
site, an organization, or org/site. With no argument, the scope picked
in the page header.
*/
function drsm_load_hosts($scope = null)
{
  global $DRSM_DECOM;
  $DRSM_DECOM = array("hidden" => 0, "shown" => 0);
  if($scope === null) $scope = drsm_scope();
  $hosts = array();
  foreach(drsm_scope_sites($scope) as $site => $s) {
    $dir = drsm_site_dir($site) . "/systems";
    if(!is_dir($dir)) continue;
    $names = scandir($dir);
    if($names === false) continue;
    foreach($names as $name) {
      // Skip hidden files and anything that is not a host directory
      if(substr($name, 0, 1) == ".") continue;
      if(!drsm_valid_host($name) || !is_dir("{$dir}/{$name}")) continue;
      $hst = drsm_load_host($name, $site);
      // Decommissioned hosts only with the Show decommissioned switch
      if($hst["status"] == "decommissioned") {
        if(!drsm_show_decom()) { $DRSM_DECOM["hidden"]++; continue; }
        $DRSM_DECOM["shown"]++;
      }
      $hosts[drsm_host_key($name, $site)] = $hst;
    }
  }
  uasort($hosts, function($a, $b) {
    $d = strcmp($a["name"], $b["name"]);
    return ($d != 0) ? $d : strcmp($a["site"], $b["site"]);
  });
  return $hosts;
}

// Hosts split by site, in site order
function drsm_hosts_by_site($hosts, $sites)
{
  $out = array();
  foreach($sites as $id => $s) $out[$id] = array();
  foreach($hosts as $key => $hst) $out[$hst["site"]][$key] = $hst;
  return $out;
}

// Add one host to state counts $c: standby hosts count as STANDBY only,
// decommissioned hosts in none, offline hosts as ERROR and OFFLINE,
// powered off hosts in their state and POWEREDOFF
function drsm_count_host(&$c, $hst)
{
  $st = isset($hst["status"]) ? $hst["status"] : "active";
  if($st == "decommissioned") return;
  if(isset($c["total"])) $c["total"]++;
  if($st == "standby") {
    $c["STANDBY"] = isset($c["STANDBY"]) ? $c["STANDBY"] + 1 : 1;
    return;
  }
  if($st == "poweredoff") $c["POWEREDOFF"] = isset($c["POWEREDOFF"]) ? $c["POWEREDOFF"] + 1 : 1;
  if($hst["state"] == "OFFLINE") $c["OFFLINE"] = isset($c["OFFLINE"]) ? $c["OFFLINE"] + 1 : 1;
  $k = drsm_count_state($hst);
  $c[$k] = isset($c[$k]) ? $c[$k] + 1 : 1;
}

function drsm_host_counts($hosts)
{
  $c = array("total" => 0, "OK" => 0, "WARNING" => 0, "ERROR" => 0, "STALE" => 0, "UNKNOWN" => 0,
             "OFFLINE" => 0, "STANDBY" => 0, "POWEREDOFF" => 0, "checks" => 0, "checks_bad" => 0);
  foreach($hosts as $hst) {
    drsm_count_host($c, $hst);
    if(drsm_count_state($hst) == "") continue;
    foreach($hst["plugins"] as $p) {
      $c["checks"]++;
      if($p["state"] == "ERROR" || $p["state"] == "WARNING") $c["checks_bad"]++;
    }
  }
  return $c;
}

/*
Tiers. A host's GROUP is its tier: dev, qa or ops. ops is another name
for production, which keeps its old report file names, so a host's
group is production for both and its tier is ops. Other groups are
tiers of their own. The tier filter on the Organizations, Heat map and
Hosts pages is kept like the site picker: tier= in the URL, then the
drsm_tier cookie.
*/
function drsm_group_canon($g)
{
  $g = strtolower(trim((string)$g));
  return ($g == "" || $g == "ops") ? "production" : $g;
}

function drsm_tier_id($group)
{
  $g = drsm_group_canon($group);
  return ($g == "production") ? "ops" : $g;
}

function drsm_tier_label($tier)
{
  return strtoupper($tier);
}

// Tiers of $hosts, in DEV, QA, OPS order, then any others A to Z
function drsm_tiers($hosts)
{
  $seen = array();
  foreach($hosts as $hst) $seen[drsm_tier_id($hst["group"])] = true;
  $out = array();
  foreach(array("dev", "qa", "ops") as $t) {
    if(isset($seen[$t])) { $out[] = $t; unset($seen[$t]); }
  }
  $rest = array_keys($seen);
  sort($rest);
  return array_merge($out, $rest);
}

// The tier filter, "" for all: tier= sets it and the cookie, tier=
// with no value clears both
function drsm_tier_from_request()
{
  global $WWWvpath;
  $v = null;
  if(isset($_GET["tier"]) && is_string($_GET["tier"])) {
    $v = strtolower(trim($_GET["tier"]));
    if($v != "" && !preg_match('/^[a-z0-9][a-z0-9_-]{0,31}$/', $v)) $v = null;
    if($v !== null && !headers_sent()) {
      $path = ($WWWvpath != "") ? "{$WWWvpath}/" : "/";
      if($v == "") header("Set-Cookie: drsm_tier=; Path={$path}; Max-Age=0; SameSite=Lax", false);
      else header("Set-Cookie: drsm_tier=" . rawurlencode($v) . "; Path={$path}; Max-Age=31536000; SameSite=Lax", false);
    }
  }
  if($v === null) {
    $v = (isset($_COOKIE["drsm_tier"]) && is_string($_COOKIE["drsm_tier"])) ? strtolower($_COOKIE["drsm_tier"]) : "";
    if(!preg_match('/^[a-z0-9][a-z0-9_-]{0,31}$/', $v)) $v = "";
  }
  return $v;
}

// Hosts of tier $tier, every host for ""
function drsm_tier_filter($hosts, $tier)
{
  if($tier == "") return $hosts;
  $out = array();
  foreach($hosts as $k => $hst) {
    if(drsm_tier_id($hst["group"]) == $tier) $out[$k] = $hst;
  }
  return $out;
}

// Small tier badge for a host
function drsm_tier_badge($group)
{
  $t = drsm_tier_id($group);
  return "<span class=\"tier tier-" . h($t) . "\" title=\"Tier\">" . h(drsm_tier_label($t)) . "</span>";
}

// Tier buttons: All and each tier in $tiers. $link($tier) builds the
// URL for a tier. Nothing when the hosts are all one tier.
function drsm_tier_buttons($tiers, $tier, $link)
{
  if(count($tiers) < 2 && $tier == "") return "";
  // A tier kept in the cookie that these hosts lack still shows, so
  // it can be seen and cleared
  if($tier != "" && !in_array($tier, $tiers)) $tiers[] = $tier;
  $out = "<div class=\"seg\" role=\"group\" aria-label=\"Tier\" data-tier-filter>";
  $out .= "<a href=\"" . h($link("")) . "\"" . ($tier == "" ? " class=\"active\" aria-current=\"page\"" : "") . ">All</a>";
  foreach($tiers as $t) {
    $out .= "<a href=\"" . h($link($t)) . "\"" . ($tier == $t ? " class=\"active\" aria-current=\"page\"" : "") . ">" . h(drsm_tier_label($t)) . "</a>";
  }
  return $out . "</div>";
}

function drsm_groups($hosts)
{
  $groups = array();
  foreach($hosts as $hst) $groups[$hst["group"]] = true;
  $groups = array_keys($groups);
  sort($groups);
  return $groups;
}

/*
Group reports written by system_check.sh, system_report.sh and
drsm_run.sh. Production has no suffix, other groups add _<group>:
system_check_<group>_report.txt and system_health_report_<group>.txt
*/
function drsm_group_report_file($kind, $group, $site = DRSM_LEGACY_SITE)
{
  $dir = drsm_site_dir($site);
  if($kind == "check") {
    return ($group == "production") ? "{$dir}/system_check_report.txt" : "{$dir}/system_check_{$group}_report.txt";
  }
  return ($group == "production") ? "{$dir}/system_health_report.txt" : "{$dir}/system_health_report_{$group}.txt";
}

// Group reports of every site in a scope, default the picked scope
function drsm_group_reports($scope = null)
{
  if($scope === null) $scope = drsm_scope();
  $out = array();
  foreach(drsm_scope_sites($scope) as $site => $s) {
    foreach(drsm_site_group_reports($site) as $gr) $out[] = $gr;
  }
  return $out;
}

function drsm_site_group_reports($site)
{
  $dir = drsm_site_dir($site);
  $groups = array("production" => true);
  foreach(array("system_check_*_report.txt", "system_health_report_*.txt") as $pat) {
    $found = glob("{$dir}/{$pat}");
    if(!is_array($found)) continue;
    foreach($found as $f) {
      $b = basename($f);
      if(preg_match('/^system_check_([A-Za-z0-9-]+)_report\.txt$/', $b, $m) && $m[1] != "report") $groups[$m[1]] = true;
      if(preg_match('/^system_health_report_([A-Za-z0-9-]+)\.txt$/', $b, $m) && $m[1] != "errors") $groups[$m[1]] = true;
    }
  }
  $out = array();
  foreach(array_keys($groups) as $g) {
    foreach(array("check", "health") as $kind) {
      $fname = drsm_group_report_file($kind, $g, $site);
      if($g != "production" && !file_exists($fname)) continue;
      $rep = drsm_parse_report($fname);
      $state = $rep["exists"] ? $rep["state"] : "ERROR";
      $out[] = array("group" => $g, "kind" => $kind, "state" => $state, "exists" => $rep["exists"], "site" => $site,
                     "time" => $rep["mtime"], "errors" => count($rep["messages"]));
    }
  }
  return $out;
}

function drsm_age_text($secs)
{
  if($secs < 90) return round($secs) . " seconds";
  if($secs < 5400) return round($secs / 60) . " minutes";
  if($secs < 129600) return round($secs / 3600) . " hours";
  return round($secs / 86400) . " days";
}

// A time shown as "5 min ago" in the browser, or with $absolute as the
// date and time in the viewer's own time zone
function drsm_time_html($epoch, $absolute = false)
{
  if(!$epoch) return "<span class=\"muted\">never</span>";
  $full = date("M j, Y g:i A T", $epoch);
  $attr = $absolute ? "data-abs" : "data-epoch";
  return "<time datetime=\"" . h(date("c", $epoch)) . "\" " . $attr . "=\"" . (int)$epoch . "\" title=\"" . h($full) . "\">" . h($full) . "</time>";
}

// Short name of a plugin id, storage/disk shows as disk
function drsm_plugin_short($id)
{
  $p = strrpos($id, "/");
  return ($p === false) ? $id : substr($id, $p + 1);
}

function drsm_plugin_anchor($id)
{
  return "p-" . preg_replace('/[^A-Za-z0-9_-]/', "-", $id);
}

function drsm_icon($name)
{
  $paths = array(
    "grid" => '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
    "heat" => '<rect x="3" y="3" width="5" height="5" rx="1"/><rect x="9.5" y="3" width="5" height="5" rx="1"/><rect x="16" y="3" width="5" height="5" rx="1"/><rect x="3" y="9.5" width="5" height="5" rx="1"/><rect x="9.5" y="9.5" width="5" height="5" rx="1"/><rect x="16" y="9.5" width="5" height="5" rx="1"/><rect x="3" y="16" width="5" height="5" rx="1"/><rect x="9.5" y="16" width="5" height="5" rx="1"/><rect x="16" y="16" width="5" height="5" rx="1"/>',
    "list" => '<path d="M8 6h13M8 12h13M8 18h13"/><circle cx="4" cy="6" r="1"/><circle cx="4" cy="12" r="1"/><circle cx="4" cy="18" r="1"/>',
    "net" => '<circle cx="12" cy="5" r="2.5"/><circle cx="5" cy="19" r="2.5"/><circle cx="19" cy="19" r="2.5"/><path d="M12 7.5v4M12 11.5l-5.5 5.5M12 11.5l5.5 5.5"/>',
    "sun" => '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
    "moon" => '<path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z"/>',
    "expand" => '<path d="M8 3H3v5M16 3h5v5M8 21H3v-5M16 21h5v-5"/>',
    "pause" => '<path d="M9 5v14M15 5v14"/>',
    "refresh" => '<path d="M20 12a8 8 0 1 1-2.3-5.7M20 4v5h-5"/>',
    "search" => '<circle cx="11" cy="11" r="7"/><path d="M20 20l-4-4"/>',
    "archive" => '<rect x="3" y="4" width="18" height="4" rx="1"/><path d="M5 8v11a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V8M10 12h4"/>',
    "back" => '<path d="M15 18l-6-6 6-6"/>',
    "alert" => '<path d="M12 3l9.5 17H2.5z"/><path d="M12 10v4M12 17.5v.5"/>',
    "check" => '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
    "lock" => '<rect x="4.5" y="10.5" width="15" height="10" rx="2"/><path d="M8 10.5V7.5a4 4 0 0 1 8 0v3"/>',
    "trend" => '<path d="M3 17l6-6 4 4 8-8"/><path d="M15 7h6v6"/>',
    "building" => '<path d="M4 21V5a1 1 0 0 1 1-1h9a1 1 0 0 1 1 1v16M15 9h4a1 1 0 0 1 1 1v11M2.5 21h19M8 8h3M8 12h3M8 16h3"/>',
    "cloud" => '<path d="M7 18a4.5 4.5 0 0 1-.6-9 6 6 0 0 1 11.5 1.5A3.75 3.75 0 0 1 17.5 18z"/>',
    "logout" => '<path d="M15 4h3a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-3M10 16l-4-4 4-4M6 12h10"/>',
    "link" => '<path d="M10 14a4.5 4.5 0 0 0 6.4 0l3.2-3.2a4.5 4.5 0 0 0-6.4-6.4L11.6 6"/><path d="M14 10a4.5 4.5 0 0 0-6.4 0l-3.2 3.2a4.5 4.5 0 0 0 6.4 6.4l1.6-1.6"/>',
    "external" => '<path d="M14 4h6v6M20 4l-9 9M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5"/>',
    "chevron" => '<path d="M6 9l6 6 6-6"/>',
    "file" => '<path d="M14 3H6a1 1 0 0 0-1 1v16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V8z"/><path d="M14 3v5h5M9 13h6M9 17h6"/>',
    "windows" => '<rect x="3" y="4" width="18" height="13" rx="1.5"/><path d="M8 21h8M12 17v4"/>',
    "layout" => '<rect x="3" y="3" width="18" height="18" rx="1.5"/><path d="M9 3v18M9 9h12"/>'
  );
  $p = isset($paths[$name]) ? $paths[$name] : "";
  return "<svg class=\"icon\" viewBox=\"0 0 24 24\" aria-hidden=\"true\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\">{$p}</svg>";
}

// Filled status icon for the heat map: check, triangle, X, ? or clock
function drsm_state_icon($state, $extra = "")
{
  $shapes = array(
    "ok" => '<circle cx="12" cy="12" r="10.5" fill="currentColor"/><path d="M7.2 12.4l3.2 3.2 6.4-6.8" fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>',
    "warn" => '<path d="M10.3 3.6a2 2 0 0 1 3.4 0l8.4 14.6a2 2 0 0 1-1.7 3H3.6a2 2 0 0 1-1.7-3z" fill="currentColor"/><path d="M12 9v4.6" stroke="#2a1700" stroke-width="2.6" stroke-linecap="round"/><circle cx="12" cy="17.3" r="1.5" fill="#2a1700"/>',
    "err" => '<circle cx="12" cy="12" r="10.5" fill="currentColor"/><path d="M8.3 8.3l7.4 7.4M15.7 8.3l-7.4 7.4" stroke="#fff" stroke-width="2.6" stroke-linecap="round"/>',
    "stale" => '<circle cx="12" cy="12" r="10.5" fill="currentColor"/><path d="M12 6.8V12l3.6 2.2" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>',
    "unk" => '<circle cx="12" cy="12" r="10.5" fill="currentColor"/><path d="M9.3 9.4a2.8 2.8 0 1 1 3.8 2.6c-.7.3-1.1.9-1.1 1.6v.4" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/><circle cx="12" cy="17.2" r="1.4" fill="#fff"/>'
  );
  $cls = drsm_state_class($state);
  $shape = isset($shapes[$cls]) ? $shapes[$cls] : $shapes["unk"];
  return "<svg class=\"sicon {$cls}{$extra}\" viewBox=\"0 0 24 24\" aria-hidden=\"true\">{$shape}</svg>";
}

// <link> and <script> tags for a custom site page_header.php
function drsm_head_assets()
{
  global $WWWvpath, $WWWdir;
  $v = @filemtime("{$WWWdir}/css/drsm.css");
  $out = "<link rel=\"stylesheet\" href=\"" . h("{$WWWvpath}/css/drsm.css?v={$v}") . "\">\n";
  if(file_exists("{$WWWdir}/site/custom.css")) {
    $out .= "<link rel=\"stylesheet\" href=\"" . h("{$WWWvpath}/site/custom.css?v=" . @filemtime("{$WWWdir}/site/custom.css")) . "\">\n";
  }
  $out .= "<link rel=\"icon\" type=\"image/svg+xml\" href=\"" . h("{$WWWvpath}/images/favicon.svg") . "\">\n";
  $out .= "<script src=\"" . h("{$WWWvpath}/js/drsm.js?v=" . @filemtime("{$WWWdir}/js/drsm.js")) . "\"></script>\n";
  return $out;
}

// Page layout. $PAGEtitle and $PAGEactive are read by default_header.php
function drsm_page_start($title, $active, $state = "")
{
  global $SITEincludes, $WWWdir, $WWWvpath, $SITEtitle, $REFRESHseconds, $PAGEtitle, $PAGEactive, $PAGEstate, $AUTHuser, $AUTHcsrf, $SITElogo, $EXTtitle;
  $PAGEtitle = $title;
  $PAGEactive = $active;
  $PAGEstate = $state;
  if(isset($SITEincludes) && file_exists("{$SITEincludes}/page_header.php")) {
    include_once("{$SITEincludes}/page_header.php");
  }
  else {
    include_once("{$WWWdir}/php/default_header.php");
  }
}

function drsm_page_end()
{
  global $SITEincludes, $WWWdir, $WWWvpath, $SITEtitle, $SITEfooter, $SITEhelp;
  if(isset($SITEincludes) && file_exists("{$SITEincludes}/page_footer.php")) {
    include_once("{$SITEincludes}/page_footer.php");
  }
  else {
    include_once("{$WWWdir}/php/default_footer.php");
  }
}

// $NAVhome cleaned, or null
function drsm_nav_home()
{
  global $NAVhome;
  if(!isset($NAVhome) || !is_array($NAVhome) || !isset($NAVhome["url"]) || $NAVhome["url"] == "") return null;
  return array("label" => isset($NAVhome["label"]) && $NAVhome["label"] != "" ? (string)$NAVhome["label"] : "Home",
               "url" => (string)$NAVhome["url"], "icon" => isset($NAVhome["icon"]) ? (string)$NAVhome["icon"] : "grid");
}

// Main menu items from $NAVextra, cleaned: key => array("label",
// "url", "icon", "sub" => array(array(label, url), ...))
function drsm_nav_extra()
{
  global $NAVextra;
  $out = array();
  if(!isset($NAVextra) || !is_array($NAVextra)) return $out;
  foreach($NAVextra as $i => $item) {
    if(!is_array($item) || !isset($item["label"]) || !isset($item["url"]) || $item["label"] == "") continue;
    $sub = array();
    if(isset($item["sub"]) && is_array($item["sub"])) {
      foreach($item["sub"] as $s) if(is_array($s) && count($s) >= 2) $sub[] = array((string)$s[0], (string)$s[1]);
    }
    $out["extra{$i}"] = array("label" => (string)$item["label"], "url" => (string)$item["url"],
                              "icon" => isset($item["icon"]) ? (string)$item["icon"] : "link", "sub" => $sub);
  }
  return $out;
}

// Organizations and sites
require_once("{$WWWdir}/php/drsm_sites.php");
// Other script reports
require_once("{$WWWdir}/php/drsm_ext.php");
// Status messages
require_once("{$WWWdir}/php/drsm_messages.php");
// DRCM clusters from the cluster/drcm plugin
require_once("{$WWWdir}/php/drsm_clusters.php");
// Vulnerability scans from the linux/vulnerabilities plugin
require_once("{$WWWdir}/php/drsm_vulns.php");
// Hook uploads: uploads/<id> plugins
require_once("{$WWWdir}/php/drsm_uploads.php");
// Page layouts: round meters (default) or cards
require_once("{$WWWdir}/php/drsm_meters.php");

// Optional login for requests from outside the internal networks,
// see drsm_auth.php. login.php does its own checks.
require_once("{$WWWdir}/php/drsm_auth.php");
if(!defined("DRSM_LOGIN_PAGE")) drsm_auth_require();

// SCRIPT CONTENT ENDS ABOVE.
// ----------------------------------------------------------- //
// ------------------------------- //
// --------- End of File --------- //
// ------------------------------- //
?>
