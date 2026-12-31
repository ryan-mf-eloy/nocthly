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

    /// A calendar the person named stays with its name.
    @Test @MainActor func onlyTheNameOfTheCatalogueIsTranslated() {
        #expect(NServiceHead.localized("Google Calendar", id: "google-calendar") == L("Google Agenda", "Google Calendar"))
        #expect(NServiceHead.localized("Trabalho", id: "google-calendar") == "Trabalho")
    }

    @Test func daysHaveNames() {
        let titles = (-1...2).map { format.title(ofDay: format.calendar.startOfDay(for: now.addingTimeInterval(Double($0) * 86_400))) }
        #expect(titles.prefix(3) == [L("Ontem", "Yesterday"), L("Hoje", "Today"), L("Amanhã", "Tomorrow")] && titles[3].contains("17"))
    }

    @Test func timesUseTheGivenLocaleAndZone() {
        #expect(format.hours(from: now, to: now.addingTimeInterval(3600)) == "10:42 às 11:42" && format.hours(from: now, to: now) == "10:42")
    }

    @Test func whatIsDueTodayIsNotLate() {
        let today = format.calendar.startOfDay(for: now)
        #expect(!format.isOverdue(today) && !format.isOverdue(now.addingTimeInterval(60)) && !format.isOverdue(today.addingTimeInterval(86_400)))
        #expect(format.isOverdue(today.addingTimeInterval(-86_400)) && format.isOverdue(now.addingTimeInterval(-60)))
    }

    @Test func daysAreNamedShortly() {
        // The present is Friday, 15 January 2027.
        #expect(format.ago(now) == L("hoje", "today") && format.ago(now.addingTimeInterval(-86_400)) == L("ontem", "yesterday"))
        #expect(format.ago(now.addingTimeInterval(-3 * 86_400)) == format.weekday(now.addingTimeInterval(-3 * 86_400)))
        #expect(format.ago(now.addingTimeInterval(-40 * 86_400)).contains("2026") && !format.ago(now.addingTimeInterval(-10 * 86_400)).contains("2027"))
        #expect(format.moment(now) == "10:42" && format.moment(now.addingTimeInterval(-86_400)) == L("ontem", "yesterday"))
        #expect(format.heading(ofDay: now) == "sexta, 15")
        #expect(format.heading(ofDay: now.addingTimeInterval(40 * 86_400)) == "quarta, 24 fev")
    }

    /// An event of next year that looks like one of this year would be approved by mistake.
    @Test func aWholeDayTellsAnotherYear() {
        #expect(!format.wholeDay(now).contains("2027") && format.wholeDay(now).contains("15"))
        #expect(format.wholeDay(now.addingTimeInterval(365 * 86_400)).contains("2028"))
    }

    @Test func hoursAndLengths() {
        #expect(format.hours(from: now, to: now.addingTimeInterval(3600)) == "10:42 às 11:42" && format.hours(from: now, to: now) == "10:42")
        #expect(format.hour(now) == "10h")
        #expect([30.0, 60, 90].map { format.length(from: now, to: now.addingTimeInterval($0 * 60)) } == ["30 min", "1 h", "1 h 30"])
        #expect([8, 192, 3760, -1, .infinity].map(WidgetFormat.time(ofSeconds:)) == ["0:08", "3:12", "1:02:40", "0:00", "0:00"])
    }

    @Test func people() {
        #expect(WidgetFormat.people(["Ana", "Bruno", "Caio", "Davi"]) == "Ana, Bruno +2")
        #expect(WidgetFormat.people(["Ana"]) == "Ana")
        #expect(WidgetFormat.people([]).isEmpty)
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
