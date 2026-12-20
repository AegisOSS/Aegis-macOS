import Foundation
import SwiftUI
import UniformTypeIdentifiers

public enum BatchCSVSerializer {
    private static let headers = [
        "FileName",
        "Stage1CancerProb",
        "EarlyExit",
        "OncoTreeSubtype",
        "SubtypeConfidence",
        "LatencyMs",
    ]

    public static func serialize(_ items: [BatchScanItem]) -> String {
        let rows = items.map { item in
            [
                item.fileName,
                item.stage1CancerProbability.map { String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? "",
                item.isEarlyExit ? "TRUE" : "FALSE",
                item.topSubtype?.code ?? "",
                item.subtypeConfidence.map { String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? "",
                item.latencyMs.map { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? "",
            ]
        }

        return ([headers] + rows)
            .map { $0.map(escape).joined(separator: ",") }
            .joined(separator: "\n") + "\n"
    }

    private static func escape(_ field: String) -> String {
        guard field.contains(where: { ",\"\r\n".contains($0) }) else {
            return field
        }
        return "\"\(field.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}

public struct BatchCSVDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    public let text: String

    public init(items: [BatchScanItem]) {
        text = BatchCSVSerializer.serialize(items)
    }

    public init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
