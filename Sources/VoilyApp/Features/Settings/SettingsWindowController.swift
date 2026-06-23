import AppKit
import Observation
import SwiftUI
import VoilyCore

enum SettingsWindowSceneID {
    static let settings = "settings-window"
}

struct SettingsWindowSceneView: View {
    let settings: AppSettings
    let usageStore: UsageStore
    let llmService: LLMRefinementService
    let asrConnectionTester: ASRConnectionTester
    let managedASRModels: ManagedASRModelStore
    let appUpdater: AppUpdater
    let permissionActions: SettingsPermissionActions
    let registerWindow: (NSWindow) -> Void
    let onInitialAppearance: () -> Void
    let onWindowHide: () -> Void

    var body: some View {
        SettingsRootView(
            settings: settings,
            usageStore: usageStore,
            llmService: llmService,
            asrConnectionTester: asrConnectionTester,
            managedASRModels: managedASRModels,
            appUpdater: appUpdater,
            permissionActions: permissionActions
        )
        .environment(\.locale, Locale(identifier: settings.appInterfaceLanguageCode))
        .frame(minHeight: 760)
        .background(SettingsWindowLifecycleObserver(registerWindow: registerWindow, onHide: onWindowHide))
        .onAppear {
            debugLog("SettingsWindowSceneView.onAppear")
            onInitialAppearance()
        }
        .onDisappear {
            debugLog("SettingsWindowSceneView.onDisappear")
        }
    }
}

private struct SettingsWindowLifecycleObserver: NSViewRepresentable {
    let registerWindow: (NSWindow) -> Void
    let onHide: () -> Void

    func makeNSView(context: Context) -> SettingsWindowObserverView {
        SettingsWindowObserverView(registerWindow: registerWindow, onHide: onHide)
    }

    func updateNSView(_ nsView: SettingsWindowObserverView, context: Context) {}
}

private final class SettingsWindowObserverView: NSView {
    private let closeDelegate: SettingsWindowCloseDelegate
    private let registerWindow: (NSWindow) -> Void
    private weak var observedWindow: NSWindow?
    private var observationTokens: [NSObjectProtocol] = []

    init(registerWindow: @escaping (NSWindow) -> Void, onHide: @escaping () -> Void) {
        self.registerWindow = registerWindow
        closeDelegate = SettingsWindowCloseDelegate(onHide: onHide)
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        guard observedWindow !== window else { return }
        teardownObservers()
        observedWindow = window

        guard let window else {
            debugLog("SettingsWindowObserverView.viewDidMoveToWindow window=nil")
            return
        }

        let windowTitle = window.title
        debugLog("SettingsWindowObserverView.attach title=\(windowTitle) isVisible=\(window.isVisible)")
        registerWindow(window)
        closeDelegate.attach(to: window)
        let center = NotificationCenter.default
        observationTokens = [
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
                debugLog("SettingsWindowObserverView.windowWillClose title=\(windowTitle)")
            },
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { _ in
                debugLog("SettingsWindowObserverView.windowDidBecomeKey title=\(windowTitle)")
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { _ in
                debugLog("SettingsWindowObserverView.windowDidResignKey title=\(windowTitle)")
            },
            center.addObserver(forName: NSWindow.didBecomeMainNotification, object: window, queue: .main) { _ in
                debugLog("SettingsWindowObserverView.windowDidBecomeMain title=\(windowTitle)")
            },
            center.addObserver(forName: NSWindow.didResignMainNotification, object: window, queue: .main) { _ in
                debugLog("SettingsWindowObserverView.windowDidResignMain title=\(windowTitle)")
            },
            center.addObserver(forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main) { _ in
                debugLog("SettingsWindowObserverView.windowDidMiniaturize title=\(windowTitle)")
            },
            center.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main) { _ in
                debugLog("SettingsWindowObserverView.windowDidDeminiaturize title=\(windowTitle)")
            }
        ]
    }

    private func teardownObservers() {
        let center = NotificationCenter.default
        observationTokens.forEach(center.removeObserver)
        observationTokens.removeAll()
    }
}

@MainActor
private final class SettingsWindowCloseDelegate: NSObject, NSWindowDelegate {
    private let onHide: () -> Void

    init(onHide: @escaping () -> Void) {
        self.onHide = onHide
    }

    func attach(to window: NSWindow) {
        guard window.delegate !== self else { return }
        window.delegate = self
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        debugLog("SettingsWindowCloseDelegate.windowShouldClose title=\(sender.title) hiding=true")
        sender.orderOut(nil)
        onHide()
        return false
    }
}

private enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case home
    case model
    case glossary
    case general
    case input
    case about

    var id: String { rawValue }

    static let overviewPages: [SettingsPage] = [.home]
    static let configurationPages: [SettingsPage] = [.model, .glossary, .general, .input]
    static let appPages: [SettingsPage] = [.about]

    func title(languageCode: String) -> String {
        switch self {
        case .home:
            return AppLocalization.localized("首页", languageCode: languageCode)
        case .model:
            return AppLocalization.localized("模型", languageCode: languageCode)
        case .glossary:
            return AppLocalization.localized("词库", languageCode: languageCode)
        case .general:
            return AppLocalization.localized("通用", languageCode: languageCode)
        case .input:
            return AppLocalization.localized("输入", languageCode: languageCode)
        case .about:
            return AppLocalization.localized("关于", languageCode: languageCode)
        }
    }

    func subtitle(languageCode: String) -> String {
        switch self {
        case .home:
            return AppLocalization.localized("今天的语音输入情况、趋势变化和完整历史都集中放在这里。", languageCode: languageCode)
        case .model:
            return AppLocalization.localized("按模型角色选择默认 provider。触发键单击用于普通听写，长按用于快捷翻译；触发键可在“输入”页调整。", languageCode: languageCode)
        case .glossary:
            return AppLocalization.localized("选择默认术语包，并维护自定义词条。该词库会参与 LLM 文本润色。", languageCode: languageCode)
        case .general:
            return AppLocalization.localized("管理界面语言、Dock 展示和设置窗口说明。", languageCode: languageCode)
        case .input:
            return AppLocalization.localized("管理默认输入语言、麦克风、触发键和录音期间系统输出。", languageCode: languageCode)
        case .about:
            return AppLocalization.localized("查看版本信息，并手动检查软件更新。", languageCode: languageCode)
        }
    }

    var sidebarSymbolName: String {
        switch self {
        case .home:
            return "house"
        case .model:
            return "cpu"
        case .glossary:
            return "book.closed"
        case .general:
            return "gearshape"
        case .input:
            return "keyboard"
        case .about:
            return "info.circle"
        }
    }

}

private struct SettingsRootView: View {
    @Bindable var settings: AppSettings
    let usageStore: UsageStore
    let llmService: LLMRefinementService
    let asrConnectionTester: ASRConnectionTester
    let managedASRModels: ManagedASRModelStore
    let appUpdater: AppUpdater
    let permissionActions: SettingsPermissionActions

    @State private var selection: SettingsPage? = .home

    private var currentPage: SettingsPage {
        selection ?? .home
    }

    var body: some View {
        let interfaceLanguageCode = settings.appInterfaceLanguageCode

        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    SidebarHeader(settings: settings)
                        .tag(nil as SettingsPage?)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
                        .listRowBackground(Color.clear)
                }

                Section(AppLocalization.localized("概览", languageCode: interfaceLanguageCode)) {
                    ForEach(SettingsPage.overviewPages) { page in
                        sidebarRow(for: page, languageCode: interfaceLanguageCode)
                    }
                }

                Section(AppLocalization.localized("配置", languageCode: interfaceLanguageCode)) {
                    ForEach(SettingsPage.configurationPages) { page in
                        sidebarRow(for: page, languageCode: interfaceLanguageCode)
                    }
                }

                Section(AppLocalization.localized("应用", languageCode: interfaceLanguageCode)) {
                    ForEach(SettingsPage.appPages) { page in
                        sidebarRow(for: page, languageCode: interfaceLanguageCode)
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 196, max: 220)
        } detail: {
            Group {
                switch currentPage {
                case .home:
                    DashboardHomePage(
                        usageStore: usageStore,
                        permissionActions: permissionActions,
                        onOpenInputSettings: {
                            selection = .input
                        }
                    )
                case .model:
                    ModelSettingsPage(
                        settings: settings,
                        llmService: llmService,
                        asrConnectionTester: asrConnectionTester,
                        managedASRModels: managedASRModels
                    )
                case .glossary:
                    GlossarySettingsPage(settings: settings)
                case .general:
                    GeneralSettingsPage(settings: settings)
                case .input:
                    InputSettingsPage(
                        settings: settings,
                        permissionActions: permissionActions
                    )
                case .about:
                    AboutSettingsPage(
                        settings: settings,
                        appUpdater: appUpdater,
                        permissionActions: permissionActions
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(currentPage.title(languageCode: interfaceLanguageCode))
            .navigationSubtitle(currentPage.subtitle(languageCode: interfaceLanguageCode))
            .id("\(currentPage.id)-\(interfaceLanguageCode)")
        }
        .environment(\.locale, Locale(identifier: interfaceLanguageCode))
    }

    private func sidebarRow(for page: SettingsPage, languageCode: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: page.sidebarSymbolName)
                .font(.system(size: 14, weight: .regular))
                .frame(width: 18, height: 18)

            Text(page.title(languageCode: languageCode))
                .font(.system(size: 14, weight: .medium))
        }
        .id("\(page.id)-\(languageCode)")
        .tag(page)
    }
}

private struct SidebarHeader: View {
    let settings: AppSettings
    @State private var isUnlockMessageVisible = false

    var body: some View {
        HStack(spacing: 12) {
            SidebarAppIcon(settings: settings, onUnlock: showUnlockMessage)
                .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text("Voily")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.primary)

                if isUnlockMessageVisible {
                    Text(AppLocalization.localized("彩蛋已解锁"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func showUnlockMessage() {
        isUnlockMessageVisible = true

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            isUnlockMessageVisible = false
        }
    }
}

private struct SidebarAppIcon: View {
    let settings: AppSettings
    let onUnlock: () -> Void
    @State private var isTapFeedbackActive = false
    @State private var shouldSkipNextTapFeedback = false
    @State private var tapFeedbackSequence = 0

    var body: some View {
        Group {
            if let image = settings.selectedAppIconVariant.previewImage {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "app.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .opacity(isTapFeedbackActive ? 0.8 : 1)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isTapFeedbackActive else { return }
                    shouldSkipNextTapFeedback = true
                    activateTapFeedback()
                }
                .onEnded { _ in
                    deactivateTapFeedback()
                }
        )
        .simultaneousGesture(
            TapGesture().onEnded {
                guard !shouldSkipNextTapFeedback else {
                    shouldSkipNextTapFeedback = false
                    return
                }
                pulseTapFeedback()
                shouldSkipNextTapFeedback = false
            }
        )
        .onDisappear {
            isTapFeedbackActive = false
            shouldSkipNextTapFeedback = false
        }
        .onTapGesture(count: 7) {
            guard !settings.isEasterEggUnlocked else { return }
            settings.isEasterEggUnlocked = true
            onUnlock()
        }
    }

    private func activateTapFeedback() {
        withAnimation(.easeOut(duration: 0.06)) {
            isTapFeedbackActive = true
        }
    }

    private func deactivateTapFeedback() {
        withAnimation(.spring(response: 0.18, dampingFraction: 0.72)) {
            isTapFeedbackActive = false
        }
    }

    private func pulseTapFeedback() {
        tapFeedbackSequence += 1
        let sequence = tapFeedbackSequence

        activateTapFeedback()

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard sequence == tapFeedbackSequence else { return }
            deactivateTapFeedback()
        }
    }
}

private struct AppIconSelector: View {
    @Binding var selection: AppIconVariant

    var body: some View {
        HStack(spacing: 12) {
            ForEach(AppIconVariant.allCases) { variant in
                AppIconOptionCard(
                    variant: variant,
                    isSelected: selection == variant
                ) {
                    selection = variant
                }
            }
        }
    }
}

private struct AppIconOptionCard: View {
    let variant: AppIconVariant
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))

