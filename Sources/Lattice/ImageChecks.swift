import LatticeKit
import AppKit

private actor ImageProbe {
    var peak = 0
    var started = 0
    private var running = 0

    func decode() async {
        running += 1
        started += 1
        peak = max(peak, running)
        try? await Task.sleep(for: .milliseconds(50))
        running -= 1
    }
}

func checkImageQueue() async {
    let window = CGSize(width: 1248, height: 904)
    let panorama = CGSize(width: 2400, height: 480)
    let portrait = CGSize(width: 300, height: 1200)
    let photo = CGSize(width: 1024, height: 768)
    guard ImageViewer.fittedSize(panorama, in: window) == CGSize(width: 1200, height: 240),
          ImageViewer.fittedSize(portrait, in: window) == CGSize(width: 200, height: 800),
          ImageViewer.fittedSize(photo, in: CGSize(width: 1248, height: 872)) == photo,
          ImageViewer.fittedSize(panorama, in: CGSize(width: 848, height: 600)) == CGSize(width: 800, height: 160)
    else { exit(56) }

    let pictures = Pictures()
    let probe = ImageProbe()
    var jobs = [Task<Void, Never>]()
    for i in 0..<32 {
        jobs.append(Task {
            _ = await pictures.image("source-\(i)") {
                await probe.decode()
                return nil
            }
        })
    }
    try? await Task.sleep(for: .milliseconds(15))
    for job in jobs.suffix(16) { job.cancel() }
    for job in jobs { await job.value }
    let peak = await probe.peak
    let count = await probe.started
    print("Image requests started", count, "max concurrent", peak)
    guard peak <= 4, count >= 16, count <= 20 else { exit(56) }
}
