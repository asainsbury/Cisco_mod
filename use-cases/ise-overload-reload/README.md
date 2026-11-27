# Use case: reloading Cisco ISE nodes when Splunk sees an overload

University of Melbourne, May to June 2013. Cisco ISE policy nodes started dropping RADIUS requests under load, so users couldn't authenticate on the network. Until the fault was fixed, the workaround was to restart the ISE application on the affected node. These two scripts did that automatically: Splunk spotted the overload message, and the scripts used `CISCO.pm` to log in and restart ISE, with guards so they couldn't keep reloading nodes.

Written by Andy Sainsbury, in a couple of evenings, on the Cisco automation work that started at the University of Bristol. Host names, addresses and mail addresses are replaced with placeholders.

## The fault

Each policy node logged this to syslog when it started dropping requests:

```
CISE_RADIUS_Diagnostics ... 11050 WARN RADIUS: RADIUS request dropped due to system overload
```

The fix on the node was:

```
application stop ise
application start ise
show application status ise      (wait for "ISE Application Server is running")
```

The notes from the time record the symptom and this workaround, but no Cisco bug ID.

## How it works

```mermaid
flowchart LR
  ise["ISE policy nodes"] -->|"syslog, UDP 1069"| splunk["Splunk"]
  splunk -->|"saved search every 4 min:<br/>overload events, one row per host"| results["results.txt<br/>(only exists after a match)"]
  cron["cron, every 2 min"] --> scrap["splunk_results_scrap.pl"]
  results --> scrap
  log["reset_log.txt"] <--> scrap
  scrap -->|"email: nodes to be reset"| team["Network team"]
  scrap -->|"one run per node"| reload["cisco_ise_reload.pl"]
  reload -->|"CISCO.pm: log in,<br/>stop and start ISE,<br/>wait for it to run"| ise
  reload -->|"output"| scrap
  scrap -->|"email: Reload Success!<br/>or Investigate!"| team
```

1. **Detect.** The ISE nodes sent syslog to Splunk on UDP 1069. A saved search ran every 4 minutes:

   ```
   source="udp:1069" overload | outputcsv results.txt
   ```

   Splunk wrote `results.txt` only when the search matched, already de-duplicated by host.

2. **Watch.** The Splunk licence in use wasn't Enterprise, so a search couldn't trigger a script directly. Instead `splunk_results_scrap.pl` ran from cron every 2 minutes in working hours:

   ```
   */2 08-22 * * 1-5 /usr/bin/perl /servers/splunk_results_scrap.pl >> /servers/script_output.log 2>&1
   ```

3. **Decide.** If `results.txt` existed, the script took the IP address from each overload line, then applied two guards:
   - **No reload loops.** Any node reset in the last 900 seconds, according to `reset_log.txt`, was skipped.
   - **No stale data.** If `results.txt` was more than 15 minutes old, the script stopped. Otherwise a stopped Splunk would leave an old file in place, and the nodes would be reloaded again and again.

   It also exits if another copy is already running.

4. **Record and warn.** Each node to be reset was written to `reset_log.txt` with the time, and the network team was emailed the list before anything was touched.

5. **Reload.** For each node, `cisco_ise_reload.pl <ip>` logged in with `CISCO.pm` (credentials from `password_file`), sent `application stop ise` and `application start ise`, waited 120 seconds, then checked `show application status ise` up to 30 times, 3 seconds apart. If the application server never came back, it tried one more start and printed "OOPS".

6. **Report.** The output of each reload was emailed to the team, with the subject "Reload Success!" or "Investigate!" when the output contained "OOPS".

## Results

`reset_log.txt` from the time records seven reloads: three of the development node while it was tested on 30 May 2013, then four of production policy nodes on 30 May (two), 31 May and 6 June 2013. For example (addresses replaced):

```
/servers/splunk_results_scrap.pl, localtime:2013-05-30_15:36:01, epoch time:1369892161, reset node:192.0.2.21
/servers/splunk_results_scrap.pl, localtime:2013-05-31_12:57:01, epoch time:1369969021, reset node:192.0.2.22
/servers/splunk_results_scrap.pl, localtime:2013-06-06_16:45:01, epoch time:1370501101, reset node:192.0.2.23
```

## What it changed in CISCO.pm

ISE, like Nexus contexts, logs you straight in at the privileged `#` prompt. `CISCO.pm` expected a `>` prompt first and then `enable`, so it couldn't log in to ISE. Finding and fixing that took about six hours. It is why `login()` now treats `#` as logged in and `enable()` returns straight away at `#`.

## Running it today

- Put the two scripts on the Splunk host, with this repo's `CISCO.pm` and `Conf.pm` two folders up (or change the `use lib` line in `cisco_ise_reload.pl`), and fill in `password_file` with an ISE CLI account.
- Install the Perl modules: `cpanm Expect Mail::Sendmail`.
- Set the paths at the top of `splunk_results_scrap.pl` (`results.txt`, `reset_log.txt`) and the mail server and addresses. `reset_log.txt` must exist before the first run.
- Create the Splunk saved search and the cron entry above. All paths in the script and the crontab must be absolute.
- Test by sending a fake overload line to the syslog port: `nc -w0 -u <splunk-host> 1069 <<< "<node-ip> testing external perl script overload WARN"`.

One fix was made while adding the scripts here: when the login failed, `cisco_ise_reload.pl` called `next` outside a loop, which does nothing useful; it now prints "OOPS" and exits, so the team gets an "Investigate!" email. Its `use lib` line also now points at this repo instead of `/servers`.

Today Splunk Enterprise alerts, or a SIEM or SOAR playbook, would run the reload directly, and Ansible's `cisco.ise` collection or the ISE API would replace the CLI session.
