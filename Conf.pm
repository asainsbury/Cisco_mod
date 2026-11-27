#!/usr/bin/env perl
# Settings for CISCO.pm. Paths default to the folder this file is in; change them here if needed.

package Conf;

use File::Basename qw(dirname);
my $here = dirname(__FILE__);

# Tools the module runs. nmap is looked up on PATH if it isn't at the usual Homebrew or Linux paths.
($nmap) = grep { -x } ("/opt/homebrew/bin/nmap", "/usr/local/bin/nmap", "/usr/bin/nmap");
$nmap ||= "nmap";
$ssh = "/usr/bin/ssh";
$telnet = "/usr/bin/telnet";
$shell = "/bin/bash";

# Credentials: see the README for the format. Keep it out of git.
$password_file = "$here/password_file";

# Parallel sessions for caller scripts (not used inside the module)
$threads = 10;

# Lines dropped from getconfig() output, so two config pulls only differ on real changes
@config_ignore = (
"clock-period",
"Last configuration change",
"NVRAM config last updated",
"No configuration change",
"configuration :",
);

# Session log, appended to on every run. Set to undef for no log.
$log = "$here/session_log.txt";

sub start_log {
	return unless defined $log;
	open(LOG, ">>", $log) or do { warn "Can't open log $log: $!\n"; undef $log; return; };
	my $old = select(LOG); $| = 1; select($old);    # write each line straight away
	print LOG "#####	Started " . localtime() . "	#####\n";
}

sub writeto_log {
	return unless defined $log;
	my $mess = shift;
	printf LOG "%s - %s\n", scalar(localtime()), $mess;
}

1;
