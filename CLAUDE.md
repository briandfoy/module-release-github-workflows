# Module::Release::GitHub::Workflows

A plugin for Module::Release that checks whether the GitHub workflows
passed, so `release` can stop when they didn't. The `release` script
doesn't call it yet, and it has never been released.
`plans/next-version/plan.md` has the original plan, if it's there. The code
has moved on from it, so trust the code where they disagree.

This file is in the repo but not in the distribution (see
`MANIFEST.SKIP`). `plans/` is in neither.

Claude can commit to git in this project when a person tells it to.

## What it does

* `check_github_workflows` is the only exported method. It returns true if
  the latest run of every workflow passed, and false otherwise. It doesn't
  die: it prints the reason, and the caller decides whether to stop.
* The helpers are private functions that die with the reason, which
  `check_github_workflows` catches and prints.
* It looks only at runs for pushes to the current branch, and only at
  workflow files that are still in the repo. Any conclusion but `success`,
  `neutral` or `skipped` is a failure.
* A failure is false right away. If runs are only unfinished, it checks
  every 4 minutes, up to 5 tries, and then returns false.
* `HEAD` has to be the latest commit on the remote, unless the caller
  passes `allow_unpushed`. Ask the remote with `git ls-remote`. Don't use
  `origin/master`, which goes stale after pushing through another remote.
* The remote is the `remote` argument, then `github_remote` from
  `.releaserc`, then the first of `origin`, `github` and `all` that has a
  GitHub URL.
* It sends `GITHUB_TOKEN` if that's set. GitHub rejects a bad token even
  for a public repo, so the check is false then.
* The tests replace `run` and the fetch, so they don't use the network.

## Layout

* `lib/Module/Release/GitHub/Workflows.pm` is the whole module.
  `$VERSION` lives here.
* `Makefile.PL` is a modulino. Run it to build, or `require` it and call
  `arguments` to get the `WriteMakefile` data.
* `t/` holds the tests. `t/test_manifest` (Test::Manifest) sets which
  tests `make test` runs and in what order, so add new test files there.
* `xt/changes.t` is an author test. It fails until `Changes` has a
  release.
* `Changes` is written at release time. Missing entries for recent
  commits are not a mistake.

## Perl and tests

* The minimum Perl is v5.20 (`MIN_PERL_VERSION` in `Makefile.PL`).
* `prove -l t` runs the tests. So do `perl Makefile.PL` and `make test`.
* Indent with tabs. Closing braces are indented to the level of the block
  they close.

## How Module::Release plugins work

* `load_mixin` loads the plugin from inside Module::Release, and Exporter
  puts the plugin's methods there. Never export `new` or `init`, since
  those would replace Module::Release's own.
* `$self` is a Module::Release object. Call helpers that aren't exported
  as functions, not as methods.
* Use `_print`, `_debug`, `_warn`, `_die` and `run` from Module::Release.
  `run` doesn't die when a command fails, so check `run_error`.
* Settings come from `.releaserc` through `$self->config`.
* The `release` script is in the module-release repo. It has to call the
  plugin, so a new check needs a change there too.
* Module::Release::Git is a good example to follow.
