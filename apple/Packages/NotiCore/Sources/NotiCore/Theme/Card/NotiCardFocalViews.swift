import SwiftUI

// MARK: - Focal Content Resolution & Fallback

enum NotiCardFocal {
    case metric
    case status
    case progress(NotiCard.Steps)
    case amount(String)
    case message
    case error(NotiCard.Code)
    case image(Image)
    case media
    case text(String)
}

/// Resolves which focal view to show, applying graceful fallback when focal data is missing.
struct NotiCardResolvedContent {
    let focal: NotiCardFocal?
    let gridFields: [NotiCard.Field]
    let inlineMediaField: NotiCard.Field?
    let fieldsAreFocal: Bool
    let focalTopSpacing: CGFloat

    init(
        card: NotiCard,
        image: Image?,
        receivedAt: Date,
        includeReceivedFallback: Bool
    ) {
        let rawFields = Array(card.fields.prefix(6))
        let fallbackText = Self.nonEmpty(card.text) ?? Self.nonEmpty(card.title) ?? Self.nonEmpty(card.value)

        switch card.template {
        case .metric:
            if Self.nonEmpty(card.value) != nil || card.bar != nil {
                self.focal = .metric
                self.gridFields = rawFields
                self.inlineMediaField = nil
                self.fieldsAreFocal = false
                self.focalTopSpacing = 11
                return
            }

        case .status:
            if Self.nonEmpty(card.value) != nil {
                self.focal = .status
                self.gridFields = rawFields
                self.inlineMediaField = nil
                self.fieldsAreFocal = false
                self.focalTopSpacing = 11
                return
            }

        case .progress:
            if let steps = card.steps {
                self.focal = .progress(steps)
                self.gridFields = rawFields
                self.inlineMediaField = nil
                self.fieldsAreFocal = false
                self.focalTopSpacing = 11
                return
            }

        case .amount:
            if let value = Self.nonEmpty(card.value) {
                self.focal = .amount(value)
                self.gridFields = rawFields
                self.inlineMediaField = nil
                self.fieldsAreFocal = false
                self.focalTopSpacing = 11
                return
            }

        case .message:
            if Self.nonEmpty(card.text) != nil || Self.nonEmpty(card.from) != nil {
                self.focal = .message
                self.gridFields = rawFields
                self.inlineMediaField = nil
                self.fieldsAreFocal = false
                self.focalTopSpacing = 11
                return
            }

        case .error:
            if let code = card.code, !code.lines.isEmpty {
                self.focal = .error(code)
                self.gridFields = rawFields
                self.inlineMediaField = nil
                self.fieldsAreFocal = false
                self.focalTopSpacing = 11
                return
            }

        case .image:
            if let image {
                self.focal = .image(image)
                self.gridFields = rawFields
                self.inlineMediaField = nil
                self.fieldsAreFocal = false
                self.focalTopSpacing = 11
                return
            }

        case .media:
            let hasMediaInfo = Self.nonEmpty(card.title) != nil
                || Self.nonEmpty(card.detail) != nil
                || Self.nonEmpty(card.text) != nil
                || image != nil
            if hasMediaInfo {
                self.focal = .media
                if rawFields.count == 1 {
                    self.inlineMediaField = rawFields[0]
                    self.gridFields = []
                } else {
                    self.inlineMediaField = nil
                    self.gridFields = rawFields
                }
                self.fieldsAreFocal = false
                self.focalTopSpacing = 12
                return
            }

        case .data:
            if !rawFields.isEmpty {
                self.focal = Self.nonEmpty(card.title).map { .text($0) }
                self.gridFields = rawFields
                self.inlineMediaField = nil
                self.fieldsAreFocal = true
                self.focalTopSpacing = 11
                return
            }

        case .text:
            if let text = fallbackText {
                self.focal = .text(text)
                if rawFields.isEmpty && includeReceivedFallback {
                    self.gridFields = [
                        NotiCard.Field(k: "RECEIVED", v: Self.formatTime(receivedAt))
                    ]
                } else {
                    self.gridFields = rawFields
                }
                self.inlineMediaField = nil
                self.fieldsAreFocal = false
                self.focalTopSpacing = 12
                return
            }
        }

        // Fallback when focal data is missing: field grid if available, else text.
        if !rawFields.isEmpty {
            self.focal = nil
            self.gridFields = rawFields
            self.inlineMediaField = nil
            self.fieldsAreFocal = true
            self.focalTopSpacing = 11
        } else if let text = fallbackText {
            self.focal = .text(text)
            self.gridFields = []
            self.inlineMediaField = nil
            self.fieldsAreFocal = false
            self.focalTopSpacing = 12
        } else {
            self.focal = nil
            self.gridFields = []
            self.inlineMediaField = nil
            self.fieldsAreFocal = false
            self.focalTopSpacing = 0
        }
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 1. Metric

struct NotiCardMetricView: View {
    let card: NotiCard
    let level: AlertLevel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let label = card.label, !label.isEmpty {
                Text(label)
                    .font(NotiCardFont.metricLabel)
                    .tracking(0.88)
                    .textCase(.uppercase)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else if let title = card.title, !title.isEmpty {
                Text(title)
                    .font(NotiCardFont.metricLabel)
                    .tracking(0.24)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            if let value = card.value, !value.isEmpty {
                Text(value)
                    .font(NotiCardFont.metricValue)
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.55)
                    .padding(.top, 3)
            }

            if let bar = card.bar {
                NotiCardBarView(bar: bar, level: level)
                    .padding(.top, 10)
            }
        }
    }
}

// MARK: - 2. Status

struct NotiCardStatusView: View {
    let card: NotiCard
    let level: AlertLevel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let title = card.title, !title.isEmpty {
                Text(title)
                    .font(NotiCardFont.metricLabel)
                    .tracking(0.24)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            } else if let label = card.label, !label.isEmpty {
                Text(label)
                    .font(NotiCardFont.metricLabel)
                    .tracking(0.88)
                    .textCase(.uppercase)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
            }

