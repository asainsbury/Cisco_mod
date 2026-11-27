#! /usr/bin/env perl
# cl2190 | 2008-06-10 | Note: Do NOT turn off PTY echoing. get_output
# relies on the command getting echoed back, to make sure that the command
# was sent correctly.
use File::Basename qw(dirname);
use lib dirname(__FILE__);
use strict;
use warnings;
use Expect;
use Conf;
use POSIX;

Conf::start_log();

package CISCO;

our @ISA = ("Expect");

=pod

=head1 Information Services Cisco Perl Switch Interface

=head2 Overview

This module is an interface to Cisco network devices that support SSH or Telnet
connections. It wraps common functions (manipulating files, reading files,
making backups of configurations) in Perl subroutines, allowing you to easily
script commands. This can be especially useful for large batch jobs.

no one reads this anyway

The module is built upon Expect, which simulates an actual user typing into
the Cisco terminal interface. As such, it is not guaranteed to work with
all combinations of devices and firmwares. It is recommended that the output
of functions be tested to make sure that they as expected.

=head2 Devices Tested

This module has been tested with the following devices and firmware versions.

=over

=item C2950

C2950, version 12.1

=back

=cut

# cl2190 | 2008-06-11 | Variable to store the prompt character usually used
my $prompt = "#";

# cl2190 | 2008-06-11 | INTERNAL: spawn an expect object with the connection
sub spawn
{
	my ($name, $DEVICE, $username, $logins, $enables) = @_;

	# If the username/logins/enables were not provided, pull them out of the password file
	if (!defined($username) || !defined($logins) || !defined($enables))
	{
		($username, $logins, $enables) = get_passwords_from_file($DEVICE);
	}

	my $method = get_login_method($DEVICE);
	my $self;

	if ($method == 1) {
		$self = $name->SUPER::spawn($Conf::ssh, "$username\@$DEVICE");
	}
	elsif ($method == 2) {
		$self = $name->SUPER::spawn($Conf::telnet, "$DEVICE");
	}
	else {
		Conf::writeto_log("$DEVICE - no means to connect");
		return undef;
	}
	return undef unless $self;

	# Store the credentials for both SSH and Telnet sessions (older versions only did this for SSH,
	# so Telnet logins had no passwords to try)
	*$self->{"name"} = $DEVICE;
	*$self->{"username"} = $username;
	*$self->{"logins"} = $logins;
	*$self->{"enables"} = $enables;
	*$self->{"method"} = $method;

	bless $self, $name;
	return $self;
}

sub login {
	my $self = shift;

	my $name = *$self->{"name"};
	my $username = *$self->{"username"};
	my @logins = defined(*$self->{"logins"}) ? split(/,/, *$self->{"logins"}) : ();

	while (1) {
		# What the device may show while logging in. "> " and "#" cover devices that use a
		# different prompt or log straight in at the privileged prompt, such as Cisco ISE and Nexus contexts
		# (added in 2013 for ISE; see use-cases/ise-overload-reload).
		my @exps = ("assword:", "> ", "yes/no", "continue", ">", "sername", "#");
		my ($loc, $err) = $self->expect(4, @exps);

		if (defined($err) && length($err) > 0) {
			Conf::writeto_log("$name - Login error:$err");
			return 0;
		}

		if ($loc == 1) {                       # password prompt: try the next password
			if (!@logins) {
				Conf::writeto_log("$name - no more login passwords");
				$self->hard_close;
				return 0;
			}
			my $pass = shift @logins;
			$self->send("$pass\n");
		}
		elsif ($loc == 3) {                    # new SSH host key
			$self->send("yes\n");
		}
		elsif ($loc == 4) {                    # "press any key to continue"
			$self->send(" \n");
		}
		elsif ($loc == 6) {                    # username prompt (Telnet)
			if (!defined($username)) {
				$self->hard_close;
				return 0;
			}
			$self->send("$username\n");
		}
		else {                                 # "> ", ">" or "#": logged in
			return 1;
		}
	}
}

sub enable {
	my $self = shift;

	my $name = *$self->{"name"};
	my @enables = defined(*$self->{"enables"}) ? split(/,/, *$self->{"enables"}) : ();

	$self->send("\n");
	while (1) {
		my ($loc, $err) = $self->expect(4, ("assword:", "#", ">", "> "));

		if (defined($err) && length($err) > 0) {
			Conf::writeto_log("$name - Enable error:$err");
			return 0;
		}

		if ($loc == 1) {                       # enable password prompt: try the next one
			if (!@enables) {
				Conf::writeto_log("$name - no more enable passwords");
				return 0;
			}
			my $pass = shift @enables;
			$self->send("$pass\n");
		}
		elsif ($loc == 2) {                    # privileged prompt
			return 1;
		}
		else {                                 # user prompt: ask for enable
			$self->send("enable\n");
		}
	}
}

=pod

=head2 Functions

=head3 Connection setup

Connections are created and terminated with the quick_login() and logout()
subroutines.

=over

=item C<quick_login($device, I<$username>, I<$logins>, I<$enables>)>

Login to a device. $username, $logins and $enables are optional. $logins and
$enables are sets of passwords to try, comma-delimited. For example:


    pass1,pass2,pass3


If $username, $logins or $enables is not provided, the module will look up
the data in the C<password_file>, which is capable of allowing more complex
expression of which passwords to use. Its functionality is documented in the
file itself.

=cut

