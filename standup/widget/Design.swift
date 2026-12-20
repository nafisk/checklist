import SwiftUI
import WidgetKit

private struct Labels {
    let weekday:String, date:String, headings:[String], dates:[String]
    let base:Date
    static func label(_ date:Date, _ format:String) -> String {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(secondsFromGMT:0);f.dateFormat=format
        return f.string(from:date)
    }
    static func parse(_ value:String) -> Date? {
        ISO8601DateFormatter().date(from:value+"T12:00:00Z")
    }
    init(_ model:Snapshot, wide: Bool) {
        let d=Self.parse(model.date) ?? Date()
        base=d
        let sat=Self.label(d,"EEE")=="Sat"
        var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(secondsFromGMT:0)!
        let days=sat ? 7 : 7-cal.component(.weekday,from:d)
        func delta(_ i:Int)->Date {d.addingTimeInterval(Double(i)*86400)}
        func short(_ i:Int)->String{Self.label(delta(i),"MMM d")}
        let earlier=model.groups[0].contains{(Self.parse($0.day) ?? d)<delta(-1)}
        let later=model.groups[2].contains{(Self.parse($0.day) ?? d)>delta(days)}
        weekday=Self.label(d,"EEEE");date=Self.label(d,wide ? "MMMM d":"MMM d")
        let sameMonth = cal.isDate(delta(1), equalTo:delta(days), toGranularity:.month)
        let end = !wide && sameMonth ? Self.label(delta(days),"d") : short(days)
        let range = days == 1 ? short(1) : short(1) + (wide ? " – " : "–") + end
        headings=[earlier ? "Earlier":"Yesterday","Today",later ? "Upcoming":(sat ? "Next week":"Rest of the week")]
        dates=[earlier ? "":short(-1),short(0),later ? "":range]
    }
    func day(_ raw:String)->String{
        guard let d=Self.parse(raw) else {return raw}
        return Self.label(d,abs(d.timeIntervalSince(base))<=604800 ? "EEE":"MMM d")
    }
}

// Keep the display order fixed. Allocate rows to Today, then past, then upcoming.
struct RowLayout {
    static let header: CGFloat = 34
    static let section: CGFloat = 25
    let rows: [[Int]]
    let step: CGFloat
    let next: [Int]?
    let nextDate: Date?
    let stale: Bool
    let progress: String

    static var eastern: Calendar {
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=TimeZone(identifier:"America/New_York")!
        return cal
    }

    private static func appointment(_ item: Snapshot.Item, group:Int, base:Date) -> Date? {
        guard !item.done, !item.time.isEmpty else {return nil}
        guard item.event?.differs(from: item.time, day: item.day) != true,
              item.event?.cancelled != true, let minutes = TaskClock.minutes(item.time)?.first else {return nil}
        let hour = minutes / 60, minute = minutes % 60
        let cal=eastern
        var day=base
        if let parsed=Labels.parse(item.day) {day=parsed}
        else if let index=["sun","mon","tue","wed","thu","fri","sat"].firstIndex(of:item.day.prefix(3).lowercased()) {
            var delta=(index+1-cal.component(.weekday,from:base)+7)%7
            if group==2 && delta==0 {delta=7}
            if group==0 {delta-=7}
            guard let d=cal.date(byAdding:.day,value:delta,to:base) else {return nil}
            day=d
        } else if group != 1 || !item.day.isEmpty {return nil}
        return cal.date(bySettingHour:hour,minute:minute,second:0,of:day)
    }

    init(_ model:Snapshot, height:CGFloat, now:Date) {
        let room=height-Self.header-1-Self.section*3
        let capacity=max(1,Int(room/23))
        let base=Labels.parse(model.date) ?? now
        stale = !Self.eastern.isDate(base,inSameDayAs:now)
        let today=model.groups[1]
        progress=stale ? "Review day" : "Today · \(today.filter(\.done).count) of \(today.count)"
        var remaining=capacity
        var selected=[[Int]](repeating:[],count:3)
        var upcoming:(section:Int,index:Int,time:Date)?
        for section in [1,0,2] {
            let group=model.groups[section]
            var candidates:[(index:Int,done:Bool,time:Date?)]=[]
            for (index,item) in group.enumerated() {
                let time=Self.appointment(item,group:section,base:base).flatMap{$0 >= now ? $0:nil}
                if let time, time < (upcoming?.time ?? .distantFuture) {
                    upcoming=(section,index,time)
                }
                candidates.append((index,item.done,time))
            }
            // Only prioritize open tasks and appointments within a partially visible section.
            if remaining>0 && candidates.count>remaining {
                candidates.sort { a,b in
                    if a.done != b.done {return !a.done}
                    return (a.time ?? .distantFuture) < (b.time ?? .distantFuture)
                }
            }
            selected[section]=candidates.prefix(remaining).map(\.index)
            remaining-=selected[section].count
        }
        next=upcoming.map{[$0.section,$0.index]}
        nextDate=upcoming?.time
        rows=selected
        step=min(30,room/CGFloat(max(1,capacity-remaining)))
    }
}

