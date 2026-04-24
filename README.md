# MemLens

⚠️ All codes were written by codex.

`MemLens` is a small macOS CLI that aggregates memory by app. It is meant to answer the Activity Monitor gap where you can see process memory, but not the total memory footprint for an app plus the helper processes it launched.

## Build

```bash
swift build
```

If SwiftPM reports `sandbox-exec: sandbox_apply: Operation not permitted` in a restricted agent environment, use:

```bash
swift build --disable-sandbox
```

## GUI

```bash
.build/debug/memlens-gui
```

To create a local `.app` bundle:

```bash
Scripts/build-app.sh
open .build/MemLens.app
```

The GUI is a table with expandable app rows. Columns are `App`, `FOOTPRINT`, `RSS`, and `Process Count`; RSS is hidden by default and can be toggled from `View > Columns` or the table header context menu. Click any column header to sort top-level apps and expanded child rows by that column. The update interval is available under `View > Update Frequency` and supports 1s, 2s, and 5s. The GUI is localized for English, Simplified Chinese, Traditional Chinese, and Japanese.

## Usage

```bash
.build/debug/memlens
.build/debug/memlens --drilldown
.build/debug/memlens --app "Code" --drilldown
.build/debug/memlens --metric rss --app "Chrome" --drilldown
.build/debug/memlens --limit 10
```

Default output uses macOS physical footprint, which is closer to Activity Monitor's Memory column than RSS. It shows the largest app groups, sorted by memory usage descending:

```text
APP                                          MEMORY PROCESSES
---------------------------------------------------------------
Visual Studio Code                          3.2 GB        42
Safari                                      1.1 GB        12
---------------------------------------------------------------
TOTAL                                      39.8 GB       180
```

With `--drilldown`, each app expands into flattened executable groups, also sorted by memory usage descending:

```text
Visual Studio Code                          3.2 GB        42
  Code Helper (Plugin)                      1.0 GB        10
  ai-agent                                512.0 MB         4
  Code Helper (Renderer)                  420.0 MB         7
```

## Attribution Model

`MemLens` first attributes a process to the outermost `.app` bundle in its executable path. If the full path is unavailable but the process uses the common macOS helper shape `App Helper (...)`, it attributes that helper to `App`. If a process is not running from inside a `.app`, it walks the parent process chain and inherits the closest app attribution it can find. This is what lets an external helper such as `ai-agent` roll up under the app that launched it.

Processes that cannot be attributed to a `.app` are kept as standalone executable groups. In the GUI, those rows show `Executable` in the optional Kind column so their memory is not silently hidden.

## Memory Metrics

The default metric is `footprint`, sourced from `proc_pid_rusage(...).ri_phys_footprint`. Use `--metric rss` to compare against `ps` RSS output.

System-wide swap and compressed-memory totals are not reliably attributable to individual apps via public per-process APIs. `MemLens` therefore reports per-process/app memory metrics and does not pretend to split global swap across apps.
