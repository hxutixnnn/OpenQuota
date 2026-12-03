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
}
