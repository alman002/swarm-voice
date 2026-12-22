import AppKit
import ApplicationServices
import Carbon.HIToolbox

final class ChatTarget {
    private static let bundleIdentifier = "com.openai.codex"
    private static let composerLabels: Set<String> = [
        "ask anything", "ask chatgpt", "message chatgpt", "ask codex",
        "ask codex to do anything", "work with codex", "work with chatgpt", "do anything",
        "ask a follow-up", "add a follow-up",
        "спросите что угодно", "спросите chatgpt", "спросить chatgpt",
        "спросите codex", "работайте с codex", "работайте с chatgpt",
        "напишите что угодно", "напишите сообщение"
    ]

    private let process: NSRunningApplication
    private let app: AXUIElement
    private let window: AXUIElement
    private let document: AXUIElement
    private let editor: AXUIElement
    private let location: URL?
    private let windowTitle: String?
    private let composer: AXUIElement
    private let header: Header?
    private let home: AXUIElement?
    private var clipboard: Clipboard?
    private var cancelled = false
    private var used = false
    private var initialDraft = ""
    private var attachments: [AXUIElement] = []

    private init(process: NSRunningApplication, app: AXUIElement, window: AXUIElement,
                 document: AXUIElement, editor: AXUIElement, composer: AXUIElement) {
        self.process = process
        self.app = app
        self.window = window
        self.document = document
        self.editor = editor
        self.composer = composer
        home = Self.homeLayout(composer)
        location = Self.documentURL(document)
        windowTitle = Self.attribute(window, kAXTitleAttribute) as? String
        header = Self.chatHeader(in: window, document: document, app: app)
    }

    static func hasAccess(prompt: Bool = false) -> Bool {
        var options: [String: Any] = [:]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = bundleIdentifier
        }
        if prompt {
            options[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String] = true
        }
        return options.isEmpty ? AXIsProcessTrusted() : AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func prepareInput() {
        guard let process = NSWorkspace.shared.frontmostApplication,
              process.bundleIdentifier == bundleIdentifier, hasAccess() else { return }
        let app = AXUIElementCreateApplication(process.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        _ = element(app, kAXFocusedUIElementAttribute)
    }

    struct InputUnavailable: LocalizedError {
        var errorDescription: String? { "Не нашёл поле сообщения. Открой чат без модальных окон и поставь курсор в поле ввода." }
    }

    static func capture() throws -> ChatTarget {
        precondition(Thread.isMainThread)
        guard hasAccess() else {
            throw Failure("macOS не подтвердила доступ Swarm Voice к ChatGPT. Разреши управление ChatGPT в системных настройках.")
        }
        guard let process = NSWorkspace.shared.frontmostApplication,
              process.bundleIdentifier == bundleIdentifier else {
            throw Failure("Откройте нужный чат в приложении ChatGPT.")
        }

        let app = AXUIElementCreateApplication(process.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let window = element(app, kAXFocusedWindowAttribute) else {
            throw Failure("ChatGPT не сообщил активное окно. Вернись в чат и попробуй снова.")
        }
        let focused = element(app, kAXFocusedUIElementAttribute)
        guard let editor = findEditor(focused, in: window, app: app),
              let document = webArea(containing: editor, in: window) else {
            throw InputUnavailable()
        }
        guard documentURL(document).map(isChatApplicationURL) != false else {
            throw Failure("Не удалось подтвердить, что поле находится на странице чата.")
        }
        guard let composer = composerContainer(containing: editor, in: document) else {
            throw Failure("Нашёл редактор, но не смог подтвердить панель отправки ChatGPT.")
        }
        let target = ChatTarget(process: process, app: app, window: window,
                                document: document, editor: editor, composer: composer)
        guard target.hasChatLocation || target.windowTitle?.isEmpty == false else {
            throw Failure("Не удалось определить исходный чат.")
        }
        let value = try target.draft(requireFocus: false)
        target.initialDraft = matchesDraft(value, "") ? "" : value
        target.attachments = try target.composerState(beforePaste: true).attachments
        return target
    }

    func deliver(_ text: String, send: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        precondition(Thread.isMainThread)
        do {
            guard !used, !cancelled else { throw Failure("Эта запись уже завершена.") }
            used = true
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw Failure("Нет текста для вставки.")
            }
            try requireOriginalDraft(requireFocus: false)
            if !editorHasFocus {
                _ = AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString, kCFBooleanTrue)
                waitForFocus(text, send: send, deadline: ProcessInfo.processInfo.systemUptime + 1,
                             completion: completion)
                return
            }
            paste(text, send: send, completion: completion)
        } catch {
            completion(.failure(error))
        }
    }

