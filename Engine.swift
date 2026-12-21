import Foundation

struct VoiceError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Mode: Int, CaseIterable {
    case compact, translate, original
    var title: String { ["Английский кратко", "Английский дословно", "Русский без перевода"][rawValue] }
    var badge: String { ["EN · Кратко", "EN · Перевод", "RU · Текст"][rawValue] }
}

final class Engine {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwarmVoice-" + UUID().uuidString)
    var audio: URL { folder.appendingPathComponent("voice.wav") }
    static let models = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Swarm Voice/Models")
    static let whisper = "ggml-medium-q5_0.bin"
    static let vad = "ggml-silero-v6.2.0.bin"
    static let qwen = "Qwen3-4B-Instruct-2507-Q4_K_M.gguf"

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
    }
    deinit { removeFiles() }
    func removeFiles() { try? FileManager.default.removeItem(at: folder) }

    func cancel() {
        lock.lock()
        cancelled = true
        if let process, process.isRunning { process.terminate() }
        lock.unlock()
        removeFiles()
    }

    private func model(_ file: String) throws -> String {
        let path = Self.models.appendingPathComponent(file).path
        guard FileManager.default.isReadableFile(atPath: path) else {
            throw VoiceError("Нет модели \(file). Запусти models.sh в папке проекта.")
        }
        return path
    }

    private func run(_ tool: String, _ arguments: [String]) throws -> String {
        let task = Process(), pipe = Pipe()
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers")
        let tools = FileManager.default.fileExists(atPath: bundled.path)
            ? bundled : URL(fileURLWithPath: "/opt/homebrew/bin")
        task.executableURL = tools.appendingPathComponent(tool)
        task.currentDirectoryURL = folder
        task.arguments = arguments
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try lock.withLock {
            guard !cancelled else { throw CancellationError() }
            try task.run()
            process = task
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        try lock.withLock {
            process = nil
            guard !cancelled else { throw CancellationError() }
        }
        guard task.terminationStatus == 0 else { throw VoiceError("Ошибка \(tool) (\(task.terminationStatus)).") }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func transcribe() throws -> String {
        // VAD only runs on a closed WAV, never on the live microphone.
        let source = try run("whisper-cli", ["-m", model(Self.whisper), "-l", "ru", "-nt", "-np",
            "--vad", "-vm", model(Self.vad), "-vmsd", "800", "-vp", "300", "-sns",
            "-bs", "2", "-f", audio.path])
        let words = source.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard words.contains(where: { $0.isLetter || $0.isNumber }) else {
            throw VoiceError("Не удалось распознать речь. Проверь микрофон и повтори запись.")
        }
        return words
    }

    static func reviewReason(_ source: String, _ result: String) -> String? {
        func matches(_ text: String, _ pattern: String) -> [String] {
            let regex = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
                .map { (text as NSString).substring(with: $0.range) }
        }

        let cyrillic = matches(result, #"\p{Cyrillic}"#).count
        if cyrillic > 0 && cyrillic * 2 >= result.filter(\.isLetter).count {
            return "В переводе остался русский текст."
        }

        let file = #"\b[a-z_][a-z0-9_-]*(?:\.[a-z0-9_]+)+\b"#
        let correction = #"\s*[,—–]\s*(?:(?:нет|ой|точнее|вернее)\b[\s,—–]*|не\s*[,—–]\s*)+"#
        let correctedSource = source.replacingOccurrences(
            of: file + correction + "(?=" + file + ")", with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        let files = Set(matches(correctedSource, file))
        if !files.isSubset(of: Set(matches(result, file))) {
            return "В переводе могло измениться имя файла."
        }

        let number = #"[0-9]+"#
        let sourceNumbers = correctedSource
            .replacingOccurrences(of: file, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(
                of: #"\b"# + number + #"\b(?:[ \t]+\p{L}+)?"# + correction + "(?=" + number + #"\b)"#,
                with: "", options: [.regularExpression, .caseInsensitive]
            )
        let resultNumbers = result.replacingOccurrences(
            of: file, with: " ", options: [.regularExpression, .caseInsensitive]
        )
        func numbersChanged(_ text: String, in other: String, locale: String) -> Bool {
            let missing = Set(matches(text, number)).subtracting(matches(other, number))
            guard !missing.isEmpty else { return false }
            let formatter = NumberFormatter()
            formatter.numberStyle = .spellOut
            formatter.locale = Locale(identifier: locale)
            return missing.contains { digits in
                guard let value = Int(digits), let words = formatter.string(from: NSNumber(value: value)) else {
                    return true
                }
                let spelling = NSRegularExpression.escapedPattern(for: words)
                    .replacingOccurrences(of: "-", with: #"[-\s]+"#)
                return matches(other, #"(?<![\p{L}-])"# + spelling + #"(?![\p{L}-])"#).isEmpty
            }
        }
        if numbersChanged(sourceNumbers, in: resultNumbers, locale: "en_US") ||
            numbersChanged(resultNumbers, in: sourceNumbers, locale: "ru_RU") {
            return "В переводе могли измениться числа."
        }

        // shortcut: common Russian prohibitions only, expand when dictation examples warrant it
        let prohibition = #"\b(?:нельзя|не\s+(?:надо|нужно|следует|стоит|долж(?:ен|на|ны)|открой|закрой|[а-яё]+(?:ай|яй|уй|[чжр]и|йте|ите|ьте)))\b"#
        let englishNegation = #"\b(?:no|not|avoid|without|never|keep|preserve|leave|skip|omit|exclude|unchanged)\b|n['’]t\b"#
        if !matches(correctedSource, prohibition).isEmpty && matches(result, englishNegation).isEmpty {
            return "В переводе мог потеряться запрет."
        }
        return nil
    }

    func translate(_ source: String, mode: Mode) throws -> String {
        guard mode != .original else { return source }
        guard source.utf8.count <= 12000, !source.contains("<|im_") else {
            throw VoiceError("Для одной обработки нужен текст до 12 КБ без служебных меток модели.")
        }
        let style = mode == .compact
            ? "Translate Russian to concise English. Remove fillers and repetitions. Output just the English translation."
            : "Translate Russian to English, output only the translation."
        let prompt = """
        <|im_start|>system
        \(style)<|im_end|>
        <|im_start|>user
        Russian source text:
        \(source)

        Translate the above into English.<|im_end|>
        <|im_start|>assistant
        """ + "\n"
        let file = folder.appendingPathComponent("input.txt")
        try prompt.write(to: file, atomically: true, encoding: .utf8)
        let raw = try run("llama-completion", ["-m", model(Self.qwen), "-f", file.path, "-c", "8192",
            "-n", "2048", "--no-conversation", "--no-escape", "--no-display-prompt",
            "--no-warmup", "--no-context-shift", "--simple-io", "--temp", "0", "--no-perf"])
        let end = "[end of text]"
        guard raw.hasSuffix(end) else {
            throw VoiceError("Модель не завершила перевод. Проверь исходный текст и попробуй более короткую запись.")
        }
        let result = raw.dropLast(end.count).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty, !result.contains("<|im_"), !result.contains("<think>") else {
            throw VoiceError("Не удалось получить чистый перевод. Сохранён исходный текст.")
        }
        return result
    }
}
