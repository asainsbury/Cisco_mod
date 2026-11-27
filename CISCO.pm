#! /usr/bin/env perl
# cl2190 | 2008-06-10 | Note: Do NOT turn off PTY echoing. get_output
# relies on the command getting echoed back, to make sure that the command
# was sent correctly.
use lib '/path/to/Cisco_mod';
use strict;
use warnings;
use Expect;
use Conf;
use POSIX;

Conf::start_log();

package CISCO;

our @ISA = ("Expect");

# cl2190 | 2008-06-11 | Variable to store the prompt character usually used
my $prompt = "#";

# cl2190 | 2008-06-11 | INTERNAL: spawn an expect object with the connection
sub spawn 
{
	my ($name,$DEVICE, $username, $logins, $enables) = @_;

	my $self = {};
	
	# cl2190 | 2008-06-06 | If the username/logins/enables were not provided,
	# we can pull them out of the password file instead
	#if (!defined($username) || !defined($logins))
	if (!defined($username) || !defined($logins) || !defined($enables))
	{
	    ($username, $logins, $enables) = get_passwords_from_file($DEVICE);
	}
	
	my $method = get_login_method($DEVICE);
	#print "###$method###\n";
    
    if ($method == 0) {
    	Conf::writeto_log("$DEVICE - no means to connect");
        return undef;
    }
    elsif ($method == 1) {
		$self = $name->SUPER::spawn($Conf::ssh,"$username\@$DEVICE");

		*$self->{"name"} = $DEVICE;
        *$self->{"username"} = $username;
    	*$self->{"logins"} = $logins;
    	*$self->{"enables"} = $enables;
		*$self->{"method"} = $method;

		bless $self, $name;
		#return $self,$username,\@logins,\@enables;
		return $self;
	}
	elsif ($method == 2) {
		$self = $name->SUPER::spawn($Conf::telnet,"$DEVICE");
		bless $self, $name;
		#return $self,$username,\@logins,\@enables;
		return $self;
    }
}

sub login {
	my $self = shift;

	my $name = *$self->{"name"};
	my $username = *$self->{"username"};
	my @logins;
	
	if (defined(*$self->{"logins"}))
	{
	    @logins = split(/\n/,*$self->{"logins"});
    }
	
	while (1){
		#This is where you put in what you expect should see when it attempts a connection
		#and you can send back different responses.

		#each element of @exps has a response in the $loc field, and the ASA doesn't like this list
		#so had to switch to the commented out lines, but then ran into a buffer issue..
		#


		my @exps = ("assword:","> ","yes/no","continue",">","sername","#");
		#my @exps = ("assword:","> ");
		my @res =  $self->expect(4,@exps);
		my $loc = shift @res;
		my $err = shift @res;
		
		if (defined($err) && length($err) > 0){
			Conf::writeto_log("$name - Login error:$err first attempt failed");
			return 0;
			}

		if ($loc == 1) {
			if ($#logins == -1){
			    if (defined($name)) {
				    Conf::writeto_log("$name - no more login passwords $loc");
				}

				$self->hard_close;
				return 0;
			}

			my $pass = shift @logins;
			$self->send("$pass\n");
			Conf::writeto_log("$name - sending password1 $loc");
		}
		elsif ($loc == 2) {
			return 1;
			Conf::writeto_log("$name - section6a  $loc");
		}
		elsif ($loc == 3) {
			$self->send("yes\n");
			Conf::writeto_log("$name - sending password2 $loc");
		}
		elsif ($loc == 4) {
			$self->send(" \n");
			Conf::writeto_log("$name - sending password3 $loc");
		}
		elsif ($loc == 5) {
			return 1;
			Conf::writeto_log("$name - sending password4 $loc");
		}
		elsif ($loc == 6) {
		    if (defined($username)){
			    $self->send("$username\n");
				Conf::writeto_log("$name - sending password5 $loc");
			}
			else{
			    $self->hard_close;
			    return 0;
				Conf::writeto_log("$name - sending password6 $loc");
			}
	    }
		#So that you recognise a cli that goes straight to # not >:
		elsif ($loc == 7) {
			return 1;
		}

	}
}

sub enable {
	my $self = shift;

	my $name = *$self->{"name"};
	my $username = *$self->{"username"};
	my @enables =  split(/,/,*$self->{"enables"});
	#print "\n$name,$username,@enables,\n";

	$self->send("\n");
	while (1){
		my @exps = ("assword:","#",">","> ");
		#my @exps = (">","assword","yes/no","continue",">","sername","#","assword:");

		#my @exps = ('>');
		my @res =  $self->expect(4,@exps);
 
		my $loc = shift @res;
		my $err = shift @res;
		if (defined($err) && length($err) > 0){
			Conf::writeto_log("$name - Enable error:$err Enable section");
			return 0;
			}
		if ($loc == 1) {
			if ($#enables == -1){
				Conf::writeto_log("$name - no more enable passwords $loc\n");
				return 0;
				}
			my $pass = shift @enables;
			my @res = $self->send("$pass\n");
			Conf::writeto_log("$name - section 7 $loc");
			}
		elsif ($loc == 2) {
			return 1;
			}
		elsif ($loc == 3) {
			$self->send("enable\n");
			Conf::writeto_log("$name - section 8 $loc");
			}
		elsif ($loc == 4) {
			$self->send("enable\n");
			Conf::writeto_log("$name - section 8 $loc");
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
	
	$self =	spawn($self,$DEVICE, $username, $logins, $enables) || return 0; #die "$!, $self,  $DEVICE issues!!!!";
	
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
	$self->send("exit\n");

	while (1){
		my @exps = (">","closed");
		my @res =  $self->expect(5,@exps);
	
		my $loc = shift @res;
		my $err = shift @res;

		if (defined($loc) && $loc eq "1") {
			$self->send("logout\n");
			}
		elsif (defined($loc) && $loc eq "2") {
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


# cl2190 | 2008-06-06 | Use nmap to query the device for open ports, and use
# the most secure one according to the original design (I wish Perl had native 
# enums...)
sub get_login_method
{
    my $DEVICE = shift;
	my @nmap_run = `$Conf::nmap -n -p 22,23 -P0 $DEVICE`; #|| Conf::writeto_log("Nmap failed");

    # cl2190 | 2008-06-06 | Presumably method 0 means "broken"
    my $method = 0;

	###########
	# 1 = ssh
	# 2 = telnet
	###########

	foreach my $line (@nmap_run)
	{
		if ($line =~ /22.*open/)
		{
			Conf::writeto_log("$DEVICE - SSH detected as open");
			$method = 1;
			last;
		}
		elsif ($line =~ /23.*open/)
		{
			Conf::writeto_log("$DEVICE - Telnet detected as open");
			$method = 2;
			print "###$method###\n";
		}
	}
	
	return $method;
}


# cl2190 | 2008-06-06 | Return passwords from file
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
			Conf::writeto_log("$DEVICE - $title - $username");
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

