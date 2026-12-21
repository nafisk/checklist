import AppKit
import SwiftUI

// Render the actual widget content with fictional data, outside WidgetKit.
@main
enum Preview {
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
        let checked=Snapshot.Item("Done",true)
        let open=Snapshot.Item("Open")
        let ten=Array(repeating:open,count:10)
        let crowded=layout([[checked,open],[checked]+Array(ten.prefix(5)),[open,open,open,.init("Meeting",false,"Sun","11:30–12 PM")]])
        let blocks = crowded.columns.flatMap { $0 }
        precondition(blocks.map(\.group) == [1, 2, 2] && blocks.map(\.indices) == [Array(0..<6), [3], [0,1]])
        precondition(crowded.remainingToday == 0 && crowded.step >= 23)
        precondition(crowded.next==[2,3])
        precondition(crowded.nextDate==ISO8601DateFormatter().date(from:"2026-12-20T16:30:00Z"))
        precondition(layout([[],[],[]]).columns[0].map(\.group) == [1])
        let past=[checked,open]
        let future=[Snapshot.Item("Meeting",false,"Sun","1 PM"),open,open]
        let days = [Snapshot.Item("Friday",false,"2027-01-01"), .init("Call",false,"Mon"),
                    .init("Lunch",false,"2026-12-21"), .init("Friday",false,"Fri"),open]
        let agenda = layout([past,[open],days],wide:true).columns.flatMap { $0 }
        precondition(agenda.map(\.day) == ["2026-12-19","2026-12-21","2026-12-25","2027-01-01","","2026-12-18"])
        precondition(agenda[1].indices == [1,2])
        for wide in [false,true] {
            let limit = wide ? 22 : 11
            for count in 0...26 {
                let today = count == 0 ? [] : [checked]+Array(repeating:open,count:count-1)
                let result = layout([past,today,future],wide:wide)
                let visible = result.columns.flatMap { $0 }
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
                    if wide && count > 11 && page == 1 { precondition(current.spansToday) }
                    all += current.columns.flatMap { $0 }.filter { $0.group == 1 }.flatMap(\.indices)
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
        var two = Snapshot(date: one.date,groups:[past,[checked,open],future])
        two.appearance = Appearance(layout: .double)
        precondition(RowLayout(one,height:320,now:now,wide:true).columns.count == 1)
        precondition(RowLayout(two,height:320,now:now,wide:true).columns.count == 2)
        precondition(RowLayout(two,height:320,now:now,wide:false).columns.count == 1)
        var paged = Snapshot(date: one.date,groups:[past,ten+ten,future])
        paged.appearance = Appearance(layout: .single)
        let forced = RowLayout(paged,height:320,now:now,wide:true)
        precondition(forced.pageCount == 2 && forced.columns[0][0].indices.count == 11)
        var midnight = Snapshot.sample
        midnight.appearance = Appearance(theme: .midnight)
        var daylight = Snapshot.sample
        daylight.appearance = Appearance(theme: .daylight)
        var nested = Snapshot.sample
        nested.appearance = Appearance(layout: .single)
        var step = Snapshot.Item("Check the milestones", true)
        step.checkpointIndex = 0
        var another = Snapshot.Item("Send the revised dates")
        another.checkpointIndex = 1
        nested.groups[1].insert(contentsOf: [step, another], at: 2)
        let sample = Snapshot.sample
        let busy = Snapshot(date: "2026-09-23", groups: [
            sample.groups[0] + sample.groups[0],
            sample.groups[1] + [.init("Review the project timeline with the entire team", false, "", "10:30 AM–12 PM")],
            sample.groups[2] + sample.groups[2]
        ])
        let fullToday=sample.groups[1]+(1...20).map { Snapshot.Item("Task "+String($0)) }
        let pastClipped=Snapshot(date:sample.date,groups:[past,Array(fullToday.prefix(8)),future])
        let todayClipped=Snapshot(date:sample.date,groups:[past,fullToday,future])
        for (name,width,model) in [("checkpoints",704,nested), ("single",704,one), ("double",704,two), ("midnight",704,midnight), ("daylight",704,daylight), ("wide",704,sample), ("large",344,sample),
                                   ("wide-busy",704,busy), ("large-busy",344,busy),
                                   ("wide-past",704,pastClipped), ("large-past",344,pastClipped),
                                   ("wide-today",704,todayClipped), ("large-today",344,todayClipped)] {
            let view = StandupView(snapshot:model,now:now)
                .frame(width:CGFloat(width),height:height)
                .background((model.appearance?.theme ?? .system).palette(.dark).background)
                .clipShape(RoundedRectangle(cornerRadius:22,style:.continuous))
                .environment(\.colorScheme,.dark)
            let image = ImageRenderer(content:view)
            image.scale=2
            guard let cg=image.cgImage, let bytes=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])
                else {fatalError("Render failed")}
            try bytes.write(to:root.appendingPathComponent(name+".png"))
        }
    }
}
