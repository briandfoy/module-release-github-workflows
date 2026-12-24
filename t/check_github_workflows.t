use strict;
use warnings;

use Test::More;
use Mojo::Transaction::HTTP;

package Local::Release {
	use Module::Release::GitHub::Workflows;

	sub new {
		my( $class, %output ) = @_;
		bless {
			'rev-parse' => "master\n",
			'show-ref'  => "0123456789abcdef\n",
			'ls-remote' => "0123456789abcdef\trefs/heads/master\n",
			'remote'    => "origin\n",
			'origin'    => "git\@github.com:briandfoy/some-repo.git\n",
			'ls-files'  => ".github/workflows/linux.yml\n.github/workflows/macos.yml\n",
			%output
			}, $class;
		}

	sub run {
		my( $self, @command ) = @_;
		$self->{ $command[1] eq 'remote' ? $command[-1] : $command[1] };
		}

	sub config        { $_[0] }
	sub github_remote { $_[0]{github_remote} }
	sub run_error { $_[0]{error} }
	sub _print    { my $self = shift; $self->{printed} .= join '', @_ }
	}

is_deeply(
	\@Module::Release::GitHub::Workflows::EXPORT,
	[ 'check_github_workflows' ],
	'exports only check_github_workflows'
	);

# A run that passed, with any changes
sub workflow_run {
	my( $name, %changes ) = @_;

	return {
		name       => $name,
		path       => ".github/workflows/$name.yml",
		run_number => 1,
		status     => 'completed',
		conclusion => 'success',
		head_sha   => '0123456789abcdef',
		html_url   => "https://github.com/briandfoy/some-repo/$name",
		%changes
		};
	}

# The runs can be a code reference to return something different each time
my @waits;
sub check {
	my( $runs, %output ) = @_;

	@waits = ();
	no warnings 'redefine';
	local *Module::Release::GitHub::Workflows::_wait = sub { push @waits, $_[0] };
	local *Module::Release::GitHub::Workflows::_fetch_runs =
		ref $runs eq 'CODE' ? $runs : sub { @$runs };

	my $release = Local::Release->new( %output );
	return( $release->check_github_workflows( $output{args} ), $release->{printed} );
	}

my $linux = workflow_run( 'linux' );

