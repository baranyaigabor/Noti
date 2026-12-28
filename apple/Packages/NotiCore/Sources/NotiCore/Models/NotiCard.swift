import Foundation

/// What the expanded notification shows (docs/CONTRACT-RICH.md, `noti.card`).
///
/// Decoding never fails because of one bad key: a value of the wrong type is treated as missing.
public struct NotiCard: Codable, Hashable, Sendable {
    public enum Template: String, Codable, Sendable, CaseIterable {
        case metric, status, progress, amount, message, error, image, media, data, text
    }

    public struct Bar: Codable, Hashable, Sendable {
        public var value: Double
        public var min: Double
        public var max: Double
        public var limit: Double?
        public var unit: String?

        public init(value: Double, min: Double, max: Double, limit: Double? = nil, unit: String? = nil) {
            self.value = value
            self.min = min
            self.max = max
            self.limit = limit
            self.unit = unit
        }
    }

    public struct Steps: Codable, Hashable, Sendable {
        public enum State: String, Codable, Sendable { case failed, running, done }
        public var total: Int
        /// 1-based.
        public var current: Int
        public var state: State
        public var label: String?

        public init(total: Int, current: Int, state: State, label: String? = nil) {
            self.total = total
            self.current = current
            self.state = state
            self.label = label
        }
    }

    public struct Code: Codable, Hashable, Sendable {
        public struct Line: Codable, Hashable, Sendable {
            public var n: Int?
            public var t: String

            public init(n: Int? = nil, t: String) {
                self.n = n
                self.t = t
            }
        }

        public var lines: [Line]
        /// Line number (`n`) of the failing line.
        public var mark: Int?
        public var note: String?

        public init(lines: [Line], mark: Int? = nil, note: String? = nil) {
            self.lines = lines
            self.mark = mark
            self.note = note
        }
    }

    public struct Field: Codable, Hashable, Sendable {
        public var k: String
        public var v: String

        public init(k: String, v: String) {
            self.k = k
            self.v = v
        }

        private enum CodingKeys: String, CodingKey { case k, v, at }

        /// `at` (unix seconds) wins over `v`: the moment is shown in this device's time zone.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            k = try container.decode(String.self, forKey: .k)
            v = try container.decode(String.self, forKey: .v)
            if let at = try? container.decode(Double.self, forKey: .at), at > 0 {
                v = Self.localText(Date(timeIntervalSince1970: at), now: Date(), calendar: .current)
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(k, forKey: .k)
            try container.encode(v, forKey: .v)
        }

        /// `18:15` today, `Dec 27, 18:15` on another day.
        static func localText(_ date: Date, now: Date, calendar: Calendar) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = calendar.isDate(date, inSameDayAs: now) ? "HH:mm" : "MMM d, HH:mm"
            return formatter.string(from: date)
        }
    }

    public var template: Template
    public var source: String?
    public var badge: String?
    public var title: String?
    public var value: String?
    public var label: String?
    public var detail: String?
    public var text: String?
    public var from: String?
    public var bar: Bar?
    public var steps: Steps?
    public var code: Code?
    /// https only.
    public var image: URL?
    public var fields: [Field]
    public var open: String?

    public init(
        template: Template,
        source: String? = nil,
        badge: String? = nil,
        title: String? = nil,
        value: String? = nil,
        label: String? = nil,
        detail: String? = nil,
        text: String? = nil,
        from: String? = nil,
        bar: Bar? = nil,
        steps: Steps? = nil,
        code: Code? = nil,
        image: URL? = nil,
        fields: [Field] = [],
        open: String? = nil
    ) {
        self.template = template
        self.source = source
        self.badge = badge
        self.title = title
        self.value = value
        self.label = label
        self.detail = detail
        self.text = text
        self.from = from
        self.bar = bar
        self.steps = steps
        self.code = code
        self.image = image
        self.fields = fields
        self.open = open
    }

    private enum CodingKeys: String, CodingKey {
        case template, source, badge, title, value, label, detail, text, from, bar, steps, code, image, fields, open
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func string(_ key: CodingKeys) -> String? {
            guard let raw = try? container.decode(String.self, forKey: key), !raw.isEmpty else { return nil }
            return raw
        }
        template = string(.template).flatMap(Template.init(rawValue:)) ?? .data
        source = string(.source)
        badge = string(.badge)
        title = string(.title)
        value = string(.value)
        label = string(.label)
        detail = string(.detail)
        text = string(.text)
        from = string(.from)
        open = string(.open)
        bar = (try? container.decode(Bar.self, forKey: .bar)).flatMap { bar in
            bar.max > bar.min && bar.value.isFinite ? bar : nil
        }
        steps = (try? container.decode(Steps.self, forKey: .steps)).flatMap { steps in
            (1...50).contains(steps.total) && (1...steps.total).contains(steps.current) ? steps : nil
        }
        code = (try? container.decode(Code.self, forKey: .code)).flatMap { code in
            guard !code.lines.isEmpty else { return nil }
            return Code(lines: Array(code.lines.prefix(5)), mark: code.mark, note: code.note)
        }
        image = string(.image).flatMap(URL.init(string:)).flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
        fields = Array(((try? container.decode([Field].self, forKey: .fields)) ?? []).prefix(6))
    }
}
