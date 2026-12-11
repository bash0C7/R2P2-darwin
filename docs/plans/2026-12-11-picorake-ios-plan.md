# picorake を iOS REPL に載せる — 実装計画

設計: [2026-12-11-picorake-ios-design.md](2026-12-11-picorake-ios-design.md)

各タスクは「テストを書く → 落ちるのを見る → 通す → commit / push」の順で進める。
R2P2-darwin の rake は `LANG=en_US.UTF-8 RBENV_VERSION=4.0.9 rake ...`、
`PPISM_DIR=~/ghq/github.com/bash0C7/mruby_pl/picoruby-ppism` を付けて回す（worktree には隣の mruby_pl が無いため）。

## 現在地

- ブランチ: `feat/picorake-ios`（base `fix/prism-vendor-include`）
- 終わったタスク: T0〜T7。iPhone 17e の Simulator で observe_rake / observe / observe_perl（descent / racc / lrama）が
  それぞれ3回とも OK（2026-12-11）。observe_rake の2回目以降は golden と食い違うが、出来ている `hello.txt` を
  飛ばすためで、ファイルが起動をまたいで残ることの確かめになっている
- 残り（未確認）: 実機の iPhone、Mac Catalyst アプリの build と起動、Simulator での `sh` の失敗表示
  （`sh` の経路は `smoke:picorake` がホストの同じ `repl_eval` で確かめている）
- メモ:
  - worktree では `rake setup` の後、`rake aot:regen` で `picoruby-bench_tick` を作る（gitignore の生成物）
  - `rake setup` の clone が submodule の途中で切れると、中身が空の submodule が残る（`estalloc.h` not found）。
    `git -C vendor/picoruby submodule update --init --recursive` の後、空のものを `git -C <submodule> reset --hard` で戻す
  - 使い終わった `build/ios-repl-{device,catalyst}`、`build/ios-repl-app-device`、`build/aot` は消した。
    続きで要るなら `rake aot:regen`、`rake ios:repl:device:lib` などで作り直す
  - `smoke:picorake` の CLI は `build/picoruby_repl_eval_picorake`（`/tmp` は他の checkout と取り合うので使わない）

## タスク

### T0. 設計と計画

- `docs/plans/2026-12-11-picorake-ios-{design,plan}.md` を書き、draft PR を作る

### T1. ホストの双子 build に picorake と example 専用 gem を足し、`smoke:picorake` で確かめる

- テスト（先に書く）: `rakelib/picorake.rake` に `smoke:picorake` を足す。`repl_eval_cli` で次の Ruby を流し、出力を比べる
  - 依存のあるタスクが依存順に1回ずつ走る（`$ picorake` の後の行の順）
  - `-n` が実行順を `** Execute (dry run) ...` で出し、タスクを走らせない
  - 引数つきタスク `greet[iPhone]` が引数を受け取る
  - `sh` を呼ぶタスクで `picorake aborted!` と iOS でプロセスを起こせない旨が出る
  - `file` タスクは同じ作業 dir での2回目の Run で走らない
  - タスクの中の `Ppism.run` で Perl の `say` が出る
- 落ちる見込み: `PicorakeRepl` が未定義
- 実装: `examples/ios/repl/picoruby-picorake_repl/`（`mrbgem.rake` + `mrblib/picorake_repl.rb`）、
  `build_config/r2p2-picoruby-host-ppism.rb` に picorake-cli（GitHub の commit 固定）とこの gem を足す
- 確かめ方: `rake smoke:picorake` が `smoke:picorake: ALL OK`。`rake smoke:ppism` も通る

### T2. Swift と Ruby で同じ呼び出しを作る `RakeSource`

- テスト: `rakelib/test_picorake_source.rb`（Ruby の wrap を eval すると Rakefile / dir / 引数がそのまま渡る。
  終端行との衝突、`'` と `\` を含む dir と引数。Swift の `RakeSource.wrap` と全ケースで一致）
- 実装: `rakelib/picorake_source.rb`、`examples/ios/repl/Sources/RakeSource.swift`
- 確かめ方: `ruby rakelib/test_picorake_source.rb`

### T3. `picorake aborted!` を赤にする

- テスト: `examples/ios/repl/test/DemoOutputTests.swift` に「`picorake aborted!` を含む出力は isError」
  「含まない Rake の出力は isError でない」を足す
- 実装: `Sources/DemoOutput.swift`
- 確かめ方: `ruby examples/ios/repl/test_demo_output.rb`

### T4. REPL の3つの build_config に載せる

- 確かめ方（テストの代わり）: `rake ios:repl:device:lib` → `rake ios:repl:device:check`、
  `rake ios:repl:lib`、`rake ios:repl:mac:lib` が通る。3つの config の gem 行が揃っていることを diff で見る

### T5. 画面に Rakefile を足す

- 実装: `ContentView.swift` に `Rakefile` の言語、引数の欄、見本の Rakefile、`--rake` 起動引数。
  `rake ios:repl:gen` をやり直す
- 確かめ方: `rake ios:repl:build` が通る

### T6. observe

- テスト: `rakelib/picorake.rake` に `ios:repl:observe_rake`（`--rake` で起動し、見本の最後の行を golden にする）
- 確かめ方: `SIM_UDID=C1084AE2-1C7D-4AD9-8646-DCC4F9EC1CFD rake ios:repl:observe_rake`、
  同じく `ios:repl:observe` と `ios:repl:observe_perl` が OK

### T7. 文書

- `examples/ios/repl/README.md` / `README_jp.md` に Rakefile の画面と `sh` の扱い、`smoke:picorake` を書く
- ルートの README のタスク一覧に `smoke:picorake` を足す
