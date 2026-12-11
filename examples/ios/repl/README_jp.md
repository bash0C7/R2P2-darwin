# repl — デバイス上でRubyを評価する

English: [README.md](README.md)

テキストエディタとRunボタンと出力ビューを持つSwiftUIアプリ（`PicoRubyRunner`）
です。打ち込んだRubyがそのままデバイス上でコンパイル・実行され、捕捉した出力が
画面に返ってきます。

これが入口となるexampleです。素の`ios:*` rakeタスクは`ios:repl:*`のエイリアス
なので、`rake ios`はこのアプリをビルドして起動します。

## しくみ

同梱の`.rb`はありません。Rubyは実行時に打ち込むものです。クロスビルドした
`libmruby.a`はprismコンパイラをVM内に抱えているので、ソースはMac上で事前に
ではなく、デバイス自身の上でコンパイルされます。

Run 1回がブリッジ呼び出し1回に対応します。

```
ContentView（TextEditor + Run）
        │  repl_eval(source)                  bridge/picoruby_bridge.c
        ▼
  使い捨ての新しい PicoRuby VM                prism がソースをコンパイルし VM が実行
        │  捕捉した stdout + stderr           未捕捉例外はアプリを落とさず
        ▼                                     バックトレースとして印字される
  出力ビューに表示される String
```

- `repl_eval(const char *src)`（宣言は`../../../bridge/picoruby_bridge.h`）は
  新しいVMを開き、`src`をコンパイル・実行し、stdoutとstderrに書かれたすべて
  （コンパイル診断と未捕捉例外のバックトレースを含む）をmalloc済み文字列で
  返します。解放は呼び出し側の責務です。
- 出力の捕捉は、呼び出しの間だけファイルディスクリプタ1と2を一時ファイルへ
  リダイレクトする方式です。したがってRubyレベルの`print`だけでなく、VMやC gem
  が書いたものも捕まります。
- Runごとに新しいVMなので、評価は毎回まっさらな状態から始まります。VMのヒープは
  呼び出しごとに確保され、戻るときに丸ごと解放されます。
- `ContentView.run()`はこれをバックグラウンドスレッドで呼び、返った文字列を
  解放します。NULLが返った場合（確保失敗またはVM初期化失敗）は
  `(VM failed to start)`と表示します。

エディタの初期値は、インタプリタのカーネル、そのAOTビルド、GPUカーネルを比較する
ベンチマークのスニペットで、3つが一致すると`parity: ALL OK`を出力します。
アプリは起動時（と言語・パーサの切り替え時）にこれを実行するので、起動しただけで結果が出ており、
`rake ios:repl:observe`は起動時のコンソール出力から`parity: ALL OK`を確認します。

## ファイル

VM・Cブリッジ・ビルド設定はリポジトリのルート（`../../../bridge`、
`../../../build_config`）にあります。このディレクトリにあるのはアプリだけです。

