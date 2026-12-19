import Foundation
import SwiftUI

// MARK: - OncoTree 9-Class Cancer Subtype Taxonomy

public enum OncoTreeSubtype: String, CaseIterable, Identifiable, Codable {
    case luad = "LUAD"
    case lusc = "LUSC"
    case brca = "BRCA"
    case crc = "CRC"
    case gb = "GB"
    case mel = "MEL"
    case prad = "PRAD"
    case aml = "AML"
    case paad = "PAAD"

    public var id: String { rawValue }
    public var code: String { rawValue }

    public var fullName: String {
        switch self {
        case .luad: return "Lung Adenocarcinoma"
        case .lusc: return "Lung Squamous Cell Carcinoma"
        case .brca: return "Invasive Breast Carcinoma (IDC)"
        case .crc:  return "Colorectal Adenocarcinoma"
        case .gb:   return "Glioblastoma Multiforme"
        case .mel:  return "Cutaneous Melanoma"
        case .prad: return "Prostate Adenocarcinoma"
        case .aml:  return "Acute Myeloid Leukemia"
        case .paad: return "Pancreatic Adenocarcinoma"
        }
    }

    public var organSystem: String {
        switch self {
        case .luad, .lusc: return "Thoracic / Pulmonary"
        case .brca:        return "Breast Pathology"
        case .crc:         return "Gastrointestinal"
        case .gb:          return "Central Nervous System"
        case .mel:         return "Dermatopathology"
        case .prad:        return "Urological Pathology"
        case .aml:         return "Hematopathology"
        case .paad:        return "Pancreatobiliary"
        }
    }

    public var organSymbol: String {
        switch self {
        case .luad, .lusc: return "lungs.fill"
        case .brca:        return "waveform.path.ecg.rectangle.fill"
        case .crc:         return "circle.grid.cross.fill"
        case .gb:          return "brain.head.profile"
        case .mel:         return "hand.raised.fingers.spread.fill"
        case .prad:        return "cross.circle.fill"
        case .aml:         return "drop.fill"
        case .paad:        return "hexagon.fill"
        }
    }

    public var accentColor: Color {
        switch self {
        case .luad: return Color(red: 0.18, green: 0.78, blue: 0.94) // Cyan
        case .lusc: return Color(red: 0.32, green: 0.52, blue: 0.96) // Royal Blue
        case .brca: return Color(red: 0.95, green: 0.38, blue: 0.62) // Rose Pink
        case .crc:  return Color(red: 0.96, green: 0.55, blue: 0.22) // Orange
        case .gb:   return Color(red: 0.68, green: 0.42, blue: 0.96) // Purple
        case .mel:  return Color(red: 0.95, green: 0.72, blue: 0.18) // Amber
        case .prad: return Color(red: 0.28, green: 0.82, blue: 0.52) // Emerald Green
        case .aml:  return Color(red: 0.92, green: 0.28, blue: 0.32) // Crimson
        case .paad: return Color(red: 0.84, green: 0.82, blue: 0.28) // Golden Yellow
        }
    }

    public var shortDescription: String {
        switch self {
        case .luad: return "Malignant epithelial tumor with glandular differentiation in distal airway."
        case .lusc: return "Malignant epithelial tumor showing keratinization and intercellular bridges."
        case .brca: return "Malignant breast neoplasm infiltrating stroma with nuclear pleomorphism."
        case .crc:  return "Malignant glandular neoplasm arising from colonic mucosal epithelium."
        case .gb:   return "Grade IV astrocytoma with microvascular proliferation and pseudopalisading necrosis."
        case .mel:  return "Atypical melanocytes with nuclear pseudoinclusions in dermal-epidermal junction."
        case .prad: return "Malignant glandular proliferation with loss of basal cell layer in prostate."
        case .aml:  return "Clonal expansion of myeloid blasts in peripheral blood and bone marrow."
        case .paad: return "Invasive ductal adenocarcinoma of the exocrine pancreas."
        }
    }
}

// MARK: - Stain Normalization Modes

public enum StainNormalizationMode: String, CaseIterable, Identifiable {
    case none = "Raw RGB"
    case reinhard = "Reinhard (Lab)"
    case macenko = "Macenko (SVD)"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .none: return "Unmodified sensor input"
        case .reinhard: return "Color statistics transfer in Lab space"
        case .macenko: return "Optical density stain matrix decomposition"
        }
    }

    public var symbol: String {
        switch self {
        case .none: return "camera.filters"
        case .reinhard: return "slider.horizontal.2.square"
        case .macenko: return "wand.and.stars"
        }
    }
}

// MARK: - Edge Inference Backend

