---
name: aot-embed
description: "Use when adding spinel/spinel-mrbgem AOT native acceleration to a hot Ruby/PicoRuby method in an R2P2-darwin Apple example (iOS/macOS/watchOS, e.g. the repl PicoRubyRunner), and want the interpreted version kept in-tree for A/B benchmarking on the Simulator or a real device."
---

# aot-embed: run a Ruby kernel as native AOT inside an R2P2-darwin app

Compile one hot Ruby method to native with spinel→spinel-mrbgem, embed it as an mrbgem in an
R2P2-darwin Apple example, and keep the interpreted original in-tree as the A/B baseline.
The kernel has one source of truth (a plain-Ruby file holding a module of `def self.`
methods); the interpreted baseline in the app runs the same body, and the native method
is called as `Module.method`.

## When this pays off

AOT wins only for the right shape — confirm the target method is:

- **compute-bound**, not I/O-bound. If the loop waits on sensors/serial/GC, native math changes nothing.
- **amortizable per call**. Each native call pays a fixed boundary cost (VM dispatch + arg
  check + spinel's `setjmp`). A method that loops many times *inside one call* amortizes it;
  a scalar called once per iteration hides the speedup under it. Measured on iPhone 16e:
  ~1.1× at 1 iter/call → 50× at 4096 iters/call.
- **flat scalars in / scalar out, no allocation**. Types across the boundary: `Integer`,
  `Float`, `String`, `Symbol`, bool, nil, void. No `Array`/`Hash`/objects.

Apple platforms are 64-bit with `MRB_INT64`, so — unlike a 32-bit MCU — you do **not** pack
wide results across the boundary; `intptr_t` is 64-bit here.

If the method fails these, say so and stop — AOT won't help it.

## Prerequisites

spinel and spinel-mrbgem are external tools, discovered like `cc` — never vendored into this repo.

- spinel binary: via `SPINEL` in the environment (`rake aot:setup` builds one at
  `build/aot/spinel/bin/spinel`, and `rakelib/aot.rake` uses that unless the environment
  names another).
- a spinel-mrbgem checkout: run its `spinel-mrbgem.rb`.
- the generated gem runs spinel again when libmruby is built, with that build's C
  compiler, so the libmruby build (`rake ios:<example>:lib`) needs `SPINEL` too.

## Steps

`<example>` is an iOS example dir (proven on `repl`); `<name>` names the gem and the
kernel file; `<Module>` is the kernel's module and `<method>` its method. The Ruby method
keeps its own `def self.<method>` name.

### 1. Extract the kernel to a standalone source

`examples/ios/<example>/aot-kernel/<name>.rb` — a module of public `def self.` methods,
each typed by an inline `#:` RBS comment above the `def` (there is no `.rbs` sidecar).
The same body is the interpreted baseline; do not fork it.

```ruby
# <name>.rb — single source of truth
module <Module>
  #: (Integer, Integer) -> Integer
  def self.<method>(seed, n)
    # integer/float work, bounded loop, no allocation
  end
end
```

### 2. Generate the mrbgem (a reproducible build product, not committed)

Run from the kernel dir; spinel/spinel-mrbgem are external tools discovered like `cc`. Give
each method to export as a `Module.method` argument after the kernel file:

```sh
cd examples/ios/<example>/aot-kernel
SPINEL=/path/to/spinel/bin/spinel \
  ruby /path/to/spinel-mrbgem/spinel-mrbgem.rb <name>.rb <Module>.<method> -o <name> -d ..
#   -> examples/ios/<example>/picoruby-<name>/   (an mrbgem)
```

`rake aot:regen` does this for every kernel file, passing every `def self.` of the file's
top-level modules as the entries.

Gitignore the generated `picoruby-<name>/`: it is deterministic for a given
spinel/spinel-mrbgem version, so regenerate it rather than committing it — mirroring how
`vendor/picoruby` is fetched, not vendored. The gem holds the kernel and a copy of
spinel-mrbgem, and carries its own sealed copy of spinel's runtime, so one build can link
several spinel-mrbgem gems. Never hand-edit the generated C /
mrbgem.rake — to change the kernel, edit `<name>.rb` and re-run spinel-mrbgem. The
generated `binding.c` is dual-VM (`#if defined(PICORB_VM_MRUBYC)`);
R2P2-darwin builds the **full-mruby** branch, whose `mrb_picoruby_<name>_gem_init` registers
the module at `mrb_open`. So **no `require` is needed** in the app
(unlike mruby/c firmware, where the gem is activated by `require`).

### 3. Wire the gem into the build_config

Add one line to **both** `build_config/r2p2-picoruby-ios-<example>-{sim,device}.rb`, right
after `conf.gem core: "mruby-compiler"`:

```ruby
conf.gem File.expand_path("../examples/ios/<example>/picoruby-<name>", __dir__)
```

### 4. Seed the A/B comparison

In the example's seed, define the interpreted baseline as a top-level method under a
distinct name (`<name>_rb`) with the same body, assert parity against the native
`<Module>.<method>` (the call site is the module method), then time both. Drive with a
batch size `n` and hold the total work fixed, so the interpreter stays a flat reference line
and the AOT speedup shows the boundary cost amortizing as `n` grows:

```ruby
raise "mismatch" unless <name>_rb(SEED, n) == <Module>.<method>(SEED, n)
# for each n in a small→large sweep, time k.times { ... } with k*n held constant
```

### 5. Build so the gem reaches the app

```sh
rm -rf build/ios-<example>-sim          # picoruby's per-object rule keys on the .c mtime,
rake ios:<example>:lib ios:<example>:gen ios:<example>:build   # so a stale .o silently wins
```

`:lib` cross-builds `libmruby.a` through the build_config and stages it under
`examples/ios/<example>/Vendor/lib`. Verify the gem is actually in the archive before
trusting behavior:

```sh
nm examples/ios/<example>/Vendor/lib/libmruby.a | grep -c "_<name>"   # expect >= 1
```

### 6. Measure — Simulator, then device

- **Simulator**: `rake ios:<example>:observe` launches the app N times and captures each
  run's output under `build/observe/<example>_run*.txt` — read the A/B table there. The
  observe OK/CRASH classifier keys on the stock example's golden string, so a custom bench
  seed reads as `unknown`; that is not a crash (confirm no new `.ips` landed).
- **Device**: set `DEVELOPMENT_TEAM` in `examples/ios/<example>/project.yml`, then
  `rake ios:<example>:device:all`. The `--console` launch streams the app's stdout — the
  real-hardware A/B table appears there.

### 7. Keep the baseline

The kernel `<name>.rb` and the interpreted `<name>_rb` seed stay in-tree permanently. That
coexistence is the deliverable, not scaffolding to delete.

## Known constraint (repl example)

The repl example's VM teardown hits an estalloc `est_free` crash on iOS. `bridge/picoruby_bridge.c`
works around it by skipping `mrb_close` on the success paths and reclaiming the whole heap
with `free()`. If you add a new bridge path that closes a VM, mirror that. Root cause is
tracked as R2P2-darwin issue #9.
