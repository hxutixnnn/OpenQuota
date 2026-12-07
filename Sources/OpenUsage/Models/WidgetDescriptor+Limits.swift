extension WidgetDescriptor {
    /// Adds one scalar to the public limits contract without changing the widget or provider mapper.
    func exportingLimit(
        _ key: String,
        kind: LimitResourceDescriptor.Kind = .consumption,
        unit: String,
        source: LimitResourceDescriptor.Source = .progress,
        estimated: Bool = false
    ) -> WidgetDescriptor {
        var copy = self
        copy.limitResources.append(LimitResourceDescriptor(
            key: key,
            kind: kind,
            unit: unit,
            source: source,
            estimated: estimated
        ))
        return copy
    }

    /// Marks this metric as an overage signal: the Spend Started notification fires when its value
    /// crosses from zero to positive — the included pool or allowance is used up and usage bills.
    func alertingOnSpend() -> WidgetDescriptor {
        var copy = self
        copy.alertsOnSpend = true
        return copy
    }
}
