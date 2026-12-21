import AppKit

enum ModelSetup {
    private static let files = [Engine.vad, Engine.whisper, Engine.qwen]

    private static func bytes(_ name: String) -> Int64 {
        let path = Engine.models.appendingPathComponent(name).path
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func run(script: URL) -> Bool {
        guard files.contains(where: { bytes($0) == 0 }) else { return true }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Установить модели Swarm Voice?"
        alert.informativeText = "Silero, Whisper Medium и Qwen3 займут 3,04 ГБ. Приложение скачает недостающие файлы с Hugging Face и проверит SHA-256. После установки диктовка и перевод работают на Mac."
        alert.addButton(withTitle: "Установить")
        alert.addButton(withTitle: "Выйти")
        while alert.runModal() == .alertFirstButtonReturn {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/bash")
            task.arguments = [script.path]
            do {
                try task.run()
            } catch {
                NSAlert(error: error).runModal()
                return false
            }
            let progress = NSAlert()
            progress.messageText = "Загрузка и проверка моделей"
            progress.informativeText = "Если прервать загрузку, её можно продолжить при следующем запуске."
            progress.addButton(withTitle: "Отменить")
            let bar = NSProgressIndicator(frame: NSRect(x: 0, y: 0, width: 300, height: 18))
            bar.isIndeterminate = false
            bar.maxValue = 3_037_378_685
            progress.accessoryView = bar
            let timer = Timer(timeInterval: 0.5, repeats: true) { _ in
                bar.doubleValue = Double(files.reduce(Int64(0)) { $0 + max(bytes($1), bytes($1 + ".part")) })
                if !task.isRunning { NSApp.stopModal() }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            let response = progress.runModal()
            timer.invalidate()
            if task.isRunning { task.terminate(); task.waitUntilExit() }
            if response == .alertFirstButtonReturn { return false }
            if task.terminationStatus == 0 && files.allSatisfy({ bytes($0) > 0 }) {
                let ready = NSAlert()
                ready.messageText = "Swarm Voice готов"
                ready.informativeText = "Откройте чат в Codex. В меню ••• разрешите вставку в ChatGPT. Для записи нажмите микрофон, для остановки — красный квадрат. Автоотправка включена."
                ready.runModal()
                return true
            }
            alert.messageText = "Установка не завершена"
            alert.informativeText = "Проверьте интернет, свободное место и файлы в ~/Library/Application Support/Swarm Voice/Models. Повторить загрузку и проверку?"
        }
        return false
    }
}