# label, expected, what it prints, runs, changed git output
my @tests = (
	[ 'all pass', 1, qr/linux: success for commit 0123456 /, [ $linux, workflow_run( 'macos' ) ] ],
	[ 'one fails', 0, qr/macos: failure/, [ $linux, workflow_run( 'macos', conclusion => 'failure' ) ] ],
	[ 'skipped', 1, qr/linux: skipped/, [ workflow_run( 'linux', conclusion => 'skipped' ) ] ],
	[ 'still running', 0, qr/linux: in_progress/, [ workflow_run( 'linux', status => 'in_progress', conclusion => undef ) ] ],
	[ 'newer run passes', 1, qr/linux: success/, [ workflow_run( 'linux', run_number => 2 ), workflow_run( 'linux', conclusion => 'failure' ) ] ],
	[ 'newer run fails', 0, qr/linux: failure/, [ $linux, workflow_run( 'linux', run_number => 2, conclusion => 'failure' ) ] ],
	[ 'deleted workflow failed', 1, qr/linux: success/, [ $linux, workflow_run( 'old', conclusion => 'failure' ) ] ],
	[ 'path with a ref', 0, qr/linux: failure/, [ workflow_run( 'linux', path => '.github/workflows/linux.yml@master', conclusion => 'failure' ) ] ],
	[ 'no runs', 0, qr/aren't any runs/, [] ],
	[ 'not pushed', 0, qr/isn't the latest commit/, [ $linux ], 'ls-remote' => "fedcba9876543210\trefs/heads/master\n" ],
	[ 'branch not on GitHub', 0, qr/isn't the latest commit/, [ $linux ], 'ls-remote' => '' ],
	[ 'not on a branch', 0, qr/isn't on a branch/, [ $linux ], 'rev-parse' => "HEAD\n" ],
	[ 'not GitHub', 0, qr/isn't a GitHub repo/, [ $linux ], 'origin' => "https://example.com/o/r.git\n" ],
	[ 'github remote', 0, qr/in master on github/, [ $linux ], 'remote' => "github\norigin\n", 'origin' => "https://example.com/o/r.git\n", 'github' => "https://github.com/o/r.git\n", 'ls-remote' => '' ],
	[ 'all remote', 0, qr/in master on all/, [ $linux ], 'remote' => "all\n", 'all' => "https://github.com/o/r.git\n", 'ls-remote' => '' ],
	[ 'configured remote', 0, qr/in master on upstream/, [ $linux ], 'remote' => "origin\nupstream\n", 'upstream' => "https://github.com/o/r.git\n", 'github_remote' => 'upstream', 'ls-remote' => '' ],
	[ 'configured remote is missing', 0, qr/in these remotes: upstream/, [ $linux ], 'github_remote' => 'upstream' ],
	[ 'remote option beats the config', 0, qr/in master on origin/, [ $linux ], 'github_remote' => 'upstream', 'args' => { remote => 'origin' }, 'ls-remote' => '' ],
	[ 'unpushed is allowed', 1, qr/linux: success/, [ $linux ], 'args' => { allow_unpushed => 1 }, 'ls-remote' => '' ],
	[ 'git fails', 0, qr/git rev-parse failed/, [ $linux ], 'error' => 1 ],
	);

foreach my $test ( @tests ) {
	my( $label, $expected, $pattern, $runs, %output ) = @$test;
	my( $passed, $printed ) = check( $runs, %output );
	is( $passed, $expected, "$label: returns $expected" );
	like( $printed, $pattern, "$label: prints the reason" );
	}

my $running = workflow_run( 'linux', status => 'in_progress', conclusion => undef );
my $failed  = workflow_run( 'linux', conclusion => 'failure' );

# label, expected, number of waits, what it prints, runs for each try
my @retry_tests = (
	[ 'passes on the first try', 1, 0, qr/try 1 of 5/, [ $linux ] ],
	[ 'passes on the third try', 1, 2, qr/try 3 of 5/, [ $running ], [ $running ], [ $linux ] ],
	[ 'passes on the last try', 1, 4, qr/try 5 of 5/, ( [ $running ] ) x 4, [ $linux ] ],
	[ 'fails on the second try', 0, 1, qr/linux: failure/, [ $running ], [ $failed ] ],
	[ 'fails while another is running', 0, 0, qr/macos: failure/, [ $running, workflow_run( 'macos', conclusion => 'failure' ) ] ],
	[ 'never finishes', 0, 4, qr/didn't finish after 5 tries/, ( [ $running ] ) x 5 ],
	);

foreach my $test ( @retry_tests ) {
	my( $label, $expected, $count, $pattern, @tries ) = @$test;
	my( $passed, $printed ) = check( sub { @{ shift @tries } } );
	is( $passed, $expected, "$label: returns $expected" );
	like( $printed, $pattern, "$label: prints what happened" );
	is_deeply( \@waits, [ ( 240 ) x $count ], "$label: waits 4 minutes $count times" );
	is( scalar @tries, 0, "$label: uses every try it should" );
	}

foreach my $url ( qw(
	git@github.com:o/r.git
	ssh://git@github.com/o/r.git
	https://github.com/o/r.git
	https://github.com/o/r
	) ) {
	is( Module::Release::GitHub::Workflows::_repo( $url ), 'o/r', "finds the repo in $url" );
	}

sub fetch {
	my( $code, $body ) = @_;

	my $tx = Mojo::Transaction::HTTP->new;
	$tx->res->code( $code )->body( $body );

	no warnings 'redefine';
	local *Mojo::UserAgent::get = sub { $tx };
	return eval { [ Module::Release::GitHub::Workflows::_fetch_runs( 'o/r', 'master' ) ] };
	}

is_deeply( fetch( 200, '{"workflow_runs":[{"name":"linux"}]}' ), [ { name => 'linux' } ], 'decodes the runs' );

is( scalar fetch( 404, '{}' ), undef, 'dies when the request fails' );
like( $@, qr/404/, 'error has the response code' );
is( scalar fetch( 200, 'not JSON' ), undef, 'dies when the response is not JSON' );
like( $@, qr/list of runs/, 'error says what is missing' );

done_testing();
