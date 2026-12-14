import SwiftUI
import Combine
import EventKit
import MapKit
import CoreLocation

// ============================================================
// MARK: - App
// ============================================================

@main
struct SYSUCourseImporterApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowResizability(.contentSize)
    }
}


// ============================================================
// MARK: - Building zones
// ============================================================

enum BuildingZone: String, CaseIterable, Hashable {
    case A
    case B
    case C
    case D
    case E
    case F

    var latitude: Double {
        switch self {
        case .A: return 22.346977
        case .B: return 22.347297
        case .C: return 22.348081
        case .D: return 22.348657
        case .E: return 22.349633
        case .F: return 22.350091
        }
    }

    var longitude: Double {
        switch self {
        case .A: return 113.589140
        case .B: return 113.589060
        case .C: return 113.588878
        case .D: return 113.588892
        case .E: return 113.588940
        case .F: return 113.588934
        }
    }

    // Apple Maps Place IDs supplied from Apple Maps.
    var placeID: String {
        switch self {
        case .A:
            return "H2710I3F9267AC3CF15"

        case .B:
            return "H2710I3F9267AC4F18F"

        case .C:
            return "H2710I3F8391EF7B5D0"

        case .D:
            return "H2710I3F8391EF84651"

        case .E:
            return "H2710I3F8391EF7D022"

        case .F:
            return "H2710I3F8391EF7C2CA"
        }
    }

    var fallbackCoordinate: CLLocation {
        CLLocation(
            latitude: latitude,
            longitude: longitude
        )
    }
}


enum TeachingWeekday: Int, CaseIterable, Identifiable {
    case monday = 0
    case tuesday = 1
    case wednesday = 2
    case thursday = 3
    case friday = 4
    case saturday = 5
    case sunday = 6

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .monday: return "星期一"
        case .tuesday: return "星期二"
        case .wednesday: return "星期三"
        case .thursday: return "星期四"
        case .friday: return "星期五"
        case .saturday: return "星期六"
        case .sunday: return "星期日"
        }
    }
}


// ============================================================
// MARK: - Course model
// ============================================================

struct CourseSpec: Identifiable {
    let id: String

    let code: String
    let name: String
    let teacher: String

    let startWeek: Int
    let endWeek: Int

    // Monday = 0
    // Tuesday = 1
    // Wednesday = 2
    // Thursday = 3
    // Friday = 4
    let weekdayOffset: Int

    let startPeriod: Int
    let endPeriod: Int

    let room: String
    let zone: BuildingZone

    var title: String {
        [code, name]
            .map {
                $0.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
            }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // Exact text to display in Apple Calendar.
    var locationTitle: String {
        "珠海校区教学大楼\(room)"
    }

    var notes: String {
        """
        教师：\(teacher)
        节次：第\(startPeriod)-\(endPeriod)节
        课室：\(locationTitle)
        """
    }

    var occurrenceCount: Int {
        endWeek - startWeek + 1
    }
}


// ============================================================
// MARK: - Course data
// ============================================================

enum CourseData {

    // period:
    // startHour, startMinute, endHour, endMinute
    static let periodTimes: [Int: (Int, Int, Int, Int)] = [
        1:  (8,  0,  8, 45),
        2:  (8, 55,  9, 40),
        3:  (10, 10, 10, 55),
        4:  (11, 5, 11, 50),
        5:  (14, 20, 15, 5),
        6:  (15, 15, 16, 0),
        7:  (16, 30, 17, 15),
        8:  (17, 25, 18, 10),
        9:  (19, 0, 19, 45),
        10: (19, 55, 20, 40),
        11: (20, 50, 21, 35)
    ]

    static func periodLabel(_ period: Int) -> String {
        guard let time = periodTimes[period] else {
            return "第\(period)节"
        }

        return String(
            format: "第%d节（%02d:%02d–%02d:%02d）",
            period,
            time.0,
            time.1,
            time.2,
            time.3
        )
    }

}


// ============================================================
// MARK: - Importer
// ============================================================

@MainActor
final class CourseImporter: ObservableObject {

    private let eventStore = EKEventStore()

    private let shanghai =
        TimeZone(identifier: "Asia/Shanghai")!

    @Published var calendars: [EKCalendar] = []

    @Published var selectedCalendarID: String = ""

    @Published var statusText =
        "点击“请求日历权限”开始。"

