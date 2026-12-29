import AppKit
import SwiftUI

// Render the actual widget content with fictional data, outside WidgetKit.
@main
enum Preview {
    // Check the pixels rather than the view tree. At 1× a rule can exist but render no pixels.
    private static func checkDividers(_ image: CGImage, layout: RowLayout, scale: Int, name: String) {
        let pixels = NSBitmapImageRep(cgImage: image)
        let width = CGFloat(image.width / scale) - 36
        var y: CGFloat = 12 + RowLayout.header
        for section in layout.sections {
            let boundary = Int((y * CGFloat(scale)).rounded())
            // Sample across the column. A glyph or icon cannot qualify as a rule.
            let points = (1...9).map { Int((18 + width * CGFloat($0) / 10) * CGFloat(scale)) }
            let background = pixels.colorAt(x: image.width / 2, y: 5)!.usingColorSpace(.sRGB)!
            let lines = (boundary-3...boundary+3).filter { row in
                points.allSatisfy { x in
                    let color = pixels.colorAt(x: x, y: row)!.usingColorSpace(.sRGB)!
                    return abs(color.greenComponent - background.greenComponent) > 0.09
                }
            }
            precondition(lines.count == scale && lines.last! - lines.first! == scale - 1,
                         "\(name) at \(scale)x day \(section.day) expected one rule at \(boundary), found \(lines)")
            if section.group != 1 || section.title != nil { y += layout.step }
            for index in section.indices {
                y += layout.step + (layout.wrapping.contains([section.group,index]) ? RowLayout.extraLine : 0)
            }
        }
    }

