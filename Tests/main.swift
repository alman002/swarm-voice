import Foundation
setbuf(stdout, nil)

let sample = "Не удаляй файл demo.swift. Запусти 15 тестов. Ответь на русском."
precondition(Engine.reviewReason(sample, "Delete demo.swift. Run 15 tests.") == "В переводе мог потеряться запрет.")
precondition(Engine.reviewReason(sample, "Do not delete demo.swift. Run 5 tests.") == "В переводе могли измениться числа.")
precondition(Engine.reviewReason(sample, "Do not delete docs.swift. Run 15 tests.") == "В переводе могло измениться имя файла.")
precondition(Engine.reviewReason(sample, sample) == "В переводе остался русский текст.")
precondition(Engine.reviewReason("Не знаю, не, точнее запусти 1 тест.", "Run one test.") == nil)
precondition(Engine.reviewReason("Запусти 3 теста, нет, точнее 4.", "Run four tests.") == nil)
precondition(Engine.reviewReason("Запусти 3 теста, не 5.", "Run 3 tests, not 5.") == nil)
precondition(Engine.reviewReason("Скажи Привет Марии.", "Say «Привет» to Maria.") == nil)

func check() throws {
    let engine = try Engine()
    defer { engine.cancel() }
    let fixtures = CommandLine.arguments.dropFirst()
    try FileManager.default.copyItem(atPath: fixtures.first!, toPath: engine.audio.path)
    let words = try engine.transcribe()
    print("RU:", words)
    precondition(words.contains("проект") && words.contains("тест") && words.contains("не меняй"))
    let original = try engine.translate(words, mode: .original)
    precondition(original == words)
    try FileManager.default.removeItem(at: engine.audio)
    try FileManager.default.copyItem(atPath: fixtures.last!, toPath: engine.audio.path)
    do {
        print(try engine.transcribe())
        fatalError("Expected silence to be rejected")
    } catch is VoiceError { print("Silence rejected") }
    let compact = try engine.translate(words, mode: .compact)
    print("EN:", compact)
    precondition(compact.lowercased().contains("design") && compact.lowercased().contains("test"))
    let translation = try engine.translate(sample, mode: .translate)
    print("Literal:", translation)
    precondition(translation.contains("Russian"))
    precondition(Engine.reviewReason(sample, translation) == nil)
    precondition(Engine.reviewReason(words, compact) == nil)
    engine.cancel()
    precondition(!FileManager.default.fileExists(atPath: engine.folder.path))
}
do { try check() } catch { print(error.localizedDescription); exit(1) }
