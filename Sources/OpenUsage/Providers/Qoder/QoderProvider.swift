import Foundation

@MainActor
final class QoderProvider: ProviderRuntime {
    let provider = Provider(
        id: "qoder",
        displayName: "Qoder",
        icon: .providerMark("qoder")
    )

    let usageClient: QoderUsageClient
    let now: @Sendable () -> Date

    init(
        usageClient: QoderUsageClient = QoderUsageClient(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.usageClient = usageClient
        self.now = now
    }

    var widgetDescriptors: [WidgetDescriptor] {
        [
            .boundedCount(
                id: "qoder.credits",
                provider: provider,
                title: "Plan Credits",
                metricLabel: "Plan Credits",
                limit: 300,
                suffix: "credits",
                periodDurationMs: QoderUsageMapper.monthlyPeriodMs
            )
            .exportingLimit("planCredits", unit: "credits"),
            .boundedCount(
                id: "qoder.packCredits",
                provider: provider,
                title: "Pack Credits",
                metricLabel: "Pack Credits",
                limit: 100,
                suffix: "credits"
            )
            .exportingLimit("packCredits", unit: "credits")
        ]
    }

    func hasLocalCredentials() async -> Bool {
        // Same sources `refresh()` needs: the CLI binary plus its stored login.
        await loadOffMainActor {
            QoderUsageClient.resolveBinary() != nil && QoderUsageClient.hasStoredLogin()
        }
    }

    func refresh() async -> ProviderSnapshot {
        do {
            let data = try await usageClient.fetchUsage()
            let mapped = try QoderUsageMapper.map(data)
            return ProviderSnapshot.make(provider: provider, plan: mapped.plan, lines: mapped.lines, refreshedAt: now())
        } catch {
            return ProviderSnapshot.error(provider: provider, error: error)
        }
    }
}
