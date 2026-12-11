import SwiftUI

struct ContentView: View {
    // Seed: interpreter vs AOT vs GPU benchmark. `BenchTick.tick` is the native
    // (spinel-mrbgem/spinel AOT) module method registered by picoruby-bench_tick;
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
      b = BenchTick.tick(SEED, n)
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
      k.times { BenchTick.tick(SEED, n) }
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
    // prism + mruby compiler turns into bytecode. The app shows what the
    // program printed, then that Ruby. Any of the three parsers gives the
    // same tree, so switching them must not change the output.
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
    // Ruby -> Perl runs through picoruby-ppism-r2p: Ppism::RubyToPerl turns
    // the Ruby into Perl on the device (prism's tree, from picoruby-prism-ast),
    // and the app shows that Perl beside what the Ruby itself prints.
    @State private var r2pSource: String = #"""
    # Ruby -> Perl, converted on this device
    def fib(n)
      n < 2 ? n : fib(n - 1) + fib(n - 2)
    end
    puts (0..10).map { |i| fib(i) }.join(" ")

    votes = Hash.new(0)
    %w[perl ruby perl perl ruby].each { |w| votes[w] += 1 }
    votes.each { |lang, n| puts "#{lang}: #{n}" }

    total = 0
    1.upto(15) do |i|
      next if i % 3 != 0
      total += i
    end
    puts "multiples of 3 up to 15 add up to #{total}"
    puts "Kanagawa.pm 2027-02-06".split("-").first.upcase
    """#
    // A Rakefile runs through picorake (PicorakeRepl): the app shows the
    // described tasks, the run order, then the run. The seed ships as a
    // resource so `rake smoke:picorake` checks the very same text on the host.
    @State private var rakeSource: String = Self.seedRakefile
    @State private var rakeArgs: String = ""
    // Perl AOT: the Perl compiled into the app (aot-kernel/fib.pl), shown as
    // read from the AOT gem; editing it could not change the native build.
    @State private var aotSource: String = ""
    @State private var language: Language = Self.launchLanguage
    @State private var parser: String = Self.launchParser
    @State private var result = DemoOutput.empty
    @State private var elapsed: Duration?
    @State private var running = false
    @State private var shown: Pane = .output
    @AppStorage(FontSize.key) private var fontSize: Double = FontSize.standard
    @Environment(\.horizontalSizeClass) private var sizeClass
    @FocusState private var editorFocused: Bool

    enum Language: String, CaseIterable {
        case ruby = "Ruby", perl = "Perl", aot = "Perl AOT", r2p = "Ruby→Perl", rake = "Rake"

        // A phone's top bar fits five languages only with the two long names cut.
        var shortName: String {
            switch self {
            case .aot: "AOT"
            case .r2p: "→Perl"
            default: rawValue
            }
        }
    }
    enum Pane: CaseIterable { case output, code }

    // `--perl` / `--aot` / `--r2p` / `--rake` start in Perl / Perl AOT /
    // Ruby→Perl / Rake and
    // `--parser=<name>` picks the parser, so a launch from `simctl` can show
    // each path without a tap.
    private static var launchLanguage: Language {
        let args = CommandLine.arguments
        if args.contains("--rake") { return .rake }
        if args.contains("--aot") { return .aot }
        if args.contains("--r2p") { return .r2p }
        return args.contains("--perl") ? .perl : .ruby
    }
    private static var seedRakefile: String {
        Bundle.main.url(forResource: "app_rakefile", withExtension: "rb")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
    private static var launchParser: String {
        let given = CommandLine.arguments
            .first { $0.hasPrefix("--parser=") }?
            .dropFirst("--parser=".count)
        return given.map(String.init).flatMap { PerlSource.parsers.contains($0) ? $0 : nil } ?? "lrama"
    }

    private var editorText: Binding<String> {
        switch language {
        case .ruby: $source
        case .perl: $perlSource
        case .aot: Binding(get: { aotSource }, set: { _ in })
        case .r2p: $r2pSource
        case .rake: $rakeSource
        }
    }
    private var title: String {
        switch language {
        case .ruby: "PicoRuby Runner"
        case .perl: "Perl on PicoRuby"
        case .aot: "Perl AOT on PicoRuby"
        case .r2p: "Ruby → Perl on PicoRuby"
        case .rake: "picorake on PicoRuby"
        }
    }
    private var wide: Bool { sizeClass == .regular }
    private var code: Font { .system(size: fontSize, design: .monospaced) }

    var body: some View {
        NavigationStack {
            Group {
                if wide {
                    HStack(alignment: .top, spacing: 16) {
                        editorCard
                        VStack(spacing: 16) {
                            outputCard
                            if let translated = result.code { codeCard(translated) }
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        editorCard
                        if let translated = result.code, shown == .code { codeCard(translated) } else { outputCard }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, wide ? 16 : 0)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .onAppear { run() }
        .onChange(of: language) { run() }
        .onChange(of: parser) { run() }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("Language", selection: $language) {
                ForEach(Language.allCases, id: \.self) { Text(wide ? $0.rawValue : $0.shortName) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
        // On a phone the five languages take the top bar's width, so the
        // parser sits in the bottom bar beside Run.
        if wide {
            if usesParser {
                ToolbarItem(placement: .topBarTrailing) { parserMenu }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { runButton }
        } else {
            if usesParser {
                ToolbarItem(placement: .bottomBar) { parserMenu }
                ToolbarSpacer(.fixed, placement: .bottomBar)
            }
            ToolbarItem(placement: .bottomBar) { runButton }
        }
        // A Done button above the keyboard for explicit dismissal.
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done") { editorFocused = false }
        }
    }

    private var usesParser: Bool { language == .perl || language == .aot }

    private var parserMenu: some View {
        Menu {
            Picker("Parser", selection: $parser) {
                ForEach(PerlSource.parsers, id: \.self) { Text($0) }
            }
        } label: {
            // A toolbar shows a Label as its icon alone; the parser's name is the point.
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.branch")
                Text(parser)
            }
        }
    }

    private var runButton: some View {
        Button { run() } label: {
            HStack(spacing: 4) {
                Image(systemName: "play.fill")
                Text("Run")
            }
        }
        .buttonStyle(.glassProminent)
        .keyboardShortcut("r", modifiers: .command)
        .disabled(running)
    }

    private var editorCard: some View {
        Card {
            Label(language.rawValue, systemImage: "chevron.left.forwardslash.chevron.right")
            Spacer()
            Text("\(editorText.wrappedValue.split(separator: "\n", omittingEmptySubsequences: false).count) lines")
                .foregroundStyle(.secondary)
        } content: {
            if language == .rake { rakeArgsField }
            TextEditor(text: editorText)
                .font(code)
                // Perl and Ruby both break on curly quotes and auto-caps.
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .scrollContentBackground(.hidden)
                .focused($editorFocused)
                .padding(.horizontal, 8)
        }
    }

    // What follows `picorake` on the command line: empty runs `default`.
    private var rakeArgsField: some View {
        HStack(spacing: 6) {
            Text("$ picorake").foregroundStyle(.secondary)
            TextField("-n, talk:greet[iPhone], ...", text: $rakeArgs)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit { run() }
        }
        .font(code)
        .padding(.horizontal)
    }

    private var outputCard: some View {
        Card {
            if result.code != nil && !wide {
                paneSwitch
            } else {
                Label("Output", systemImage: "text.alignleft")
            }
            Spacer()
            status
        } content: {
            ScrollView {
                Text(outputText)
                    .font(code)
                    .foregroundStyle(result.output.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.horizontal)
                    .padding(.bottom)
            }
        }
    }

    private func codeCard(_ translated: String) -> some View {
        Card {
            if wide {
                Label("\(codeName) (\(result.parser ?? parser))", systemImage: "arrow.right.circle")
            } else {
                paneSwitch
            }
            Spacer()
            Text("\(translated.split(separator: "\n").count) lines").foregroundStyle(.secondary)
        } content: {
            // Code keeps its lines: wrapping a long line makes it read as two.
            ScrollView([.horizontal, .vertical]) {
                Text(translated)
                    .font(code)
                    .fixedSize(horizontal: true, vertical: false)
                    .textSelection(.enabled)
                    .padding(.horizontal)
                    .padding(.bottom)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var paneSwitch: some View {
        Picker("Pane", selection: $shown) {
            ForEach(Pane.allCases, id: \.self) { Text($0 == .output ? "Output" : codeName) }
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }

    // What the translated code is: Ruby for Perl, Perl for Ruby→Perl.
    private var codeName: String { result.codeLanguage ?? "Ruby" }

    private var outputText: String {
        if running && result.output.isEmpty { return "Running…" }
        return result.output.isEmpty ? "(no output)" : result.output
    }

    @ViewBuilder private var status: some View {
        if running {
            ProgressView().controlSize(.small)
        } else if let elapsed {
            Label(elapsed.formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow)),
                  systemImage: result.isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(result.isError ? .red : .green)
                .labelStyle(.titleAndIcon)
        }
    }

    private func run() {
        guard !running else { return }
        // Dismiss the keyboard so the output area is visible after running.
        editorFocused = false
        running = true
        shown = .output
        // Run picoruby on a background thread to avoid blocking SwiftUI layout.
        let program = switch language {
        case .ruby: PerlSource.straightenQuotes(source)
        case .perl: PerlSource.wrap(PerlSource.straightenQuotes(perlSource), parser: parser)
        case .aot: AotSource.compare(name: AotSource.name, parser: parser)
        case .r2p: PerlSource.wrapRubyToPerl(PerlSource.straightenQuotes(r2pSource))
        case .rake: RakeSource.wrap(PerlSource.straightenQuotes(rakeSource), dir: RakeSource.workDir,
                                    args: PerlSource.straightenQuotes(rakeArgs))
        }
        let fetchAotSource = language == .aot && aotSource.isEmpty
        DispatchQueue.global(qos: .userInitiated).async {
            if fetchAotSource, let cstr = repl_eval(AotSource.source(name: AotSource.name)) {
                let perl = String(cString: cstr)
                free(cstr)
                DispatchQueue.main.async { self.aotSource = perl }
            }
            let clock = ContinuousClock()
            let start = clock.now
            let cstr = repl_eval(program)
            let took = clock.now - start
            let raw: String
            if let cstr {
                raw = String(cString: cstr)
                free(cstr)
            } else {
                NSLog("[PicoRubyRunner] eval returned NULL")
                raw = "(VM failed to start)"
            }
            // NSLog goes to the unified log (visible via simctl spawn log stream)
            NSLog("[PicoRubyRunner] output:\n%@", raw)
            print("[PicoRubyRunner] output:\n\(raw)")
            DispatchQueue.main.async {
                var parsed = DemoOutput.parse(raw)
                if cstr == nil { parsed.isError = true }
                self.result = parsed
                self.elapsed = took
                self.running = false
            }
        }
    }
}

// A titled panel: a header row over content that fills the rest.
private struct Card<Header: View, Content: View>: View {
    @ViewBuilder var header: Header
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { header }
                .font(.subheadline.weight(.semibold))
                .padding([.horizontal, .top])
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 24))
        // A ScrollView draws into the bottom bar's safe area (iOS 26), so a
        // long output would run past the card under Run.
        .clipShape(.rect(cornerRadius: 24))
    }
}
