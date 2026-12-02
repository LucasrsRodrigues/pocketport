import AppKit
import AppUI

// swift run Snapshots [pasta]: gera PNGs das telas (claro/escuro) com aparelhos de mentira,
// para comparar com o Figma (página 06) sem abrir o app nem ligar um cabo.

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "docs/images/screens")
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

MainActor.assumeIsolated {
    try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    for scene in SnapshotSupport.Scene.allCases {
        for dark in [false, true] {
            var window: NSWindow?
            Task { window = await SnapshotSupport.window(scene, dark: dark) }
            spin(scene == .copying ? 2.0 : 1.2)
            guard let w = window else { print("✗ \(scene.rawValue)"); continue }
            let file = out.appendingPathComponent("\(scene.rawValue)-\(dark ? "escuro" : "claro").png")
            try? SnapshotSupport.png(w)?.write(to: file)
            print("✓ \(file.lastPathComponent)")
            w.orderOut(nil)
        }
    }
}
