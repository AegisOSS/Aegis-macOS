import Foundation
import SwiftUI
import Observation

// MARK: - Sample Tile Preset Descriptor

public struct SampleTilePreset: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let category: String
    public let organSite: String
    public let groundTruth: String
    public let simulatedProb: Double
    public let expectedSubtype: OncoTreeSubtype?
    public let isCancerous: Bool
    public let description: String

    nonisolated(unsafe) public static let catalog: [SampleTilePreset] = [
        SampleTilePreset(
            id: "lung_luad_01",
            name: "lc25000_lung_aca_041.png",
            category: "Lung Biopsy",
            organSite: "Thoracic",
            groundTruth: "Adenocarcinoma (LUAD)",
            simulatedProb: 0.984,
            expectedSubtype: .luad,
            isCancerous: true,
            description: "Acinar and papillary structures with pleomorphic hyperchromatic nuclei."
        ),
        SampleTilePreset(
            id: "breast_brca_02",
            name: "breast_idc_target1_idx10074.png",
            category: "Breast Core Needle",
            organSite: "Mammary Gland",
            groundTruth: "Invasive Ductal Carcinoma (BRCA)",
            simulatedProb: 0.962,
            expectedSubtype: .brca,
            isCancerous: true,
            description: "Invasive cords and solid nests infiltrating desmoplastic stroma."
        ),
        SampleTilePreset(
            id: "colon_crc_03",
            name: "lc25000_colon_aca_idx250.png",
            category: "Colon Endoscopy",
            organSite: "Gastrointestinal",
            groundTruth: "Colorectal Adenocarcinoma (CRC)",
            simulatedProb: 0.945,
            expectedSubtype: .crc,
            isCancerous: true,
            description: "Irregular cribriform glands with dirty necrosis and loss of goblet cells."
        ),
        SampleTilePreset(
            id: "brain_gb_04",
            name: "brain_hemg_glioma_idx850.png",
            category: "Brain Resection",
            organSite: "Central Nervous System",
            groundTruth: "Glioblastoma Multiforme (GB)",
            simulatedProb: 0.978,
            expectedSubtype: .gb,
            isCancerous: true,
            description: "Hypercellular astrocytic tumor with prominent vascular endothelial proliferation."
        ),
        SampleTilePreset(
            id: "skin_mel_05",
            name: "melanoma_isic_idx345.png",
            category: "Dermal Excision",
            organSite: "Skin / Melanocytic",
            groundTruth: "Cutaneous Melanoma (MEL)",
            simulatedProb: 0.951,
            expectedSubtype: .mel,
            isCancerous: true,
            description: "Atypical melanocytes with nuclear pseudoinclusions in dermal-epidermal junction."
        ),
        SampleTilePreset(
            id: "benign_lung_06",
            name: "lc25000_lung_benign_idx120.png",
            category: "Normal Lung",
            organSite: "Thoracic",
            groundTruth: "Benign Pulmonary Parenchyma",
            simulatedProb: 0.038,
            expectedSubtype: nil,
            isCancerous: false,
            description: "Normal alveolar architecture, thin septa, no nuclear atypia."
        ),
        SampleTilePreset(
            id: "benign_colon_07",
            name: "lc25000_colon_benign_idx089.png",
            category: "Normal Colon",
            organSite: "Gastrointestinal",
            groundTruth: "Benign Colonic Mucosa",
            simulatedProb: 0.052,
            expectedSubtype: nil,
            isCancerous: false,
            description: "Regular crypt architecture with abundant goblet cell mucin."
        )
    ]
}

// MARK: - Aegis Application Global State & Engine

@MainActor
@Observable
public final class AegisAppState {
    // Navigation
    public var selectedDestination: AegisDestination? = .tileAnalysis

    // Cascade Configuration
    public var highRecallMode: Bool = true {
        didSet {
            threshold = highRecallMode ? 0.15 : 0.50
        }
    }
    public var threshold: Double = 0.15
    public var stainMode: StainNormalizationMode = .none
    public var activeBackend: InferenceBackend = .onnxInt8

    // Single Tile State
    public var isScanning: Bool = false
    public var selectedPreset: SampleTilePreset? = SampleTilePreset.catalog[0]
    public var singleTileResult: SingleTileResult? = nil
    public var customTileImageName: String? = nil

