import XCTest
@testable import AegisEdgeApp

final class BatchCSVSerializerTests: XCTestCase {
    func testSerializesCommasQuotesAndEmbeddedNewlines() {
        let item = BatchScanItem(
            fileName: "sample,\"one\"\ncontinued.png",
            stage1CancerProbability: 0.875,
            isEarlyExit: false,
            topSubtype: .luad,
            subtypeConfidence: 0.9234,
            latencyMs: 34.25
        )

        XCTAssertEqual(
            BatchCSVSerializer.serialize([item]),
            """
            FileName,Stage1CancerProb,EarlyExit,OncoTreeSubtype,SubtypeConfidence,LatencyMs
            "sample,""one""
            continued.png",0.8750,FALSE,LUAD,0.9234,34.25

            """
        )
    }

    func testSerializesMissingOptionalValuesAsEmptyColumns() {
        let item = BatchScanItem(fileName: "benign.png", isEarlyExit: true)

        XCTAssertEqual(
            BatchCSVSerializer.serialize([item]),
            """
            FileName,Stage1CancerProb,EarlyExit,OncoTreeSubtype,SubtypeConfidence,LatencyMs
            benign.png,,TRUE,,,

            """
        )
    }

    func testPreservesUnicodeFilenames() {
        let item = BatchScanItem(fileName: "乳腺-样本-é.png")

        XCTAssertTrue(BatchCSVSerializer.serialize([item]).contains("乳腺-样本-é.png"))
    }

    func testDocumentUsesUTF8SerializedCSV() {
        let document = BatchCSVDocument(items: [BatchScanItem(fileName: "乳腺-样本.png")])

        XCTAssertTrue(document.text.hasPrefix("FileName,Stage1CancerProb,EarlyExit"))
        XCTAssertTrue(document.text.contains("乳腺-样本.png"))
    }
}
