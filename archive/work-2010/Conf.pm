#! /usr/bin/env perl

package Conf;

$shell = "/bin/bash";
$nmap = "/usr/bin/nmap";
$svn = "/usr/bin/svn";
$ssh = "/usr/bin/ssh";
$telnet = "/usr/bin/telnet";

#$password_file = "$ENV{'HOME'}/Documents/Scripts/Cisco-mod/password_file";
$password_file = "/usr/local/lib/Cisco-mod/password_file";

$svn_url = 'https://svn.example.org/svn/network-config/trunk/';
$svn_dst = "$ENV{'HOME'}/.proj_v/";
$local_copy = "$ENV{'HOME'}/SCRIPTS/perl-basics/GUPPY/";

$threads = 10;


@config_ignore = (
"clock-period",
"Last configuration change",
"NVRAM config last updated",
"No configuration change",
"configuration :",
);


# Comment this out if you don't want a log
#$log = "$ENV{'HOME'}/Documents/Scripts/Cisco-mod/log.txt";
$log = "/tmp/$ENV{'LOGNAME'}_log.txt";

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
	
	
