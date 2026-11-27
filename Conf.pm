#!/usr/bin/env perl

package Conf;

$shell = "/bin/bash";
$nmap = "/usr/local/bin/nmap";
$ssh = "/usr/bin/ssh";
$telnet = "/usr/bin/telnet";

$password_file = "/path/to/Cisco_mod/password_file";

$threads = 10;

@config_ignore = (
"clock-period",
"Last configuration change",
"NVRAM config last updated",
"No configuration change",
"configuration :",
);

# Comment this out if you don't want a log
$log = "/path/to/Cisco_mod/session_log.txt";

sub start_log {
	$now = localtime;
	open(LOG,">>$log");
	print LOG "#####	Started $now	#####\n";
	}

sub writeto_log {
	$now = localtime;
	my $mess = shift;
	printf LOG "%s - %s\n",$now,$mess;
	}