                    if let image = variant.previewImage {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(12)
                    } else {
                        Image(systemName: "app.fill")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(height: 96)

                HStack(spacing: 8) {
                    Text(variant.displayName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)

                    Spacer(minLength: 8)

                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.7))
                }

                Text(AppLocalization.localized(isSelected ? "当前使用中" : "点击切换"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(cardBorder)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(isSelected ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(
                isSelected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                lineWidth: isSelected ? 1.5 : 1
            )
    }
}

private extension AppIconVariant {
    var previewImage: NSImage? {
        NSImage(named: imageAssetName)
    }
}

private struct ProviderSheet: Identifiable {
    enum Kind {
        case asr(ASRProvider)
        case text(TextRefinementProvider)
    }

    let id: String
    let kind: Kind

    static func asr(_ provider: ASRProvider) -> ProviderSheet {
        ProviderSheet(id: "asr.\(provider.rawValue)", kind: .asr(provider))
    }

    static func text(_ provider: TextRefinementProvider) -> ProviderSheet {
        ProviderSheet(id: "text.\(provider.rawValue)", kind: .text(provider))
    }
}

private struct ModelSettingsPage: View {
    @Bindable var settings: AppSettings
    let llmService: LLMRefinementService
    let asrConnectionTester: ASRConnectionTester
    @Bindable var managedASRModels: ManagedASRModelStore

    @State private var draftSelectedASRProvider: ASRProvider = .senseVoice
    @State private var draftSelectedTextProvider: TextRefinementProvider = .deepSeek
    @State private var draftTextRefinementEnabled = false
    @State private var draftEnabledDictationSkills: [DictationProcessingSkill] = []
    @State private var asrDrafts: [ASRProvider: ASRProviderConfig] = [:]
    @State private var textDrafts: [TextRefinementProvider: TextRefinementProviderConfig] = [:]
    @State private var statusMessage = ""
    @State private var isTestingTextModel = false
    @State private var presentedSheet: ProviderSheet?

    private let gridColumns = [
        GridItem(.flexible(), spacing: 20, alignment: .top),
        GridItem(.flexible(), spacing: 20, alignment: .top),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                DefaultModelsOverviewCard(
                    selectedASRProvider: $draftSelectedASRProvider,
                    selectedTextProvider: $draftSelectedTextProvider,
                    textRefinementEnabled: $draftTextRefinementEnabled,
                    asrConfig: asrDrafts[draftSelectedASRProvider] ?? .empty,
                    textConfig: textDrafts[draftSelectedTextProvider] ?? .empty
                )

                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle(title: "语音识别服务商")

                    LazyVGrid(columns: gridColumns, spacing: 20) {
                        ForEach(ASRProvider.allCases) { provider in
                            asrProviderCard(for: provider)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle(title: "大模型服务商")

                    LazyVGrid(columns: gridColumns, spacing: 20) {
                        ForEach(TextRefinementProvider.allCases) { provider in
                            let isConfigured = (textDrafts[provider] ?? .empty).isConfigured
                            ProviderServiceCard(
                                title: provider.displayName,
                                subtitle: provider.providerSummary,
                                logoName: provider.logoAssetName,
                                logoFallbackText: provider.logoFallbackText,
                                category: .cloud,
                                isSelected: draftSelectedTextProvider == provider,
                                isAvailable: isConfigured,
                                availabilityLabel: isConfigured ? AppLocalization.localized("已配置") : AppLocalization.localized("未配置"),
                                onOpen: { presentedSheet = .text(provider) }
                            )
                        }
                    }
                }

                DictationSkillsCard(
                    enabledSkills: $draftEnabledDictationSkills,
                    isTextRefinementEnabled: draftTextRefinementEnabled
                )

                if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .onAppear(perform: loadDrafts)
        .onChange(of: draftSelectedASRProvider) { _, newValue in
            settings.selectedASRProvider = newValue
        }
        .onChange(of: draftSelectedTextProvider) { _, newValue in
            settings.selectedTextProvider = newValue
        }
        .onChange(of: draftTextRefinementEnabled) { _, newValue in
            settings.textRefinementEnabled = newValue
        }
        .onChange(of: draftEnabledDictationSkills) { _, newValue in
            settings.setEnabledDictationSkills(newValue)
        }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet.kind {
            case let .asr(provider):
                ASRProviderConfigSheet(
                    provider: provider,
                    config: asrDrafts[provider] ?? .empty,
                    languageCode: settings.selectedLanguageCode,
                    connectionTester: asrConnectionTester,
                    managedState: managedASRModels.state(for: provider),
                    modelSources: managedASRModels.modelSources(for: provider),
                    estimatedDownload: managedASRModels.estimatedDownload(for: provider),
                    hasModelCache: managedASRModels.hasModelCache(for: provider),
                    modelCacheSize: managedASRModels.modelCacheSizeDescription(for: provider),
                    onDownloadModel: { source in
                        managedASRModels.downloadModel(provider: provider, from: source)
                    },
                    onImportModel: { sourceDirectory in
                        managedASRModels.importModel(provider: provider, from: sourceDirectory)
                    },
                    onClearModelCache: { managedASRModels.clearModelCache(provider: provider) },
                    onRefreshModel: { managedASRModels.refresh(provider: provider) },
                    onSave: { config in
                        asrDrafts[provider] = config
                        settings.setASRConfig(config, for: provider)
                        statusMessage = String(
                            format: AppLocalization.localized("已保存 %@ 配置。"),
                            provider.displayName
                        )
                    }
                )
            case let .text(provider):
                TextRefinementProviderConfigSheet(
                    provider: provider,
                    config: textDrafts[provider] ?? .empty,
                    isEnabled: draftTextRefinementEnabled,
                    llmService: llmService,
                    onSave: { config in
                        textDrafts[provider] = config
                        settings.setTextRefinementConfig(config, for: provider)
                        statusMessage = String(
                            format: AppLocalization.localized("已保存 %@ 配置。"),
                            provider.displayName
                        )
                    }
                )
            }
        }
    }

    private func loadDrafts() {
        draftSelectedASRProvider = settings.selectedASRProvider
        draftSelectedTextProvider = settings.selectedTextProvider
        draftTextRefinementEnabled = settings.textRefinementEnabled
        draftEnabledDictationSkills = settings.enabledDictationSkills
        asrDrafts = Dictionary(uniqueKeysWithValues: ASRProvider.allCases.map { ($0, settings.asrConfig(for: $0)) })
        textDrafts = Dictionary(uniqueKeysWithValues: TextRefinementProvider.allCases.map { ($0, settings.textRefinementConfig(for: $0)) })
    }

    private func asrProviderCard(for provider: ASRProvider) -> some View {
        let status = asrStatus(for: provider)

        return ProviderServiceCard(
            title: provider.displayName,
            subtitle: provider.providerSummary,
            logoName: provider.logoAssetName,
            logoFallbackText: provider.logoFallbackText,
            category: provider.category,
            isSelected: draftSelectedASRProvider == provider,
            isAvailable: status.isConfigured,
            availabilityLabel: status.text,
            onOpen: { presentedSheet = .asr(provider) }
        )
    }

    private func asrStatus(for provider: ASRProvider) -> (isConfigured: Bool, text: String) {
        switch provider.category {
        case .local:
            let managedState = managedASRModels.state(for: provider)
            return (managedState.isInstalled, managedState.statusText)
        case .cloud:
            let config = asrDrafts[provider] ?? .empty
            let isConfigured = config.isConfigured(for: provider)
            return (
                isConfigured,
                isConfigured ? AppLocalization.localized("已配置") : AppLocalization.localized("未配置")
            )
        }
    }
}

private struct DefaultModelsOverviewCard: View {
    @Binding var selectedASRProvider: ASRProvider
    @Binding var selectedTextProvider: TextRefinementProvider
    @Binding var textRefinementEnabled: Bool

    let asrConfig: ASRProviderConfig
    let textConfig: TextRefinementProviderConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack {
                Label(AppLocalization.localized("默认模型"), systemImage: "cpu")
                    .font(.system(size: 24, weight: .semibold))

                Spacer()

                Toggle(AppLocalization.localized("启用普通听写纠错"), isOn: $textRefinementEnabled)
                    .toggleStyle(.switch)
            }

            HStack(alignment: .top, spacing: 18) {
                DefaultModelSelectorColumn(
                    title: AppLocalization.localized("语音识别模型"),
                    description: selectedASRProvider.providerSummary,
                    modelDisplayName: selectedASRProvider.modelSummary(using: asrConfig),
                    selection: $selectedASRProvider
                )

                DefaultModelSelectorColumn(
                    title: AppLocalization.localized("文本处理模型"),
                    description: selectedTextProvider.providerSummary,
                    modelDisplayName: selectedTextProvider.modelSummary(using: textConfig),
                    selection: $selectedTextProvider
                )
            }
        }
        .padding(24)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct DictationSkillsCard: View {
    @Binding var enabledSkills: [DictationProcessingSkill]
    let isTextRefinementEnabled: Bool

    var body: some View {
        SettingsCard(
            title: AppLocalization.localized("文本处理技能"),
            subtitle: AppLocalization.localized("仅作用于普通听写。基础纠错始终启用，下面这些技能可按需叠加。")
        ) {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(DictationProcessingSkill.allCases) { skill in
                    Toggle(isOn: binding(for: skill)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(skill.displayName)
                                .font(.system(size: 14, weight: .semibold))

                            Text(skill.summary)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch)
                }

                Text(
                    AppLocalization.localized(
                        isTextRefinementEnabled
                            ? "当前配置会在普通听写时生效。\"整理成有序列表\" 只会在内容存在 2 个及以上清晰事项时触发。"
                            : "当前未启用普通听写纠错。技能配置会保留，待开启后在普通听写中生效。"
                    )
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
    }

    private func binding(for skill: DictationProcessingSkill) -> Binding<Bool> {
        Binding(
            get: { enabledSkills.contains(skill) },
            set: { isEnabled in
                var next = Set(enabledSkills)
                if isEnabled {
                    next.insert(skill)
                } else {
                    next.remove(skill)
                }
                enabledSkills = DictationProcessingSkill.allCases.filter { next.contains($0) }
            }
        )
    }
}

private struct DefaultModelSelectorColumn<SelectionValue: Hashable & CaseIterable & Identifiable & ProviderPresentable>: View where SelectionValue.AllCases: RandomAccessCollection {
    let title: String
    let description: String
    let modelDisplayName: String
    @Binding var selection: SelectionValue

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))

            Menu {
                ForEach(menuSections) { section in
                    if let title = section.title {
                        Section {
                            sectionButtons(for: section.options)
                        } header: {
                            Text(title)
                        }
                    } else {
                        sectionButtons(for: section.options)
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Text(selection.pickerDisplayName)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.primary)

                    Spacer(minLength: 12)

                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: false, vertical: true)

            if modelDisplayName != selection.pickerDisplayName {
                Text(modelDisplayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
            }

            Text(description)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func sectionButtons(for options: [SelectionValue]) -> some View {
        ForEach(options) { option in
            Button {
                selection = option
            } label: {
                if selection == option {
                    Label(option.pickerDisplayName, systemImage: "checkmark")
                } else {
                    Text(option.pickerDisplayName)
                }
            }
        }
    }

    private var menuSections: [ProviderMenuSection<SelectionValue>] {
        let options = Array(SelectionValue.allCases)
        var sections: [ProviderMenuSection<SelectionValue>] = []

        for option in options {
            if let index = sections.indices.last, sections[index].title == option.pickerSectionTitle {
                sections[index].options.append(option)
            } else {
                sections.append(
                    ProviderMenuSection(
                        title: option.pickerSectionTitle,
                        options: [option]
                    )
                )
            }
        }

        return sections
    }
}

private protocol ProviderPresentable {
    var displayName: String { get }
    var pickerDisplayName: String { get }
    var pickerSectionTitle: String? { get }
}

private struct ProviderMenuSection<Option: Identifiable>: Identifiable {
    let title: String?
    var options: [Option]

    var id: String { title ?? "__default__" }
}

extension ASRProvider: ProviderPresentable {
    var pickerDisplayName: String {
        switch self {
        case .senseVoice:
            return "SenseVoice Small"
        case .doubaoStreaming:
            return AppLocalization.localized("豆包语音识别 2.0")
        case .funASR:
            return "Fun-ASR Realtime"
        case .qwenASR:
            return "Qwen3 ASR Flash"
        case .stepfunASR:
            return "Step-ASR-1.1-Stream"
        }
    }

    var pickerSectionTitle: String? {
        category.displayName
    }
}

extension TextRefinementProvider: ProviderPresentable {
    var pickerDisplayName: String { displayName }
    var pickerSectionTitle: String? { nil }
}

private struct SectionTitle: View {
    let title: String

    var body: some View {
        Text(AppLocalization.localized(title))
            .font(.system(size: 18, weight: .semibold))
    }
}

private struct ProviderServiceCard: View {
    let title: String
    let subtitle: String
    let logoName: String
    let logoFallbackText: String?
    let category: ProviderCategory
    let isSelected: Bool
    let isAvailable: Bool
    let availabilityLabel: String
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 14) {
                    ProviderLogoIcon(name: logoName, fallbackText: logoFallbackText)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(title)
                            .font(.system(size: 17, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(1)

                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Spacer(minLength: 12)

                    ProviderSemanticStatusIcon(
                        category: category,
                        isAvailable: isAvailable,
                        availabilityLabel: availabilityLabel
                    )
                }
                .padding(22)

                Divider()
                    .overlay(Color.primary.opacity(0.04))

                HStack {
                    Text(AppLocalization.localized("点击配置"))
                        .font(.system(size: 15, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
            }
            .frame(maxWidth: .infinity, minHeight: 176, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(isSelected ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct ProviderSemanticStatusIcon: View {
    let category: ProviderCategory
    let isAvailable: Bool
    let availabilityLabel: String

    var body: some View {
        Group {
            switch category {
            case .cloud:
                Image(systemName: isAvailable ? "checkmark.icloud" : "icloud.slash")
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 28, weight: .medium))
            case .local:
                Image(systemName: isAvailable ? "externaldrive.badge.checkmark" : "externaldrive.badge.exclamationmark")
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 29, weight: .medium))
            }
        }
        .foregroundStyle(iconColor)
        .frame(width: 34, height: 34)
        .help(helpText)
        .accessibilityLabel(Text(helpText))
    }

    private var iconColor: Color {
        isAvailable ? .green : Color.secondary.opacity(0.45)
    }

    private var helpText: String {
        "\(category.displayName)：\(availabilityLabel)"
    }
}

private struct TagBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.06))
            )
            .foregroundStyle(.secondary)
    }
}

