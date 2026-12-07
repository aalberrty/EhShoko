import Foundation

// The device check's files: its result, and the mark that a check is running.

extension ModelInstaller {
    func deviceCheckRecord() -> PageTranslationDeviceCheckRecord? {
        read(PageTranslationDeviceCheckRecord.self, at: layout.deviceCheckURL)
    }

    func write(_ record: PageTranslationDeviceCheckRecord) {
        write(record, to: layout.deviceCheckURL)
    }

    func removeDeviceCheckRecord() {
        ModelFiles.remove(layout.deviceCheckURL)
    }

    func deviceCheckStart() -> PageTranslationCheckStart? {
        read(PageTranslationCheckStart.self, at: layout.deviceCheckStartURL)
    }

    func write(_ start: PageTranslationCheckStart) {
        write(start, to: layout.deviceCheckStartURL)
    }

    func removeDeviceCheckStart() {
        ModelFiles.remove(layout.deviceCheckStartURL)
    }

    private func read<Value: Decodable>(_ type: Value.Type, at url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write(_ value: some Encodable, to url: URL) {
        try? layout.prepareRoot()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(value).write(to: url, options: .atomic)
    }
}
