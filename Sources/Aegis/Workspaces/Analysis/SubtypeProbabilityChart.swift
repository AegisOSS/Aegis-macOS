import Charts
import SwiftUI

/// A shared, readable distribution for real and demonstration results.
struct SubtypeProbabilityChart: View {
    let probabilities: [String: Double]
    var uncertain = false
    private var codes: [String] {
        probabilities.keys.sorted {
            let left = probabilities[$0] ?? 0
            let right = probabilities[$1] ?? 0
            return left == right ? $0 < $1 : left > right
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if uncertain {
                Label("Subtype uncertain", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text("No subtype reached 50%. Review the image and raw model scores.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if let first = codes.first {
                HStack(alignment: .firstTextBaseline) {
                    Text(first).font(.title2.weight(.semibold))
                    Text((probabilities[first] ?? 0).formatted(.percent.precision(.fractionLength(1))))
                        .font(.title2).foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                }
            }
            StatefulInspectorDisclosure(title: uncertain ? "Raw model scores" : "All subtype probabilities") {
            Chart(codes, id: \.self) { code in
                BarMark(
                    x: .value("Probability", probabilities[code] ?? 0),
                    y: .value("Subtype", code),
                    height: .fixed(12)
                )
                .cornerRadius(3)
                .foregroundStyle(code == codes.first ? Color.accentColor : Color.secondary.opacity(0.35))
                .accessibilityLabel(code)
                .accessibilityValue((probabilities[code] ?? 0).formatted(.percent.precision(.fractionLength(1))))
            }
            .chartXScale(domain: 0...1)
            .chartYScale(domain: codes)
            .chartXAxis {
                AxisMarks(values: [0.0, 0.5, 1.0]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(number, format: .percent.precision(.fractionLength(0)))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(preset: .aligned, position: .leading, values: codes) { _ in
                    AxisValueLabel(anchor: .trailing)
                }
            }
            .frame(height: CGFloat(codes.count) * 34 + 28)
            .accessibilityLabel("Subtype probability distribution")
            }
        }
        .padding(.vertical, 8)
    }
}
