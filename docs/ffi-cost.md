# What the fofoca FFI costs

These measurements cover the build at `fa15f0b`. At that revision, the
render thread called the mesh directly. The [worker](../src/p2p/worker.odin)
now handles blocking calls after startup.

See [Method](#method) for the test matrix and the limitation of the current baseline.

Measured 2026-07-31 on a Mac17,2 (10 cores, 24 GB, macOS 27.0), Odin `dev-2026-07:819fdc7a8`,
rustc 1.95.0.

## Summary

- **Binary size.** The linked mesh occupied 39.4 MiB (96.7% of the binary)
  even for users who never opened a room.
- **Idle cost.** With `app.p2p_active` false, the linked archive had no
  measurable runtime cost.
- **Open room.** Resident memory rose by about 23 MB, thread count by ten
  and CPU usage by 1.2 percentage points.
- **Joining.** All 13 joining runs stalled the render thread for about
  five seconds. The [join measurements](#the-join-stall) show the effect
  on playback.

## Size

`-o:speed`, the configuration `just release` and `just bundle` ship.

| build                         |       bytes |                                  vs baseline |
| ----------------------------- | ----------: | -------------------------------------------: |
| with mesh                     |  42,699,056 |                                              |
| no-mesh baseline              |   1,398,032 |                                              |
| **delta**                     |             |                    **41,301,024 (39.4 MiB)** |
| with mesh, `strip -x`         |  32,999,496 |                                              |
| no-mesh, `strip -x`           |   1,349,448 |                                              |
| delta, stripped               |             |                        31,650,048 (30.2 MiB) |
| `Mallorca.app` bundle         |  42,876,928 | ~27× the 1.6 MB it would be without the mesh |
| `libfofoca_ffi.a` | 231,820,176 |               17.8% of it reaches the binary |

The archive's 221 MB headline is misleading — the linker pulls only referenced members, so quoting it
overstates the cost by 5.6×. 39.4 MiB is the honest number.

### Where the bytes go

| section                                            |        delta | note                                                 |
| -------------------------------------------------- | -----------: | ---------------------------------------------------- |
| `__TEXT/__text`                                    |   19,241,800 | code                                                 |
| `__TEXT/__eh_frame`                                |    3,641,336 | unwind tables                                        |
| `__TEXT/__gcc_except_tab`                          |    1,169,936 | landing pads                                         |
| `__TEXT/__const`                                   |    1,373,624 |                                                      |
| `__DATA_CONST/__const`                             |      978,464 | vtables, relocations                                 |
| `__TEXT/__unwind_info`                             |      657,080 |                                                      |
| `__TEXT/__cstring`                                 |      361,148 |                                                      |
| all other sections                                 |       99,980 |                                                      |
| _sum of `size -m` sections_                        | _27,523,368_ |                                                      |
| `__LINKEDIT` + padding (not itemized by `size -m`) |   13,777,656 | of which 9,650,976 is strippable symbol/string table |

**5.22 MiB — 13.2% of the delta — is panic-unwinding machinery** (`__eh_frame` + `__gcc_except_tab` +
`__unwind_info`). That is exactly what `panic = "abort"` would delete, and exactly what the FFI's
`catch_unwind` boundary currently requires. See [Reduction levers](#reduction-levers).

### Which dependency

Attributed from `__text` symbol address deltas (see [Method](#method)); sums to within 0.2% of the
measured `__text` delta.

| family                                | `__text` (MiB) |    share | does mallorca use it?                                         |
| ------------------------------------- | -------------: | -------: | ------------------------------------------------------------- |
| Rust core/alloc/std                   |           3.47 |    18.5% | unavoidable                                                   |
| tokio + futures                       |           2.15 |    11.5% | yes — the runtime the FFI blocks on                           |
| HTTP/relay stack (h2, hyper, reqwest) |           1.61 |     8.6% | only when relaying                                            |
| TLS + crypto (rustls, ring, dalek)    |           1.57 |     8.4% | yes                                                           |
| **automerge (CRDT)**                  |       **1.51** | **8.1%** | barely — one flat bpm/playing doc (`docs/p2p-protocol.md` §6) |
| iroh endpoint + transports            |           1.50 |     8.0% | yes — the core of it                                          |
| **DNS discovery (hickory, iroh-dns)** |       **0.91** | **4.8%** | only when resolving relay names                               |
| mesh engine + FFI shim                |           0.75 |     4.0% | yes                                                           |
| QUIC (noq)                            |           0.73 |     3.9% | yes                                                           |
| **tracing + regex (EnvFilter)**       |       **0.72** | **3.8%** | no — mallorca never sets a filter                             |
| **NAT traversal + DHT + mDNS**        |       **0.56** | **3.0%** | only with discovery on                                        |
| macOS objc2 bindings                  |           0.53 |     2.8% | yes                                                           |
| serde + json                          |           0.40 |     2.1% | yes                                                           |
| Odin: app + runtime + karl2d          |           0.40 |     2.1% | _present in both builds_                                      |
| everything else (200+ crates)         |           1.92 |    10.2% | mixed                                                         |

The mesh engine mallorca actually calls is 0.75 MiB. The other ~18 MiB is its dependency closure.
The bolded rows — automerge, DNS, tracing/regex, NAT/DHT — total **3.70 MiB of `__text`** and are
either unused or used only on paths mallorca can disable at runtime today (`--no-mdns --no-dht
--no-relay`) but cannot unlink.

### Reduction levers

These options were evaluated separately from the baseline build.

| lever                               |            saving | cost                                                                                                                                            |
| ----------------------------------- | ----------------: | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| `strip -x` on release               |      **9.25 MiB** | separate dSYM for symbolication; `just release` doesn't strip today                                                                             |
| `-o:size` instead of `-o:speed`     |         496 bytes | none, and pointless — the flag doesn't reach the Rust code                                                                                      |
| `panic = "abort"`                   |     up to 5.2 MiB | **blocked**: every entry point in `ffi.rs` wraps in `catch_unwind`; a Rust panic would abort the app instead of surfacing via `mesh_last_error` |
| drop automerge                      | ~1.5 MiB `__text` | replace the transport CRDT with a plain LWW field; `docs/p2p-protocol.md` §6 only needs bpm + playing                                           |
| drop tracing-subscriber's EnvFilter | ~0.7 MiB `__text` | lose `RUST_LOG` filtering in the vendored engine                                                                                                |
| fat LTO + `codegen-units=1`         |      not measured | fofoca's `FORKED.md` records thin/16 as a deliberate dev-loop tradeoff; worth a one-off measurement before a release                |

Stripping local symbols yielded the largest measured saving. Reducing
linked dependencies requires changes to the engine. The
[mesh analysis](https://github.com/fofoca-network/fofoca/blob/main/docs/mesh-slimming.md)
describes the proposed crate split.

## CPU and RAM

Six scenarios, `--profile-run=60`, N=5 (N=8 for E), median across runs, IQR in the raw TSV.

| #   | scenario                                   |      %CPU |              RSS | threads |  frames/60s |
| --- | ------------------------------------------ | --------: | ---------------: | ------: | ----------: |
| A   | no-mesh build, no room                     |       6.0 |          84.9 MB |       7 |        4806 |
| B   | mesh linked, no room                       |       6.2 |          84.6 MB |       7 |        4822 |
| C   | room open, no peer                         |       7.4 |         107.5 MB |      17 |        6873 |
| D   | one peer, paused (host / join)             | 7.6 / 7.3 | 106.2 / 105.1 MB |      17 | 9843 / 6275 |
| E   | one peer, playing (host / join)            | 8.3 / 7.8 | 108.2 / 109.4 MB | 17 / 16 | 9841 / 6238 |
| F   | room open, `--no-mdns --no-dht --no-relay` |       7.2 |         108.6 MB |      17 |        6856 |

**B ≈ A** on every axis — the plan's sanity check. Linking 39 MB of Rust costs nothing at runtime as
long as no room is open; there are no static initializers doing work.

**Opening a room** (C vs B) costs **+1.2 pp CPU, +22.9 MB RSS, +10 threads**. The threads are the
`new_multi_thread` tokio runtime in `pipe.rs:304`, which sizes itself to `num_cpus` — 10 workers on
this 10-core machine, on top of a render loop that is strictly single-threaded. `vmmap` shows their
stacks adding 20 MB of reserved address space and ~1.5 MB resident. Physical footprint goes
203 MB → 221 MB.

**A connected peer adds almost nothing** over an open room: C → E-host is +0.9 pp CPU and +0.7 MB.
The snapshot traffic that `docs/p2p-protocol.md` budgets at ~1.5 KB × 8/s is not a measurable cost.

**Turning discovery off barely helps** (F vs C: 7.4 → 7.2 pp, inside the IQR). mDNS, DHT and relay
are not where the CPU goes.

### The per-frame tax

`p2p_poll` averaged 1146–1186 µs per frame (median bucket 1279 µs,
p99 about 2 ms). At 100 fps, polling with `timeout_ms = 0` used about
11% of wall time.

Scenario C paid the same cost with no peers. Each poll crossed into the
Tokio runtime through `runtime.block_on`. The roster check usually returned
early (p99 ≈ 1 µs). Sending cost about 191 µs at p99.

Vsync limits frame rate. Median frame times of 10.2 ms with the mesh and
12.3 ms without reflect different display refresh rates.

### The join stall

The render thread stalled once in each of the 13 joining runs.

| runs | scenario                                        | attributed to                         | measured                       |
| ---- | ----------------------------------------------- | ------------------------------------- | ------------------------------ |
| 5    | D-join (paused)                                 | `p2p_roster_tick`                     | 4.80, 4.92, 4.93, 4.94, 5.05 s |
| 5    | E-join (playing)                                | frame body; site not yet instrumented | 4.98, 5.05, 5.07, 5.31, 5.38 s |
| 3    | E-join, re-run with `p2p_send_own` instrumented | `p2p_send_own` → `mesh_send`          | 4.96, 4.99, 5.04 s             |

The first playing runs showed a stall outside the poll and roster spans.
Instrumenting `p2p_send_own` for three more runs located it in `mesh_send`.

The first mesh call after connecting blocked the joining peer. During
playback that was a send. While paused it was a roster or state read.
The host's longest roster check took 3.4 ms and its longest send took 650 µs.

The narrow range of delays suggests a five-second timeout in the join path.
These measurements do not identify its source.

**Playback impact at the measured revision**

- The window is frozen — `k2.present()` is not reached for 5 s.
- `update_sim` drops every tick that falls in the gap. At 120 BPM that is ~40 ticks; `src/main.odin`
  deliberately preserves phase (`app.accum = math.mod(...)`) and drops the overdue ticks, so notes
  are lost rather than bunched.
- Any note sustained at that moment stays on for 5 s, since `advance_notes` never runs.


## Method

The measurement script (`just measure [size|runtime|all]`) builds a
scratch copy under `bin/measure/work/`.

**Size baseline.** The original comparison substituted Odin stubs for the
mesh bindings and omitted the Rust archive. The script still writes a
`package main` stub at `src-nomesh/fofoca.odin`. The bindings now live in
`src/p2p/fofoca_ffi.odin`. Update the stub and its destination before
using the baseline to attribute size or runtime differences.

**Attribution.** Use `bloaty` when available. Otherwise estimate symbol
sizes from adjacent addresses in `nm -n` and demangle names with `c++filt`.
Assign each symbol to the first crate outside `core`, `alloc` and `std`.
Identify Odin symbols by their mangling. The unattributed share was 3.0%.

**Instrumentation.** `just profile` enables log-scale histograms for the
frame loop, mesh operations and startup. Percentiles use bucket upper
bounds, with about 19% worst-case error. Exclude the first two seconds
of frames to avoid font baking and window startup outliers.

`--profile-run=<seconds>` starts playback, samples for a fixed interval
and writes TSV on exit. Add `--profile-no-play` for paused runs.

**Release build.** With profiling disabled, section sizes and symbol sets
matched the uninstrumented build. Neither contained `prof` symbols.
Odin's counter suffixes on anonymous statics made even two unchanged
builds differ by 27,315 bytes.

**Sampling.** Capture RSS, VSZ and thread count once per second with `ps`.
Compute CPU usage from cumulative CPU time. Capture `footprint` and
`vmmap -summary` at 80% of each run.

For paired runs, read the creator's room hash from stdout and launch a
second peer with it. Sample both processes. Keep the creator alive until
it writes its histograms.

### Caveats

- One machine, one display, one session. The absolute %CPU is not portable; the A↔B↔C deltas are the
  transferable part.
- Both windows in a paired scenario open at the same default position, so the host is partly occluded
  by the joiner. Host CPU is therefore a lower bound. It is nonetheless consistently _higher_ than the
  joiner's, because the joiner spends 5 of its 60 s blocked.
- `VSZ` is not reported: it is ~466 GB in every scenario, including the no-mesh baseline, and carries
  no signal on macOS.
- The `frame_max` of ~0.5 s that appears in _every_ scenario, including no-mesh, is not the mesh. It
  survives the 2 s warm-up skip and has not been chased down.

## See also

- [`docs/p2p-protocol.md`](p2p-protocol.md) — the wire protocol and its bandwidth budget
- [`FORKED.md`](https://github.com/fofoca-network/fofoca/blob/main/FORKED.md) in the fofoca repo — fork provenance and the
  deliberate thin-LTO / no-`panic=abort` choices
- [`mesh-slimming.md`](https://github.com/fofoca-network/fofoca/blob/main/docs/mesh-slimming.md) — the crate split these
  measurements motivated (it used to live here)
- `src/profile.odin`, `scripts/measure-ffi-cost.sh`
