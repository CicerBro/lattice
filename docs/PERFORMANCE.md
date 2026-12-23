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
