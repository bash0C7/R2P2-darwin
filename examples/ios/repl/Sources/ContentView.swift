import SwiftUI

struct ContentView: View {
    // Seed: interpreter vs AOT vs GPU benchmark. `bench_tick` is the native
    // (suppify/spinel AOT) top-level method registered by picoruby-bench_tick;
    // `bench_tick_rb` is the identical kernel written in plain Ruby (interpreted
    // baseline); `gpu_bench_tick` (picoruby-gpu_bench, hand-written native gem)
    // runs the same recurrence on the GPU (Metal), dispatching `k` independent
    // parallel lanes in one call rather than being looped k times from Ruby.
    // Same inputs must give the same checksum on all three (parity), then we
    // time all three with total work held constant while sweeping the per-call
    // scope n, so the native/GPU call boundary cost amortizes as n grows.
    @State private var source: String = """
    def bench_tick_rb(seed, n)
      s = seed & 0x7FFF
      y1 = 0; y2 = 0; ema = 0; sum = 0; i = 0
      while i < n
        s = (s * 75 + 74) & 0x7FFF
        x = s - 16384
        ema = ema + ((x - ema) >> 1)
        y = ((31000 * y1 - 15500 * y2) >> 14) + (ema >> 2)
        y = 32767 if y > 32767
        y = -32767 if y < -32767
        y2 = y1; y1 = y
        sum = ((sum * 31) ^ (y & 0x7FFF)) & 0x7FFF
        i += 1
      end
      (sum << 15) | s
    end

    SEED = 12345
    NS = [1, 8, 64, 512, 4096]
    TOTAL = 1 << 20   # iterations per row, held constant across the sweep

    puts "== parity (interp == AOT == GPU) =="
    ok = true
    NS.each do |n|
      a = bench_tick_rb(SEED, n)
      b = bench_tick(SEED, n)
      c = gpu_bench_tick(SEED, n, 1)
      row_ok = a == b && b == c
      ok = false unless row_ok
      puts "n=#{n}\\trb=#{a}\\taot=#{b}\\tgpu=#{c}\\t#{row_ok ? 'OK' : 'MISMATCH'}"
    end
    puts ok ? "parity: ALL OK" : "parity: FAILED"
    puts

    puts "== timing: total=#{TOTAL} iters/row =="
    puts "n\\tinterp(s)\\taot(s)\\tgpu(s)\\taot_x\\tgpu_x"
    NS.each do |n|
      k = TOTAL / n
      t0 = Time.now.to_f
      k.times { bench_tick_rb(SEED, n) }
      ti = Time.now.to_f - t0
      t1 = Time.now.to_f
      k.times { bench_tick(SEED, n) }
      ta = Time.now.to_f - t1
      # gpu_bench_tick dispatches k lanes in a single call, not a k-times loop.
      t2 = Time.now.to_f
      gpu_bench_tick(SEED, n, k)
      tg = Time.now.to_f - t2
      aot_x = ta > 0 ? (ti / ta) : 0
      gpu_x = tg > 0 ? (ti / tg) : 0
      puts "#{n}\\t#{ti.round(4)}\\t#{ta.round(4)}\\t#{tg.round(4)}\\t#{aot_x.round(1)}x\\t#{gpu_x.round(1)}x"
    end
    """
    // Perl runs through picoruby-ppism: it becomes Ruby source, which the same
    // prism + mruby compiler turns into bytecode. The output shows that Ruby
    // first, then what the program printed. Any of the three parsers gives
    // the same tree, so switching them must not change the output.
    @State private var perlSource: String = #"""
    # Perl 5.42 on PicoRuby: TIMTOWTDI
    use v5.40;
    class Counter {
      field $count :param = 0;
      method inc { $count++; return $self }
      method count { $count }
    }
    say "count = ", Counter->new(count => 40)->inc->inc->count;

    my %votes;
    $votes{$_}++ for qw(perl ruby perl perl ruby);
    say "$_: $votes{$_}" for sort { $votes{$b} <=> $votes{$a} } keys %votes;

    my $when = "Kanagawa.pm 2027-02-06";
    say "on $3/$2/$1" if $when =~ /(\d+)-(\d+)-(\d+)/;

    say join " ", map { $_ % 15 ? $_ % 5 ? $_ % 3 ? $_ : "Fizz" : "Buzz" : "FizzBuzz" } 1 .. 15;
    say "There's more than ", scalar(my @w = qw(Perl Ruby)) - 1, " way to do it";
    """#
    @State private var language: Language = Self.launchLanguage
    @State private var parser: String = Self.launchParser
    @State private var output: String = ""
    @FocusState private var editorFocused: Bool

    enum Language: String, CaseIterable { case ruby = "Ruby", perl = "Perl" }

    // `--perl` starts in Perl and `--parser=<name>` picks the parser, so a
    // launch from `simctl` can show the Perl path without a tap.
    private static var launchLanguage: Language {
        CommandLine.arguments.contains("--perl") ? .perl : .ruby
    }
    private static var launchParser: String {
        let given = CommandLine.arguments
            .first { $0.hasPrefix("--parser=") }?
            .dropFirst("--parser=".count)
        return given.map(String.init).flatMap { PerlSource.parsers.contains($0) ? $0 : nil } ?? "lrama"
    }

    private var editorText: Binding<String> {
        language == .perl ? $perlSource : $source
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Language", selection: $language) {
                    ForEach(Language.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .padding([.horizontal, .top])

                if language == .perl {
                    Picker("Parser", selection: $parser) {
                        ForEach(PerlSource.parsers, id: \.self) { Text($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding([.horizontal, .top])
                }

                TextEditor(text: editorText)
                    .font(.system(.body, design: .monospaced))
                    // Perl and Ruby both break on curly quotes and auto-caps.
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 140)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
                    .padding([.horizontal, .top])
                    .focused($editorFocused)

                ScrollView {
                    Text(output.isEmpty ? "—" : output)
                        .font(.system(.body, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding()
                }
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
                .padding()
            }
            .navigationTitle(language == .perl ? "Perl on PicoRuby" : "PicoRuby Runner")
            // Tap outside the editor to dismiss the keyboard so the output is visible.
            .contentShape(Rectangle())
            .onTapGesture { editorFocused = false }
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    Button("Run") { run() }
                        .buttonStyle(.glassProminent)
                }
                // A Done button above the keyboard for explicit dismissal.
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editorFocused = false }
                }
            }
        }
        .onAppear { run() }
    }

    private func run() {
        // Dismiss the keyboard so the output area is visible after running.
        editorFocused = false
        // Run picoruby on a background thread to avoid blocking SwiftUI layout.
        let program = language == .perl
            ? PerlSource.wrap(PerlSource.straightenQuotes(perlSource), parser: parser)
            : PerlSource.straightenQuotes(source)
        DispatchQueue.global(qos: .userInitiated).async {
            guard let cstr = repl_eval(program) else {
                NSLog("[PicoRubyRunner] eval returned NULL")
                DispatchQueue.main.async {
                    self.output = "(VM failed to start)"
                }
                return
            }
            let result = String(cString: cstr)
            free(cstr)
            // NSLog goes to the unified log (visible via simctl spawn log stream)
            NSLog("[PicoRubyRunner] output:\n%@", result)
            print("[PicoRubyRunner] output:\n\(result)")
            DispatchQueue.main.async {
                self.output = result
            }
        }
    }
}
