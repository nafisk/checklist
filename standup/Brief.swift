import Foundation

// The editor needs IDs for saves. Only display fields may leave it in a brief.
enum Brief {
    static func displayData(from saved: Data) throws -> Data {
        try project(saved, appearance: nil)
    }

    static func calendarDisplay(_ saved: Data, appearance: Appearance) throws -> Data {
        try project(saved, appearance: appearance)
    }

    private static func project(_ saved: Data, appearance: Appearance?) throws -> Data {
        let list = try SharedList.read(saved)
        // A device-time label or a cancellation isn't a sortable Eastern clock.
        // Only HTML needs these display hints. Keep the task JSON contract intact.
        var easternMinutes = [String: Int]()
        var calendarRows = [String]()
        let groups: [[[Any]]] = list.groups.enumerated().map { section, group in
            group.enumerated().map { index, row -> [Any] in
                var time = row.time
                if let appearance, let event = list.events?[row.id] {
                    calendarRows.append("\(section)/\(index)")
                    let day = SharedList.resolvedDay(row.day, group: section, base: list.date)
                    time = event.label(for: row.time, day: day, local: appearance.localEvents)
                    if let minute = TaskClock.minutes(row.time)?.first, TaskClock.minutes(time)?.first != minute {
                        easternMinutes["\(section)/\(index)"] = minute
                    }
                }
                var fields: [Any] = [row.title, row.done, row.day, time]
                if row.isBreak { fields += [[], "break"] }
                else if !row.checkpoints.isEmpty {
                    fields.append(row.checkpoints.enumerated().map { child, step -> [String: Any] in
                        var item: [String: Any] = ["title": step.title, "done": step.done]
                        let raw = step.time ?? ""
                        if let appearance, let event = list.events?[step.id] {
                            calendarRows.append("\(section)/\(index)/\(child)")
                            let day = SharedList.resolvedDay(row.day, group: section, base: list.date)
                            item["time"] = event.label(for: raw, day: day, local: appearance.localEvents)
                        } else if !raw.isEmpty { item["time"] = raw }
                        return item
                    })
                }
                return fields
            }
        }
        return try encode(date: list.date, groups: groups, easternMinutes: easternMinutes, calendarRows: calendarRows)
    }

    static func displayData(fromInput input: Data) throws -> Data {
        guard input.count < SharedList.byteLimit,
              let object = try JSONSerialization.jsonObject(with: input) as? [String: Any],
              let date = object["date"] as? String,
              let groups = object["groups"] as? [[[Any]]] else { throw InvalidState() }
        return try encode(date: date, groups: groups)
    }

    private static func encode(date: String, groups: [[[Any]]], easternMinutes: [String: Int] = [:], calendarRows: [String] = []) throws -> Data {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let parsed = formatter.date(from: date), formatter.string(from: parsed) == date,
              groups.count == 3 else { throw InvalidState() }

        for row in groups.joined() {
            guard (4...6).contains(row.count), let title = row[0] as? String, !title.isEmpty,
                  let done = row[1] as? NSNumber, CFGetTypeID(done) == CFBooleanGetTypeID(),
                  row[2] is String, row[3] is String else { throw InvalidState() }
            if row.count == 6 {
                guard row[5] as? String == "break", !done.boolValue, (row[4] as? [Any])?.isEmpty == true,
                      let time = row[3] as? String, TaskClock.validRange(time) else { throw InvalidState() }
            } else if row.count == 5 {
                guard let steps = row[4] as? [[String: Any]] else { throw InvalidState() }
                for step in steps {
                    guard step.count == 2 || (step.count == 3 && step["time"] is String), let text = step["title"] as? String, !text.isEmpty,
                          let value = step["done"] as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID()
                    else { throw InvalidState() }
                }
            }
        }
        var display: [String: Any] = ["date": date, "groups": groups]
        if !calendarRows.isEmpty { display["calendarRows"] = calendarRows }
        if !easternMinutes.isEmpty { display["easternMinutes"] = easternMinutes }
        return try JSONSerialization.data(withJSONObject: display, options: [.sortedKeys])
    }

    static func html(with json: Data, appearance: Appearance = Appearance(), bundle: Bundle = .main) throws -> String {
        guard let url = bundle.url(forResource: "standup", withExtension: "html") else { throw InvalidState() }
        let template = try String(contentsOf: url, encoding: .utf8)
            .replacingOccurrences(of: #"data-mode="System""#, with: "data-mode=\""+appearance.theme.rawValue+"\"", options: .literal, range: nil)
            .replacingOccurrences(of: #"data-layout="auto""#, with: "data-layout=\""+appearance.displayLayout.rawValue+"\"")
            .replacingOccurrences(of: #"data-hide-suggestions="false""#, with: "data-hide-suggestions=\""+String(appearance.hideSuggestions == true)+"\"")
            .replacingOccurrences(of: #"data-local-events="false""#, with: "data-local-events=\""+String(appearance.localEvents)+"\"")
        let placeholder = #"{"date":null,"groups":[[],[],[]]}"#
        guard template.contains(placeholder) else { throw InvalidState() }
        // A title containing </script> must remain text inside the JSON block.
        let safe = String(decoding: json, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        return template.replacingOccurrences(of: placeholder, with: safe)
    }
}