sub quick_login 
{
	my ($self,$DEVICE, $username, $logins, $enables) = @_;
	
	$self =	spawn($self,$DEVICE, $username, $logins, $enables) || return 0; #die "$!, $self,  $DEVICE";
	
	if (not $self->login($self)){
		$self->hard_close;
		return 0;
		}

	if (not $self->enable($self)){
		$self->hard_close;
		return 0;
		}
		
    $self->send("terminal length 0\n");
	$self->expect(10, $prompt);

	return $self;
}

=item C<logout()>

Closes the connection to the switch. If it can't close gracefully, it will
force a disconnect (which is still better than the switch waiting for a
timeout!)

=cut

sub logout {
	my $self = shift;

	$self->send("logout\n");
	$self->send("exit\n");    # for devices that ignore logout (from the 2016 version)

	while (1) {
		my ($loc, $err) = $self->expect(5, (">", "closed"));

		if (defined($loc) && $loc eq "1") {
			$self->send("logout\n");
		}
		else {                    # closed, or no answer: make sure it's gone
			$self->hard_close();
			return 1;
		}
	}
}

sub get_timestamp {
	#Date and time collections from local system:
	my ( $sec, $min, $hour, $mday, $mon, $year ) = localtime(time);
	my $month = sprintf( "%02d", $mon + 1 );
	my $day   = sprintf( "%02d", $mday );
	my $hours = sprintf( "%02d", $hour );
	my $mins  = sprintf( "%02d", $min );
	my $secs  = sprintf( "%02d", $sec );
	substr( $year, 0, 1 ) = "";
	my $format = "$year$month$day" . "_" . "$hour$min$sec";
	return $format;
}

sub getconfig {
	my $self = shift;

	$self->send(" \n");
	$self->expect(60, $prompt);
	$self->send("sh run\n");
	$self->expect(15,"\r\n\r\n");
	$self->expect(10,"\r\n\r\n");

	my $run = $self->before;

	my @run = split(/\r\n/,$run);
	my $new_run = "";

	foreach my $i (@run) {
		my $good = 1;
		foreach my $a (@Conf::config_ignore) {
			if ($i =~ $a) {
				$good = 0;
				}
			}
		if ($good > 0){
			$new_run .= $i ."\n";
			}
		}
	return $new_run;
}


# cl2190 | 2008-06-06 | Use nmap to query the device for open ports, and use
# the most secure one according to Rowan's coding (I wish Perl had native 
# enums...)
sub get_login_method
{
	my $DEVICE = shift;
	my @nmap_run = `$Conf::nmap -n -p 22,23 -P0 $DEVICE`;

	# 0 = no way in, 1 = SSH, 2 = Telnet. SSH wins if it's open.
	my $method = 0;

	foreach my $line (@nmap_run)
	{
		if ($line =~ /^22\/tcp\s+open/)
		{
			Conf::writeto_log("$DEVICE - SSH detected as open");
			$method = 1;
			last;    # stop here, or a later Telnet line would override SSH (from the 2016 version)
		}
		elsif ($line =~ /^23\/tcp\s+open/)
		{
			Conf::writeto_log("$DEVICE - Telnet detected as open");
			$method = 2;
		}
	}

	return $method;
}

sub get_passwords_from_file {
	my ($DEVICE) = @_;
    
	open(PASS_LIST,$Conf::password_file) || die "can\'t open pass list" ;
    my @pass_list = <PASS_LIST>;
    close(PASS_LIST);

	my @pass_raw;
	
	foreach my $line (@pass_list) 
	{
		if (($line !~ /^#/) and ($line !~ /^\n/)) {
			chomp($line);
			push(@pass_raw,$line);
	    }   
	}
	
	while ($#pass_raw > 1){
		my $title = shift(@pass_raw);
		my $reg = shift(@pass_raw);
		my $username = shift(@pass_raw);
		my $logins = shift(@pass_raw);
		my $enables = shift(@pass_raw);
	
		if ($DEVICE =~ /$reg/){
			Conf::writeto_log("$DEVICE - Password type $title used");
			return ($username,$logins,$enables);
		}
	}
}


=item C<ask_user_for_authentication()>

This is a function for people who are working interactively at the
terminal, who don't want to store passwords in files. It will ask the
user for a username, and then a list of passwords to login, and a list
of passwords to "enable" the switch.

It returns an array of C<($username, $passwordList, $enablePasswordList)>
that can then be easily passed into C<quick_login())>

=back

=cut

# cl2190 | 2008-06-06 | This is a static helper function for other scripts
# to get authentication values in a format that CISCO.pm likes
sub ask_user_for_authentication
{
    my ($self) = @_;
    print "Please enter a username to use.\n";
    print "Username: ";
    my $username = <STDIN>;
    my $logins;
    my $enables;
    chomp($username);
    
    print "Please enter passwords to try. Enter a blank line when done.\n";
    $logins = ask_for_passwords("Password");

    print "Please enter enable passwords to try. Enter a blank line when done.\n";
    $enables = ask_for_passwords("Password");  
     
    return ($username, $logins, $enables);
}


# cl2190 | 2008-06-06 | Repeatedly turn off echoing, request password, then 
# turn echoing back on
sub ask_for_passwords
{
    my ($promptChar) = @_;
    my $results = "";
    
    $promptChar = $prompt if not defined($promptChar);
    
    while (1)
    {
        print "$promptChar: ";
        system("stty -echo");
        my $password = <STDIN>;
        chomp($password);
        $results .= $password . ",";
        print "\n";
        system("stty echo");
        
        if ($password eq "")
        {
            $results = substr($results, 0, length($results) - 2);
            last;
        }
    }
    
    return $results;
}
		
