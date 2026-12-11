# ppism の AOT を iOS の REPL に載せる — 実装計画

設計: [2026-12-11-ppism-aot-ios-design.md](2026-12-11-ppism-aot-ios-design.md)

各タスクは、テストを先に書いて落ちるのを見てから通し、commit して push する。
mruby_pl 側は `feat/aot-ios-support`（worktree `~/ghq/github.com/bash0C7/wt/mruby_pl-aot-ios`）、
R2P2-darwin 側は `feat/ppism-aot-ios`（worktree `~/ghq/github.com/bash0C7/wt/R2P2-darwin-ppism-aot-ios`）。

共通の環境:

```sh
export LANG=en_US.UTF-8 RBENV_VERSION=4.0.9
export PPISM_DIR=~/ghq/github.com/bash0C7/wt/mruby_pl-aot-ios/picoruby-ppism   # mruby_pl の PR がマージされるまで
export SIM_UDID=C6C0F4A7-EA14-4466-B2AF-6EC30150C86E                          # iPhone 17
```

## 現在地

（作業のたびに更新する）

- 2026-12-11: 設計と計画を書いた。spike で fib.pl が suppify（c target）を通り、C から呼んで
  `2178309\n` が返ることを確かめた。
- 2026-12-11: M1〜M3 済み（mruby_pl#2、`test/run_all.rb` 262 runs 0 failures）。R1〜R3 済み。
  `rake smoke:ppism_aot` が3つのパーサで `parity: OK`（host: インタプリタ 約1.35s、AOT 約0.17s、約8倍）。
  R4（build_config）、R5（画面）、R7（README）を書いた。
- 2026-12-11: R4〜R7 済み。`device:check` が BUILD SUCCEEDED。Simulator（iPhone 17）で
  `rake ios:repl:observe_aot` が 3/3 ok（`parity: OK`、インタプリタ 1.19s、AOT 0.18s、6.6倍）。
  既存の `ios:repl:observe` 3/3 ok、`ios:repl:observe_perl` は3つのパーサとも 3/3 ok。
  observe_aot の `GOLDEN mismatch` は、時刻と時間の行が実行ごとに違うためで、異常ではない。
  残りは R8（実機）と Mac Catalyst での確認、mruby_pl#2 のマージ後に `PPISM_DIR` を外すこと。
- 続きを別の Mac で始めるとき: 両方の worktree を作り直し、R2P2 側で `rake setup`、
  `build/aot` は `rake aot:setup` で作る。`PPISM_DIR` は mruby_pl の `feat/aot-ios-support`
  （マージ後は main）を指す。

## mruby_pl のタスク（feat/aot-ios-support）

### M1. `Ppism.capture(src, parser:)` — 出力を表示せず String で返す

- テスト（`test/aot_test.rb`、host mruby で走らせる）: fixtures の fib / fizzbuzz / strings で、
  `Ppism.capture` の戻り値が perl の出力と一致し、標準出力には何も出ないこと。
  取り込みのあとの `Ppism.run` は普通に表示すること（取り込みが残らない）。
- 確かめ方: `picorake test`

### M2. `Aot.kernel(perl, name)` — suppify に渡す Ruby と RBS を作る

- テスト（`test/aot_test.rb`）:
  - 生成した Ruby を読み込んだだけでは何も出力しない（トップレベルで Perl が走らない）。
  - 読み込んで `print <name>` すると perl と同じ出力（fixtures で）。2回呼んでも同じ。
  - `<name>_source` が元の Perl を返す。
  - 公開のトップレベルメソッドは `<name>` と `<name>_source` だけ（suppify と同じ数え方で、Prism で数える）。
  - RBS は両方を `() -> String` で宣言する。
- 確かめ方: `picorake test`。spinel を通すのは R2P2 側の R3 で確かめる。

### M3. `ruby tools/aot.rb kernel PROG.pl OUTDIR` — `<base>_pl.{rb,rbs}` を書く

- テスト: 一時ディレクトリに書かせ、`fib_pl.rb` と `fib_pl.rbs` ができて M2 と同じ中身であること。
- 確かめ方: `picorake test`。README の AOT 節に追記する。

## R2P2-darwin のタスク（feat/ppism-aot-ios）

### R1. REPL が送る比較の Ruby を作る（`rakelib/aot_source.rb` と `Sources/AotSource.swift`）

- テスト（`rakelib/test_aot_source.rb`）: 偽の `fib_pl` / `fib_pl_source` / `Ppism.capture` を
  定義して eval すると、2つの結果・`parity: OK`（一致時）・`parity: MISMATCH`（不一致時）を出す。
  パーサの名前が `Ppism.capture` に届く。Swift 版が同じ文字列を作る（`PerlSource` のテストと同じ作り）。
- 確かめ方: `ruby rakelib/test_aot_source.rb`

### R2. `aot-kernel/*.pl` から gem を作る（`rakelib/aot.rake`）

- `examples/ios/repl/aot-kernel/fib.pl` を置く。
- テスト（`rakelib/test_aot_perl.rb`）: `.pl` のカーネルの一覧が、名前 `fib_pl`、生成先
  `build/aot/ppism/repl/`、gem `examples/ios/repl/picoruby-fib_pl` を返す。`.rb` のカーネルの
  一覧（bench_tick）は変わらない。
- 確かめ方: テスト + `rake aot:regen` で `picoruby-fib_pl/mrbgem.rake` ができる。`.gitignore` に入る。

### R3. host で通す（`smoke:ppism_aot`）

- `build_config/r2p2-picoruby-host-ppism-aot.rb`（host-ppism + picoruby-fib_pl）。
- テスト: `rake smoke:ppism_aot` が repl_eval で R1 の Ruby を走らせ、`parity: OK` と、
  AOT の出力が perl と一致することを確かめる。gem をつなぐ前は落ちる。
- 確かめ方: `rake smoke:ppism_aot`

### R4. iOS の build_config につなぐ

- sim / device / catalyst の build_config に `conf.gem .../picoruby-fib_pl`。
- 確かめ方: `rake ios:repl:lib` が通り、`nm Vendor/lib/libmruby.a | grep fib_pl` が出る。
  `rake ios:repl:device:check`（署名なしのリンク確認）。

### R5. 画面: Ruby / Perl / Perl AOT

- `Language.aot`、エディタは `fib_pl_source` を読むだけで表示、Run で R1 の Ruby を送る。`--aot` で起動。
- テスト: `ruby rakelib/test_aot_source.rb`（Swift との一致）、`rake ios:repl:build`。

### R6. Simulator で観察する（`ios:repl:observe_aot`）

- golden `parity: OK`、起動引数 `--aot`、iPhone 17 の Simulator。
- 確かめ方: `rake ios:repl:observe_aot`。既存の `rake ios:repl:observe`（`parity: ALL OK`）も通ること。
  時間の表を `build/observe/` から読んで記録する。

### R7. README（英・日）に Perl AOT を書く

### R8. 実機（未着手で残る見込み）

- `rake ios:repl:device:all` で iPhone 実機。iPhone のロック解除と信頼が要るので、本人のいるときに行う。
