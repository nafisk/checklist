import WidgetKit
import Darwin
import SwiftUI

private struct Entry: TimelineEntry {
    let date = Date()
    let value: Snapshot?
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(value:.sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in:context) : entry())
    }
    private func entry() -> Entry {
        guard let home=getpwuid(getuid())?.pointee.pw_dir else {return Entry(value:nil)}
        let url = URL(fileURLWithPath:String(cString:home),isDirectory:true)
            .appendingPathComponent(Snapshot.supportPath).appendingPathComponent("widget.json")
        let value = try? JSONDecoder().decode(Snapshot.self, from:Data(contentsOf:url))
        return Entry(value:value)
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let current=entry()
        let now=current.date
        let midnight=RowLayout.eastern.dateInterval(of:.day,for:now)!.end
        var refresh=min(midnight,now.addingTimeInterval(1800))
        if let model=current.value,model.groups.count==3,
           let next=RowLayout(model,height:320,now:now).nextDate {
            refresh=min(refresh,next.addingTimeInterval(60))
        }
        completion(Timeline(entries:[current],policy:.after(refresh)))
    }
}

private struct ViewForSize: View {
    @Environment(\.colorScheme) private var scheme
    let entry: Entry
    var body: some View {
        StandupView(snapshot:entry.value,now:entry.date)
            .containerBackground((entry.value?.appearance?.theme ?? .system).palette(scheme).background,for:.widget)
    }
}

@main
struct OrganizerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:Snapshot.kind,provider:Provider()) { entry in
            ViewForSize(entry:entry)
        }
        .configurationDisplayName("Checklist")
        .description("Check off today’s tasks and see what’s coming up.")
        .contentMarginsDisabled()
        .supportedFamilies([.systemLarge,.systemExtraLarge])
    }
}
