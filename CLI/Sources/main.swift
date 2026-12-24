import BlinkengraphsCore
import Foundation

// The `blinkengraphs` command line (docs/adr/0009), after Windows' (win ADR 0024).

let usage = """
    blinkengraphs \(CLI.version): CPU, memory, disk and network at a glance, and why it's slow.

    Usage: blinkengraphs <command> [options]

      start                 start the app, unless it is already running
      restart               quit the running app and start this one
      quit                  save and close the app
      status [--json]       the Verdict, each Section's reading and each Probe's latency
      watch [--every S] [--json]
                            status every S seconds (default 1) until Ctrl+C
      export [PATH|-] [--format csv|jsonl] [--since T] [--until T] [--series GLOB] [--resolution 5m|1h|1d]
                            stored History as the spec's Export Rows; T is 24h, 7d or a UTC date
      series [--json]       each stored series, its resolutions, first and last time and row count
      probe [URL ...] [--count N] [--every S] [--plain] [--json]
                            a live latency graph per Probe and the hops of each trace://; a bare
                            host or `gateway` is ICMP; ?via=Wi-Fi or ?via=Ethernet picks the adapter.
                            Piped or --json: one Result record per Round
      linkcheck [--raw]     a Markdown report of interfaces, routes and pinned echoes; --raw
                            keeps addresses unmasked
      get [KEY ...] [--json]
                            settings, or the ones named
      set --KEY=VALUE ...   change settings; --reset=KEY restores a default
      update [--check]      check for a newer release; without --check, the app offers it
      version               this command's version and the running app's

    """

enum CLI {
    static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        ?? appBundle.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String }
        ?? "unknown"

    /// The app this command ships in: Blinkengraphs.app/Contents/Helpers/blinkengraphs.
    static var appBundle: URL? {
        let me = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let app = me.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return app.pathExtension == "app" ? app : nil
    }

    static func fail(_ message: String, code: Int32 = 1) -> Never {
        FileHandle.standardError.write(Data("blinkengraphs: \(message)\n".utf8))
        exit(code)
    }

    /// The running app, if it is this release; any other release stops the command, so two
    /// releases never share History and settings (win ADR 0024).
    static func app(sameRelease: Bool = true) -> Control.Reply? {
        guard let hello = Control.send(.init(command: .hello)) else { return nil }
        if sameRelease, hello.version != version {
            fail("the app is \(hello.version), this command line is \(version); run `blinkengraphs restart`")
        }
        return hello
    }
}

/// The arguments after the command; options are taken out as they are read.
struct Arguments {
    var list: [String]

    mutating func flag(_ name: String) -> Bool {
        guard let i = list.firstIndex(of: name) else { return false }
        list.remove(at: i)
        return true
    }

    mutating func option(_ name: String) -> String? {
        if let i = list.firstIndex(of: name), i + 1 < list.count {
            let v = list[i + 1]
            list.removeSubrange(i...(i + 1))
            return v
        }
        if let i = list.firstIndex(where: { $0.hasPrefix(name + "=") }) {
            return String(list.remove(at: i).dropFirst(name.count + 1))
        }
        return nil
    }
}

func main() {
    var args = Arguments(list: Array(CommandLine.arguments.dropFirst()))
    let command = args.list.isEmpty ? "help" : args.list.removeFirst()
    switch command {
    case "help", "-h", "--help":
        print(usage, terminator: "")
    case "version", "--version":
        print("blinkengraphs \(CLI.version)")
        if let app = CLI.app(sameRelease: false) {
            print("app \(app.version) (pid \(app.pid))")
        } else {
            print("app not running")
        }
    case "start":
        Lifecycle.start()
    case "restart":
        Lifecycle.quit(wait: true)
        Lifecycle.start()
    case "quit":
        Lifecycle.quit(wait: true)
    case "status":
        StatusCommand.run(json: args.flag("--json"))
    case "watch":
        let every = args.option("--every").flatMap(Double.init) ?? 1
        StatusCommand.watch(every: max(every, 0.2), json: args.flag("--json"))
    case "probe":
        let count = args.option("--count").flatMap(Int.init)
        let every = max(args.option("--every").flatMap(Double.init) ?? 1, 0.2)
        let plain = args.flag("--plain")
        let json = args.flag("--json")
        let urls = args.list
        let done = DispatchSemaphore(value: 0)
        Task {
            await ProbeCommand.run(urls: urls, count: count, every: every, plain: plain, json: json)
            done.signal()
        }
        done.wait()
    case "linkcheck":
        let raw = args.flag("--raw")
        let done = DispatchSemaphore(value: 0)
        Task {
            await LinkcheckCommand.run(raw: raw)
            done.signal()
        }
        done.wait()
    case "export":
        ExportCommand.run(&args)
    case "series":
        ExportCommand.series(json: args.flag("--json"))
    case "get":
        let json = args.flag("--json")
        SettingsCommand.get(json: json, keys: args.list)
    case "set":
        SettingsCommand.set(args.list)
    case "update":
        UpdateCommand.run(checkOnly: args.flag("--check"))
    default:
        CLI.fail("unknown command \(command); run `blinkengraphs help`", code: 2)
    }
}

main()
