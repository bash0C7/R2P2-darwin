# R2P2-darwin

[![CI](https://github.com/bash0C7/R2P2-darwin/actions/workflows/ci.yml/badge.svg)](https://github.com/bash0C7/R2P2-darwin/actions/workflows/ci.yml)

English: [README.md](README.md)

[PicoRuby](https://github.com/picoruby/picoruby)をApple製プラットフォームでビルド・
実行するためのリポジトリです。対象はmacOSホスト、iOS（Simulatorと署名済み実機）、
watchOSの3つ。ESP-IDF側のR2P2-ESP32と並ぶ、[R2P2ハーネス群](#r2p2という系列)の
Apple担当にあたります。

picorubyを静的ライブラリにクロスビルドし、薄いCブリッジを介してSwiftUIアプリに
リンクします。付属のexampleはアプリの振る舞いをすべてRubyファイル側に置いた構成
です。PicoRubyはprismコンパイラをVMに焼き込んでいるので、これらのアプリはデバイス
上で実行時にRubyソースをコンパイルして走らせます。

## クイックスタート

AppleプラットフォームでPicoRubyが動くまでの最短経路が、iOS Simulator上の`repl`
exampleです。Apple Developerアカウントも署名も要りません。

1. フルのXcode.appをインストールし（App Storeから。Command Line Toolsだけでは
   足りません）、ツールチェーンをそちらへ向けます:

   ```sh
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -license accept
   ```

2. プロジェクトジェネレータを入れます:

   ```sh
   brew install xcodegen
   ```

3. cloneして前提条件を確認します:

   ```sh
   git clone https://github.com/bash0C7/R2P2-darwin.git
   cd R2P2-darwin
   rake check
   ```

4. ビルドして起動します:

   ```sh
   rake ios
   ```

`rake ios`はpicorubyを`vendor/picoruby`へ取得し、Simulator SDK向けに
`libmruby.a`をクロスビルドし、Xcodeプロジェクトを生成し、アプリをビルドして
起動します。アプリに`puts "hello #{1 + 2}"`と打ってRunを押すと`hello 3`が
出ます。コンパイルも実行もアプリ内のPicoRubyがやっています。

初回は、repl exampleの[ネイティブカーネル](#ホットなメソッドを事前コンパイルする)をコンパイルするspinelとspinel-mrbgemの
pinしたcommitだけを`build/aot`へ浅くfetchし、spinelをビルドします。
初回はサブモジュール込みでpicorubyをcloneするため約1.2GB、ビルド出力を
含めると作業ツリーは約3GBになります。Rakefileを動かすのは環境にあるRuby 2.7
以上なら何でも構いません（rbenv / asdf / システム）。`.ruby-version`は
バージョンマネージャ向けに4.0.5を固定しています。

## このリポジトリの位置づけ

### R2P2という系列

R2P2（Ruby Rapid Portable Platform）はPicoRubyのシェルです。ターゲット上で動く
対話的なRuby環境で、picorubyの中に`picoruby-r2p2` picogemとして存在します。
これと足元のVMを、あるプラットフォーム系列のビルドシステムへ載せる仕事は、独立した
*ハーネス*リポジトリの責務です。

| ハーネス | プラットフォーム系列 | picorubyの入手方法 |
|---|---|---|
| [picoruby/picoruby](https://github.com/picoruby/picoruby)内の`rake r2p2:*` | Raspberry Pi Pico（RP2040 / RP2350） | それ自体がpicorubyツリー |
| [R2P2-ESP32](https://github.com/picoruby/R2P2-ESP32) | ESP32系列、ESP-IDF経由 | `components/picoruby-esp32/picoruby`のgit submodule。upstreamのcommitに固定 |
| **R2P2-darwin**（本リポジトリ） | macOSホスト / iOS / watchOS、Xcode経由 | `rake setup`が`PICORUBY_REF`をgitignore対象の`vendor/picoruby`へclone |

依存の取り方が違うのは意図的です。R2P2-ESP32はupstreamをsubmoduleとして固定します。
R2P2-darwinは、upstreamのpicorubyの可変refをgitignore対象のチェックアウトへ
fetchします。そのため`PICORUBY_REPO`と`PICORUBY_REF`が第一級のつまみになって
います（[vendorの取得元](#vendorの取得元)を参照）。

出てくるものも違います。PicoやESP32のビルドが産むのはファームウェアイメージ1つで、
R2P2は実質その全体です。Appleプラットフォームにはその枠がありません。アプリとは
Xcodeが組み立てる署名済みバンドルだからです。したがって本リポジトリの主たる成果物は
`libmruby.a`、つまりCブリッジ経由でSwiftUIアプリにリンクする静的ライブラリとしての
VMであり、単一ファームウェアではなくexampleアプリ群を提供します。R2P2シェルそのものは
picorubyがネイティブに動くmacOSホスト側に現れます。`rake macos:build`が
`picoruby-bin-r2p2`実行ファイルをビルドし、`rake macos:run`がそのシェルに入ります。

### portと、Apple固有glueの置き場所

picorubyの各mrbgemはアーキテクチャ依存のコードを`mrbgems/<gem>/ports/<arch>/`
（`rp2040` / `posix` / `esp32`）に分けて持ち、インターフェース
（`include/*.h`）は全portで完全に同一です。ハーネスがやるのはportの選択であって、
コアをforkすることではありません。

R2P2-darwinが保持するのは、Apple向けportを選ぶMRubyビルド設定、SwiftとVMを
つなぐCブリッジ、exampleアプリ、そして`mrbgems/`以下のmruby HAL providerとしての
Apple向けport自身です。取得したpicorubyのツリーはpristineに保ってcommitしません。

mrubyは、gemの選択済みportを`hal-<short>-<name>`という名前のgemで置き換えます。
`<short>`は対象gem名の最後の`-`区切りの語です。ビルド設定は、必要なproviderを
`conf.gem gemdir: File.expand_path("../mrbgems/<gem>", __dir__)`で1つずつ読み込みます。

| provider gem | portを置き換える対象 | 使われる場所 | 内容 |
|---|---|---|---|
| `hal-machine-darwin` | `picoruby-machine` | iOS、watchOS、`rake smoke`の裏のホストビルド | upstreamの`ports/posix/machine.c`を、`gethostuuid()`の呼び出しを改名してコンパイルする（この呼び出しはiOSとwatchOSで使えないため、そこでは`Machine.unique_id`がnilを返す）。`picorb_hal_init`を持たない独自の`hal.c`を同梱する。mruby task HALは`bridge/task_hal_ios.c`が所有するため |
| `hal-socket-darwin` | `picoruby-socket` | iOSのnetworking、macOSのホストビルド | upstreamの`ports/posix`のsocketソースをコンパイルし、`connect()`と`accept()`を包んで`SO_NOSIGPIPE`を付ける（Darwinには`MSG_NOSIGNAL`が無く、閉じた相手への送信がプロセスを落とすため）。iOSでは独自の`tls/ssl_socket.c`がupstreamのものに代わり、mbedTLSでTLSを行う。iOSにOpenSSLが無いため。macOSのホストはupstreamのOpenSSL版を使う |
| `hal-console-darwin` | `picoruby-io-console` | iOS、watchOS | TTYが無い前提の関数を提供する。`raw?`はfalse、`echo?`はtrueを返し、モードの設定は何もしない。アプリのstdinは端末ではないため |
| `hal-ble-darwin` | `picoruby-ble` | iOSとmacOSのBLE設定 | CoreBluetoothのport。Swift packageは`mrbgems/hal-ble-darwin/ext` |
| `hal-cyw43-darwin` | `picoruby-cyw43` | iOSとmacOSのBLE設定 | 何もしないCYW43関数を提供し、`CYW43.init`が成功する。`picoruby-ble`はESP32以外のすべてのビルドで`picoruby-cyw43`に依存するが、AppleプラットフォームにはCYW43チップが無いため |

それ以外のgemはすべて、upstreamの`ports/posix`をそのまま使います（rng、mbedtls、
random、envなど）。

### darwinはPOSIXプラットフォーム

iPhoneもApple WatchもMacもDarwin（XNU + BSD libc）で動きます。したがって本
リポジトリのビルド設定はすべて`PICORB_PLATFORM_POSIX`と
`PICORB_PLATFORM_DARWIN`を**両方**定義します。iOSとwatchOSの設定と、`rake smoke`の裏のホストビルドは
`conf.ports :darwin, :posix`も設定します。

- `PICORB_PLATFORM_POSIX`は「libc・thread・fd・signalがある」ことをpicorubyに
  伝えます。VMを小さくする目的でこれを外すと、そんな問題を持たないシステムに
  MCU向けのport契約（hwclock、GPIO sleep、littlefs、watchdog）を要求すること
  になります。
- `conf.ports :darwin, :posix`は、gemが`ports/darwin/`を持てばそれを、
  無ければ`ports/posix/`を選びます。判定はgemごとにビルド時に行われます。
  upstreamのgemは`ports/darwin/`を持たないので`ports/posix/`が使われ、本リポジトリの
  exampleのgem（`picoruby-iphone-torch`、`picoruby-iphone-motion`、
  `picoruby-iphone-synth`）は自前の`ports/darwin/`を選びます。

帰結が1つ、書けるRubyに効きます。`PICORB_PLATFORM_POSIX`が立つことで
`picoruby-mruby`が`mruby-io`と`mruby-task`を引き込むため、後述のいちばん小さい
gem集合でも`puts`・`print`・`sleep_ms`が使えます。

### vendorは1つ、ビルド出力も1箇所

`vendor/picoruby`の単一チェックアウトが全プラットフォームを賄い、ビルド出力は
すべて`./build`（`MRUBY_BUILD_DIR`）へ出るので、取得したソースは一切書き換わり
ません。

```sh
rake setup     # PICORUBY_REF を vendor/picoruby へ clone（各 :lib タスクが依存）
rake refresh   # 既存チェックアウトへ PICORUBY_REF を再取得
rake clean     # build/ と各 example の Vendor/ を削除
rake clobber   # clean に加えて vendor/picoruby も削除
```

| 変数 | 既定値 | 制御対象 |
|---|---|---|
| `PICORUBY_REPO` | `https://github.com/picoruby/picoruby.git` | picorubyのソースリポジトリ |
| `PICORUBY_REF` | `master` | 取得するref — [vendorの取得元](#vendorの取得元)を参照 |
| `IOS_MIN` | `17.0` | クロスビルドする`libmruby.a`のiOS version-min（exampleアプリ自体はLiquid GlassのためiOS 26をtarget） |
| `SIM_NAME` | `iPhone 16e` | `ios:*:run`が起動するSimulatorの機種（無ければ先頭のiPhoneにフォールバック） |
| `DEVICE_NAME` | 未設定 | `device:`タスクが対象とする実機を名前の部分一致で固定する。複数台がpairedで、どれも"connected"を報告しないときに必要 |
| `WATCHOS_MIN` | `11.0` | watchOSのdeployment target下限 |
| `MRUBY_CONFIG` | `build_config/r2p2-picoruby-darwin.rb` | `macos:`ホストタスクのビルド設定 |

## Example

iOS / watchOSのexampleはいずれもSwiftUIアプリで、振る舞いは`app.rb`にあります。
`app.rb`はプレーンテキストのリソースとして同梱され、起動時にアプリ内のprism
コンパイラがコンパイルします。各exampleに個別のREADMEがあります。

| Example | rake namespace | 何を示すか |
|---|---|---|
| [ios/repl](examples/ios/repl/README_jp.md) | `ios:repl`（`ios`だけでも可） | アプリに打ち込んだRubyを実行時に評価する |
| [ios/networking](examples/ios/networking/README_jp.md) | `ios:net` | picoruby-socketとhal-socket-darwin経由の`Net::HTTP` — TLSはmbedTLS、`URLSession`もOpenSSLも使わない |
| [ios/virtual-peripheral](examples/ios/virtual-peripheral/README_jp.md) | `ios:vperiph` | CoreBluetooth上でRubyが書くBLE GATTペリフェラル |
| [ios/iphone-torch](examples/ios/iphone-torch/README_jp.md) | `ios:torch` | iPhone版の「Lチカ」。ライトをRubyのループで点滅させる |
| [ios/tilt-synth](examples/ios/tilt-synth/README_jp.md) | `ios:tiltsynth` | Device MotionからFM音源へ。音楽的マッピングはRuby側 |
| [watchos/led-toggle](examples/watchos/led-toggle/README_jp.md) | `watchos:led` | Apple Watch（`arm64_32`）上で動くRubyの状態機械 |
| [macos/ls](examples/macos/ls/README_jp.md) | — | `rake macos:single`のデモスクリプト |
| [macos/ble-subscribe](examples/macos/ble-subscribe/README_jp.md) | — | MacをBLE centralにしてperipheralのnotificationを受け取る |

どのnamespaceも同じ4ステップとそれを連結する`all`、さらに接続した実機に対して
同じことをする`device:`サブnamespaceを持ちます。

```sh
rake ios:torch:lib            # libmruby.a をクロスビルドし example の Vendor/ へ配置
rake ios:torch:gen            # project.yml から .xcodeproj を生成
rake ios:torch:build          # Simulator 向けにビルド
rake ios:torch:run            # Simulator を起動しインストールして launch
rake ios:torch:all            # 上記4つを順に実行

rake ios:torch:device:all     # 接続済み・署名済み iPhone に対する同じパイプライン
rake ios:torch:device:check   # 署名なしで generic device 向けにリンク（実機不要）

rake ios:torch:verify         # そのexampleのtest_*.rb、device linkチェック、Simulatorビルドとobserveを1回の並列実行で
```

全タスクとその説明は`rake -T`で一覧できます。

## 別リポジトリのアプリをビルドする

アプリは本リポジトリの外に置き、R2P2-darwinをプラットフォーム（bridge、vendorの
picoruby、ビルドヘルパー）としてだけ使えます。`ios:app:*`と`watchos:app:*`が
そのアプリをビルドします。呼び出し側リポジトリのRakefileが環境変数を設定し、
ここのタスクを起動します。

```sh
rake ios:app:{lib,gen,build,run,all,observe,verify}
rake ios:app:device:{lib,build,check,run,all}
rake watchos:app:{lib,gen,build,run,all,verify}
rake watchos:app:device:{lib,build,check,run,all}
```

| 変数 | 意味 |
|---|---|
| `APP_DIR` | アプリの絶対パス。`project.yml`、`app.rb`、`Sources/`を含む |
| `APP_NAME` | 短い名前。libmrubyのビルドは`build/{ios,watchos}-<name>-{sim,device}`、derived dataは`build/{ios,watchos}-<name>-app{,-device}` |
| `APP_SCHEME` | Xcodeのscheme兼target。プロジェクトは`$APP_DIR/<scheme>.xcodeproj` |
| `APP_BUNDLE` | bundle id |
| `MRUBY_CONFIG` | Simulator用`lib`のビルド設定の絶対パス |
| `MRUBY_CONFIG_DEVICE` | `device:lib`のビルド設定の絶対パス |
| `APP_GOLDEN` | `ios:app:observe`のみ。正常起動が出力する部分文字列 |
| `APP_LAUNCH_ARGS` | `ios:app:observe`と`device:run`のみ。起動するプロセスへ渡す引数（shell分割） |
| `APP_CONSOLE` | `device:run`のみ。`1`でconsole起動に`--terminate-existing`を足し、動いているものを置き換えてプロセス終了時にタスクが戻る |

タスクは必要な変数が未設定なら、その名前を出して止まります。`lib`と`device:lib`は
`libmruby.a`とpicorubyのヘッダを`$APP_DIR/Vendor`に置き、`watchos:app:device:lib`は
デバイスビルドを`arm64_32`で再アーカイブします。`gen`は`R2P2_DARWIN`に本リポジトリの
ルートを入れて`xcodegen`を走らせるので、アプリの`project.yml`はこのツリーを
`${R2P2_DARWIN}/bridge`、`${R2P2_DARWIN}/vendor/picoruby/...`、
`${R2P2_DARWIN}/build/ios-<name>-sim/include`として参照します。

アプリの`app.rb`はdispatcherを定数`App`に代入し、`vm_call`は各メソッドをそこへ送ります。

`ios:app:verify`と`watchos:app:verify`は、アプリを1回の並列実行で検証します。
`$APP_DIR`の`test_*.rb`と、順に`gen`、`device:lib`、`device:check`、`lib`、`build`を
走らせます。`ios:app:verify`は`APP_GOLDEN`が設定されていれば`ios:app:observe`も足します。

## 実機で動かす

device系タスクは自動署名でビルドします。最初の実機ビルドの前に:

1. Xcode → Settings → AccountsでTeam IDを確認します。無料のApple IDでも
   構いません（Personal Teamが割り当てられます）。
2. 対象exampleの`project.yml`の`DEVELOPMENT_TEAM: YOUR_TEAM_ID`を自分の
   Team IDに置き換えます。チーム内でbundle idが衝突する場合は
   `bundleIdPrefix`も変更します。
3. 実機側でbundle idごとに1度だけ証明書を信頼します。設定 → 一般 →
   VPNとデバイス管理 → 自分のApple ID → 信頼。

無料のPersonal Teamには2つの制限が付きます。同時にインストールできるアプリは
3つまで（インストールエラー3002が上限到達のサインで、
`xcrun devicectl device uninstall app --device <UDID> <bundle-id>`で1つ外します）、
そしてプロビジョニングが7日で失効します。加えて、`device:run`が起動する時点で
デバイスのロックは解除されている必要があります。

`device:check`は実機を一切必要としません。署名を無効にしてgeneric device向けに
リンクするので、device SDK固有の破損（SDKがunavailableとしているAPI、device用
アーカイブに欠けているport symbol）を、署名セッション抜きで炙り出せます。

## macOSホスト

macOSではpicorubyは組み込みVMではなくネイティブに動くため、ホスト側タスクは
アプリではなくバイナリを産出します。既定の設定（`r2p2-picoruby-darwin.rb`）の出力先は
`./build/host`、それ以外の設定の出力先は`./build/<設定のbasename>/host`です。

```sh
rake macos:check                                # Xcode CLT / brew openssl@3 / Swift
rake macos:build                                # ./build/host/bin/{r2p2,picoruby}（既定の設定）
rake macos:test                                 # macos:build後、閉じたTCPの相手への送信を確かめる
rake macos:run                                  # r2p2 シェル
rake macos:run APP=path/to.rb                   # Ruby ファイルを1つ実行
rake macos:single APP=examples/macos/ls/ls.rb   # スクリプトを埋め込んだ単一バイナリ
```

ここではCommand Line Toolsで十分です。Homebrewの`openssl@3`が要るのは、ホスト
ビルドがnetworking gemboxを含むためだけです。ビルド設定は`MRUBY_CONFIG`で選び
ます。`r2p2-picoruby-darwin.rb`がホストのベース、
`r2p2-picoruby-darwin-ble.rb`がpicoruby-ble、hal-ble-darwin、hal-cyw43-darwin、
picoruby-picotestを足したもの、
`r2p2-picoruby-darwin-single.rb`が`macos:single`の裏で使われ、そのバイナリは
`./build/r2p2-picoruby-darwin-single/host/bin/<name>`に出ます。BLE設定の出力先は
`./build/r2p2-picoruby-darwin-ble/host`です。

BLE設定でビルドしたバイナリは、`./build/r2p2-picoruby-darwin-ble/host/bin/picoruby`を
直接実行する形では動きません。macOSのTCCは、`NSBluetoothAlwaysUsageDescription`を
宣言したアプリバンドルからLaunchServices経由で起動されたのでないプロセスのCoreBluetooth呼び
出しを、署名済み・許可済みであっても例外なく`SIGABRT`で落とします。本リポジトリ
はバイナリを産出するところまでを担い、それをバンドル化して`open -a`で起動する
のは利用側の責務です。実例は
[stackchan-picorubyの`pc/stackchan-pico`](https://github.com/bash0C7/stackchan-picoruby/tree/main/pc/stackchan-pico)
にあります。

## ビルドの検証

安いものから順に並べます。

**`rake smoke`**は`build_config/r2p2-picoruby-host.rb`でpicorubyを
`build/r2p2-picoruby-host/host`へホストビルドし（全iOS設定が出発点とする共通の
gem集合とport chainを同じく持ちます）、`bridge/smoke_test.c`をリンクして実行
します。ブリッジと`hal-machine-darwin`に対する高速なgateです。

**`rake regress:unit`**はCIが毎push・毎pull requestで回しているタスクです。
次を並列に実行します。`examples/**/test_*.rb`と`rakelib/test_*.rb`のすべてを
CRubyで。`Tests/`を持つ`mrbgems/*/ext`（`hal-ble-darwin`）ごとの
`swift test --parallel`。ブリッジのsmoke test。`smoke:ppism`、`smoke:r2p`、`smoke:ppism_probes`
（REPLのbuildのhost版で、PerlとRuby→Perlを`perl`とCRubyの出力に突き合わせる。probeは、REPLの画面と同じく
stdoutとstderrを合わせて比べる）。
`macos:test`。BLE設定の
`macos:build`と、そのバイナリで走らせる`mrbgems/*/test/*_contract_test.rb`の
すべて。

**`rake ios:<name>:device:check`**はdevice用アプリを署名なしでリンクし、
Simulatorビルドやホストビルドでは通ってしまうdevice SDK禁止事項を捕まえます。

**`rake ios:<name>:observe`**と**`rake watchos:led:observe`**は振る舞いのgateです。
どちらも選んだSimulatorを自分で起動し、ビルド済みアプリをそこで1回
（`OBSERVE_N`で繰り返せる）起動して、runを分類します。すべてのrunがOKでなければタスクは失敗します。

- *OK* — そのexampleの期待行が出力に現れ、かつ新規クラッシュレポートが無い。
  期待行はexampleごとにRakefileの`IOS_EXAMPLES`表で宣言しています（replなら
  `parity: ALL OK`、torchなら`app.rb`が出す`torch: blinking every 0.5s`）。`watchos:led:observe`は
  watchOS Simulator上で`[WatchLEDToggle] VM opened`を期待します。torchの
  observeはアプリを`--autorun`付きで起動し、アプリは`app.rb`を起動時に実行します。
- *CRASH* — アプリのプロセス名を持つ新しい`.ips`レポート、または既知の
  クラッシュ署名が出力に現れた。
- *RUBY_ERROR* — コンソール出力にRubyのバックトレースか`vm_open returned NULL`がある。

runの結果が割れた場合、タスクはNON-DETERMINISTICとしてabortします。ビルドの
外側の何かが結果に影響しているということです。生ログは`build/observe/`に落ち、
最初のOK runはgoldenファイルとして保存され、以後のrunがdiff対象にします。

SimulatorはUDID（`SIM_UDID`。既定値はRakefile内のiPhone 16e）で固定し、コンテナ状態をrun
間で統制された変数に保ちます。消去や再作成はしないでください。そのUDIDが手元に
無い場合は最初に利用可能なiPhone Simulatorが使われ、警告が出ます。

**`rake determinism:ios:repl`**は同じ問いをビルド側から攻めます。`ios-repl`の
`libmruby.a`をクリーンビルドで2回作り、アーカイブから展開したメンバのハッシュを
比較します（コードに関係なく毎回変わる`ar`ヘッダのタイムスタンプは無視）。
ハッシュが一致すれば、同じ入力が本当に同じオブジェクトを産んだということです。

**`rake <example>:verify`**は1つのexampleを1回の並列実行で検証します。そのexampleの
`test_*.rb`、device linkチェック、Simulatorビルド、observeを走らせます。各example
namespace（`ios:repl`、`ios:vperiph`、`ios:torch`、`ios:tiltsynth`、`ios:net`、
`watchos:led`）にあります。

**`rake regress`**は、別プロセスのstepを1回の並列実行で回す全体の横断確認です。
`regress:unit`のstepと、各exampleについて`gen`、`device:lib`、`device:check`、
`lib`、`build`、`observe`をこの順に走らせます（`observe`はobserveタスクを持つ
exampleだけ）。mrubyのビルドは1つずつ、`xcodebuild`のstepは同時に最大2つ、
watchOSのobserveは1つずつ走り、それ以外は並行して走ります。iPhoneのobserveは、
`SIM_SLOTS`台のSimulatorで並行して走ります。`SIM_SLOTS`の既定値は、CPUコア数の半分と、
搭載メモリを4GiBで割った数の小さいほうです（iPhoneのobserveの本数が上限）。2台目からは、
固定したSimulatorと同じ機種とOSで`r2p2-observe-<n>`を作って起動し、終了時に消します。
Ctrl-CやTERMで止めたときも、走っているstepを止め、残りを`SKIP`にしてから消します。
killされた実行が残したSimulatorは`rake regress:clean_sims`で消せます。各stepは`PASS`、`FAIL`、`SKIP`のいずれかを所要時間とともに
表示します。`lib`は`device:check`の成否にかかわらず、その終了後に始まります。それ以外の
stepが失敗すると、そのexampleの後続stepは`SKIP`になります。step単位のlogは
`build/regress/<step>.log`です。最後に
`N/M passed in Xs`を出力し、失敗またはskipされたstepがあれば失敗で終わります。
`rake regress:device`は全exampleの`gen`、`device:lib`、`device:check`を、
`rake regress:sim`は`gen`、`lib`、`build`、`observe`を走らせます。
`EXAMPLE=ios:torch rake regress:one`は1つのexampleの全stepを走らせます。
`.github/workflows/regression.yml`は同じ
taskをexampleごとに並列で回します（週次 + 手動）。matrixは`rake regress:examples`から
組み立てるので、Rakefileにexampleを足せばworkflowを触らずCIにも載ります。

## 全体の組み立て

```
examples/ios/<name>/Sources/*.swift          SwiftUI
        │  bridging header
        ▼
bridge/picoruby_bridge.c                     C ブリッジ
        │
        ▼
Vendor/lib/libmruby.a                        prism コンパイラ + mruby VM。
                                             build_config/r2p2-picoruby-<target>.rb が
                                             vendor/picoruby からクロスビルド
```

ブリッジは2つの形を提供し、各exampleはどちらか一方を使います。

- `repl_eval(src)`は新しいVMを開き、`src`をコンパイル・実行し、捕捉した
  stdoutとstderr（コンパイル診断と未捕捉例外のバックトレースを含む）をmalloc済み
  文字列で返します。解放は呼び出し側の責務です。`repl`exampleがこれを使い、
  評価ごとにクリーンなVMが1つ立ちます。
- `vm_open` / `vm_call` / `vm_close`は永続VMを持ちます。`vm_open`が同梱の
  `app.rb`をコンパイル・実行し、`app.rb`はRubyの定数`App`を代入します。
  `vm_call`はそのオブジェクトのメソッドを呼び、そのメソッドがprintした内容を
  返します。他のexampleはすべてこちらです。各`vm_call`はmrubyのtask内で
  dispatchされるため、RubyコードはVM自身のイベントキューでblockできます。VMに
  触れるのは生存期間を通じて単一のownerスレッドだけです。
- `vm_call`は自分のtaskが済んだ時点で戻ります。Rubyが`Task.new`で始めたtaskは、
  呼び出しの後も生き続けます。`vm_pump`は、そうしたtaskを呼び出しの合間に最大8ms
  進め、待っているtaskのためにschedulerの時計も進めます。生きているtaskが残って
  いれば1、無ければ0を返します。taskを始めるアプリは、VMのownerスレッドから数ms
  ごとに`vm_pump`を呼びます。

`bridge/task_hal_ios.c`はiOSとwatchOS向けのmruby task scheduler HALです。この
2つには使えるSIGALRMタイマーが無いのでpollingで代替します。Rubyの`sleep_ms`が
実機で実時間だけ待つのは、これのおかげです。

gemは静的リンクされます。ビルド設定が挙げたmrbgemはすべて`libmruby.a`に
コンパイルされ、実行時に取得されるものはありません。`picoruby-*`gemのC側はVMが
開くときに登録されますが、Ruby側はpicogemとして`require`時にロードされます。
BLE系exampleの`app.rb`が`BLE`をサブクラス化する前に`require "ble"`から始まるのは
そのためです。あるクラスをexampleで使えるようにするには、そのgemをそのexampleの
ビルド設定に足します。

### gem集合は2種類

**フルREPL** — `mruby-posix` + `core` + `stdlib` + `shell`のgembox。Rubyの表面を
すべて使えますが、リンクは大きくなります。`repl`と`networking`が使います
（socket / mbedtls / rngの各gemがPOSIX前提の分岐を持つため）。

**縮小版** — `conf.picoruby` + `mruby-compiler` + `picoruby-machine`のみで
gemboxなし。`puts`と`print`のあるコアRubyですが`stdlib`が無く、`defined?`・
`String#ord`・`String#%`は使えません。`virtual-peripheral`、`iphone-torch`、
`tilt-synth`、watchOS exampleが使います。

ビルド設定はexampleごとに独立しているので、縮小版で足りないexampleは自分の設定に
gemを足します。`virtual-peripheral`で`Array#pack`が使えて
`iphone-torch`では使えないのはそのためです。exampleに新しいRubyを載せるときは、
実機で頼る前に`rake smoke`のホストビルドで試してください。

### ホットなメソッドを事前コンパイルする

ここまではすべてインタプリタ実行です。起動時にprismが`app.rb`をコンパイルし、VMが
それを走らせます。割に合うだけホットなメソッドは、代わりにビルド前にネイティブ
コードへコンパイルできます。matzのspinel AOTコンパイラでコンパイルし、
[spinel-mrbgem](https://github.com/bash0C7/spinel-mrbgem)でPicoRubyのmrbgemに包んで、他のgemと
同じようにリンクします。

カーネルは`def self.`メソッドを持つモジュールで、各メソッドは`def`の上のインラインの
`#:` RBSコメントで型を付けます。`.rbs`のサイドカーはありません。インタプリタ版はA/Bの
ベースラインとしてツリーに残り、ネイティブ版は`Module.method`（repl exampleでは
`BenchTick.tick`）で呼びます。full-mruby VMでは生成されたgemがVMを開くときに
登録されるので、足すべき`require`はありません。

[repl example](examples/ios/repl/README_jp.md#aotとインタプリタ)に実証済みの
ベンチカーネルが`aot-kernel/`以下に入っています。物理のiPhone 16eでは、1回の
呼び出しに十分な計算を寄せて境界を越えるコストが薄まると、ネイティブ版がインタ
プリタの約50倍に達します。

生成されるgemはツリーに入っていません。ビルド前にRubyのソースから再生成します。
`vendor/picoruby`をvendorせずfetchするのと同じ扱いです。`rake aot:regen`は、カーネル
ファイルのトップレベルのモジュールにある`def self.`メソッドをすべて、spinel-mrbgemの
`spinel-mrbgem.rb`へ渡します。生成されたgemはカーネルとspinel-mrbgemのコピーを持ち、
libmrubyをビルドするときに、そのビルドのCコンパイラでspinelをもう一度走らせます。
そのためlibmrubyのビルドにもspinelが要り、`rakelib/aot.rake`は環境が別のものを指して
いなければ`SPINEL`を`build/aot/spinel/bin/spinel`にします。各gemはspinelのランタイムの
封印したコピーを自前で持つので、1回のビルドで複数のgemをリンクできます。
これを自分のメソッドに適用する手順は`aot-embed` skill（`.claude/skills/aot-embed/`）にあります。

全AOTカーネルが検証済みのspinel/spinel-mrbgem commitの組は`.github/aot-pins.yml`に
pinされ、`rake aot:refresh`（CIも同じタスクを実行）で強制されます。このpinの
更新・不通時の調査は`aot-pin-refresh` skill（`.claude/skills/aot-pin-refresh/`）
の役割です。

## vendorの取得元

既定の取得元は[picoruby/picoruby](https://github.com/picoruby/picoruby)の
`master`ブランチです。`PICORUBY_REPO`と`PICORUBY_REF`は、vendorツリー全体を
任意のリポジトリ、ブランチ、tag、commitへ向けます。特定のrefに固定する規則は
ここにはありません。

## ディレクトリ構成

```
R2P2-darwin/
  Rakefile               check / setup / refresh / smoke / regress:* /
                         ios:<example>:* / watchos:<example>:* /
                         ios:app:* / watchos:app:* / determinism:* /
                         clean / clobber
  rakelib/macos.rake     macos:check / macos:build / macos:test / macos:run / macos:single
  build_config/
    r2p2-picoruby-ios-<example>-{sim,device}.rb     example ごとの iOS クロスビルド
    r2p2-picoruby-watchos-<example>-{sim,device}.rb watchOS クロスビルド
    recompile_arm64_32.rb                           Apple Watch 向け arm64_32 再アーカイブ
    r2p2-picoruby-darwin{,-ble,-single}.rb          macOS ホストビルド
    r2p2-picoruby-host.rb                           `rake smoke` が使うホストビルド
    r2p2-picoruby-ios-{rng,mbedtls,io-console}-sim.rb
                                                    単一 gem の検証用
                                                    （rake タスク無し。下記参照）
  mrbgems/               hal-{machine,socket,ble,cyw43}-darwin: picoruby gem の Apple 向け port
  bridge/                picoruby_bridge.{c,h}, task_hal_ios.c, smoke_test.c
  examples/
    ios/<name>/          SwiftUI アプリ + app.rb（必要なら example 専用 gem）
    watchos/<name>/      SwiftUIアプリ + app.rb、watch単体
    macos/ls/            rake macos:single のデモスクリプト
    macos/ble-subscribe/ peripheralのnotificationを受け取るBLE central
  vendor/picoruby/       rake setup が取得（gitignore 対象）
  build/                 全ビルド出力、MRUBY_BUILD_DIR（gitignore 対象）
```

単一gemの検証用設定3つは、素のVMにちょうど1つのgemを足してクロスビルドし、その
gemのportがiOS SDK向けに単独でコンパイル・リンクできることを確認します。
rakeタスクは持たないので、各`:lib`タスクと同じやり方でvendorツリーを直接叩きます。

```sh
cd vendor/picoruby
MRUBY_BUILD_DIR=../../build \
MRUBY_CONFIG=$(cd ../.. && pwd)/build_config/r2p2-picoruby-ios-rng-sim.rb \
  rake
```

## 検証済み環境

| | 検証したバージョン |
|---|---|
| macOS | 27.2 |
| Xcode | 27.2 (27B52) |
| Ruby | 4.0.5 |

実機ビルドは物理iPhone（`arm64`）とApple Watch（`arm64_32`）に対して、無料の
Apple ID Personal Teamで署名して実行を確認しています。

## ライセンス

[MIT](LICENSE)
