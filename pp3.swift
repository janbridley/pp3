// pp3.swift: a horizontal PP3 battery readout in the menu bar. IOKit pushes updates.
//
//   run:   swift pp3.swift (or: swiftc -O pp3.swift -o pp3)

import AppKit
import CoreText
import IOKit.ps

/// Hide rules for the menu bar.
///
/// `hideAbove` is a percentage, and a value of 100 means "never".
typealias Settings = (hideWhenCharging: Bool, hideAbove: Int)

/// One reading of the system battery.
struct Battery {
    var present = false
    var percentage = 0
    var charging = false
}

/// The canvas for the status icon, in points: the 60 x 32 design grid at half scale.
let batteryGlyphSize = CGSize(width: 30, height: 16)

/// One terminal: flat where it meets the casing, rounded where it sticks out.
///
/// Parameters
/// ----------
/// y : The lower edge of the terminal, in the 60 x 32 design units of the icon.
/// length : How far the terminal sticks out past x 50.
///
/// returns: An open path. The edge of the casing closes the left end.
func terminalPath(y: CGFloat, length: CGFloat) -> CGPath {
    let radius: CGFloat = 1.2
    let right = 50 + length
    let top = y + 6.5
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 50, y: y))
    path.addLine(to: CGPoint(x: right - radius, y: y))
    path.addArc(
        center: CGPoint(x: right - radius, y: y + radius), radius: radius,
        startAngle: -.pi / 2, endAngle: 0, clockwise: false)
    path.addLine(to: CGPoint(x: right, y: top - radius))
    path.addArc(
        center: CGPoint(x: right - radius, y: top - radius), radius: radius,
        startAngle: 0, endAngle: .pi / 2, clockwise: false)
    path.addLine(to: CGPoint(x: 50, y: top))
    return path
}

/// The cap between the lid seam and the end of the casing.
///
/// returns: The closed cap outline. The cap uses the 2.5 corner radius of the casing,
/// so a fill held inside this path meets the outline exactly.
func capPath() -> CGMutablePath {
    let cap = CGMutablePath()
    cap.move(to: CGPoint(x: 44, y: 3))
    cap.addLine(to: CGPoint(x: 47.5, y: 3))
    cap.addArc(
        center: CGPoint(x: 47.5, y: 5.5), radius: 2.5,
        startAngle: -.pi / 2, endAngle: 0, clockwise: false)
    cap.addLine(to: CGPoint(x: 50, y: 26.5))
    cap.addArc(
        center: CGPoint(x: 47.5, y: 26.5), radius: 2.5,
        startAngle: 0, endAngle: .pi / 2, clockwise: false)
    cap.addLine(to: CGPoint(x: 44, y: 29))
    cap.closeSubpath()
    return cap
}

/// The SF Symbols `bolt.fill` outline, in the units of the symbol.
///
/// returns: The filled bolt. The code uses it only as a hole in the charging cap.
func boltPath() -> CGPath {
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    let path = CGMutablePath()
    path.move(to: p(8.035, 41.916))
    path.addQuadCurve(to: p(8.218, 42.722), control: p(8.035, 42.346))
    path.addQuadCurve(to: p(8.701, 43.506), control: p(8.400, 43.098))
    path.addLine(to: p(33.773, 74.873))
    path.addQuadCurve(to: p(35.084, 75.818), control: p(34.375, 75.646))
    path.addQuadCurve(to: p(36.362, 75.700), control: p(35.793, 75.990))
    path.addQuadCurve(to: p(37.146, 74.733), control: p(36.932, 75.410))
    path.addQuadCurve(to: p(37.018, 73.111), control: p(37.361, 74.057))
    path.addLine(to: p(28.660, 50.510))
    path.addLine(to: p(44.430, 50.510))
    path.addQuadCurve(to: p(45.644, 50.048), control: p(45.182, 50.510))
    path.addQuadCurve(to: p(46.105, 48.920), control: p(46.105, 49.586))
    path.addQuadCurve(to: p(45.934, 48.125), control: p(46.105, 48.512))
    path.addQuadCurve(to: p(45.461, 47.330), control: p(45.762, 47.738))
    path.addLine(to: p(20.389, 15.963))
    path.addQuadCurve(to: p(19.078, 15.028), control: p(19.787, 15.211))
    path.addQuadCurve(to: p(17.800, 15.146), control: p(18.369, 14.846))
    path.addQuadCurve(to: p(17.005, 16.113), control: p(17.230, 15.447))
    path.addQuadCurve(to: p(17.145, 17.725), control: p(16.779, 16.779))
    path.addLine(to: p(25.480, 40.348))
    path.addLine(to: p(9.732, 40.348))
    path.addQuadCurve(to: p(8.497, 40.799), control: p(8.959, 40.348))
    path.addQuadCurve(to: p(8.035, 41.916), control: p(8.035, 41.250))
    path.closeSubpath()
    return path
}

