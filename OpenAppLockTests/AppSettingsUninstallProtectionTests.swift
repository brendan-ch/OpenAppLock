//
//  AppSettingsUninstallProtectionTests.swift
//  OpenAppLockTests
//

import Foundation
import Testing

@testable import OpenAppLock

private func freshDefaults() -> UserDefaults {
    let name = "app-settings-uninstall-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@MainActor
@Suite("App settings — uninstall protection warning acknowledgment")
struct AppSettingsUninstallProtectionTests {
    @Test("The first-time warning flag defaults to unacknowledged")
    func defaultsUnacknowledged() {
        let store = AppSettingsStore(defaults: freshDefaults())
        #expect(store.uninstallProtectionWarningAcknowledged == false)
    }

    @Test("Acknowledging persists and survives a store reload")
    func persists() {
        let defaults = freshDefaults()
        let store = AppSettingsStore(defaults: defaults)
        store.uninstallProtectionWarningAcknowledged = true

        let reloaded = AppSettingsStore(defaults: defaults)
        #expect(reloaded.uninstallProtectionWarningAcknowledged == true)
    }

    @Test("resetForTesting clears the warning flag and the opt-in")
    func resetClears() {
        let defaults = freshDefaults()
        defaults.set(true, forKey: AppSettingsStore.uninstallProtectionKey)
        defaults.set(true, forKey: AppSettingsStore.uninstallProtectionWarningKey)

        AppSettingsStore.resetForTesting(defaults: defaults)

        #expect(defaults.bool(forKey: AppSettingsStore.uninstallProtectionKey) == false)
        #expect(defaults.bool(forKey: AppSettingsStore.uninstallProtectionWarningKey) == false)
    }
}
