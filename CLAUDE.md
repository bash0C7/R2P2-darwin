# R2P2-darwin

PicoRubyをAppleプラットフォーム（macOS host / iOS / watchOS）へ載せるハーネス。
設計・タスク一覧・環境変数・exampleの説明は [README.md](README.md) が単一の
source of truth。**このファイルにはREADMEに書いていないことだけを置く。**

## 触ってよい場所

| 対象 | 置き場所 |
|---|---|
| build_config / bridge / exampleアプリ / example専用gem | 本repo |
| upstream gemのApple向けport | 本repoの `mrbgems/hal-<short>-darwin` |

- `vendor/picoruby` は生成物。**commitしない。** 本repoからupstreamへのpush / PRもしない
- upstreamの変更でbuildが壊れたら、古いSHAにpinして逃げず、本repo（build_config / bridge /
  project.yml / hal gem）をupstreamに合わせて直す。影響範囲の大きさは回避の理由にならない

## 壊しやすい不変条件

- **`picoruby-ble` の `picoruby-mbedtls` / `picoruby-rng` 依存を外さない。** `ble.rb` はbootで
  `require 'mbedtls'` し、GATT database hashが `MbedTLS::CMAC` を使う。外すとBLEのRuby層が
  丸ごと未ロードになり `BLE.new` が `wrong number of arguments` で落ちる
- **example固有のgemはexample専用build_configに置く。** 共有baseに足すと、そのgemを使わない
  exampleのapp linkが未解決シンボルで壊れる
- **`hal-*-darwin` は置き換えるportを丸ごと引き受ける。** mrubyは対象gemのportのobjを全部外すので、
  posix portが提供するsymbolを全部持ち、portが `include/` で公開するheaderも同じ名前で持つ。
  upstreamのposix sourceがそのまま動くものは写さず、`mrbgem.rake` からupstreamのpathでcompileする
  （globで拾い、置き換えるfileだけを外す）。ruleは手書きのfile taskでなく
  `spec.cc.define_rules("#{build_dir}/posix", <upstreamのports/posixのdir>)`で張り、
  sourceの`.c`のmtimeとheaderの`.d` fileによる再compileの判定をmrubyに任せる
- **hal gemの `setup_compilers` の上書きは暫定。** picorubyのPOSIX hook（`lib/picoruby/gem.rb`）が、
  mrubyが外した対象gemの `ports/posix` をlibmrubyに足し直すのを取り除いている。hookが
  `conf.ports` に従うようになったら消す。取り除けなくても、posixとhalの同名objがarchiveに並ぶだけで
  linkは黙って通る。そのため、POSIX buildで取り除くobjが無ければ上書きがraiseする。raiseしたら、hookの変更を読んで、
  上書きを直すか消す
- **picoruby-machineの `hal.h` は `picoruby-machine/include/hal.h` とpathで書く。** `"hal.h"` は
  include pathで先に来る `picoruby-mruby/include/hal.h` に解決され、picoruby-machineの宣言
  （`picorb_hal_write` → `mrb_hal_write` の読み替えを含む）が無いままcompileが通る
- **mruby task HALの6 entry（`mrb_hal_task_init` / `_final` / `_idle_cpu` / `_sleep_us`、
  `mrb_task_enable_irq` / `_disable_irq`）は `bridge/task_hal_ios.c` の所有物。**
  `hal-machine-darwin` の `hal.c` に定義しない — archive内のposix `task_hal.o` が引かれて二重定義になる。
  upstreamがentryを足したらbridgeにも足す
- **define parity。** `examples/*/*/project.yml` の `GCC_PREPROCESSOR_DEFINITIONS`、build_config、
  `Rakefile` のsmoke definesを一致させる。`sizeof(mrb_state)` に効く不一致はbridgeとlibの間の
  メモリ破壊になる。`MRB_BASELINE_PROFILE=1` はconfigに書かれず `picoruby-mruby` がbuild-wideに
  足すので、手書きの側が追従する。確認は `cd vendor/picoruby && rake -v` のcompile commandから
  `-D` を抽出して突合
- `picoruby-mruby/mrbgem.rake` を変えたら `build_config/recompile_arm64_32.rb` も追従する
- `mrbgems/hal-ble-darwin/ext/` はSwift package（virtual-peripheralのproject.ymlもここを参照する）。
  C sourceは `src/` に置く
