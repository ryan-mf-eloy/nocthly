import Foundation
import NocthlyCore
import Testing
@testable import NocthlyDesign

struct WidgetFormatTests {
    let format: WidgetFormat
    let now = Date(timeIntervalSince1970: 1_800_020_520)

    init() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt
        format = WidgetFormat(locale: Locale(identifier: "pt_BR"), calendar: calendar, now: now)
    }

    private func event(_ id: String, _ hours: Double, length: Double = 1, isAllDay: Bool = false) -> CalendarEvent {
        let start = now.addingTimeInterval(hours * 3600)
        return CalendarEvent(id: id, title: id, start: start, end: start.addingTimeInterval(length * 3600), isAllDay: isAllDay)
    }

    @Test func groupsByDayInOrder() {
        let days = format.days([event("c", 26), event("b", 3), event("all", 4, isAllDay: true), event("a", 1), event("z", 72)])
        #expect(days.map { $0.events.map(\.id) } == [["all", "a", "b"], ["c"], ["z"]])
        #expect(days[0].title == L("Hoje", "Today"))
        #expect(days[1].title == L("Amanhã", "Tomorrow"))
        #expect(!days[2].title.isEmpty && days[2].title != days[1].title)
        #expect(format.days([]).isEmpty)
    }

    @Test func timesUseTheGivenLocaleAndZone() {
        #expect(format.time(of: event("a", 0)).hasPrefix("10:42"))
        #expect(format.time(of: event("a", 0)).hasSuffix("11:42"))
        #expect(format.time(of: event("a", 0, length: 0)) == "10:42")
        #expect(format.time(of: event("a", 0, isAllDay: true)) == L("Dia inteiro", "All day"))
    }

    @Test func joinIsHighlightedAroundTheMeeting() {
        #expect(format.isJoinable(event("a", 0.1)))
        #expect(format.isJoinable(event("a", -0.5)))
        #expect(!format.isJoinable(event("a", 0.5)))
        #expect(!format.isJoinable(event("a", -2)))
        #expect(!format.isJoinable(event("a", 0, isAllDay: true)))
    }

    @Test func peopleAndInitials() {
        #expect(WidgetFormat.people(["Ana", "Bruno", "Caio", "Davi"]) == "Ana, Bruno +2")
        #expect(WidgetFormat.people(["Ana"]) == "Ana")
        #expect(WidgetFormat.people([]).isEmpty)
        #expect(WidgetFormat.initials(of: "marina de alves") == "MA")
        #expect(WidgetFormat.initials(of: "Théo") == "T")
        #expect(WidgetFormat.initials(of: "@bot-user") == "BU")
        #expect(WidgetFormat.initials(of: "  ") == "?")
    }

    @Test func tablesAlignNumbersAndFillGaps() {
        let table = WidgetFormat.table(columns: ["Name", "Total"], rows: [["a", "R$ 1.200,50"], ["b", ""], ["c", "-12%", "extra"]])
        #expect(table.alignments == [.leading, .trailing, .leading])
        #expect(table.header.count == 3)
        #expect(table.rows.allSatisfy { $0.count == 3 })
        #expect(table.rows[2][2].plain == "extra")
    }

    @Test func numbers() {
        #expect(WidgetFormat.isNumber("1,204"))
        #expect(WidgetFormat.isNumber("22:15"))
        #expect(!WidgetFormat.isNumber("NOC-41"))
        #expect(!WidgetFormat.isNumber("-"))
    }
}

@MainActor
struct DesignScenesTests {
    @Test func scenesHaveUniqueNamesAndSaneSizes() {
        let scenes = DesignScenes.all()
        #expect(Set(scenes.map(\.name)).count == scenes.count)
        #expect(scenes.count > 25)
        #expect(scenes.allSatisfy { $0.size.width > 100 && $0.size.width <= 800 && $0.size.height > 100 && $0.size.height <= 500 })
    }
}