/// Draw the casing, the cap, and the reading. The design grid is 60 x 32 units.
///
/// On battery, the cap works as a gauge. The fill starts at the bottom edge of the cap
/// and rises to the reading. The fill is held inside the cap path, so it follows the
/// curves of the casing exactly and never crosses the outline. On external power, the
/// cap fills solid and the bolt is knocked out of it with the even-odd rule. The reading
/// is drawn last, on top of the fill, so it stays readable at every level.
///
/// Parameters
/// ----------
/// context : The context to draw into. The origin is at the lower left corner.
/// battery : The reading to show. A missing battery draws a dash and an empty cap.
func drawBatteryGlyph(_ context: CGContext, _ battery: Battery) {
    context.saveGState()
    context.scaleBy(x: batteryGlyphSize.height / 32, y: batteryGlyphSize.height / 32)
    context.setFillColor(gray: 0, alpha: 1)
    context.setStrokeColor(gray: 0, alpha: 1)
    context.setLineWidth(1.8)

    context.addPath(
        CGPath(
            roundedRect: CGRect(x: 4, y: 3, width: 46, height: 26),
            cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
    context.move(to: CGPoint(x: 44, y: 3))  // the lid seam, in both states
    context.addLine(to: CGPoint(x: 44, y: 29))
    context.addPath(terminalPath(y: 18.5, length: 3.5))  // upper, narrow
    context.addPath(terminalPath(y: 7, length: 4.5))  // lower, wide
    context.strokePath()

    if battery.charging {
        let cap = capPath()
        cap.addPath(
            boltPath(),
            transform: CGAffineTransform(
                a: 0.099815, b: 0, c: 0, d: 0.099815, tx: 44.298, ty: 11.466))
        context.addPath(cap)
        context.fillPath(using: .evenOdd)
    } else if battery.present, battery.percentage > 0 {
        // The gauge: the reading as a share of the cap height, held in the cap curves.
        context.saveGState()
        context.addPath(capPath())
        context.clip()
        context.fill(
            CGRect(x: 44, y: 3, width: 6, height: 26 * CGFloat(battery.percentage) / 100))
        context.restoreGState()
    }

    let font = NSFont.monospacedDigitSystemFont(ofSize: 18, weight: .bold)
    let reading = battery.present ? "\(battery.percentage)" : "\u{2014}"
    let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: reading, attributes: [.font: font]))
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    context.textPosition = CGPoint(
        x: 24 - bounds.width / 2 - bounds.minX,
        y: 16 - bounds.height / 2 - bounds.minY)
    CTLineDraw(line, context)
    context.restoreGState()
}

let powerSourceChanged = Notification.Name("pp3.powerSourceChanged")
let revealRequested = Notification.Name("pp3.reveal")

/// The absolute path of this binary. The app uses this path to start itself again and
/// to write the LaunchAgent plist.
///
/// returns: The executable URL.
func currentExecutable() -> URL {
    let argument = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    guard argument.pathExtension != "swift", let path = processPath(getpid()) else {
        return argument
    }
    // The kernel reports the path as absolute and real. Standardizing the path would
    // change /private/tmp to /tmp and break the lock-owner check.
    return URL(fileURLWithPath: path)
}

