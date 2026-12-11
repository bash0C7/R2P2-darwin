# picorake を iOS REPL に載せる — 設計

## 目的

[picorake](https://github.com/bash0C7/picorake)（PicoRuby で Rakefile を読むタスクランナー）を、
iOS REPL アプリ（`examples/ios/repl`、PicoRubyRunner）の中で動かす。REPL で Rakefile を書いて Run すると、
picorake がタスクの依存を解決し、実行順と出力を画面に出す。

Kanagawa.pm #1（2027-02-06）の小ネタとして「Perl / Ruby / Rakefile が iPhone の中で動く」を見せる。
そのため、Rakefile のタスクの中から Perl（picoruby-ppism）も呼べるようにする。

## やり方の候補

| 候補 | 内容 | 採否 |
|---|---|---|
| A. 画面で Rake を選び、Rakefile を一時 dir に書いて `Picorake::CLI.run` を呼ぶ | picorake の CLI（`-T` / `-n` / 引数 / `picorake aborted!`）をそのまま使える | **採用** |
| B. REPL の Ruby に DSL を include して、Ruby と同じ欄に `task` を書かせる | 追加の UI が要らない | 不採用。`-T` / `-n` / タスク引数の解析を自前で持つことになり、picorake の CLI と挙動がずれる |
| C. picorake 側に文字列から読む `Application#load_string` を足す | 一時ファイルが要らない | 不採用。picorake の変更が要り、CLI の経路（`-f FILE`）を通らない。iOS のアプリは自分の tmp に書けるので一時ファイルで足りる |

A を選んだ理由: picorake を変えずに、R2P2-ESP32 やホストの `picorake` コマンドと同じ CLI の挙動が iPhone で見える。

## 載せる gem

| gem | 載せるか | 理由 |
|---|---|---|
| `picorake`（核: DSL、タスク、依存解決、`plan`） | 載せる | `picorake-cli` の依存として入る |
| `picorake-cli`（`Picorake::CLI`） | 載せる | `-T` / `-n` / 引数 / エラー表示をそのまま使う |
| `picorake-spawn`（`posix_spawn` で外部コマンド） | 載せない | iOS のアプリはプロセスを起こせない（sandbox が拒否する。`fork` は SDK で unavailable） |
| `picorake-bin`（`picorake` コマンドと `sh`） | 載せない | host で動く実行ファイルを作る gem で、cross build では作れない。`picorake-spawn` も連れてくる |

取り込み方: `conf.gem github: "bash0C7/picorake", path: "mrbgems/picorake-cli", checksum_hash: "<commit>"`
で commit を固定する（picorake の README の書き方）。REPL の3つの build_config（sim / device / catalyst）と、
ホストの双子 `r2p2-picoruby-host-ppism.rb` に同じ行を足す。

## sh と外部コマンドの扱い

- `sh` は「iOS ではプロセスを起こせない」という `Picorake::Error` を上げる。タスクは失敗し、CLI が
  `picorake aborted!` とその理由を出す。何もせず成功したふりはしない（`file` タスクの出来上がるはずの
  ファイルが無いまま、後続が進んでしまうため）
- Ruby で書いたタスク（`puts`、`File.write`、`Ppism.run` など）はそのまま動く
- `file` タスクはアプリの tmp の中の作業 dir（`<NSTemporaryDirectory>/picorake`）で時刻を比べる。
  Run ごとに VM は新しくなるが、ファイルは残るので、2回目の Run では出来ているファイルのタスクが走らない

## REPL での見せ方

- 上の切り替えに `Rakefile` を足す（Ruby / Perl / Rakefile）。Rakefile のときはエディタの上に
  `picorake` の引数の欄（例: `-n`、`greet[iPhone]`、空なら `default`）を出す
- Run すると、端末で打ったように次を順に出す:
  1. `$ picorake -T`（desc のあるタスクの一覧）
  2. `$ picorake -n <引数>`（実行順。依存の解決順が見える）
  3. `$ picorake <引数>`（実際の実行と出力）
- 出力は1つの Output 欄に出す（Perl の Output / Ruby の分割は使わない）。`picorake aborted!` が出たら
  Output の右上を赤にする
- 見本の Rakefile は、Ruby のタスク、Perl を `Ppism.run` で走らせるタスク、`file` タスク、引数つきタスク、
  `namespace` を持ち、`default` が全部を依存でつなぐ。最後の行が observe の golden になる
- 起動引数 `--rake` で Rakefile の画面から始める（`simctl launch` からタップなしで observe するため）

## Ruby 側の入口（example 専用 gem）

`examples/ios/repl/picoruby-picorake_repl/`（example 専用 gem、REPL の build_config にだけ足す）に
`PicorakeRepl.run(rakefile, dir, args)` を置く。

- `dir` を作り、そこへ `Rakefile` を書き、`Dir.chdir(dir)` する
- `sh` を「iOS ではプロセスを起こせない」と上げるものとして `Picorake::DSL` に定義する
- `-T`、`-n <args>`、`<args>` の順に `Picorake::CLI.run(["-f", "Rakefile", ...])` を呼び、各回の前に
  `$ picorake ...` の行を出す。`-n` か `-T` が引数に入っているときは、そのとおり1回だけ呼ぶ

Swift は `RakeSource.wrap(rakefile, dir:, args:)` でこの呼び出しの Ruby を作る（`PerlSource.wrap` と同じく
quoted heredoc）。同じものを `rakelib/picorake_source.rb` に Ruby で持ち、`rakelib/test_picorake_source.rb` で
Swift と突き合わせる。

## 確かめ方

- `rake smoke:picorake`: ホストの双子 build（`r2p2-picoruby-host-ppism.rb`）に `repl_eval_cli` をリンクし、
  iOS と同じ `repl_eval` で見本の Rakefile と各ケース（依存順、`-n`、引数、`sh` の失敗、`file` タスクの2回目、
  タスクの中の Perl）を回して、期待の出力と比べる
- Swift の部品（`RakeSource`、`DemoOutput` の赤判定）は host の swiftc でテストする
- `rake ios:repl:lib` / `device:lib` + `device:check` / `mac:lib` で3つの libmruby が組めること
- `rake ios:repl:observe_rake`（iPhone 17e、`SIM_UDID`）で `--rake` 起動の golden を確かめる。
  既存の `ios:repl:observe`（Ruby）と `observe_perl` も壊れていないことを確かめる

## 制約

- picorake の未対応（`multitask`、`rule`、`FileList` など）は iOS でもそのまま未対応
- `require` は Rakefile と同じ作業 dir の中のファイルだけが対象になる（REPL から別ファイルを置く手段は作らない）
- `ENV` の `NAME=VALUE` 引数は使えるが、iOS のアプリの環境変数を書き換える（Run の後で元に戻る）
- 作業 dir はアプリの tmp なので、OS に消されることがある

## 決めたこと（理由と、違ったときの代償）

1. **gem は `picorake-cli` だけを載せる。** 理由は上の表。代償: iOS で `posix_spawn` が使えたとしても、
   それを見せる道が無い。sandbox の挙動から使えない見込みが強いので、試さない
2. **picorake は GitHub の commit で固定して取り込む（`PICORAKE_DIR` のような隣の checkout は使わない）。**
   理由: 別の Mac や CI でも隣の checkout なしに同じものが組め、commit が build_config に書かれるので
   `mruby_build` の入力の digest がそれを追える。代償: picorake を変えたら push して commit を更新するまで
   iOS 側で使えない
3. **`sh` は失敗させる（成功したふりも、表示だけもしない）。** 理由は上。代償: `sh` を含む Rakefile は
   iPhone ではそのまま動かない。見せるのは「依存の解決と Ruby / Perl のタスク」に絞る
4. **ホストの確かめは、既存の双子 `r2p2-picoruby-host-ppism.rb` に picorake を足して行う。**
   理由: このファイルは REPL の gem 集合の双子で、picorake も REPL の gem 集合に入るので、同じ形に保てる。
   ホストの build を2つ持たずに済む。代償: `smoke:ppism` の build が一度やり直しになる
5. **picorake 側の変更は今のところ要らない。** CLI の `-f`、`Picorake::DSL` への `sh` の追加、
   `Picorake::Error` だけで足りる。要ると分かったら `feat/ios-support` ブランチで draft PR にする