sub get_log_string
{
    my ($self, $output, $cowsay) = @_;
    my $returnString = "";
    my $now = localtime();
    
    $cowsay = 0 if not defined($cowsay);
    
    my $device = *$self->{"name"};    
    
    # cl2190 | 2008-06-17 | This doesn't work because Perl complains it's
    # uninitialised. The variable can be printed, presumably it's a reference
    # or something that has to be dereference, but I don't know what syntax
    # *$self means, so don't know how to undo it.
    #$device = strip_domain($device);
    
    $returnString = "$device | $now | $output\n";
    
    if ($cowsay)
    {
        $returnString = `cowsay -W 79 \"$returnString\"`;
    }
    
    return $returnString;
}

=head3 Output

=over

=item C<get_output($command, $promptCharacter)>

C<get_output()> returns the output from a command, and joins the output
together into a string or array. If C<$promptCharacter>
is omitted, the default prompt character, "C<#>", is used.

If used in scalar context, a string is returned. List context returns each
line of the string as an item in the array.

For example:


    my $string = $session->get_output("show version");
    my @list = $session->get_output("sho ver", "#");


These both result in the same content, except C<$string> stores the entirity of
the output, whereas C<@list> is broken down line-by-line. Scalar context is
useful for regex to find an of some text, list context is
better for output that needs processing on every line.

=back

=cut

sub get_output
{
    my ($self, $command, $expect) = @_;
    
    $expect = $prompt if not defined($expect);
    
    my $joinedOutput = "";
    
    $self->send($command . "\n");
    
    $command =~ m/^(\S*)/;
    my $commandFirstWord = $1;
    
    # cl2190 | 2008-06-10 | Wait for the command to be echoed back.
    # There's a very annoying race condition/behaviour which causes a \r\n
    # to get injected into the stream before the command, which then causes
    # expect to jump over the command.
    $self->expect(10, $commandFirstWord);
    my ($location, $error) = $self->expect(20, ($expect, "More--"));
    
    $joinedOutput = $self->before();
    
    
    # cl2190 | 2008-06-09 | Keep joining until --More-- doesn't appear.
    # Theoretically, this should no longer happen as I've found the
    # "terminal length 0", but let's keep it in as a redundant check.
    # cl2190 | 2008-07-02 | Using defined(location) rather than !defined
    # because this shouldn't happen with terminal length 0, so it's safer
    # to ignore the problem rather than potentially enter an infinite loop.
    # It's probably rubbish data. 
    while (defined($location) && $location ne "1")
    {
        $self->send(" \n");
        ($location, $error) = $self->expect(20, ($expect, "More--"));
        $joinedOutput .= $self->before();
    }
    
    my @outputLines = split(/\n/, $joinedOutput);

    # cl2190 | 2008-06-09 | Ignore the command I sent, and the final prompt
    shift(@outputLines);
    pop(@outputLines);
   
    if (wantarray())
    {
        # cl2190 | 2008-06-09 | List context
        return @outputLines;
    }
    else
    {
        # cl2190 | 2008-06-09 | Scalar context
        # cl2190 | 2008-06-10 | Couldn't make join() work, was returning
        # weird stuff. Joining myself.
        $joinedOutput = "";
        
        foreach my $line (@outputLines)
        {
            $joinedOutput .= "$line\n";
        }

        return $joinedOutput;
    }
}


# cl2190 | 2008-06-09 | Flush all the output until a prompt appears.
# Useful for nasty output that ends with --More--. Not sure if this
# works too reliably... get_output is a much better option
sub wait_for_prompt
{
    my $self = shift;
    
    # cl2190 | 2008-06-09 | Keep sending new lines until we get a prompt
    for (my $i = 0; $i < 10; $i++)
    {
        $self->send(" \n");
        my ($location, $error) = $self->expect(1, $prompt);
        
        if (defined($error) && $error eq "0")
        {
            last;
        }
    }
}


=head3 Files

=over

=item C<get_file_listing($startDirectory, $directoriesOnly)>

