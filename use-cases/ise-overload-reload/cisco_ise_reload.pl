#!/usr/bin/env perl
use strict;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../..";    # CISCO.pm at the root of this repo
use Expect;
use CISCO;
use Data::Dumper;

#(1) quit unless we have the correct number of command-line args
my $num_args = $#ARGV + 1;
if ($num_args != 1) {
  print "\nNo IP address was passed to the script!\n";
  exit;
}

# (2) we got two command line args, so assume they are the
# first name and last name
my $target = $ARGV[0];

#Show initial logon session on the screen
#1 = on 
#0 = off
$Expect::Log_Stdout = 0;

#Setup the paths to IO files:
my $expect_log = "/servers/ise_expect_log.txt";

#Setup the FH's:
open ( EXPECT, ">>$expect_log" ) or die ("Cannot open the expect log file: $expect_log $!\n");

my ($results, $pause, @running, @start) = ();

my $date = localtime();

print EXPECT "\n\n------------$date------------------\n";
print localtime() . " Connecting to $target\n";

my $sess = CISCO->quick_login($target);

#Validate the connection is true
if (! $sess) {
	# Was "next", which does nothing outside a loop; "OOPS" makes the caller email "Investigate!"
	print localtime() . " OOPS Login failed, check the log\n";
	exit 1;
}

#Logging of all the output:
$sess->log_file("$expect_log");
$sess->log_stdout(0);

#Start sending the commands:
print localtime() . " Sending \"application stop ise\"\n";
my $no_reply = $sess->get_output("application stop ise\n");

print localtime() . " Sending \"application start ise\"\n";
my $results2 = $sess->get_output("application start ise\n");

print localtime() . " Insert 120 second pause\n";
sleep(120);

my $alive = 0;
my $i = 1;

#loop to verify the service has come up:
for ($i..30) {
	$i++;
	print localtime() . " Sending \"show application status ise\"\n";
	@running = $sess->get_output("show application status ise\n");
	sleep(3);

	#Catch the output of the serivce 
	foreach (@running) {
		if ($_ =~ /ISE Application Server is running/) {
			push (@start, $_);
			$alive = 1;
			last;
		}
	}

	if ($alive) {
		print localtime() . " $start[0]\n";
		last;
	}

	if ($i == 31) {
		print localtime() . " OOPS The service never recovered!!!!!\n";
		print localtime() . " Trying one more time!!!!!!!!!!!!!!!!!\n";
		print localtime() . " Not checking for the status!!!!!!!!!!\n";
		print localtime() . " Somebody please verify it's up!!!!!!!\n";

		print localtime() . " Sending \"application start ise\"\n";
		my $results3 = $sess->get_output("application start ise\n");
	}
}

$sess->send("exit\n");
print localtime() . " Closing session to $target\n";
#End of the host loop.
print localtime() . " Exiting the script\n";
close (EXPECT);
exit;
