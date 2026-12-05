import Foundation
import Testing
@testable import OpenUsage

struct QoderUsageMapperTests {
    @Test func mapsCreditQuotaAndPlan() throws {
        // Shape captured from a live `daemon.get_usage_info` response.
        let json = """
        {
          "usage": {
            "userId": "01a2356d-148e-78a3-8f20-ae1ffd03c9a9",
            "userType": "personal_professional_trial",
            "totalUsagePercentage": 10,
            "isHighestTier": false,
            "expiresAt": 1797407533818,
            "isQuotaExceeded": false,
            "usageType": "credits",
            "userQuota": { "total": 300, "used": 30, "remaining": 270, "percentage": 10, "unit": "credits" }
          }
        }
        """
        let mapped = try QoderUsageMapper.map(Data(json.utf8))
        #expect(mapped.plan == "Personal Professional Trial")
        #expect(mapped.lines.count == 1)
        let line = try #require(mapped.lines.first)
        #expect(line.label == "Plan Credits")
        guard case .progress(_, let used, let limit, let format, let resetsAt, let periodDurationMs, _) = line else {
            Issue.record("expected a progress line, got \(line)")
            return
        }
        #expect(used == 30)
        #expect(limit == 300)
        #expect(format == .count(suffix: "credits"))
        #expect(periodDurationMs == QoderUsageMapper.monthlyPeriodMs)
        #expect(resetsAt == Date(timeIntervalSince1970: 1_797_407_533.818))
    }

    @Test func missingExpiryLeavesResetUnset() throws {
        let json = """
        {"usage":{"userType":"personal_professional","userQuota":{"total":300,"used":1,"unit":"credits"}}}
        """
        let mapped = try QoderUsageMapper.map(Data(json.utf8))
        let line = try #require(mapped.lines.first)
        guard case .progress(_, _, _, _, let resetsAt, _, _) = line else {
            Issue.record("expected a progress line")
            return
        }
        #expect(resetsAt == nil)
    }

    @Test func mapsPlanAndPackAsIndependentMeters() throws {
        // Shape captured from a live `daemon.get_usage_info` response after claiming a daily pack.
        let json = """
        {
          "usage": {
            "userType": "personal_professional_trial",
            "expiresAt": 1797407533818,
            "userQuota": { "total": 300, "used": 280, "remaining": 20, "percentage": 93, "unit": "credits" },
            "addOnQuota": { "total": 100, "used": 0, "remaining": 100, "percentage": 0, "unit": "credits",
                            "detailUrl": "https://qoder.com/account/usage" }
          }
        }
        """
        let mapped = try QoderUsageMapper.map(Data(json.utf8))
        #expect(mapped.lines.count == 2)

        guard case .progress(_, let planUsed, let planLimit, _, let planResetsAt, let planPeriod, _) = mapped.lines[0] else {
            Issue.record("expected a plan progress line")
            return
        }
        #expect(planUsed == 280)
        #expect(planLimit == 300)
        #expect(planResetsAt == Date(timeIntervalSince1970: 1_797_407_533.818))
        #expect(planPeriod == QoderUsageMapper.monthlyPeriodMs)

        guard case .progress(let label, let packUsed, let packLimit, let format, let packResetsAt, let packPeriod, _) = mapped.lines[1] else {
            Issue.record("expected a pack progress line")
            return
        }
        #expect(label == "Pack Credits")
        #expect(packUsed == 0)
        #expect(packLimit == 100)
        #expect(format == .count(suffix: "credits"))
        // The payload aggregates packs and carries no expiry for them.
        #expect(packResetsAt == nil)
        #expect(packPeriod == nil)
    }

    @Test func packMeterSurvivesADrainedPlanBucket() throws {
        let json = """
        {"usage":{"userType":"personal_professional","userQuota":{"total":0,"used":0,"unit":"credits"},
                  "addOnQuota":{"total":100,"used":40,"unit":"credits"}}}
        """
        let mapped = try QoderUsageMapper.map(Data(json.utf8))
        #expect(mapped.lines.count == 1)
        guard case .progress(let label, let used, let limit, _, _, _, _) = mapped.lines[0] else {
            Issue.record("expected a pack progress line")
            return
        }
        #expect(label == "Pack Credits")
        #expect(used == 40)
        #expect(limit == 100)
    }

    @Test func missingQuotaThrows() {
        let json = #"{"usage":{"userType":"personal_professional"}}"#
        #expect(throws: QoderError.self) {
            _ = try QoderUsageMapper.map(Data(json.utf8))
        }
    }

    @Test func zeroLimitThrows() {
        let json = #"{"usage":{"userQuota":{"total":0,"used":0,"unit":"credits"}}}"#
        #expect(throws: QoderError.self) {
            _ = try QoderUsageMapper.map(Data(json.utf8))
        }
    }

    @Test func prettifyPlanHandlesSeparatorsAndEmpty() {
        #expect(QoderUsageMapper.prettifyPlan("personal_professional_trial") == "Personal Professional Trial")
        #expect(QoderUsageMapper.prettifyPlan("enterprise") == "Enterprise")
        #expect(QoderUsageMapper.prettifyPlan(nil) == nil)
        #expect(QoderUsageMapper.prettifyPlan("") == nil)
    }
}
