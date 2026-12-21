import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

final class VoiceApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, ObservableObject {
    @Published var phase = Phase.idle
    @Published var seconds = 0
    @Published var levels = [CGFloat](repeating: 0, count: 10)
    @Published var mode = Mode(rawValue: UserDefaults.standard.integer(forKey: "mode")) ?? .compact
    @Published var autoSend = !UserDefaults.standard.bool(forKey: "manual")
    @Published var canPaste = ChatTarget.hasAccess()
    @Published var source = ""
    @Published var result = ""
    @Published var barStatus = ""
    @Published var note = ""
    @Published var showSource = false
    @Published var needsMic = false
    let bar = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 264, height: 62),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var review: NSWindow?
    private let recorder = Recorder()
    private var job: Engine?
    private var target: ChatTarget?
    private var failure = ""
    private var timer: Timer?
    private let menu = NSMenu()
    private var status: NSStatusItem!
    private var chatActive: Bool { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.openai.codex" }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--check-input") {
            ChatTarget.prepareInput()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let status: String
                do {
                    status = try ChatTarget.capture().hasChatLocation ? "OK" : "No chat identity"
                } catch {
                    status = error.localizedDescription
                }
                let log = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Logs/SwarmVoice-check.txt")
                do { try (status + "\n").write(to: log, atomically: true, encoding: .utf8) }
                catch { NSLog("Swarm Voice: %@", error.localizedDescription) }
                NSApp.terminate(nil)
            }
            return
        }
        if let script = Bundle.main.url(forResource: "models", withExtension: "sh"),
           !ModelSetup.run(script: script) {
            NSApp.terminate(nil)
            return
        }
        bar.isOpaque = false
        bar.backgroundColor = .clear
        bar.hasShadow = true
        bar.level = .floating
        bar.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        bar.hidesOnDeactivate = false
        bar.title = "Swarm Voice"
        bar.contentView = NSHostingView(rootView: Bar(app: self))
        placeBar()
        _ = bar.setFrameAutosaveName("Swarm Voice")
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Swarm Voice")
        status.button?.toolTip = "Swarm Voice"
        status.menu = menu
        menu.delegate = self
        recorder.onError = { [weak self] error in self?.finishInline(error) }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activated),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        activated()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.phase == .idle, self.chatActive else { return }
            self.refreshAccess()
            self.updateVisibility()
        }
    }

    private func updateVisibility() {
        let front = NSWorkspace.shared.frontmostApplication
        let visible = front?.bundleIdentifier == "com.openai.codex" &&
            (CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]])?.contains {
                ($0["kCGWindowOwnerPID"] as? Int32) == front?.processIdentifier && ($0["kCGWindowLayer"] as? Int) == 0
            } == true
        if visible && !bar.isVisible { bar.orderFrontRegardless() }
        if !visible && bar.isVisible { bar.orderOut(nil) }
    }

    @objc private func placeBar() {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1100, height: 750)
        bar.setFrameOrigin(NSPoint(x: screen.maxX - 294, y: screen.minY + 150))
    }

    private func refreshAccess() {
        let granted = ChatTarget.hasAccess()
        if canPaste != granted { canPaste = granted }
    }

    @objc private func activated() {
        refreshAccess()
        if phase == .idle {
            ChatTarget.prepareInput()
            updateVisibility()
        } else if !chatActive && phase != .review {
            target?.cancel()
            target = nil
            failure = "Активное приложение изменилось. Текст доступен в меню Swarm Voice."
            if phase == .sending { finishInline(failure) }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func item(_ label: String, _ action: Selector, checked: Bool = false) -> NSMenuItem {
            let entry = menu.addItem(withTitle: label, action: action, keyEquivalent: "")
            entry.target = self
            entry.state = checked ? .on : .off
            return entry
        }
        if phase == .idle {
            _ = item("Swarm Voice  ·  Начать запись", #selector(click))
            menu.addItem(.separator())
            for value in Mode.allCases {
                item(value.title, #selector(selectMode(_:)), checked: value == mode).tag = value.rawValue
            }
            menu.addItem(.separator())
            _ = item("Отправлять сразу", #selector(toggleSend), checked: autoSend)
            if !note.isEmpty {
                menu.addItem(withTitle: note, action: nil, keyEquivalent: "")
            }
            if !result.isEmpty || !source.isEmpty {
                _ = item("Скопировать последний текст", #selector(copyLastText))
            }
            if needsMic { _ = item("Настройки микрофона…", #selector(microphoneSettings)) }
            _ = item("Проверить поле ChatGPT…", #selector(checkAccess))
            _ = item("Перевести файл TXT или MD…", #selector(openFile))
            _ = item("Вернуть кнопку на экран", #selector(placeBar))
        } else {
            if phase == .recording { _ = item("Остановить запись", #selector(click)) }
            if phase == .review { _ = item("Открыть результат", #selector(click)) }
            _ = item("Отменить и закрыть", #selector(reset))
        }
        if !ChatTarget.hasAccess() { _ = item("Разрешить вставку в ChatGPT…", #selector(accessibility)) }
        menu.addItem(.separator())
        item("Выйти из Swarm Voice", #selector(quit)).keyEquivalent = "q"
    }

    func showMenu() { menu.popUp(positioning: nil, at: NSPoint(x: 160, y: -4), in: bar.contentView) }
    @objc private func selectMode(_ item: NSMenuItem) {
        mode = Mode(rawValue: item.tag) ?? .compact
        UserDefaults.standard.set(mode.rawValue, forKey: "mode")
    }
    @objc private func toggleSend() {
        autoSend.toggle()
        UserDefaults.standard.set(!autoSend, forKey: "manual")
        barStatus = ""
    }

    @objc private func copyLastText() { copy(result.isEmpty ? source : result) }

    @objc private func checkAccess() {
        refreshAccess()
        do {
            _ = try ChatTarget.capture()
            present("Пустое поле чата найдено.")
        } catch { present(error.localizedDescription) }
    }
    @objc func accessibility() {
        if !ChatTarget.hasAccess(prompt: true) { settings("Accessibility") }
        refreshAccess()
    }
    @objc func microphoneSettings() { settings("Microphone") }
    private func settings(_ page: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + page) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func click() {
        switch phase {
        case .idle:
            reset()
            do {
                let work = try Engine()
                job = work
                phase = .permission
                bar.orderFrontRegardless()
                if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
                    start(work)
                } else {
                    AVCaptureDevice.requestAccess(for: .audio) { granted in
                        DispatchQueue.main.async {
                            guard self.job === work else { return }
                            if granted { self.start(work) }
                            else {
                                self.needsMic = true
                                self.finishInline("Разреши Swarm Voice доступ к микрофону в настройках macOS.", status: "Нужен микрофон · меню")
                            }
                        }
                    }
                }
            } catch { finishInline(error.localizedDescription) }
        case .recording:
            timer?.invalidate()
            status?.button?.title = ""
            do {
                try recorder.stop()
                process()
            } catch { finishInline(error.localizedDescription) }
        case .review: review?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        default: break
        }
    }

    private func start(_ work: Engine, retry: Bool = true) {
        do { target = try ChatTarget.capture() }
        catch is ChatTarget.InputUnavailable where retry {
            ChatTarget.prepareInput()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                guard self.job === work, self.phase == .permission else { return }
                if self.failure.isEmpty { self.start(work, retry: false) }
                else { self.finishInline(self.failure) }
            }
            return
        }
        catch { failure = error.localizedDescription }
        do {
            try recorder.start(at: work.audio)
            phase = .recording
            seconds = 0
            status.button?.title = " REC"
            let start = ProcessInfo.processInfo.systemUptime
            timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.seconds = Int(ProcessInfo.processInfo.systemUptime - start)
                self.levels = Array(self.levels.dropFirst()) + [min(1, sqrt(CGFloat(self.recorder.level) * 3))]
            }
        } catch { finishInline(error.localizedDescription) }
    }

    private func process(file: String? = nil) {
        guard let work = job else { return }
        let selected = file == nil ? mode : .translate
        phase = file == nil ? .recognizing : .translating
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let words = try file ?? work.transcribe()
                DispatchQueue.main.async {
                    guard self.job === work else { return }
                    self.source = words
                    self.phase = .translating
                }
                let translated = try work.translate(words, mode: selected)
                work.removeFiles()
                DispatchQueue.main.async {
                    guard self.job === work else { return }
                    self.result = translated
                    if file != nil { self.present("Перевод готов. Сохрани копию или скопируй текст.") }
                    else { self.deliver() }
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.job === work else { return }
                    if file != nil { self.present(error.localizedDescription) }
                    else { self.finishInline(error.localizedDescription) }
                }
            }
        }
    }

    private func deliver() {
        guard let target, chatActive else {
            present(failure.isEmpty ? "Открой Codex. Перевод можно скопировать из этого окна." : failure)
            return
        }
        phase = .sending
        let send = autoSend
        target.deliver(result, send: send) { [weak self, weak target] outcome in
            guard let self, let target, self.target === target else { return }
            switch outcome {
            case .success:
                self.reset()
                self.barStatus = send ? "Отправлено" : "Вставлено · Enter"
            case .failure(let error):
                let canPressEnter = (error as? ChatTarget.SendFailure)?.draftRemains == true
                if canPressEnter { self.finishInline(error.localizedDescription, status: "Вставлено · Enter") }
                else { self.present(error.localizedDescription) }
            }
        }
    }

    private func clear() {
        timer?.invalidate()
        timer = nil
        let captured = target
        target = nil
        captured?.cancel()
        recorder.cancel()
        job?.cancel()
        job = nil
        status?.button?.title = ""
        levels = Array(repeating: 0, count: 10)
    }
    @objc func reset() {
        clear()
        review?.orderOut(nil)
        review = nil
        result = ""; source = ""; note = ""; failure = ""; needsMic = false; showSource = false
        barStatus = ""
        phase = .idle
        if NSApp.isActive { NSApp.deactivate() }
        activated()
    }
    private func finishInline(_ message: String, status: String? = nil) {
        clear()
        note = message
        barStatus = status ?? ((result.isEmpty && source.isEmpty) ? "Ошибка · меню" : "Текст в меню · •••")
        phase = .idle
        updateVisibility()
    }

    private func present(_ message: String) {
        clear()
        phase = .review
        note = message
        if result.isEmpty { result = source }
        bar.orderOut(nil)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 570, height: result.isEmpty ? 190 : 370),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Swarm Voice"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = NSHostingView(rootView: Review(app: self))
        window.center()
        review = window
        click()
    }
    func windowWillClose(_ notification: Notification) { reset() }
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(text, forType: .string) { reset() }
        else { note = "Не удалось скопировать текст." }
    }
    func save(_ text: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Translation.txt"
        if panel.runModal() == .OK, let url = panel.url {
            do { try text.write(to: url, atomically: true, encoding: .utf8); note = "Сохранено в \(url.lastPathComponent)." }
            catch { note = error.localizedDescription }
        }
    }
    @objc private func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "md") ?? .plainText]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 12000 else {
                throw VoiceError("Выбери файл до 12 КБ. Большой документ раздели на части.")
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw VoiceError("Файл пуст.") }
            reset()
            job = try Engine()
            process(file: text)
            bar.orderFrontRegardless()
        } catch { present(error.localizedDescription) }
    }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) { clear() }
}

let app = NSApplication.shared
let delegate = VoiceApp()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