    // Batch Scanner State
    public var batchItems: [BatchScanItem] = []
    public var isBatchScanning: Bool = false
    public var batchProgress: Double = 0.0
    public var batchSummary: BatchScanSummary = BatchScanSummary()
    public var batchFilterSubtype: OncoTreeSubtype? = nil
    public var batchFilterCategory: String = "all" // "all", "cancer", "benign"

    // Gigapixel WSI Scanner State
    public var wsiResult: WSISlideResult? = nil
    public var isWSIScanning: Bool = false
    public var wsiProgress: Double = 0.0
    public var wsiViewMode: String = "heatmap" // "thumb", "tissue", "heatmap", "subtype", "composite"
    public var selectedWSISlideId: String = "CAMELYON17_032_LUNG"

    // Global History / Recent Scans
    public var recentScans: [SingleTileResult] = []

    public init() {
        self.setupInitialDemoState()
    }

    private func setupInitialDemoState() {
        // Populate initial diagnostic history
        let initialScans = [
            SingleTileResult(
                fileName: "lc25000_lung_aca_041.png",
                stage1CancerProbability: 0.984,
                thresholdUsed: 0.15,
                wasEarlyExited: false,
                topSubtype: .luad,
                topSubtypeConfidence: 0.963,
                subtypeProbabilities: [
                    .luad: 0.963, .lusc: 0.024, .crc: 0.005, .brca: 0.003,
                    .gb: 0.001, .mel: 0.001, .prad: 0.001, .aml: 0.001, .paad: 0.001
                ],
                stage1LatencyMs: 13.8,
                stage2LatencyMs: 20.4,
                totalLatencyMs: 34.2,
                stainMode: .reinhard,
                sampleTag: "Lung Adenocarcinoma"
            ),
            SingleTileResult(
                fileName: "breast_idc_idx10074.png",
                stage1CancerProbability: 0.962,
                thresholdUsed: 0.15,
                wasEarlyExited: false,
                topSubtype: .brca,
                topSubtypeConfidence: 0.948,
                subtypeProbabilities: [
                    .brca: 0.948, .luad: 0.015, .crc: 0.012, .lusc: 0.008,
                    .gb: 0.005, .mel: 0.004, .prad: 0.003, .aml: 0.003, .paad: 0.002
                ],
                stage1LatencyMs: 14.1,
                stage2LatencyMs: 21.2,
                totalLatencyMs: 35.3,
                stainMode: .macenko,
                sampleTag: "Invasive Breast Carcinoma"
            ),
            SingleTileResult(
                fileName: "lc25000_colon_benign_idx089.png",
                stage1CancerProbability: 0.042,
                thresholdUsed: 0.15,
                wasEarlyExited: true,
                topSubtype: nil,
                topSubtypeConfidence: nil,
                subtypeProbabilities: [:],
                stage1LatencyMs: 13.2,
                stage2LatencyMs: 0.0,
                totalLatencyMs: 13.2,
                stainMode: .none,
                sampleTag: "Benign Colon Parenchyma"
            )
        ]

        self.recentScans = initialScans
        self.singleTileResult = initialScans[0]

        // Pre-generate a default WSI Slide
        self.generateDefaultWSISlide()
    }

    // MARK: - Single Tile Cascade Runner

