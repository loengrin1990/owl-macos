import AppKit
import Foundation

private let sessionDuration = 7_200

private func startCaffeinate(seconds: Int) throws -> Process {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
    // Prevent idle system sleep only. Do not mark the user active or hold the display ON.
    child.arguments = ["-i", "-t", String(seconds), "-w", String(ProcessInfo.processInfo.processIdentifier)]
    child.standardOutput = FileHandle.nullDevice
    child.standardError = FileHandle.nullDevice
    try child.run()
    return child
}

private func stopCaffeinate(_ child: Process?) {
    guard let child = child, child.isRunning else { return }
    child.terminate()
}

private func timeLabel(seconds: Int) -> String {
    let remaining = max(0, seconds)
    return String(format: "%02d:%02d:%02d", remaining / 3600, remaining / 60 % 60, remaining % 60)
}

private func quitMenu() -> NSMenu {
    let main = NSMenu()
    let item = NSMenuItem()
    main.addItem(item)
    let app = NSMenu()
    // Standard responder-chain action: closes the window and releases the hold.
    app.addItem(withTitle: "Завершить Сову", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    item.submenu = app
    return main
}

private final class Sova: NSObject, NSApplicationDelegate {
    private var child: Process?
    private var deadline: TimeInterval?
    private var timer: Timer?
    private var window: NSWindow?

    private let countdown = NSTextField(labelWithString: timeLabel(seconds: sessionDuration))
    private let detail = NSTextField(wrappingLabelWithString: "")
    private lazy var button = NSButton(title: "На два часа", target: self, action: #selector(toggle))

    func applicationDidFinishLaunching(_ notification: Notification) {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 410, height: 228),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        w.title = "Сова"
        w.center()
        w.isReleasedWhenClosed = false
        window = w

        countdown.font = .monospacedDigitSystemFont(ofSize: 41, weight: .semibold)
        countdown.alignment = .center
        countdown.setAccessibilityLabel("Оставшееся время")
        detail.font = .systemFont(ofSize: 13)
        detail.textColor = .secondaryLabelColor
        detail.alignment = .center
        detail.preferredMaxLayoutWidth = 340
        button.bezelStyle = .rounded

        let title = NSTextField(labelWithString: "Сова")
        title.font = .systemFont(ofSize: 20, weight: .semibold)
        let stack = NSStackView(views: [title, countdown, detail, button])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        if let content = w.contentView {
            content.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
                stack.leadingAnchor.constraint(greaterThanOrEqualTo: content.leadingAnchor, constant: 24),
                stack.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -24),
                detail.widthAnchor.constraint(lessThanOrEqualToConstant: 340)
            ])
        }

        w.makeKeyAndOrderFront(nil)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        start()
    }

    private func start() {
        guard child == nil else { return }
        do {
            let session = try startCaffeinate(seconds: sessionDuration)
            child = session
            deadline = ProcessInfo.processInfo.systemUptime + TimeInterval(sessionDuration)
            detail.stringValue = "Mac не уйдёт в сон от простоя. Экран может погаснуть."
            button.title = "Остановить"
            timer = Timer.scheduledTimer(timeInterval: 0.25, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
            tick()
        } catch {
            reset(message: "Не удалось запустить caffeinate. Повторите попытку.")
        }
    }

    @objc private func tick() {
        guard let session = child, let end = deadline else { return }
        let seconds = Int(ceil(end - ProcessInfo.processInfo.systemUptime))
        if seconds <= 0 {
            reset(message: "Два часа истекли: обычный режим сна восстановлен.")
        } else if !session.isRunning {
            if seconds <= 2 && session.terminationStatus == 0 {
                reset(message: "Два часа истекли: обычный режим сна восстановлен.")
            } else {
                reset(message: "Удержание сна завершилось раньше.")
            }
        } else {
            let label = timeLabel(seconds: seconds)
            if countdown.stringValue != label { countdown.stringValue = label }
        }
    }

    private func reset(message: String) {
        timer?.invalidate()
        timer = nil
        stopCaffeinate(child)
        child = nil
        deadline = nil
        countdown.stringValue = "00:00:00"
        detail.stringValue = message
        button.title = "На два часа"
    }

    @objc private func toggle() {
        if child == nil {
            start()
        } else {
            reset(message: "Остановлено: Mac снова может уснуть от простоя.")
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { stopCaffeinate(child) }
}

private struct CheckError: Error, CustomStringConvertible {
    let description: String
}

private func check(_ condition: Bool, _ message: String) throws {
    guard condition else { throw CheckError(description: message) }
}

private func waitForExit(_ child: Process, maxWait: TimeInterval) -> Bool {
    let deadline = ProcessInfo.processInfo.systemUptime + maxWait
    while child.isRunning && ProcessInfo.processInfo.systemUptime < deadline {
        Thread.sleep(forTimeInterval: 0.05)
    }
    return !child.isRunning
}

private func assertionTypes(for pid: Int32) throws -> [String] {
    let command = Process()
    let output = Pipe()
    command.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    command.arguments = ["-g", "assertions"]
    command.standardOutput = output
    command.standardError = FileHandle.nullDevice
    try command.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    command.waitUntilExit()
    try check(command.terminationStatus == 0, "pmset -g assertions завершилась ошибкой.")
    return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
        let text = line.trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix("pid \(pid)(caffeinate):"),
              let range = text.range(of: " named:") else { return nil }
        return text[..<range.lowerBound].split(separator: " ").last.map(String.init)
    }
}

private func selfTest() throws {
    try check(timeLabel(seconds: sessionDuration) == "02:00:00", "Ошибка формата таймера.")
    try check(timeLabel(seconds: 61) == "00:01:01", "Ошибка формата таймера.")
    try check(timeLabel(seconds: -1) == "00:00:00", "Таймер показывает отрицательное время.")

    let timed = try startCaffeinate(seconds: 2)
    defer { stopCaffeinate(timed) }
    try check(timed.arguments?.first == "-i", "Запрошен не тот режим caffeinate.")
    var active = [String]()
    for _ in 0..<12 {
        active = try assertionTypes(for: timed.processIdentifier)
        if !active.isEmpty { break }
        Thread.sleep(forTimeInterval: 0.05)
    }
    try check(active == ["PreventUserIdleSystemSleep"], "Ожидалось только удержание системы от сна по простою; получено: \(active).")
    try check(waitForExit(timed, maxWait: 5), "caffeinate не завершился по таймеру.")
    try check(try assertionTypes(for: timed.processIdentifier).isEmpty, "По таймеру удержание не снято.")

    let stopped = try startCaffeinate(seconds: 6)
    defer { stopCaffeinate(stopped) }
    stopCaffeinate(stopped)
    try check(waitForExit(stopped, maxWait: 3), "caffeinate не завершился при остановке.")
    try check(try assertionTypes(for: stopped.processIdentifier).isEmpty, "При ручной остановке удержание не снято.")
}

if CommandLine.arguments == [CommandLine.arguments[0], "--self-test"] {
    do {
        try selfTest()
        print("OK: таймер, только PreventUserIdleSystemSleep, завершение по таймеру и ручной остановке.")
        exit(EXIT_SUCCESS)
    } catch {
        FileHandle.standardError.write(Data(("Ошибка: \(error)\n").utf8))
        exit(EXIT_FAILURE)
    }
}

let app = NSApplication.shared
private let sova = Sova()
app.setActivationPolicy(.regular)
app.mainMenu = quitMenu()
app.delegate = sova
app.run()
