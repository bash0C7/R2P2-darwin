# repl — evaluate Ruby on the device

日本語版: [README_jp.md](README_jp.md)

A SwiftUI app (`PicoRubyRunner`) with a text editor, a Run button, and an output
view. Whatever Ruby you type is compiled and executed on the device, and the
captured output comes back on screen.

This is the entry-point example: the bare `ios:*` rake tasks are aliases of
`ios:repl:*`, so `rake ios` builds and launches this app.

## How it works

There is no bundled `.rb` here — the Ruby is what you type at runtime. The
cross-built `libmruby.a` carries the prism compiler inside the VM, so the source
is compiled on the device itself rather than ahead of time on the Mac.

Each Run is one bridge call:

```
ContentView (TextEditor + Run)
        │  repl_eval(source)                  bridge/picoruby_bridge.c
        ▼
  a fresh single-use PicoRuby VM              prism compiles the source, the VM runs it
        │  captured stdout + stderr           an uncaught exception is printed as a
        ▼                                     backtrace rather than crashing the app
  String shown in the output view
```

- `repl_eval(const char *src)` (declared in `../../../bridge/picoruby_bridge.h`)
  opens a fresh VM, compiles and runs `src`, and returns everything written to
  stdout and stderr — compile diagnostics and uncaught-exception backtraces
  included — as a malloc'd string the caller must free.
- Output capture redirects file descriptors 1 and 2 into a temporary file for
  the duration of the call, so anything the VM or a C gem writes is caught, not
  just Ruby-level `print`.
- A new VM per Run means every evaluation starts from a clean slate. The VM's
  heap is allocated per call and released wholesale when the call returns.
- `ContentView.run()` calls it on a background thread and frees the returned
  string. A NULL return — allocation or VM setup failure — is displayed as
  `(VM failed to start)`.

The editor starts with a benchmark snippet that compares an interpreted kernel,
its AOT build, and a GPU kernel, and prints `parity: ALL OK` when the three agree.
The app runs it on appear (and when the language or parser changes), so a fresh launch shows its result without a
tap, and `rake ios:repl:observe` checks a launch's console output for
`parity: ALL OK`.

## Files

The VM, the C bridge, and the build configs live at the repository root
(`../../../bridge`, `../../../build_config`); this directory is only the app.

