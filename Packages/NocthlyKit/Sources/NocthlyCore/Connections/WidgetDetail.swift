import Foundation

/// What the services' things are made of, beyond a title and a line of support. Every value comes from outside.
extension WidgetModel {
    public enum Detail: Codable, Hashable, Sendable {
        case issue(Issue)
        case message(Message)
        case mail(Mail)
        /// A page, a note or a file.
        case page(Page)
        case meeting(Meeting)
    }

    public struct Label: Codable, Hashable, Sendable {
        public var name: String
        /// "#RRGGBB"
        public var colorHex: String?

        public init(_ name: String, colorHex: String? = nil) {
            self.name = name
            self.colorHex = colorHex
        }
    }

    /// An issue, a task or a pull request.
    public struct Issue: Codable, Hashable, Sendable {
        public enum State: String, CaseIterable, Codable, Sendable {
            case backlog, todo, started, review, done, cancelled
            /// `open` is all that some services say about an issue. The other two are only of pull requests, which can
            /// also be `cancelled`: closed without going in.
            case draft, open, merged
        }

        public enum Checks: String, CaseIterable, Codable, Sendable { case passed, failed, running }
        public enum Review: String, CaseIterable, Codable, Sendable { case approved, changesRequested, waiting }

        /// "NOC-142", "#12".
        public var key: String?
        public var state: State
        /// The state in the service's words.
        public var stateName: String?
        /// The colour that the team gave to the state.
        public var colorHex: String?
        /// 1 is urgent, 4 is low, 0 is none.
        public var priority: Int?
        public var labels: [Label]
        public var assignees: [String]
        /// The project or the repository.
        public var project: String?
        public var due: Date?
        public var isPullRequest: Bool
        public var checks: Checks?
        public var review: Review?

        public init(
            key: String? = nil, state: State, stateName: String? = nil, colorHex: String? = nil, priority: Int? = nil,
            labels: [Label] = [], assignees: [String] = [], project: String? = nil, due: Date? = nil,
            isPullRequest: Bool = false, checks: Checks? = nil, review: Review? = nil
        ) {
            self.key = key
            self.state = state
            self.stateName = stateName
            self.colorHex = colorHex
            self.priority = priority
            self.labels = labels
            self.assignees = assignees
            self.project = project
            self.due = due
            self.isPullRequest = isPullRequest
            self.checks = checks
            self.review = review
        }
    }

    /// The author is the row's title and the text its subtitle.
    public struct Message: Codable, Hashable, Sendable {
        public struct Reaction: Codable, Hashable, Sendable {
            public var emoji: String
            public var count: Int
            public init(_ emoji: String, _ count: Int) {
                self.emoji = emoji
                self.count = count
            }
        }

        public var channel: String?
        public var reactions: [Reaction]
        public var replies: Int?

        public init(channel: String? = nil, reactions: [Reaction] = [], replies: Int? = nil) {
            self.channel = channel
            self.reactions = reactions
            self.replies = replies
        }
    }

    /// The subject is the row's title.
    public struct Mail: Codable, Hashable, Sendable {
        public var sender: String
        public var recipients: [String]
        /// The first words, or the whole text of a message in a conversation.
        public var text: String?
        public var isUnread: Bool
        /// Names of files.
        public var attachments: [String]

        public init(
            sender: String, recipients: [String] = [], text: String? = nil, isUnread: Bool = false, attachments: [String] = []
        ) {
            self.sender = sender
            self.recipients = recipients
            self.text = text
            self.isUnread = isUnread
            self.attachments = attachments
        }
    }

    public struct Page: Codable, Hashable, Sendable {
        public enum Kind: String, CaseIterable, Codable, Sendable {
            case page, database, folder, text, sheet, slides, pdf, image, video, audio, archive, code, other
        }

        public var kind: Kind
        /// The picture that its author gave it.
        public var emoji: String?
        /// Where it lives: "Product › Beta".
        public var place: String?

        public init(kind: Kind = .page, emoji: String? = nil, place: String? = nil) {
            self.kind = kind
            self.emoji = emoji
            self.place = place
        }
    }