    @Published var isBusy = false

    @Published var useTravelTime = true

    @Published var travelTimeMinutes = 5


    init() {
        let status =
            EKEventStore.authorizationStatus(for: .event)

        if status == .fullAccess {
            loadCalendars()
            statusText = "已有日历权限。请选择目标日历。"
        }
    }


    // ========================================================
    // MARK: Calendar authorization
    // ========================================================

    func requestAccess() async {

        isBusy = true

        defer {
            isBusy = false
        }

        do {

            let granted =
                try await eventStore
                    .requestFullAccessToEvents()

            guard granted else {
                statusText =
                    """
                    没有获得日历权限。
                    请到 系统设置 → 隐私与安全性 → 日历 检查权限。
                    """
                return
            }

            // Make sure EventKit refreshes after permission.
            eventStore.reset()

            loadCalendars()

            statusText =
                "日历权限已获得。请选择目标日历。"

        } catch {

            statusText =
                "请求日历权限失败：\(error.localizedDescription)"
        }
    }


    private func loadCalendars() {

        let writableCalendars =
            eventStore
                .calendars(for: .event)
                .filter {
                    $0.allowsContentModifications
                }
                .sorted {
                    $0.title.localizedCompare($1.title)
                        == .orderedAscending
                }

        calendars = writableCalendars

        // Prefer "School".
        if let school =
            writableCalendars.first(where: {
                $0.title.caseInsensitiveCompare("School")
                    == .orderedSame
            }) {

            selectedCalendarID =
                school.calendarIdentifier

            return
        }

        // Otherwise Calendar's default.
        if let defaultCalendar =
            eventStore.defaultCalendarForNewEvents,
           writableCalendars.contains(where: {
               $0.calendarIdentifier
                   == defaultCalendar.calendarIdentifier
           }) {

            selectedCalendarID =
                defaultCalendar.calendarIdentifier

            return
        }

        // Otherwise first writable calendar.
        selectedCalendarID =
            writableCalendars.first?
                .calendarIdentifier ?? ""
    }


    // ========================================================
    // MARK: Import
    // ========================================================

    func importManual(
        course: CourseSpec,
        weekOneMonday: Date
    ) async {

        guard !course.title.isEmpty,
              !course.teacher.isEmpty,
              !course.room.isEmpty,
              course.startPeriod <= course.endPeriod,
              (1...40).contains(course.startWeek),
              (1...40).contains(course.endWeek),
              course.startWeek <= course.endWeek
        else {
            statusText = "课程信息不完整，请检查后再导入。"
            return
        }

        let calendar = makeShanghaiCalendar()

        guard calendar.component(
            .weekday,
            from: weekOneMonday
        ) == 2 else {
            statusText = "第一周开始日期需要选择星期一。"
            return
        }

        guard !useTravelTime ||
                (1...240).contains(travelTimeMinutes)
        else {
            statusText = "行程时间需要填写 1–240 分钟。"
            return
        }

        await importCourses(
            [course],
            weekOneMonday: weekOneMonday,
            completionTitle: "手动课程导入完成。"
        )
    }


