import SwiftUI

/// Cross-platform settings view for inspecting, adjusting, and resetting alert thresholds.
struct ThresholdSettingsView: View {
    @Binding var thresholds: MetricThresholds
    let onReset: (() -> Void)?

    init(thresholds: Binding<MetricThresholds>, onReset: (() -> Void)? = nil) {
        self._thresholds = thresholds
        self.onReset = onReset
    }

    var body: some View {
        #if os(tvOS)
        content.clipped()
            .navigationTitle("Alert Thresholds")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Alert Thresholds")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("thresholds-title")
                }
            }
        #else
        content.navigationTitle("Alert Thresholds")
        #endif
    }

    private var content: some View {
        Form {
            Section {
                Text("Configure warning and critical bounds for host CPU, RAM, Disk, and Temperature. Missing metrics remain unknown.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            ForEach(MetricKind.allCases) { kind in
                Section(kind.title) {
                    thresholdRow(
                        title: "Warning",
                        value: binding(for: kind, isCritical: false),
                        range: kind.allowedRange,
                        step: kind.step,
                        unit: kind.unit,
                        identifier: "thresholds-\(kind.rawValue)-warning"
                    )
                    thresholdRow(
                        title: "Critical",
                        value: binding(for: kind, isCritical: true),
                        range: kind.allowedRange,
                        step: kind.step,
                        unit: kind.unit,
                        identifier: "thresholds-\(kind.rawValue)-critical"
                    )
                }
            }

            Section {
                Button("Reset Thresholds to Defaults", role: .destructive) {
                    thresholds = .defaults
                    onReset?()
                }
                .accessibilityIdentifier("thresholds-reset")
            } footer: {
                Text("Restores default warning and critical bounds for CPU, RAM, Disk, and Temperature.")
            }
        }
    }

    private func binding(for kind: MetricKind, isCritical: Bool) -> Binding<Double> {
        Binding(
            get: {
                let current = thresholds.rule(for: kind)
                return isCritical ? current.critical : current.warning
            },
            set: { newValue in
                var current = thresholds.rule(for: kind)
                if isCritical {
                    current.critical = newValue
                    if current.warning > newValue {
                        current.warning = newValue
                    }
                } else {
                    current.warning = newValue
                    if current.critical < newValue {
                        current.critical = newValue
                    }
                }
                thresholds.setRule(current, for: kind)
            }
        )
    }

    @ViewBuilder
    private func thresholdRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        unit: String,
        identifier: String
    ) -> some View {
        #if os(tvOS)
        Picker(title, selection: value) {
            ForEach(steppedValues(in: range, step: step, including: value.wrappedValue), id: \.self) { candidate in
                Text("\(formatted(candidate))\(unit)").tag(candidate)
            }
        }
        .accessibilityIdentifier(identifier)
        .accessibilityValue("\(formatted(value.wrappedValue))\(unit)")
        #else
        Stepper(value: value, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                Text("\(formatted(value.wrappedValue))\(unit)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .accessibilityIdentifier(identifier)
        .accessibilityValue("\(formatted(value.wrappedValue))\(unit)")
        #endif
    }

    private func steppedValues(in range: ClosedRange<Double>, step: Double, including currentValue: Double) -> [Double] {
        guard step > 0 else { return [range.lowerBound, range.upperBound] }
        var values: [Double] = []
        var current = range.lowerBound
        while current <= range.upperBound + 0.0001 {
            values.append(current)
            current += step
        }
        if currentValue.isFinite,
           range.contains(currentValue),
           !values.contains(where: { abs($0 - currentValue) < 0.0001 }) {
            values.append(currentValue)
            values.sort()
        }
        return values
    }

    private func formatted(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }
}
