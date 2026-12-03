import Foundation

/// Stable, machine-facing metadata for one resource exported by `/v1/limits`.
///
/// Providers still produce `MetricLine` once. This metadata only names the subset that is useful to
/// programs and says how to select a scalar from an already-normalized line; presentation-only rows
/// simply have no descriptor and therefore cannot leak into the limits contract.
package struct LimitResourceDescriptor: Hashable, Sendable {
    package typealias Kind = LimitsSnapshot.Resource.Kind

    package enum Source: Hashable, Sendable {
        case progress
        case value(kind: MetricKind, label: String? = nil)
        /// A provider may report the same consumption as bounded progress or as an uncapped scalar.
        case progressOrValue(kind: MetricKind, label: String? = nil)
    }

    package let key: String
    package let kind: Kind
    package let unit: String
    package let source: Source
    package let estimated: Bool

    package init(key: String, kind: Kind, unit: String, source: Source, estimated: Bool = false) {
        self.key = key
        self.kind = kind
        self.unit = unit
        self.source = source
        self.estimated = estimated
    }
}
