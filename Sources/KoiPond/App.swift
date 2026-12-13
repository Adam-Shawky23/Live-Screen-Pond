import AppKit
import IOKit.ps
import KoiCore
import QuartzCore
import ServiceManagement

final class PondView: NSView {
    let metal = CAMetalLayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        metal.pixelFormat = Renderer.format
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.isOpaque = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func makeBackingLayer() -> CALayer { metal }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let renderer: Renderer, pond = Pond(size: SIMD2(1440, 900), count: 13, seed: UInt64.random(in: 0...UInt64.max), hasSinger: true)
    private var mouth: Float = 0
    private let songs = NowPlaying(), ears = AudioTap()
    private var clock = BeatClock()
    private var window: NSWindow!, view: PondView!, link: CADisplayLink?
    private var status: NSStatusItem!
    private let songItem = NSMenuItem(title: "Nothing playing", action: nil, keyEquivalent: "")
    private let showItem = NSMenuItem(title: "Show pond", action: #selector(toggleShow), keyEquivalent: "")
    private let danceItem = NSMenuItem(title: "Dance now", action: #selector(toggleDance), keyEquivalent: "")
    private let slowItem = NSMenuItem(title: "Slow dance now", action: #selector(toggleSlow), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Start at login", action: #selector(toggleLogin), keyEquivalent: "")

    private var shown = true, forced: Pond.Show?, playing: Pond.Show?, onBattery = false
    private var lastFrame = 0.0, time = 0.0, lastBeat = 0, start = CACurrentMediaTime()
    private var stopLater: DispatchWorkItem?, clicks: Any?
    private let testing = CommandLine.arguments.contains("--test")   // keep drawing when covered, and print what happens
    private var frames = 0, hits = 0

    init(renderer: Renderer, dance: Pond.Show?) { self.renderer = renderer; forced = dance; super.init() }

    func applicationDidFinishLaunching(_: Notification) {
        makeWindow(); makeMenu()
        songs.onChange = { [weak self] in self?.songChanged($0) }
        songs.start()
        ears.onHit = { [weak self] t, s in
            guard let self else { return }
            self.clock.hit(at: t - self.start, strength: s); self.hits += 1
            if self.testing { print(String(format: "hit %.3f %.2f beat %.2f bpm %.1f", t - self.start, s, self.clock.beats(at: t - self.start), self.clock.bpm)); fflush(stdout) }
        }
        clicks = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            guard let self, self.isOverDesktop() else { return }
            self.pond.click(at: self.mouseInPond())
        }
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(place), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        nc.addObserver(self, selector: #selector(refresh), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.checkPower() }
        if testing {
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                guard let self else { return }
                print("fps \(self.frames) dancing \(self.pond.dancing) seen \(self.window.occlusionState.contains(.visible)) mouse \(self.overPond) caught \(self.pond.fish.filter(\.isCaught).count) hits \(self.hits) bpm \(Int(self.clock.bpm)) singing \(self.pond.singing) round \(self.pond.round?.number ?? -1) dark \(String(format: "%.2f", self.pond.dark)) lights \(self.pond.spotlights.count) mouth \(String(format: "%.2f", self.mouth)) | \(self.songItem.title)"); fflush(stdout); self.frames = 0
            }
        }
        checkPower(); refresh()
    }
    func applicationWillTerminate(_: Notification) { songs.stop(); ears.stop() }

    // MARK: Wallpaper window

    private func makeWindow() {
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)))   // above the wallpaper, below the icons
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.title = "Koi Pond"
        view = PondView(frame: .zero)
        view.metal.device = renderer.device
        window.contentView = view
        place()
        window.orderFront(nil)
        link = view.displayLink(target: self, selector: #selector(frame))
        link?.add(to: .main, forMode: .common)
    }

    @objc private func place() {
        let builtIn = NSScreen.screens.first {
            CGDisplayIsBuiltin($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0) != 0
        }
        guard let s = builtIn ?? NSScreen.main else { return }
        window.setFrame(s.frame, display: true)
        view.metal.contentsScale = s.backingScaleFactor
        view.metal.drawableSize = CGSize(width: s.frame.width * s.backingScaleFactor, height: s.frame.height * s.backingScaleFactor)
        pond.resize(SIMD2(Float(s.frame.width), Float(s.frame.height)))
    }

