Changelog
=========

The version is `VERSION` in `Scripts/bundle.sh`; each release is tagged `vX.Y` in git.

Unreleased
----------

- **Pass 2 hardening & compact layout**:
  - Replaced destructive `SimpleUpdater` replacement script with atomic `$STAGED`/`$BACKUP` rollback (`makeSwapScript()`, bounded PID wait, automatic restore on failed `mv`) and upgraded `isNewerVersion` to SemVer 2.0 pre-release precedence (`1.0.0 > 1.0.0-beta.1`).
  - Hardened `simple-recorder-mcp` JSON-RPC stdio server to return `-32700 Parse error` on malformed JSON and guard `JSONSerialization.isValidJSONObject` against non-finite values (covered by end-to-end stdio integration test).
  - Made `TakeBar` responsive (`ViewThatFits`) for compact `1024×680` windows (`--view compact`), added `SourceSound` crossfade boundary tests and corrupted Presets UserDefaults recovery test.
- **OSC & Core hardening**: refuse non-finite (`NaN` / `±Inf`) numeric OSC arguments (`/record`, `/performance`, `/fps`, `/bitrate`, `/gap`, `/width`, `/height`), refuse empty `/folder` paths via OSC and direct setter, guard nil Metal command buffer/encoder in `MovieRecorder` so `finishAtTime:` never deadlocks, reject boolean/non-finite numbers in `simple-recorder-mcp`, and move disk-space queries off `@MainActor` onto a background utility queue.
- **SimpleFamily UI/UX & CLI compliance**:
  - Upgraded `AboutView` to canonical `650×475` layout (zero footer truncation in FR/EN, 72 pt icon, `POINTS FORTS` / `HIGHLIGHTS`, clickable underlined amber `cie Adrien M (adrien-m.net)` link, GPL v3+ & zero telemetry + Syphon/NDI credits, amber `↑ MAJ` CTA, and prevented `xctest` bundle metadata from leaking into `buildDateLabel`).
  - Added dedicated two-column `ShortcutsView` (`⌘/`) accessible from Help menu and `StatusBar`, aligned `StatusBar` right-hand order (`? aide`, `⌘/ raccourcis`, version, `↑ MAJ`), added collapsible left Sources sidebar (`⌥⌘S` with `0.22 s` spring animation), reordered `PreferencesView` per G63, and removed remaining vouvoiement in French copy.
  - Added `--version`/`-v`, bilingual `--help`/`-h`, `--self-test`, and `--snapshot <png> [--view window|about|shortcuts|settings]` CLI flags (`App/Snapshot.swift`), plus `NSHumanReadableCopyright` and `Resources/{fr,en}.lproj`.

0.9.4 — 2026-10-29
------------------

- Ultra-smooth frame pacing at 30, 60, and 120 fps (`120` added to the Frame rate picker): phase-locked hysteresis in `FramePacer` prevents slot skips and drops when a source's arrival phase sits near a half-frame boundary, and automatic cadence regularization removes Mach callback wake-up jitter when recording with *Same as source* (`fps = 0`).
- Immediate GPU texture snapshot on a dedicated `QOS_CLASS_USER_INTERACTIVE` render queue (`_renderQueue`) decoupled from `AVAssetWriter` and audio conversion, so shared Syphon `IOSurface` frames are copied before the sender draws the next frame.
- Hardware VideoToolbox real-time encoding optimizations (`kVTCompressionPropertyKey_RealTime`, `AVVideoProfileLevelH264HighAutoLevel`, 120 fps hardware rate preparation when uncapped, pre-warmed `CVPixelBufferPool`, 8 in-flight frames during recording, and `MTLLoadActionDontCare` for full-frame copies).

0.9.3 — 2026-10-29
------------------

- Button and menu command (`⇧⌘O`) to open the last recorded movie with Finder's default application.
- Option to show or hide the right-hand settings sidebar (`⌥⌘I`), persisted across launches.
- Dedicated Settings panel (`⌘,`) for interface language, performance mode, right sidebar visibility, and automatic update checks.

0.9.2 — 2026-10-25
------------------

- OSC `/start` and `/stop` commands (write-only bangs, alongside `/record 1` and `/record 0`), and `/setSaveFileName` (read/write string alias for `/name`; any trailing `.mov` suffix on the take name is stripped rather than doubled).
- French and English interface localization (`System`, `Français`, `English`), built-in `Check for Updates…` (`SimpleUpdater`), hardened-runtime audio capture entitlement, and `NOTARIZE=1` / `Scripts/package-release.sh` release packaging.

0.9.1 — 2026-10-24
------------------

- Simple Recorder becomes SimpleRecorder, like SimpleAudio and SimpleText: the app (`SimpleRecorder.app`), its menus, About window, Help and status bar, the default name of the movies (`SimpleRecorder <date>`), the NDI receiver and the computer sound tap. The bundle identifier stays `net.am-cb.simple-recorder`, so settings and permissions are kept.
- Licensed under the GNU GPL, version 3 or later, with an additional permission for NDI's library; Syphon's original code keeps its BSD licence.

0.9 — 2026-10-20
----------------

The first numbered version.

- Several Syphon and NDI sources recorded at once, on one clock: each to its own movie, all assembled in one movie (row, column, grid, focus), or both.
- NDI sound, in each source's movie and, for the source chosen, in the assembled movie.
- Computer sound (`Computer` in *Sound*, or `/sound computer`): records the sound being played on the Mac (in the assembled movie when *Assembled* or *Both* is chosen, or in each Syphon source's movie when *Separate* is chosen), through a Core Audio process tap without Screen Recording permission.
- Control from the window, by OSC (described by OSCQuery) and by MCP.
- The picture shown follows every frame of its source, at the display's rate.
- Performance mode: while recording, the picture is shown ten times a second, to leave the GPU to the movies.
- About window (`Simple Recorder ▸ About Simple Recorder`, or click the version in the bottom bar) and searchable HTML Help guide (`Help ▸ Simple Recorder Help`, ⌘?).
- A new icon.
- The recorder takes its pixel buffers from a pool of its own rather than the encoder's, after two crashes of the test process there.
