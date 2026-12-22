import ApplicationServices
import Foundation

@main
struct DeliveryTests {
    static func main() {
        let window = CGRect(x: 0, y: 29, width: 1277, height: 729)
        let header = CGRect(x: 269, y: 38, width: 284, height: 28)
        precondition(ChatTarget.isHeaderControl(role: "AXPopUpButton", rect: header, window: window))
        precondition(!ChatTarget.isHeaderControl(role: "AXStaticText", rect: header, window: window))
        precondition(!ChatTarget.isHeaderControl(role: "AXButton", rect: header.offsetBy(dx: 0, dy: 30), window: window))

        precondition(ChatTarget.isHomeLayout(["relative", "group/home-composer-layout"]))
        precondition(!ChatTarget.isHomeLayout(["group/thread-scroll-layout"]))
        precondition(!ChatTarget.isHomeLayout(["group/home-composer-layout-hidden"]))

        precondition(ChatTarget.isAttachmentControl(classes: ["composer-upload-remove"], label: ""))
        for label in ["Remove photo.png", "Удалить файл", "Remove", "Удалить"] {
            precondition(ChatTarget.isAttachmentControl(classes: [], label: label))
        }
        precondition(!ChatTarget.isAttachmentControl(classes: [], label: "Add files and more"))
        precondition(ChatTarget.unexpectedSendButton(emptyDraft: true, attachmentCount: 0))
        precondition(!ChatTarget.unexpectedSendButton(emptyDraft: true, attachmentCount: 1))
        precondition(!ChatTarget.unexpectedSendButton(emptyDraft: false, attachmentCount: 2))
        let photo = AXUIElementCreateApplication(1)
        let file = AXUIElementCreateApplication(2)
        precondition(ChatTarget.sameAttachments([photo, file], [photo, file]))
        precondition(!ChatTarget.sameAttachments([photo], [file]))
        precondition(!ChatTarget.sameAttachments([photo], []))
        precondition(!ChatTarget.sameAttachments([], [file]))

        let title = "Example project discussion"
        let shell = "codex-frame://prod/desktop-frame/public/installed/" + String(repeating: "a", count: 64) + "/shell.html"
        let identityCases: [(url: String?, title: String?, expected: Bool)] = [
            (shell, title, true),
            (shell + "#initialRoute=%2Flocal%2F123", "ChatGPT", false),
            (shell.replacingOccurrences(of: "prod", with: "example.com"), title, false),
            ("app://-/local/123", nil, true),
            ("app://-/index.html#/local/123", nil, true),
            ("https://chatgpt.com/c/abc", nil, true),
            ("app://-/index.html", title, true),
            (nil, title, true),
            ("app://-/index.html", "ChatGPT", false),
            ("app://-/index.html", "Codex", false),
            (nil, nil, false),
            (nil, "", false),
            ("https://example.com/c/abc", title, false),
            ("app://-/settings", title, false),
        ]
        for test in identityCases {
            let url = test.url.map { URL(string: $0)! }
            precondition(ChatTarget.hasIdentity(url: url, title: test.title) == test.expected,
                         "Unexpected chat identity for \(test.url ?? "nil"), title \(String(reflecting: test.title))")
        }

        for label in ["Send", "Steer", "Queue", "Queue message", "Send (Enter)", "Send message", "Отправить (↵)", " Отправить сообщение "] {
            precondition(ChatTarget.isSendLabel(label))
        }
        for label in ["Stop", "Steer settings", "Queue options", "Send again", "Send feedback", "Send dictated message", "Отправить голосовое сообщение"] {
            precondition(!ChatTarget.isSendLabel(label))
        }

        precondition(ChatTarget.allowsMouseFallback(after: .actionUnsupported))
        precondition(ChatTarget.allowsMouseFallback(after: .notImplemented))
        for result: AXError in [.success, .cannotComplete, .invalidUIElement, .apiDisabled] {
            precondition(!ChatTarget.allowsMouseFallback(after: result))
        }
        precondition(!ChatTarget.SendFailure("Unconfirmed delivery").draftRemains)
        precondition(ChatTarget.SendFailure("Draft remains", draftRemains: true).draftRemains)

        precondition(ChatTarget.dictationSuffix("диктовка", after: "") == "диктовка")
        precondition(ChatTarget.dictationSuffix("диктовка", after: "Черновик") == " диктовка")
        for trailing in [" ", "\n", "\t", "\u{00A0}"] {
            precondition(ChatTarget.dictationSuffix("диктовка", after: "Черновик" + trailing) == "диктовка")
        }

        let text = "First line.\nSecond line."
        let draftCases: [(value: String, expected: Bool)] = [
            (text, true),
            ("First line.\r\nSecond line.", true),
            ("First\u{00A0}line.\nSecond line.", true),
            (text + "\n", true),
            ("First line.\nChanged line.", false),
            (text + "\nExtra text.", false),
            (text + "\n\n", false),
        ]
        for test in draftCases {
            precondition(ChatTarget.matchesDraft(test.value, text) == test.expected,
                         "Unexpected draft match for \(String(reflecting: test.value))")
        }
    }
}