    public struct Meeting: Codable, Hashable, Sendable {
        public var people: [String]
        public var decisions: Int?
        public var tasks: Int?
        public var minutes: Int?

        public init(people: [String] = [], decisions: Int? = nil, tasks: Int? = nil, minutes: Int? = nil) {
            self.people = people
            self.decisions = decisions
            self.tasks = tasks
            self.minutes = minutes
        }
    }

    /// A number and how it got there, or a series.
    public struct Figure: Codable, Hashable, Sendable {
        public enum Style: String, Codable, Sendable {
            /// The number is what matters; the points are only its trend.
            case number
            /// Over time.
            case line
            /// Side by side.
            case bars
        }

        public struct Point: Codable, Hashable, Sendable {
            public var label: String
            public var value: Double
            public init(_ label: String, _ value: Double) {
                self.label = label
                self.value = value
            }
        }

        public var style: Style
        /// What is counted.
        public var label: String?
        public var value: Double?
        /// The difference from the time before, in the same unit.
        public var change: Double?
        /// `change` is a percentage of the time before instead.
        public var isRelative: Bool
        /// Whether `change` is good news. `nil` when nobody can tell.
        public var isGood: Bool?
        /// "R$", "$"
        public var prefix: String
        /// "%", " ms"
        public var suffix: String
        public var points: [Point]

        public init(
            style: Style, label: String? = nil, value: Double? = nil, change: Double? = nil,
            isRelative: Bool = false, isGood: Bool? = nil, prefix: String = "", suffix: String = "", points: [Point] = []
        ) {
            self.style = style
            self.label = label
            self.value = value
            self.change = change
            self.isRelative = isRelative
            self.isGood = isGood
            self.prefix = prefix
            self.suffix = suffix
            self.points = points
        }
    }
}

extension WidgetModel.Issue.State {
    /// From the words that teams use for their states. `nil` for words of their own.
    public init?(naming name: String) {
        let words = name.lowercased().filter { $0.isLetter }
        switch words {
        case "backlog", "triage", "icebox", "someday", "later": self = .backlog
        case "todo", "new", "ready", "unstarted", "planned", "selectedfordevelopment", "afazer", "pendente", "notstarted", "open", "opened",
             "aberto", "aberta":
            self = .todo
        case "started", "inprogress", "doing", "wip", "indevelopment", "emandamento", "fazendo", "active", "blocked": self = .started
        case "review", "inreview", "codereview", "qa", "testing", "intesting", "emrevisão", "emrevisao": self = .review
        case "done", "completed", "complete", "closed", "resolved", "shipped", "released", "concluído", "concluída", "concluido", "feito",
             "fechado", "resolvido":
            self = .done
        case "canceled", "cancelled", "wontfix", "wontdo", "duplicate", "notplanned", "cancelado", "cancelada", "abandoned": self = .cancelled
        case "draft", "rascunho": self = .draft
        case "merged": self = .merged
        default: return nil
        }
    }
}

extension WidgetModel.Page.Kind {
    /// From the end of a file's name.
    public init(fileName: String) {
        let ending = fileName.split(separator: ".").count > 1 ? fileName.split(separator: ".").last?.lowercased() ?? "" : ""
        self = switch ending {
        case "md", "markdown", "txt", "rtf": .page
        case "doc", "docx", "pages", "odt", "gdoc": .text
        case "xls", "xlsx", "csv", "tsv", "numbers", "ods", "gsheet": .sheet
        case "ppt", "pptx", "key", "odp", "gslides": .slides
        case "pdf": .pdf
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "avif", "svg", "tiff": .image
        case "mp4", "mov", "m4v", "webm", "mkv": .video
        case "mp3", "wav", "m4a", "aac", "ogg", "flac": .audio
        case "zip", "gz", "tar", "rar", "7z", "dmg": .archive
        case "swift", "js", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "java", "kt", "c", "h", "cpp", "cs", "html", "css", "json", "yml",
             "yaml", "toml", "sh", "sql": .code
        default: .other
        }
    }
}
