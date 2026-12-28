# Changelog

## [3.0.0](https://github.com/reconbot/blinkengraphs-mac/compare/v2.2.0...v3.0.0) (2026-12-28)


### ⚠ BREAKING CHANGES

* Settings installs `blinken` only. Links made before still work after an update, until the command line is installed again.

### Features

* the command line is called blinken ([#88](https://github.com/reconbot/blinkengraphs-mac/issues/88)) ([f9020d2](https://github.com/reconbot/blinkengraphs-mac/commit/f9020d2a953cea7f2f6d6cde60f27d8feae15fa9))


### Performance Improvements

* the app is stripped, its symbols ship apart, and SQLite is out ([#90](https://github.com/reconbot/blinkengraphs-mac/issues/90)) ([5f3a8ed](https://github.com/reconbot/blinkengraphs-mac/commit/5f3a8ede8edfb1e9ee0ad2aeca9b98e86c989352))

## [2.2.0](https://github.com/reconbot/blinkengraphs-mac/compare/v2.1.0...v2.2.0) (2026-12-28)


### Features

* provider loss is counted in pings, and `domain` shows public contacts ([#85](https://github.com/reconbot/blinkengraphs-mac/issues/85)) ([d64e8d9](https://github.com/reconbot/blinkengraphs-mac/commit/d64e8d99a85d17a7ee701a8ff16843669212108b))


### Bug Fixes

* the Processes table fills its card ([d64e8d9](https://github.com/reconbot/blinkengraphs-mac/commit/d64e8d99a85d17a7ee701a8ff16843669212108b))

## [2.1.0](https://github.com/reconbot/blinkengraphs-mac/compare/v2.0.0...v2.1.0) (2026-12-28)


### Features

* `domain` lists the hostnames that public certificates name ([#82](https://github.com/reconbot/blinkengraphs-mac/issues/82)) ([00a1da2](https://github.com/reconbot/blinkengraphs-mac/commit/00a1da2551e727a5d6d214730ad3cf5fc6396fab))
* Hacker no longer glows, on spec 16.3.0 and kit 8.2.0 ([#83](https://github.com/reconbot/blinkengraphs-mac/issues/83)) ([b67184f](https://github.com/reconbot/blinkengraphs-mac/commit/b67184f2a42a86ace03877696e45c5942ac39201))

## [2.0.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.11.0...v2.0.0) (2026-12-28)


### ⚠ BREAKING CHANGES

* the command line is the shared Rust one, and Settings exports History ([#80](https://github.com/reconbot/blinkengraphs-mac/issues/80))

### Features

* the command line is the shared Rust one, and Settings exports History ([#80](https://github.com/reconbot/blinkengraphs-mac/issues/80)) ([50026b8](https://github.com/reconbot/blinkengraphs-mac/commit/50026b890fcc2c69cac89107f2c275939cf7bef4))

## [1.11.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.10.0...v1.11.0) (2026-12-28)


### Features

* the app installs its own updates ([#76](https://github.com/reconbot/blinkengraphs-mac/issues/76)) ([7bf474d](https://github.com/reconbot/blinkengraphs-mac/commit/7bf474dce5f45c76aa9b14803a5ab14e8df8c4c1))
* the spec's plain Verdict, judged by two hosts ([#74](https://github.com/reconbot/blinkengraphs-mac/issues/74)) ([f67e1fe](https://github.com/reconbot/blinkengraphs-mac/commit/f67e1fe00741438e5e4d045dc71a1cfe5e6ab622))


### Bug Fixes

* the Panel scrolls, closes on an outside click and opens on 15 minutes ([#72](https://github.com/reconbot/blinkengraphs-mac/issues/72)) ([a5ced1a](https://github.com/reconbot/blinkengraphs-mac/commit/a5ced1a73ecf32f5310ad5eaad4900a2d86e96ab))

## [1.10.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.9.3...v1.10.0) (2026-12-28)


### Features

* Hacker's text, dots and graph lines glow ([#70](https://github.com/reconbot/blinkengraphs-mac/issues/70)) ([bc3340e](https://github.com/reconbot/blinkengraphs-mac/commit/bc3340ec523f962fcc259d3766c5e63710fc90e9))

## [1.9.3](https://github.com/reconbot/blinkengraphs-mac/compare/v1.9.2...v1.9.3) (2026-12-27)


### Bug Fixes

* damaged history files and Themes from strangers are read safely ([#68](https://github.com/reconbot/blinkengraphs-mac/issues/68)) ([853d240](https://github.com/reconbot/blinkengraphs-mac/commit/853d240519016d1ee342f84f19f3cb118b42a1dc))

## [1.9.2](https://github.com/reconbot/blinkengraphs-mac/compare/v1.9.1...v1.9.2) (2026-12-27)


### Bug Fixes

* handle malformed chunk sizes and unprintable hop names ([#66](https://github.com/reconbot/blinkengraphs-mac/issues/66)) ([209bfbc](https://github.com/reconbot/blinkengraphs-mac/commit/209bfbc0992f33fc5c3b0c21ecae31e58cefc963))

## [1.9.1](https://github.com/reconbot/blinkengraphs-mac/compare/v1.9.0...v1.9.1) (2026-12-26)


### Bug Fixes

* loss on the local network is not blamed on the ISP ([#63](https://github.com/reconbot/blinkengraphs-mac/issues/63)) ([3bd143d](https://github.com/reconbot/blinkengraphs-mac/commit/3bd143d74ed948fda1fe1ed12195a022aac0e7ea))

## [1.9.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.8.1...v1.9.0) (2026-12-26)


### Features

* latency is p95 of the last 10 s, in the Verdict and the Path too ([#58](https://github.com/reconbot/blinkengraphs-mac/issues/58)) ([f226851](https://github.com/reconbot/blinkengraphs-mac/commit/f22685135250cccf8ca1506d03651a5490d4b777))

## [1.8.1](https://github.com/reconbot/blinkengraphs-mac/compare/v1.8.0...v1.8.1) (2026-12-26)


### Bug Fixes

* a result sent before a network switch is no longer recorded after it ([#55](https://github.com/reconbot/blinkengraphs-mac/issues/55)) ([9ffc374](https://github.com/reconbot/blinkengraphs-mac/commit/9ffc3746bc444610a6037d808118a84d41eff02b))

## [1.8.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.7.0...v1.8.0) (2026-12-25)


### Features

* Diagnostics and Hop Traces can be pinned to Wi-Fi or Ethernet ([#52](https://github.com/reconbot/blinkengraphs-mac/issues/52)) ([249b6cd](https://github.com/reconbot/blinkengraphs-mac/commit/249b6cd865ee1e2da75a166c4f9eb132333e982c))

## [1.7.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.6.0...v1.7.0) (2026-12-23)


### Features

* **panel:** the Overview offers a newer release with its change log ([#49](https://github.com/reconbot/blinkengraphs-mac/issues/49)) ([131ffb3](https://github.com/reconbot/blinkengraphs-mac/commit/131ffb39ffa39fa69bda896d00621830a3619f4b))
* the Verdict is never green unmeasured ([#48](https://github.com/reconbot/blinkengraphs-mac/issues/48)) ([c17b0d3](https://github.com/reconbot/blinkengraphs-mac/commit/c17b0d34e60fd420bd6ceaf16cbb0510f36d57ac))

## [1.6.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.5.0...v1.6.0) (2026-12-22)


### Features

* **panel:** the Panel is the only window ([#44](https://github.com/reconbot/blinkengraphs-mac/issues/44)) ([bd280bd](https://github.com/reconbot/blinkengraphs-mac/commit/bd280bd4562b97c3511a2869044e53257d02d1ff))


### Bug Fixes

* **panel:** a tile whose value shrinks to fit keeps its height ([#47](https://github.com/reconbot/blinkengraphs-mac/issues/47)) ([325653f](https://github.com/reconbot/blinkengraphs-mac/commit/325653f2ab1a37fc68c4c2e7e3184a7d99f028e0))

## [1.5.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.4.0...v1.5.0) (2026-12-22)


### Features

* a latency graph under each Hop ([#43](https://github.com/reconbot/blinkengraphs-mac/issues/43)) ([cfd4260](https://github.com/reconbot/blinkengraphs-mac/commit/cfd4260b7d18562e6b5cf64a8b8373bf8f9eb731))
* **meters:** the CPU Meter draws one bar per logical CPU ([#40](https://github.com/reconbot/blinkengraphs-mac/issues/40)) ([1eff02c](https://github.com/reconbot/blinkengraphs-mac/commit/1eff02ca23b5ecc0b2a4e471eec82e5590317797))
* **panel:** per-core bars on the Overview and System tabs ([#42](https://github.com/reconbot/blinkengraphs-mac/issues/42)) ([2b7ec72](https://github.com/reconbot/blinkengraphs-mac/commit/2b7ec7238097c3f62811b2e32de6ebae73eb89d8))

## [1.4.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.3.0...v1.4.0) (2026-12-21)


### Features

* **panel:** the rule walk unfolds under the Verdict, as on Windows ([#38](https://github.com/reconbot/blinkengraphs-mac/issues/38)) ([6525f2f](https://github.com/reconbot/blinkengraphs-mac/commit/6525f2f56af8a878d6dc848fb5cf78b25b980019))

## [1.3.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.2.0...v1.3.0) (2026-12-21)


### Features

* make Quit easy to find ([#34](https://github.com/reconbot/blinkengraphs-mac/issues/34)) ([07954ff](https://github.com/reconbot/blinkengraphs-mac/commit/07954fff9211c25d44d1d0a6237bc72bdf06c49f))
* read a graph on hover, as Windows does ([#36](https://github.com/reconbot/blinkengraphs-mac/issues/36)) ([9d9aa67](https://github.com/reconbot/blinkengraphs-mac/commit/9d9aa67c2b56861af251fa9e782545d39cdaa01b))
* the Path, from this Mac to the internet, in the Overview and the Network window ([#37](https://github.com/reconbot/blinkengraphs-mac/issues/37)) ([30e7976](https://github.com/reconbot/blinkengraphs-mac/commit/30e79769a2aa2d5101f9ff8a2cbf9f295037948e))

## [1.2.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.1.0...v1.2.0) (2026-12-20)


### Features

* give the app its icon, and show every screenshot on the release page ([#32](https://github.com/reconbot/blinkengraphs-mac/issues/32)) ([d9131ea](https://github.com/reconbot/blinkengraphs-mac/commit/d9131eab7c8f8c754faa326dbcdecd5825ca2156))

## [1.1.0](https://github.com/reconbot/blinkengraphs-mac/compare/v1.0.2...v1.1.0) (2026-12-20)


### Features

* Sign in button on a Captive Portal Finding ([#30](https://github.com/reconbot/blinkengraphs-mac/issues/30)) ([1732805](https://github.com/reconbot/blinkengraphs-mac/commit/17328058bab0b6b7aafce0331af96ea58ea2ba63))

## [1.0.2](https://github.com/reconbot/blinkengraphs-mac/compare/v1.0.1...v1.0.2) (2026-12-20)


### Bug Fixes

* Network window cards keep colors of their own; offline and sign-in states read plainly ([#28](https://github.com/reconbot/blinkengraphs-mac/issues/28)) ([4b5c09f](https://github.com/reconbot/blinkengraphs-mac/commit/4b5c09f3f84616b0f41452d93075aa3bc1966958))

## [1.0.1](https://github.com/reconbot/blinkengraphs-mac/compare/v1.0.0...v1.0.1) (2026-12-20)


### Bug Fixes

* Meters warn past their thresholds; Memory takes the pressure level; sizes read alike ([#26](https://github.com/reconbot/blinkengraphs-mac/issues/26)) ([fc04d02](https://github.com/reconbot/blinkengraphs-mac/commit/fc04d024ea056833397086a8e418c37bb67958cb))

## [1.0.0](https://github.com/reconbot/blinkengraphs-mac/compare/v0.1.0...v1.0.0) (2026-12-19)


### Features

* a Latency Meter in the menu bar and a Latency tile on the Overview ([#18](https://github.com/reconbot/blinkengraphs-mac/issues/18)) ([60f417a](https://github.com/reconbot/blinkengraphs-mac/commit/60f417a6ae25284b629c37e98a1b4e7a1f964ab9))
* fixture screenshots show the network Verdict, Probes and a Hop Trace ([#21](https://github.com/reconbot/blinkengraphs-mac/issues/21)) ([88a6bc1](https://github.com/reconbot/blinkengraphs-mac/commit/88a6bc1f504418d3400921eb20a53559f100b7e1))
* follow spec 10.2.0 and kit 3.1.0, the versions iOS ships ([#10](https://github.com/reconbot/blinkengraphs-mac/issues/10)) ([d3be842](https://github.com/reconbot/blinkengraphs-mac/commit/d3be84213a52c9dbbd9fbaeab0d4daa58b8d1df3))
* follow spec 13.2.0 and kit 4.1.0: the Verdict settles, and the Panel lists Recent events ([#12](https://github.com/reconbot/blinkengraphs-mac/issues/12)) ([ea2c1e0](https://github.com/reconbot/blinkengraphs-mac/commit/ea2c1e08f3dc147cfbbedfb83bcc065891f8026e))
* History on disk with ranges from 1m to All, and Pauses for sleep and switching away ([#14](https://github.com/reconbot/blinkengraphs-mac/issues/14)) ([3b73733](https://github.com/reconbot/blinkengraphs-mac/commit/3b73733e74010dc229ecf57efe775f02527075c6))
* menu-bar Meters for CPU, memory, disk and network, and the local Verdict ([#7](https://github.com/reconbot/blinkengraphs-mac/issues/7)) ([c556cf3](https://github.com/reconbot/blinkengraphs-mac/commit/c556cf375a4cac160fe0de559b1fedc3658421eb))
* Panel tabs, System detail, the Process Snapshot, Themes and Settings, as on Windows ([#13](https://github.com/reconbot/blinkengraphs-mac/issues/13)) ([3f85b7b](https://github.com/reconbot/blinkengraphs-mac/commit/3f85b7b3b6084ee3407b0ecd3b842c8c81e542b5))
* prerelease per push, universal release zips and Sparkle self-update ([#11](https://github.com/reconbot/blinkengraphs-mac/issues/11)) ([c9624e4](https://github.com/reconbot/blinkengraphs-mac/commit/c9624e4a46b482f8f7a10ff3b9f8ef7307c514be))
* probe and linkcheck commands, as on Windows ([#22](https://github.com/reconbot/blinkengraphs-mac/issues/22)) ([4001a0e](https://github.com/reconbot/blinkengraphs-mac/commit/4001a0ee6b34ab49a40f9659931031d3b40d844c))
* send the network Probes with the kit's ProbeEngine ([#17](https://github.com/reconbot/blinkengraphs-mac/issues/17)) ([ab5e367](https://github.com/reconbot/blinkengraphs-mac/commit/ab5e367d4d8f850589e5e295d3e4e07adb54313a))
* status lists each Probe's latency and loss and the Public Address ([#20](https://github.com/reconbot/blinkengraphs-mac/issues/20)) ([736e18a](https://github.com/reconbot/blinkengraphs-mac/commit/736e18a36edd81f66939d6facd053ecfc634663c))
* the blinkengraphs command line: status, watch, export, series, get, set, update, start, restart, quit ([#15](https://github.com/reconbot/blinkengraphs-mac/issues/15)) ([27c8cdf](https://github.com/reconbot/blinkengraphs-mac/commit/27c8cdf73e59620cf75d741b0c0b9319732c8bae))
* the Network View in a window of its own ([#19](https://github.com/reconbot/blinkengraphs-mac/issues/19)) ([b300c62](https://github.com/reconbot/blinkengraphs-mac/commit/b300c62312a76a241bd3411d86aca982b5e80624))


### Miscellaneous Chores

* release 1.0.0 ([2ca5ec2](https://github.com/reconbot/blinkengraphs-mac/commit/2ca5ec21f1cdb0a4d80a0468acdbda2e89dea09a))