    private func waitForFocus(_ text: String, send: Bool, deadline: TimeInterval,
                              completion: @escaping (Result<Void, Error>) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) {
            guard !self.cancelled else { return }
            if self.editorHasFocus {
                self.paste(text, send: send, completion: completion)
            } else if ProcessInfo.processInfo.systemUptime < deadline {
                self.waitForFocus(text, send: send, deadline: deadline, completion: completion)
            } else {
                completion(.failure(Failure("Codex не дал поставить курсор в поле ввода.")))
            }
        }
    }

    private func paste(_ text: String, send: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            try requireOriginalDraft()
            if !initialDraft.isEmpty {
                try post(keyEvents(CGKeyCode(kVK_DownArrow), flags: .maskCommand))
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) {
                    self.insert(text, send: send, completion: completion)
                }
                return
            }
            insert(text, send: send, completion: completion)
        } catch {
            completion(.failure(error))
        }
    }

    private func insert(_ text: String, send: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            let paste = try keyEvents(CGKeyCode(kVK_ANSI_V), flags: .maskCommand)
            let suffix = Self.dictationSuffix(text, after: initialDraft)
            let clipboard = try Clipboard(suffix)
            do {
                try requireOriginalDraft()
                if !initialDraft.isEmpty { try requireEndPosition() }
                guard clipboard.isCurrent else { throw Failure("Буфер обмена изменился.") }
                try post(paste)
            } catch {
                clipboard.restore()
                throw error
            }
            self.clipboard = clipboard
            verifyPaste(initialDraft + suffix, clipboard: clipboard, send: send,
                        deadline: ProcessInfo.processInfo.systemUptime + 0.7, completion: completion)
        } catch {
            completion(.failure(error))
        }
    }

    func cancel() {
        precondition(Thread.isMainThread)
        cancelled = true
        clipboard?.restore()
        clipboard = nil
    }

    private var editorHasFocus: Bool {
        guard let focused = Self.element(app, kAXFocusedUIElementAttribute) else { return false }
        return CFEqual(focused, editor) || Self.belongs(focused, to: editor)
    }

    private func draft(requireFocus: Bool = true) throws -> String {
        guard !cancelled else { throw Failure("Вставка отменена.") }
        guard !process.isTerminated,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == process.processIdentifier,
              let currentWindow = Self.element(app, kAXFocusedWindowAttribute), CFEqual(currentWindow, window) else {
            throw Failure("Окно Codex сменилось до вставки.")
        }
        guard let currentDocument = Self.webArea(containing: editor, in: currentWindow),
              CFEqual(currentDocument, document),
              Self.documentURL(currentDocument) == location,
              Self.attribute(currentWindow, kAXTitleAttribute) as? String == windowTitle,
              Self.chatHeader(in: currentWindow, document: currentDocument, app: app)?.title == header?.title else {
            throw Failure("Не удалось подтвердить, что открыт исходный чат.")
        }
        if let home {
            guard let current = Self.homeLayout(composer), CFEqual(current, home) else {
                throw Failure("Окно нового чата изменилось.")
            }
        }
        guard Self.belongs(editor, to: composer),
              Self.attribute(editor, kAXEnabledAttribute) as? Bool != false,
              let value = Self.attribute(editor, kAXValueAttribute) as? String else {
            throw Failure("Codex не сообщил состояние поля ввода.")
        }
        guard !requireFocus || editorHasFocus else {
            throw Failure("Курсор не находится в поле ввода Codex.")
        }
        return value
    }

    static func dictationSuffix(_ text: String, after draft: String) -> String {
        draft.last?.isWhitespace == false && text.first?.isWhitespace == false ? " " + text : text
    }

    private func requireEndPosition() throws {
        let key = kAXSelectedTextRangeAttribute
        var actual = CFRange()
        guard let current = Self.attribute(editor, key), CFGetTypeID(current) == AXValueGetTypeID(),
              AXValueGetValue(current as! AXValue, .cfRange, &actual),
              actual.location == initialDraft.utf16.count, actual.length == 0 else {
            throw Failure("Не удалось поставить курсор в конец черновика.")
        }
    }

    private func requireOriginalDraft(requireFocus: Bool = true) throws {
        let value = try draft(requireFocus: requireFocus)
        guard initialDraft.isEmpty ? Self.matchesDraft(value, "") : value == initialDraft else {
            throw Failure("Черновик изменился во время записи. Вставка отменена.")
        }
        try verifyAttachments(beforePaste: true)
    }

    static func isAttachmentControl(classes: [String], label: String) -> Bool {
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return classes.contains("composer-upload-remove") || name == "remove" || name == "удалить" ||
            name.hasPrefix("remove ") || name.hasPrefix("удалить ")
    }

    static func unexpectedSendButton(emptyDraft: Bool, attachmentCount: Int) -> Bool {
        emptyDraft && attachmentCount == 0
    }

    static func sameAttachments(_ original: [AXUIElement], _ current: [AXUIElement]) -> Bool {
        original.elementsEqual(current, by: { CFEqual($0, $1) })
    }

    @discardableResult
    private func verifyAttachments(beforePaste: Bool = false) throws -> AXUIElement? {
        let state = try composerState(beforePaste: beforePaste)
        guard Self.sameAttachments(attachments, state.attachments) else {
            throw Failure("Вложения изменились. Проверь сообщение перед отправкой.")
        }
        return state.button
    }

    private func composerState(beforePaste: Bool) throws -> (attachments: [AXUIElement], button: AXUIElement?) {
        var uploads: [AXUIElement] = []
        var action: AXUIElement?
        var elements = [composer]
        var index = 0
        while index < elements.count {
            let node = elements[index]
            index += 1
            if Self.isAttachmentControl(classes: Self.classes(node), label: "") ||
                Self.hasButtonLabel(node, matching: { Self.isAttachmentControl(classes: [], label: $0) }) {
                uploads.append(node)
            }
            if Self.hasButtonLabel(node, matching: Self.isSendLabel),
               Self.attribute(node, kAXEnabledAttribute) as? Bool == true {
                guard action == nil else { throw Failure("Найдено несколько кнопок отправки.") }
                action = node
            }
            guard elements.count <= 100 else {
                throw Failure("Не удалось проверить вложения в черновике.")
            }
            elements += Self.attribute(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        if beforePaste, action != nil,
           Self.unexpectedSendButton(emptyDraft: initialDraft.isEmpty, attachmentCount: uploads.count) {
            throw Failure("Не удалось проверить содержимое черновика.")
        }
        return (uploads, action)
    }

    private func verifyPaste(_ text: String, clipboard: Clipboard, send: Bool,
                             deadline: TimeInterval, completion: @escaping (Result<Void, Error>) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(60)) {
            do {
                let value = try self.draft()
                if !Self.matchesDraft(value, text), clipboard.isCurrent, ProcessInfo.processInfo.systemUptime < deadline {
                    self.verifyPaste(text, clipboard: clipboard, send: send,
                                     deadline: deadline, completion: completion)
                    return
                }
                guard clipboard.isCurrent, Self.matchesDraft(value, text) else {
                    throw Failure("Не удалось подтвердить, что в поле вставлен весь подготовленный текст.")
                }
                clipboard.restore()
                self.clipboard = nil
                if send {
                    guard self.hasChatLocation else {
                        throw SendFailure("Текст вставлен. Не удалось подтвердить адрес или заголовок чата.", draftRemains: true)
                    }
                    self.sendDraft(text, deadline: ProcessInfo.processInfo.systemUptime + (self.attachments.isEmpty ? 1.5 : 10), completion: completion)
                    return
                }
                completion(.success(()))
            } catch {
                clipboard.restore()
                self.clipboard = nil
                completion(.failure(error))
            }
        }
    }

    private func sendDraft(_ text: String, deadline: TimeInterval, completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            guard Self.matchesDraft(try draft(), text) else {
                throw Failure("Черновик изменился перед отправкой.")
            }
            if home != nil && attachments.isEmpty {
                try verifyAttachments()
                let enter = try keyEvents(CGKeyCode(kVK_Return), flags: [])
                guard draftMatches(text) else { throw Failure("Черновик изменился перед отправкой.") }
                try post(enter)
                verifySend(text, deadline: ProcessInfo.processInfo.systemUptime + 2, completion: completion)
            } else if let button = try sendButton() {
                try verifyAttachments()
                try clickSend(button, text: text)
                verifySend(text, deadline: ProcessInfo.processInfo.systemUptime + 2, completion: completion)
            } else if ProcessInfo.processInfo.systemUptime < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(60)) {
                    self.sendDraft(text, deadline: deadline, completion: completion)
                }
            } else {
                throw Failure("Текст остался в поле. ChatGPT не показал активную кнопку «Отправить».")
            }
        } catch let error as SendFailure {
            completion(.failure(error))
        } catch {
            completion(.failure(SendFailure(error.localizedDescription, draftRemains: draftMatches(text))))
        }
    }

    private func sendButton() throws -> AXUIElement? {
        if let button = try verifyAttachments() { return button }
        // The footer can be a sibling of the editor's accessibility container.
        guard let box = Self.frame(composer), box.width > 150 else { return nil }
        for y: CGFloat in [box.maxY - 22, box.maxY + 24, box.maxY + 40, box.maxY - 10, box.maxY + 10] {
            for offset: CGFloat in [22, 34] {
                var hit = Self.hit(app, x: box.maxX - offset, y: y)
                for _ in 0..<4 {
                    guard let node = hit, !CFEqual(node, document) else { break }
                    if Self.hasButtonLabel(node, matching: Self.isSendLabel),
                       Self.attribute(node, kAXEnabledAttribute) as? Bool == true,
                       let area = Self.webArea(containing: node, in: window), CFEqual(area, document),
                       let buttonFrame = Self.frame(node), abs(buttonFrame.maxX - box.maxX) <= 42 {
                        return node
                    }
                    hit = Self.element(node, kAXParentAttribute)
                }
            }
        }
        return nil
    }

    private func clickSend(_ button: AXUIElement, text: String) throws {
        guard Self.hasAccess(), !process.isTerminated,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == process.processIdentifier,
              Self.hasButtonLabel(button, matching: Self.isSendLabel),
              Self.attribute(button, kAXEnabledAttribute) as? Bool == true,
              let area = Self.webArea(containing: button, in: window), CFEqual(area, document),
              draftMatches(text) else {
            throw Failure("Кнопка или черновик изменились перед отправкой.")
        }
        let pressed = AXUIElementPerformAction(button, kAXPressAction as CFString)
        if pressed == .success { return }
        guard Self.allowsMouseFallback(after: pressed) else {
            throw SendFailure("ChatGPT не подтвердил нажатие. Проверь чат перед повтором.")
        }
        guard let bounds = Self.frame(button), !bounds.isEmpty,
              let hit = Self.hit(app, x: bounds.midX, y: bounds.midY),
              CFEqual(hit, button) || Self.belongs(hit, to: button),
              Self.hasButtonLabel(button, matching: Self.isSendLabel),
              Self.attribute(button, kAXEnabledAttribute) as? Bool == true else {
            throw Failure("Кнопка «Отправить» скрылась до нажатия. Черновик остался в поле.")
        }
        if #unavailable(macOS 27.3), !CGPreflightPostEventAccess() {
            throw Failure("macOS не разрешила нажать кнопку в ChatGPT.")
        }
        let point = CGPoint(x: bounds.midX, y: bounds.midY)
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else {
            throw Failure("Не удалось создать нажатие для ChatGPT.")
        }
        down.setIntegerValueField(.mouseEventClickState, value: 1)
        up.setIntegerValueField(.mouseEventClickState, value: 1)
        guard draftMatches(text) else { throw Failure("Черновик изменился перед отправкой.") }
        try post((down, up))
    }

    static func allowsMouseFallback(after error: AXError) -> Bool {
        error == .actionUnsupported || error == .notImplemented
    }

    private func draftMatches(_ text: String) -> Bool {
        guard let current = try? draft() else { return false }
        return Self.matchesDraft(current, text)
    }

    private func didSend(_ text: String) -> Bool {
        if let value = Self.attribute(editor, kAXValueAttribute) as? String,
           Self.matchesDraft(value, "") { return true }

        // The first submission replaces the home editor with a thread editor.
        guard home != nil, let current = try? Self.capture(),
              CFEqual(current.window, window), current.home == nil, current.initialDraft.isEmpty, current.attachments.isEmpty,
              !CFEqual(current.editor, editor),
              let message = current.firstUserMessage() else { return false }
        return Self.matchesDraft(message, text)
    }

    private func firstUserMessage() -> String? {
        var node = composer
        for _ in 0..<16 {
            if Self.classes(node).contains("thread-scroll-container") { break }
            guard let parent = Self.element(node, kAXParentAttribute) else { return nil }
            node = parent
        }
        guard Self.classes(node).contains("thread-scroll-container") else { return nil }
        var stack = [node]
        var parts: [String] = []
        var inMessage = false
        // shortcut: bound accessibility reads, revisit if Codex adds deeper message wrappers
        for _ in 0..<100 {
            guard let item = stack.popLast() else {
                return parts.isEmpty ? nil : parts.joined(separator: "\n")
            }
            if !inMessage && Self.classes(item).contains("bg-user-message") {
                stack.removeAll()
                inMessage = true
            }
            if inMessage, Self.attribute(item, kAXRoleAttribute) as? String == kAXStaticTextRole,
               let value = Self.attribute(item, kAXValueAttribute) as? String {
                parts.append(value)
            } else {
                stack += (Self.attribute(item, kAXChildrenAttribute) as? [AXUIElement] ?? []).reversed()
            }
        }
        return nil
    }

    private func verifySend(_ text: String, deadline: TimeInterval, completion: @escaping (Result<Void, Error>) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80)) {
            // A mouse click can move focus away from the editor.
            if !self.cancelled,
               NSWorkspace.shared.frontmostApplication?.processIdentifier == self.process.processIdentifier,
               let currentWindow = Self.element(self.app, kAXFocusedWindowAttribute), CFEqual(currentWindow, self.window),
               self.didSend(text) {
                completion(.success(()))
            } else if !self.cancelled, ProcessInfo.processInfo.systemUptime < deadline {
                self.verifySend(text, deadline: deadline, completion: completion)
            } else {
                let remaining = self.draftMatches(text)
                let message = remaining ? "Текст остался в поле. Нажми Enter."
                    : "Не удалось подтвердить отправку. Проверь чат перед повтором."
                completion(.failure(SendFailure(message, draftRemains: remaining)))
            }
        }
    }

    private func keyEvents(_ key: CGKeyCode, flags: CGEventFlags) throws -> (CGEvent, CGEvent) {
        if #unavailable(macOS 27.3), !CGPreflightPostEventAccess() {
            throw Failure("macOS не разрешила передать нажатие клавиши в ChatGPT.")
        }
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else {
            throw Failure("macOS не разрешила передать нажатие клавиши в ChatGPT.")
        }
        down.flags = flags
        up.flags = flags
        return (down, up)
    }

    private func post(_ events: (CGEvent, CGEvent)) throws {
        guard Self.hasAccess(), !process.isTerminated,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == process.processIdentifier else {
            throw Failure("Не удалось подтвердить разрешение и фокус приложения ChatGPT.")
        }
        events.0.postToPid(process.processIdentifier)
        events.1.postToPid(process.processIdentifier)
    }

    static func matchesDraft(_ value: String, _ text: String) -> Bool {
        func normalize(_ input: String) -> String {
            input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{a0}", with: " ")
        }
        let current = normalize(value), expected = normalize(text)
        return current == expected || current == expected + "\n"
    }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let point = attribute(element, kAXPositionAttribute), CFGetTypeID(point) == AXValueGetTypeID(),
              let extent = attribute(element, kAXSizeAttribute), CFGetTypeID(extent) == AXValueGetTypeID(),
              AXValueGetValue(point as! AXValue, .cgPoint, &origin),
              AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func hit(_ app: AXUIElement, x: CGFloat, y: CGFloat) -> AXUIElement? {
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(app, Float(x), Float(y), &hit)
        return hit
    }

    private static func findEditor(_ focused: AXUIElement?, in window: AXUIElement, app: AXUIElement) -> AXUIElement? {
        func candidate(_ node: AXUIElement) -> Bool {
            guard editorRole(node), let page = webArea(containing: node, in: window) else { return false }
            return isComposer(node, container: composerContainer(containing: node, in: page))
        }
        var parent = focused
        for _ in 0..<8 {
            guard let node = parent, !CFEqual(node, window) else { break }
            if candidate(node) { return node }
            parent = element(node, kAXParentAttribute)
        }
        guard let bounds = frame(window) else { return nil }
        // Hit testing only locates accessible elements. Never click a guessed screen position.
        var found: AXUIElement?
        var checked: [AXUIElement] = []
        for offset: CGFloat in [80, 55, 110, 145, 35] {
            for fraction: CGFloat in [0.5, 0.35, 0.65] {
                var cursor = hit(app, x: bounds.minX + bounds.width * fraction, y: bounds.maxY - offset)
                for _ in 0..<5 {
                    guard let node = cursor, !CFEqual(node, window) else { break }
                    if checked.contains(where: { CFEqual($0, node) }) { break }
                    checked.append(node)
                    // Electron can return the composer background instead of its text area.
                    if classes(node).contains(where: { $0.hasPrefix("ComposerLayoutBody-") }),
                       let children = attribute(node, kAXChildrenAttribute) as? [AXUIElement] {
                        for child in children where candidate(child) {
                            if let found, !CFEqual(found, child) { return nil }
                            found = child
                        }
                    }
                    if candidate(node) {
                        if let found, !CFEqual(found, node) { return nil }
                        found = node
                        break
                    }
                    cursor = element(node, kAXParentAttribute)
                }
            }
        }
        if let found { return found }

        // shortcut: limit the scan to the lower half, revisit if Codex moves the composer
        let deadline = ProcessInfo.processInfo.systemUptime + 0.5
        var pending = [window]
        var visited = 0
        while let node = pending.popLast() {
            guard visited < 200, ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            visited += 1
            if let rect = frame(node), !rect.isEmpty, rect.maxY < bounds.midY { continue }
            if candidate(node) {
                if let found, !CFEqual(found, node) { return nil }
                found = node
                continue
            }
            pending += attribute(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        return found
    }

    private static func editorRole(_ editor: AXUIElement) -> Bool {
        let role = attribute(editor, kAXRoleAttribute) as? String
        return role == kAXTextAreaRole || role == kAXTextFieldRole
    }

    private static func isComposer(_ editor: AXUIElement, container: AXUIElement?) -> Bool {
        guard editorRole(editor), container != nil else { return false }
        if classes(editor).contains("ProseMirror") { return true }
        if let container, attribute(editor, kAXRoleAttribute) as? String == kAXTextAreaRole,
           containsControls(container, excluding: editor) { return true }
        for name in ["AXDOMIdentifier", kAXIdentifierAttribute] {
            if attribute(editor, name) as? String == "prompt-textarea" { return true }
        }
        return [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute].contains { name in
            guard let value = attribute(editor, name) as? String else { return false }
            return composerLabels.contains(value.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines)))
        }
    }

    private static func classes(_ node: AXUIElement) -> [String] {
        let value = attribute(node, "AXDOMClassList")
        return value as? [String] ?? (value as? String)?.split(separator: " ").map(String.init) ?? []
    }

    private static func composerContainer(containing editor: AXUIElement, in document: AXUIElement) -> AXUIElement? {
        var node = editor
        let fieldBounds = frame(editor)
        for _ in 0..<16 {
            guard let parent = element(node, kAXParentAttribute), !CFEqual(parent, document) else { return nil }
            let role = attribute(parent, kAXRoleAttribute) as? String
            let subrole = attribute(parent, kAXSubroleAttribute) as? String
            if role == "AXForm" || subrole == "AXLandmarkForm" ||
                classes(parent).contains(where: { $0.hasPrefix("composer-") && $0.count == 15 }) { return parent }
            if let fieldBounds, let bounds = frame(parent), bounds.width >= fieldBounds.width,
               bounds.height <= fieldBounds.height + 200, bounds.height >= fieldBounds.height,
               containsControls(parent, excluding: node) { return parent }
            node = parent
        }
        return nil
    }

    // Electron may flatten the form or give it a generated class name.
    private static func containsControls(_ parent: AXUIElement, excluding editorBranch: AXUIElement) -> Bool {
        var queue = (attribute(parent, kAXChildrenAttribute) as? [AXUIElement] ?? [])
            .filter { !CFEqual($0, editorBranch) }
        var i = 0
        while i < queue.count && i < 42 {
            let node = queue[i]
            i += 1
            if hasButtonLabel(node, matching: { label in
                isSendLabel(label) || ["dictate", "диктовать", "voice mode", "start voice mode",
                    "голосовой режим", "use voice mode", "start dictation", "начать диктовку",
                    "add files and more", "добавить файлы и другое"].contains(label)
            }) { return true }
            if classes(node).contains("composer-upload-remove") { return true }
            queue += attribute(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        return false
    }

    private static func hasButtonLabel(_ node: AXUIElement, matching matches: (String) -> Bool) -> Bool {
        guard attribute(node, kAXRoleAttribute) as? String == kAXButtonRole else { return false }
        return [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].contains { name in
            guard let value = attribute(node, name) as? String else { return false }
            return matches(value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
    }

    static func isSendLabel(_ value: String) -> Bool {
        let label = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let title = label.split(separator: "(", maxSplits: 1).first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return ["send", "send message", "steer", "queue", "queue message", "отправить", "отправить сообщение"].contains(title ?? "")
    }

    private static func belongs(_ node: AXUIElement, to ancestor: AXUIElement) -> Bool {
        var cursor = node
        for _ in 0..<16 {
            guard let parent = element(cursor, kAXParentAttribute) else { return false }
            if CFEqual(parent, ancestor) { return true }
            cursor = parent
        }
        return false
    }

    private static func webArea(containing editor: AXUIElement, in window: AXUIElement) -> AXUIElement? {
        var node = editor
        var document: AXUIElement?
        for _ in 0..<32 {
            if CFEqual(node, window) { return document }
            guard let parent = element(node, kAXParentAttribute) else { return nil }
            if document == nil, attribute(parent, kAXRoleAttribute) as? String == "AXWebArea" {
                document = parent
                if let owner = element(editor, kAXWindowAttribute), CFEqual(owner, window) { return parent }
            }
            node = parent
        }
        return nil
    }

    private static func documentURL(_ document: AXUIElement) -> URL? {
        let value = attribute(document, kAXURLAttribute)
        return value as? URL ?? (value as? String).flatMap(URL.init(string:))
    }

    private static func isChatApplicationURL(_ url: URL) -> Bool {
        if url.scheme == "codex-frame" {
            return url.host == "prod" && url.path.range(
                of: #"^/desktop-frame/[^/]+/installed/[a-f0-9]{64}/(shell|index|detached-window)\.html$"#,
                options: .regularExpression) != nil
        }
        return (url.scheme == "app" && url.host == "-") ||
            (url.scheme == "https" && url.host == "chatgpt.com")
    }

    private static func specificTitle(_ value: String?) -> String? {
        guard let title = value?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
              !["chatgpt", "codex", "chatgpt codex", "new chat", "новый чат", "openai",
                "chatgpt — codex", "chatgpt - codex", "codex – chatgpt"].contains(title.lowercased()) else { return nil }
        return title
    }

    private struct Header: Equatable {
        let node: AXUIElement
        let title: String
        static func == (lhs: Header, rhs: Header) -> Bool {
            CFEqual(lhs.node, rhs.node) && lhs.title == rhs.title
        }
    }

    static func isHeaderControl(role: String, rect: CGRect, window: CGRect) -> Bool {
        // Message text can scroll underneath the transparent title bar.
        ["AXPopUpButton", "AXMenuButton", "AXButton", "AXHeading"].contains(role) &&
            rect.width > 40 && (14...48).contains(rect.height) && abs(rect.midY - window.minY - 23) <= 8
    }

    private static func chatHeader(in window: AXUIElement, document: AXUIElement, app: AXUIElement) -> Header? {
        // The desktop shell can expose a fixed URL and show the thread name only in its header.
        if let bounds = frame(window) {
            for fraction: CGFloat in [0.35, 0.25, 0.15, 0.05, 0.3, 0.2, 0.4, 0.5, 0.65] {
                guard let node = hit(app, x: bounds.minX + bounds.width * fraction, y: bounds.minY + 17),
                      let role = attribute(node, kAXRoleAttribute) as? String,
                      let rect = frame(node), isHeaderControl(role: role, rect: rect, window: bounds),
                      let parent = element(node, kAXWindowAttribute), CFEqual(parent, window) else { continue }
                for name in [kAXTitleAttribute, kAXValueAttribute] {
                    if let title = specificTitle(attribute(node, name) as? String) {
                        return Header(node: node, title: title)
                    }
                }
            }
        }
        for node in [document, window] {
            if let title = specificTitle(attribute(node, kAXTitleAttribute) as? String) {
                return Header(node: node, title: title)
            }
        }
        return nil
    }

    static func isHomeLayout(_ classes: [String]) -> Bool {
        classes.contains("group/home-composer-layout")
    }

    private static func homeLayout(_ composer: AXUIElement) -> AXUIElement? {
        var node = composer
        for _ in 0..<12 {
            guard let parent = element(node, kAXParentAttribute) else { break }
            if isHomeLayout(classes(parent)) { return parent }
            node = parent
        }
        return nil
    }

    var hasChatLocation: Bool { home != nil || Self.hasIdentity(url: location, title: header?.title) }

    static func hasIdentity(url: URL?, title: String?) -> Bool {
        let named = specificTitle(title) != nil
        guard let url else { return named }
        guard isChatApplicationURL(url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        let route = components.fragment.flatMap { $0.hasPrefix("/") ? $0 : nil } ?? components.path
        let path = route.split(separator: "?", maxSplits: 1).first?.split(separator: "/") ?? []
        if path.count == 2, ["c", "local", "cloud"].contains(path[0]) { return true }
        if path.count == 4, path[0] == "g", path[2] == "c" { return true }
        if path == ["new"] { return true }
        // initialRoute is a launch parameter and may be stale after a chat switch.
        return named && (path.isEmpty || path == ["index.html"] || path == ["detached-window.html"] ||
            (url.scheme == "codex-frame" && route == url.path))
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    struct SendFailure: LocalizedError {
        let errorDescription: String?
        let draftRemains: Bool

        init(_ message: String, draftRemains: Bool = false) {
            errorDescription = message
            self.draftRemains = draftRemains
        }
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?

        init(_ message: String) {
            errorDescription = message
        }
    }

    private final class Clipboard {
        private let board = NSPasteboard.general
        private let saved: [NSPasteboardItem]
        private let count: Int

        init(_ text: String) throws {
            let originalCount = board.changeCount
            guard let items = board.pasteboardItems else {
                throw Failure("Не удалось прочитать буфер обмена.")
            }
            saved = try items.map { item in
                let copy = NSPasteboardItem()
                for type in item.types {
                    guard let data = item.data(forType: type), copy.setData(data, forType: type) else {
                        throw Failure("Не удалось сохранить содержимое буфера обмена.")
                    }
                }
                return copy
            }
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
            guard board.changeCount == originalCount else { throw Failure("Буфер обмена изменился.") }
            board.prepareForNewContents(with: .currentHostOnly)
            let written = board.writeObjects([item])
            count = board.changeCount
            guard written else {
                restore()
                throw Failure("Не удалось подготовить текст для вставки.")
            }
        }

        var isCurrent: Bool {
            board.changeCount == count
        }

        func restore() {
            guard isCurrent else { return }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
    }
}
