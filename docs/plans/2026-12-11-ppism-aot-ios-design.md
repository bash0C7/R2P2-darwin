# ppism の AOT を iOS の REPL に載せる — 設計

## 目的

Perl のプログラムを ppism で Ruby にし、spinel でネイティブにして、iOS の REPL アプリ
（`examples/ios/repl`、PicoRubyRunner）から呼べるようにする。Kanagawa.pm #1（2027-02-06）で
「Perl が iPhone でネイティブ速度で動く」を見せるのが狙い。

見せたいもの: Perl の `fib(32)` を、REPL の中で

1. インタプリタ（picoruby-ppism が Ruby にして、同じ VM で実行）
2. AOT（ビルド時に ppism → spinel → suppify でネイティブにしたもの）

の両方で走らせ、出力が一致することと、かかった時間の差を出す。

## 既にあるもの

- mruby_pl `tools/aot.rb`: `Aot.source` が Runtime を埋め込んだ1枚の Ruby を作り、spinel で
  実行ファイルにする（Mac の上での perl / mruby / spinel の比較、`picorake aot:bench`）。
- R2P2-darwin の AOT カーネル: `examples/ios/repl/aot-kernel/bench_tick.{rb,rbs}` を
  suppify が `picoruby-bench_tick` mrbgem（生成物、gitignore）にし、build_config の
  `conf.gem` 1行で libmruby にリンクする。pin は `.github/aot-pins.yml`、手順は `rakelib/aot.rake`。

## suppify の制約（spike で確かめたこと）

- 書き出すのは**公開のトップレベルメソッドだけ**。引数と戻り値は Integer / Float / String /
  Symbol / bool / nil。各メソッドに `.rbs` の型が要る。非公開（`private`）のメソッドは型が要らない。
- **トップレベルの文はライブラリのロード時（gem の init、つまり VM を開くたび）に1回走る。**
  ppism の出力をそのまま渡すと、アプリが VM を開くたびに Perl のプログラムが走ってしまう。
- spinel では、グローバル変数の文字列への `<<` が効かない（`$b = +""; $b << "w"` のあとも空）。
  `+=` は効く。リテラルの `""` は凍っていて `<<` すると `can't modify frozen String` になる。

spike（`ppism → 手書きの包み → suppify -t c → C から呼ぶ`）で、fib.pl が `2178309\n` を返し、
2回目の呼び出しでも同じ値になることを Mac の上で確かめた。

## やり方の候補

| 候補 | 中身 | 判断 |
|---|---|---|
| A. 実行ファイルを丸ごと | `Aot.build` の実行ファイルをアプリに同梱して起動 | iOS ではアプリから別の実行ファイルを起動できない。不可 |
| B. Perl のサブを1つだけ AOT | `sub fib` を `fib(Integer) -> Integer` として書き出す | Perl の値は Integer に収まらない（Runtime.add は大きいと浮動小数点に移る）。ppism のサブは `*_args` を取るので、型の付いた包みを手で書くことになり、Perl のプログラムではなく Ruby の関数を見せることになる |
| **C. プログラムを丸ごと1つの関数に** | Perl のプログラム全体を `fib_pl() -> String`（出力を返す）として書き出す | **これを選ぶ**。どんな Perl のプログラムでも同じ形で載る。出力の一致がそのまま「同じ Perl が同じ結果」の検証になる |

## 生成物の流れ

```
examples/ios/repl/aot-kernel/fib.pl                         (正本。commit する)
   │  ruby $PPISM_DIR/../tools/aot.rb kernel fib.pl <dir>     (mruby_pl の Aot.kernel)
   ▼
build/aot/ppism/repl/fib_pl.{rb,rbs}                        (生成物。build/ の下)
   │  suppify -t picoruby（spinel を通す）                    (rakelib/aot.rake)
   ▼
examples/ios/repl/picoruby-fib_pl/                          (mrbgem。gitignore)
   │  build_config の conf.gem 1行（sim / device / catalyst）
   ▼
libmruby.a  → REPL のトップレベルに fib_pl / fib_pl_source が生える
```

`Aot.kernel(perl, name)` が作る Ruby の形:

```ruby
module Ppism
end
private                       # ここから下は書き出さない（型が要らない）
def ppism_write(s)            # Runtime の Kernel.print はすべてここに来る
  $ppism_aot_out += s
end
<Runtime（5*_runtime*.rb）>
<Perl のサブ（ppism が出した def）と class / module>
def ppism_aot_main            # Perl のメインの文
  ...
end
public
def fib_pl                    # () -> String: 走らせて出力を返す
  $ppism_aot_out = ""
  Ppism::Runtime.reset
  ppism_aot_main
  $ppism_aot_out
end
def fib_pl_source             # () -> String: 元の Perl
  "..."
end
```

