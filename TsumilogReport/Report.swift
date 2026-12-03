import SwiftUI
import DeviceActivity
import ManagedSettings

@main struct TsumilogReport: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        UsageScene(context: .init("tsumilog.day"), week: false)
        UsageScene(context: .init("tsumilog.week"), week: true)
        HomeScene(context: .init("tsumilog.home"), week: false)
        HomeScene(context: .init("tsumilog.homeweek"), week: true)
    }
}
struct UsageScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context
    let week: Bool
    let content: (UsageSummary) -> UsageDashboard
    init(context: DeviceActivityReport.Context, week: Bool) {
        self.context = context; self.week = week
        self.content = { UsageDashboard(summary: $0, week: week) }
    }
    func makeConfiguration(representing results: DeviceActivityResults<DeviceActivityData>) async -> UsageSummary {
        var totals: [UsageTotal] = []
        var buckets: [UsageBucket] = []
        var applications: [Application: Double] = [:]
        var updated: Date?
        for await data in results {
            updated = max(updated ?? .distantPast, data.lastUpdatedDate)
            for await segment in data.activitySegments {
                totals.append(.init(date: segment.dateInterval.start, seconds: segment.totalActivityDuration))
                for await category in segment.categories {
                    buckets.append(.init(date: segment.dateInterval.start, category: category.category.localizedDisplayName ?? "その他", seconds: category.totalActivityDuration))
                    if week || Calendar.current.isDateInToday(segment.dateInterval.start) {
                        for await app in category.applications {
                            applications[app.application, default: 0] += app.totalActivityDuration
                        }
                    }
                }
            }
        }
        // Usage data remains entirely in the report extension. Never export it to an App Group.
        return .init(totals: totals, buckets: buckets, apps: applications.map { .init(application: $0.key, seconds: $0.value) }, updated: updated)
    }
}

/// ホームに出す今日のまとめ(持ち上げた回数・通知の数も数える)
struct HomeScene: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context
    let week: Bool
    let content: (UsageSummary) -> HomeUsageCard
    init(context: DeviceActivityReport.Context, week: Bool) {
        self.context = context; self.week = week
        self.content = { HomeUsageCard(summary: $0, week: week) }
    }
    func makeConfiguration(representing results: DeviceActivityResults<DeviceActivityData>) async -> UsageSummary {
        var totals: [UsageTotal] = []
        var buckets: [UsageBucket] = []
        var applications: [Application: Double] = [:]
        var weekApplications: [Application: Double] = [:]
        let thisWeek = Calendar.current.dateInterval(of: .weekOfYear, for: Date())!
        var pickups = 0, notifications = 0
        var updated: Date?
        for await data in results {
            updated = max(updated ?? .distantPast, data.lastUpdatedDate)
            for await segment in data.activitySegments {
                totals.append(.init(date: segment.dateInterval.start, seconds: segment.totalActivityDuration))
                if Calendar.current.isDateInToday(segment.dateInterval.start) { pickups += segment.totalPickupsWithoutApplicationActivity }
                for await category in segment.categories {
                    buckets.append(.init(date: segment.dateInterval.start, category: category.category.localizedDisplayName ?? "その他", seconds: category.totalActivityDuration))
                    let isToday = Calendar.current.isDateInToday(segment.dateInterval.start)
                    let inWeek = thisWeek.contains(segment.dateInterval.start)
                    for await app in category.applications {
                        if inWeek { weekApplications[app.application, default: 0] += app.totalActivityDuration }
                        guard isToday else { continue }
                        applications[app.application, default: 0] += app.totalActivityDuration
                        pickups += app.numberOfPickups
                        notifications += app.numberOfNotifications
                    }
                }
            }
        }
        return .init(totals: totals, buckets: buckets, apps: applications.map { .init(application: $0.key, seconds: $0.value) }, updated: updated, weekApps: weekApplications.map { .init(application: $0.key, seconds: $0.value) }, pickups: pickups, notifications: notifications)
    }
}