    private func importCourses(
        _ courses: [CourseSpec],
        weekOneMonday: Date,
        completionTitle: String
    ) async {

        guard
            !selectedCalendarID.isEmpty,
            let targetCalendar =
                calendars.first(where: {
                    $0.calendarIdentifier
                        == selectedCalendarID
                })
        else {

            statusText =
                "请先选择一个目标日历。"

            return
        }

        isBusy = true

        defer {
            isBusy = false
        }

        statusText =
            "正在从 Apple Maps 解析教学楼地点…"


        // Resolve every used Apple Maps POI once.

        var mapItems: [BuildingZone: MKMapItem] = [:]

        let usedZones =
            Set(courses.map { $0.zone })

        for zone in usedZones {

            if let item =
                await resolveMapItem(for: zone) {

                mapItems[zone] = item
            }
        }


        var created = 0
        var skipped = 0
        var travelTimeApplied = 0
        var mapItemApplied = 0
        var coordinateFallbacks = 0


        do {

            for course in courses {

                let startDate =
                    makeStartDate(
                        for: course,
                        weekOneMonday: weekOneMonday
                    )

                let endDate =
                    makeEndDate(
                        for: course,
                        weekOneMonday: weekOneMonday
                    )


                // Avoid importing the same recurring series twice.

                if eventAlreadyExists(
                    course: course,
                    startDate: startDate,
                    calendar: targetCalendar
                ) {

                    skipped += 1
                    continue
                }


                let event =
                    EKEvent(eventStore: eventStore)


                // ------------------------------------------------
                // Basic event details
                // ------------------------------------------------

                event.calendar = targetCalendar

                event.title = course.title

                event.startDate = startDate

                event.endDate = endDate

                event.timeZone = shanghai

                event.notes = course.notes


                // ------------------------------------------------
                // Human-facing location
                // ------------------------------------------------

                event.location =
                    course.locationTitle


                // ------------------------------------------------
                // Structured Apple Maps location
                // ------------------------------------------------

                if let mapItem =
                    mapItems[course.zone] {

                    /*
                     Real Apple Maps POI
                           ↓
                     MKMapItem
                           ↓
                     EKStructuredLocation

                     The underlying POI remains the building zone,
                     but Calendar sees the classroom title.
                     */

                    let structured =
                        EKStructuredLocation(
                            mapItem: mapItem
                        )

                    structured.title =
                        course.locationTitle

                    structured.radius = 50

                    event.structuredLocation =
                        structured

                    mapItemApplied += 1

                } else {

                    /*
                     If the Place ID lookup fails,
                     retain a structured coordinate.
                     */

                    let structured =
                        EKStructuredLocation(
                            title: course.locationTitle
                        )

                    structured.geoLocation =
                        course.zone.fallbackCoordinate

                    structured.radius = 50

                    event.structuredLocation =
                        structured

                    coordinateFallbacks += 1
                }


                // ------------------------------------------------
                // Experimental Travel Time
                // ------------------------------------------------

                if useTravelTime {

                    if applyTravelTime(
                        minutes: travelTimeMinutes,
                        to: event
                    ) {

                        travelTimeApplied += 1
                    }
                }


                // ------------------------------------------------
                // Weekly recurrence
                // ------------------------------------------------

                let recurrenceEnd =
                    EKRecurrenceEnd(
                        occurrenceCount:
                            course.occurrenceCount
                    )

                let weeklyRule =
                    EKRecurrenceRule(
                        recurrenceWith: .weekly,
                        interval: 1,
                        end: recurrenceEnd
                    )

                event.addRecurrenceRule(
                    weeklyRule
                )


                // ------------------------------------------------
                // Batch save
                // ------------------------------------------------

                try eventStore.save(
                    event,
                    span: .thisEvent,
                    commit: false
                )

                created += 1
            }


            try eventStore.commit()


            // ----------------------------------------------------
            // Completion report
            // ----------------------------------------------------

            var result =
                """
                \(completionTitle)

                新建课程系列：\(created)
                跳过已存在系列：\(skipped)
                Apple Maps POI：\(mapItemApplied)
                坐标 fallback：\(coordinateFallbacks)
                """

            if useTravelTime {

                result +=
                    """

                    \(travelTimeMinutes)分钟行程时间：\(travelTimeApplied)/\(created)
                    """

                if created > 0 &&
                    travelTimeApplied == 0 {

                    result +=
                        """

                        当前系统没有暴露 setTravelTime:，
                        因此没有写入实验性 travelTime。
                        """
                }
            }

            statusText = result


        } catch {

            eventStore.reset()

            statusText =
                "导入失败：\(error.localizedDescription)"
        }
    }


    // ========================================================
    // MARK: Experimental travel time
    // ========================================================

    private func applyTravelTime(
        minutes: Int,
        to event: EKEvent
    ) -> Bool {

        /*
         Apple Calendar has a Travel Time UI.

         EventKit does not publicly document an EKEvent
         travelTime property.

         Historically the Objective-C object exposes:

             setTravelTime:

         through Key-Value Coding.

         Check that setter before attempting KVC.

         EventKit stores the value in seconds.
         */

        let setter =
            NSSelectorFromString(
                "setTravelTime:"
            )

        guard event.responds(to: setter) else {
            return false
        }

        event.setValue(
            TimeInterval(minutes * 60),
            forKey: "travelTime"
        )

        return true
    }


    // ========================================================
    // MARK: Apple Maps Place ID
    // ========================================================

