import Foundation

struct Song: Equatable, Decodable {
    var app = "", title = "", artist = ""
    var playing = false
}

/// Reads macOS "Now Playing" through a small helper (`osascript`), because macOS
/// no longer lets ordinary apps read it directly. Restarts the helper if it dies.
final class NowPlaying {
    var onChange: ((Song) -> Void)?
    private var process: Process?
    private var buffer = Data()
    private var current = Song()
    private var stopped = false

    static let script = """
    function run() {
      $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
      const R = $.NSClassFromString('MRNowPlayingRequest');
      const out = $.NSFileHandle.fileHandleWithStandardOutput;
      const get = f => { try { const v = ObjC.deepUnwrap(f()); return v === undefined || v === null ? '' : v; } catch (e) { return ''; } };
      for (let i = 0; i < 1800; i++) {   // then exit, so memory never builds up; the app starts a fresh one
        const info = k => String(get(() => R.localNowPlayingItem.nowPlayingInfo.valueForKey('kMRMediaRemoteNowPlayingInfo' + k)));
        const s = { app: String(get(() => R.localNowPlayingPlayerPath.client.bundleIdentifier)),
                    title: info('Title'), artist: info('Artist'), playing: get(() => R.localIsPlaying) === true };
        out.writeData($(JSON.stringify(s) + '\\n').dataUsingEncoding($.NSUTF8StringEncoding));
        $.NSThread.sleepForTimeInterval(1);
      }
    }
    """

    func start() {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-l", "JavaScript", "-e", Self.script]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.receive(d) }
        }
        p.terminationHandler = { [weak self] p in
            let refreshed = p.terminationReason == .exit && p.terminationStatus == 0
            DispatchQueue.main.async {
                guard let self, !self.stopped else { return }
                self.buffer.removeAll()
                if refreshed { self.start(); return }
                self.update(Song())
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if !self.stopped { self.start() } }
            }
        }
        do { try p.run(); process = p } catch { NSLog("Song reader could not start: \(error)") }
    }

    func stop() { stopped = true; process?.terminate() }

    private func receive(_ d: Data) {
        buffer.append(d)
        while let i = buffer.firstIndex(of: 10) {
            let line = buffer[buffer.startIndex..<i]
            if let s = try? JSONDecoder().decode(Song.self, from: Data(line)) { update(s) }
            buffer.removeSubrange(buffer.startIndex...i)
        }
    }
    private func update(_ s: Song) { if s != current { current = s; onChange?(s) } }
}
