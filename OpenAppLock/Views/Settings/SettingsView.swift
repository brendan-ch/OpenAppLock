//
//  SettingsView.swift
//  OpenAppLock
//

import SwiftData
import SwiftUI

/// The Settings tab: device-level protection and app-list management.
///
/// Enabling Uninstall Protection for the first time presents a one-time
/// warning alert: the protection denies deletion of ALL apps while a
/// Lock While Blocking rule is blocking — not just the selected ones — and
/// can't be turned off until the block ends. Confirming turns the setting
/// on and acknowledges the warning (persisted via
/// `AppSettingsStore.uninstallProtectionWarningAcknowledged`); canceling
/// leaves it off and re-shows the alert on the next enable attempt. Later
/// off→on round-trips enable directly with no alert.
struct SettingsView: View {
    @Environment(RuleEnforcer.self) private var enforcer
    @Environment(AppSettingsStore.self) private var settings
    @Query private var rules: [BlockingRule]

    /// Local mirror of the persisted setting; the explicit binding below writes
    /// it through to the store and re-enforces in one step.
    @State private var uninstallProtectionOn = false

    /// Presents the one-time Uninstall Protection warning alert. Set by the
    /// binding below when the setting is enabled while still unacknowledged.
    @State private var showUninstallWarning = false

    /// UI-test only: the destination of the most recent link tap, captured by
    /// the `openURL` interceptor so a test can assert it (see `linkSection`).
    @State private var lastOpenedLink: URL?

    private let launch = LaunchConfiguration.current

    /// The GitHub destination: a UI-test override when present, otherwise the
    /// configured build-setting value read centrally through `AppLinks`.
    private var gitHubURL: URL? {
        AppLinks.url(from: launch.gitHubURLOverride) ?? AppLinks.gitHub
    }

