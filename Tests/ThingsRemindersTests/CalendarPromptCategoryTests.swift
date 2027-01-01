import Foundation
import Testing
@testable import ThingsRemindersCore

struct CalendarPromptCategoryTests {
    private func event(title: String, calendar: String) -> CalendarEventItem {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        return CalendarEventItem(
            eventIdentifier: UUID().uuidString,
            calendarID: calendar,
            calendarTitle: calendar,
            title: title,
            startDate: start,
            endDate: start.addingTimeInterval(86_400),
            isAllDay: true
        )
    }

    @Test func classifiesHolidayAnniversaryAndRegularCalendars() {
        #expect(event(title: "元旦（休）", calendar: "中国大陆节假日").promptCategory == .holiday)
        #expect(event(title: "妈妈生日", calendar: "生日与纪念日").promptCategory == .anniversary)
        #expect(event(title: "项目评审", calendar: "工作日历").promptCategory == .other)
    }

    @Test func anniversaryTermsTakePrecedence() {
        #expect(event(title: "节日纪念日", calendar: "节日").promptCategory == .anniversary)
        #expect(event(title: "Christmas", calendar: "Holidays").promptCategory == .holiday)
    }
}