This returns an array listing each file and files in sub-directories from the 
starting directory (if no start directory is given, it will be all files 
on C<flash:/>.

By setting C<$directoriesOnly> to a true value, this will return directories
only.

=cut

sub get_file_listing
{
    my ($self, $startDirectory, $dirsOnly) = @_;
    
    $startDirectory = "" if not defined($startDirectory);
    $dirsOnly = 0 if not defined($dirsOnly) or $dirsOnly > 1;

    my @dirOutputLines = $self->get_output("dir /all $startDirectory");
    
    my $dirSize = @dirOutputLines;
    
    my @files = ();
    my @directories = ();
    
    my $directory;
    
    foreach my $line (@dirOutputLines)
    {
        # cl2190 | 2008-06-09 | Ignore useless lines
        if ($line =~ m/^\s*$/ || $line =~ m/No files in/ || $line =~ m/bytes total/)
        {
            next;   
        }
        
        if ($line =~ m/Directory of (\S*)/)
        {
            $directory = $1;
            $directory =~ s|^(\w+)\:\/\/?|$1\:\/\/|;
            
            next;
        }
        
        $line =~ m/^\s*\d+\s*(\S)/;
        my $directoryFlag = $1;
        
        $line =~ m/\s*(\S*)\s*$/;
        my $fileName = $1;
        
        # cl2190 | 2008-06-10 | Was this line a directory?
        if ($directoryFlag eq "d")
        {
            push(@directories, $directory . $fileName);
        }
        else
        {
            push(@files, $directory . $fileName);
        }
    }
    
    if ($dirsOnly)
    {
        return @directories;
    }
    
    # cl2190 | 2008-06-10 | Recurse through the directories to get the
    # other files.
    foreach my $directory (@directories)
    {
        my @directoryFiles = $self->get_file_listing($directory);
        
        foreach my $directoryFile (@directoryFiles)
        {
            push(@files, $directoryFile);
        }
    }
    
    return @files;
}

=item get_directories($startDirectory)

Convienience function synonomous with C<get_file_listing($startDirectory, 1)>

=cut

sub get_directories
{
    my ($self, $startDirectory) = @_;

    return $self->get_file_listing($startDirectory, 1);
}

=item C<get_empty_directories>

Returns an array of all directories on the C<flash:/> file system that are 
empty. This is particuarly useful for finding directories to delete (which 
delete_empty_directories() will do for you!)

=cut

sub get_empty_directories
{
    my ($self) = @_;
    
    my @directories = $self->get_directories();
    my @emptyDirectories;
    
    foreach my $directory (@directories)
    {   
        my $output = $self->get_output("dir /all $directory \n", $prompt);
        
        if ($output =~ m/No files in directory/)
        {
            push(@emptyDirectories, $directory);
        }
    }
    
    return @emptyDirectories;
}


=item delete_items(@filePaths)

This will force delete all file paths given in C<@filePaths>. All paths
should be specified in a manner understood by the Cisco firmware
(such as anything returned from get_file_listing()).

Currently, there is no code returned to indicate whether a deletion was
successful. I shouldn't have to warn you about how destructive this
function is.

=cut

# cl2190 | 2008-06-10 | FEATURE NEEDED: Be nicer than /f so you can get 
# a return code back, and know what was *actually* deleted.
sub delete_items
{
    my ($self, @items) = @_;
    
    foreach my $item (@items)
    {
        # cl2190 | 2008-06-10 | /f and /r will delete directories as well
        # as files with the delete command.
        $self->send("delete /f /r $item \n");
        $self->expect(10, "?");
        $self->send("\n");
    }
}

=item C<delete_item($item)>

Delete a single file/directory.

=cut

sub delete_item
{
    my ($self, $item) = @_;
    
    my @items = ($item);
    
    $self->delete_items(@items);
}


=item C<delete_empty_directories()>

Deletes all directories with no files inside of them, regardless of where
in the filesystem they are.

=cut

sub delete_empty_directories
{
    my ($self) = @_;
    
    $self->delete_items($self->get_empty_directories());
}


=item C<copy_file($startFileName, $endFileName>

Copy a file from one place to another. The file can be a tftp server, just
append C<tftp://> to the start file name. For example:

    $session->copy_file("tftp://192.0.2.10/test.txt flash:/test.txt");

=cut

sub copy_file
{
    my ($self, $startFile, $destinationFile) = @_;
    
    $self->send("copy $startFile $destinationFile\n");
    $self->expect(10, "?");
    $self->send("\n");
    # cl2190 | 2008-06-10 | High timeout, as could be a large file
    my ($location, $error) = $self->expect(120, ($prompt, "confirm]"));
    
    if ($location eq "2")
    {
        # cl2190 | 2008-06-10 | Overwriting, needs confirm
        $self->send("\n");
        $self->expect(120, $prompt);
    }
    
    if ($self->before() =~ m/Error/)
    {
        return 0;
    }
    
    return 1;
}


=item C<read_file($fileName)>

In scalar mode, returns the contents of the file as a string. In list mode,
returns the contents of the file, each line as an element of the array.

=cut

sub read_file
{
    my ($self, $file) = @_;
    
    my $contents = $self->get_output("more $file", $prompt);
    
    return $contents;
}


=item C<get_file_size($fileName)>

Returns the file size (in bytes) of the given file. Returns undef
if the file wasn't found.

=cut

sub get_file_size
{
    my ($self, $file) = @_;
    
    my @dirListing = $self->get_output("dir /all $file");
    
    my $fileSize = undef;
    
    foreach my $line (@dirListing)
    {
        if ($line =~ m/^\s+\d+\s*\S*\s+(\d+)/)
        {
            $fileSize = $1;
            last;
        }
    }
    
    return $fileSize;
}


=back

=head3 System Status

=over

=item C<get_free_space()>

Returns the free space (in bytes) on the flash:/ drive.

=cut

sub get_free_space
{
    my ($self) = @_;
    
    my $output = $self->get_output("dir");
    
    $output =~ m/(\d+) bytes free/;
    
    return $1;
}


=item C<get_image_pathname()>

Returns the path of the file currently being used as the device's image.

=cut

# cl2190 | 2008-06-06 | Find the current image being used.
# If in a subfolder, returns [subfolder]/[imagefilename]. 
sub get_image_pathname
{
    my ($self) = @_;
    
    my $output = $self->get_output("show ver | inc image", $prompt);
    
    $output =~ m/System image file is \"(\S*)\"/;
    my $imageFile =  $1;
    
    # cl2190 | 2008-06-11 | Rejigger the path name to look like flash://
    $imageFile =~ s|^(\w*):/?|$1://|;
    
    return $imageFile;
}


=item C<get_image_filename()>

Returns the name of the file, without the path (eg. removing flash:/).

=cut

sub get_image_filename
{
    my ($self) = @_;
    
    return $self->get_filename_from_pathname($self->get_image_pathname());
}


=item C<get_device_model()>

Returns the model of the device, based on the firmware it's running. If
the device is running c2950-i6k2l2q4-mz.121-22.EA11.bin, it returns
"c2950".

=cut

sub get_device_model
{
    my ($self) = @_;
    
    my $imageFilename = $self->get_image_filename();
    
    $imageFilename =~ m/(\w+)-/;
    
    return $1;
}


=item C<backup_config()>

Deletes all previous configuration backups, then backs up the running
configuration of the device to a file following the Net Comms convention of 
C<[device name]-YYMMDDa-cfg>. A file saved on 23rd January 2008 on 
C<switch1.example.org> would be named C<switch1-080123a-cfg>.

=cut

sub backup_config
{
    my ($self) = @_;
    
    foreach my $file ($self->get_file_listing())
    {
        if ($file =~ m/-cfg$/)
        {
            $self->delete_item($file);
        }
    }
    
    my $date = strftime("%F",localtime);
    my $name = *$self->{"name"};
    $name =~ s/\.example\.org//;
    $date =~ s/^20//;
    $date =~ s/-//g;
    
    $self->copy_file("run", "$name-" . $date . "a-cfg");
}


=item C<get_cisco_interfaces()>

Returns an array of arrays describing the remote hosts connected to.

The array is a series of array references (which you might want to deref first)
which has the structure
C<($localInterface, $remoteInterface, $arrayReferenceToHostList)>. The 
host list is itself an array reference, as there could be many hosts
connected on the same local/remote interface.

If this is all a bit confusing (which it is to me!), check the
example below for details of how to extract this data properly.

Usage example:

    my @results = $sess->get_cisco_interfaces();

    foreach my $arrayRef (@results)
    {
        my ($localInterface, $remoteInterface, $hostsArrayRef) = @$arrayRef;
        print "Local: $localInterface, Remote: $remoteInterface Hosts: ";

        foreach my $host (@$hostsArrayRef)
        {
            print "$host ";
        }

        print "\n";
    }

=cut


# cl2190 | 2008-06-20 | This has been modified to deal with interfaces
# that are reported as being connected to more than one device.
# There is an assumption that if this occurs, the local and remote interfaces
# are the same.
sub get_cisco_interfaces
{
    my ($self) = @_;
    
    my @output = $self->get_output("show cdp neighbors");

    my $hostName = "";
    
    my %localInterfaceHosts;
    my %localInterfaceRemoteInterfaces;
    
    my @results;
    
    foreach my $line (@output)
    {
        if ($line =~ m/^(\S+)/)
        {
            $hostName = $1;
        }
        
        if ($line =~ m/((Fas|Gig|Ten)\s*[\d\/]+).*(((Fas|Gig|Ten)\s*[\d\/]+)|(\s\s\d*))\s*$/)
        #if ($line =~ m/((Fas|Gig|Ten)\s*[\d\/]+).*(((Fas|Gig|Ten)\s*[\d\/]+))\s*$/)
        {
            my $localInterface = $self->get_interface_short_form($1);
            my $remoteInterface = $self->get_interface_short_form($3);
            
            $localInterfaceRemoteInterfaces{$localInterface} = $remoteInterface;
            
            my @hosts = ();
            
            if (defined($localInterfaceHosts{$localInterface}))
            {
                my $arrayRef = $localInterfaceHosts{$localInterface};
                @hosts = @$arrayRef
            }
            
            push(@hosts, $hostName);
            $localInterfaceHosts{$localInterface} = \@hosts;
        }
    }
    
    while (my ($localInterface, $hostsArrayRef) = each(%localInterfaceHosts)) 
    {
        my @array = ($localInterface, $localInterfaceRemoteInterfaces{$localInterface}, $hostsArrayRef);
        push(@results, \@array);
    }
    
    return @results;
}

=item C<get_interface_vlans>

Returns a list of vlans the interface is on. Usually this will be an array
of length 1, but a trunk port will return more results.

Returns undef is the VLAN is "unassigned".

=cut

sub get_interface_vlans
{
    my ($self, $interface) = @_;
    
    my @output = $self->get_output("show interface status | inc $interface");
    
    my $vlan;
    
    if ($output[0] =~ m/^Po\d+/)
    {
        $output[0] =~ m/(\S+)\s+\S+\s+\S+\s*$/;
        $vlan = $1;
    }
    else
    {           
        $output[0] =~ m/(\S+)\s+\S+\s+\S+\s+(\S+|Not Present)\s*$/;
        $vlan = $1;
    }
    
    if ($vlan eq "trunk")
    {
        return $self->get_trunk_vlans($interface);
    }
    
    if ($vlan eq "unassigned")
    {
        return undef;
    }
    
    return ($vlan);
}

#Had to edit Chris's function, as it wasn't matching the correct section of the line.
#If you match word-white_space-digit-white_space-word you can correctly match the vlan.
#Then mop up the rest with trunk and unassigned.
sub get_interface_vlans_2
{
  my ($sess, $interface) = @_;
    
    my @output = $sess->get_output("show interface status | inc ^$interface");
    
    my $vlan;
    
    if ($output[0] =~ m/\w+\s+(\d+)\s+\w+/)
    {
    	$vlan = $1;
    }
    
    if ($output[0] =~ m/trunk/)
    {
    	$vlan = 'trunk';
    }
   
    if ($output[0] =~ m/unassigned/)
    {
        $vlan = 'unassigned'
    }
    
    return ($vlan);
}
=item C<get_trunk_vlans($interface)>

In list context, returns an array of numbers, each one specifying a VLAN
the given interface is connected to.

In scalar context, returns a comma-delimited list of numbers.

Returns undef if the interface is not a trunk.

=cut

sub get_trunk_vlans
{
    my ($self, $interface) = @_;

    my $output = $self->get_output("show interface $interface trunk");

    # cl2190 | 2008-06-13 | Sorry about the huge regex
    $output =~ m/management domain\s*\S+\s+(\S*)/;
    
    my $vlans = $1;
    my @returnArray;
    
    if (lc($vlans) eq "none")
    {
        return undef;
    }
    else
    {
        if (wantarray())
        {
            my @vlanArray = split(/,/, $vlans);
            
            foreach my $v (@vlanArray)
            {
                if ($v =~ m/(\d+)-(\d+)/)
                {
                    my $startNumber = $1;
                    my $endNumber = $2;
                    
                    for (my $i = $startNumber; $i <= $endNumber; $i++)
                    {
                        push(@returnArray, $i);
                    }
                }
                else
                {
                    push(@returnArray, $v);
                }
            }
                            
            return @vlanArray;
        }
        else
        {
            return $vlans;
        }
    }
}


=item C<get_interfaces()>

Returns a list of all the interfaces. Excludes port channel interfaces.

=cut

sub get_interfaces
{
    my ($self) = @_;
    
    my @interfaces;
    
    my @output = $self->get_output("show interface status");
    
    foreach my $line (@output)
    {
        if ($line !~ m/^Port/ && $line !~ m/^\s*$/) #&& $line !~ m/^Po\d+/)
        {
            $line =~ m/^(\S+)/;
            push(@interfaces, $1);
        }
    }
    
    return @interfaces;
}


=item C<set_interface_description($interface, $description)>

Set the description of an interface to the given string.

=cut

sub set_interface_description
{
    my ($self, $interface, @description) = @_;
    
    $self->send("configure terminal\n");
    $self->expect(10, $prompt);
    $self->send("interface $interface\n");
    $self->expect(10, $prompt);
    $self->send("no description\n");
    $self->expect(10, $prompt);
    $self->send("description @description\n");
    $self->expect(10, $prompt);
    $self->send("end\n");
    $self->expect(10, $prompt);
}


=item C<get_interface_description($interface)>

Returns the description of the interface.

=cut

sub get_interface_description
{
    my ($self, $interface) = @_;
    
    $interface = $self->get_interface_short_form($interface);
    
    my $output = $self->get_output("show run int $interface");
    
    $output =~ m/description (.*)/;
    
    my $result = $1;
    
    # cl2190 | 2008-06-12 | Remove trailing white space
    $result =~ s/\s+$//;
    
    return $result;
}


=item get_trunk_ports()

Returns a list of the I<active> trunk ports on the switch.

=cut


sub get_trunk_ports
{
    my ($self) = @_;

    my @output = $self->get_output("show interface status | inc trunk");

    my @trunks;

    foreach my $line (@output)
    {
        $line =~ m/^(\S+)\s+/;

        push(@trunks, $1);
    }

    return @trunks;
}

=item C<get_unused_ports()>

Returns a list of ports that have had 0 output and 0 input packets.

Not too useful unless you call get_uptime() to know how long the switch has
been going for.

=cut

sub get_unused_ports
{
    my ($self) = @_;
    
    my @output = $self->get_output("show int");
    
    my @unusedPorts;
    my $currentInterface;
    my $packetsIn = -1;
    my $packetsOut = -1;
    
    foreach my $line (@output)
    {
        if ($line =~ m/^(Fast|Gigabit)Ethernet([\w\/]+)/)
        {
            if ($currentInterface && $packetsIn == 0 && $packetsOut == 0)
            {
                push(@unusedPorts, $currentInterface);
            }
            
            my $shortInterface = substr($1, 0, 2);
            $currentInterface = $shortInterface . $2;
            
            $packetsIn = -1;
            $packetsOut = -1;
        }
        
        if ($line =~ m/(\d+) packets in/)
        {
            $packetsIn = $1;
        }
        
        if ($line =~ m/(\d+) packets out/)
        {
            $packetsOut = $1;
        }
   }
   
    # cl2190 | 2008-08-15 | Clean up
    if ($currentInterface && $packetsIn == 0 && $packetsOut == 0)
    {
        push(@unusedPorts, $currentInterface);
    }
    
    return @unusedPorts;
}


=item is_configured_trunk_port($interface)

Returns true if an interface is configured to be a trunk (not necessarily active).

=cut

sub is_configured_trunk_port
{
    my ($self, $interface) = @_;
    
    my $output = $self->get_output("show run int " . $self->get_interface_short_form($interface));
    
    if ($output =~ m/switchport mode trunk/ && $output =~ m/switchport mode access/)
    {
        return undef;
    }
    elsif ($output =~ m/trunk/ )
    {
        return 1;
    }
    
    # cl2190 | 2008-06-26 | Cisco switch will auto-negociate to trunk mode
    # Ian: "If you like, it's not exactly right, but..."
    return 0;
}

=item is_active_trunk_port($interface)

Returns true if an interface is actively trunking.

=cut

sub is_active_trunk_port
{
    my ($self, $interface) = @_;
    
    my $output = $self->get_output("show interface status | inc " . $self->get_interface_short_form($interface) . " ");
    
    if ($output =~ m/trunk/)
    {
        return 1;
    }
    
    return 0;
}

=item is_trunk_port($interface)

Returns true if an interface is a actively trunking (ie. synonymous with
is_active_trunk_port($interface))

=cut

sub is_trunk_port
{
    my ($self, $interface) = @_;
    
    return $self->is_active_trunk_port($interface);
}

=item get_wireless_ports()

Returns a list of all interfaces connected to a WAP.

=cut

sub get_wireless_ports
{
    my ($self) = @_;
    
    my @output = $self->get_output("show cdp neighbors");
    
    my @ports;
    
    foreach my $line (@output)
    {
        if ($line =~ m/\s*(\S+ \S+)\s+\S+\s+AIR/)
        {        
            push(@ports, $self->get_interface_short_form($1));
        }
    }

    return @ports;
}

=item is_wireless_port($interface)

Returns true if the given interface is connected to a WAP.

=cut

sub is_wireless_port
{
    my ($self, $interface) = @_;
    
    $interface = $self->get_interface_short_form($interface);
    
    my @ports = $self->get_wireless_ports();
    
    if (grep {$_ eq $interface} @ports) 
    {
        return 1;
    }
    
    return 0;
}


=item C<is_disabled_port($interface)>

Returns true if the port is disabled.

=cut

sub is_disabled_port
{
    my ($self, $interface) = @_;
    
    $interface = $self->get_interface_short_form($interface);
    
    my $output = $self->get_output("show interface status | inc $interface ");
    
    if ($output =~ m/disabled/)
    {
        return 1;
    }
    
    return 0;
}

=item C<get_disabled_ports()>

Returns a list of all disabled ports.

=cut

sub get_disabled_ports
{
    my ($self, $interface) = @_;

    my @output = $self->get_output("show interface status | inc disabled");
    
    my @disabledPorts;
    
    foreach my $line (@output)
    {
        $line =~ m/^(\S+)/;
        
        push (@disabledPorts, $1);
    }
    
    return @disabledPorts;
}
    
=item C<get_mac_address_interfaces($lowerThreshold, $upperThreshold, $includeTrunkPorts, $includeWirelessPorts)>

Returns a list of interfaces that have multiple MAC addresses defined to them,
including active trunk ports or wireless ports.

You can exclude active trunk ports and/or wireless ports by passing false values to
the arguments.

The upper threshold and lower threshold filter out interfaces based on
how many MAC addresses are connected to it.

Upper default is 99999
Lower default is 0

I<Requested by Ian Stubbs>


=cut

sub get_mac_address_interfaces
{
    my ($self, $lowerThreshold, $upperThreshold, $includeTrunkPorts, $includeWirelessPorts) = @_;

    my %seenPorts;

    $includeTrunkPorts = 1 if !defined($includeTrunkPorts);
    $includeWirelessPorts = 1 if !defined($includeWirelessPorts);
    $upperThreshold = 99999 if !defined($upperThreshold);
    $lowerThreshold = 0 if !defined($lowerThreshold);

    my @interfaceList = $self->get_interfaces();

    foreach my $i (@interfaceList)
    {
        $seenPorts{$i} = 0;
    }

    my @output = $self->get_output("show mac address-table");

    foreach my $line (@output)
    {        
        $line =~ m/^\s*\S+\s+\S+\s+\S+\s+(\S+)/;

        my $port = $1;

        if (defined($port) && $port ne "CPU" && defined($seenPorts{$port}))
        {
            $seenPorts{$port} = $seenPorts{$port} + 1;
        }
    }

    while (my ($key, $value) = each(%seenPorts))
    {
        if ($value > $upperThreshold || $value < $lowerThreshold ||
            ($self->is_wireless_port($key) && !$includeWirelessPorts) ||
            ($self->is_active_trunk_port($key) && !$includeTrunkPorts))
        {
            delete($seenPorts{$key});
        }
    }

    return %seenPorts;
}


=item C<enable_mac_filtering($interface)>

Turns on MAC filtering for a given interface.

=cut

sub enable_mac_filtering
{
    my ($self, $interface, $threshold, $prefix) = @_;
    
    if(!defined($prefix))
    {
        $prefix = "";
    }
    else
    {
        $prefix .= " ";
    }
    
    # cl2190 | 2008-06-26 | Ian: "You can't break anything if it's this high"
    $threshold = 255 if not defined($threshold);
    
    $self->send("configure terminal\n");
    $self->expect(10, $prompt);
    $self->send("int $interface\n");
    $self->expect(10, $prompt);
    $self->send($prefix . "switchport port-security\n");
    $self->expect(10, $prompt);
    $self->send($prefix . "switchport port-security aging time 20\n");
    $self->expect(10, $prompt);
    $self->send($prefix . "switchport port-security violation restrict\n");
    $self->expect(10, $prompt);
    $self->send($prefix . "switchport port-security max $threshold\n");
    $self->expect(10, $prompt);
    $self->send("end\n");
    $self->expect(10, $prompt);
}

=item C<disable_mac_filtering($interface)>

Disable MAC filtering for a given interface.

=cut

sub disable_mac_filtering
{
    my ($self, $interface, $threshold) = @_;

    $self->enable_mac_filtering($interface, $threshold, "no");
}


=item C<deploy_firmware($firmwareLocation, $force)>

Deploys a new firmware by copying it from the location (can be a TFTP server),
checking it's valid for the device, then booting from it. The old firmware
file is left behind.

Because this function cannot query for the size of a file before it's copied
across, it should usually be preceeded by a check to C<get_free_space> to
make sure there's enough for the copy to succeed (otherwise it will fail
after a long timeout).

A file is deemed valid if the first characters before the hyphen match the
current firmware. A current firmware of C<c2960-oldfirmware.bin> and a new
one of <c2960-newfirmware.bin> will match, but C<c3620-oldfirmware.bin> will
not allow <c2960-newfirmware.bin> to be installed. If you want to force the
install BECAUSE YOU'RE REALLY REALLY SURE THE NEW FIRMWARE MATCHES THE DEVICE
you can do so by setting the C<$force> parameter to true. You should almost
always never set this value.

=cut

sub deploy_firmware
{
    my ($self, $firmwareLocation, $force) = @_;
    
    my $currentFirmware = $self->get_image_filename();
    my $newFirmware = $self->get_filename_from_pathname($firmwareLocation);
    
    $currentFirmware =~ m/^(\w+)-/;
    my $currentFirmwareDevice = $1;
    
    $newFirmware =~ m/^(\w+)-/;
    my $newFirmwareDevice = $1;
    
    if ($currentFirmwareDevice ne $newFirmwareDevice)
    {
        print $self->get_log_string("Firmwares don't match ($currentFirmwareDevice against $newFirmwareDevice), won't apply without force.");
        return 0;
    }
    
    if (!$self->copy_file($firmwareLocation, "flash:/$newFirmware"))
    {
        print $self->get_log_string("Firmware could not be copied to device");
        return 0;
    }
    
    $self->send("configure terminal\n");
    $self->expect(10, $prompt);
    $self->send("boot system flash:/$newFirmware\n");
    $self->expect(10, $prompt);
    $self->send("end\n");
    $self->expect(10, $prompt);
}

=back

=head3 Miscellaneous Conveniences

=over

=item C<get_uptime>

Returns uptime as a string (like "4 days, 3 weeks, 2 hours, 11 minutes").

=cut

sub get_uptime
{
    my ($self) = @_;
    
    my $output = $self->get_output("show ver");
    
    $output =~ m/uptime is ([\w ,]+)/g;
    
    return $1;
}
    
=item C<get_contact_information>

Get the contact information for the device.

=cut

sub get_contact_information
{
    my ($self) = @_;
    
    my $output = $self->get_output("show snmp contact");
    
    chomp($output);
    
    return $output;
}


=item C<get_device_location>

Get the location information for the device.

=cut

sub get_device_location
{
    my ($self) = @_;
    
    my $output = $self->get_output("show snmp location");
    
    chomp($output);
    
    return $output;
}

=item C<set_snmp_contact_location($contact, $location)>

Set the description of an interface to the given string.

=cut

sub set_snmp_contact_location
{
    my ($self, $contact, $location) = @_;
    
    $self->send("configure terminal\n");
    $self->expect(10, $prompt);
    $self->send("snmp-server contact $contact\n");
    $self->expect(10, $prompt);
    $self->send("snmp-server location $location\n");
    $self->expect(10, $prompt);
    $self->send("end\n");
    $self->expect(10, $prompt);
}


=item C<strip_domain($hostname)>

Strips out the .example.org or cisco.com from a host name, returning the
short version.

=cut

sub strip_domain
{
    my ($self, $string) = @_;
    
    $string =~ s/\.example\.org//;
    $string =~ s/.cisco.com//;
        
    return $string;
}

=item get_interface_short_form($interface)

Returns the short form of the interface.

If the interface is "Fas 0/23", returns "Fa0/23", as you would see in the
staus output.

=cut

sub get_interface_short_form
{
    my ($self, $interface) = @_;
    
    $interface = ucfirst($interface);
    
    # cl2190 | 2008-06-12 | Remove white space
    $interface =~ s/\s+//;
    
    # cl2190 | 2008-06-12 | Only two characters at the beginning
    $interface =~ s/^(([A-Za-z]){2})[A-Za-z]*/$1/;
    
    return $interface;
}


=item get_filename_from_pathname($pathname)

Returns the filename from a path. eg: flash:test1/test2/file.txt returns
C<file.txt>.

=cut

sub get_filename_from_pathname
{
    my ($self, $pathname) = @_;
    
    $pathname =~ m/([\w\-\.]+)$/;
    
    return $1;
}


=item save()

Saves any changes to the switch (does a C<write> in CISCO lingo)

=cut

sub save
{
    my ($self) = @_;
    
    $self->get_output("write mem");
}

=back

=head2 Authors

Chris Lewis (C<cl2190>), main author, and Rowan Coleman (authentication), Network Services, Information Services, University of Bristol, 2008. Product owner, and fixes after delivery: Andy Sainsbury.

=cut

# Short forms of device and ACL names, used in reports (from the 2016 version)
sub short_host {
    my $short_host_form;
    ($short_host_form) = @_;
    $short_host_form =~ s/acl-//;
    $short_host_form =~ s/(dr\d+)-(\d+|\w+).*/$1/;
    $short_host_form =~ s/(sr-\d+).*/$1/;
    $short_host_form =~ s/(\wr-\w+).*/$1/;
    $short_host_form =~ s/(bs-\d+).*/$1/;
    $short_host_form =~ s/(sw-(\d+|\w+)).*/$1/;
    $short_host_form =~ s/(fw\d+).*/$1/;
    $short_host_form =~ s/(\w+)-confg.*/$1/;
    $short_host_form =~ s/ce1-res-//;
    return $short_host_form;
}

sub short_acl {
    my $acl_host_name;
    ($acl_host_name) = @_;
    $acl_host_name =~ s/acl-//;
    $acl_host_name =~ s/(dr\d+)-(\d+|\w+).*/$1/;
    $acl_host_name =~ s/(\wr-\w+).*/$1/;
    return $acl_host_name;
}

sub acl_number {
    my $acl_name;
    ($acl_name) = @_;
    $acl_name =~ s/acl-//;
    $acl_name =~ s/dr\d+-//;
    $acl_name =~ s/3-//;
    $acl_name =~ s/mr-site-//;
    $acl_name =~ s/(m|s)r-\d+-//;
    $acl_name =~ s/ce1-res-//;
    return $acl_name;
}

1;