/// Take a single-instance lock for an unbundled binary and record the pid of the owner.
///
/// Parameters
/// ----------
/// path : The lock file. This func creates and holds it for the lifetime of the process
///
/// returns: True when this process holds the lock.
func acquireLock(_ path: String) -> Bool {
    let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
    guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
        if fd >= 0 { close(fd) }
        return false
    }
    let pid = "\(getpid())\n"
    ftruncate(fd, 0)
    _ = pid.withCString { write(fd, $0, strlen($0)) }
    return true
}

/// The pid in the lock file, if it still names a live copy of this binary.
///
/// A crash leaves the file behind, and the system can reuse pids. This function checks
/// the executable of the owner before it sends a signal.
///
/// Parameters
/// ----------
/// path : The lock file to read.
///
/// returns: The pid, or nil when the file is missing, malformed, or stale.
func lockOwner(_ path: String) -> pid_t? {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8),
        let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)),
        pid > 1, processPath(pid) == currentExecutable().path
    else { return nil }
    return pid
}

/// The executable that a live process runs.
///
/// Parameters
/// ----------
/// pid : The process to query.
///
/// returns: The absolute path of the executable, or nil when the process is gone.
func processPath(_ pid: pid_t) -> String? {
    var buffer = [UInt8](repeating: 0, count: 4096)
    let length = buffer.withUnsafeMutableBytes {
        proc_pidpath(pid, $0.baseAddress, UInt32($0.count))
    }
    guard length > 0 else { return nil }
    return String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
}

/// Re-exec the app in detached mode and terminate. Do nothing when the app is already
/// detached.
///
/// A direct terminal launch returns immediately. The child gets its own session
/// (`POSIX_SPAWN_SETSID`) and /dev/null stdio. The function skips this step when the app
/// is already detached, when launchd is the parent, and under `swift pp3.swift`.
///
/// returns: Nothing on the detached path. On the other paths, the process exits with
/// code 0 and does not return.
func detachIfInteractive() {
    if getenv("PP3_DETACHED") != nil { return }
    if getppid() == 1 { return }  // launchd is the parent. This is LaunchAgent behavior.
    let argv0 = currentExecutable()
    guard argv0.pathExtension != "swift" else { return }
    setenv("PP3_DETACHED", "1", 1)
    var pid: pid_t = 0
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDWR, 0)
    posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_RDWR, 0)
    posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_RDWR, 0)
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
    var argv: [UnsafeMutablePointer<CChar>?] = [strdup(argv0.path), nil]
    defer { argv.forEach { free($0) } }
    if posix_spawn(&pid, argv0.path, &actions, &attr, &argv, environ) == 0 {
        exit(0)
    }
    posix_spawn_file_actions_destroy(&actions)
    posix_spawnattr_destroy(&attr)
    // The spawn failed. Continue and run in the foreground.
}

/// The IOKit power source push callback.
///
/// The callback runs on the main run loop, where the app installs the source. So the
/// notification arrives on the main thread. (C function pointers cannot capture state,
/// so the callback has no state.)
func powerSourcePushed(_: UnsafeMutableRawPointer?) {
    NotificationCenter.default.post(name: powerSourceChanged, object: nil)
}

/// Read the internal battery from IOKit. IOKit is the only public source for this reading.
///
/// returns: The current reading. `present` is false on a machine without a battery.
func readBattery() -> Battery {
    var battery = Battery()
    guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return battery }
    let sources = IOPSCopyPowerSourcesList(snapshot).takeRetainedValue() as [CFTypeRef]
    for source in sources {
        guard let raw = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue(),
            let info = raw as? [String: Any],
            info[kIOPSIsPresentKey] as? Bool ?? true
        else { continue }
        if let type = info[kIOPSTypeKey] as? String, type != kIOPSInternalBatteryType {
            continue  // A UPS or a peripheral. This is not the cell of the Mac.
        }
        let current = info[kIOPSCurrentCapacityKey] as? Int ?? 0
        let full = info[kIOPSMaxCapacityKey] as? Int ?? 100
        battery.present = true
        battery.percentage = full > 0 ? min(100, current * 100 / full) : 0
        // "Charging" here means "on external power". macOS holds a full or optimized
        // battery without charging it. Those are the plugged-in hours that the hide rule
        // is meant to cover.
        battery.charging = info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        return battery
    }
    return battery
}

