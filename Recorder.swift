import AVFoundation

final class Recorder: NSObject {
    private var engine: AVAudioEngine?
    private var capture: Capture?

    var onError: ((String) -> Void)?
    var level: Float { capture?.level ?? 0 }

    func start(at url: URL) throws {
        guard engine == nil else {
            throw Failure("Запись уже идёт.")
        }
        guard url.isFileURL, url.pathExtension.lowercased() == "wav",
              !FileManager.default.fileExists(atPath: url.path) else {
            throw Failure("Для записи нужен свободный путь к WAV-файлу.")
        }
        guard AVCaptureDevice.default(for: .audio) != nil else {
            throw Failure("Микрофон недоступен.")
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let hardwareFormat = input.inputFormat(forBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard hardwareFormat.channelCount > 0, hardwareFormat.sampleRate > 0,
              format.channelCount > 0, format.sampleRate > 0 else {
            throw Failure("Микрофон недоступен.")
        }

        let capture = try Capture(url: url, inputFormat: format)
        let bufferSize = AVAudioFrameCount(format.sampleRate * 0.12)
        input.installTap(onBus: 0, bufferSize: bufferSize, format: nil) { [weak self, capture] buffer, _ in
            guard let error = capture.append(buffer) else { return }
            DispatchQueue.main.async { [weak self, weak capture] in
                guard let self, let capture, self.capture === capture else { return }
                self.fail(error.localizedDescription)
            }
        }

        self.engine = engine
        self.capture = capture
        NotificationCenter.default.addObserver(
            self, selector: #selector(configurationChanged(_:)),
            name: .AVAudioEngineConfigurationChange, object: engine
        )
        do {
            try engine.start()
        } catch {
            cancel()
            throw error
        }
    }

    func stop() throws {
        guard let capture = detach() else {
            throw Failure("Запись ещё не началась.")
        }
        do {
            try capture.finish()
        } catch {
            capture.discard()
            throw error
        }
    }

    func cancel() {
        detach()?.discard()
    }

    private func detach() -> Capture? {
        guard let engine, let capture else { return nil }
        self.engine = nil
        self.capture = nil
        NotificationCenter.default.removeObserver(self, name: .AVAudioEngineConfigurationChange, object: engine)
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        return capture
    }

    @objc private func configurationChanged(_ notification: Notification) {
        guard let engine = notification.object as? AVAudioEngine else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.engine === engine, !engine.isRunning else { return }
            self.fail("Запись остановилась при изменении настроек аудиоустройства.")
        }
    }

    private func fail(_ message: String) {
        cancel()
        onError?(message)
    }

    private struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    private final class Capture {
        private let url: URL
        private let converter: AVAudioConverter
        private let output: AVAudioPCMBuffer
        private let lock = NSLock()
        private var file: AVAudioFile?
        private var failure: Error?
        private var peak: Float = 0
        private var receivedFrames = false

        var level: Float { lock.withLock { peak } }

        init(url: URL, inputFormat: AVAudioFormat) throws {
            guard let format = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true
            ), let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8_192),
               let converter = AVAudioConverter(from: inputFormat, to: format) else {
                throw Failure("Не удалось настроить преобразование звука в WAV.")
            }
            self.url = url
            self.output = output
            self.converter = converter
            do {
                file = try AVAudioFile(forWriting: url, settings: format.settings,
                                       commonFormat: .pcmFormatInt16, interleaved: true)
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        }

        func append(_ input: AVAudioPCMBuffer) -> Error? {
            lock.withLock {
                guard let file, failure == nil, input.frameLength > 0 else { return nil }
                do {
                    guard input.format == converter.inputFormat else {
                        throw Failure("Формат микрофона изменился во время записи.")
                    }
                    try write(input, to: file)
                    receivedFrames = true
                    return nil
                } catch {
                    failure = error
                    return error
                }
            }
        }

        func finish() throws {
            try lock.withLock {
                guard let file else { return }
                defer { self.file = nil }
                if let failure { throw failure }
                if receivedFrames { try write(nil, to: file) }
                guard file.length > 0 else {
                    throw Failure("Микрофон не успел передать звук.")
                }
            }
        }

        func discard() {
            lock.withLock { file = nil }
            try? FileManager.default.removeItem(at: url)
        }

        private func write(_ input: AVAudioPCMBuffer?, to file: AVAudioFile) throws {
            var pending = input
            var bufferPeak: Int32 = 0
            var status: AVAudioConverterOutputStatus
            repeat {
                var error: NSError?
                status = converter.convert(to: output, error: &error) { _, inputStatus in
                    if let buffer = pending {
                        pending = nil
                        inputStatus.pointee = .haveData
                        return buffer
                    }
                    inputStatus.pointee = input == nil ? .endOfStream : .noDataNow
                    return nil
                }
                if let error { throw error }
                if status == .error {
                    throw Failure("Не удалось преобразовать записанный звук.")
                }
                if output.frameLength > 0 {
                    try file.write(from: output)
                    if let samples = output.int16ChannelData?[0] {
                        for index in 0..<Int(output.frameLength) {
                            bufferPeak = max(bufferPeak, abs(Int32(samples[index])))
                        }
                    }
                }
            } while status == .haveData
            peak = Float(bufferPeak) / 32_768
        }
    }
}
