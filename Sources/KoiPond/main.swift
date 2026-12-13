import AppKit

let args = CommandLine.arguments
if args.count >= 5, args[1] == "--snapshot" {
    try saveSnapshot(args[2], swim: Float(args[3]) ?? 5, dance: Float(args[4]) ?? 0, show: args.contains("slow") ? .cinema : .party)
    exit(0)
}
if args.count == 5, args[1] == "--film" {
    try film(args[2], from: Float(args[3]) ?? 0, seconds: Float(args[4]) ?? 10)
    exit(0)
}
guard let renderer = try Renderer() else { fatalError("This Mac has no usable graphics device") }
let app = NSApplication.shared
let delegate = App(renderer: renderer, dance: args.contains("--slow") ? .cinema : args.contains("--dance") ? .party : nil)
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