    /// The website destination, resolved like ``gitHubURL``.
    private var websiteURL: URL? {
        AppLinks.url(from: launch.websiteURLOverride) ?? AppLinks.website
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if isUninstallProtectionLocked {
                        // Mirror the Home "Currently Blocking" hard-row treatment:
                        // the control is replaced by a red lock so the setting
                        // can't be turned off mid-block (its whole purpose).
                        HStack {
                            Text(.settingsUninstallProtectionToggleLabel)
                            Spacer()
                            Image(systemName: "lock.fill")
                                .foregroundStyle(.red)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("uninstallProtectionLockIcon")
                    } else {
                        Toggle(
                            CopyKey.settingsUninstallProtectionToggleLabel.resource,
                            isOn: uninstallProtectionBinding)
                            .accessibilityIdentifier("uninstallProtectionToggle")
                    }
                } header: {
                    Text(.settingsProtectionSectionHeader).textCase(nil)
                } footer: {
                    if isUninstallProtectionLocked {
                        Text(.settingsUninstallProtectionLockedFooter)
                            .accessibilityIdentifier("uninstallProtectionLockedNotice")
                    } else {
                        Text(.settingsUninstallProtectionUnlockedFooter)
                    }
                }
                Section {
                    NavigationLink {
                        ManageAppListsView()
                    } label: {
                        Label(CopyKey.settingsAppListsRowLabel.resource, systemImage: "square.stack.3d.up")
                    }
                    .accessibilityIdentifier("manageAppListsButton")

                    NavigationLink {
                        NotificationSettingsView()
                    } label: {
                        Label(CopyKey.settingsNotificationsRowLabel.resource, systemImage: "bell.badge")
                    }
                    .accessibilityIdentifier("notificationSettingsButton")

                    NavigationLink {
                        DiagnosticLogsView()
                    } label: {
                        Label(CopyKey.settingsLogsRowLabel.resource, systemImage: "doc.text.magnifyingglass")
                    }
                    .accessibilityIdentifier("diagnosticsLogsRow")
                } header: {
                    Text(.settingsMoreSettingsSectionHeader).textCase(nil)
                }
                
                linkSection
                if launch.isUITesting {
                    // Test-only probe: the destination of the last intercepted
                    // link tap, so a UI test can assert the buttons open the
                    // configured URLs without launching Safari. The "none"
                    // fallback below is test-harness plumbing, never seen by a
                    // real user (only rendered when `-ui-testing` is passed) —
                    // left as a raw literal rather than migrated to the catalog.
                    Section {
                        Text(lastOpenedLink?.absoluteString ?? "none")
                            .accessibilityIdentifier("openedLinkProbe")
                    }
                }
                
#if DEBUG
                Section {
                    Button {
                        let store = OpenSessionStore()
                        store.expireAllActiveSessions()
                    } label: {
                        Text("Expire all open limit sessions")
                    }
                }
#endif

            }
            .navigationTitle(CopyKey.settingsNavigationTitle.resource)
            .alert(
                Text(CopyKey.settingsUninstallProtectionWarningTitle.resource),
                isPresented: $showUninstallWarning
            ) {
                Button(CopyKey.settingsUninstallProtectionWarningConfirmAction.resource) {
                    commitUninstallProtection(true)
                }
                .accessibilityIdentifier("uninstallProtectionWarningConfirmButton")
                Button(CopyKey.settingsUninstallProtectionWarningCancelAction.resource, role: .cancel) {}
                .accessibilityIdentifier("uninstallProtectionWarningCancelButton")
            } message: {
                Text(CopyKey.settingsUninstallProtectionWarningMessage.string)
            }
            .captureLinkTaps(when: launch.isUITesting) { lastOpenedLink = $0 }
        }
        .onAppear {
            uninstallProtectionOn = settings.uninstallProtectionEnabled
        }
    }

    /// "About" section: external links (GitHub repo, marketing site). A link is
    /// omitted when its destination is unconfigured; the whole section is
    /// dropped when neither is set, so no stray header appears.
    @ViewBuilder private var linkSection: some View {
        if gitHubURL != nil || websiteURL != nil {
            Section {
                if let gitHubURL {
                    Link(CopyKey.settingsGithubLinkLabel.resource, destination: gitHubURL)
                        .accessibilityIdentifier("githubLinkButton")
                }
                if let websiteURL {
                    Link(CopyKey.settingsWebsiteLinkLabel.resource, destination: websiteURL)
                        .accessibilityIdentifier("websiteLinkButton")
                }
            } header: {
                Text(.settingsAboutSectionHeader).textCase(nil)
            }
        }
    }

    /// True while any Lock While Blocking rule is actively blocking, which locks the
    /// toggle (it must not be turned off while a hard block is in force).
    private var isUninstallProtectionLocked: Bool {
        !RulePolicy.canToggleUninstallProtection(
            snapshots: rules.map(\.dto), usageFor: { enforcer.usage(for: $0) })
    }

    /// Drives the toggle's visual state from `@State` while persisting and
    /// re-enforcing on every change — so protection engages/lifts immediately.
    /// The first-ever enable doesn't write: it presents the one-time warning
    /// alert, and only its confirmation (or a later, acknowledged enable)
    /// reaches `commitUninstallProtection`.
    private var uninstallProtectionBinding: Binding<Bool> {
        Binding(
            get: { uninstallProtectionOn },
            set: { newValue in
                // Defense in depth: the locked row shows no toggle, but never
                // let a write through while a hard block is in force.
                guard !isUninstallProtectionLocked else { return }
                if newValue && !settings.uninstallProtectionWarningAcknowledged {
                    showUninstallWarning = true
                    return
                }
                commitUninstallProtection(newValue)
            }
        )
    }

    /// Persists the opt-in, re-enforces immediately, and — on enable —
    /// acknowledges the one-time warning so later enables skip the alert.
    private func commitUninstallProtection(_ newValue: Bool) {
        uninstallProtectionOn = newValue
        settings.uninstallProtectionEnabled = newValue
        if newValue { settings.uninstallProtectionWarningAcknowledged = true }
        Task { await enforcer.refresh(rules: rules) }
    }
}

private extension View {
    /// In UI-testing mode, swallow `Link` activations and report the destination
    /// instead of opening Safari, so a UI test can assert which URL was opened.
    /// A no-op otherwise, so production links open normally.
    @ViewBuilder
    func captureLinkTaps(when active: Bool, perform: @escaping (URL) -> Void) -> some View {
        if active {
            environment(\.openURL, OpenURLAction { url in
                perform(url)
                return .handled
            })
        } else {
            self
        }
    }
}