- **`build/<target>/`のstale化は`stage_libmruby`のstampが防ぐ。** mrubyはsourceのmtime、`.d`のheader、
  gem自身の`mrbgem.rake`、compile flagの変化を追うが、gemのfileの足し引き、`define_rules`で張った
  upstreamのdirに対する`mrbgem.rake`の変更、`rake refresh`で既存`.o`より古いmtimeのsourceに
  入れ替わったことは追えない。そのときlib taskは成功したと言いながら前のarchiveをstageする。
  `stage_libmruby`は`build/<target>/.r2p2-build-stamp`に「picorubyのSHA + build_configのdigest +
  本repoのgem（`mrbgems/`と`examples/`配下で`mrbgem.rake`を持つdir）の`mrbgem.rake`全部のdigest +
  それらのgemのfile pathの一覧」を記録し、一致しなければdirごと捨てて再buildする。
  gemのsourceとheaderの中身はstampに入れず、mrubyに追わせる。
  stampを回避してbuildするpath（`recompile_arm64_32.rb`の直接起動など）を足すときは、
  stampの更新も一緒に足す
- **入力が変わっていないmrubyのbuildは、mrubyのrakeを起動しない（`mruby_build`）。** 本家は設定を読み込むたびに
  `src/version.c`を書き直し、`picoruby-shell`の`shell_executables`を消して作り直すので、rakeを起動すると
  変更が無くてもcompileとarchiveをやり直す。`mruby_build`は、成功したbuildの出力dirの`.r2p2-inputs`に
  「picorubyのSHA + `xcrun clang --version` + buildに効く環境変数（`MRUBY_BUILD_ENV`）+ `build_config/`と
  本repoのgemの全fileの中身のdigest」を記録し（`picoruby-bench_tick`のようにgem dirごとgit-ignoreされた生成物のgemは、
  dirの中のfile全部を数える）、archiveのsizeとmtimeを添える。digestもarchiveも一致すればrakeを飛ばす。
  build中に入力が変わったとき、vendor/picorubyに`git status`で見える変更があるとき、configが`build_config/`の外
  （external app）のときは記録せず、次もrakeを起動する。stageも、`Vendor/.r2p2-staged`が同じ記録を指していれば飛ばす。
  buildの入力を足すとき（configが読む環境変数、本repoの外のfile）は`mruby_inputs_digest`にも足す。
  gemがbuild中に作る成果物（`hal-ble-darwin`のSwift dylibなど）は、gemの`build_dir`の下に置く。gemのdirに置くと、
  rakeを飛ばしたときに消えたままになる
- **`rake setup`がprism templateを生成し直すのは、`include/prism/ast.h`が無いか、`templates/`か
  `config.yml`のほうが新しいcopyだけ。** 毎回生成すると、`ast.h`をincludeするobjectが毎回compileし直される。
  `rake refresh`は、vendor/picorubyのsubmoduleに加えてtop levelも`git clean -ffdx`し、
  全copyのprism templateを生成し直す
- **AOTカーネル(`examples/ios/*/aot-kernel/`)のspinel/spinel-mrbgem pinは`.github/aot-pins.yml`が
  単一source of truth。** 個別のci.yml stepやRakefileにrefをハードコードしない。追従・更新は
  `rake aot:*`（`rakelib/aot.rake`）と`aot-pin-refresh` skill(`.claude/skills/aot-pin-refresh/`)
  の役割。spinel-mrbgem自身のspinel pin追従は別repo(`~/dev/src/github.com/bash0C7/spinel-mrbgem`)の
  `spinel-tracking` skillが先に完了している必要がある
- **各exampleのSimulator用とdevice用のlibmruby.aは同じ `Vendor/lib/libmruby.a` を共有する。**
  `lib` taskと `device:lib` taskは同じpathへ上書きし合い、guardが無い。`ld` はarch違いの
  static archiveをerrorにせず黙ってskipするので、片方のarchが刺さったままでも
  `** BUILD SUCCEEDED **` が出て、appは起動時に `-undefined dynamic_lookup` の
  Swift package側の未定義symbol（`_global_mrb` 等）でdyld crashする。`device:lib` の後に
  Simulator buildをする前（逆も同様）は必ずそのexampleの `lib` taskを再実行する。
  確認は `lipo -info examples/<platform>/<name>/Vendor/lib/libmruby.a`

## Xcode MCP

`.mcp.json` が `xcrun mcpbridge` を `xcode` として繋ぐ（Xcode 27以降、事前に `sudo xcrun mcp-server enable`）。
Swift / Xcode projectのbuild・Simulatorと実機の起動・log取得はこちらを使い、PicoRuby VM（`libmruby.a`）の生成はrakeに残す。

| 仕事 | 手段 |
|---|---|
| `libmruby.a` のcross-build、`gen`、`device:*`、`observe`、`regress` | rake |
| buildの成否とerrorの構造化取得 | `BuildProject` |
| Simulatorでの起動・console取得 | `RunProject` + `GetConsoleOutput`。起動引数が要る時は `DeviceInteractionStartWorkspaceSession` → `DeviceInteractionInstallAndRun`（`commandLineArguments`）→ `DeviceInteractionEndSession` |