    public func runSingleTileCascade(preset: SampleTilePreset? = nil) {
        guard !isScanning else { return }
        isScanning = true

        let activePreset = preset ?? selectedPreset ?? SampleTilePreset.catalog[0]
        selectedPreset = activePreset

        Task {
            // Realistic edge latency simulation (12-18ms Stage 1, 18-24ms Stage 2)
            try? await Task.sleep(for: .milliseconds(400))

            let s1Prob = activePreset.simulatedProb
            let isMalignant = s1Prob >= self.threshold
            let stage1Time = Double.random(in: 13.0...15.5)

            let result: SingleTileResult

            if !isMalignant {
                // Early Exit Path
                result = SingleTileResult(
                    fileName: activePreset.name,
                    stage1CancerProbability: s1Prob,
                    thresholdUsed: self.threshold,
                    wasEarlyExited: true,
                    topSubtype: nil,
                    topSubtypeConfidence: nil,
                    subtypeProbabilities: [:],
                    stage1LatencyMs: stage1Time,
                    stage2LatencyMs: 0.0,
                    totalLatencyMs: stage1Time,
                    stainMode: self.stainMode,
                    sampleTag: activePreset.groundTruth
                )
            } else {
                // Stage 2 Subtype Path
                let stage2Time = Double.random(in: 19.0...23.0)
                let top = activePreset.expectedSubtype ?? .luad
                var distribution: [OncoTreeSubtype: Double] = [:]

                let primaryProb = Double.random(in: 0.91...0.97)
                var remaining = 1.0 - primaryProb
                distribution[top] = primaryProb

                for subtype in OncoTreeSubtype.allCases where subtype != top {
                    let share = remaining * Double.random(in: 0.10...0.35)
                    distribution[subtype] = share
                    remaining -= share
                }

                result = SingleTileResult(
                    fileName: activePreset.name,
                    stage1CancerProbability: s1Prob,
                    thresholdUsed: self.threshold,
                    wasEarlyExited: false,
                    topSubtype: top,
                    topSubtypeConfidence: primaryProb,
                    subtypeProbabilities: distribution,
                    stage1LatencyMs: stage1Time,
                    stage2LatencyMs: stage2Time,
                    totalLatencyMs: stage1Time + stage2Time,
                    stainMode: self.stainMode,
                    sampleTag: activePreset.groundTruth
                )
            }

            self.singleTileResult = result
            self.recentScans.insert(result, at: 0)
            if self.recentScans.count > 20 {
                self.recentScans.removeLast()
            }
            self.isScanning = false
        }
    }

    // MARK: - Batch Directory Scanner Runner

    public func startBatchScan() {
        guard !isBatchScanning else { return }
        isBatchScanning = true
        batchProgress = 0.0

        // Build 24 diverse batch tiles
        var items: [BatchScanItem] = []
        for i in 1...24 {
            let preset = SampleTilePreset.catalog[i % SampleTilePreset.catalog.count]
            items.append(
                BatchScanItem(
                    fileName: "tile_\(String(format: "%03d", i))_\(preset.name)",
                    status: .pending
                )
            )
        }
        self.batchItems = items

        Task {
            var processed = 0
            var earlyExits = 0
            var cancerCount = 0
            var totalLatency = 0.0
            var subtypeCounts: [OncoTreeSubtype: Int] = [:]

            for i in 0..<self.batchItems.count {
                self.batchItems[i].status = .scanning
                try? await Task.sleep(for: .milliseconds(75))

                let preset = SampleTilePreset.catalog[i % SampleTilePreset.catalog.count]
                let s1Prob = preset.simulatedProb
                let isCancer = s1Prob >= self.threshold
                let itemLatency = isCancer ? Double.random(in: 32.0...38.0) : Double.random(in: 12.5...15.0)

                totalLatency += (itemLatency / 1000.0)
                processed += 1

                if !isCancer {
                    earlyExits += 1
                    self.batchItems[i].status = .earlyExitBenign
                    self.batchItems[i].stage1CancerProbability = s1Prob
                    self.batchItems[i].isEarlyExit = true
                    self.batchItems[i].latencyMs = itemLatency
                } else {
                    cancerCount += 1
                    let subtype = preset.expectedSubtype ?? .luad
                    subtypeCounts[subtype, default: 0] += 1

                    self.batchItems[i].status = .cancerSubtyped
                    self.batchItems[i].stage1CancerProbability = s1Prob
                    self.batchItems[i].isEarlyExit = false
                    self.batchItems[i].topSubtype = subtype
                    self.batchItems[i].subtypeConfidence = Double.random(in: 0.92...0.98)
                    self.batchItems[i].latencyMs = itemLatency
                }

                self.batchProgress = Double(processed) / Double(self.batchItems.count)
                self.batchSummary = BatchScanSummary(
                    totalTiles: self.batchItems.count,
                    processedTiles: processed,
                    benignEarlyExits: earlyExits,
                    cancerTiles: cancerCount,
                    totalLatencySeconds: totalLatency,
                    subtypeCounts: subtypeCounts
                )
            }

            self.isBatchScanning = false
        }
    }

    // MARK: - Gigapixel Whole-Slide Image Scanner Runner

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
