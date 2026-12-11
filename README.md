# R2P2-darwin

[![CI](https://github.com/bash0C7/R2P2-darwin/actions/workflows/ci.yml/badge.svg)](https://github.com/bash0C7/R2P2-darwin/actions/workflows/ci.yml)

日本語版: [README_jp.md](README_jp.md)

Build and run [PicoRuby](https://github.com/picoruby/picoruby) on Apple
platforms: the macOS host, iOS (Simulator and signed physical device), and
watchOS. This is the Apple member of the [R2P2 harness
family](#the-r2p2-family), alongside R2P2-ESP32 on the ESP-IDF side.

The repository cross-builds picoruby into a static library, links it
into SwiftUI apps through a thin C bridge, and ships example apps whose entire
behaviour lives in a Ruby file. PicoRuby bakes the prism compiler into the VM,
so those apps compile and run Ruby source at runtime, on the device.

## Quick start

The shortest path to PicoRuby running on an Apple platform: the `repl` example
on the iOS Simulator. No Apple Developer account and no signing needed.

1. Install the full Xcode.app (App Store — the Command Line Tools alone are not
   enough) and point the toolchain at it:

   ```sh
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -license accept
   ```

2. Install the project generator:

   ```sh
   brew install xcodegen
   ```

3. Clone and verify the prerequisites:

   ```sh
   git clone https://github.com/bash0C7/R2P2-darwin.git
   cd R2P2-darwin
   rake check
   ```

4. Build and launch:

   ```sh
   rake ios
   ```

`rake ios` fetches picoruby into `vendor/picoruby`, cross-builds `libmruby.a`
for the Simulator SDK, generates the Xcode project, builds the app, and
launches it. Type `puts "hello #{1 + 2}"` into the app and tap Run: it prints
`hello 3`, compiled and executed by PicoRuby inside the app.

The first run also fetches the pinned commits of spinel and spinel-mrbgem (a shallow
fetch) into `build/aot` and builds spinel; they compile the repl example's
[native kernel](#compiling-a-hot-method-ahead-of-time).
The first run clones picoruby with submodules (~1.2 GB; build output brings the
working tree to roughly 3 GB). Any ambient Ruby >= 2.7 (rbenv / asdf / system)
drives the Rakefile; `.ruby-version` pins 4.0.5 for version managers.

## What this repository is

### The R2P2 family

R2P2 — Ruby Rapid Portable Platform — is PicoRuby's shell: an interactive Ruby
environment that runs on the target itself. It lives in picoruby as the
`picoruby-r2p2` picogem. Carrying it, and the VM underneath it, onto one
platform family's build system is the job of a separate *harness* repository:

| Harness | Platform family | How it obtains picoruby |
|---|---|---|
| `rake r2p2:*` inside [picoruby/picoruby](https://github.com/picoruby/picoruby) | Raspberry Pi Pico (RP2040 / RP2350) | it *is* the picoruby tree |
| [R2P2-ESP32](https://github.com/picoruby/R2P2-ESP32) | ESP32 family, through ESP-IDF | git submodule at `components/picoruby-esp32/picoruby`, pinned to an upstream commit |
| **R2P2-darwin** (this repository) | macOS host, iOS, watchOS, through Xcode | `rake setup` clones `PICORUBY_REF` into a gitignored `vendor/picoruby` |

The dependency mechanism differs on purpose. R2P2-ESP32 pins upstream as a
submodule. R2P2-darwin fetches a configurable ref of upstream picoruby into a
gitignored checkout instead, which makes `PICORUBY_REPO` and `PICORUBY_REF`
first-class knobs here — see [Vendor source](#vendor-source).

What comes out differs too. A Pico or ESP32 build produces one firmware image,
and R2P2 is essentially the whole of it. Apple platforms have no such slot: an
app is a signed bundle assembled by Xcode. So this repository's primary product
is `libmruby.a` — the VM as a static library to link into a SwiftUI app through
a C bridge — and it ships example apps rather than a single firmware. The R2P2
shell itself does appear on the macOS host, where picoruby runs natively:
`rake macos:build` builds the `picoruby-bin-r2p2` executable and `rake macos:run`
drops you into that shell.

### Ports, and where the Apple glue lives

Each picoruby mrbgem keeps its architecture-specific code under
`mrbgems/<gem>/ports/<arch>/` — `rp2040`, `posix`, `esp32` — behind an
interface (`include/*.h`) that is identical across every port. A harness selects
ports; it does not fork the core.

R2P2-darwin holds the MRuby build configs that select the Apple-appropriate
ports, the C bridge between Swift and the VM, the example apps, and the Apple
ports themselves as mruby HAL provider gems under `mrbgems/`. The fetched
picoruby tree stays pristine and is never committed to.

mruby replaces a gem's selected port with a gem named `hal-<short>-<name>`,
where `<short>` is the last `-` segment of the target gem's name. A build config
loads each provider it needs with
`conf.gem gemdir: File.expand_path("../mrbgems/<gem>", __dir__)`.

| Provider gem | Replaces the port of | Used by | What it does |
|---|---|---|---|
| `hal-machine-darwin` | `picoruby-machine` | iOS, watchOS, and the host build behind `rake smoke` | compiles upstream's `ports/posix/machine.c` with its `gethostuuid()` call renamed (the call is unavailable on iOS and watchOS, so `Machine.unique_id` returns nil there); ships its own `hal.c` without `picorb_hal_init`, because `bridge/task_hal_ios.c` owns the mruby task HAL |
| `hal-socket-darwin` | `picoruby-socket` | iOS networking and the macOS host build | compiles upstream's `ports/posix` socket sources with `connect()` and `accept()` wrapped to set `SO_NOSIGPIPE` (Darwin has no `MSG_NOSIGNAL`, so a send to a closed peer would otherwise kill the process); on iOS its own `tls/ssl_socket.c` replaces upstream's and does TLS with mbedTLS, because iOS has no OpenSSL, and the macOS host keeps upstream's OpenSSL one |
| `hal-console-darwin` | `picoruby-io-console` | iOS and watchOS | no-TTY functions: `raw?` is false, `echo?` is true, and the mode setters do nothing, because an app's stdin is not a terminal |
| `hal-ble-darwin` | `picoruby-ble` | BLE configs on iOS and macOS | the CoreBluetooth port; its Swift package is `mrbgems/hal-ble-darwin/ext` |
| `hal-cyw43-darwin` | `picoruby-cyw43` | BLE configs on iOS and macOS | no-op CYW43 functions, so `CYW43.init` succeeds: `picoruby-ble` depends on `picoruby-cyw43` on every build except ESP32, and Apple platforms have no CYW43 chip |

Every other gem uses upstream's `ports/posix` unchanged (rng, mbedtls, random,
env, ...).

### Darwin is a POSIX platform

iPhone, Apple Watch, and Mac all run Darwin (XNU plus BSD libc), so every build
config in this repository defines **both** `PICORB_PLATFORM_POSIX` and
`PICORB_PLATFORM_DARWIN`. The iOS and watchOS configs, and the host build behind `rake smoke`, set `conf.ports :darwin, :posix`.

- `PICORB_PLATFORM_POSIX` tells picoruby it has libc, threads, file
  descriptors, and signals. Dropping it to shrink the VM would force the MCU
  port contract (hardware clock, GPIO sleep, littlefs, watchdog) onto a system
  that has none of those problems.
- `conf.ports :darwin, :posix` picks a gem's `ports/darwin/` when it has one and
  falls back to `ports/posix/` otherwise, resolved per gem at build time.
  Upstream gems have no `ports/darwin/` and get `ports/posix/`; the example gems
  in this repository (`picoruby-iphone-torch`, `picoruby-iphone-motion`,
  `picoruby-iphone-synth`) select their own `ports/darwin/`.

One consequence shows up in the Ruby you can write. Because
`PICORB_PLATFORM_POSIX` is set, `picoruby-mruby` brings in `mruby-io` and
`mruby-task`, so `puts`, `print`, and `sleep_ms` are available even in the
smallest gem set below.

### One vendored checkout, one build directory

A single `vendor/picoruby` checkout feeds every platform, and all build output
goes to `./build` (`MRUBY_BUILD_DIR`), so the fetched source is never mutated.

```sh
rake setup     # clone PICORUBY_REF into vendor/picoruby (each :lib task depends on this)
rake refresh   # re-fetch PICORUBY_REF into the existing checkout
rake clean     # remove build/ and every example's staged Vendor/
rake clobber   # clean + remove vendor/picoruby
```

| Variable | Default | Controls |
|---|---|---|
| `PICORUBY_REPO` | `https://github.com/picoruby/picoruby.git` | picoruby source repository |
| `PICORUBY_REF` | `master` | ref to fetch — see [Vendor source](#vendor-source) |
| `IOS_MIN` | `17.0` | iOS version-min for the cross-built `libmruby.a` (the example apps themselves target iOS 26 for Liquid Glass) |
| `SIM_NAME` | `iPhone 16e` | Simulator model `ios:*:run` boots (falls back to the first available iPhone) |
| `DEVICE_NAME` | unset | substring of the device name (as `xcrun devicectl list devices` prints it) pinning which paired device the `device:` tasks target; needed when several of the same platform are reachable |
| `WATCHOS_MIN` | `11.0` | watchOS deployment target minimum |
| `MRUBY_CONFIG` | `build_config/r2p2-picoruby-darwin.rb` | build config for the `macos:` host tasks |

## Examples

Every iOS and watchOS example is a SwiftUI app whose behaviour lives in
`app.rb`, shipped as a plain-text resource and compiled at launch by the prism
compiler inside the app. Each has its own README.

| Example | rake namespace | What it demonstrates |
|---|---|---|
| [ios/repl](examples/ios/repl/README.md) | `ios:repl` (also plain `ios`) | evaluate Ruby typed into the app at runtime |
| [ios/networking](examples/ios/networking/README.md) | `ios:net` | `Net::HTTP` over picoruby-socket with `hal-socket-darwin` — TLS through mbedTLS, no `URLSession`, no OpenSSL |
| [ios/virtual-peripheral](examples/ios/virtual-peripheral/README.md) | `ios:vperiph` | a BLE GATT peripheral written in Ruby, over CoreBluetooth |
| [ios/iphone-torch](examples/ios/iphone-torch/README.md) | `ios:torch` | the iPhone "Lチカ": the flashlight blinked from a Ruby loop |
| [ios/tilt-synth](examples/ios/tilt-synth/README.md) | `ios:tiltsynth` | Device Motion to FM synthesis, with the musical mapping in Ruby |
| [watchos/led-toggle](examples/watchos/led-toggle/README.md) | `watchos:led` | a Ruby state machine on the Apple Watch (`arm64_32`) |
| [macos/ls](examples/macos/ls/README.md) | — | a demo script for `rake macos:single` |
| [macos/ble-subscribe](examples/macos/ble-subscribe/README.md) | — | a BLE central on the Mac that subscribes to a peripheral's notifications |

Each namespace exposes the same four steps plus an `all` that chains them, and
a `device:` sub-namespace that does the same against connected hardware:

```sh
rake ios:torch:lib            # cross-build libmruby.a, stage it under the example's Vendor/
rake ios:torch:gen            # generate the .xcodeproj from project.yml
rake ios:torch:build          # build for the Simulator
rake ios:torch:run            # boot a Simulator, install, launch
rake ios:torch:all            # all four, in order

rake ios:torch:device:all     # the same pipeline against a connected, signed iPhone
rake ios:torch:device:check   # link for a generic device without signing (no hardware needed)

rake ios:torch:verify         # the example's test_*.rb, device link check, Simulator build and observe, in one parallel run
```

`rake -T` lists every task with its description.

## Building an app from another repository

An app can live outside this repository and use R2P2-darwin only as the
platform: the bridge, the vendored picoruby, and the build helpers. The
`ios:app:*` and `watchos:app:*` namespaces build such an app. The calling
repository's Rakefile sets the environment and invokes them here.

```sh
rake ios:app:{lib,gen,build,run,all,observe,verify}
rake ios:app:device:{lib,build,check,run,all}
rake watchos:app:{lib,gen,build,run,all,verify}
rake watchos:app:device:{lib,build,check,run,all}
```

| Variable | Meaning |
|---|---|
| `APP_DIR` | absolute path of the app: `project.yml`, `app.rb`, `Sources/` |
| `APP_NAME` | short name; libmruby builds land in `build/{ios,watchos}-<name>-{sim,device}`, derived data in `build/{ios,watchos}-<name>-app{,-device}` |
| `APP_SCHEME` | Xcode scheme and target; the project is `$APP_DIR/<scheme>.xcodeproj` |
| `APP_BUNDLE` | bundle id |
| `MRUBY_CONFIG` | absolute path of the build config for the Simulator `lib` |
| `MRUBY_CONFIG_DEVICE` | absolute path of the build config for `device:lib` |
| `APP_GOLDEN` | `ios:app:observe` only: the substring an OK launch prints |
| `APP_LAUNCH_ARGS` | `ios:app:observe` and `device:run` only: arguments passed to the launched process (shell-split) |
| `APP_CONSOLE` | `device:run` only: `1` adds `--terminate-existing` to the console launch, so a running copy is replaced and the task returns when the process exits |

A task aborts naming the first variable it needs that is unset. `lib` and
`device:lib` stage `libmruby.a` and the picoruby headers under
`$APP_DIR/Vendor`; `watchos:app:device:lib` re-archives the device build as
`arm64_32`. `gen` runs `xcodegen` with `R2P2_DARWIN` set to this repository's
root, so the app's `project.yml` refers to this tree as
`${R2P2_DARWIN}/bridge`, `${R2P2_DARWIN}/vendor/picoruby/...` and
`${R2P2_DARWIN}/build/ios-<name>-sim/include`.

The app's `app.rb` assigns its dispatcher to the constant `App`; `vm_call`
sends each method to it.

`ios:app:verify` and `watchos:app:verify` check the app in one parallel run:
`$APP_DIR`'s `test_*.rb` and, in order, `gen`, `device:lib`, `device:check`,
`lib` and `build`. `ios:app:verify` adds `ios:app:observe` when `APP_GOLDEN` is
set.

## Running on a device

Device tasks build with automatic signing. Before the first device build:

1. Find your Team ID in Xcode → Settings → Accounts. A free Apple ID works — it
   gives you a Personal Team.
2. In that example's `project.yml`, replace `DEVELOPMENT_TEAM: YOUR_TEAM_ID`
   with your Team ID. If the bundle id collides inside your team, change
   `bundleIdPrefix` too.
3. On the device, trust the certificate once per bundle id: Settings → General
   → VPN & Device Management → your Apple ID → Trust.

Two limits come with a free Personal Team: at most three apps installed at a
time (install error 3002 means you are at the limit — remove one with
`xcrun devicectl device uninstall app --device <UDID> <bundle-id>`), and
provisioning that expires after seven days. The device must also be unlocked
when `device:run` launches the app.

The `device:` tasks choose the device themselves from
`xcrun devicectl list devices`. Simulator rows (`Reality` column `simulated`)
are ignored; a row without that column counts as a physical device. Of the
physical devices of the platform, those whose State is `connected` or
`available (paired)` are reachable and `connected` is preferred; `unavailable`
ones are skipped. The install and launch go to the device's UDID exactly as
devicectl prints it (`00008140-001D39113668401C` or the older 8-4-4-4-12 form).
`device:build` signs for the specific device when `xcodebuild -showdestinations`
lists it (with `-allowProvisioningDeviceRegistration`), and otherwise for
`generic/platform=<iOS|watchOS>`: the signed build does not need the device, which
matters for an Apple Watch that drops to `unavailable` when its screen goes dark.

`device:check` needs no hardware at all: it links the app for a generic device
with signing disabled, which surfaces device-SDK-only breakage — an API the
device SDK marks unavailable, or a port symbol missing from the device
archive — without a signing session.

## macOS host

On macOS, picoruby runs natively rather than as an embedded VM, so the host
tasks produce binaries instead of apps. The default config
(`r2p2-picoruby-darwin.rb`) builds into `./build/host`; every other config
builds into `./build/<config basename>/host`.

```sh
rake macos:check                                # Xcode CLT, brew openssl@3, Swift
rake macos:build                                # ./build/host/bin/{r2p2,picoruby} for the default config
rake macos:test                                 # macos:build, then check a send to a closed TCP peer
rake macos:run                                  # the r2p2 shell
rake macos:run APP=path/to.rb                   # run one Ruby file
rake macos:single APP=examples/macos/ls/ls.rb   # a standalone binary with the script embedded
```

The Command Line Tools are enough here; Homebrew's `openssl@3` is needed only
because the host build pulls in the networking gembox. `MRUBY_CONFIG` selects
the build config: `r2p2-picoruby-darwin.rb` is the host base,
`r2p2-picoruby-darwin-ble.rb` adds picoruby-ble, hal-ble-darwin,
hal-cyw43-darwin, and picoruby-picotest, and
`r2p2-picoruby-darwin-single.rb` backs `macos:single`, whose binary lands in
`./build/r2p2-picoruby-darwin-single/host/bin/<name>`. The BLE config builds
into `./build/r2p2-picoruby-darwin-ble/host`.

A binary built with the BLE config cannot be run by executing
`./build/r2p2-picoruby-darwin-ble/host/bin/picoruby` directly. macOS TCC
aborts (`SIGABRT`) any CoreBluetooth call from a process that LaunchServices
did not start out of an app bundle declaring `NSBluetoothAlwaysUsageDescription`
— signing and prior authorization make no difference. This repository produces the binary; wrapping
it in such a bundle and launching it with `open -a` belongs to the consumer.
[stackchan-picoruby's `pc/stackchan-pico`](https://github.com/bash0C7/stackchan-picoruby/tree/main/pc/stackchan-pico)
is a worked example.

## Verifying the build

The checks, from cheapest to most involved.

**`rake smoke`** builds picoruby for the host with
`build_config/r2p2-picoruby-host.rb` into `build/r2p2-picoruby-host/host` — the
same core gem set and the same port chain every iOS config starts from — links
`bridge/smoke_test.c` against it, and runs it. This is the fast gate on the
bridge and on `hal-machine-darwin`.

**`rake regress:unit`** is what CI runs on every push and pull request. It runs
in parallel: every `examples/**/test_*.rb` and `rakelib/test_*.rb` with CRuby;
`swift test --parallel` for each `mrbgems/*/ext` that has `Tests/`
(`hal-ble-darwin`); the bridge smoke test; `smoke:ppism`, `smoke:r2p` and
`smoke:ppism_probes` (the REPL's Perl and Ruby -> Perl on the host twin of its
build, against `perl` and CRuby; the probes compare stdout and stderr together,
as the REPL shows them); `macos:test`; and a `macos:build` of
the BLE config followed by every `mrbgems/*/test/*_contract_test.rb` run on
that binary.

**`rake ios:<name>:device:check`** links the device app unsigned, catching
anything the device SDK forbids that the Simulator and host builds allow.

**`rake ios:<name>:observe`** and **`rake watchos:led:observe`** are the
behaviour gate. Each boots the chosen Simulator itself, launches the built app
on it `OBSERVE_N` times (default 5), and classifies each run. The task fails
unless every run is OK:

- *OK* — the example's expected line appears in the captured output and no new
  crash report landed. The expected line is declared per example in the Rakefile's `IOS_EXAMPLES` table
  (`parity: ALL OK` for repl, `torch: blinking every 0.5s`, which torch's `app.rb` prints, and so on);
  `watchos:led:observe` expects `[WatchLEDToggle] VM opened` on a watchOS
  Simulator. torch's observe launches the app with `--autorun`, which makes
  the app run `app.rb` at launch.
- *CRASH* — a new `.ips` report for the app's process, or a known crash
  signature in the output.
- *RUBY_ERROR* — the console shows a Ruby backtrace or `vm_open returned NULL`.

If the runs disagree, the task aborts as NON-DETERMINISTIC: something outside
the build is influencing the result. Raw logs land under `build/observe/`, and
the first OK run is kept as a golden file for later runs to diff against.

The Simulator is pinned by UDID (`SIM_UDID`, defaulted in the Rakefile to the iPhone 16e) so its
container state stays a controlled variable across runs — do not erase or
recreate it. When that UDID is absent, the first available iPhone Simulator is
used and a warning is printed.

**`rake determinism:ios:repl`** attacks the same question from the build side:
it clean-builds `ios-repl`'s `libmruby.a` twice and compares hashes of the
archive's extracted members, ignoring the `ar` header timestamps that change on
every build regardless of code. Equal hashes mean the same inputs really did
produce the same objects.

**`rake <example>:verify`** checks one example in one parallel run: its
`test_*.rb`, the device link check, the Simulator build and observe. It exists
for each example namespace (`ios:repl`, `ios:vperiph`, `ios:torch`,
`ios:tiltsynth`, `ios:net`, `watchos:led`).

**`rake regress`** is the whole sweep in one parallel run of separate
processes: the `regress:unit` steps and, for every example, the steps `gen`,
`device:lib`, `device:check`, `lib`, `build` and `observe` in that order
(`observe` only where the example defines an observe task). mruby builds run
one at a time, at most two `xcodebuild` steps run at a time, watchOS observes
run one at a time, and everything else runs concurrently. iPhone observes run
concurrently on `SIM_SLOTS` Simulators, by default the smaller of half the CPU
cores and the memory divided by 4 GiB, capped at the number of iPhone observes.
Beyond the first, each is created as `r2p2-observe-<n>` with the pinned
Simulator's device type and runtime, booted, and deleted when the run ends. On
Ctrl-C or TERM the run stops the running steps, marks the rest `SKIP`, and
deletes them too; `rake regress:clean_sims` deletes any a killed run left
behind. A step prints `PASS`, `FAIL` or `SKIP` with
its duration. `lib` starts once `device:check` has finished, passed or not;
any other failed step makes the later steps of that example `SKIP`. Per-step
logs are `build/regress/<step>.log`. The
run ends with `N/M passed in Xs` and fails if any step failed or was skipped.
`rake regress:device` runs `gen`, `device:lib` and `device:check` for every
example, and `rake regress:sim` runs `gen`, `lib`, `build` and `observe`.
`EXAMPLE=ios:torch rake regress:one` runs all steps of a single example.
`.github/workflows/regression.yml` fans that same task out over all of them,
weekly and on demand; it builds its matrix from `rake regress:examples`, so
adding an example to the Rakefile adds it to CI with no workflow edit.

## How the pieces fit

```
examples/ios/<name>/Sources/*.swift          SwiftUI
        │  bridging header
        ▼
bridge/picoruby_bridge.c                     C bridge
        │
        ▼
Vendor/lib/libmruby.a                        prism compiler + mruby VM,
                                             cross-built from vendor/picoruby by
                                             build_config/r2p2-picoruby-<target>.rb
```

The bridge exposes two shapes, and an example uses one or the other:

- `repl_eval(src)` opens a fresh VM, compiles and runs `src`, and returns the
  captured stdout and stderr — compile diagnostics and uncaught-exception
  backtraces included — as a malloc'd string the caller frees. The `repl`
  example uses this: one clean VM per evaluation.
- `vm_open` / `vm_call` / `vm_close` own a persistent VM. `vm_open` compiles and
  runs the bundled `app.rb`, which assigns the Ruby constant `App`; `vm_call`
  invokes a method on it and returns what that method printed. Every other
  example uses this. Each `vm_call` is dispatched inside an mruby task, so Ruby
  code may block on the VM's own event queue. A single owner thread touches the
  VM for its whole lifetime.
- `vm_call` returns as soon as its own task is done. A task that Ruby started
  with `Task.new` keeps living after the call. `vm_pump` runs such tasks between
  calls for up to 8 ms, letting the scheduler clock advance while they wait, and
  returns 1 while any task is still alive, 0 when none is. An app that starts
  tasks calls `vm_pump` on the VM's owner thread every few milliseconds.

`bridge/task_hal_ios.c` supplies the mruby task-scheduler HAL for iOS and
watchOS, which have no usable SIGALRM timer — it polls instead. That is what
makes `sleep_ms` in Ruby block for a real interval on the device.

Gems link statically: every mrbgem named by the build config is compiled into
`libmruby.a` and nothing is fetched at runtime. A `picoruby-*` gem's C half is
registered when the VM opens, but its Ruby half is a picogem loaded on
`require`, which is why `app.rb` in the BLE examples starts with `require "ble"`
before subclassing `BLE`. To make a class available to an example, add its gem
to that example's build config.

### Two gem-set shapes

**Full REPL** — `mruby-posix` + `core` + `stdlib` + `shell` gemboxes. The whole
Ruby surface, at the cost of a larger link. Used by `repl` and `networking`
(the socket, mbedtls, and rng gems all assume a POSIX-shaped build).

**Reduced** — `conf.picoruby` + `mruby-compiler` + `picoruby-machine`, no
gembox. Core Ruby with `puts` and `print`, but no `stdlib`: `defined?`,
`String#ord`, and `String#%` are absent. Used by `virtual-peripheral`,
`iphone-torch`, `tilt-synth`, and the watchOS example.

Each example has its own build config, so an example that needs more than the
reduced set adds gems there rather than to anything shared. That is why
`virtual-peripheral` can use `Array#pack` while `iphone-torch`
cannot. When you bundle new Ruby into an example, try it against `rake smoke`'s
host build before relying on it on a device.

### Compiling a hot method ahead of time

Everything above runs interpreted: prism compiles `app.rb` at launch and the VM
executes it. A method that is hot enough to be worth it can instead be compiled
to native code before the build, with matz's spinel AOT compiler, wrapped into a
PicoRuby mrbgem by [spinel-mrbgem](https://github.com/bash0C7/spinel-mrbgem) and linked in
like any other gem.

A kernel is a module of `def self.` methods, each typed by an inline `#:` RBS
comment above the `def`; there is no `.rbs` sidecar. The interpreted original
stays in the tree as the A/B baseline, and the native method is called as
`Module.method` (`BenchTick.tick` in the repl example). On the full-mruby VM the
generated gem is registered when the VM opens, so there is no `require` to add.

The [repl example](examples/ios/repl/README.md#aot-native-kernel) carries a
worked benchmark kernel under `aot-kernel/`. On a physical iPhone 16e the native
version reaches roughly 50× the interpreter once each call does enough work to
amortize the cost of crossing the boundary.

The generated gem is not in the tree. It is regenerated from its Ruby source
before the build, the same way `vendor/picoruby` is fetched rather than
vendored. `rake aot:regen` passes every `def self.` method of the kernel file's
top-level modules to spinel-mrbgem's `spinel-mrbgem.rb`. The generated gem holds the
kernel and a copy of spinel-mrbgem, and runs spinel again when libmruby is built, with
that build's C compiler, so the libmruby build needs spinel too: `rakelib/aot.rake`
sets `SPINEL` to `build/aot/spinel/bin/spinel` unless the environment names
another. Each gem carries its own sealed copy of spinel's runtime, so one build
can link several of them. The step-by-step procedure for applying this to a
method of your own lives in the `aot-embed` skill (`.claude/skills/aot-embed/`).

The exact spinel/spinel-mrbgem commit pair every AOT kernel is verified against is
pinned in `.github/aot-pins.yml` and enforced by `rake aot:refresh` (also what
CI runs). Advancing that pin, and diagnosing a pin that stopped working, is the
`aot-pin-refresh` skill (`.claude/skills/aot-pin-refresh/`).

## Vendor source

The default source is the `master` branch of
[picoruby/picoruby](https://github.com/picoruby/picoruby). `PICORUBY_REPO` and
`PICORUBY_REF` point the whole vendored tree at any other repository, branch,
tag, or commit; nothing here is pinned to a single ref.

## Layout

```
R2P2-darwin/
  Rakefile               check / setup / refresh / smoke / regress:* /
                         ios:<example>:* / watchos:<example>:* /
                         ios:app:* / watchos:app:* / determinism:* /
                         clean / clobber
  rakelib/macos.rake     macos:check / macos:build / macos:test / macos:run / macos:single
  build_config/
    r2p2-picoruby-ios-<example>-{sim,device}.rb     per-example iOS cross-builds
    r2p2-picoruby-watchos-<example>-{sim,device}.rb watchOS cross-builds
    recompile_arm64_32.rb                           arm64_32 re-archive for the watch
    r2p2-picoruby-darwin{,-ble,-single}.rb          macOS host builds
    r2p2-picoruby-host.rb                           host build behind `rake smoke`
    r2p2-picoruby-ios-{rng,mbedtls,io-console}-sim.rb
                                                    single-gem probes (no rake task; see below)
  mrbgems/               hal-{machine,socket,ble,cyw43}-darwin: Apple ports of picoruby gems
  bridge/                picoruby_bridge.{c,h}, task_hal_ios.c, smoke_test.c
  examples/
    ios/<name>/          SwiftUI app + app.rb (+ example-local gems where used)
    watchos/<name>/      SwiftUI app + app.rb, watch-only
    macos/ls/            demo script for rake macos:single
    macos/ble-subscribe/ a BLE central that subscribes to a peripheral
  vendor/picoruby/       fetched by rake setup (gitignored)
  build/                 all build output, MRUBY_BUILD_DIR (gitignored)
```

The three single-gem probe configs each cross-build the bare VM plus exactly one
gem, to check that gem's port compiles and links for the iOS SDK in
isolation. They back no rake task; drive the vendored tree directly, the same
way every `:lib` task does:

```sh
cd vendor/picoruby
MRUBY_BUILD_DIR=../../build \
MRUBY_CONFIG=$(cd ../.. && pwd)/build_config/r2p2-picoruby-ios-rng-sim.rb \
  rake
```

## Verified environment

| | Verified with |
|---|---|
| macOS | 27.2 |
| Xcode | 27.2 (27B52) |
| Ruby | 4.0.5 |

Device builds have been exercised against a physical iPhone (`arm64`) and an
Apple Watch (`arm64_32`) signed with a free Apple ID Personal Team.

## License

[MIT](LICENSE)
