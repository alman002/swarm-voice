import SwiftUI

enum Phase { case idle, permission, recording, recognizing, translating, sending, review }

private let mint = Color(red: 0.39, green: 0.95, blue: 0.79)
private let coral = Color(red: 1, green: 0.38, blue: 0.41)

private struct Grip: NSViewRepresentable {
    final class Handle: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ nsView: Handle, context: Context) {}
}

struct Bar: View {
    @ObservedObject var app: VoiceApp
    private var recording: Bool { app.phase == .recording }
    private var idle: Bool { app.phase == .idle }
    private var title: String {
        switch app.phase {
        case .idle: return "Swarm Voice"
        case .permission: return "Микрофон"
        case .recording: return String(format: "%02d:%02d", app.seconds / 60, app.seconds % 60)
        case .recognizing: return "Распознаю"
        case .translating: return "Перевожу"
        case .sending: return "Вставляю"
        case .review: return "Проверить"
        }
    }
    private var subtitle: String {
        switch app.phase {
        case .idle:
            if !app.barStatus.isEmpty { return app.barStatus }
            if !app.canPaste { return "Нужен доступ  →  •••" }
            return app.mode.badge + (app.autoSend ? "  ·  Авто" : "  ·  Enter")
        case .recording: return "Нажми для остановки"
        case .permission: return "Разреши доступ"
        case .review: return "Открыть текст"
        default: return "На этом Mac"
        }
    }
    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 22, height: 50)
                .overlay {
                    VStack(spacing: 3) {
                        ForEach(0..<3, id: \.self) { _ in
                            HStack(spacing: 3) {
                                Circle().frame(width: 3, height: 3)
                                Circle().frame(width: 3, height: 3)
                            }
                        }
                    }.foregroundStyle(.white.opacity(0.4)).overlay(Grip().frame(width: 22, height: 50))
                }.help("Перетащи кнопку")
            Button(action: app.click) {
                HStack(spacing: 11) {
                    ZStack {
                        Circle().fill(recording ? coral : mint)
                        if recording {
                            RoundedRectangle(cornerRadius: 4).frame(width: 16, height: 16)
                        } else if idle || app.phase == .review {
                            Image(systemName: idle ? "mic.fill" : "text.magnifyingglass")
                              .font(.system(size: 20, weight: .semibold))
                        } else {
                            ProgressView().controlSize(.small).colorScheme(.light)
                        }
                    }.foregroundStyle(Color.black.opacity(0.86)).frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(title).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                            if recording {
                                HStack(spacing: 2) {
                                    ForEach(0..<10, id: \.self) { i in
                                        Capsule().fill(coral).frame(width: 3, height: 3 + 14 * app.levels[i])
                                    }
                                }
                            }
                        }.frame(height: 18)
                        Text(subtitle).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.73))
                    }.lineLimit(1).minimumScaleFactor(0.9).frame(width: 135, alignment: .leading)
                }.frame(height: 58).contentShape(Rectangle())
            }.buttonStyle(.plain).help(idle && !app.note.isEmpty ? app.note : subtitle)
             .accessibilityLabel(idle ? "Начать запись" : recording ? "Остановить запись" : title)
             .accessibilityValue(subtitle)
            Rectangle().fill(.white.opacity(0.16)).frame(width: 1, height: 24)
            Button(action: { if idle { app.showMenu() } else { app.reset() } }) {
                Image(systemName: idle ? "ellipsis" : "xmark").font(.system(size: 15, weight: .bold))
                    .frame(width: 42, height: 48).contentShape(Rectangle())
            }.buttonStyle(.plain).help(idle ? "Настройки и выход" : "Отменить без отправки")
             .accessibilityLabel(idle ? "Меню" : "Отменить")
        }.foregroundStyle(.white)
         .frame(width: 264, height: 62)
         .background(LinearGradient(colors: [Color(white: 0.155), Color(white: 0.085)], startPoint: .topLeading, endPoint: .bottomTrailing), in: Capsule())
         .overlay(Capsule().strokeBorder(recording ? coral.opacity(0.84) : .white.opacity(0.18)))
         .environment(\.colorScheme, .dark)
    }
}

struct Review: View {
    @ObservedObject var app: VoiceApp
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "waveform").font(.title2.bold()).foregroundStyle(mint)
                Text("Swarm Voice").font(.headline)
                Spacer()
                if !app.source.isEmpty && app.source != app.result {
                    Picker("", selection: $app.showSource) {
                        Text("Перевод").tag(false)
                        Text("Оригинал").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 198)
                }
            }
            Text(app.note).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !app.result.isEmpty || !app.source.isEmpty {
                TextEditor(text: app.showSource ? $app.source : $app.result)
                  .font(.system(size: 15)).scrollContentBackground(.hidden).padding(10)
                  .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
                  .frame(minHeight: 150)
            }
            HStack {
                Button("Закрыть", action: app.reset).keyboardShortcut(.cancelAction)
                Spacer()
                if !app.canPaste {
                    Button("Доступ к ChatGPT", action: app.accessibility)
                }
                if app.needsMic { Button("Микрофон", action: app.microphoneSettings) }
                if !app.result.isEmpty || !app.source.isEmpty {
                    let text = app.showSource ? app.source : app.result
                    Button("Сохранить…") { app.save(text) }
                    Button("Скопировать") { app.copy(text) }.buttonStyle(.borderedProminent).tint(mint).foregroundStyle(.black)
                }
            }
        }.padding(20).frame(minWidth: 520, minHeight: 170).preferredColorScheme(.dark)
    }
}
