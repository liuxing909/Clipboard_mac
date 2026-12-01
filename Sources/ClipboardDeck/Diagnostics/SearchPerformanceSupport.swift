import AppKit
import ClipboardCore

@MainActor
enum SearchPerformanceSupport {
    static func run() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "ClipboardDeck-search-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let result: [String: Any] = [
            "scope": "AppModel search; synthetic text, no window, clipboard, polling or hotkey",
            "timing":
                "query setter return and uniquely matching row ready; asynchronous completion observed at ~5 ms intervals",
            "short_text": try measure(at: root.appendingPathComponent("short"), longRows: 0),
            "mixed_text": try measure(at: root.appendingPathComponent("mixed"), longRows: 32),
        ]
        let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys, .prettyPrinted])
        print(String(decoding: data, as: UTF8.self))
    }

    private static func measure(at directory: URL, longRows: Int) throws -> [String: Any] {
        let model = AppModel(directory: directory, isPreview: true)
        guard let store = model.store else { throw HistoryError.damagedHistory }
        let phrase = "用于历史检索的中文 mixed text. "
        var ids: [UUID] = []
        var textBytes = 0
        for i in 0..<200 {
            let repetitions = i >= 200 - longRows ? 262_144 / phrase.utf8.count : 256 / phrase.utf8.count
            let text = String(repeating: phrase, count: repetitions) + String(format: " 唯一条目-%03d", i)
            textBytes += text.utf8.count
            ids.append(try store.add(.text(text), sourceApp: "Fixture"))
        }
        model.refresh()
        model.prepareForPresentation()
        var input: [Double] = []
        var ready: [Double] = []
        for i in 0..<12 {
            let index = 188 + i
            let query = String(format: "唯一条目-%03d", index)
            let start = ProcessInfo.processInfo.systemUptime
            model.query = query
            let returned = ProcessInfo.processInfo.systemUptime
            guard
                SelfTestWait.until(
                    timeout: 10,
                    {
                        model.visibleEntries.count == 1 && model.visibleEntries.first?.id == ids[index]
                    })
            else {
                throw PreviewSupport.TestError.failed("search benchmark did not deliver the uniquely matching result")
            }
            let finished = ProcessInfo.processInfo.systemUptime
            if i > 0 {
                input.append((returned - start) * 1_000)
                ready.append((finished - start) * 1_000)
            }
        }
        return [
            "rows": ids.count, "long_rows": longRows, "text_bytes": textBytes,
            "query_return_ms": input, "results_ready_ms": ready,
            "query_return_median_ms": input.sorted()[input.count / 2],
            "results_ready_median_ms": ready.sorted()[ready.count / 2],
        ]
    }
}
