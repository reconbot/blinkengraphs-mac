# The Panel has Windows' tabs; processes, settings and Themes follow Windows where macOS allows

**Status:** accepted

The owner asked for parity with Windows. The Panel gets its four tabs: Overview (the Verdict's evidence, [win ADR 0046](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0046-the-overview-is-the-verdict-s-evidence.md)), System, Network and Settings.

- **Process Snapshot** while the Panel is open only ([win ADR 0003](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0003-process-snapshot-only-while-panel-open.md)), from `proc_pid_rusage(RUSAGE_INFO_V4)`: CPU time, `ri_phys_footprint` (Activity Monitor's Memory column) and disk bytes. Its CPU and system times are Mach absolute time units, which are not nanoseconds on Apple silicon, so they are scaled by `mach_timebase_info`. CPU is a share of the whole machine, as the CPU Meter and Windows count it, not Activity Monitor's share of one core. Impact is [win ADR 0042](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0042-impact-counts-cpu-memory-and-disk.md)'s.
- **Other users' processes are missing:** `proc_pid_rusage` refuses them without root, and the app runs unprivileged (ADR 0002).
- **Settings** live in the app's defaults domain under dotted keys (`appearance`, `theme.light`, `theme.dark`), so the command line can share them. Windows keeps a TOML file; macOS's convention is the defaults system, which also lets a configuration profile manage any key (ADR 0006).
- **Themes** are the kit's `ThemeCatalog`: blinkengraphs, the spec's shipped Themes, and files the user adds, kept in Application Support/blinkengraphs/themes. The Meters and the Panel draw in the chosen Light and Dark Themes.
- **Start at login** is `SMAppService.mainApp`, which macOS also lists under System Settings › General › Login Items.
- **Per-core CPU** comes from `host_processor_info(PROCESSOR_CPU_LOAD_INFO)`, compressed memory from the VM statistics, swap from `vm.swapusage`, disk throughput from `IOBlockStorageDriver`'s byte counters.