    private func resolveMapItem(
        for zone: BuildingZone
    ) async -> MKMapItem? {

        /*
         This syntax follows Apple's WWDC24 Place ID example:

         MKMapItem.Identifier(rawValue:)
         MKMapItemRequest(mapItemIdentifier:)
         */

        guard let identifier =
            MKMapItem.Identifier(
                rawValue: zone.placeID
            )
        else {

            print(
                "Invalid Place ID for zone \(zone.rawValue)"
            )

            return nil
        }


        let request =
            MKMapItemRequest(
                mapItemIdentifier: identifier
            )


        do {

            let item =
                try await request.mapItem

            print(
                """
                Resolved zone \(zone.rawValue):
                \(item.name ?? "Unknown")
                """
            )

            return item

        } catch {

            print(
                """
                Apple Maps lookup failed for \
                zone \(zone.rawValue):
                \(error.localizedDescription)
                """
            )

            return nil
        }
    }


    // ========================================================
    // MARK: Date calculation
    // ========================================================

    private func makeShanghaiCalendar()
        -> Calendar {

        var calendar =
            Calendar(identifier: .gregorian)

        calendar.timeZone = shanghai

        return calendar
    }


    private func makeStartDate(
        for course: CourseSpec,
        weekOneMonday: Date
    ) -> Date {

        guard let period =
            CourseData.periodTimes[
                course.startPeriod
            ]
        else {

            fatalError(
                "Unknown start period \(course.startPeriod)"
            )
        }

        return makeDate(
            weekOneMonday: weekOneMonday,
            week: course.startWeek,
            weekdayOffset:
                course.weekdayOffset,
            hour: period.0,
            minute: period.1
        )
    }


    private func makeEndDate(
        for course: CourseSpec,
        weekOneMonday: Date
    ) -> Date {

        guard let period =
            CourseData.periodTimes[
                course.endPeriod
            ]
        else {

            fatalError(
                "Unknown end period \(course.endPeriod)"
            )
        }

        return makeDate(
            weekOneMonday: weekOneMonday,
            week: course.startWeek,
            weekdayOffset:
                course.weekdayOffset,
            hour: period.2,
            minute: period.3
        )
    }


    private func makeDate(
        weekOneMonday: Date,
        week: Int,
        weekdayOffset: Int,
        hour: Int,
        minute: Int
    ) -> Date {

        let calendar =
            makeShanghaiCalendar()


        var components =
            calendar.dateComponents(
                [.year, .month, .day],
                from: weekOneMonday
            )

        components.timeZone = shanghai
        components.hour = hour
        components.minute = minute
        components.second = 0

        let firstWeekDate =
            calendar.date(from: components)!


        let numberOfDays =
            ((week - 1) * 7)
            + weekdayOffset


        return calendar.date(
            byAdding: .day,
            value: numberOfDays,
            to: firstWeekDate
        )!
    }


    // ========================================================
    // MARK: Duplicate prevention
    // ========================================================

    private func eventAlreadyExists(
        course: CourseSpec,
        startDate: Date,
        calendar: EKCalendar
    ) -> Bool {

        let searchStart =
            startDate.addingTimeInterval(
                -5 * 60
            )

        let searchEnd =
            startDate.addingTimeInterval(
                5 * 60
            )


        let predicate =
            eventStore.predicateForEvents(
                withStart: searchStart,
                end: searchEnd,
                calendars: [calendar]
            )


        let matches =
            eventStore.events(
                matching: predicate
            )


        return matches.contains { event in

            let sameTitle =
                event.title == course.title

            let sameStart =
                abs(
                    event.startDate
                        .timeIntervalSince(
                            startDate
                        )
                ) < 2

            return sameTitle && sameStart
        }
    }
}


// ============================================================
// MARK: - SwiftUI
// ============================================================

struct ContentView: View {

    @StateObject
    private var importer =
        CourseImporter()

    @State private var courseCode = ""
    @State private var courseName = ""
    @State private var teacher = ""
    @State private var zone = BuildingZone.C
    @State private var roomNumber = ""
    @State private var weekday = TeachingWeekday.monday
    @State private var startPeriod = 1
    @State private var endPeriod = 2
    @State private var startWeek = 1
    @State private var endWeek = 16
    @State private var weekOneMonday: Date = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!

        return calendar.date(
            from: DateComponents(
                timeZone: calendar.timeZone,
                year: 2026,
                month: 9,
                day: 7
            )
        )!
    }()


