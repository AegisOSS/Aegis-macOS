import Foundation
import Observation

// MARK: - App state for the simulated whole-slide demonstration

/// Owns the generated slide map shown by the Whole Slide demo. Real analysis
/// state lives in `AnalysisJobController`; nothing here represents inference.
@MainActor
@Observable
public final class AegisAppState {
    public var selectedDestination: AegisDestination? = .fileAnalysis

    // Gigapixel WSI demo
    public var wsiResult: WSISlideResult? = nil
    public var isWSIScanning: Bool = false
    public var wsiProgress: Double = 0.0
    public var wsiViewMode: String = "heatmap" // "thumb", "tissue", "heatmap", "subtype", "composite"
    public var selectedWSISlideId: String = "CAMELYON17_032_LUNG"

    public init() {
        generateDefaultWSISlide()
    }

    // MARK: - Simulated whole-slide map

    public func runWSIScan() {
        guard !isWSIScanning else { return }
        isWSIScanning = true
        wsiProgress = 0.0

        Task {
            for step in 1...10 {
                try? await Task.sleep(for: .milliseconds(120))
                self.wsiProgress = Double(step) / 10.0
            }

            self.generateDefaultWSISlide()
            self.isWSIScanning = false
        }
    }

    private func generateDefaultWSISlide() {
        let threshold = 0.15
        let rows = 28
        let cols = 38
        var heatmap: [[Double]] = []
        var subtypes: [[OncoTreeSubtype?]] = []
        var tissueMask: [[Bool]] = []

        var tissueCount = 0
        var glassCount = 0
        var earlyExitCount = 0
        var cancerCount = 0

        // Generate synthetic histological tissue morphology with tumor focus
        for r in 0..<rows {
            var heatRow: [Double] = []
            var subRow: [OncoTreeSubtype?] = []
            var maskRow: [Bool] = []

            for c in 0..<cols {
                // Oval tissue slice centered in grid
                let dx = Double(c - cols / 2) / Double(cols / 2)
                let dy = Double(r - rows / 2) / Double(rows / 2)
                let dist = sqrt(dx * dx + dy * dy)

                if dist < 0.82 {
                    // Histological tissue present
                    maskRow.append(true)
                    tissueCount += 1

                    // Tumor foci centered slightly left-of-center
                    let tumorDist = sqrt(pow(dx + 0.15, 2) + pow(dy + 0.10, 2))
                    if tumorDist < 0.38 {
                        // High cancer probability focus
                        let prob = min(0.99, max(0.65, 0.98 - tumorDist * 0.8))
                        heatRow.append(prob)
                        subRow.append(.luad)
                        cancerCount += 1
                    } else if tumorDist < 0.50 {
                        // Tumor margin / transitional zone
                        let prob = max(0.18, 0.60 - (tumorDist - 0.38) * 2.5)
                        heatRow.append(prob)
                        subRow.append(prob >= threshold ? .luad : nil)
                        if prob >= threshold {
                            cancerCount += 1
                        } else {
                            earlyExitCount += 1
                        }
                    } else {
                        // Non-cancerous benign surrounding parenchyma
                        let prob = Double.random(in: 0.01...0.09)
                        heatRow.append(prob)
                        subRow.append(nil)
                        earlyExitCount += 1
                    }
                } else {
                    // Background glass slide (filtered out by Otsu segmentation)
                    maskRow.append(false)
                    glassCount += 1
                    heatRow.append(0.0)
                    subRow.append(nil)
                }
            }

            heatmap.append(heatRow)
            subtypes.append(subRow)
            tissueMask.append(maskRow)
        }

        self.wsiResult = WSISlideResult(
            id: UUID(),
            slideName: "SAMPLE_SIMULATED_LUAD.svs",
            dimensions: (width: 42560, height: 31360),
            gridDimensions: (rows: rows, cols: cols),
            totalTiles: rows * cols,
            tissueTiles: tissueCount,
            backgroundGlassTiles: glassCount,
            earlyExitedTiles: earlyExitCount,
            cancerTiles: cancerCount,
            dominantSubtype: .luad,
            dominantSubtypeRatio: 0.964,
            cancerHeatmapGrid: heatmap,
            subtypeGrid: subtypes,
            tissueMaskGrid: tissueMask,
            scanDurationSeconds: 1.42
        )
    }
}