ppism の出力の最上位の文を CRuby の Prism で分け、`def` / `class` / `module` は最上位に残し、
それ以外を `ppism_aot_main` に入れる。

## REPL からの呼び方

- インタプリタ側: mruby_pl に `Ppism.capture(src, parser:)` を足す（出力を表示せず String で返す）。
  Runtime の `out` が今はすべて `Kernel.print` に出しているので、取り込み中だけバッファに入れる。
- AOT 側: `fib_pl` を呼ぶ。Perl のテキストは `fib_pl_source` で取る（ネイティブに焼いたものと
  インタプリタに渡すものが同じであることを、正本を1つにして保証する）。

REPL が送る Ruby（Swift の `AotSource` と rake の `rakelib/aot_source.rb` が同じものを作る。
`PerlSource` / `ppism_source.rb` と同じく、テストで一致を確かめる）:

```ruby
src = fib_pl_source
t = Time.now.to_f
interp = Ppism.capture(src, parser: :lrama)
ti = Time.now.to_f - t
t = Time.now.to_f
aot = fib_pl
ta = Time.now.to_f - t
puts "== ppism (interpreter, lrama) =="
print interp
puts "time: #{ti.round(3)}s"
puts "== ppism + spinel (AOT, native) =="
print aot
puts "time: #{ta.round(3)}s"
puts interp == aot ? "parity: OK" : "parity: MISMATCH"
puts "speedup: #{(ti / ta).round(1)}x" if ta > 0
```

## デモで見せる画面

- 上の切り替えを Ruby / Perl / **Perl AOT** の3つにする。
- Perl AOT のときのエディタは、アプリに焼き込んだ Perl（`fib_pl_source`）を表示する。
  焼き込んだプログラムは書き換えても AOT 側に反映されないので、**読むだけ**にする。
- Run で上の比較を走らせ、Output に2つの結果・時間・`parity: OK`・倍率を出す。
  パーサの選択（descent / racc / lrama）はインタプリタ側に効く。
- 起動引数 `--aot` で Perl AOT から始める（`observe` と登壇のため）。

## 制約

- AOT で走るのはビルド時に焼き込んだ Perl だけ。REPL で書いた Perl は AOT にならない。
- spinel が通る Perl だけが AOT になる（ppism の Runtime のうち spinel が扱えない所を使う
  プログラムは suppify の段で落ちる）。まずは fib だけを対象にする。
- 標準エラー出力（`warn` / 捕まえない `die`）は AOT 側で取り込まない。

## 決めたこと（理由と、違ったときの代償）

1. **プログラム丸ごとを `() -> String` の1関数にする（候補 C）。** 理由: Perl のどのプログラムも
   同じ形で載り、出力の一致で検証できる。代償: 引数を渡せない（fib の n を画面で変えられない）。
   要るなら `(Integer) -> String` で `@ARGV` に入れる形を足す。
2. **書き出す名前は `<basename>_pl`（fib.pl → `fib_pl`）。** 理由: Perl の `sub fib` は Ruby の
   トップレベルの `fib` になるので、同じ名前で書き出すとぶつかる。代償: なし（名前が少し長い）。
3. **正本は `.pl` で、Ruby の段は build/ に生成する（commit しない）。** 理由: 正本を1つにする。
   bench_tick の gem を commit しないのと同じ扱い。代償: AOT の gem を作るのに mruby_pl
   （`PPISM_DIR`）が要る。REPL の build は既に ppism のために要るので増えない。
4. **出力はグローバルの `+=` で集める。** 理由: spinel ではグローバルの文字列への `<<` が効かない
   （spike で確認）。代償: 出力が大きいと遅い（二乗）。fib の出力は1行なので問題にならない。
5. **インタプリタ側の取り込みは mruby_pl に `Ppism.capture` を足す。** 理由: REPL の中で
   2つの出力を比べるには文字列が要る。代償: mruby_pl に別ブランチと PR が要る
   （`feat/aot-ios-support`）。マージまで、R2P2 の作業は `PPISM_DIR` でその worktree を指す。
6. **host の確かめは新しい build_config（`r2p2-picoruby-host-ppism-aot.rb`）で行う。** 理由:
   `smoke:ppism` を spinel / suppify に依らせない。代償: host の mruby build が1つ増える。
