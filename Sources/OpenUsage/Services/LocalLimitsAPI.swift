import Foundation

/// Machine-facing limits serializer shared by the one-shot CLI and local HTTP API.
/// Provider refresh/mapping remains the single source of truth; this edge only selects scalar resources
/// explicitly declared on `WidgetDescriptor` and gives them stable public names.
enum LocalLimitsAPI {
    static func encode(providerIDs: [String], state: LocalUsageAPI.State) throws -> Data {
        var providers: [String: LimitsSnapshot.Provider] = [:]
        for providerID in providerIDs {
            guard let snapshot = state.snapshots[providerID] else { continue }
            let descriptors = state.limitDescriptors[providerID] ?? []
            providers[providerID] = LimitsSnapshot.Provider(
                snapshot: snapshot,
                descriptors: descriptors,
                generatedAt: state.generatedAt
            )
        }
        let errors = providerIDs.compactMap { providerID in
            state.errors[providerID].map { LimitsSnapshot.ProviderError(providerID: providerID, message: $0) }
        }
        return try LimitsSnapshot(
            generatedAt: state.generatedAt, providers: providers,
            errors: errors, layout: state.layout
        ).encode()
    }
}

private extension LimitsSnapshot.Provider {
    init(snapshot: ProviderSnapshot, descriptors: [WidgetDescriptor], generatedAt: Date) {
        let expiry = snapshot.refreshedAt.addingTimeInterval(RefreshSetting.interval)
        var resources: [String: LimitsSnapshot.Resource] = [:]
        for descriptor in descriptors {
            guard let line = snapshot.line(label: descriptor.metricLabel) else { continue }
            for resource in descriptor.limitResources {
                if let value = LimitsSnapshot.Resource(resource: resource, line: line) {
                    resources[resource.key] = value
                }
            }
        }
        self.init(
            displayName: snapshot.displayName, plan: snapshot.plan, fetchedAt: snapshot.refreshedAt,
            expiresAt: expiry, stale: generatedAt >= expiry, resources: resources
        )
    }
}

private extension LimitsSnapshot.Resource {
    init?(resource: LimitResourceDescriptor, line: MetricLine) {
        self.init(kind: resource.kind, unit: Self.progressUnit(line) ?? resource.unit)

        switch (resource.source, line) {
        case (.progress, .progress(_, let rawUsed, let rawLimit, _, let reset, let periodMs, _)):
            applyProgress(
                used: rawUsed, limit: rawLimit, reset: reset, periodMs: periodMs,
                resource: resource
            )

        case (.progressOrValue(_, _),
              .progress(_, let rawUsed, let rawLimit, _, let reset, let periodMs, _)):
            applyProgress(
                used: rawUsed, limit: rawLimit, reset: reset, periodMs: periodMs,
                resource: resource
            )

        case (.value(let expectedKind, let expectedLabel),
              .values(_, let values, _, let expiries, _, _)),
             (.progressOrValue(let expectedKind, let expectedLabel),
              .values(_, let values, _, let expiries, _, _)):
            guard let metric = values.first(where: { value in
                value.kind == expectedKind && (expectedLabel == nil || value.label == expectedLabel)
            }) else { return nil }
            if resource.kind == .balance {
                available = metric.number
            } else {
                used = metric.number
            }
            expiresAt = expiries.isEmpty ? nil : expiries.sorted()
            estimated = resource.estimated || metric.estimated ? true : nil

        default:
            return nil
        }
    }

    /// A descriptor names the stable resource and supplies a fallback unit for value rows. Progress
    /// rows carry their actual runtime unit, which can vary by plan (for example Cursor Total Usage
    /// is percent on individual plans and requests on request-based Enterprise plans).
    private static func progressUnit(_ line: MetricLine) -> String? {
        guard case .progress(_, _, _, let format, _, _, _) = line else { return nil }
        switch format {
        case .percent:
            return "percent"
        case .dollars:
            return "usd"
        case .count(let suffix):
            return suffix.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        }
    }

    private mutating func applyProgress(
        used rawUsed: Double,
        limit rawLimit: Double,
        reset: Date?,
        periodMs: Int?,
        resource: LimitResourceDescriptor
    ) {
        let boundedLimit = max(0, rawLimit)
        let boundedUsed = max(0, rawUsed)
        used = resource.kind == .consumption ? boundedUsed : nil
        available = resource.kind == .balance ? boundedUsed : nil
        limit = boundedLimit
        remaining = max(0, boundedLimit - boundedUsed)
        utilization = boundedLimit > 0 ? boundedUsed / boundedLimit : nil
        resetsAt = reset
        windowSeconds = periodMs.map { Double($0) / 1_000 }
        estimated = resource.estimated ? true : nil
    }
}
