import SwiftUI

/// Cross-platform settings view for inspecting, adjusting, and resetting alert thresholds.
struct ThresholdSettingsView: View {
    @Binding var thresholds: MetricThresholds
    let onReset: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
                let rule = thresholds.rule(for: kind)
                Section {
                    thresholdRow(
                        title: "Warning",
                        systemImage: "exclamationmark.triangle.fill",
                        tint: .orange,
                        value: binding(for: kind, isCritical: false),
                        range: kind.allowedRange,
                        step: kind.step,
                        unit: kind.unit,
                        identifier: "thresholds-\(kind.rawValue)-warning"
                    )
                    thresholdRow(
                        title: "Critical",
                        systemImage: "xmark.octagon.fill",
                        tint: .red,
                        value: binding(for: kind, isCritical: true),
                        range: kind.allowedRange,
                        step: kind.step,
                        unit: kind.unit,
                        identifier: "thresholds-\(kind.rawValue)-critical"
                    )
                } header: {
                    Text(kind.title)
                } footer: {
                    thresholdBandPreview(rule: rule, range: kind.allowedRange)
                        .padding(.top, 4)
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
        systemImage: String,
        tint: Color,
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
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        Stepper(value: value, in: range, step: step) {
            layout {
                HStack(spacing: 6) {
                    Image(systemName: systemImage)
                        .imageScale(.small)
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                    Text(title)
                }
                if !dynamicTypeSize.isAccessibilitySize {
                    Spacer(minLength: 8)
                }
                Text("\(formatted(value.wrappedValue))\(unit)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .accessibilityIdentifier(identifier)
        .accessibilityValue("\(formatted(value.wrappedValue))\(unit)")
        #endif
    }

    private func thresholdBandPreview(rule: MetricThresholdRule, range: ClosedRange<Double>) -> some View {
        let span = max(1e-9, range.upperBound - range.lowerBound)
        let warnFraction = min(max((rule.warning - range.lowerBound) / span, 0), 1)
        let critFraction = min(max((rule.critical - range.lowerBound) / span, warnFraction), 1)
        return GeometryReader { proxy in
            let width = max(0, proxy.size.width)
            HStack(spacing: 1) {
                Rectangle()
                    .fill(Color.green.opacity(0.75))
                    .frame(width: width * warnFraction)
                Rectangle()
                    .fill(Color.orange.opacity(0.85))
                    .frame(width: max(0, width * (critFraction - warnFraction)))
                Rectangle()
                    .fill(Color.red.opacity(0.85))
                    .frame(maxWidth: .infinity)
            }
            .clipShape(Capsule())
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    private func steppedValues(in range: ClosedRange<Double>, step: Double, including currentValue: Double) -> [Double] {
        guard step > 0, range.upperBound >= range.lowerBound else { return [range.lowerBound, range.upperBound] }
        let stepCount = Int(((range.upperBound - range.lowerBound) / step).rounded(.down))
        var values: [Double] = []
        values.reserveCapacity(stepCount + 2)
        for index in 0...stepCount {
            let candidate = range.lowerBound + Double(index) * step
            if candidate <= range.upperBound + 0.0001 {
                values.append(min(candidate, range.upperBound))
            }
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
