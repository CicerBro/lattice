# Milestones 5 to 7

The release tests use the original Mac and SwiftPM toolchain. The server now includes three joined Space levels and additional room, membership and media activity. Timings are local estimates. They do not measure display latency or remote homeserver performance.

- Five repeated text height passes over 1,135 rows had a median of 15.81 ms before caching and 1.03 ms after. The sum of the heights across all five passes stayed at 488,060 points. Edits and width changes invalidate the affected measurements.
- A 32-request loader probe cancelled half its simulated requests after 15 ms. All 32 started concurrently in the original implementation. With the new scheduler, 16 started with at most four concurrent requests. This test measures scheduling, not bytes saved.
- On the same milestone 7 fixture, waiting for the SwiftUI view task yielded 88.2 ms p95 from selection to first model update. Starting the subscription at selection yielded 81.9 ms. Both observations are from 500-switch runs. The milestone 4 number was 66.0 ms with a smaller fixture.
- The initial 200-switch preview measured 282 MiB at startup, 262 MiB during interaction and 88 MiB at rest. A milestone 7 comparison run showed 273, 255 and 83 MiB respectively. During a 235 MiB sample, macOS attributed 171 MiB to unmapped graphics memory. These peaks vary, and one live development run sampled 304 MiB after 100 switches. Short tests do not establish a memory ceiling.
- Stripping local symbols from the packaged executable reduced its size from about 72 to 50 MiB. The original SwiftPM product keeps its symbols.

## Final local release 0.7.0

The arm64 release on the expanded loopback fixture measured 103 MiB initially, 104 MiB at 100 switches, 108 MiB at 250, 114 MiB at 500 and 115 MiB after three seconds of rest. Room selection to first model update was 78.6 ms at p95. The test waits for both fixture room IDs and checks the selected room before timing. A previous run had only six initial messages. Waiting for two rooms by count did not establish that the intended rooms were both present.

The preview check used 63 MiB initially, 80 MiB after 100 switches and 85 MiB after scrolling 1,135 rows. Scroll and layout p95 was 1.48 ms. The repeated height pass took 0.72 ms at median. In a separate sampled run the launch peak was 274 MiB, the 200-switch peak was 257 MiB and the footprint after four seconds of rest was 86 MiB. Window graphics still need investigation.

# Milestone 4 memory investigation

Run `python3 tools/profile.py --rooms-only` for 200 switches and four seconds of rest. Omit the option for the profile cards, typing, room changes and scrolling test. The sampler launches a fresh preview, samples physical and resident memory every 25 ms and captures macOS footprint reports in a temporary directory. These tests never attach to the signed-in process.

The original launch peaks were 335, 338 and 358 MiB. One 302 MiB sample included 193 MiB of unmapped graphics memory and 77 MiB of Core Animation allocations. The same process later reported 66 MiB, with about 3 MiB and 2 MiB in those categories. In a separate interaction sample, graphics accounted for 205 MiB of 298 MiB. The high values also occur without the Matrix SDK connected.

Deferring the full-window login gradient while resuming a session reduced startup peaks to 284, 307 and 301 MiB in the trial. Disabling popover animation had little effect on interaction peaks, so the change to popovers was reverted. In the retained build a mixed run reached 283 MiB at launch and 421 MiB during interaction, ending at 87 MiB. The room-only run reached 259 MiB during switching and settled at 84 MiB. The categories indicate transient graphics allocations. Further work is needed to isolate specific surfaces and assess longer-term heap growth.

## Milestone 4 loopback run

The release build with activity indicators, receipts and the Matrix notification listener used 96 MiB after five seconds, 101 MiB after 100 switches, 102 MiB after 250 and 109 MiB after 500. It measured 113 MiB three seconds later. The 95th percentile from selection to first model update was 66.0 ms. This run sampled every 50 switches and used a small local account. It cannot exclude shorter peaks between samples. The native notification permission prompt and banners were excluded.

The final preview check measured 65 MiB initially, 82 MiB after 100 switches and 87 MiB after scrolling through 1,135 rows. The synchronous scroll and layout p95 was 2.39 ms. This check simulates focus on the real table to test read timing without depending on which app is active.

# Milestone 3 measurements

The release build used the same local setup described below. The new fixture adds several devices, cross-signing, encrypted key backup, history recovery and two verification flows. The app listens for verification requests during the benchmark. The Account screenshot was taken after the last sample.

