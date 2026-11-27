# Cisco_mod

A Perl module for scripting Cisco devices over the CLI. It logs in over SSH or Telnet, tries a list of login and enable passwords until one works, runs commands and hands back their output, and logs every session. It also backs up configs, manages files on flash, pushes firmware, and queries and changes ports, VLANs, port security and SNMP details.

Co-developed by Network Services, Information Services, at the University of Bristol (see [Credits](#credits)). `CISCO.pm` combines the versions written between 2008 and 2016 into one file (see [History](#history)). Host names, addresses and paths are replaced with placeholders such as `switch1.example.org`, and `password_file` is empty. There are no caller scripts here, only the module, its settings and example input files.

## How it works

`CISCO` is a subclass of Perl's [Expect](https://metacpan.org/pod/Expect) module. Every session is an Expect object driving a real `ssh` or `telnet` process in a pseudo-terminal: the module sends text and waits for patterns, the way a person reads the screen and types.

```mermaid
flowchart LR
  caller["Your script"] --> ql["quick_login(device)"]
  ql --> creds{"Credentials given?"}
  creds -->|no| pf["password_file:<br/>first regex matching<br/>the device name"]
  creds -->|yes| method
  pf --> method["nmap ports 22 and 23"]
  method -->|22 open| ssh["spawn ssh user@device"]
  method -->|only 23 open| telnet["spawn telnet device"]
  ssh --> login["login(): answer prompts,<br/>try login passwords in turn"]
  telnet --> login
  login --> enable["enable(): send enable,<br/>try enable passwords in turn"]
  enable --> tl["terminal length 0"]
  tl --> session["Session object:<br/>get_output, getconfig, ..."]
  session --> logout["logout()"]
```

1. **Choose a method.** `get_login_method()` runs `nmap -n -p 22,23 -P0` against the device. SSH (port 22) wins if it's open; Telnet (port 23) is the fallback; if neither is open the device is skipped and logged as "no means to connect".
2. **Find credentials.** If the caller didn't pass a username and password lists, `get_passwords_from_file()` reads `password_file` and uses the first entry whose regex matches the device name (see [Password file](#password-file)). `ask_user_for_authentication()` is the interactive alternative: it prompts for a username and lists of passwords with echo turned off, so nothing has to be stored.
3. **Log in.** `login()` waits up to 4 seconds at a time for one of: `assword:`, `sername`, `yes/no` (a new SSH host key, answered `yes`), `continue` (answered with a space), or a `>`, `> ` or `#` prompt. At each password prompt it sends the next password in the list; when the list runs out it closes the session and logs "no more login passwords".
4. **Enable.** `enable()` sends `enable` at a `>` prompt and works through the enable passwords the same way, until it sees `#`. A device that logs straight in at `#` skips this.
5. **Prepare the terminal.** `terminal length 0` stops `--More--` paging, so whole command outputs come back at once.
6. **Run commands.** `get_output($command)` sends a command, waits for it to be echoed back (which proves it arrived intact; this is why PTY echo must stay on), then collects everything up to the next `#` prompt. It returns a string in scalar context or one line per element in list context. If `--More--` appears anyway, it keeps pressing space and joining the pages.
7. **Log out.** `logout()` sends `logout` and `exit` and waits for the connection to close, forcing a hard close if needed so the device isn't left waiting for a timeout.

Every step is written to `session_log.txt` with a timestamp and the device name (`Conf::writeto_log`), so a run over hundreds of devices records which ones connected, how, and where any failed. The log is in `.gitignore`.

## Example

```perl
use lib '/path/to/Cisco_mod';
use CISCO;

foreach my $device (qw(switch1.example.org switch2.example.org)) {
    my $session = CISCO->quick_login($device) or next;        # credentials from password_file
    my $version = $session->get_output("show version");       # whole output as a string
    my @cdp     = $session->get_output("show cdp neighbors"); # one line per element
    print "$device\n$version";
    $session->logout();
}
```

Credentials can also be passed directly, as comma-separated lists to try in order: `CISCO->quick_login($device, $username, "pass1,pass2", "enable1,enable2")`.

## Settings: `Conf.pm`

| Setting | Default | Meaning |
|---|---|---|
| `$nmap` | First of `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`, else `nmap` on `PATH` | Port check before connecting |
| `$ssh`, `$telnet`, `$shell` | `/usr/bin/ssh`, `/usr/bin/telnet`, `/bin/bash` | Tools the module runs |
| `$password_file` | `password_file` next to `Conf.pm` | Credentials |
| `$log` | `session_log.txt` next to `Conf.pm` | Session log, appended to on every run. Set to `undef` for no log |
| `@config_ignore` | Five patterns | Lines dropped from `getconfig()` output, such as "Last configuration change" and NTP `clock-period`, so two config pulls only differ when the config really changed |
| `$threads` | 10 | Parallel sessions for caller scripts. Not used inside the module |

`CISCO.pm` finds `Conf.pm` in its own folder, so nothing needs editing if the repo moves.

## Password file

`password_file` holds one entry per device type, each made of five non-comment lines, read in order:

```
Title, for the log           e.g. Core routers
Regex matched against the device name
Username
Login passwords, comma-separated
Enable passwords, comma-separated
```

The first entry whose regex matches the device wins, so put specific patterns before general ones. Lines starting with `#` and blank lines are skipped, so a deliberately empty value needs a placeholder such as `""`.

**The `password_file` in this repo is empty.** Fill it in locally and don't commit it.

## Input files

| File | Format | Used for |
|---|---|---|
| `host_list` | One device name or IP per line (examples) | The devices a caller script loops over |
| `commands_list` | One command per line (for example `show cdp ne`) | Commands to run on every device |
| `host_commands.csv` | `device,command` per line | A specific command per device |

## Functions

| Area | Functions | What they do |
|---|---|---|
| Sessions | `quick_login`, `logout`, `get_output`, `wait_for_prompt`, `ask_user_for_authentication` | Connect, run commands, disconnect (see [How it works](#how-it-works)) |
| Config | `getconfig`, `backup_config`, `save` | `show run` with the `@config_ignore` lines removed; copy the running config to a dated file on flash (`<name>-<yymmdd>a-cfg`); `write mem` |
| Files and flash | `get_file_listing`, `get_directories`, `copy_file`, `read_file`, `delete_item(s)`, `delete_empty_directories`, `get_file_size`, `get_free_space` | Manage files on flash, answering the overwrite and confirm prompts |
| Firmware | `get_image_pathname`, `get_image_filename`, `deploy_firmware` | Find the running image, check the new one is the same family, copy it to flash |
| Ports and VLANs | `get_interfaces`, `get_unused_ports`, `get_trunk_ports`, `is_trunk_port`, `get_disabled_ports`, `get_wireless_ports`, `get_interface_vlans`, `get_trunk_vlans`, `get/set_interface_description` | Read `show int` and the running config to classify every port |
| Port security | `get_mac_address_interfaces`, `enable_mac_filtering`, `disable_mac_filtering` | Turn port security on or off for an interface (`switchport port-security`, 20-minute aging) |
| Device facts | `get_device_model`, `get_uptime`, `get_contact_information`, `get_device_location`, `set_snmp_contact_location` | Read the model and uptime; read or set the SNMP contact and location |
| Names | `strip_domain`, `get_interface_short_form`, `short_host`, `short_acl`, `acl_number` | Shorten host, interface and ACL names for reports |

`ciscoDoc.html` is the original documentation (the module's POD comments rendered as HTML) for the connection and output functions.

## Credits

Developed in 2008 by **Network Services, Information Services, University of Bristol**.

| Person | Role |
|---|---|
| Chris Lewis | Main author. Comments tagged `cl2190` are his |
| Rowan Coleman | Authentication: the password file, login method and SSH or Telnet choice |
| Ian Stubbs | Requested the port security functions |
| Andy Sainsbury | Product owner: defined the module's scope and functional requirements. Responsible for fixes and changes after delivery |

## History

On 2026-11-28 seven copies of the module, from 2009 to 2016, were combined into the one `CISCO.pm`. They are all in this repo's first commit.

| Version | What it was |
|---|---|
| 2009 to 2010 (`CISCO.pm~`, a dated copy) | The full module |
| 2011 (`CISCO2.pm`) | A branch that could read an encrypted password file (Blowfish, via `Crypt::CBC`) and forced SSH. Its hard-coded key was removed before publishing |
| 2012 to 2013 (`CISCO.pm.old`, `CISCO_ORIG.pm`) | The full module, last updated. **Used as the base** |
| 2013 to 2016 (a zip snapshot, then `CISCO.pm`) | Only the connection and output functions, with better prompt handling |

What the combined file takes from each, and what it fixes:

| Change | From |
|---|---|
| Every function from the full module | 2013 |
| `login()` and `enable()` recognise `> ` and `#` prompts, so devices that log straight in at `#` or use a different prompt don't hang; 4-second waits | 2016 |
| SSH is chosen whenever port 22 is open. Before, a device with both ports open got Telnet, because nmap lists port 23 after 22 | 2016 |
| `logout()` also sends `exit` | 2016 |
| `short_host`, `short_acl`, `acl_number` | 2016 |
| Login passwords split on commas, as documented (the 2016 version split on new lines, so a list was sent as one password) | Fix |
| Telnet sessions now get their username and passwords (every earlier version stored them only for SSH) | Fix |
| Finds `Conf.pm` and `password_file` in its own folder instead of a hard-coded path; logging can be turned off cleanly | Fix |
| The encrypted password file support and its key are left out | Dropped |

The combined module was checked with `perl -c` and run against a simulated device: a wrong then a right login password, an enable password, a `show` command and a logout. It hasn't been run against real hardware since 2016.

## Requirements

- Perl 5 with the `Expect` module (`cpanm Expect`).
- `nmap` and `ssh`, plus `telnet` for devices without SSH (modern macOS no longer ships it: `brew install telnet`).
- Devices that accept SSH with password login. Legacy IOS may need older key exchange and cipher options in `~/.ssh/config`.