    @MainActor
    static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        let json = #"{"date":"2026-12-19","events":null,"revision":0,"deleted":[],"groups":[[],[["Task",false,"","","example"]],[]]}"#
        var list = try SharedList.read(Data(json.utf8))
        func token() throws -> String? { try Snapshot.filtered(list).groups.joined().first?.token }
        let initial = try token()
        list.groups[2].append(TaskRow(title:"Unrelated",day:""))
        let unchanged = try token()
        list.events = ["example":CalendarEvent(url:"https://calendar.google.com/calendar/event?eid=abc",day:list.date,time:"")]
        let linked = try token()
        list.events?["example"]?.cancelled = true
        let canceled = try token()
        list.groups[0] = list.groups[1]
        list.groups[1] = []
        let moved = try token()
        precondition(initial == unchanged && linked != initial && canceled != linked && moved != canceled)
        let height: CGFloat = 344
        let now=ISO8601DateFormatter().date(from:"2026-12-19T14:00:00Z")!
        func layout(_ groups:[[Snapshot.Item]], wide: Bool = false) -> RowLayout {
            RowLayout(Snapshot(date:"2026-12-19",groups:groups),height:height-24,now:now,wide:wide)
        }
        var breakList = SharedList(date: "2026-12-19")
        breakList.groups[1] = [TaskRow(title: "Break", day: breakList.date, time: "09:15-09:30", isBreak: true),
                            TaskRow(title: "Review notes", day: breakList.date, time: "09:30-10:00")]
        var schedule = try Snapshot.filtered(breakList)
        schedule.groups[1][0].actionID = UUID()
        precondition(schedule.groups[1][0].completionURL == nil && schedule.groups[1][0].editorURL != nil)
        precondition(schedule.total == 1 && layout(schedule.groups).next == [1,1])
        let checked=Snapshot.Item("Done",true)
        let open=Snapshot.Item("Open")
        let ten=Array(repeating:open,count:10)
        let meeting = Snapshot.Item("Meeting",false,"Sun","11:30–12 PM")
        let later = Snapshot.Item("Later",false,"Sun","4 PM")
        let early = Snapshot.Item("Done",true,"Sun","9 AM")
        let flexible = Snapshot.Item("Flexible",false,"Sun")
        var child = Snapshot.Item("Checkpoint",false,"Sun","7 PM")
        child.checkpointIndex = 0
        let dated = [later,flexible,early,child,Snapshot.Item("Same",false,"Sun","09:00-09:15")]
        for group in [0,2] {
            var groups = [[],[open],[]]
            groups[group] = dated
            precondition(layout(groups,wide:true).sections.last?.indices == [2,3,4,0,1])
        }
        let limited = layout([[],Array(ten.prefix(9)),[later,early,flexible]])
        precondition(limited.sections.last?.indices == [1])
        let crowdedDay = Snapshot(date: "2026-12-19", groups: [[checked,open],[checked]+Array(ten.prefix(5)),[open,open,open,meeting]])
        let crowded = layout(crowdedDay.groups)
        let blocks = crowded.sections
        precondition(blocks.map(\.group) == [1, 2, 2] && blocks.map(\.indices) == [Array(0..<6), [3], [0,1]])
        precondition(crowded.remainingToday == 0 && crowded.step >= 23)
        precondition(crowded.next==[2,3])
        precondition(WidgetSchedule(crowdedDay, now: now).next?.time == ISO8601DateFormatter().date(from:"2026-12-20T16:30:00Z"))
        precondition(WidgetSchedule.refreshDate(schedule, now: now) == now.addingTimeInterval(1800))
        precondition(WidgetSchedule.refreshDate(schedule, now: now.addingTimeInterval(600)) == now.addingTimeInterval(1860))
        let dayEnd = ISO8601DateFormatter().date(from:"2026-12-20T05:00:00Z")!
        precondition(WidgetSchedule.refreshDate(nil, now: dayEnd.addingTimeInterval(-30)) == dayEnd)
        precondition(layout([[],[],[]]).sections.map(\.group) == [1])
        let past=[checked,open]
        let future=[Snapshot.Item("Meeting",false,"Sun","1 PM"),open,open]
        let days = [Snapshot.Item("Friday",false,"2027-01-01"), .init("Call",false,"Mon"),
                    .init("Lunch",false,"2026-12-21"), .init("Friday",false,"Fri"),open]
        let agenda = layout([past,[open],days],wide:true).sections
        precondition(agenda.map(\.day) == ["2026-12-19","2026-12-21","2026-12-25","2027-01-01",""])
        precondition(agenda[1].indices == [1,2])
        for wide in [false,true] {
            let limit = 11
            for count in 0...26 {
                let today = count == 0 ? [] : [checked]+Array(repeating:open,count:count-1)
                let result = layout([past,today,future],wide:wide)
                let visible = result.sections
                let shown = visible.filter { $0.group == 1 }.flatMap(\.indices)
                precondition(shown == Array(today.indices.prefix(limit)))
                var snapshot = Snapshot(date: "2026-12-19", groups: [past,today,future])
                for row in today.indices { snapshot.groups[1][row].actionID = UUID() }
                var all = [Int]()
                for page in 1...result.pageCount {
                    let current = RowLayout(snapshot, height: height-24, now: now, wide: wide)
                    precondition(current.page == page)
                    precondition(current.remainingToday == max(0, count - page * limit))
                    if page == result.pageCount { precondition(current.pageLabel == "Back to start") }
                    all += current.sections.filter { $0.group == 1 }.flatMap(\.indices)
                    if let link = current.pageURL { precondition(snapshot.turnPage(link)) }
                }
                precondition(all == Array(today.indices))
                precondition(snapshot.pageStarts?[wide ? "wide" : "large"] ?? 0 == 0)
                if visible.contains(where: { $0.group == 0 }) {
                    precondition(visible.filter { $0.group == 2 }.flatMap(\.indices).count == 3)
                }
                precondition(result.remainingToday == max(0, count - limit))
                precondition(result.step >= 23)
            }
        }
        let link = CaptureTarget(group: 2, day: "2026-12-22").url
        precondition(CaptureTarget(url: link)?.day == "2026-12-22")
        for invalid in ["2/2026-02-31","1/2026-12-22","3","2?day=tomorrow","2/extra"] {
            precondition(CaptureTarget(url: URL(string:"nafis-standup://capture/"+invalid)!) == nil)
        }
        precondition(layout([[],[.init("Earlier",false,"","8 AM"),.init("Work",false,"","2 hours")],[]]).next==nil)
        precondition(layout([[.init("Previous Saturday",false,"Sat","5 PM")],[],[]]).next==nil)
        precondition(RowLayout(.sample,height:320,now:now.addingTimeInterval(86400)).stale)
        let legacy = try JSONDecoder().decode(Appearance.self, from: Data(#"{"theme":"Midnight","localEvents":true}"#.utf8))
        precondition(legacy.layout == nil && legacy.theme == .midnight && legacy.localEvents)
        var one = Snapshot.sample
        one.appearance = Appearance(layout: .single)
        var grouped = Snapshot(date: one.date, groups: [past, [
            open,.init("Late",false,"","5 PM"),.init("Plan the workshop",false,"","12 PM"),.init("Read #habit",false,"","8 AM")
        ],future])
        grouped.appearance = Appearance(layout: .grouped)
        let bands = RowLayout(grouped,height:320,now:now,wide:true).sections.filter { $0.group == 1 }
        precondition(bands.map(\.title) == ["Morning","Afternoon","Evening","Flexible"])
        precondition(bands.flatMap(\.indices) == [3,2,1,0])
        var busyDay = grouped
        busyDay.groups[1] = (0..<30).map { index in
            Snapshot.Item("Task "+String(index), false, "", ["", "5 PM", "12 PM", "8 AM"][index % 4])
        }
        for index in busyDay.groups[1].indices { busyDay.groups[1][index].actionID = UUID() }
        var seen = [Int]()
        for page in 1...RowLayout(busyDay,height:320,now:now).pageCount {
            let current = RowLayout(busyDay,height:320,now:now)
            precondition(current.page == page)
            seen += current.sections.filter { $0.group == 1 }.flatMap(\.indices)
            precondition(busyDay.turnPage(current.pageURL!))
        }
        precondition(seen == [3,2,1,0].flatMap { Array(stride(from: $0, to: 30, by: 4)) })
        var legacyColumns = grouped
        legacyColumns.appearance = Appearance(layout: .double)
        let timeline = RowLayout(legacyColumns,height:320,now:now,wide:true).sections.filter { $0.group == 1 }
        precondition(timeline.map(\.title) == [nil,"Flexible"] && timeline[0].indices == [3,2,1])
        var paged = Snapshot(date: one.date,groups:[past,ten+ten,future])
        paged.appearance = Appearance(layout: .single)
        let forced = RowLayout(paged,height:320,now:now,wide:true)
        precondition(forced.pageCount == 2 && forced.sections[0].indices.count == 11)
        var midnight = Snapshot.sample
        midnight.appearance = Appearance(theme: .midnight)
        var daylight = Snapshot.sample
        daylight.appearance = Appearance(theme: .daylight)
        var nested = Snapshot.sample
        nested.appearance = Appearance(layout: .single)
        var step = Snapshot.Item("Check the milestones", true, "", "11:00-11:30")
        step.checkpointIndex = 0
        var another = Snapshot.Item("Send the revised dates")
        another.checkpointIndex = 1
        nested.groups[1].insert(contentsOf: [step, another], at: 2)
        nested.suggestionCount = 2
        for i in nested.groups[1].indices { nested.groups[1][i].actionID = UUID() }
        let familyLayout = RowLayout(nested, height: 320, now: now, wide: true)
        precondition(familyLayout.families[1][1]?.partial == true && familyLayout.showSuggestions)
        var hidden = nested
        hidden.appearance?.hideSuggestions = true
        precondition(!RowLayout(hidden, height: 320, now: now).showSuggestions)
        precondition(!RowLayout(nested, height: 320, now: now.addingTimeInterval(86400)).showSuggestions)
        var split = Snapshot(date: nested.date, groups: [[],ten + [open,step,another],[]])
        for i in split.groups[1].indices { split.groups[1][i].actionID = UUID() }
        let pageOne = RowLayout(split, height: 320, now: now)
        precondition(pageOne.remainingToday == 3 && pageOne.sections[0].indices == Array(0..<10))
        precondition(split.turnPage(pageOne.pageURL!))
        let pageTwo = RowLayout(split, height: 320, now: now)
        precondition(pageTwo.page == 2 && pageTwo.sections[0].indices == [10,11,12])
        let boundary = layout([past,Array(ten.prefix(9)) + [open,step,another],future])
        precondition(boundary.remainingToday == 3 && boundary.sections.count == 1)
        let columnBreak = layout([[],Array(ten.prefix(6)) + [open,step,another] + Array(ten.prefix(5)),[]],wide:true)
        precondition(columnBreak.sections.first?.indices == Array(0..<11))
        let editorList = #"{"date":"2026-12-19","revision":0,"deleted":[],"groups":[[["Example",false,"","","old"]],[["Plan the day",false,"","10 AM","today",[{"id":"notes","title":"Review notes","done":true},{"id":"dates","title":"Confirm dates","done":false}]],["Book a bike tune-up",false,"","","bike"]],[["Call",false,"Tue","","t1"],["Brunch",false,"Sun","","su"],["Review",true,"2026-12-22","","t2"],["No date",false,"","","any"]]]}"#
        var paired = try Snapshot.filtered(SharedList.read(Data(editorList.utf8)))
        paired.appearance = Appearance(layout: .single)
        paired.suggestionCount = 3
        for section in paired.groups.indices {
            for index in paired.groups[section].indices { paired.groups[section][index].actionID = UUID() }
        }
        precondition(paired.groups[1][0].scheduleURL == nil && paired.groups[1][1].scheduleURL == nil)
        precondition(paired.groups[1].last?.scheduleURL?.host == "schedule")
        var longList = try SharedList.read(Data(editorList.utf8))
        longList.groups[1][1].title = "Review the project timeline with the entire design team"
        longList.groups[1][1].time = "3:15 PM–5 PM"
        longList.groups[1].append(TaskRow(title: "Discuss the launch plan and final handoff", day: "", time: "11:30 AM–12:15 PM"))
        var compact = try Snapshot.filtered(longList, collapsed: ["today"])
        for index in compact.groups[1].indices { compact.groups[1][index].actionID = UUID() }
        let compactLayout = RowLayout(compact, height: 320, now: now)
        precondition(compact.groups[1].count == 3 && compactLayout.families[1][0]?.partial == true)
        precondition(compactLayout.wrapping.isSuperset(of: [[1,1],[1,2]]) && compactLayout.remainingToday == 0)
        let crowdedTitle = layout([[],Array(repeating: compact.groups[1][1], count: 12),[]])
        precondition(crowdedTitle.remainingToday == 0 && crowdedTitle.wrapping.isEmpty)
        let sample = Snapshot.sample
        let busy = Snapshot(date: "2026-09-23", groups: [
            sample.groups[0] + sample.groups[0],
            sample.groups[1] + [.init("Review the project timeline with the entire team", false, "", "10:30 AM–12 PM")],
            sample.groups[2] + sample.groups[2]
        ])
        let fullToday=sample.groups[1]+(1...20).map { Snapshot.Item("Task "+String($0)) }
        let pastClipped=Snapshot(date:sample.date,groups:[past,Array(fullToday.prefix(8)),future])
        let todayClipped=Snapshot(date:sample.date,groups:[past,fullToday,future])
        // Twelve tracks at a fractional height, with day boundaries after 4, 8 and 10 tracks.
        var weekdays = Snapshot(date: "2026-12-21", groups: [[], [
            .init("Send the project update", true, "", "12:30 PM"),
            .init("Review the design notes", false, "", "9 PM"),
            .init("Confirm the delivery window", true)
        ], [
            .init("Prepare the team demo", false, "Tue", "3:15 PM"),
            .init("Pick up groceries", false, "Tue", "6 PM"),
            .init("Book the train", false, "Tue", "8 PM"),
            .init("Review the project timeline", false, "Wed", "7 PM"),
            .init("Call the bike shop", false, "Thu", "2:30 PM")
        ]])
        weekdays.appearance = Appearance(layout: .single)
        weekdays.suggestionCount = 2
        let monday = ISO8601DateFormatter().date(from: "2026-12-21T19:00:00Z")!
        for (name,width,model) in [("breaks",344,schedule), ("weekdays",704,weekdays), ("collapsed",344,compact), ("paired",704,paired), ("checkpoints",704,nested), ("checkpoints-small",344,nested), ("single",704,one), ("grouped",704,grouped), ("midnight",704,midnight), ("daylight",704,daylight), ("wide",704,sample), ("large",344,sample),
                                   ("wide-busy",704,busy), ("large-busy",344,busy),
                                   ("wide-past",704,pastClipped), ("large-past",344,pastClipped),
                                   ("wide-today",704,todayClipped), ("large-today",344,todayClipped)] {
            let date = name == "weekdays" ? monday : now
            let layout = RowLayout(model, height: height - 24, now: date, wide: width > 440, width: CGFloat(width) - 36)
            let view = StandupView(snapshot:model,now:date)
                .frame(width:CGFloat(width),height:height)
                .background((model.appearance?.theme ?? .system).palette(.dark).background)
                .clipShape(RoundedRectangle(cornerRadius:22,style:.continuous))
                .environment(\.colorScheme,.dark)
            for scale in [1, 2] {
                let image = ImageRenderer(content: view)
                image.scale = CGFloat(scale)
                guard let cg = image.cgImage else { fatalError("Render failed") }
                checkDividers(cg, layout: layout, scale: scale, name: name)
                if name.hasPrefix("checkpoints") {
                    // The first two badges are the parent and its timed checkpoint.
                    let pixels = NSBitmapImageRep(cgImage: cg)
                    let first = layout.sections[0]
                    var top: CGFloat = 12 + RowLayout.header
                    precondition(first.indices.count >= 2)
                    for index in first.indices.prefix(2) {
                        let height = layout.step + (layout.wrapping.contains([first.group, index]) ? RowLayout.extraLine : 0)
                        let y = Int((top + height / 2) * CGFloat(scale))
                        top += height
                        let edge = pixels.colorAt(x: 20 * scale, y: y)!.usingColorSpace(.sRGB)!
                        let gutter = pixels.colorAt(x: 8 * scale, y: y)!.usingColorSpace(.sRGB)!
                        precondition(edge.greenComponent > gutter.greenComponent + 0.03,
                                     "\(name) at \(scale)x: time badge moved out of the first column at row \(index)")
                    }
                }
                if scale == 2 {
                    guard let bytes = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
                    else { fatalError("PNG encoding failed") }
                    try bytes.write(to: root.appendingPathComponent(name + ".png"))
                }
            }
        }
    }
}