            if let value = card.value, !value.isEmpty {
                HStack(alignment: .center, spacing: 10) {
                    Rectangle()
                        .fill(NotiColor.level(level))
                        .frame(width: 4)
                        .frame(minHeight: 28)
                        .accessibilityHidden(true)

                    Text(value)
                        .font(NotiCardFont.statusWord)
                        .tracking(1.9)
                        .textCase(.uppercase)
                        .foregroundStyle(NotiColor.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.55)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - 3. Progress

struct NotiCardProgressView: View {
    let title: String?
    let steps: NotiCard.Steps

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let segmentGap: CGFloat = steps.total > 12 ? 2 : 4

        VStack(alignment: .leading, spacing: 0) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(NotiCardFont.metricLabel)
                    .tracking(0.24)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.bottom, 4)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(steps.current)/\(steps.total)")
                    .font(NotiCardFont.stepsCount)
                    .foregroundStyle(NotiColor.textPrimary)
                    .fixedSize(horizontal: true, vertical: false)

                if let label = steps.label, !label.isEmpty {
                    Text(label)
                        .font(NotiCardFont.stepsName)
                        .foregroundStyle(NotiCardColor.textSoft)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
            }

            HStack(spacing: segmentGap) {
                ForEach(1...steps.total, id: \.self) { index in
                    segmentView(index: index, hairline: hairline)
                }
            }
            .padding(.top, 9)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func segmentView(index: Int, hairline: CGFloat) -> some View {
        let kind = Self.segmentKind(index: index, steps: steps)
        switch kind {
        case .done:
            Rectangle()
                .fill(NotiColor.textPrimary)
                .frame(height: 10)
        case .failed:
            Rectangle()
                .fill(NotiColor.statusRed)
                .frame(height: 10)
        case .running:
            Rectangle()
                .fill(NotiColor.bgElevated)
                .overlay(Rectangle().strokeBorder(NotiColor.textPrimary, lineWidth: max(1.5, hairline * 2)))
                .frame(height: 10)
        case .empty:
            Rectangle()
                .fill(NotiColor.bgElevated)
                .overlay(Rectangle().strokeBorder(NotiCardColor.segmentEmptyBorder, lineWidth: hairline))
                .frame(height: 10)
        }
    }

    private enum SegmentKind { case done, failed, running, empty }

    private static func segmentKind(index: Int, steps: NotiCard.Steps) -> SegmentKind {
        switch steps.state {
        case .done:
            return index <= steps.current ? .done : .empty
        case .failed:
            if index < steps.current { return .done }
            if index == steps.current { return .failed }
            return .empty
        case .running:
            if index < steps.current { return .done }
            if index == steps.current { return .running }
            return .empty
        }
    }
}

// MARK: - 4. Amount

struct NotiCardAmountView: View {
    let title: String?
    let label: String?
    let value: String
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let label, !label.isEmpty {
                Text(label)
                    .font(NotiCardFont.metricLabel)
                    .tracking(0.88)
                    .textCase(.uppercase)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
            } else if let title, !title.isEmpty {
                Text(title)
                    .font(NotiCardFont.metricLabel)
                    .tracking(0.24)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
            }

            Text(value)
                .font(NotiCardFont.metricValue)
                .foregroundStyle(NotiColor.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.5)

            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(NotiCardFont.mediaMeta)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(2)
            }
        }
    }
}

// MARK: - 5. Message

