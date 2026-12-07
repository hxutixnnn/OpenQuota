import Foundation

/// Builds metric lines from the Nebius console billing gateway payloads. The gateway answers in
/// proto3 JSON: default-valued fields are omitted, decimals are strings, and success is HTTP 201.
/// A missing or malformed shape returns `nil` so the provider fails loudly instead of showing a
/// wrong zero.
enum NebiusUsageMapper {
    /// The console bootstrap carries `"csrfToken":"<128 hex>"` in its embedded JSON and renders the
    /// active organization's tenant id on the payments page. Nebius's own pseudo-tenants from the
    /// config block (`aitenant-e00nebius`, `aitenant-e00tokenfactory`) are excluded — they appear on
    /// every page for every user and are never the billing tenant.

    /// Best-effort extraction of the billing tenant id embedded in the console's signed session
    /// cookies. They are express-session shaped (`s:<payload>.<signature>`, URL-encoded) with the
    /// payload base64-encoded protobuf — whose binary fields carry identity ids as plain ASCII —
    /// so a format-agnostic scan of the decoded bytes finds the tenant without knowing the schema.
    /// The console never ships the tenant in any server-rendered page or tenantless API response,
    /// so this scan is what makes the browser path zero-paste.
    static func embeddedTenantId(inCookieValues values: [String]) -> String? {
        for value in values {
            for text in scanCandidates(for: value) {
                if let found = firstRealTenant(in: text) { return found }
            }
        }
        return nil
    }

    /// The CSRF token out of the console bootstrap HTML — present in the server-rendered page
    /// even though the tenant is not.
    static func csrfToken(fromHTML html: String) -> String? {
        guard let csrfMatch = html.range(of: #""csrfToken"\s*:\s*"([0-9a-f]{64,})""#, options: .regularExpression) else {
            return nil
        }
        let csrfLine = String(html[csrfMatch])
        guard let csrfStart = csrfLine.range(of: #"[0-9a-f]{64,}"#, options: .regularExpression) else {
            return nil
        }
        return String(csrfLine[csrfStart])
    }

    private static func scanCandidates(for rawValue: String) -> [String] {
        var candidates = [rawValue]
        guard let decoded = rawValue.removingPercentEncoding else { return candidates }
        if decoded != rawValue { candidates.append(decoded) }
        var payload = decoded
        if payload.hasPrefix("s:") { payload = String(payload.dropFirst(2)) }
        if let dot = payload.lastIndex(of: ".") {
            payload = String(payload[payload.startIndex..<dot])
        }
        var forms = [payload]
        forms.append(payload.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/"))
        for variant in forms {
            var b64 = variant
            while b64.count % 4 != 0 { b64.append("=") }
            if let data = Data(base64Encoded: b64), !data.isEmpty {
                candidates.append(String(decoding: data, as: UTF8.self))
            }
        }
        return candidates
    }

    private static func firstRealTenant(in text: String) -> String? {
        let excluded: Set<String> = ["aitenant-e00nebius", "aitenant-e00tokenfactory"]
        var searchStart = text.startIndex
        while let range = text.range(of: #"aitenant-[a-z0-9]+"#, options: .regularExpression, range: searchStart..<text.endIndex) {
            let candidate = String(text[range])
            if !excluded.contains(candidate) { return candidate }
            searchStart = range.upperBound
        }
        return nil
    }

    /// The contract id out of `getBillingEntitiesCreationStatus`:
    /// `{"successfullyCreated":true,"billingEntities":{"customerId":"customer-…","contractId":"contract-…"}}`.
    static func contractID(fromEntitiesBody body: Data) -> String? {
        guard let root = ProviderParse.jsonObject(body),
              let entities = root["billingEntities"] as? [String: Any],
              let id = (entities["contractId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !id.isEmpty
        else {
            return nil
        }
        return id
    }

    /// The balance line out of `getBalance`: `{"balance":"24.99","ledgerId":"…","contractId":"…"}`.
    /// The balance is a decimal string in the contract's currency; Nebius bills in USD, matching the
    /// dollar figure the console header shows. Negative balances (overdrawn) pass through — they are
    /// real account states, not parse failures.
    static func lines(fromBalanceBody body: Data) -> [MetricLine]? {
        guard let root = ProviderParse.jsonObject(body),
              let balance = ProviderParse.number(root["balance"])
        else {
            return nil
        }

        return [
            .values(
                label: "Balance",
                values: [MetricValue(number: balance, kind: .dollars)]
            )
        ]
    }
}