- `Sources/App.swift` — the `@main` entry point; one `WindowGroup`.
- `Sources/ContentView.swift` — editor, Run button, output view; calls `repl_eval`.
- `Sources/PicoRubyRunner-Bridging-Header.h` — exposes the C bridge to Swift.
- `Sources/RakeSource.swift` — builds the Ruby that runs a Rakefile through
  `PicorakeRepl` (see [Rakefile (picorake)](#rakefile-picorake)).
- `Resources/app_rakefile.rb` — the in-app Rakefile the Rake pane starts with (not
  the repository's `Rakefile`; see below).
- `picoruby-picorake_repl/` — the example gem behind the Rake pane.
- `project.yml` — the xcodegen project: compiles the bridge sources and links
  `-lmruby` against the staged `libmruby.a` under `Vendor/lib`.
- `aot-kernel/bench_tick.rb` — the AOT kernel: module `BenchTick` with one
  `def self.tick`, typed by an inline `#:` RBS comment (no `.rbs` sidecar). See
  [AOT native kernel](#aot-native-kernel).
- `picoruby-bench_tick/` — the generated mrbgem. Not in the tree; it is
  gitignored and regenerated from `aot-kernel/`.

`Vendor/` is produced by `rake ios:lib` and is not a source directory.

## Build and run

### Simulator

```sh
rake ios          # lib -> gen -> build -> run
```

Type an expression and tap Run.

### Device

Before the first on-device build, replace `DEVELOPMENT_TEAM: YOUR_TEAM_ID` in
`project.yml` with your own Team ID — see
[Running on a device](../../../README.md#running-on-a-device).

```sh
rake ios:device:all
```

### Mac (Mac Catalyst)

The same iPad SwiftUI code builds as a real macOS app with Mac Catalyst. It
launches signed to run locally (ad-hoc), with no Apple ID in Xcode.

```sh
rake ios:repl:mac:all                         # mac:lib -> gen -> mac:build -> mac:run
APP_LAUNCH_ARGS=--perl rake ios:repl:mac:run  # start in Perl
```

Things that bite:

- **Why Catalyst, not Designed for iPad.** Designed for iPad runs the iOS
  (iphoneos) build on the Mac and needs a team's signature: with no Apple ID in
  Xcode → Settings → Accounts it stops at `No Accounts`, and ad-hoc signing is
  refused with `Ad Hoc code signing is not allowed with SDK 'iOS …'`. Built
  unsigned, signed ad-hoc afterwards and wrapped as `X.app/Wrapper/X.app` +
  `WrappedBundle`, it is still refused by `open` with LaunchServices error
  -10673. A Catalyst build is a macOS app and has none of these limits.
- **Catalyst has its own libmruby.** `build_config/r2p2-picoruby-ios-repl-catalyst.rb`
  compiles against the macOS SDK with `-target arm64-apple-ios17.0-macabi`, with
  the device gems and defines. It is staged in `Vendor-catalyst/`, which
  `project.yml` links only for the macosx SDK (`LIBRARY_SEARCH_PATHS[sdk=macosx*]`),
  so it never touches the `Vendor/lib` that the Simulator and device builds share.
- **Tell the archives apart by platform.** All are arm64, so `lipo -info` cannot;
  read `platform` in an object's `LC_BUILD_VERSION` (`2` device, `6` Catalyst,
  `7` Simulator): `ar -x <libmruby.a> <obj>.o && otool -l <obj>.o | grep -A3 LC_BUILD_VERSION`
- **The destination is `platform=macOS,arch=arm64,variant=Mac Catalyst`.**
  Bracketed names such as `-showdestinations`' `variant:Designed for [iPad,iPhone]`
  fail to parse as a `-destination`.
- **A Catalyst app ignores `kill` (TERM).** Quit one started from a terminal with
  ⌘Q, or `kill -9` its pid.
- **The window has the iPad (regular) width on the Mac too.** The editor sits on
  the left, output and Ruby on the right. The code size is in the menu bar:
  View → Bigger Text (⌘+) / Smaller Text (⌘-) / Actual Size (⌘0), kept in
  `@AppStorage`.
- **The output also goes to stdout.** `ContentView.run()` prints each result, so
  running `Contents/MacOS/PicoRubyRunner --perl` directly checks a run without
  looking at the window.
- **After adding a Swift file to `Sources/`, run `rake ios:repl:gen` again.**
  xcodegen reads `Sources/` when it generates; until then the build fails
  with `cannot find … in scope`.

## The screen

<img src="screenshots/iphone-perl.png" alt="Perl on iPhone: the program's output, with the Ruby it became behind the Ruby switch" width="200"> <img src="screenshots/iphone-aot.png" alt="Perl AOT on iPhone: fib(32) through the interpreter and natively, 7.2x" width="200"> <img src="screenshots/iphone-rake.png" alt="Rake on iPhone: picorake lists the tasks of the in-app Rakefile" width="200"> <img src="screenshots/iphone-r2p.png" alt="Ruby→Perl on iPhone: converted on the device, with the Ruby's own output" width="200">

<img src="screenshots/ipad-aot.png" alt="Perl AOT on iPad: the editor on the left, the output on the right" width="500">

<img src="screenshots/ipad-r2p.png" alt="Ruby→Perl on iPad: the editor, the output, and the Perl it became" width="500">

- Ruby / Perl / Perl AOT / Ruby→Perl / Rake switches at the top centre. For Perl
  and Perl AOT, the parser menu (descent / racc / lrama) sits at the top right on
  iPad and Mac, and beside Run in the bottom bar on iPhone, where the five
  languages take the top bar's width (there Perl AOT reads "AOT" and Ruby→Perl
  "→Perl"). Switching either runs again.
- Run is also ⌘R (an iPad hardware keyboard, and the Mac).
- The result is split into Output (what the program printed) and the code it
  was translated to (the Ruby a Perl program became, or the Perl a Ruby program
  became): one at a time behind a switch on iPhone, stacked on iPad and Mac. The
  split follows the `# Output` / `# Ruby (<parser>)` lines of `Ppism.demo` and
  the `# Perl (ruby_to_perl)` / `# Output` lines of `Ppism::RubyToPerl.demo`
  (`Sources/DemoOutput.swift`, tested by `ruby test_demo_output.rb`).
- Output's header shows how long the run took and whether it failed (red for
  `parse error:`, `not converted:`, `picorake aborted!`, or a VM that did not start).
- Ruby is not wrapped; it scrolls sideways.

## Rakefile (picorake)

There are two kinds of Rakefile here, kept apart.

| | Development and build | In the app |
|---|---|---|
| File | the repository's `Rakefile` and `rakelib/*.rake` | `examples/ios/repl/Resources/app_rakefile.rb` |
| Does | cross-builds libmruby, builds with Xcode, observe, smoke | the sample the Rake pane runs |
| Read by | CRuby's `rake` on the Mac | picorake inside the iPhone (`picoruby-picorake_repl`) |

The in-app one is not named `Rakefile`, so `rake` typed in its directory cannot
pick it up as the development one. The only development task that reads it is
`smoke:picorake`, which checks the very same text on the host.

The Rake pane runs a Rakefile with [picorake](https://github.com/bash0C7/picorake),
a task runner for PicoRuby that reads Rakefiles. Above the editor is the rest of
the `picorake` command line (empty runs `default`; `-n`, `-T`, `NAME=VALUE`
and `task[arg,...]` work as in picorake). A Run prints what a terminal would:

```
$ picorake -T          the tasks that have a desc
$ picorake -n ARGS     the order the tasks would run in
$ picorake ARGS        the run
```

With `-T` or `-n` in the arguments, only that one command runs.
`rake ios:repl:observe_rake` launches the app with `--rake` to start in this pane.

- The build configs pull in `picorake-cli` (and its core gem `picorake`) from
  GitHub, pinned with `checksum_hash`. `picorake-spawn` and `picorake-bin` are
  left out: an iOS app cannot start processes, and `picorake-bin` builds a host
  executable that a cross-build cannot produce.
- `sh` fails with `sh cannot run on iOS` and picorake stops with
  `picorake aborted!`. Tasks written in Ruby run, and so does Perl through
  `Ppism.run`, as the seed shows.
- The Rakefile is written to `<app tmp>/picorake/Rakefile` and picorake runs in
  that directory, so `file` tasks compare times there. Files stay between Runs:
  a second Run of the seed skips `hello.txt`.
- `rake smoke:picorake` runs the seed and more Rakefiles through the same
  `repl_eval` on the host twin build (`build_config/r2p2-picoruby-host-ppism.rb`).
  `rakelib/picorake_source.rb` builds the same Ruby as `RakeSource.swift`, and
  `rakelib/test_picorake_source.rb` checks the two agree.

## AOT native kernel

Alongside the interpreter, this example runs one Ruby method as native code
compiled ahead of the build, so the two can be benchmarked against each other.
`BenchTick.tick(seed, n)` (`aot-kernel/bench_tick.rb`) is compiled by matz's
[spinel](https://github.com/matz/spinel) and wrapped into the
`picoruby-bench_tick` mrbgem by
[spinel-mrbgem](https://github.com/bash0C7/spinel-mrbgem). The interpreted baseline in the
seed is `bench_tick_rb`.

The seed in `Sources/ContentView.swift` first checks that the interpreted and
native versions agree, then sweeps the per-call batch size `n`. On a physical
iPhone 16e the native version reaches roughly 50× once each call does enough
work to amortize the cost of crossing the VM boundary — dispatch, argument
check, and spinel's `setjmp`. The interpreter stays roughly flat across the
sweep.

### Regenerating the gem

`picoruby-bench_tick/` is **not in the repository**. It is gitignored and
regenerated from the kernel source, the same way `vendor/picoruby` is fetched
rather than vendored. Generation is deterministic for a given spinel and spinel-mrbgem
version, so the gem is a build product, not source.

spinel and spinel-mrbgem are external tools, located the way you would locate a
compiler. `rake aot:setup` fetches the pinned commits of both (a shallow fetch)
into `build/aot`, and `rake aot:regen` passes every `def self.` of the kernel
file's top-level modules to spinel-mrbgem as the entries. By hand:

```sh
cd examples/ios/repl/aot-kernel
SPINEL=/path/to/spinel/bin/spinel \
  ruby /path/to/spinel-mrbgem/spinel-mrbgem.rb bench_tick.rb BenchTick.tick -o bench_tick -d ..
#   -> ../picoruby-bench_tick/
```

The generated gem holds the kernel and a copy of spinel-mrbgem, and runs spinel again
when libmruby is built, with that build's C compiler. So the libmruby build needs
spinel too: `rakelib/aot.rake` sets `SPINEL` to `build/aot/spinel/bin/spinel`
unless the environment names another. Each gem carries its own sealed copy of
spinel's runtime, so the build can link several of them (this app links
`picoruby-bench_tick` and `picoruby-fib_pl`).

`rake ios:repl:lib` links the gem in through one `conf.gem` line in the build
config, so the gems are made before `ios:repl:lib`, `ios:repl:device:lib` and
`ios:repl:mac:lib`. The full apply-and-embed procedure —
including how to do this for a method of your own — is in the `aot-embed` skill
(`.claude/skills/aot-embed/`).

## Perl AOT

A Perl program is turned into Ruby by ppism and into native code by spinel
before the build, and compiled into the app. Perl AOT on the screen runs that
Perl both through the interpreter (mruby-ppism turns it into Ruby on the
same VM) and as the AOT build, and shows the two outputs and times. When the
outputs agree it prints `parity: OK`.

```
== ppism (interpreter, lrama) ==
2178309
time: 1.351s
== ppism + spinel (AOT, native) ==
2178309
time: 0.173s
parity: OK
speedup: 7.8x
```

(numbers from `rake smoke:ppism_aot` on the Mac host)

- The only source is `aot-kernel/fib.pl`. mruby_pl's `tools/aot.rb kernel`
  writes `build/aot/ppism/repl/fib_pl.rb` (module `FibPl`; no `.rbs`), and
  spinel-mrbgem makes that into `picoruby-fib_pl/` (a gitignored build product).
  `rake ios:repl:lib` (and `device:lib`, `mac:lib`) makes it first.
- The gem exports two methods: `FibPl.run` runs the whole Perl program and
  returns what it printed as a String, and `FibPl.source` returns the Perl. The
  interpreter is given `FibPl.source`, so both sides always run the same Perl.
- The editor shows that Perl read-only: editing it could not change the
  native build.
- Only Perl compiled in at build time is AOT, and only what spinel accepts.
- `Sources/AotSource.swift` builds the Ruby the REPL sends (the same as
  `rakelib/aot_source.rb`; tested by `ruby rakelib/test_aot_source.rb`).
- Check it without a Simulator with `rake smoke:ppism_aot`, and on the
  Simulator with `rake ios:repl:observe_aot` (launches with `--aot` and waits
  for `parity: OK`). The `--aot` launch argument starts in Perl AOT.
- It uses mruby_pl's `Ppism.capture` and `tools/aot.rb kernel`, so `PPISM_DIR`
  must point at a mruby_pl that has them.

## Ruby → Perl

The app also links mruby_pl's `mruby-prism-ast` and `mruby-ppism-r2p`.
The Ruby→Perl screen turns the editor's Ruby into Perl on the device and shows
that Perl beside what the Ruby itself prints — the same conversion as on the
host's CRuby, giving the same Perl. The output's last line is the round trip:
the Perl, turned back into Ruby by ppism and run, must print what the Ruby
printed, and then reads `round trip (Perl -> ppism -> Ruby): OK` (the device has
no perl, so this is how the Perl is checked there). The `--r2p` launch argument starts there.
The Ruby screen can call it too.

```ruby
puts Ppism::RubyToPerl.convert("[1, 2, 3].each { |x| puts x * 2 }")
PrismAST.parse("1 + 2").value.statements.body[0].name   # => :+ (prism's tree)
```

- `PrismAST.parse` returns the tree of the prism that PicoRuby's compiler uses,
  in the same classes as CRuby's prism gem, under `PrismAST` instead of `Prism`
  (PicoRuby's own picoruby-prism keeps that name).
- Check it without a Simulator with `rake smoke:r2p`: it runs mruby_pl's
  `test/r2p/fixtures/*.rb` through `Ppism::RubyToPerl.demo` and repl_eval, and
  compares the Perl and the output with CRuby's. On the Simulator,
  `rake ios:repl:observe_r2p`.
  It also prints what a tree costs under estalloc, as on iOS (about 15 KB for
  431 bytes of Ruby).
- Both gems come from next to `PPISM_DIR` (the mruby_pl checkout).

## What Ruby is available

This example is built by `build_config/r2p2-picoruby-ios-repl-{sim,device}.rb`
with the full-REPL gem set, so the complete `core` and `stdlib` surface is
present — the widest of any example in this repository.

Gemboxes: `mruby-posix` + `core` + `stdlib` + `shell`. Networking is not in
there — for HTTP and TLS from Ruby, see the
[networking example](../networking/README.md), which links the socket and
mbedTLS stack on top of this same gem set.