- 最初に `XcodeOpenWorkspace` を呼ぶ。承認はこのcallが起点で、他のtoolは未承認だと失敗する。
- 他のtoolの引数は `workspaceIdentifier`。`XcodeOpenWorkspace` の戻り値で得る値で、開き直すたびに変わる。
- Xcodeに開かせたまま `rake <name>:gen` でprojectを作り直さない。schemeが0個に見えてbuildが通らなくなる。`XcodeCloseWorkspace` してから `gen` し、開き直す。
- Simulatorのbuildは先にそのexampleの `lib` taskを通す。worktreeには `vendor/picoruby` と `build/<name>/include` が無く、`'mruby.h' file not found` で落ちる。
- `GetConsoleOutput` はoslogを返す。
- 実機は `XcodeSwitchRunDestination` で実機を選び、`RunProject` で install と launch まで通る（`devicectl device info processes` でも起動を確認した）。実機の `libmruby.a` は先に `device:lib` で作る。
- 実機の前提: iPhone のロック解除、Developer profile の信頼（設定 > 一般 > VPNとデバイス管理）、署名が通ること。`rake <name>:device:build` で署名を通す前は `No Accounts` / `No profiles` で失敗した。
- 無料の Personal Team は、1台に入れられるappが3つまで。超えると `maximum number of installed apps using a free developer profile` で install が拒否され、`RunProject` は `The app failed to launch after building successfully` を返す。理由は `xcrun devicectl device install app` を直接叩くと読める。
- 実機で `RunProject` が応答しない時は、iPhoneのロックを疑う。呼び出しは時間を区切る。
- `DeviceInteractionStartWorkspaceSession` は実機をデバイス名でもUDIDでも受け付けず、Simulatorだけを候補に返す。
- `rake <name>:device:run` は届く実機（`connected` か `available (paired)`、Simulatorは除く）を自分で選ぶ。同じ種類の実機が複数届く時は `DEVICE_NAME` で絞る。
- 完了の線引きは変わらず実機。

## 完了の線引き

`rake regress:unit`（host、PRごとにCIが回す）→ `rake ios:<name>:device:check`（署名不要）→
`rake ios:<name>:observe`（挙動）。実機の挙動は実機で実証するまで「動いた」と書かない。
実機・実serviceが使えないなら、その旨を1行報告して完了宣言を保留する。

全exampleの横断確認は`rake regress`。unit stepと、各exampleの`gen` → `device:lib` → `device:check` →
`lib` → `build` → `observe`を1回の並列実行で回し（mrubyのbuildは直列、xcodebuildは最大2つ、watchのobserveは
直列、iPhoneのobserveは`SIM_SLOTS`台のSimulatorで並列）、失敗したstepの後続はSKIPになる。ただし`lib`は`device:check`の
成否を問わず、その終了を待って始まる（device用archiveを`Vendor`に残さないため）。step単位のlogは`build/regress/`に残り、失敗かSKIPが
あれば最後にまとめて落ちる。1 exampleだけなら`rake <example>:verify`（そのexampleの`test_*.rb`を含む）か
`EXAMPLE=ios:torch rake regress:one`。CIでは
`.github/workflows/regression.yml` が同じ `regress:one` をexampleごとに並列で回す（週次 + 手動）。
matrixは `rake regress:examples` から作るので、exampleを足してもworkflowの編集は要らない。

regressのschedulerとSimulatorの台数制御は`rakelib/regress.rb`にあり、`rakelib/test_regress.rb`が偽の`xcrun`を
PATHに置いて、Simulatorを使わずに確かめる。stepは自分のprocess groupで走り、regressはINTとTERMを受けると
各groupへTERMを送る。テストのprocessでは`Regress.run`にsignalをtrapさせない（`signals: []`）。trapの経路は
子processで走らせて、そこへTERMを送って確かめる。テストのprocess自身がtrapすると、外側のregressがTERMを送っても
テストが終わらない

device系rakeをtmux / subagentから回すときはcommand側で `LANG` と `RBENV_VERSION` を明示する。
端末名に非ASCIIがあると `devicectl` / `xcodebuild -showdestinations` の出力に対するRakefileの
regexが `invalid byte sequence` で落ちる。

## Sessionの役割分担

build / clone / 署名のlogは長い。main contextに流し込むと判断の質が落ちるので分離する。

- **haiku subagent**: 決定論的なコマンド実行（build、install、`rake refresh`、tmuxの長尺job、
  scriptによる書換え、read系のgit plumbing）。実行するコマンドをverbatimで渡し、raw outputをそのまま
  返させる。解釈・要約・改変をさせない
- **sonnet subagent**: logと証拠の解釈（build log / link error / test出力 / `git log`）。
  事実と推論を分けて報告させ、推奨は求めない
- **main**: 何を実行するかの決定、reportの吟味（「成功」を鵜呑みにせずtool結果と突合）、
  scopeとplanの管理、userとの対話。自分で長いlogを読まない

進捗報告は必ずtool結果に紐づける。未検証は未検証と書く。失敗は出力付きでそのまま報告する。