| Sample | Physical footprint |
| --- | ---: |
| Five seconds after choosing the history room | 95 MiB |
| 100 switches | 100 MiB |
| 250 switches | 101 MiB |
| 500 switches | 109 MiB |
| Three seconds after switching | 128 MiB |

Selection to first event took 69.9 ms at p95, up from 56.0 ms in the milestone 2 fixture. The extra 19 MiB sampled after the last switch and the slower timing warrant profiling. The fixture changed, so these runs cannot isolate the cause.

Two preview checks measured 63 and 64 MiB after launch, 93 and 81 MiB after 100 switches, and 99 and 88 MiB after scrolling 1,135 messages. Scroll and layout p95 was 2.15 and 2.03 ms. An earlier preview sample reached 238 MiB before returning to 85 MiB after switching. The intermittent peaks remain unresolved.

# Milestone 2 measurements

The final release run used the same Mac, toolchain and sampling method as milestone 1. The loopback server now includes a Space, an authenticated avatar and encrypted attachment and reaction traffic. The room selection timings include sync and model updates. The two milestones use different fixtures.

| Sample | Physical footprint |
| --- | ---: |
| Five seconds after choosing the history room | 94 MiB |
| 100 switches | 97 MiB |
| 250 switches | 98 MiB |
| 400 switches | 279 MiB |
| 450 switches | 110 MiB |
| 500 switches | 112 MiB |
| Three seconds after switching | 111 MiB |

Selection to first event took 56.0 ms at p95. Two preceding 500-switch runs finished at 104 and 108 MiB with p95 times of 59.0 and 59.9 ms. The high sample at 400 switches fell by 169 MiB before the next reading. The source of this transient allocation remains unknown. The samples are spaced 50 switches apart and can miss peaks.

In a separate preview run, physical footprint started at 65 MiB, reached 76 MiB after 100 switches and measured 81 MiB after scrolling 1,135 messages. Synchronous scroll and layout time was 1.65 ms at p95. The test verifies both following the latest message and holding position while attaching a file in older history.

Run `LONG_RUN=1 tools/selftest.sh --live` and `tools/snap.sh` after a release build. These tests use small local fixtures. Test a much larger image-heavy account and profile the transient allocations before setting a memory budget. The 32 MiB NSCache target applies only to cached decoded images.

# Milestone 1 measurements

Local arm64 Mac, macOS 27.3, Swift 6.4.4, MatrixRustSDK 26.12.21, release configuration. Tests sample process physical footprint with proc_pid_rusage. Run ./build.sh first. Measurements vary with display and system activity.

## Live sync

Run `LONG_RUN=1 tools/selftest.sh --live`. This uses a fresh loopback Synapse, one app account, two joined rooms and 65 seeded history messages. The second account is used by the encrypted delivery check. Switch rapidly between a history room and an encrypted room and wait for the first visible model on each switch. The stopwatch samples at roughly 5 ms intervals and does not measure screen presentation.

| Final run | MiB |
| --- | ---: |
| Five seconds after choosing the history room | 86 |
| 100 switches | 90 |
| 250 switches | 91 |
| 500 switches | 99 |
| Three seconds after the last switch | 98 |

Selection to first event had a 95th percentile of 40.4 ms. This tiny local dataset cannot predict a large federated account's performance.

An earlier run grew from 80 to 115 MiB. The heap showed about 500 extra NSTextViewSharedData objects. Reusing the composer and message table reduced that class count to three and brought growth down to 13 MiB in the first repeat. Some growth remains. A separate development run briefly reached 285 MiB before dropping to 119 MiB. The cause of these intermittent peaks is unresolved.

## Rendering

Run `tools/snap.sh`. A separate preview process simulates Return, Shift-Return, a reply, draft restoration and 100 room changes. It adds 25 pages, scrolls into the middle, verifies the same top visible event on three more prepends, and makes 199 scroll requests. With 1,134 rows of sample content, synchronous scroll, layout and display calls took 1.51 ms at p95. This excludes GPU presentation and is not an FPS result. Footprint was 53 MiB initially, 225 MiB immediately after switching and 54 MiB after scrolling.

## Follow-up

Profile transient peaks, test hundreds of rooms with realistic media, and trace retained allocations over a longer session. The table reuses cells but keeps the active room's loaded post values until a room switch. Long histories still need a limit and a reload strategy.