- `Sources/App.swift` — `@main`のエントリポイント。`WindowGroup`が1つ。
- `Sources/ContentView.swift` — エディタ・Runボタン・出力ビュー。`repl_eval`を呼ぶ。
- `Sources/PicoRubyRunner-Bridging-Header.h` — CブリッジをSwiftへ公開する。
- `Sources/RakeSource.swift` — Rakefileを`PicorakeRepl`で走らせるRubyを組む
  （[Rakefile（picorake）](#rakefilepicorake)を参照）。
- `Resources/app_rakefile.rb` — Rakeの画面の最初のRakefile（アプリ内用。リポジトリの`Rakefile`とは別物。下を参照）。
- `picoruby-picorake_repl/` — Rakeの画面の裏にあるexample専用gem。
- `project.yml` — xcodegenのプロジェクト定義。ブリッジのソースをコンパイルし、
  `Vendor/lib`に配置された`libmruby.a`へ`-lmruby`でリンクする。
- `aot-kernel/bench_tick.rb` — AOTカーネル。モジュール`BenchTick`が`def self.tick`を
  1つ持ち、型はインラインの`#:` RBSコメントで付けます（`.rbs`のサイドカーはありません）。
  [AOTネイティブカーネル](#aotネイティブカーネル)を参照。
- `picoruby-bench_tick/` — 生成されるmrbgem。リポジトリには入っていません。
  gitignoreしてあり、`aot-kernel/`から再生成します。

`Vendor/`は`rake ios:lib`が生成するもので、ソースディレクトリではありません。

## ビルドと実行

### Simulator

```sh
rake ios          # lib -> gen -> build -> run
```

式を打ち込んでRunを押します。

### 実機

最初の実機ビルドの前に、`project.yml`の`DEVELOPMENT_TEAM: YOUR_TEAM_ID`を自分の
Team IDに置き換えてください。詳細は
[実機で動かす](../../../README_jp.md#実機で動かす)を参照。

```sh
rake ios:device:all
```

### Mac（Mac Catalyst）

同じiPad用のSwiftUIのコードを、Mac Catalystで本物のmacOSアプリとしてbuildします。
XcodeにApple IDが無くても、ad-hoc署名（Sign to Run Locally）で起動できます。

```sh
rake ios:repl:mac:all                         # mac:lib -> gen -> mac:build -> mac:run
APP_LAUNCH_ARGS=--perl rake ios:repl:mac:run  # Perlで起動
```

勘所:

- **Designed for iPadではなくCatalystにした理由。** Designed for iPadはiOS（iphoneos）の
  buildをそのままMacで動かす方式で、teamの署名が要ります。XcodeのSettings → Accountsに
  Apple IDが無いと`No Accounts`で止まり、ad-hoc署名は
  `Ad Hoc code signing is not allowed with SDK 'iOS …'`で拒否されます。署名なしでbuildして
  後からad-hoc署名し、`X.app/Wrapper/X.app` + `WrappedBundle`の形に包んでも、`open`は
  LaunchServicesのerror -10673で起動を拒否します。Catalystの成果物はmacOSのappなので、この制約がありません。
- **libmrubyはCatalyst専用です。** `build_config/r2p2-picoruby-ios-repl-catalyst.rb`が
  macOSのSDKに対して`-target arm64-apple-ios17.0-macabi`でcompileします。gemとdefineは
  実機用と同じです。置き場所は`Vendor-catalyst/`で、`project.yml`が
  `LIBRARY_SEARCH_PATHS[sdk=macosx*]`でmacosxのSDKのときだけそこを見ます。そのため
  Simulator用・実機用が取り合う`Vendor/lib`には触れません。
- **libの種類はplatformで見分けます。** どれもarm64なので`lipo -info`では区別できません。
  objectの`LC_BUILD_VERSION`の`platform`を見ます（`2`が実機、`6`がCatalyst、`7`がSimulator）:
  `ar -x <libmruby.a> <obj>.o && otool -l <obj>.o | grep -A3 LC_BUILD_VERSION`
- **destinationは`platform=macOS,arch=arm64,variant=Mac Catalyst`です。**
  `-showdestinations`が出す`variant:Designed for [iPad,iPhone]`のような角括弧つきの名前は、
  `-destination`に渡すと解釈に失敗します。
- **Catalystのappは`kill`（TERM）では終わりません。** 端末から起動したものは⌘Qで終えるか、
  pidを指定して`kill -9`します。
- **Macでも画面はiPadの幅（regular）になります。** 左にエディタ、右に出力とRubyが並びます。
  コードの文字の大きさは、メニューバーのView → Bigger Text（⌘+）/ Smaller Text（⌘-）/
  Actual Size（⌘0）で変えます。大きさは`@AppStorage`に残ります。
- **出力は標準出力にも出ます。** `ContentView.run()`は結果を`print`するので、
  `Contents/MacOS/PicoRubyRunner --perl`を直接起動すれば、画面を見ずに結果を確かめられます。
- **`Sources/`にSwiftのfileを足したら`rake ios:repl:gen`をやり直します。**
  xcodegenは生成時に`Sources/`を見るので、足しただけでは`cannot find … in scope`になります。

## 画面

<img src="screenshots/iphone-perl.png" alt="iPhoneのPerl。プログラムの出力と、切り替えの裏に変換後のRuby" width="200"> <img src="screenshots/iphone-aot.png" alt="iPhoneのPerl AOT。fib(32)をインタプリタとネイティブで走らせて7.2倍" width="200"> <img src="screenshots/iphone-rake.png" alt="iPhoneのRake。アプリ内のRakefileのタスクをpicorakeが一覧する" width="200"> <img src="screenshots/iphone-r2p.png" alt="iPhoneのRuby→Perl。この端末で変換して、Rubyを実行した出力を出す" width="200">

<img src="screenshots/ipad-aot.png" alt="iPadのPerl AOT。左にエディタ、右に出力" width="500">

<img src="screenshots/ipad-r2p.png" alt="iPadのRuby→Perl。エディタ、出力、変換したPerlを並べる" width="500">

- 上の真ん中でRuby / Perl / Perl AOT / Ruby→Perl / Rakeを切り替えます。PerlとPerl AOTのときはパーサ
  （descent / racc / lrama）のメニューが出ます。iPadとMacでは右上、iPhoneでは5つの言語で
  上の幅が埋まるので、下のRunの隣です（iPhoneではPerl AOTを「AOT」、Ruby→Perlを「→Perl」と短く出します）。切り替えると実行し直します。
- Runは⌘Rでも押せます（iPadのハードウェアキーボードとMac）。
- 結果は「Output」（プログラムが出したもの）と、変換後のコード（PerlならなったRuby、
  Ruby→PerlならなったPerl）に分けて出します。iPhoneでは欄の上の切り替えで、iPadとMacでは上下に並べて見せます。
  切り分けは`Ppism.demo`の`# Output` / `# Ruby (<parser>)`の行と、`Ppism::RubyToPerl.demo`の
  `# Perl (ruby_to_perl)` / `# Output`の行で行います（`Sources/DemoOutput.swift`、テストは`ruby test_demo_output.rb`）。
- Outputの右上に、実行にかかった時間と成否（`parse error:`、`not converted:`、`picorake aborted!`、VMが起動しないときは赤）を出します。
- Rubyは折り返さず、横にスクロールします。

## Rakefile（picorake）

Rakefileは2種類あり、混ぜません。

| | 開発・ビルド用 | アプリ内用 |
|---|---|---|
| ファイル | リポジトリ直下の`Rakefile`と`rakelib/*.rake` | `examples/ios/repl/Resources/app_rakefile.rb` |
| 何をするか | libmrubyのcross-build、Xcodeのbuild、observe、smoke | Rakeの画面で走らせる見本 |
| 誰が読むか | MacのCRubyの`rake` | iPhoneの中のpicorake（`picoruby-picorake_repl`） |

アプリ内用は`Rakefile`という名前にしません（そのdirで`rake`を打ったときに開発用と取り違えるため）。
開発用からアプリ内用を読むのは、ホストで同じ文面を確かめる`smoke:picorake`だけです。

Rakeの画面は、Rakefileを[picorake](https://github.com/bash0C7/picorake)（PicoRubyで
Rakefileを読むタスクランナー）で走らせます。エディタの上の欄は`picorake`のコマンド行の
続きです（空なら`default`。`-n`、`-T`、`NAME=VALUE`、`task[arg,...]`はpicorakeのとおり）。
Runすると、端末で打ったときのように出します。

```
$ picorake -T          descのあるタスクの一覧
$ picorake -n 引数     タスクが走る順
$ picorake 引数        実行
```

引数に`-T`か`-n`があるときは、そのコマンドだけを1回走らせます。
`rake ios:repl:observe_rake`は`--rake`で起動し、この画面から始めます。

- build_configは`picorake-cli`（と核のgem `picorake`）をGitHubから`checksum_hash`で
  commitを固定して取り込みます。`picorake-spawn`と`picorake-bin`は入れません。
  iOSのアプリはプロセスを起こせず、`picorake-bin`はcross buildでは作れないhostの実行ファイルを作るためです。
- `sh`は`sh cannot run on iOS`で失敗し、picorakeは`picorake aborted!`で止まります。
  Rubyで書いたタスクは動き、見本のように`Ppism.run`でPerlも動きます。
- Rakefileは`<アプリのtmp>/picorake/Rakefile`に書かれ、picorakeはそのdirで走るので、
  `file`タスクはそこで時刻を比べます。ファイルはRunをまたいで残るので、見本を2回Runすると
  2回目は`hello.txt`を飛ばします。
- `rake smoke:picorake`は、見本とほかのRakefileを、ホストの双子build
  （`build_config/r2p2-picoruby-host-ppism.rb`）の同じ`repl_eval`で走らせます。
  `rakelib/picorake_source.rb`は`RakeSource.swift`と同じRubyを組み、
  `rakelib/test_picorake_source.rb`が両者の一致を確かめます。

## AOTネイティブカーネル

インタプリタと並べて、このexampleはRubyのメソッドを1つ、ビルドより前にネイティブ
コードへコンパイルしたものとして走らせます。両者をベンチマークで突き合わせるため
です。`BenchTick.tick(seed, n)`（`aot-kernel/bench_tick.rb`）をmatzの
[spinel](https://github.com/matz/spinel)がコンパイルし、
[spinel-mrbgem](https://github.com/bash0C7/spinel-mrbgem)が`picoruby-bench_tick` mrbgemに
包みます。seedのインタプリタ版は`bench_tick_rb`です。

`Sources/ContentView.swift`のseedはまずインタプリタ版とネイティブ版の結果が一致
することを確かめ、それから呼び出し1回あたりのバッチ長`n`をスイープします。物理の
iPhone 16eでは、1回の呼び出しに十分な計算を寄せてVM境界を越えるコスト（ディスパッチ、
引数検査、spinelの`setjmp`）が薄まると、ネイティブ版が約50倍に達します。インタプリタ
版はスイープを通してほぼ横ばいです。

### gemを再生成する

`picoruby-bench_tick/`は**リポジトリに入っていません**。gitignoreしてあり、カーネルの
ソースから再生成します。`vendor/picoruby`をvendorせずfetchするのと同じ扱いです。
spinelとspinel-mrbgemのバージョンが同じなら生成は決定論的なので、このgemはソースではなく
ビルド生成物です。

spinelとspinel-mrbgemは外部ツールで、コンパイラを探すのと同じ要領で場所を渡します。
`rake aot:setup`が両方のpinしたcommitだけを`build/aot`へ浅くfetchし、`rake aot:regen`が
カーネルファイルのトップレベルのモジュールにある`def self.`をすべてエントリとして
spinel-mrbgemへ渡します。手で行うなら次のとおりです。

```sh
cd examples/ios/repl/aot-kernel
SPINEL=/path/to/spinel/bin/spinel \
  ruby /path/to/spinel-mrbgem/spinel-mrbgem.rb bench_tick.rb BenchTick.tick -o bench_tick -d ..
#   -> ../picoruby-bench_tick/
```

生成されたgemはカーネルとspinel-mrbgemのコピーを持ち、libmrubyをビルドするときに、そのビルドの
Cコンパイラでspinelをもう一度走らせます。そのためlibmrubyのビルドにもspinelが要り、
`rakelib/aot.rake`は環境が別のものを指していなければ`SPINEL`を
`build/aot/spinel/bin/spinel`にします。各gemはspinelのランタイムの封印したコピーを
自前で持つので、ビルドは複数のgemをリンクできます（このアプリは`picoruby-bench_tick`と
`picoruby-fib_pl`をリンクします）。

`rake ios:repl:lib`はビルド設定の`conf.gem` 1行でこのgemをリンクするので、gemは
`ios:repl:lib`、`ios:repl:device:lib`、`ios:repl:mac:lib`の前に作ります。適用と組み込みの完全な手順は、自分のメソッドに適用する
やり方も含めて`aot-embed` skill（`.claude/skills/aot-embed/`）にあります。

## Perl AOT

Perlのプログラムを、ビルドの前にppismでRubyにし、spinelでネイティブにしてアプリに焼き込みます。
画面のPerl AOTは、焼き込んだPerlを、インタプリタ（mruby-ppismがRubyにして同じVMで実行）と
AOTの両方で走らせ、出力と時間を並べます。2つの出力が一致すると`parity: OK`を出します。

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

（数字はMacのhostで`rake smoke:ppism_aot`を回したもの）

- 正本は`aot-kernel/fib.pl`だけです。mruby_plの`tools/aot.rb kernel`が
  `build/aot/ppism/repl/fib_pl.rb`（モジュール`FibPl`。`.rbs`は書きません）を書き、spinel-mrbgemが`picoruby-fib_pl/`
  （gitignoreした生成物）にします。`rake ios:repl:lib`（`device:lib`、`mac:lib`も）がこれを先に作ります。
- gemが公開するのは2つだけです。`FibPl.run`はPerlのプログラム全体を走らせて出力をStringで返し、
  `FibPl.source`は元のPerlを返します。インタプリタには`FibPl.source`を渡すので、2つは必ず同じPerlを走らせます。
- エディタに出るのは焼き込んだPerlで、書き換えられません（書き換えてもAOTの側は変わらないため）。
- AOTになるのはビルドの時に焼き込んだPerlだけで、spinelが通るものに限ります。
- REPLが送るRubyは`Sources/AotSource.swift`が作ります（`rakelib/aot_source.rb`と同じもの。
  テストは`ruby rakelib/test_aot_source.rb`）。
- Simulatorを使わずに確かめるには`rake smoke:ppism_aot`、Simulatorでは`rake ios:repl:observe_aot`
  （`--aot`で起動して`parity: OK`を待つ）。起動引数`--aot`でPerl AOTから始まります。
- mruby_plの`Ppism.capture`と`tools/aot.rb kernel`を使うので、`PPISM_DIR`はそれを含むmruby_plを指します。

## Ruby → Perl

アプリには、mruby_plの`mruby-prism-ast`と`mruby-ppism-r2p`も入っています。
Ruby→Perlの画面は、エディタのRubyをこの端末の上でPerlに変換し、そのPerlと、Rubyを実行した出力を並べます
（ホストのCRubyと同じ変換で、同じPerlが出ます）。
出力の最後の行は往復の結果です。変換したPerlをppismでRubyに戻して実行し、元のRubyと同じ出力なら
`round trip (Perl -> ppism -> Ruby): OK`と出します（端末にperlは無いので、Perlの正しさはこれで確かめます）。起動引数`--r2p`でRuby→Perlから始まります。
Rubyの画面からも呼べます。

```ruby
puts Ppism::RubyToPerl.convert("[1, 2, 3].each { |x| puts x * 2 }")
PrismAST.parse("1 + 2").value.statements.body[0].name   # => :+（prismの木）
```

- `PrismAST.parse`は、PicoRubyのコンパイラが使っているprismの木を、CRubyのprism gemと同じクラスで返します。
  一番上の名前は`Prism`ではなく`PrismAST`です（`Prism`はPicoRubyのpicoruby-prismが使う名前のため）。
- Simulatorを使わずに確かめるには`rake smoke:r2p`。mruby_plの`test/r2p/fixtures/*.rb`を
  `Ppism::RubyToPerl.demo`でrepl_evalに通し、PerlとRubyの出力がCRubyと同じになるかを比べます。
  Simulatorでは`rake ios:repl:observe_r2p`。estalloc（iOSと同じ）で、木が使うメモリも表示します
  （431バイトのRubyで約15KB）。
- gemはどちらも`PPISM_DIR`の隣（mruby_plのチェックアウト）から組み込みます。

## 使えるRubyの範囲

このexampleは`build_config/r2p2-picoruby-ios-repl-{sim,device}.rb`がフルREPLの
gem集合でビルドします。`core`と`stdlib`の表面がすべて揃っており、本リポジトリの
exampleの中では最も広い範囲です。

gemboxは`mruby-posix` + `core` + `stdlib` + `shell`。networkingは入っていません。
RubyからHTTPとTLSを使う話は、この同じgem集合の上にsocketとmbedTLSのスタックを
リンクする[networking example](../networking/README_jp.md)にあります。