private struct ASRProviderConfigSheet: View {
    let provider: ASRProvider
    let config: ASRProviderConfig
    let languageCode: String
    let connectionTester: ASRConnectionTester
    let managedState: ManagedASRInstallState
    let modelSources: [ManagedASRModelSource]
    let estimatedDownload: String
    let hasModelCache: Bool
    let modelCacheSize: String
    let onDownloadModel: (ManagedASRModelSource) -> Void
    let onImportModel: (URL) -> Void
    let onClearModelCache: () -> Void
    let onRefreshModel: () -> Void
    let onSave: (ASRProviderConfig) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var draftConfig = ASRProviderConfig.empty
    @State private var statusMessage = ""
    @State private var isTesting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SheetHeader(
                logoName: provider.logoAssetName,
                logoFallbackText: provider.logoFallbackText,
                title: provider.displayName,
                subtitle: provider.providerSummary
            )

            if provider.category == .local {
                ManagedLocalProviderFields(
                    provider: provider,
                    managedState: managedState,
                    modelSources: modelSources,
                    estimatedDownload: estimatedDownload,
                    hasModelCache: hasModelCache,
                    modelCacheSize: modelCacheSize,
                    onDownloadModel: onDownloadModel,
                    onImportModel: onImportModel,
                    onClearModelCache: onClearModelCache,
                    onRefreshModel: onRefreshModel
                )
            } else {
                CloudProviderFields(
                    provider: provider,
                    config: $draftConfig,
                    modelPlaceholder: provider.defaultModelPlaceholder
                )

                HStack(spacing: 12) {
                    Button(AppLocalization.localized("测试连接")) {
                        testConnection()
                    }
                    .disabled(isTesting || !draftConfig.isConfigured(for: provider))

                    if isTesting {
                        ProgressView()
                            .controlSize(.small)
                    }

                    Text(statusMessage.isEmpty ? defaultTestingHint : statusMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            SheetFooter(
                statusText: provider.category == .local ? AppLocalization.localized("运行时随应用提供；这里仅管理大模型缓存。") : provider.cloudStatusText,
                onCancel: { dismiss() },
                onSave: {
                    onSave(normalizedConfig(draftConfig))
                    dismiss()
                }
            )
        }
        .padding(24)
        .frame(width: 520)
        .onAppear {
            draftConfig = config
            if provider == .qwenASR {
                if draftConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draftConfig.baseURL = "wss://dashscope.aliyuncs.com/api-ws/v1/realtime"
                }
                if draftConfig.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draftConfig.model = "qwen3-asr-flash-realtime"
                }
            } else if provider == .funASR {
                if draftConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draftConfig.baseURL = "wss://dashscope.aliyuncs.com/api-ws/v1/inference"
                }
                if draftConfig.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draftConfig.model = "fun-asr-realtime"
                }
            } else if provider == .stepfunASR {
                if draftConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draftConfig.baseURL = "wss://api.stepfun.com/v1/realtime/asr/stream"
                }
                if draftConfig.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draftConfig.model = "step-asr-1.1-stream"
                }
            } else if provider == .doubaoStreaming {
                if draftConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draftConfig.baseURL = "wss://openspeech.bytedance.com/api/v3/sauc/bigmodel_async"
                }
                if draftConfig.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draftConfig.model = "volc.seedasr.sauc.duration"
                }
            }
        }
    }

    private var defaultTestingHint: String {
        AppLocalization.localized("会使用当前表单内容发起一次真实握手。")
    }

    private func testConnection() {
        isTesting = true
        statusMessage = AppLocalization.localized("正在测试连接...")
        draftConfig = normalizedConfig(draftConfig)

        Task {
            defer { isTesting = false }

            do {
                try await connectionTester.testConnection(
                    provider: provider,
                    config: draftConfig,
                    languageCode: languageCode
                )
                statusMessage = AppLocalization.localized("连接成功，可以用于实时识别。")
            } catch {
                statusMessage = String(
                    format: AppLocalization.localized("测试失败：%@"),
                    error.localizedDescription
                )
            }
        }
    }

    private func normalizedConfig(_ config: ASRProviderConfig) -> ASRProviderConfig {
        guard provider == .doubaoStreaming || provider == .funASR || provider == .stepfunASR else {
            return config
        }

        var normalized = config
        if provider == .doubaoStreaming {
            normalized.baseURL = DoubaoStreamingASRService.normalizedSingleLineValue(config.baseURL)
            normalized.apiKey = DoubaoStreamingASRService.normalizedSingleLineValue(config.apiKey)
            normalized.model = DoubaoStreamingASRService.normalizedSingleLineValue(config.model)
            normalized.appID = DoubaoStreamingASRService.normalizedSingleLineValue(config.appID)
        } else if provider == .funASR {
            normalized.baseURL = FunASRRealtimeService.normalizedSingleLineValue(config.baseURL)
            normalized.apiKey = FunASRRealtimeService.normalizedSingleLineValue(config.apiKey)
            normalized.model = FunASRRealtimeService.normalizedSingleLineValue(config.model)
            normalized.appID = ""
        } else {
            normalized.baseURL = StepRealtimeASRService.normalizedSingleLineValue(config.baseURL)
            normalized.apiKey = StepRealtimeASRService.normalizedSingleLineValue(config.apiKey)
            normalized.model = StepRealtimeASRService.normalizedSingleLineValue(config.model)
            normalized.appID = ""
        }
        return normalized
    }
}

private struct TextRefinementProviderConfigSheet: View {
    let provider: TextRefinementProvider
    let config: TextRefinementProviderConfig
    let isEnabled: Bool
    let llmService: LLMRefinementService
    let onSave: (TextRefinementProviderConfig) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var draftConfig = TextRefinementProviderConfig.empty
    @State private var statusMessage = ""
    @State private var isTesting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SheetHeader(
                logoName: provider.logoAssetName,
                logoFallbackText: provider.logoFallbackText,
                title: provider.displayName,
                subtitle: provider.providerSummary
            )

            TextRefinementProviderFields(provider: provider, config: $draftConfig)

            HStack(spacing: 12) {
                Button(AppLocalization.localized("测试连接")) {
                    testConnection()
                }
                .disabled(isTesting || !draftConfig.isConfigured)

                if isTesting {
                    ProgressView()
                        .controlSize(.small)
                }

                Text(statusMessage.isEmpty ? defaultTestingHint : statusMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            SheetFooter(
                statusText: AppLocalization.localized(
                    isEnabled
                        ? "当前已启用普通听写纠错，保存后会影响后续默认 provider。"
                        : "当前未启用普通听写纠错，保存配置后不会立即参与链路。"
                ),
                onCancel: { dismiss() },
                onSave: {
                    onSave(draftConfig)
                    dismiss()
                }
            )
        }
        .padding(24)
        .frame(width: 560)
        .onAppear {
            draftConfig = config
        }
    }

    private var defaultTestingHint: String {
        AppLocalization.localized("会使用当前表单内容发起一次真实请求。")
    }

