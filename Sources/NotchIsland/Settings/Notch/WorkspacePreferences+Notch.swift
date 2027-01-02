import Foundation

public extension WorkspacePreferences {
    func setHideNotchEnabled(_ enabled: Bool) {
        guard hideNotchEnabled != enabled else { return }
        storeHideNotchEnabled(enabled)
        defaults?.set(enabled, forKey: Keys.hideNotchEnabled)
    }

    func setDeviceProfilePreset(_ preset: DeviceProfilePreset) {
        guard deviceProfilePreset != preset else { return }
        storeDeviceProfilePreset(preset)
        defaults?.set(preset.rawValue, forKey: Keys.deviceProfilePreset)
    }

    func applyNotchSizePreset(_ preset: NotchSizePreset) {
        storeNotchSizePreset(preset)
        defaults?.set(preset.rawValue, forKey: Keys.notchSizePreset)
        switch preset {
        case .compact:
            storeNotchWingPadding(0)
            storeNotchMaxWidth(260)
            defaults?.set(0.0, forKey: Keys.notchWingPadding)
            defaults?.set(260.0, forKey: Keys.notchMaxWidth)
        case .balanced:
            storeNotchWingPadding(24)
            storeNotchMaxWidth(320)
            defaults?.set(24.0, forKey: Keys.notchWingPadding)
            defaults?.set(320.0, forKey: Keys.notchMaxWidth)
        case .custom:
            break
        }
    }

    func override(for displayID: UInt32) -> CustomDisplayMetrics? {
        perDisplayOverrides[String(displayID)]
    }

    func setDisplayOverride(_ override: CustomDisplayMetrics?, for displayID: UInt32) {
        var updated = perDisplayOverrides
        let key = String(displayID)
        if let override {
            updated[key] = override
        } else {
            updated.removeValue(forKey: key)
        }
        storePerDisplayOverrides(updated)
        if let data = try? encoder.encode(perDisplayOverrides) {
            defaults?.set(data, forKey: Keys.perDisplayOverrides)
        }
    }

    func setNotchWingPadding(_ padding: Double) {
        let clamped = Self.clamp(padding, to: Self.wingPaddingRange)
        storeNotchWingPadding(clamped)
        defaults?.set(clamped, forKey: Keys.notchWingPadding)
        if notchSizePreset != .custom {
            storeNotchSizePreset(.custom)
            defaults?.set(NotchSizePreset.custom.rawValue, forKey: Keys.notchSizePreset)
        }
    }

    func setNotchMaxWidth(_ width: Double) {
        let clamped = Self.clamp(width, to: Self.maxWidthRange)
        guard notchMaxWidth != clamped else { return }
        storeNotchMaxWidth(clamped)
        defaults?.set(clamped, forKey: Keys.notchMaxWidth)
    }

    func setCapsuleHeight(_ height: Double) {
        let clamped = Self.clamp(height, to: Self.capsuleHeightRange)
        guard capsuleHeight != clamped else { return }
        storeCapsuleHeight(clamped)
        defaults?.set(clamped, forKey: Keys.capsuleHeight)
    }

    func setCapsuleCornerRadius(_ radius: Double) {
        let clamped = Self.clamp(radius, to: Self.cornerRadiusRange)
        guard capsuleCornerRadius != clamped else { return }
        storeCapsuleCornerRadius(clamped)
        defaults?.set(clamped, forKey: Keys.capsuleCornerRadius)
    }

    func setFloatingTopInset(_ inset: Double) {
        let clamped = Self.clamp(inset, to: Self.floatingTopInsetRange)
        guard floatingTopInset != clamped else { return }
        storeFloatingTopInset(clamped)
        defaults?.set(clamped, forKey: Keys.floatingTopInset)
    }

    func setLiquidRevealEnabled(_ enabled: Bool) {
        guard liquidRevealEnabled != enabled else { return }
        storeLiquidRevealEnabled(enabled)
        defaults?.set(enabled, forKey: Keys.liquidRevealEnabled)
    }

    func setLiquidGlowStyle(_ style: LiquidGlowStyle) {
        guard liquidGlowStyle != style else { return }
        storeLiquidGlowStyle(style)
        defaults?.set(style.rawValue, forKey: Keys.liquidGlowStyle)
    }

    func setUnderNotchWaveformEnabled(_ enabled: Bool) {
        guard underNotchWaveformEnabled != enabled else { return }
        storeUnderNotchWaveformEnabled(enabled)
        defaults?.set(enabled, forKey: Keys.underNotchWaveformEnabled)
    }

    func setTrackChangeAlertsEnabled(_ enabled: Bool) {
        guard trackChangeAlertsEnabled != enabled else { return }
        storeTrackChangeAlertsEnabled(enabled)
        defaults?.set(enabled, forKey: Keys.trackChangeAlertsEnabled)
    }

    func setPlaybackStateAlertsEnabled(_ enabled: Bool) {
        guard playbackStateAlertsEnabled != enabled else { return }
        storePlaybackStateAlertsEnabled(enabled)
        defaults?.set(enabled, forKey: Keys.playbackStateAlertsEnabled)
    }

    func resetNotchGeometry(for displayID: UInt32? = nil) {
        if let displayID {
            setDisplayOverride(nil, for: displayID)
            return
        }
        storePerDisplayOverrides([:])
        defaults?.removeObject(forKey: Keys.perDisplayOverrides)
        storeDeviceProfilePreset(.autoDetect)
        defaults?.set(DeviceProfilePreset.autoDetect.rawValue, forKey: Keys.deviceProfilePreset)
        storeNotchSizePreset(.compact)
        defaults?.set(NotchSizePreset.compact.rawValue, forKey: Keys.notchSizePreset)
        storeNotchWingPadding(Self.defaultNotchWingPadding)
        storeNotchMaxWidth(Self.defaultNotchMaxWidth)
        storeCapsuleHeight(Self.defaultCapsuleHeight)
        storeCapsuleCornerRadius(Self.defaultCapsuleCornerRadius)
        storeFloatingTopInset(Self.defaultFloatingTopInset)
        defaults?.set(notchWingPadding, forKey: Keys.notchWingPadding)
        defaults?.set(notchMaxWidth, forKey: Keys.notchMaxWidth)
        defaults?.set(capsuleHeight, forKey: Keys.capsuleHeight)
        defaults?.set(capsuleCornerRadius, forKey: Keys.capsuleCornerRadius)
        defaults?.set(floatingTopInset, forKey: Keys.floatingTopInset)
    }
}