public enum InferenceBackend: String, CaseIterable, Identifiable {
    case onnxInt8 = "ONNX Runtime (Signed INT8)"
    case coreML = "Apple CoreML (Neural Engine)"
    case mlxHybrid = "Apple Silicon MLX (Metal)"
    case simulated = "Edge Engine Sandbox"

    public var id: String { rawValue }

    public var statusSummary: String {
        switch self {
        case .onnxInt8: return "Demo profile · 15.7 MB / 22.7 MB INT8 artifacts"
        case .coreML: return "Demo profile · Core ML target; no model loaded"
        case .mlxHybrid: return "Demo profile · MLX target; no model loaded"
        case .simulated: return "Local simulated profile · no model loaded"
        }
    }

    public var badgeSymbol: String {
        switch self {
        case .onnxInt8: return "cpu.fill"
        case .coreML: return "apple.logo"
        case .mlxHybrid: return "bolt.shield.fill"
        case .simulated: return "sparkles"
        }
    }
}

// MARK: - Single Tile Cascade Result

public struct SingleTileResult: Identifiable {
    public let id: UUID
    public var fileName: String
    public var sourcePath: String?
    public var stage1CancerProbability: Double
    public var thresholdUsed: Double
    public var wasEarlyExited: Bool
    public var topSubtype: OncoTreeSubtype?
    public var topSubtypeConfidence: Double?
    public var subtypeProbabilities: [OncoTreeSubtype: Double]
    public var stage1LatencyMs: Double
    public var stage2LatencyMs: Double
    public var totalLatencyMs: Double
    public var stainMode: StainNormalizationMode
    public var scannedAt: Date
    public var sampleTag: String?
    public var inputDimensions: String
    public var opticalDensityMean: Double
    public var opticalDensityStd: Double

    public var isCancerous: Bool {
        stage1CancerProbability >= thresholdUsed
    }

    public var verdictTitle: String {
        if wasEarlyExited {
            return "Early Exit: Non-Cancerous / Benign"
        } else {
            return "Cancer Detected: \(topSubtype?.fullName ?? "Malignant")"
        }
    }

    public init(
        id: UUID = UUID(),
        fileName: String,
        sourcePath: String? = nil,
        stage1CancerProbability: Double,
        thresholdUsed: Double,
        wasEarlyExited: Bool,
        topSubtype: OncoTreeSubtype? = nil,
        topSubtypeConfidence: Double? = nil,
        subtypeProbabilities: [OncoTreeSubtype: Double] = [:],
        stage1LatencyMs: Double,
        stage2LatencyMs: Double = 0.0,
        totalLatencyMs: Double,
        stainMode: StainNormalizationMode = .none,
        scannedAt: Date = Date(),
        sampleTag: String? = nil,
        inputDimensions: String = "224 × 224 × 3",
        opticalDensityMean: Double = 0.468,
        opticalDensityStd: Double = 0.182
    ) {
        self.id = id
        self.fileName = fileName
        self.sourcePath = sourcePath
        self.stage1CancerProbability = stage1CancerProbability
        self.thresholdUsed = thresholdUsed
        self.wasEarlyExited = wasEarlyExited
        self.topSubtype = topSubtype
        self.topSubtypeConfidence = topSubtypeConfidence
        self.subtypeProbabilities = subtypeProbabilities
        self.stage1LatencyMs = stage1LatencyMs
        self.stage2LatencyMs = stage2LatencyMs
        self.totalLatencyMs = totalLatencyMs
        self.stainMode = stainMode
        self.scannedAt = scannedAt
        self.sampleTag = sampleTag
        self.inputDimensions = inputDimensions
        self.opticalDensityMean = opticalDensityMean
        self.opticalDensityStd = opticalDensityStd
    }
}

// MARK: - Batch Scan Item

public struct BatchScanItem: Identifiable {
    public let id: UUID
    public var fileName: String
    public var fileUrl: URL?
    public var status: BatchItemStatus
    public var stage1CancerProbability: Double?
    public var isEarlyExit: Bool
    public var topSubtype: OncoTreeSubtype?
    public var subtypeConfidence: Double?
    public var latencyMs: Double?

    public enum BatchItemStatus: String {
        case pending = "Pending"
        case scanning = "Analyzing"
        case earlyExitBenign = "Early Exit (Benign)"
        case cancerSubtyped = "Subtyped Malignancy"
        case failed = "Error"
    }

    public init(
        id: UUID = UUID(),
        fileName: String,
        fileUrl: URL? = nil,
        status: BatchItemStatus = .pending,
        stage1CancerProbability: Double? = nil,
        isEarlyExit: Bool = false,
        topSubtype: OncoTreeSubtype? = nil,
        subtypeConfidence: Double? = nil,
        latencyMs: Double? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.fileUrl = fileUrl
        self.status = status
        self.stage1CancerProbability = stage1CancerProbability
        self.isEarlyExit = isEarlyExit
        self.topSubtype = topSubtype
        self.subtypeConfidence = subtypeConfidence
        self.latencyMs = latencyMs
    }
}