    private func testConnection() {
        isTesting = true
        statusMessage = AppLocalization.localized("正在测试连接...")

        let suiteName = "Voily.SettingsSheet.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let tempSettings = AppSettings(defaults: defaults)
        tempSettings.selectedTextProvider = provider
        tempSettings.setTextRefinementConfig(draftConfig, for: provider)

        Task {
            defer { isTesting = false }

            do {
                try await llmService.testConnection(settings: tempSettings)
                statusMessage = AppLocalization.localized("连接成功，可以用于文本处理。")
            } catch {
                statusMessage = String(
                    format: AppLocalization.localized("测试失败：%@"),
                    error.localizedDescription
                )
            }
        }
    }
}

private struct SheetHeader: View {
    let logoName: String
    let logoFallbackText: String?
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            ProviderLogoIcon(name: logoName, fallbackText: logoFallbackText, size: 50)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 22, weight: .semibold))

                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct SheetFooter: View {
    let statusText: String
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(statusText)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            HStack {
                Spacer()

                Button(AppLocalization.localized("取消"), action: onCancel)
                Button(AppLocalization.localized("保存"), action: onSave)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct ProviderLogoIcon: View {
    let name: String
    let fallbackText: String?
    var size: CGFloat = 44

    var body: some View {
        BrandIconImage(resourceName: name, fallbackText: fallbackText)
            .frame(width: size - 12, height: size - 12)
            .frame(width: size, height: size)
    }
}

private struct BrandIconImage: View {
    let resourceName: String
    let fallbackText: String?

    var body: some View {
        Group {
            if let image = BrandIconLoader.image(named: resourceName) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                    .overlay {
                        Text(fallbackText ?? "AI")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
            }
        }
    }
}

private enum BrandIconLoader {
    static func image(named name: String) -> NSImage? {
        guard let url = ResourceBundle.current.url(forResource: name, withExtension: "png", subdirectory: "BrandIcons") else {
            return nil
        }

        return NSImage(contentsOf: url)
    }
}

private struct ManagedLocalProviderFields: View {
    let provider: ASRProvider
    let managedState: ManagedASRInstallState
    let modelSources: [ManagedASRModelSource]
    let estimatedDownload: String
    let hasModelCache: Bool
    let modelCacheSize: String
    let onDownloadModel: (ManagedASRModelSource) -> Void
    let onImportModel: (URL) -> Void
    let onClearModelCache: () -> Void
    let onRefreshModel: () -> Void

    @State private var showingClearConfirmation = false
    @State private var selectedSourceID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text(AppLocalization.localized("模型状态"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ModelStatusBadge(
                        text: modelStatusBadgeText,
                        state: managedState
                    )
                }

                if let modelStatusDetail {
                    Text(modelStatusDetail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                if let progress = managedState.downloadProgress {
                    ModelDownloadProgressView(progress: progress)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            SettingsFormField(title: AppLocalization.localized("模型源")) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        ForEach(modelSources) { source in
                            Button {
                                selectedSourceID = source.id
                            } label: {
                                ModelSourceButtonContent(
                                    source: source,
                                    isSelected: selectedSource?.id == source.id
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(managedState.isBusy)
                        }
                    }

                    Text(modelSourceHint)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 12) {
                Button(AppLocalization.localized("下载模型")) {
                    if let selectedSource {
                        onDownloadModel(selectedSource)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canDownloadSelectedSource)

                Button(role: .destructive) {
                    showingClearConfirmation = true
                } label: {
                    Text(clearCacheTitle)
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .disabled(!hasModelCache || managedState.isBusy)

                Menu {
                    Button(AppLocalization.localized("手动导入..."), action: selectModelDirectory)
                    Button(AppLocalization.localized("重新校验"), action: onRefreshModel)
                } label: {
                    Label(AppLocalization.localized("更多操作"), systemImage: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .disabled(managedState.isBusy)

                Spacer()

                if managedState.isBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        }
        .onAppear {
            if selectedSourceID == nil {
                selectedSourceID = preferredSource?.id
            }
        }
        .alert(AppLocalization.localized("清除本地模型缓存"), isPresented: $showingClearConfirmation) {
            Button(AppLocalization.localized("取消"), role: .cancel) {}
            Button(AppLocalization.localized("清除缓存"), role: .destructive, action: onClearModelCache)
        } message: {
            Text(AppLocalization.localized("这只会删除已导入的大模型权重，不会删除设置或云端 provider 凭证。"))
        }
    }

    private var selectedSource: ManagedASRModelSource? {
        if let selectedSourceID, let source = modelSources.first(where: { $0.id == selectedSourceID }) {
            return source
        }
        return preferredSource
    }

    private var preferredSource: ManagedASRModelSource? {
        modelSources.first(where: { $0.isRecommended && $0.isDownloadAvailable }) ??
            modelSources.first(where: \.isDownloadAvailable) ??
            modelSources.first
    }

    private var canDownloadSelectedSource: Bool {
        guard !managedState.isBusy else { return false }
        return selectedSource?.isDownloadAvailable == true
    }

    private var modelStatusBadgeText: String {
        switch managedState {
        case .runtimeUnavailable:
            return AppLocalization.localized("运行时不可用")
        case .notInstalled:
            return managedState.statusText
        case .downloading:
            return AppLocalization.localized("下载中")
        case .validating:
            return AppLocalization.localized("校验中")
        case .installed:
            return managedState.statusText
        case .incomplete:
            return AppLocalization.localized("不完整")
        case .failed:
            return AppLocalization.localized("失败")
        }
    }

    private var modelStatusDetail: String? {
        switch managedState {
        case .runtimeUnavailable:
            if hasModelCache {
                return String(
                    format: AppLocalization.localized("模型缓存已存在（%@），但当前本地运行时不可用。"),
                    modelCacheSize
                )
            }
            return AppLocalization.localized("这是应用运行时问题，不需要用户手动安装依赖。")
        case let .downloading(progress):
            return progress.message
        case let .validating(message), let .incomplete(message), let .failed(message):
            return message
        case .notInstalled, .installed:
            return nil
        }
    }

    private var modelSourceHint: String {
        guard let selectedSource else {
            return AppLocalization.localized("请选择模型源后下载。")
        }
        guard selectedSource.isDownloadAvailable else {
            return String(
                format: AppLocalization.localized("%@ 暂无可用的一键下载地址。"),
                selectedSource.displayName
            )
        }
        return String(
            format: AppLocalization.localized("将从 %@ 下载 Voily 支持的 MLX 模型文件。模型约 %@，推理由应用内 MLX Swift 引擎执行。"),
            selectedSource.displayName,
            estimatedDownload
        )
    }

    private var clearCacheTitle: String {
        String(
            format: AppLocalization.localized("清除缓存（%@）"),
            modelCacheSize
        )
    }

    private func selectModelDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.title = AppLocalization.localized("选择已下载的模型文件夹")
        panel.message = AppLocalization.localized("请选择包含 Voily 支持的 SenseVoice MLX 模型文件的文件夹。")
        panel.prompt = AppLocalization.localized("选择")

        guard panel.runModal() == .OK, let selectedURL = panel.url else {
            return
        }
        onImportModel(selectedURL)
    }
}

private struct ModelStatusBadge: View {
    let text: String
    let state: ManagedASRInstallState

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(color.opacity(0.12))
            )
    }

    private var color: Color {
        switch state {
        case .installed:
            return .green
        case .downloading, .validating:
            return .blue
        case .runtimeUnavailable, .incomplete, .failed:
            return .red
        case .notInstalled:
            return .secondary
        }
    }
}

private struct ModelDownloadProgressView: View {
    let progress: ManagedASRDownloadProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: progress.fractionCompleted)
                .progressViewStyle(.linear)

            HStack(spacing: 8) {
                if let byteCountText = progress.byteCountText {
                    Text(byteCountText)
                }

                Spacer()

                if let fractionCompleted = progress.fractionCompleted {
                    Text(fractionCompleted, format: .percent.precision(.fractionLength(0)))
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
    }
}

private struct ModelSourceButtonContent: View {
    let source: ManagedASRModelSource
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(source.displayName)
                    .font(.system(size: 13, weight: .semibold))

                if source.isRecommended {
                    TagBadge(text: AppLocalization.localized("推荐"))
                }

                if !source.isDownloadAvailable {
                    TagBadge(text: AppLocalization.localized("待配置"))
                }
            }

            Text(source.subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isSelected ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .opacity(source.isDownloadAvailable ? 1 : 0.72)
    }
}

private struct CloudProviderFields: View {
    let provider: ASRProvider
    @Binding var config: ASRProviderConfig
    let modelPlaceholder: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsFormField(title: provider.cloudBaseURLTitle) {
                TextField(provider.cloudBaseURLPlaceholder, text: $config.baseURL)
                    .textFieldStyle(.roundedBorder)
            }

            if provider == .doubaoStreaming {
                SettingsFormField(title: "App ID") {
                    TextField(AppLocalization.localized("填写火山控制台中的 App ID"), text: $config.appID)
                        .textFieldStyle(.roundedBorder)
                }
            }

            SettingsFormField(title: provider.cloudAPIKeyTitle) {
                APIKeyField(text: $config.apiKey)
            }

            SettingsFormField(title: provider.cloudModelTitle) {
                TextField(modelPlaceholder, text: $config.model)
                    .textFieldStyle(.roundedBorder)
            }

            if provider == .qwenASR {
                Text(AppLocalization.localized("北京区：wss://dashscope.aliyuncs.com/api-ws/v1/realtime\n国际区：wss://dashscope-intl.aliyuncs.com/api-ws/v1/realtime"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if provider == .funASR {
                Text(AppLocalization.localized("推荐地址：wss://dashscope.aliyuncs.com/api-ws/v1/inference\n模型示例：fun-asr-realtime\n音频要求：16k PCM 单声道流式输入。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if provider == .stepfunASR {
                Text(AppLocalization.localized("推荐地址：wss://api.stepfun.com/v1/realtime/asr/stream\n模型示例：step-asr-1.1-stream\n当前只支持中文或英文。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if provider == .doubaoStreaming {
                Text(AppLocalization.localized("推荐地址：wss://openspeech.bytedance.com/api/v3/sauc/bigmodel_async\nResource ID 示例：volc.seedasr.sauc.duration（小时版）\nResource ID 示例：volc.seedasr.sauc.concurrent（并发版）"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct TextRefinementProviderFields: View {
    let provider: TextRefinementProvider
    @Binding var config: TextRefinementProviderConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsFormField(title: "API Base URL") {
                TextField(baseURLPlaceholder, text: $config.baseURL)
                    .textFieldStyle(.roundedBorder)
            }

            SettingsFormField(title: "API Key") {
                APIKeyField(text: $config.apiKey)
            }

            SettingsFormField(title: "Model") {
                TextField(modelPlaceholder, text: $config.model)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private var baseURLPlaceholder: String {
        switch provider {
        case .deepSeek:
            return "https://api.deepseek.com"
        case .dashScope:
            return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .volcengine:
            return "https://ark.cn-beijing.volces.com/api/v3"
        case .minimax:
            return "https://api.minimax.io/v1"
        case .kimi:
            return "https://api.moonshot.cn/v1"
        case .zhipu:
            return "https://open.bigmodel.cn/api/paas/v4"
        }
    }

    private var modelPlaceholder: String {
        switch provider {
        case .deepSeek:
            return "deepseek-v4-flash"
        case .dashScope:
            return "qwen-plus"
        case .volcengine:
            return "doubao-1.5-pro"
        case .minimax:
            return "MiniMax-M2.5"
        case .kimi:
            return "kimi-k2.5"
        case .zhipu:
            return "glm-4.7-flash"
        }
    }
}

private struct APIKeyField: View {
    @Binding var text: String
    @State private var isRevealed = false
    @FocusState private var focusedField: FocusedField?

    private enum FocusedField {
        case concealed
        case revealed
    }

    var body: some View {
        HStack(spacing: 10) {
            if isRevealed {
                TextField("sk-...", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .revealed)
            } else {
                SecureField("sk-...", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .concealed)
            }

            Button {
                isRevealed.toggle()
            } label: {
                Image(systemName: isRevealed ? "eye.slash" : "eye")
                    .font(.system(size: 14, weight: .medium))
            }
            .buttonStyle(.borderless)
            .help(AppLocalization.localized(isRevealed ? "隐藏 API Key" : "显示 API Key"))
        }
        .onChange(of: isRevealed) { _, newValue in
            focusedField = newValue ? .revealed : .concealed
        }
    }
}

private struct GlossarySettingsPage: View {
    @Bindable var settings: AppSettings

    @State private var draftCustomTerm: String = ""
    @State private var statusMessage: String = ""

    private let presetColumns = [
        GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 12, alignment: .top)
    ]

    private let tagColumns = [
        GridItem(.adaptive(minimum: 140, maximum: 240), spacing: 10, alignment: .leading)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SettingsCard(title: AppLocalization.localized("默认术语包"), subtitle: AppLocalization.localized("按行业和场景启用内置词库，点击即可切换")) {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(GlossaryPresetDefinition.categories) { category in
                            VStack(alignment: .leading, spacing: 12) {
                                SectionTitle(title: category.title)

                                LazyVGrid(columns: presetColumns, spacing: 12) {
                                    ForEach(category.presets) { preset in
                                        GlossaryPresetToggleCard(
                                            preset: preset,
                                            isEnabled: settings.enabledGlossaryPresetIDs.contains(preset.id),
                                            onToggle: { togglePreset(preset.id, name: localizedFullTitle(for: preset)) }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                SettingsCard(title: AppLocalization.localized("自定义词条"), subtitle: AppLocalization.localized("输入一个标准写法，回车或点击按钮即可添加")) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            TextField(AppLocalization.localized("例如：Whisper、DeepSeek、SwiftUI"), text: $draftCustomTerm)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(addCustomTerm)

                            Button(AppLocalization.localized("添加"), action: addCustomTerm)
                                .keyboardShortcut(.defaultAction)
                                .disabled(draftCustomTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        if settings.customGlossaryTerms.isEmpty {
                            Text(AppLocalization.localized("还没有自定义词条。可以补充产品名、缩写、人名或团队内部固定术语。"))
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        } else {
                            LazyVGrid(columns: tagColumns, spacing: 10) {
                                ForEach(settings.customGlossaryTerms, id: \.self) { term in
                                    EditableGlossaryTag(text: term) {
                                        settings.removeCustomGlossaryTerm(term)
                                        statusMessage = String(
                                            format: AppLocalization.localized("已删除自定义词条：%@"),
                                            term
                                        )
                                    }
                                }
                            }
                        }

                        HStack(spacing: 12) {
                            Button(AppLocalization.localized("清空自定义词条")) {
                                settings.clearCustomGlossaryTerms()
                                statusMessage = AppLocalization.localized("自定义词条已清空。")
                            }
                            .disabled(settings.customGlossaryTerms.isEmpty)

                            Text(statusMessage.isEmpty ? customGlossaryCountStatus : statusMessage)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                SettingsCard(title: AppLocalization.localized("最终生效词库"), subtitle: AppLocalization.localized("Fun-ASR 会优先将这里同步为热词词表；开启文本润色后，LLM 也会继续参考这些标准写法")) {
                    if settings.effectiveGlossarySections.isEmpty {
                        Text(AppLocalization.localized("还没有启用任何术语包或自定义词条。"))
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(spacing: 12) {
                                TagBadge(text: String(format: AppLocalization.localized("共 %@ 条"), "\(settings.effectiveGlossaryItems.count)"))
                                TagBadge(text: String(format: AppLocalization.localized("默认包 %@ 个"), "\(settings.enabledGlossaryPresetIDs.count)"))
                                if !settings.customGlossaryTerms.isEmpty {
                                    TagBadge(text: String(format: AppLocalization.localized("自定义 %@ 条"), "\(settings.customGlossaryTerms.count)"))
                                }
                            }

                            ForEach(settings.effectiveGlossarySections, id: \.title) { section in
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 8) {
                                        Text(localizedSectionTitle(section.title))
                                            .font(.system(size: 14, weight: .semibold))

                                        Text(String(format: AppLocalization.localized("%@ 条"), "\(section.items.count)"))
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }

                                    LazyVGrid(columns: tagColumns, spacing: 10) {
                                        ForEach(Array(section.items.prefix(8)), id: \.self) { item in
                                            TagBadge(text: item)
                                        }
                                    }

                                    if section.items.count > 8 {
                                        Text(String(format: AppLocalization.localized("还有 %@ 条未展开"), "\(section.items.count - 8)"))
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }

    private func togglePreset(_ presetID: GlossaryPresetID, name: String) {
        let isCurrentlyEnabled = settings.enabledGlossaryPresetIDs.contains(presetID)
        settings.toggleGlossaryPreset(presetID)
        if isCurrentlyEnabled {
            statusMessage = String(format: AppLocalization.localized("已停用术语包：%@"), name)
        } else {
            statusMessage = String(format: AppLocalization.localized("已启用术语包：%@"), name)
        }
    }

    private func addCustomTerm() {
        let term = draftCustomTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }

        if settings.addCustomGlossaryTerm(term) {
            draftCustomTerm = ""
            statusMessage = String(
                format: AppLocalization.localized("已添加自定义词条：%@"),
                term
            )
        } else {
            statusMessage = AppLocalization.localized("词条已存在或内容为空。")
        }
    }

    private var customGlossaryCountStatus: String {
        String(
            format: AppLocalization.localized("当前共 %@ 条自定义词条。"),
            "\(settings.customGlossaryTerms.count)"
        )
    }

    private func localizedFullTitle(for preset: GlossaryPresetDefinition) -> String {
        let domainTitle = AppLocalization.localized(preset.domainTitle)
        guard let sceneTitle = preset.sceneTitle else {
            return domainTitle
        }

        return String(
            format: AppLocalization.localized("%@-%@"),
            domainTitle,
            AppLocalization.localized(sceneTitle)
        )
    }

    private func localizedSectionTitle(_ title: String) -> String {
        let parts = title.split(separator: "-", maxSplits: 1).map(String.init)
        guard parts.count == 2 else {
            return AppLocalization.localized(title)
        }

        return String(
            format: AppLocalization.localized("%@-%@"),
            AppLocalization.localized(parts[0]),
            AppLocalization.localized(parts[1])
        )
    }
}

private struct GeneralSettingsPage: View {
    @Bindable var settings: AppSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SettingsCard(title: AppLocalization.localized("界面语言"), subtitle: AppLocalization.localized("选择 Voily 的界面显示语言")) {
                    VStack(alignment: .leading, spacing: 14) {
                        Picker(AppLocalization.localized("界面语言"), selection: $settings.appInterfaceLanguage) {
                            ForEach(AppInterfaceLanguage.allCases) { language in
                                Text(language.displayName).tag(language)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()

                        Text(AppLocalization.localized("界面会立即按所选语言更新。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                AppAppearanceSettingsCard(settings: settings)

                SettingsCard(title: AppLocalization.localized("诊断与隐私"), subtitle: AppLocalization.localized("帮助定位录音链路问题")) {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(AppLocalization.localized("匿名诊断分析"), isOn: $settings.anonymousDiagnosticsEnabled)
                            .toggleStyle(.switch)

                        Text(AppLocalization.localized("默认关闭；开启后仅发送匿名结构化事件和分桶状态，用于分析录音链路是否卡在权限、麦克风输入、ASR 或文本注入；不会发送音频、转写文本、剪贴板内容、API key 或设备 UID。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                SettingsCard(title: AppLocalization.localized("通用说明"), subtitle: AppLocalization.localized("设置窗口的基础使用说明")) {
                    VStack(alignment: .leading, spacing: 12) {
                        GeneralSettingNoteRow(
                            title: AppLocalization.localized("打开方式"),
                            detail: AppLocalization.localized("点击 menu bar 中的 Voily 可以随时回到当前设置窗口。")
                        )

                        GeneralSettingNoteRow(
                            title: AppLocalization.localized("快捷操作"),
                            detail: settings.triggerKey.summary
                        )
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }
}

private struct AppAppearanceSettingsCard: View {
    @Bindable var settings: AppSettings

    var body: some View {
        SettingsCard(title: AppLocalization.localized("App 外观"), subtitle: AppLocalization.localized("控制 Dock 与 menu bar 的展示方式")) {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(AppLocalization.localized("显示 Dock 图标"), isOn: $settings.dockIconVisible)
                    .toggleStyle(.switch)

                if settings.isEasterEggUnlocked {
                    SettingsFormField(title: AppLocalization.localized("App 图标")) {
                        AppIconSelector(selection: $settings.selectedAppIconVariant)
                    }

                    Text(AppLocalization.localized("图标切换会立即作用到当前运行中的 App。"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Text(AppLocalization.localized("关闭后会隐藏 Dock 图标，仅保留 menu bar 入口；切换会立即生效。"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct InputSettingsPage: View {
    @Bindable var settings: AppSettings
    let permissionActions: SettingsPermissionActions
    let loadInputDevices: () -> [AudioInputDevice]

    @State private var availableInputDevices: [AudioInputDevice] = []
    @State private var deviceMonitor = AudioInputDeviceMonitor()

    init(
        settings: AppSettings,
        permissionActions: SettingsPermissionActions = .preview(),
        loadInputDevices: @escaping () -> [AudioInputDevice] = { AudioInputDeviceCatalog().availableInputDevices() }
    ) {
        self.settings = settings
        self.permissionActions = permissionActions
        self.loadInputDevices = loadInputDevices
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SettingsPermissionCard(actions: permissionActions)

                SettingsCard(title: AppLocalization.localized("输入语言"), subtitle: AppLocalization.localized("普通听写默认使用这里选择的语言")) {
                    VStack(alignment: .leading, spacing: 14) {
                        Picker(AppLocalization.localized("输入语言"), selection: $settings.selectedLanguage) {
                            ForEach(SupportedLanguage.allCases) { language in
                                Text(language.displayName).tag(language)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()

                        Text(AppLocalization.localized("快捷翻译仍固定使用简体中文作为输入语言。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                MicrophoneInputSettingsCard(
                    preferredMicrophoneUID: $settings.preferredMicrophoneUID,
                    availableDevices: availableInputDevices,
                    onRefresh: reloadInputDevices
                )

                SettingsCard(title: AppLocalization.localized("触发键"), subtitle: AppLocalization.localized("选择用于语音输入的触发键，交互固定为单击听写、长按翻译")) {
                    VStack(alignment: .leading, spacing: 14) {
                        SettingsFormField(title: AppLocalization.localized("用于触发语音输入的按键")) {
                            Picker(AppLocalization.localized("触发键"), selection: $settings.triggerKey) {
                                ForEach(TriggerKey.allCases) { triggerKey in
                                    Text(triggerKey.displayName).tag(triggerKey)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }

                        Text(settings.triggerKey.summary)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)

                        Text(AppLocalization.localized("快捷翻译开始后可松手，结束方式保持现在的确认/取消交互。选择右 Command 时，仅单独点击或长按会生效，不会覆盖系统组合键。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                SettingsCard(title: AppLocalization.localized("系统输出"), subtitle: AppLocalization.localized("控制语音任务期间对系统输出声音的处理")) {
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle(AppLocalization.localized("语音输入时自动静音系统输出，结束后恢复"), isOn: $settings.interruptSystemMediaPlayback)
                            .toggleStyle(.switch)

                        Text(AppLocalization.localized("统一作用于普通听写和快捷翻译。Voily 会在任务开始时临时静音当前默认输出设备，并在会话结束时恢复；如果你中途切换了输出设备，则不会改动新的设备。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .onAppear {
            reloadInputDevices()
            deviceMonitor.start(onChange: reloadInputDevices)
        }
        .onDisappear {
            deviceMonitor.stop()
        }
    }

    private func reloadInputDevices() {
        availableInputDevices = loadInputDevices()
    }
}

private struct AboutSettingsPage: View {
    let settings: AppSettings
    let appUpdater: AppUpdater
    let permissionActions: SettingsPermissionActions

    @State private var feedbackSheetPayload: DiagnosticFeedbackSheetPayload?
    @State private var feedbackStatusText: String?
    @State private var feedbackPreparationTask: Task<Void, Never>?
    @State private var isPreparingFeedbackReport = false

    var body: some View {
        let versionInfo = appUpdater.versionInfo

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SettingsCard(title: versionInfo.displayName, subtitle: AppLocalization.localized("开源 macOS 听写应用")) {
                    HStack(alignment: .center, spacing: 18) {
                        AppAboutIcon()
                            .frame(width: 72, height: 72)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(versionInfo.versionSummary)
                                .font(.system(size: 24, weight: .semibold))

                            Text(AppLocalization.localized("按一下触发键开始录音，再按一下停止转写，自动粘贴到光标位置。"))
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 16)
                    }
                }

                SettingsCard(title: AppLocalization.localized("版本信息"), subtitle: AppLocalization.localized("用于诊断、反馈和发布验证")) {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsInfoRow(label: AppLocalization.localized("版本"), value: versionInfo.shortVersion)
                        SettingsInfoRow(label: AppLocalization.localized("构建"), value: versionInfo.buildNumber.isEmpty ? "-" : versionInfo.buildNumber)
                        SettingsInfoRow(
                            label: AppLocalization.localized("更新检查"),
                            value: appUpdater.isUpdateCheckConfigured ? AppLocalization.localized("已配置") : AppLocalization.localized("未配置")
                        )
                    }
                }

                SettingsCard(title: AppLocalization.localized("发送反馈"), subtitle: AppLocalization.localized("生成一份可审阅的 GitHub issue 诊断报告")) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(AppLocalization.localized("报告会默认包含版本、系统、权限、关键设置、麦克风类型和最近诊断事件；涉及设备或音量的诊断字段会做脱敏或分桶处理，不会包含音频、转写文本、剪贴板内容、API key 或设备 UID。"))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Button {
                            prepareFeedbackReport()
                        } label: {
                            Label(AppLocalization.localized("发送反馈…"), systemImage: "ladybug")
                        }
                        .controlSize(.regular)
                        .disabled(isPreparingFeedbackReport)
                    }
                }

                SettingsCard(title: AppLocalization.localized("软件更新"), subtitle: AppLocalization.localized("手动检查 Voily 是否有可用新版本")) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(updateStatusDescription)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Button(AppLocalization.localized("检查更新…")) {
                            appUpdater.checkForUpdates()
                        }
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .onDisappear {
            feedbackPreparationTask?.cancel()
            feedbackPreparationTask = nil
            isPreparingFeedbackReport = false
        }
        .sheet(item: $feedbackSheetPayload) { payload in
            DiagnosticFeedbackPreviewSheet(
                payload: payload,
                statusText: $feedbackStatusText,
                onCopyMarkdown: copyFeedbackReportMarkdown,
                onShowAttachment: showFeedbackReportAttachment,
                onOpenGitHub: openFeedbackReportGitHubIssue,
                onClose: dismissFeedbackReport
            )
        }
    }

    private var updateStatusDescription: String {
        if appUpdater.isUpdateCheckConfigured {
            return AppLocalization.localized("会通过 Sparkle 检查 GitHub Release appcast。")
        }

        return AppLocalization.localized("当前构建没有可用的 Sparkle 配置，点击检查更新会显示配置提示。")
    }

    private func prepareFeedbackReport() {
        guard !isPreparingFeedbackReport else { return }

        DiagnosticEventStore.shared.record(
            category: "Feedback",
            message: "feedback_report_prepared"
        )

        isPreparingFeedbackReport = true
        feedbackPreparationTask?.cancel()

        let preparer = DiagnosticFeedbackReportPreparer()
        let settingsSnapshot = DiagnosticFeedbackSettingsSnapshot(settings: settings)
        let versionInfo = appUpdater.versionInfo
        let updateCheckConfigured = appUpdater.isUpdateCheckConfigured
        let permissionSnapshot = permissionActions.loadSnapshot()
        let recentEvents = DiagnosticEventStore.shared.recentEvents()

        feedbackPreparationTask = Task { @MainActor in
            let preparation = await preparer.prepare(
                settingsSnapshot: settingsSnapshot,
                versionInfo: versionInfo,
                updateCheckConfigured: updateCheckConfigured,
                permissionSnapshot: permissionSnapshot,
                recentEvents: recentEvents
            )

            guard !Task.isCancelled else {
                isPreparingFeedbackReport = false
                feedbackPreparationTask = nil
                return
            }

            if let fileURL = preparation.reportFileURL {
                DiagnosticEventStore.shared.record(
                    category: "Feedback",
                    message: "feedback_report_file_created",
                    metadata: ["filename": fileURL.lastPathComponent]
                )
            } else if let fileWriteErrorType = preparation.fileWriteErrorType {
                DiagnosticEventStore.shared.record(
                    severity: .warning,
                    category: "Feedback",
                    message: "feedback_report_file_failed",
                    metadata: ["errorType": fileWriteErrorType]
                )
            }

            feedbackStatusText = nil
            feedbackSheetPayload = DiagnosticFeedbackSheetPayload(
                context: preparation.context,
                markdown: preparation.markdown,
                reportFileURL: preparation.reportFileURL
            )
            isPreparingFeedbackReport = false
            feedbackPreparationTask = nil
        }
    }

    private func copyFeedbackReportMarkdown() {
        guard let feedbackSheetPayload else { return }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(feedbackSheetPayload.markdown, forType: .string)

        DiagnosticEventStore.shared.record(
            category: "Feedback",
            message: "feedback_report_markdown_copied"
        )

        feedbackStatusText = AppLocalization.localized("已复制 Markdown 报告。")
    }

    private func showFeedbackReportAttachment() {
        guard let reportFileURL = feedbackSheetPayload?.reportFileURL else {
            feedbackStatusText = AppLocalization.localized("诊断文件生成失败。")
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([reportFileURL])
        DiagnosticEventStore.shared.record(
            category: "Feedback",
            message: "feedback_report_file_revealed"
        )
        feedbackStatusText = AppLocalization.localized("已在 Finder 中显示诊断文件。")
    }

    private func openFeedbackReportGitHubIssue() {
        guard let feedbackSheetPayload else { return }

        if let url = DiagnosticFeedbackComposer.makeIssueURL(
            attachmentFilename: feedbackSheetPayload.reportFileURL?.lastPathComponent
        ) {
            NSWorkspace.shared.open(url)
            DiagnosticEventStore.shared.record(
                category: "Feedback",
                message: "feedback_issue_opened"
            )
            feedbackStatusText = AppLocalization.localized("已打开 GitHub 创建 Issue，可将诊断文件拖入附件区域。")
        } else {
            DiagnosticEventStore.shared.record(
                severity: .warning,
                category: "Feedback",
                message: "feedback_issue_url_failed"
            )
            feedbackStatusText = AppLocalization.localized("无法打开 GitHub 创建 Issue。")
        }
    }

    private func dismissFeedbackReport() {
        feedbackSheetPayload = nil
        feedbackStatusText = nil
    }
}

struct DiagnosticFeedbackSheetPayload: Identifiable, Equatable {
    let id = UUID()
    let context: DiagnosticReportContext
    let markdown: String
    let reportFileURL: URL?

    init(context: DiagnosticReportContext, markdown: String? = nil, reportFileURL: URL? = nil) {
        self.context = context
        self.markdown = markdown ?? DiagnosticReportFormatter.markdown(for: context)
        self.reportFileURL = reportFileURL
    }

    var preview: DiagnosticReportPreview {
        DiagnosticReportPreview.make(for: context)
    }

    static func == (lhs: DiagnosticFeedbackSheetPayload, rhs: DiagnosticFeedbackSheetPayload) -> Bool {
        lhs.context == rhs.context
            && lhs.markdown == rhs.markdown
            && lhs.reportFileURL == rhs.reportFileURL
    }
}

private struct DiagnosticFeedbackPreviewSheet: View {
    let payload: DiagnosticFeedbackSheetPayload
    @Binding var statusText: String?

    let onCopyMarkdown: () -> Void
    let onShowAttachment: () -> Void
    let onOpenGitHub: () -> Void
    let onClose: () -> Void

    var body: some View {
        let preview = payload.preview

        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(AppLocalization.localized("诊断"))
                        .font(.system(size: 24, weight: .semibold))

                    Text(AppLocalization.localized("只读展示将提交的诊断内容；报告已生成本地 Markdown 附件，GitHub issue 只会带简短说明。"))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 24)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .background(.secondary.opacity(0.12), in: Circle())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(AppLocalization.localized("关闭"))
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    DiagnosticPreviewGeneratedAtRow(value: preview.generatedAt)

                    ForEach(Array(preview.sections.enumerated()), id: \.offset) { _, section in
                        DiagnosticPreviewSectionView(section: section)
                    }

                    DiagnosticPreviewEventsView(events: preview.recentEvents)
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.visible)
            .frame(width: 720, height: 440)
            .textSelection(.enabled)

            HStack(spacing: 12) {
                if let statusText {
                    Text(statusText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    onCopyMarkdown()
                } label: {
                    Label(AppLocalization.localized("复制为 Markdown"), systemImage: "doc.on.doc")
                }

                Button {
                    onShowAttachment()
                } label: {
                    Label(AppLocalization.localized("显示附件"), systemImage: "folder")
                }
                .disabled(payload.reportFileURL == nil)

                Button {
                    onOpenGitHub()
                } label: {
                    Label(AppLocalization.localized("在 GitHub 创建 Issue"), systemImage: "arrow.up.forward.app")
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 768)
    }
}

private struct DiagnosticPreviewGeneratedAtRow: View {
    let value: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "clock")
                .foregroundStyle(.secondary)
                .frame(width: 18)

            Text(AppLocalization.localized("生成时间"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct DiagnosticPreviewSectionView: View {
    let section: DiagnosticReportPreviewSection

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(localizedSectionTitle, systemImage: sectionIcon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(section.rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(row.key)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 150, alignment: .leading)

                        Text(row.value)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private var localizedSectionTitle: String {
        AppLocalization.localized(section.title)
    }

    private var sectionIcon: String {
        DiagnosticPreviewSectionStyle.iconName(for: section.title)
    }
}

enum DiagnosticPreviewSectionStyle {
    static func iconName(for title: String) -> String {
        switch title {
        case "App":
            return "macwindow"
        case "System":
            return "desktopcomputer"
        case "Permissions":
            return "checkmark.shield"
        case "Settings":
            return "slider.horizontal.3"
        case "Microphone":
            return "mic"
        default:
            return "info.circle"
        }
    }
}

private struct DiagnosticPreviewEventsView: View {
    let events: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(AppLocalization.localized("最近诊断事件"), systemImage: "waveform.path.ecg")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                    Text(event)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct AppAboutIcon: View {
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct GeneralSettingNoteRow: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))

            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
    }
}

enum MicrophoneLevelTestStatus {
    case idle
    case listening
    case detected
    case silent
    case unavailable

    var description: String {
        switch self {
        case .idle:
            return AppLocalization.localized("测试当前麦克风，确认说话时是否能收到声音。")
        case .listening:
            return AppLocalization.localized("正在监听麦克风…")
        case .detected:
            return AppLocalization.localized("检测到声音。")
        case .silent:
            return AppLocalization.localized("暂未检测到声音，请检查输入设备或麦克风静音状态。")
        case .unavailable:
            return AppLocalization.localized("无法启动麦克风测试，请检查麦克风权限或设备状态。")
        }
    }

    var color: Color {
        switch self {
        case .idle, .listening:
            return .secondary
        case .detected:
            return .green
        case .silent:
            return .orange
        case .unavailable:
            return .red
        }
    }
}

protocol MicrophoneLevelProbeControlling: AnyObject, Sendable {
    var isRunning: Bool { get }

    func start(inputDeviceUID: String?, onLevel: @escaping (Float) -> Void) throws
    func stop()
}

extension MicrophoneLevelProbe: MicrophoneLevelProbeControlling {}

@MainActor
@Observable
final class MicrophoneLevelTestModel {
    private let levelProbe: any MicrophoneLevelProbeControlling
    private let silenceTimeout: Duration

    private(set) var isTestingLevel = false
    private(set) var microphoneLevel: Float = 0
    private(set) var levelStatus: MicrophoneLevelTestStatus = .idle

    @ObservationIgnored private var silenceDetectionTask: Task<Void, Never>?

    init(
        levelProbe: any MicrophoneLevelProbeControlling = MicrophoneLevelProbe(),
        silenceTimeout: Duration = .seconds(2)
    ) {
        self.levelProbe = levelProbe
        self.silenceTimeout = silenceTimeout
    }

    deinit {
        silenceDetectionTask?.cancel()
        levelProbe.stop()
    }

    func toggle(preferredMicrophoneUID: String?) {
        if isTestingLevel {
            stop()
        } else {
            start(preferredMicrophoneUID: preferredMicrophoneUID)
        }
    }

    func start(preferredMicrophoneUID: String?) {
        stop()
        microphoneLevel = 0
        levelStatus = .listening

        do {
            try levelProbe.start(inputDeviceUID: preferredMicrophoneUID) { [weak self] level in
                Task { @MainActor in
                    guard let self else { return }

                    self.microphoneLevel = level
                    if level >= 0.06 {
                        self.silenceDetectionTask?.cancel()
                        self.levelStatus = .detected
                    }
                }
            }
            isTestingLevel = true
            scheduleSilenceDetection()
        } catch {
            isTestingLevel = false
            microphoneLevel = 0
            levelStatus = .unavailable
        }
    }

    func stop() {
        silenceDetectionTask?.cancel()
        silenceDetectionTask = nil
        levelProbe.stop()
        isTestingLevel = false
        microphoneLevel = 0
        levelStatus = .idle
    }

    private func scheduleSilenceDetection() {
        silenceDetectionTask?.cancel()
        let timeout = silenceTimeout
        silenceDetectionTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }

            await MainActor.run { [weak self] in
                guard let self, self.isTestingLevel else { return }
                if self.microphoneLevel < 0.03 {
                    self.levelStatus = .silent
                }
            }
        }
    }
}

private struct MicrophoneInputSettingsCard: View {
    @Binding var preferredMicrophoneUID: String?

    let availableDevices: [AudioInputDevice]
    let onRefresh: () -> Void

    private let catalog = AudioInputDeviceCatalog()
    @State private var levelTestModel = MicrophoneLevelTestModel()

    private var isPreferredDeviceMissing: Bool {
        guard let preferredMicrophoneUID else { return false }
        return !availableDevices.contains(where: { $0.uid == preferredMicrophoneUID })
    }

    private var automaticallySelectedDevice: AudioInputDevice? {
        catalog.automaticallySelectedInputDevice(from: availableDevices)
    }

    private var selectedDeviceDescription: String {
        if let preferredMicrophoneUID,
           let device = availableDevices.first(where: { $0.uid == preferredMicrophoneUID }) {
            return String(
                format: AppLocalization.localized("当前使用 %@，普通听写和快捷翻译都会立即生效。"),
                device.name
            )
        }

        if let automaticallySelectedDevice {
            return String(
                format: AppLocalization.localized("当前自动选择 %@。优先级为 USB > 内置麦克风 > 蓝牙，普通听写和快捷翻译都会立即生效。"),
                automaticallySelectedDevice.name
            )
        }

        return AppLocalization.localized("当前自动选择可用输入设备。优先级为 USB > 内置麦克风 > 蓝牙，普通听写和快捷翻译都会立即生效。")
    }

    private var automaticSelectionLabel: String {
        if let automaticallySelectedDevice {
            return String(
                format: AppLocalization.localized("自动选择（当前会用 %@）"),
                automaticallySelectedDevice.name
            )
        }
        return AppLocalization.localized("自动选择")
    }

    var body: some View {
        SettingsCard(title: AppLocalization.localized("麦克风输入"), subtitle: AppLocalization.localized("为所有录音场景选择统一的输入设备")) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    Picker(AppLocalization.localized("麦克风输入"), selection: $preferredMicrophoneUID) {
                        Text(automaticSelectionLabel)
                            .tag(nil as String?)

                        ForEach(availableDevices) { device in
                            Text(deviceLabel(for: device))
                                .tag(Optional(device.uid))
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()

                    Spacer(minLength: 12)

                    Button(AppLocalization.localized("重新扫描"), action: onRefresh)
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(selectedDeviceDescription)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                if isPreferredDeviceMissing {
                    Text(AppLocalization.localized("当前设备不可用，录音时将回退到自动选择规则。重新接回设备后会继续命中这个选择。"))
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Label(AppLocalization.localized("麦克风音量测试"), systemImage: "waveform")
                            .font(.system(size: 13, weight: .semibold))

                        Spacer(minLength: 12)

                        Button(AppLocalization.localized(levelTestModel.isTestingLevel ? "停止测试" : "测试麦克风")) {
                            toggleLevelTest()
                        }
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 10) {
                        MicrophoneLevelMeterView(level: levelTestModel.microphoneLevel)

                        Text(String(format: "%d%%", Int((levelTestModel.microphoneLevel * 100).rounded())))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .trailing)

                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(levelTestModel.levelStatus.description)
                        .font(.system(size: 12))
                        .foregroundStyle(levelTestModel.levelStatus.color)
                }
            }
        }
        .onChange(of: preferredMicrophoneUID) { _, _ in
            levelTestModel.stop()
        }
        .onDisappear {
            levelTestModel.stop()
        }
    }

    private func deviceLabel(for device: AudioInputDevice) -> String {
        if automaticallySelectedDevice?.uid == device.uid {
            return String(format: AppLocalization.localized("%@（自动优先）"), device.name)
        }
        if device.isDefault {
            return String(format: AppLocalization.localized("%@（系统默认）"), device.name)
        }
        return device.name
    }

    private func toggleLevelTest() {
        levelTestModel.toggle(preferredMicrophoneUID: preferredMicrophoneUID)
    }
}

enum MicrophoneLevelMeterStyle {
    static let width: CGFloat = 260
    static let height: CGFloat = 8
    static let fillColor = Color.green
}

private struct MicrophoneLevelMeterView: View {
    let level: Float

    private var clampedLevel: CGFloat {
        min(max(CGFloat(level), 0), 1)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.18))

                Capsule()
                    .fill(MicrophoneLevelMeterStyle.fillColor)
                    .frame(width: geometry.size.width * clampedLevel)
            }
        }
        .frame(width: MicrophoneLevelMeterStyle.width, height: MicrophoneLevelMeterStyle.height)
        .accessibilityLabel(Text(AppLocalization.localized("麦克风音量")))
        .accessibilityValue(Text(String(format: "%d%%", Int((level * 100).rounded()))))
    }
}

private struct GlossaryPresetToggleCard: View {
    let preset: GlossaryPresetDefinition
    let isEnabled: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(AppLocalization.localized(preset.title))
                            .font(.system(size: 15, weight: .semibold))

                        Text(String(format: AppLocalization.localized("%@ 条标准写法"), "\(preset.itemCount)"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary.opacity(0.5))
                }

                Text(preset.terms.prefix(3).joined(separator: "、"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isEnabled ? Color.accentColor.opacity(0.08) : Color(nsColor: .windowBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isEnabled ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct EditableGlossaryTag: View {
    let text: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)

            Spacer(minLength: 0)

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .background(
                        Circle()
                            .fill(Color.primary.opacity(0.08))
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

struct SettingsCard<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))

                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

private struct SettingsFormField<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            content
        }
    }
}

private struct SettingsInfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .font(.system(size: 13))
    }
}

private struct SettingsBullet: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(Color.accentColor)
                .frame(width: 6, height: 6)
                .padding(.top, 6)

            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
        }
    }
}

@MainActor
enum SettingsPreviewData {
    static func configuredSettings() -> AppSettings {
        let suiteName = "Voily.SettingsPreview.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settings = AppSettings(defaults: defaults)
        settings.selectedLanguage = .simplifiedChinese
        settings.selectedASRProvider = .doubaoStreaming
        settings.selectedTextProvider = .deepSeek
        settings.textRefinementEnabled = true
        settings.setEnabledDictationSkills([.removeFillers, .formalize])
        settings.setASRConfig(
            ASRProviderConfig(
                executablePath: "",
                modelPath: "",
                additionalArguments: "",
                baseURL: "wss://openspeech.bytedance.com/api/v3/sauc/bigmodel_async",
                apiKey: "volc-asr-key",
                model: "volc.seedasr.sauc.duration",
                appID: "doubao-preview-app"
            ),
            for: .doubaoStreaming
        )
        settings.setASRConfig(
            ASRProviderConfig(
                executablePath: "/opt/models/sensevoice",
                modelPath: "/opt/models/sensevoice-small",
                additionalArguments: "--vad true",
                baseURL: "",
                apiKey: "",
                model: "",
                appID: ""
            ),
            for: .senseVoice
        )
        settings.setTextRefinementConfig(
            TextRefinementProviderConfig(
                baseURL: "https://api.deepseek.com",
                apiKey: "sk-preview-123456",
                model: "deepseek-v4-flash"
            ),
            for: .deepSeek
        )
        settings.setTextRefinementConfig(
            TextRefinementProviderConfig(
                baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
                apiKey: "dashscope-preview-key",
                model: "qwen-plus"
            ),
            for: .dashScope
        )
        settings.setGlossaryState(
            enabledPresetIDs: [.internetDevelopment, .medical],
            customTerms: [
                "Voily",
                "DeepSeek",
                "SenseVoice",
            ]
        )
        return settings
    }

    static func configuredSettings(preferredMicrophoneUID: String?) -> AppSettings {
        let settings = configuredSettings()
        settings.preferredMicrophoneUID = preferredMicrophoneUID
        return settings
    }

    static func emptySettings() -> AppSettings {
        let suiteName = "Voily.SettingsPreview.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return AppSettings(defaults: defaults)
    }

    static let sampleAudioInputDevices: [AudioInputDevice] = [
        AudioInputDevice(
            uid: "usb-audio-interface",
            name: "Shure MV7",
            isDefault: false,
            transport: .usb
        ),
        AudioInputDevice(
            uid: "BuiltInMicrophoneDevice",
            name: "MacBook Pro Microphone",
            isDefault: true,
            transport: .builtIn
        ),
        AudioInputDevice(
            uid: "airpods-mic",
            name: "AirPods Pro Microphone",
            isDefault: false,
            transport: .bluetooth
        ),
    ]

    static func populatedUsageStore() -> UsageStore {
        let store = UsageStore(databasePath: ":memory:")
        let now = Date()
        for dayOffset in stride(from: -55, through: 0, by: 1) {
            let sessionCount = dayOffset == 0 ? 3 : abs(dayOffset % 4)
            for index in 0..<sessionCount {
                let baseDate = Calendar.autoupdatingCurrent.date(byAdding: .day, value: dayOffset, to: now) ?? now
                let endDate = Calendar.autoupdatingCurrent.date(bySettingHour: 9 + (index * 2), minute: 20, second: 0, of: baseDate) ?? baseDate
                let startedAt = endDate.addingTimeInterval(TimeInterval(-(35 + (index * 20))))
                let sessionID = store.recordSession(
                    VoiceInputSessionDraft(
                        startedAt: startedAt,
                        endedAt: endDate,
                        languageCode: SupportedLanguage.simplifiedChinese.rawValue,
                        recognizedText: "Recognized text \(dayOffset)-\(index)",
                        finalText: "Preview history item \(index + 1), showing the dashboard history list and copy behavior.",
                        refinementApplied: index % 2 == 0,
                        asrProvider: index % 2 == 0 ? ASRProvider.senseVoice.rawValue : ASRProvider.doubaoStreaming.rawValue,
                        asrSource: index % 2 == 0 ? "local" : "system-speech",
                        recognitionTotalMs: 320 + (index * 180),
                        recognitionEngineMs: 280 + (index * 160),
                        recognitionFirstPartialMs: index % 2 == 0 ? 140 + (index * 40) : nil,
                        recognitionPartialCount: index % 2 == 0 ? 3 + index : 0
                    ),
                    now: now
                )
                if let sessionID {
                    store.markInjectionResult(sessionID: sessionID, succeeded: index % 3 != 0, now: now)
                }
            }
        }
        return store
    }
}

private extension ASRProvider {
    var providerSummary: String {
        switch self {
        case .senseVoice:
            return AppLocalization.localized("本地常驻识别，偏向中文输入。")
        case .doubaoStreaming:
            return AppLocalization.localized("豆包大模型流式识别，适合低延迟输入。")
        case .funASR:
            return AppLocalization.localized("通义实验室流式识别，偏中文听写和方言口音场景。")
        case .qwenASR:
            return AppLocalization.localized("阿里云实时识别，支持流式返回。")
        case .stepfunASR:
            return AppLocalization.localized("跃阶星辰流式识别，当前按官方文档只接中文/英文。")
        }
    }

    var logoAssetName: String {
        switch self {
        case .senseVoice:
            return "bailian"
        case .doubaoStreaming:
            return "doubao"
        case .funASR:
            return "bailian"
        case .qwenASR:
            return "bailian"
        case .stepfunASR:
            return "stepfun"
        }
    }

    var logoFallbackText: String? {
        switch self {
        case .senseVoice:
            return "SV"
        case .doubaoStreaming:
            return "DB"
        case .funASR:
            return "FA"
        case .qwenASR:
            return "QW"
        case .stepfunASR:
            return "SF"
        }
    }

    var defaultModelPlaceholder: String {
        switch self {
        case .senseVoice:
            return "SenseVoice Small"
        case .doubaoStreaming:
            return "volc.seedasr.sauc.duration"
        case .funASR:
            return "fun-asr-realtime"
        case .qwenASR:
            return "qwen3-asr-flash-realtime"
        case .stepfunASR:
            return "step-asr-1.1-stream"
        }
    }

    var cloudBaseURLPlaceholder: String {
        switch self {
        case .doubaoStreaming:
            return "wss://openspeech.bytedance.com/api/v3/sauc/bigmodel_async"
        case .funASR:
            return "wss://dashscope.aliyuncs.com/api-ws/v1/inference"
        case .qwenASR:
            return "wss://dashscope.aliyuncs.com/api-ws/v1/realtime"
        case .stepfunASR:
            return "wss://api.stepfun.com/v1/realtime/asr/stream"
        case .senseVoice:
            return ""
        }
    }

    var cloudBaseURLTitle: String {
        "WebSocket URL"
    }

    var cloudAPIKeyTitle: String {
        switch self {
        case .doubaoStreaming:
            return "Token"
        case .funASR, .qwenASR, .stepfunASR:
            return "API Key"
        case .senseVoice:
            return ""
        }
    }

    var cloudModelTitle: String {
        switch self {
        case .doubaoStreaming:
            return "Resource ID"
        case .funASR, .qwenASR, .stepfunASR:
            return "Model"
        case .senseVoice:
            return ""
        }
    }

    var cloudStatusText: String {
        switch self {
        case .funASR:
            return AppLocalization.localized("云端流式 provider 会直接建立 Fun-ASR WebSocket 会话，按需同步词库热词，并发送 16k PCM 音频。")
        case .qwenASR:
            return AppLocalization.localized("云端流式 provider 会直接建立阿里云实时 ASR WebSocket 会话。")
        case .doubaoStreaming:
            return AppLocalization.localized("云端流式 provider 会直接建立豆包大模型流式识别 WebSocket 会话。")
        case .stepfunASR:
            return AppLocalization.localized("云端流式 provider 会直接建立跃阶星辰实时 ASR WebSocket 会话。")
        case .senseVoice:
            return AppLocalization.localized("运行时随应用提供；这里仅管理大模型缓存。")
        }
    }

    func modelSummary(using config: ASRProviderConfig) -> String {
        switch category {
        case .local:
            let path = config.modelPath.trimmingCharacters(in: .whitespacesAndNewlines)
            return path.isEmpty ? displayName : URL(fileURLWithPath: path).lastPathComponent
        case .cloud:
            let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
            return model.isEmpty ? displayName : model
        }
    }
}

private extension TextRefinementProvider {
    var providerSummary: String {
        switch self {
        case .deepSeek:
            return AppLocalization.localized("速度优先，适合文本纠错和保守润色。")
        case .dashScope:
            return AppLocalization.localized("阿里云百炼通道，便于后续扩展 Qwen 系列。")
        case .volcengine:
            return AppLocalization.localized("火山引擎通道，适合后续接入豆包大模型。")
        case .minimax:
            return AppLocalization.localized("MiniMax OpenAI 兼容通道，适合低成本文本处理。")
        case .kimi:
            return AppLocalization.localized("Kimi OpenAI 兼容通道，适合中文文本纠错。")
        case .zhipu:
            return AppLocalization.localized("智谱 OpenAI 兼容通道，便于接入 GLM 系列。")
        }
    }

    var logoAssetName: String {
        switch self {
        case .deepSeek:
            return "deepseek"
        case .dashScope:
            return "bailian"
        case .volcengine:
            return "volcengine"
        case .minimax:
            return "minimax"
        case .kimi:
            return "kimi"
        case .zhipu:
            return "zhipu"
        }
    }

    var logoFallbackText: String? {
        switch self {
        case .deepSeek:
            return "DS"
        case .dashScope:
            return "BL"
        case .volcengine:
            return "VC"
        case .minimax:
            return "MM"
        case .kimi:
            return "Ki"
        case .zhipu:
            return "ZP"
        }
    }

    func modelSummary(using config: TextRefinementProviderConfig) -> String {
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.isEmpty ? displayName : model
    }
}

#Preview("Settings Home") {
    DashboardHomePage(usageStore: SettingsPreviewData.populatedUsageStore())
        .frame(width: 760, height: 700)
}

#Preview("Settings Model") {
    ModelSettingsPage(
        settings: SettingsPreviewData.configuredSettings(),
        llmService: LLMRefinementService(),
        asrConnectionTester: ASRConnectionTester.live(),
        managedASRModels: ManagedASRModelStore()
    )
    .frame(width: 1120, height: 760)
}

#Preview("Settings Glossary") {
    GlossarySettingsPage(settings: SettingsPreviewData.configuredSettings())
        .frame(width: 760, height: 700)
}

#Preview("Settings General") {
    GeneralSettingsPage(settings: SettingsPreviewData.configuredSettings())
        .frame(width: 760, height: 700)
}

#Preview("Settings Input") {
    ScrollView {
        VStack(alignment: .leading, spacing: 20) {
            MicrophoneInputSettingsCard(
                preferredMicrophoneUID: .constant(nil),
                availableDevices: SettingsPreviewData.sampleAudioInputDevices,
                onRefresh: {}
            )

            MicrophoneInputSettingsCard(
                preferredMicrophoneUID: .constant("BuiltInMicrophoneDevice"),
                availableDevices: SettingsPreviewData.sampleAudioInputDevices,
                onRefresh: {}
            )

            MicrophoneInputSettingsCard(
                preferredMicrophoneUID: .constant("usb-audio-interface"),
                availableDevices: SettingsPreviewData.sampleAudioInputDevices,
                onRefresh: {}
            )

            MicrophoneInputSettingsCard(
                preferredMicrophoneUID: .constant("missing-microphone"),
                availableDevices: SettingsPreviewData.sampleAudioInputDevices,
                onRefresh: {}
            )
        }
        .padding(28)
    }
    .frame(width: 760, height: 760)
}

#Preview("Settings About") {
    AboutSettingsPage(
        settings: SettingsPreviewData.configuredSettings(preferredMicrophoneUID: nil),
        appUpdater: AppUpdater(
            configuration: SparkleUpdaterConfiguration(
                feedURLString: "https://github.com/BubblePtr/Voily/releases/latest/download/appcast.xml",
                publicEDKey: ""
            )
        ),
        permissionActions: .preview()
    )
    .frame(width: 760, height: 700)
}
