# Module::Release::GitHub::Workflows

A plugin for Module::Release that should stop a release when the GitHub
workflows have failed. It isn't written yet: the module is still the
distribution template with an empty `new` and `init`, and it has never
been released. `plans/next-version/plan.md` has the plan, if it's there.
Update this file when the module does something.

This file is in the repo but not in the distribution (see
`MANIFEST.SKIP`). `plans/` is in neither.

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
