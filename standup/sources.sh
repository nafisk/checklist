# Relative to standup/. Source names contain no whitespace.
shared="widget/Snapshot.swift ../apple/Palette.swift ../apple/Appearance.swift ../apple/SharedList.swift"
widget_sources="$shared widget/Design.swift"
core_sources="$shared ChecklistStore.swift History.swift DayHistory.swift Proposals.swift Suggestions.swift Repository.swift Brief.swift"
app_sources="$core_sources StorageUI.swift ReviewUI.swift InlineReview.swift CLI.swift WidgetSync.swift main.swift"