struct NotiCardMessageView: View {
    let sender: String?
    let text: String?

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        VStack(alignment: .leading, spacing: 4) {
            if let sender, !sender.isEmpty {
                Text(sender)
                    .font(NotiCardFont.quoteSender)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            if let text, !text.isEmpty {
                Text(text)
                    .font(NotiCardFont.quoteText)
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineSpacing(3)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 9)
        .padding(.horizontal, 11)
        .background(NotiColor.bgElevated)
        .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(NotiColor.textPrimary)
                .frame(width: 2)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - 6. Error / Code

struct NotiCardErrorView: View {
    let title: String?
    let code: NotiCard.Code

    @Environment(\.displayScale) private var displayScale

    private var numberWidth: Int {
        let maxNum = code.lines.compactMap(\.n).max() ?? 0
        return maxNum > 0 ? String(maxNum).count : 0
    }

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        VStack(alignment: .leading, spacing: 6) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(NotiCardFont.metricLabel)
                    .tracking(0.24)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(code.lines.prefix(5).enumerated()), id: \.offset) { _, line in
                    let isMarked = code.mark != nil && line.n == code.mark
                    codeRow(line: line, isMarked: isMarked)
                }

                if let note = code.note, !note.isEmpty {
                    noteRow(note)
                }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NotiColor.bgElevated)
            .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
        }
    }

    private func codeRow(line: NotiCard.Code.Line, isMarked: Bool) -> some View {
        let prefix = linePrefix(line.n)

        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            if !prefix.isEmpty {
                Text(prefix)
                    .font(NotiCardFont.codeLine)
                    .foregroundStyle(isMarked ? NotiColor.textPrimary : NotiColor.textSecondary)
            }
            Text(line.t)
                .font(NotiCardFont.codeLine)
                .foregroundStyle(isMarked ? NotiColor.textPrimary : NotiColor.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
        .padding(.horizontal, 10)
        .background(isMarked ? NotiColor.levelBackground(.red) : Color.clear)
        .overlay(alignment: .leading) {
            if isMarked {
                Rectangle()
                    .fill(NotiColor.statusRed)
                    .frame(width: 2)
                    .accessibilityHidden(true)
            }
        }
    }

    private func noteRow(_ note: String) -> some View {
        let indent = numberWidth > 0 ? String(repeating: " ", count: numberWidth + 2) : ""
        return Text(indent + note)
            .font(NotiCardFont.codeLine)
            .foregroundStyle(NotiColor.statusRed)
            .lineLimit(2)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
            .padding(.horizontal, 10)
    }

    private func linePrefix(_ number: Int?) -> String {
        guard numberWidth > 0 else { return "" }
        guard let number else {
            return String(repeating: " ", count: numberWidth + 2)
        }
        let s = String(number)
        let pad = max(0, numberWidth - s.count)
        return String(repeating: " ", count: pad) + s + "  "
    }
}

// MARK: - 7. Image

struct NotiCardImageView: View {
    let title: String?
    let image: Image

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        VStack(alignment: .leading, spacing: 6) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(NotiCardFont.metricLabel)
                    .tracking(0.24)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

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
}

// MARK: - 8. Media

struct NotiCardMediaView: View {
    let card: NotiCard
    let image: Image?
    let inlineField: NotiCard.Field?

    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                if let image {
                    posterView(image: image, hairline: hairline)
                }
                infoColumn(hairline: hairline)
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                if let image {
                    posterView(image: image, hairline: hairline)
                }
                infoColumn(hairline: hairline)
            }
        }
    }

    private func posterView(image: Image, hairline: CGFloat) -> some View {
        Rectangle()
            .fill(NotiColor.bgElevated)
            .frame(width: 76, height: 116)
            .overlay {
                image
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
            .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
    }

    private func infoColumn(hairline: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title = card.title, !title.isEmpty {
                Text(title)
                    .font(NotiCardFont.mediaTitle)
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let detail = card.detail, !detail.isEmpty {
                Text(detail)
                    .font(NotiCardFont.mediaMeta)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .padding(.top, 3)
            }

            if let inlineField {
                inlineFieldBox(inlineField, hairline: hairline)
                    .padding(.top, 8)
            }

            if let text = card.text, !text.isEmpty {
                Text(text)
                    .font(NotiCardFont.mediaSynopsis)
                    .foregroundStyle(NotiCardColor.textSoft)
                    .lineSpacing(2.5)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func inlineFieldBox(_ field: NotiCard.Field, hairline: CGFloat) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(field.k)
                    .font(NotiCardFont.fieldKey)
                    .tracking(0.77)
                    .textCase(.uppercase)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(field.v)
                    .font(NotiCardFont.fieldValue)
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(1)
                    .truncationMode(NotiCardFieldsGrid.shouldMiddleTruncate(field.v) ? .middle : .tail)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(field.k)
                    .font(NotiCardFont.fieldKey)
                    .tracking(0.77)
                    .textCase(.uppercase)
                    .foregroundStyle(NotiColor.textSecondary)
                    .lineLimit(1)
                Text(field.v)
                    .font(NotiCardFont.fieldValue)
                    .foregroundStyle(NotiColor.textPrimary)
                    .lineLimit(2)
                    .truncationMode(NotiCardFieldsGrid.shouldMiddleTruncate(field.v) ? .middle : .tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(NotiColor.bgElevated)
        .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
    }
}

// MARK: - 9. Plain Text

struct NotiCardTextView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(text.count > 60 ? NotiCardFont.plainTextMedium : NotiCardFont.plainTextLarge)
            .foregroundStyle(NotiColor.textPrimary)
            .lineSpacing(2)
            .lineLimit(6)
            .truncationMode(.tail)
            .fixedSize(horizontal: false, vertical: true)
    }
}
