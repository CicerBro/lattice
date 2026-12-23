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