struct StandupView: View {
    let snapshot:Snapshot?
    var now=Date()
    @Environment(\.colorScheme) var scheme
    private var palette: Palette { (snapshot?.appearance?.theme ?? .system).palette(scheme) }
    private var accent: Color { palette.accent }
    var body: some View {
        if let model=snapshot,model.groups.count==3 {
            GeometryReader { bounds in
                let wide=bounds.size.width>440
                let labels=Labels(model, wide:wide)
                let layout = RowLayout(model,height:bounds.size.height,now:now)
                VStack(alignment:.leading,spacing:0) {
                    HStack(spacing:0){
                        Text(labels.weekday+", ").fontWeight(.semibold)
                        Text(labels.date).foregroundStyle(accent)
                        Spacer(minLength:4)
                        Text(layout.progress).font(.system(size:wide ? Palette.detail:12,weight:.medium))
                            .foregroundStyle(accent).padding(.horizontal,7).padding(.vertical,3)
                            .background(accent.opacity(0.10),in:Capsule()).overlay(Capsule().stroke(accent.opacity(0.24)))
                    }.font(.system(size:wide ? 23:18)).lineLimit(1).minimumScaleFactor(0.75).frame(height:RowLayout.header)
                    Divider().frame(height:1)
                    ForEach(0..<3,id:\.self){i in
                        let hidden = model.groups[i].count - layout.rows[i].count
                        HStack(spacing:wide ? 5:4){
                            if i==1 {Circle().fill(accent).frame(width:5,height:5)}
                            Text(layout.stale ? ["Earlier","Saved day","Later"][i] : (!wide && hidden>0 && labels.headings[i]=="Rest of the week" ? "This week":labels.headings[i])).fontWeight(.semibold).foregroundStyle(i == 1 ? Color.primary : .secondary)
                            let plus=Image(systemName:"plus.circle").foregroundStyle(.secondary)
                                .frame(width:20,height:22).contentShape(Rectangle())
                            #if ORGANIZER_WIDGET
                            Link(destination:URL(string:"nafis-standup://capture/\(i)")!) {plus}
                                .accessibilityLabel("Add task to "+labels.headings[i])
                            #else
                            plus
                            #endif
                            if hidden > 0 {
                                Text("+\(hidden) more").foregroundStyle(accent).fontWeight(.medium).fixedSize()
                            } else if model.groups[i].isEmpty {
                                Text("No items").foregroundStyle(.secondary)
                            }
                            Rectangle().fill(.secondary.opacity(0.22)).frame(height:0.5)
                            Text(labels.dates[i]).foregroundStyle(.secondary).fixedSize()
                        }.font(.system(size:wide ? 14:12)).lineLimit(1).minimumScaleFactor(0.9).frame(height:RowLayout.section)
                        ForEach(layout.rows[i],id:\.self){j in
                            task(model.groups[i][j],labels:labels,wide:wide,isNext:layout.next == [i,j]).frame(height:layout.step)
                        }
                    }
                }.privacySensitive()
            }
            .padding(.horizontal,18)
            .padding(.vertical,12)
            .foregroundStyle(palette.ink)
            .environment(\.colorScheme,palette.scheme)
        } else { Text("Open Checklist to refresh.").font(.subheadline).foregroundStyle(.secondary).padding() }
    }
    private func task(_ item:Snapshot.Item,labels:Labels,wide:Bool,isNext:Bool)->some View {
        HStack(spacing:wide ? 7:4){
            VStack(spacing:2){ForEach(0..<3,id:\.self){_ in HStack(spacing:2){Circle().frame(width:2,height:2);Circle().frame(width:2,height:2)}}}.foregroundStyle(.secondary.opacity(0.55))
            let check=Image(systemName:item.done ? "checkmark.square.fill":"square")
                .foregroundStyle(item.done ? accent:.secondary).font(.system(size:wide ? Palette.body:15))
                .frame(width:21,height:22).contentShape(Rectangle())
            #if ORGANIZER_WIDGET
            if let destination=item.completionURL {
                Link(destination:destination) {check}
                    .buttonStyle(.plain)
                    .accessibilityLabel((item.done ? "Mark incomplete: " : "Complete: ")+item.title)
            } else {check}
            #else
            check
            #endif
            if !item.day.isEmpty{Text(labels.day(item.day)).font(.system(size:wide ? Palette.detail:12,weight:.medium)).foregroundStyle(.secondary).fixedSize()}
            Text(verbatim:item.title).font(.system(size:wide ? Palette.body:15)).foregroundStyle(item.done ? accent:.primary).lineLimit(1)
            Spacer(minLength:1)
            if !item.time.isEmpty || item.event != nil {
                let time=item.event?.label(for:item.time,day:item.day,local:snapshot?.appearance?.localEvents == true) ?? TaskClock.label(item.time)
                let chip=Text(verbatim:(isNext ? "Next · " : "")+(time.isEmpty ? "Calendar" : time)+(item.event == nil ? "" : " ↗"))
                    .font(.system(size:wide ? Palette.detail:12,weight:isNext ? .semibold:.regular))
                    .foregroundStyle(isNext ? accent:.secondary).fixedSize()
                    .padding(.horizontal,5).padding(.vertical,1)
                    .background((isNext ? accent:Color.secondary).opacity(isNext ? 0.15:0.09),in:RoundedRectangle(cornerRadius:5))
                if let url=item.event?.destination {
                    Link(destination:url){chip}.buttonStyle(.plain)
                } else {chip}
            }
        }
    }
}