/// Own the status item and re-read the battery when IOKit pushes a change.
///
/// There is no polling timer. `IOPSNotificationCreateRunLoopSource` fires on any power
/// source change, such as a percentage change, a charging state change, or a power
/// connection change. A wake also refreshes the reading after sleep.
final class PP3: NSObject, NSApplicationDelegate {
    /// The hide rules. The app remembers them across launches. The LaunchAgent can start
    /// the app at login.
    private var settings: Settings = (
        hideWhenCharging: UserDefaults.standard.bool(forKey: "hideWhenCharging"),
        hideAbove: UserDefaults.standard.object(forKey: "hideAbove") as? Int ?? 100
    )
    private var battery = Battery()
    private var statusItem: NSStatusItem?
    private var activity: NSObjectProtocol?  // App Nap opt-out. Keep this object retained.
    private var revealed = false  // A second launch asked to show the icon.
    private let agentPlist = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/local.pp3.plist")

    /// Install the icon. Subscribe to the IOKit push source. Draw the first image.
    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: powerSourceChanged, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(reveal), name: revealRequested, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(refresh), name: NSWorkspace.didWakeNotification, object: nil)
        let push = IOPSNotificationCreateRunLoopSource(powerSourcePushed, nil)?
            .takeRetainedValue()
        if let push {
            CFRunLoopAddSource(CFRunLoopGetMain(), push, .commonModes)  // The loop retains it.
        }
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "battery readout")
        refresh()
    }

    /// Build the template image for one reading. The image includes the number.
    ///
    /// returns: The glyph, redrawn on demand at the scale the menu bar asks for.
    private func statusImage(_ battery: Battery) -> NSImage {
        let image = NSImage(size: batteryGlyphSize, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            drawBatteryGlyph(context, battery)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Re-read the battery. Apply the hide rules. Redraw the icon.
    @MainActor @objc private func refresh() {
        battery = readBattery()
        let allowed = hideRulesAllow
        if allowed { revealed = false }  // A reveal lasts until the hide rules allow the icon.
        statusItem?.button?.image = statusImage(battery)
        statusItem?.button?.setAccessibilityLabel(statusText)
        statusItem?.isVisible = revealed || allowed
        rebuildMenu()
    }

    /// Whether the hide rules alone keep the icon in the menu bar.
    @MainActor private var hideRulesAllow: Bool {
        guard battery.present else { return true }  // No battery. Always show the icon.
        if settings.hideWhenCharging && battery.charging { return false }
        return battery.percentage <= settings.hideAbove
    }

    /// Bring the icon back after a second launch. This action ignores the hide rules.
    @MainActor @objc private func reveal() {
        revealed = true
        refresh()
    }

    /// The top line of the menu. It shows the current reading as words.
    private var statusText: String {
        guard battery.present else { return "No battery" }
        return "Battery: \(battery.percentage)%" + (battery.charging ? ", charging" : "")
    }

    /// Change the charging rule. Save the new value. Apply the hide rules again.
    @MainActor @objc private func toggleHideWhenCharging() {
        settings.hideWhenCharging.toggle()
        saveSettings()
        refresh()
    }

    /// Set the threshold. A tag is a percentage. A tag of 100 means "Never".
    @MainActor @objc private func pickHideAbove(_ sender: NSMenuItem) {
        settings.hideAbove = sender.tag
        saveSettings()
        refresh()
    }

    /// Write the hide rules to the defaults domain of the app. The domain name is the
    /// binary name.
    @MainActor private func saveSettings() {
        let defaults = UserDefaults.standard
        defaults.set(settings.hideWhenCharging, forKey: "hideWhenCharging")
        defaults.set(settings.hideAbove, forKey: "hideAbove")
    }

    /// The per-user LaunchAgent configures login launches for the unbundled binary.
    private func launchAtLoginEnabled() -> Bool {
        FileManager.default.fileExists(atPath: agentPlist.path)
    }

    /// Install or remove the per-user LaunchAgent.
    @MainActor @objc private func toggleLaunchAtLogin() {
        let fm = FileManager.default
        defer { rebuildMenu() }
        do {
            if launchAtLoginEnabled() {
                guard unlink(agentPlist.path) == 0 else {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
            } else {
                let executable = currentExecutable()
                guard executable.pathExtension != "swift",
                    fm.isExecutableFile(atPath: executable.path)
                else {
                    showLoginError("Start pp3 from a compiled binary to enable Launch at Login.")
                    return
                }
                let plist: [String: Any] = [
                    "Label": "local.pp3",
                    "ProgramArguments": [executable.path],
                    "RunAtLoad": true,
                ]
                let data = try PropertyListSerialization.data(
                    fromPropertyList: plist, format: .xml, options: 0)
                try fm.createDirectory(
                    at: agentPlist.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: agentPlist, options: .atomic)
            }
        } catch {
            showLoginError(error.localizedDescription)
        }
    }

    @MainActor private func showLoginError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Couldn’t change Launch at Login"
        alert.informativeText = message
        alert.runModal()
    }

    /// Display the checkmark in the shortcut column. The trailing thin space keeps a
    /// checkmark keystroke from matching the display string.
    @MainActor private func checkmark(_ item: NSMenuItem, on: Bool) {
        item.keyEquivalent = on ? "✓\u{2009}" : ""
        item.keyEquivalentModifierMask = []
    }

    /// Build the threshold picker in 10% steps. The first item is Never (100).
    @MainActor private func thresholdMenu() -> NSMenu {
        let menu = NSMenu()
        menu.items = [100, 10, 20, 30, 40, 50, 60, 70, 80, 90].map { value in
            let item = NSMenuItem(
                title: value == 100 ? "Never" : "\(value)%",
                action: #selector(pickHideAbove(_:)), keyEquivalent: "")
            item.target = self
            item.tag = value
            item.state = value == settings.hideAbove ? .on : .off
            return item
        }
        return menu
    }

    /// Rebuild the full menu from the current state.
    @MainActor private func rebuildMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: statusText, action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())
        let hide = menu.addItem(
            withTitle: "Hide when Charging", action: #selector(toggleHideWhenCharging),
            keyEquivalent: "")
        hide.target = self
        checkmark(hide, on: settings.hideWhenCharging)
        menu.addItem(withTitle: "Hide when Above…", action: nil, keyEquivalent: "")
            .submenu = thresholdMenu()
        menu.addItem(.separator())
        let login = menu.addItem(
            withTitle: "Launch at Login", action: #selector(toggleLaunchAtLogin),
            keyEquivalent: "")
        login.target = self
        checkmark(login, on: launchAtLoginEnabled())
        menu.addItem(
            withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem?.menu = menu
    }
}

detachIfInteractive()
signal(SIGUSR1, SIG_IGN)  // A reveal request. The default action would terminate the process.
let lockFile = NSHomeDirectory() + "/Library/Caches/pp3.lock"
if !acquireLock(lockFile) {
    // A second launch cannot own the menu bar. It asks the live instance to show itself
    // instead. That is the only way back from an auto-hidden icon.
    if let owner = lockOwner(lockFile) { kill(owner, SIGUSR1) }
    exit(0)
}

let reveal = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
reveal.setEventHandler {
    NotificationCenter.default.post(name: revealRequested, object: nil)
}
reveal.resume()

let app = NSApplication.shared
let controller = PP3()  // run() never returns. This reference keeps the controller alive.
app.delegate = controller
app.setActivationPolicy(.accessory)  // Menu bar only. No Dock icon.
app.run()
