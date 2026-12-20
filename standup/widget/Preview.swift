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
        func layout(_ groups:[[Snapshot.Item]]) -> RowLayout {
            RowLayout(Snapshot(date:"2026-12-19",groups:groups),height:height-24,now:now)
        }
        let checked=Snapshot.Item("Done",true)
        let open=Snapshot.Item("Open")
        let ten=Array(repeating:open,count:10)
        let crowded=layout([[checked,open],[checked]+Array(ten.prefix(5)),[open,open,open,.init("Meeting",false,"Sun","11:30–12 PM")]])
        precondition(crowded.rows == [[0,1],[0,1,2,3,4,5],[3]] && crowded.step>=23)
        precondition(crowded.progress=="Today · 1 of 6" && crowded.next==[2,3])
        precondition(crowded.nextDate==ISO8601DateFormatter().date(from:"2026-12-20T16:30:00Z"))
        precondition(layout([[],[checked,open],[]]).rows == [[],[0,1],[]])
        precondition(layout([[],[],[]]).rows == [[],[],[]])
        // Today includes completed tasks. Even a timed future task gives way to Yesterday.
        let past=[checked,open]
        let future=[Snapshot.Item("Meeting",false,"Sun","1 PM"),open,open]
        for (todayCount,hidden) in [(4,[0,0,0]),(5,[0,0,1]),(7,[0,0,3]),(8,[1,0,3]),(9,[2,0,3]),(10,[2,1,3])] {
            let today=[checked]+Array(ten.prefix(todayCount-1))
            let groups=[past,today,future]
            let result=layout(groups)
            precondition(groups.indices.map {groups[$0].count-result.rows[$0].count} == hidden)
            precondition(result.rows[1] == (todayCount<=9 ? Array(today.indices) : Array(1...9)))
            if todayCount==8 {precondition(result.rows[0]==[1])}
        }
        precondition(layout([[],[.init("Earlier",false,"","8 AM"),.init("Work",false,"","2 hours")],[]]).next==nil)
        precondition(layout([[.init("Previous Saturday",false,"Sat","5 PM")],[],[]]).next==nil)
        precondition(RowLayout(.sample,height:320,now:now.addingTimeInterval(86400)).stale)
        var midnight = Snapshot.sample
        midnight.appearance = Appearance(theme: .midnight)
        var daylight = Snapshot.sample
        daylight.appearance = Appearance(theme: .daylight)
        let sample = Snapshot.sample
        let busy = Snapshot(date: "2026-09-23", groups: [
            sample.groups[0] + sample.groups[0],
            sample.groups[1] + [.init("Review the project timeline with the entire team", false, "", "10:30 AM–12 PM")],
            sample.groups[2] + sample.groups[2]
        ])
        let fullToday=sample.groups[1]+sample.groups[2]
        let pastClipped=Snapshot(date:sample.date,groups:[past,Array(fullToday.prefix(8)),future])
        let todayClipped=Snapshot(date:sample.date,groups:[past,fullToday+[open],future])
        for (name,width,model) in [("midnight",704,midnight), ("daylight",704,daylight), ("wide",704,sample), ("large",344,sample),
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