    private var shanghaiCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone =
            TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }


    private var trimmedCourseCode: String {
        courseCode.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
    }


    private var trimmedCourseName: String {
        courseName.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
    }


    private var trimmedTeacher: String {
        teacher.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
    }


    private var normalizedRoomNumber: String {
        var value =
            roomNumber
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .uppercased()

        if let first = value.first,
           BuildingZone(
               rawValue: String(first)
           ) != nil {
            value.removeFirst()
        }

        return value
    }


    private var normalizedRoom: String {
        zone.rawValue + normalizedRoomNumber
    }


    private var isWeekOneMonday: Bool {
        shanghaiCalendar.component(
            .weekday,
            from: weekOneMonday
        ) == 2
    }


    private var validationMessage: String? {
        if trimmedCourseName.isEmpty {
            return "请输入课程名称。"
        }

        if trimmedTeacher.isEmpty {
            return "请输入教师姓名。"
        }

        if normalizedRoomNumber.isEmpty {
            return "请输入课室号。"
        }

        if endPeriod < startPeriod {
            return "结束节次不能早于开始节次。"
        }

        if !(1...40).contains(startWeek) ||
            !(1...40).contains(endWeek) {
            return "上课周数需要填写 1–40。"
        }

        if endWeek < startWeek {
            return "结束周不能早于开始周。"
        }

        if !isWeekOneMonday {
            return "第一周开始日期需要选择星期一。"
        }

        if importer.useTravelTime &&
            !(1...240).contains(
                importer.travelTimeMinutes
            ) {
            return "行程时间需要填写 1–240 分钟。"
        }

        return nil
    }


    private var draftCourse: CourseSpec {
        CourseSpec(
            id: "MANUAL",
            code: trimmedCourseCode,
            name: trimmedCourseName,
            teacher: trimmedTeacher,
            startWeek: startWeek,
            endWeek: endWeek,
            weekdayOffset: weekday.rawValue,
            startPeriod: startPeriod,
            endPeriod: endPeriod,
            room: normalizedRoom,
            zone: zone
        )
    }


    var body: some View {
        ScrollView {
            VStack(
                alignment: .leading,
                spacing: 18
            ) {
                VStack(
                    alignment: .leading,
                    spacing: 5
                ) {
                    Text("中山大学课程导入器")
                        .font(.title2)
                        .fontWeight(.bold)

                    Text("手动输入一门课程，每次只导入当前内容")
                        .foregroundStyle(.secondary)
                }

                Divider()

                HStack {
                    Button("请求日历权限") {
                        Task {
                            await importer.requestAccess()
                        }
                    }
                    .disabled(importer.isBusy)

                    if importer.isBusy {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if !importer.calendars.isEmpty {
                    Picker(
                        "目标日历",
                        selection: $importer.selectedCalendarID
                    ) {
                        ForEach(
                            importer.calendars,
                            id: \.calendarIdentifier
                        ) { calendar in
                            Text(calendar.title)
                                .tag(calendar.calendarIdentifier)
                        }
                    }

                    GroupBox("课程信息") {
                        Grid(
                            alignment: .leading,
                            horizontalSpacing: 14,
                            verticalSpacing: 12
                        ) {
                            GridRow {
                                Text("课程代码")
                                TextField(
                                    "可选，例如 SSE7703",
                                    text: $courseCode
                                )
                            }

                            GridRow {
                                Text("课程名称")
                                TextField(
                                    "例如 高级分布式系统",
                                    text: $courseName
                                )
                            }

                            GridRow {
                                Text("教师")
                                TextField(
                                    "教师姓名",
                                    text: $teacher
                                )
                            }

                            GridRow {
                                Text("教学大楼")
                                Picker("", selection: $zone) {
                                    ForEach(
                                        BuildingZone.allCases,
                                        id: \.self
                                    ) { item in
                                        Text("\(item.rawValue)区")
                                            .tag(item)
                                    }
                                }
                                .labelsHidden()
                            }

                            GridRow {
                                Text("课室")
                                HStack(spacing: 8) {
                                    Text(zone.rawValue)
                                        .foregroundStyle(.secondary)
                                    TextField(
                                        "例如 207",
                                        text: $roomNumber
                                    )
                                }
                            }

                            GridRow {
                                Text("上课星期")
                                Picker("", selection: $weekday) {
                                    ForEach(
                                        TeachingWeekday.allCases
                                    ) { day in
                                        Text(day.title).tag(day)
                                    }
                                }
                                .labelsHidden()
                            }

                            GridRow {
                                Text("节次")
                                HStack {
                                    Picker(
                                        "开始",
                                        selection: $startPeriod
                                    ) {
                                        ForEach(1...11, id: \.self) {
                                            Text(CourseData.periodLabel($0))
                                                .tag($0)
                                        }
                                    }

                                    Text("至")

                                    Picker(
                                        "结束",
                                        selection: $endPeriod
                                    ) {
                                        ForEach(1...11, id: \.self) {
                                            Text(CourseData.periodLabel($0))
                                                .tag($0)
                                        }
                                    }
                                }
                                .labelsHidden()
                            }

                            GridRow {
                                Text("上课周")
                                HStack(spacing: 8) {
                                    Text("第")

                                    TextField(
                                        "开始周",
                                        value: $startWeek,
                                        format: .number
                                    )
                                    .multilineTextAlignment(.center)
                                    .frame(width: 64)

                                    Text("至")

                                    TextField(
                                        "结束周",
                                        value: $endWeek,
                                        format: .number
                                    )
                                    .multilineTextAlignment(.center)
                                    .frame(width: 64)

                                    Text("周")
                                }
                            }

                            GridRow {
                                Text("第一周周一")
                                DatePicker(
                                    "",
                                    selection: $weekOneMonday,
                                    displayedComponents: .date
                                )
                                .labelsHidden()
                                .environment(
                                    \.timeZone,
                                    TimeZone(
                                        identifier: "Asia/Shanghai"
                                    )!
                                )
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }

                    HStack(spacing: 10) {
                        Toggle(
                            "设置行程时间",
                            isOn: $importer.useTravelTime
                        )

                        Spacer()

                        TextField(
                            "分钟",
                            value: $importer.travelTimeMinutes,
                            format: .number
                        )
                        .multilineTextAlignment(.trailing)
                        .frame(width: 60)
                        .disabled(!importer.useTravelTime)

                        Text("分钟")
                            .foregroundStyle(.secondary)

                        Stepper(
                            "",
                            value: $importer.travelTimeMinutes,
                            in: 1...240
                        )
                        .labelsHidden()
                        .disabled(!importer.useTravelTime)
                    }

                    Text(
                        "行程时间使用系统未公开的兼容接口；如果当前 macOS 不支持，程序会自动跳过。"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    GroupBox("导入预览") {
                        VStack(
                            alignment: .leading,
                            spacing: 7
                        ) {
                            Text(
                                draftCourse.title.isEmpty
                                    ? "尚未填写课程"
                                    : draftCourse.title
                            )
                            .fontWeight(.semibold)

                            Text(
                                "\(weekday.title) · 第\(startWeek)–\(endWeek)周 · 第\(startPeriod)–\(endPeriod)节"
                            )

                            Text("📍 \(draftCourse.locationTitle)")

                            if !trimmedTeacher.isEmpty {
                                Text("教师：\(trimmedTeacher)")
                            }

                            if importer.useTravelTime {
                                Text(
                                    "行程时间：\(importer.travelTimeMinutes)分钟"
                                )
                            }
                        }
                        .frame(
                            maxWidth: .infinity,
                            alignment: .leading
                        )
                        .padding(.vertical, 4)
                    }

                    if let validationMessage {
                        Label(
                            validationMessage,
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.callout)
                        .foregroundStyle(.orange)
                    }

                    Button("导入这一门课程") {
                        let course = draftCourse
                        let firstMonday = weekOneMonday

                        Task {
                            await importer.importManual(
                                course: course,
                                weekOneMonday: firstMonday
                            )
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        importer.isBusy ||
                        importer.selectedCalendarID.isEmpty ||
                        validationMessage != nil
                    )
                }

                GroupBox("状态") {
                    Text(importer.statusText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(
                            maxWidth: .infinity,
                            alignment: .leading
                        )
                        .padding(.vertical, 4)
                }
            }
            .padding(24)
        }
        .frame(width: 700, height: 820)
        .onChange(of: startPeriod) { _, newValue in
            if endPeriod < newValue {
                endPeriod = newValue
            }
        }
    }
}