// MARK: - Batch Scan Aggregate Summary

public struct BatchScanSummary {
    public var totalTiles: Int
    public var processedTiles: Int
    public var benignEarlyExits: Int
    public var cancerTiles: Int
    public var totalLatencySeconds: Double
    public var subtypeCounts: [OncoTreeSubtype: Int]

    public var computeSavingsPercent: Double {
        guard processedTiles > 0 else { return 0.0 }
        return (Double(benignEarlyExits) / Double(processedTiles)) * 100.0
    }

    public var averageLatencyMs: Double {
        guard processedTiles > 0 else { return 0.0 }
        return (totalLatencySeconds * 1000.0) / Double(processedTiles)
    }

    public var tilesPerSecond: Double {
        guard totalLatencySeconds > 0 else { return 0.0 }
        return Double(processedTiles) / totalLatencySeconds
    }

    public init(
        totalTiles: Int = 0,
        processedTiles: Int = 0,
        benignEarlyExits: Int = 0,
        cancerTiles: Int = 0,
        totalLatencySeconds: Double = 0.0,
        subtypeCounts: [OncoTreeSubtype: Int] = [:]
    ) {
        self.totalTiles = totalTiles
        self.processedTiles = processedTiles
        self.benignEarlyExits = benignEarlyExits
        self.cancerTiles = cancerTiles
        self.totalLatencySeconds = totalLatencySeconds
        self.subtypeCounts = subtypeCounts
    }
}

// MARK: - Gigapixel WSI Slide Models

public struct WSISlideResult: Identifiable {
    public let id: UUID
    public var slideName: String
    public var dimensions: (width: Int, height: Int)
    public var gridDimensions: (rows: Int, cols: Int)
    public var totalTiles: Int
    public var tissueTiles: Int
    public var backgroundGlassTiles: Int
    public var earlyExitedTiles: Int
    public var cancerTiles: Int
    public var dominantSubtype: OncoTreeSubtype
    public var dominantSubtypeRatio: Double
    public var cancerHeatmapGrid: [[Double]] // Continuous [0.0...1.0]
    public var subtypeGrid: [[OncoTreeSubtype?]] // Discrete subtype or nil
    public var tissueMaskGrid: [[Bool]] // True = histological tissue, False = glass
    public var scanDurationSeconds: Double

    public var tumorAreaPercentage: Double {
        guard tissueTiles > 0 else { return 0.0 }
        return (Double(cancerTiles) / Double(tissueTiles)) * 100.0
    }

    public var computeSavedPercent: Double {
        guard totalTiles > 0 else { return 0.0 }
        let avoided = backgroundGlassTiles + earlyExitedTiles
        return (Double(avoided) / Double(totalTiles)) * 100.0
    }
}

// MARK: - Navigation Destinations

public enum AegisDestination: Hashable, CaseIterable, Identifiable {
    case fileAnalysis
    case savedAnalyses
    case tileAnalysis
    case tileDemo
    case batchScan
    case wsiScan
    case runtimeDiagnostics

    public var id: Self { self }

    public var title: String {
        switch self {
        case .fileAnalysis: return "Analyze Files"
        case .savedAnalyses: return "Saved Analyses"
        case .tileAnalysis: return "Single Tile"
        case .tileDemo: return "Tile Demo"
        case .batchScan: return "Batch Scan"
        case .wsiScan: return "Whole Slide"
        case .runtimeDiagnostics: return "Runtime"
        }
    }

    public var subtitle: String {
        switch self {
        case .fileAnalysis: return "Tile, folder, and whole-slide inference"
        case .savedAnalyses: return "Your local analysis sessions"
        case .tileAnalysis: return "Analyze your own image"
        case .tileDemo: return "Simulated sample output · no image inference"
        case .batchScan: return "Generated sample rows and simulated timing"
        case .wsiScan: return "Generated sample tile map · no WSI analysis"
        case .runtimeDiagnostics: return "Model validation metadata and simulated timing"
        }
    }

    public var symbol: String {
        switch self {
        case .fileAnalysis: return "doc.viewfinder"
        case .savedAnalyses: return "clock"
        case .tileAnalysis: return "viewfinder.rectangular"
        case .tileDemo: return "photo.stack"
        case .batchScan: return "folder.fill.badge.gearshape"
        case .wsiScan: return "square.3.layers.3d.down.right"
        case .runtimeDiagnostics: return "cpu.fill"
        }
    }
}
