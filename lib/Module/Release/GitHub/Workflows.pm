package Module::Release::GitHub::Workflows;
use strict;

use warnings;
no warnings;

use Exporter qw(import);
use Mojo::URL;
use Mojo::UserAgent;

our @EXPORT = qw(
	check_github_workflows
	);

our $VERSION = '0.001_01';

=encoding utf8

=head1 NAME

Module::Release::GitHub::Workflows - block releases if GitHub workflows have failed

=head1 SYNOPSIS

	use Module::Release::GitHub::Workflows;

=head1 DESCRIPTION

=over 4

=item check_github_workflows( [ARGS] )

Returns true if all of the GitHub workflows passed in their latest run,
and false otherwise.

This looks at the latest 100 runs for pushes to the current branch, and
uses the newest one for each workflow file that's still in the repo. A run
passes if its conclusion is C<success>, C<neutral>, or C<skipped>. Any
other conclusion is a failure, and this returns false right away.

If nothing has failed but some runs haven't finished, this waits four
minutes and checks again. It returns false if there are still unfinished
runs on the fifth try.

The newest run might be for an earlier commit than C<HEAD>, since a
workflow can ignore some files. The output shows the commit for each run.

This also returns false if there aren't any runs, or if the request to
GitHub fails.

The argument is an optional hash reference:

	$release->check_github_workflows( {
		remote         => 'upstream',
		allow_unpushed => 1,
		} );

C<remote> is the name of the git remote to use. The default is the
C<github_remote> setting from F<.releaserc>. Without either, this uses the
first of C<origin>, C<github>, and C<all> that has a GitHub URL.

C<allow_unpushed> is false by default: C<HEAD> has to be the latest commit
in the same branch on the remote. Set it to true to use the latest runs
even if you haven't pushed C<HEAD>.

Set C<GITHUB_TOKEN> in the environment to check a private repo.

=cut

my %Passing = map { $_, 1 } qw(success neutral skipped);
my $Tries   = 5;
my $Delay   = 4 * 60; # seconds

sub check_github_workflows {
	my( $self, $args ) = @_;

	foreach my $try ( 1 .. $Tries ) {
		$self->_print( "Checking GitHub workflows (try $try of $Tries)\n" );

		my @runs;
		unless( eval { @runs = _latest_runs( $self, $args ); 1 } ) {
			$self->_print( "Could not check the workflows: $@" );
			return 0;
			}

		my( $failed, $unfinished ) = ( 0, 0 );
		foreach my $run ( @runs ) {
			my $finished = $run->{status} eq 'completed';
			my $result   = $finished ? $run->{conclusion} : $run->{status};
			if( ! $finished )            { $unfinished++ }
			elsif( ! $Passing{$result} ) { $failed++ }
			$self->_print( sprintf "%s: %s for commit %.7s %s\n",
				$run->{name}, $result, $run->{head_sha}, $run->{html_url} );
			}

		return 0 if $failed;
		return 1 unless $unfinished;
		last if $try == $Tries;

		$self->_print( "Some workflows haven't finished. Checking again in 4 minutes\n" );
		_wait( $Delay );
		}

	$self->_print( "The workflows didn't finish after $Tries tries\n" );
	return 0;
	}

# The tests replace this so they don't really wait
sub _wait { sleep $_[0] }

# These die with the reason, and check_github_workflows reports it.
sub _latest_runs {
	my( $self, $args ) = @_;

	my $branch = _git( $self, qw(rev-parse --abbrev-ref HEAD) );
	die "HEAD isn't on a branch\n" if $branch eq 'HEAD';

	my( $remote, $repo ) = _remote( $self, $args->{remote} );
	_check_head( $self, $branch, $remote ) unless $args->{allow_unpushed};

	my %files = map { $_, 1 } split /\n/, _git( $self, qw(ls-files .github/workflows) );

	my %latest;
	foreach my $run ( _fetch_runs( $repo, $branch ) ) {
		my( $file ) = $run->{path} =~ m{(\.github/workflows/[^\@]+)};
		next unless $files{$file};
		next if $latest{$file} and $latest{$file}{run_number} > $run->{run_number};
		$latest{$file} = $run;
		}
	die "There aren't any runs for pushes to $branch\n" unless %latest;

	return map { $latest{$_} } sort keys %latest;
	}

sub _git {
	my( $self, @args ) = @_;

	chomp( my $output = $self->run( 'git', @args ) );
	die "git $args[0] failed\n" if $self->run_error;

	return $output;
	}

# The name and the GitHub repo of the first remote that has one
sub _remote {
	my( $self, $remote ) = @_;

	my @names  = $remote || $self->config->github_remote || qw(origin github all);
	my %exists = map { $_, 1 } split /\n/, _git( $self, 'remote' );

	foreach my $name ( grep { $exists{$_} } @names ) {
		my $repo = _repo( _git( $self, qw(remote get-url), $name ) );
		return( $name, $repo ) if $repo;
		}

	die "There isn't a GitHub repo in these remotes: @names\n";
	}

sub _check_head {
	my( $self, $branch, $remote ) = @_;

	my $ref       = "refs/heads/$branch";
	my $local     = _git( $self, qw(show-ref --verify --hash), $ref );
	my( $pushed ) = split /\t/, _git( $self, 'ls-remote', $remote, $ref );
	die "HEAD isn't the latest commit in $branch on $remote\n" unless $pushed eq $local;
	}

sub _repo {
	my( $url ) = @_;

	my( $repo ) = $url =~ m{\A(?:https://(?:[^/\@]+\@)?|(?:ssh://)?git\@)github\.com[:/]([^/]+/[^/]+?)(?:\.git)?/?\z};

	return $repo;
	}

sub _fetch_runs {
	my( $repo, $branch ) = @_;

	my $url = Mojo::URL->new( "https://api.github.com/repos/$repo/actions/runs" )
		->query( branch => $branch, event => 'push', per_page => 100 );
	my %headers = ( Accept => 'application/vnd.github+json' );
	$headers{Authorization} = "Bearer $ENV{GITHUB_TOKEN}" if length $ENV{GITHUB_TOKEN};

	my $response = Mojo::UserAgent->new->get( $url, \%headers )->result;
	die "GitHub responded with " . $response->code . "\n" unless $response->is_success;

	my $runs = eval { $response->json->{workflow_runs} };
	die "GitHub's response doesn't have a list of runs\n" unless ref $runs eq 'ARRAY';

	return @$runs;
	}

=back

=head1 TO DO


=head1 SEE ALSO

=over 4

=item * L<Module::Release>

=back

=head1 SOURCE AVAILABILITY

This source is on GitHub:

	https://github.com/briandfoy/module-release-github-workflows

=head1 AUTHOR

brian d foy, C<< <briandfoy@pobox.com> >>

=head1 COPYRIGHT AND LICENSE

Copyright © 2026-2027, brian d foy, All Rights Reserved.

You may redistribute this under the terms of the Artistic License 2.0.

=cut

1;
