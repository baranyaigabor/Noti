import SwiftUI

/// Glanceable Apple Watch card layout (160–210 pt wide):
/// status dot/colour, compact focal element, title line, and at most 2 fields.
struct NotiCardWatchView: View {
    let card: NotiCard
    let level: AlertLevel
    let image: Image?

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            focalSection

            if let secondary = secondaryTitle {
                Text(secondary)
                    .font(NotiCardFont.watchTitle)
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .padding(.top, 6)
            }

            if !visibleFields.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(visibleFields.enumerated()), id: \.offset) { _, field in
                        watchFieldRow(field)
                    }
                }
                .padding(.top, secondaryTitle == nil ? 6 : 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(NotiColor.bgPrimary)
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Focal Section

    @ViewBuilder
    private var focalSection: some View {
        switch card.template {
        case .metric:
            if let value = nonEmpty(card.value) {
                headlineRow(watchMetricHeadline(value: value))
            } else {
                fallbackHeadline
            }

        case .status:
            if let value = nonEmpty(card.value) {
                headlineRow(value.uppercased())
            } else {
                fallbackHeadline
            }

        case .progress:
            if let steps = card.steps {
                VStack(alignment: .leading, spacing: 5) {
                    headlineRow("\(steps.current)/\(steps.total)")
                    watchSegments(steps)
                }
            } else {
                fallbackHeadline
            }

        case .amount:
            if let value = nonEmpty(card.value) {
                headlineRow(value)
            } else {
                fallbackHeadline
            }

        case .message:
            VStack(alignment: .leading, spacing: 3) {
                headlineRow(nonEmpty(card.from) ?? nonEmpty(card.title) ?? nonEmpty(card.badge) ?? "MESSAGE")
                if let text = nonEmpty(card.text) {
                    Text(text)
                        .font(NotiCardFont.watchField)
                        .foregroundStyle(NotiColor.textPrimary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
            }

        case .error:
            VStack(alignment: .leading, spacing: 3) {
                headlineRow(nonEmpty(card.badge) ?? nonEmpty(card.title) ?? "ERROR")
                if let snippet = errorSnippet {
                    Text(snippet)
                        .font(NotiCardFont.watchField)
                        .foregroundStyle(NotiColor.statusRed)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
            }

        case .image:
            VStack(alignment: .leading, spacing: 6) {
                headlineRow(nonEmpty(card.title) ?? nonEmpty(card.badge) ?? card.fields.first?.v ?? "")
                if let image {
                    let hairline = NotiMetrics.hairline(for: displayScale)
                    Rectangle()
                        .fill(NotiColor.bgElevated)
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .overlay {
                            image
                                .resizable()
                                .scaledToFill()
                        }
                        .clipped()
                        .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
                }
            }

        case .media:
            VStack(alignment: .leading, spacing: 3) {
                headlineRow(nonEmpty(card.title) ?? nonEmpty(card.badge) ?? "")
                if let detail = nonEmpty(card.detail) {
                    Text(detail)
                        .font(NotiCardFont.watchField)
                        .foregroundStyle(NotiColor.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

        case .data:
            if let first = card.fields.first {
                headlineRow(first.v)
            } else {
                fallbackHeadline
            }

        case .text:
            if let text = nonEmpty(card.text) ?? nonEmpty(card.title) {
                headlineRow(text)
            } else {
                fallbackHeadline
            }
        }
    }

    private var fallbackHeadline: some View {
        let text = nonEmpty(card.value)
            ?? nonEmpty(card.title)
            ?? nonEmpty(card.text)
            ?? card.fields.first?.v
            ?? nonEmpty(card.badge)
            ?? ""
        return headlineRow(text)
    }

    private func headlineRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            NotiStatusDot(level: level, size: 8)
                .padding(.top, 6)
            if !text.isEmpty {
                Text(text)
                    .font(NotiCardFont.watchMetric)
                    .tracking(-0.35)
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)
            }
        }
    }

    private func watchSegments(_ steps: NotiCard.Steps) -> some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let gap: CGFloat = steps.total > 10 ? 2 : 3

        return HStack(spacing: gap) {
            ForEach(1...steps.total, id: \.self) { index in
                switch steps.state {
                case .done:
                    Rectangle()
                        .fill(index <= steps.current ? NotiColor.textPrimary : NotiColor.bgElevated)
                        .overlay(
                            Rectangle().strokeBorder(
                                index <= steps.current ? NotiColor.textPrimary : NotiCardColor.segmentEmptyBorder,
                                lineWidth: hairline
                            )
                        )
                        .frame(height: 6)
                case .failed:
                    if index < steps.current {
                        Rectangle().fill(NotiColor.textPrimary).frame(height: 6)
                    } else if index == steps.current {
                        Rectangle().fill(NotiColor.statusRed).frame(height: 6)
                    } else {
                        Rectangle()
                            .fill(NotiColor.bgElevated)
                            .overlay(Rectangle().strokeBorder(NotiCardColor.segmentEmptyBorder, lineWidth: hairline))
                            .frame(height: 6)
                    }
                case .running:
                    if index < steps.current {
                        Rectangle().fill(NotiColor.textPrimary).frame(height: 6)
                    } else if index == steps.current {
                        Rectangle()
                            .fill(NotiColor.bgElevated)
                            .overlay(Rectangle().strokeBorder(NotiColor.textPrimary, lineWidth: max(1.5, hairline * 2)))
                            .frame(height: 6)
                    } else {
                        Rectangle()
                            .fill(NotiColor.bgElevated)
                            .overlay(Rectangle().strokeBorder(NotiCardColor.segmentEmptyBorder, lineWidth: hairline))
                            .frame(height: 6)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: - Secondary Title & Fields

    private func watchMetricHeadline(value: String) -> String {
        if let label = nonEmpty(card.label) {
            let shortWord = label.split(separator: " ").first.map(String.init) ?? label
            if shortWord.count <= 6 && (shortWord.count + value.count + 1) <= 13 {
                return "\(shortWord.uppercased()) \(value)"
            }
        }
        return value
    }

    private var secondaryTitle: String? {
        switch card.template {
        case .metric:
            return nonEmpty(card.title) ?? placeFieldIndex.map { card.fields[$0].v }
        case .status:
            return nonEmpty(card.title) ?? nonEmpty(card.label)
        case .progress:
            return nonEmpty(card.steps?.label) ?? nonEmpty(card.title)
        case .amount:
            return nonEmpty(card.title) ?? nonEmpty(card.detail) ?? card.fields.first?.v
        case .message:
            return nil
        case .error:
            return nonEmpty(card.title)
        case .image:
            return nil
        case .media:
            return nil
        case .data:
            return nonEmpty(card.title)
        case .text:
            return nil
        }
    }

    /// The field that says where it happened. Only this one reads well without its key ("home-server", but not "98.1%").
    private var placeFieldIndex: Int? {
        let places: Set<String> = ["NODE", "HOST", "SERVER", "DEVICE", "MACHINE", "SERVICE", "MONITOR"]
        return card.fields.firstIndex { places.contains($0.k.uppercased()) }
    }

    private var visibleFields: [NotiCard.Field] {
        let all = Array(card.fields.prefix(6))
        switch card.template {
        case .metric:
            guard nonEmpty(card.title) == nil, let place = placeFieldIndex else { return Array(all.prefix(2)) }
            return Array(all.enumerated().filter { $0.offset != place }.map(\.element).prefix(1))
        case .amount:
            // Avoid duplicating the first field when promoted to secondaryTitle.
            if nonEmpty(card.title) == nil && nonEmpty(card.detail) == nil {
                return Array(all.dropFirst().prefix(2))
            }
            return Array(all.prefix(2))
        case .image:
            // Avoid duplicating the first field when image/title/badge were nil and it became the headline.
            if nonEmpty(card.title) == nil && nonEmpty(card.badge) == nil {
                return Array(all.dropFirst().prefix(2))
            }
            return Array(all.prefix(2))
        case .data:
            return Array(all.dropFirst().prefix(2))
        default:
            return Array(all.prefix(2))
        }
    }

    private func watchFieldRow(_ field: NotiCard.Field) -> some View {
        let key = field.k.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let val = field.v.trimmingCharacters(in: .whitespacesAndNewlines)
        let combined = key.isEmpty ? val : "\(key) \(val)"

        return Text(combined)
            .font(NotiCardFont.watchField)
            .foregroundStyle(NotiColor.textSecondary)
            .lineLimit(1)
            .truncationMode(NotiCardFieldsGrid.shouldMiddleTruncate(val) ? .middle : .tail)
    }

    private var errorSnippet: String? {
        guard let code = card.code else { return nil }
        if let note = nonEmpty(code.note) { return note }
        if let mark = code.mark, let line = code.lines.first(where: { $0.n == mark }) {
            return line.t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return code.lines.first?.t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
