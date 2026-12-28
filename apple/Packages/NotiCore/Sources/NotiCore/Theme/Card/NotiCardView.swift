import SwiftUI

/// Presentation context for `NotiCardView`.
public enum NotiCardStyle: Sendable {
    /// Full expanded notification card (320–430 pt wide, always dark, ambient grid background).
    case notification
    /// Embedded inside an in-app history row (no duplicate header, no grid background).
    case inline
    /// Glanceable Apple Watch layout (160–210 pt wide, status dot, focal element, title, at most 2 fields).
    case watch
}

/// Expanded notification card rendering any `NotiCard` template in Noti's sharp OLED-black brand system.
public struct NotiCardView: View {
    private let card: NotiCard
    private let level: AlertLevel
    private let sourceFallback: String
    private let receivedAt: Date
    private let image: Image?
    private let style: NotiCardStyle

    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        card: NotiCard,
        level: AlertLevel,
        sourceFallback: String,
        receivedAt: Date,
        image: Image?,
        style: NotiCardStyle
    ) {
        NotiFonts.register()
        self.card = card
        self.level = level
        self.sourceFallback = sourceFallback
        self.receivedAt = receivedAt
        self.image = image
        self.style = style
    }

    public var body: some View {
        Group {
            switch style {
            case .notification:
                notificationBody
            case .inline:
                inlineBody
            case .watch:
                NotiCardWatchView(
                    card: card,
                    level: level,
                    image: image
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    // MARK: - Notification Style

    private var notificationBody: some View {
        let hairline = NotiMetrics.hairline(for: displayScale)
        let resolved = NotiCardResolvedContent(
            card: card,
            image: image,
            receivedAt: receivedAt,
            includeReceivedFallback: true
        )

        return VStack(alignment: .leading, spacing: 0) {
            NotiCardHeader(
                source: resolvedSource,
                badge: card.badge,
                level: level
            )

            if let focal = resolved.focal {
                focalView(for: focal, resolved: resolved)
                    .padding(.top, resolved.focalTopSpacing)
            }

            if !resolved.gridFields.isEmpty {
                NotiCardFieldsGrid(
                    fields: resolved.gridFields,
                    isFocal: resolved.fieldsAreFocal
                )
                .padding(.top, 11)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 13)
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .background(AmbientGridBackground())
        .overlay(Rectangle().strokeBorder(NotiColor.borderSubtle, lineWidth: hairline))
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Inline Style

    private var inlineBody: some View {
        let resolved = NotiCardResolvedContent(
            card: card,
            image: image,
            receivedAt: receivedAt,
            includeReceivedFallback: false
        )

        return VStack(alignment: .leading, spacing: 11) {
            if let focal = resolved.focal {
                focalView(for: focal, resolved: resolved)
            }

            if !resolved.gridFields.isEmpty {
                NotiCardFieldsGrid(
                    fields: resolved.gridFields,
                    isFocal: resolved.fieldsAreFocal
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Focal Dispatch

    @ViewBuilder
    private func focalView(
        for focal: NotiCardFocal,
        resolved: NotiCardResolvedContent
    ) -> some View {
        switch focal {
        case .metric:
            NotiCardMetricView(card: card, level: level)
        case .status:
            NotiCardStatusView(card: card, level: level)
        case .progress(let steps):
            NotiCardProgressView(title: card.title, steps: steps)
        case .amount(let value):
            NotiCardAmountView(
                title: card.title,
                label: card.label,
                value: value,
                detail: card.detail
            )
        case .message:
            NotiCardMessageView(
                sender: card.from ?? card.title,
                text: card.text
            )
        case .error(let code):
            NotiCardErrorView(title: card.title, code: code)
        case .image(let renderedImage):
            NotiCardImageView(title: card.title, image: renderedImage)
        case .media:
            NotiCardMediaView(
                card: card,
                image: image,
                inlineField: resolved.inlineMediaField
            )
        case .text(let content, let detail):
            NotiCardTextView(text: content, detail: detail)
        }
    }

    // MARK: - Helpers

    private var resolvedSource: String {
        let primary = card.source?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !primary.isEmpty { return primary }
        return sourceFallback.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var accessibilitySummary: String {
        var parts: [String] = []

        if style == .notification, !resolvedSource.isEmpty {
            parts.append(resolvedSource)
        }

        if let badge = card.badge?.trimmingCharacters(in: .whitespacesAndNewlines), !badge.isEmpty {
            parts.append(badge.lowercased())
        } else {
            parts.append(Self.levelSpeechLabel(level))
        }

        if let title = card.title, !title.isEmpty {
            parts.append(title)
        }
        if let label = card.label, !label.isEmpty, label != card.title {
            parts.append(label.lowercased())
        }
        if let detail = card.detail, !detail.isEmpty {
            parts.append(detail)
        }
        if let from = card.from, !from.isEmpty, from != card.title {
            parts.append("from \(from)")
        }

        if let value = card.value, !value.isEmpty {
            parts.append(value)
        }

        if let bar = card.bar, let limit = bar.limit {
            parts.append("limit \(NotiCardNumberFormat.format(limit, unit: bar.unit))")
        }

        if let steps = card.steps {
            var stepText = "step \(steps.current) of \(steps.total)"
            if let label = steps.label, !label.isEmpty {
                stepText += ", \(label)"
            }
            stepText += ", \(steps.state.rawValue)"
            parts.append(stepText)
        }

        if let code = card.code {
            if let mark = code.mark, let marked = code.lines.first(where: { $0.n == mark }) {
                parts.append(marked.t)
            } else if let first = code.lines.first {
                parts.append(first.t)
            }
            if let note = code.note, !note.isEmpty {
                parts.append(note)
            }
        }

        if let text = card.text, !text.isEmpty {
            parts.append(text)
        }

        let fieldLimit = style == .watch ? 2 : card.fields.count
        for field in card.fields.prefix(fieldLimit) {
            let k = field.k.trimmingCharacters(in: .whitespacesAndNewlines)
            let v = field.v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !k.isEmpty && !v.isEmpty {
                parts.append("\(k.lowercased()): \(v)")
            } else if !v.isEmpty {
                parts.append(v)
            }
        }

        return parts.joined(separator: ", ")
    }

    private static func levelSpeechLabel(_ level: AlertLevel) -> String {
        switch level {
        case .red: return "critical"
        case .yellow: return "warning"
        case .green: return "ok"
        }
    }
}

// MARK: - Card Typography & Color Helpers

enum NotiCardFont {
    static var source: Font {
        .custom(NotiFonts.chakraPetchSemiBold, size: 12, relativeTo: .caption)
    }

    static var metricLabel: Font {
        .custom(NotiFonts.jetBrainsMonoMedium, size: 11, relativeTo: .caption2)
    }

    static var metricValue: Font {
        .custom(NotiFonts.jetBrainsMonoBold, size: 32, relativeTo: .largeTitle).monospacedDigit()
    }

    static var statusWord: Font {
        .custom(NotiFonts.chakraPetchBold, size: 32, relativeTo: .largeTitle)
    }

    static var stepsCount: Font {
        .custom(NotiFonts.jetBrainsMonoBold, size: 18, relativeTo: .title3).monospacedDigit()
    }

    static var stepsName: Font {
        .custom(NotiFonts.chakraPetchSemiBold, size: 18, relativeTo: .title3)
    }

    static var quoteSender: Font {
        .custom(NotiFonts.chakraPetchSemiBold, size: 13, relativeTo: .footnote)
    }

    static var quoteText: Font {
        .custom(NotiFonts.chakraPetchRegular, size: 15, relativeTo: .body)
    }

    static var codeLine: Font {
        .custom(NotiFonts.jetBrainsMonoRegular, size: 11.5, relativeTo: .caption).monospacedDigit()
    }

    static var mediaTitle: Font {
        .custom(NotiFonts.chakraPetchSemiBold, size: 16, relativeTo: .headline)
    }

    static var mediaMeta: Font {
        .custom(NotiFonts.jetBrainsMonoRegular, size: 11.5, relativeTo: .caption).monospacedDigit()
    }

    static var mediaSynopsis: Font {
        .custom(NotiFonts.chakraPetchRegular, size: 12.5, relativeTo: .footnote)
    }

    static var plainTextLarge: Font {
        .custom(NotiFonts.chakraPetchBold, size: 26, relativeTo: .title)
    }

    static var plainTextMedium: Font {
        .custom(NotiFonts.chakraPetchBold, size: 19, relativeTo: .title3)
    }

    static var barScale: Font {
        .custom(NotiFonts.jetBrainsMonoRegular, size: 11, relativeTo: .caption2).monospacedDigit()
    }

    static var fieldKey: Font {
        .custom(NotiFonts.jetBrainsMonoMedium, size: 11, relativeTo: .caption2)
    }

    static var fieldValue: Font {
        .custom(NotiFonts.jetBrainsMonoRegular, size: 12, relativeTo: .caption).monospacedDigit()
    }

    static var focalFieldValue: Font {
        .custom(NotiFonts.jetBrainsMonoMedium, size: 13, relativeTo: .subheadline).monospacedDigit()
    }

    static var watchMetric: Font {
        .custom(NotiFonts.jetBrainsMonoBold, size: 19, relativeTo: .headline).monospacedDigit()
    }

    static var watchTitle: Font {
        .custom(NotiFonts.chakraPetchSemiBold, size: 14, relativeTo: .subheadline)
    }

    static var watchField: Font {
        .custom(NotiFonts.jetBrainsMonoRegular, size: 12, relativeTo: .caption).monospacedDigit()
    }
}

enum NotiCardColor {
    /// Soft light gray (`#B8B8B8` on pure black) used in mockups for synopsis and step name.
    static let textSoft = NotiColor.textPrimary.opacity(0.72)
    /// Subtle border (`#2B2B2B` on pure black) for empty progress segments.
    static let segmentEmptyBorder = NotiColor.borderActive.opacity(0.75)
}