    /// Draw only when the pond can be seen; listen only while it is dancing.
    @objc private func refresh() {
        let visible = shown && window.occlusionState.contains(.visible)
        link?.isPaused = !(visible || testing)
        let fps: Float = onBattery ? 30 : 60
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: fps, maximum: fps, preferred: fps)
        if let s = forced ?? playing { pond.show = s; pond.dancing = true } else { pond.dancing = false }
        pond.dancing && (visible || testing) ? ears.start() : ears.stop()
    }

    private func checkPower() {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let battery = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String == kIOPMBatteryPowerKey
        if battery != onBattery { onBattery = battery; refresh() }
    }

    @objc private func frame(_ l: CADisplayLink) {
        autoreleasepool {
            let now = CACurrentMediaTime()
            let dt = min(now - lastFrame, 0.05); lastFrame = now
            time = (time + dt).truncatingRemainder(dividingBy: 36_000)
            let beats = clock.advance(to: now - start + 0.03)   // a touch early: drawing takes a moment to reach the screen
            let slow = pond.show == .cinema
            if pond.dancing, Int(beats) != lastBeat, Int(beats) % (slow ? 4 : 2) == 0 { slow ? pond.rippleFromStar() : pond.addRipple(strength: 1) }
            lastBeat = Int(beats)
            followMouse(now)
            pond.step(dt: Float(dt), beats: beats)
            guard let d = view.metal.nextDrawable(), let c = renderer.queue.makeCommandBuffer() else { return }
            renderer.draw(pond, time: Float(time), mouth: pond.singer == nil ? 0 : sing(now, dt), into: d.texture, commands: c)
            c.present(d); c.commit(); frames += 1
        }
    }

    /// How open the singer's mouth is: follows the music, or sings along by itself when no sound can be heard.
    private func sing(_ now: Double, _ dt: Double) -> Float {
        var open = ears.voice.level
        if now - ears.voice.time > 3 { let t = Float(time); open = max(0, sin(t * 11) * (0.55 + 0.45 * sin(t * 2.3)) * (sin(t * 0.9) > -0.5 ? 1 : 0)) }
        mouth += (open - mouth) * Float(1 - exp(-dt * 22))
        return mouth
    }

    // MARK: Mouse

    private var overPond = false, lastLook = 0.0

    /// Fish only notice the mouse on the bare desktop, not while it is over a window.
    private func followMouse(_ now: Double) {
        if now - lastLook > 0.1 { lastLook = now; overPond = isOverDesktop() }
        pond.pointer = overPond ? mouseInPond() : nil
    }
    private func mouseInPond() -> V2 {
        let m = NSEvent.mouseLocation, f = window.frame
        return V2(Float(m.x - f.minX), Float(f.maxY - m.y))
    }
    private func isOverDesktop() -> Bool {
        let m = NSEvent.mouseLocation
        guard window.frame.contains(m) else { return false }
        let top = NSWindow.windowNumber(at: m, belowWindowWithWindowNumber: 0)
        guard top > 0 else { return true }
        var id: UnsafeRawPointer? = UnsafeRawPointer(bitPattern: top)
        guard let ids = CFArrayCreate(nil, &id, 1, nil),
              let info = (CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]])?.first,
              let layer = info[kCGWindowLayer as String] as? Int else { return false }
        return layer < 0   // the wallpaper and desktop icons sit below every ordinary window
    }

    // MARK: Songs

    private func songChanged(_ s: Song) {
        songItem.title = s.title.isEmpty ? "Nothing playing" : (s.playing ? "Playing: " : "Paused: ") + [s.title, s.artist].filter { !$0.isEmpty }.joined(separator: " · ")
        let now = s.playing ? ArtistMatcher.show(title: s.title, artist: s.artist) : nil
        stopLater?.cancel()
        if let now {
            if playing != now { clock = BeatClock(expected: now == .cinema ? 114 : nil); clock.advance(to: CACurrentMediaTime() - start); playing = now; refresh() }
        } else if playing != nil {
            // Wait a moment, so a short gap doesn't break the dance.
            let w = DispatchWorkItem { [weak self] in self?.playing = nil; self?.refresh() }
            stopLater = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: w)
        }
    }

    // MARK: Menu

    private func makeMenu() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "fish.fill", accessibilityDescription: "Koi Pond")
        let m = NSMenu(); m.delegate = self
        songItem.isEnabled = false
        let quit = NSMenuItem(title: "Quit Koi Pond", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        for i in [showItem, danceItem, slowItem, loginItem] { i.target = self }
        m.items = [songItem, .separator(), showItem, danceItem, slowItem, loginItem, .separator(), quit]
        status.menu = m
    }
    func menuNeedsUpdate(_: NSMenu) {
        showItem.state = shown ? .on : .off
        danceItem.state = forced == .party ? .on : .off
        slowItem.state = forced == .cinema ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
    @objc private func toggleShow() { shown.toggle(); shown ? window.orderFront(nil) : window.orderOut(nil); refresh() }
    @objc private func toggleDance() { forced = forced == .party ? nil : .party; refresh() }
    @objc private func toggleSlow() { forced = forced == .cinema ? nil : .cinema; refresh() }
    @objc private func toggleLogin() {
        do { SMAppService.mainApp.status == .enabled ? try SMAppService.mainApp.unregister() : try SMAppService.mainApp.register() }
        catch { NSAlert(error: error).runModal() }
    }
}
