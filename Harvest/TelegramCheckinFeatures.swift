import Combine
import Foundation
import SwiftUI
import UIKit

enum TelegramCheckinRunStatus: String, Codable, CaseIterable, Sendable {
    case idle
    case queued
    case running
    case success
    case unmatched
    case failure
    case timeout
    case uncertain
    case skipped

    var label: String {
        switch self {
        case .idle: "未执行"
        case .queued: "排队中"
        case .running: "签到中"
        case .success: "成功"
        case .unmatched: "已回复"
        case .failure: "失败"
        case .timeout: "超时"
        case .uncertain: "待确认"
        case .skipped: "已跳过"
        }
    }

    var icon: String {
        switch self {
        case .idle, .queued: "clock"
        case .running: "arrow.triangle.2.circlepath"
        case .success: "checkmark.seal.fill"
        case .unmatched: "questionmark.bubble.fill"
        case .failure: "xmark.octagon.fill"
        case .timeout: "hourglass"
        case .uncertain: "questionmark.circle"
        case .skipped: "forward"
        }
    }

    var color: Color {
        switch self {
        case .idle: .secondary
        case .running, .queued: HarvestTheme.blue
        case .success: HarvestTheme.green
        case .unmatched: HarvestTheme.amber
        case .failure: HarvestTheme.coral
        case .timeout: HarvestTheme.orange
        case .uncertain: HarvestTheme.amber
        case .skipped: .secondary
        }
    }

}

enum TelegramCheckinTrigger: String, Codable, Sendable {
    case manual
    case scheduled

    var label: String { self == .manual ? "手动" : "定时" }
}

enum TelegramCheckinStepKind: String, Codable, Sendable {
    case resolveBot
    case sendCommand
    case receiveResponse
    case panelAction
    case parseResult
    case forwardNotification

    var title: String {
        switch self {
        case .resolveBot: "定位 Bot"
        case .sendCommand: "发出指令"
        case .receiveResponse: "收到回复"
        case .panelAction: "提交面板操作"
        case .parseResult: "解析结果"
        case .forwardNotification: "推送转接"
        }
    }

    var icon: String {
        switch self {
        case .resolveBot: "person.crop.circle.badge.checkmark"
        case .sendCommand: "paperplane.fill"
        case .receiveResponse: "bubble.left.and.text.bubble.right.fill"
        case .panelAction: "rectangle.and.hand.point.up.left.fill"
        case .parseResult: "checkmark.seal.fill"
        case .forwardNotification: "bell.and.waves.left.and.right.fill"
        }
    }
}

struct TelegramCheckinStep: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let kind: TelegramCheckinStepKind
    let status: TelegramCheckinRunStatus
    let detail: String
    let rawPayload: String
    let createdAt: Foundation.Date

    init(
        id: UUID = UUID(),
        kind: TelegramCheckinStepKind,
        status: TelegramCheckinRunStatus,
        detail: String,
        rawPayload: String = "",
        createdAt: Foundation.Date = Foundation.Date()
    ) {
        self.id = id
        self.kind = kind
        self.status = status
        self.detail = detail
        self.rawPayload = rawPayload
        self.createdAt = createdAt
    }
}

struct TelegramCheckinBot: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var serverID: Int?
    var name = ""
    var username = ""
    var command = "/checkin"
    var additionalCommands: [String]?
    var successKeywords: [String] = []
    var failureKeywords: [String] = []
    var automaticallyPressPanelButton: Bool?
    var panelButtonKeywords: [String]?
    var isEnabled = true
    var scheduleEnabled = false
    var scheduleMinute = 8 * 60
    var weekdays = [1, 2, 3, 4, 5, 6, 7]
    var timeoutSeconds = 30
    var retryCount = 1
    var lastRunAt: Foundation.Date?
    var lastStatus: TelegramCheckinRunStatus = .idle
    var lastResponse = ""

    var displayName: String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? normalizedUsername : value
    }

    var commands: [String] {
        var seen = Set<String>()
        return ([command] + (additionalCommands ?? []))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var pressesPanelButton: Bool { automaticallyPressPanelButton ?? true }

    var effectivePanelButtonKeywords: [String] {
        let values = (panelButtonKeywords ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return values.isEmpty ? ["签到"] : values
    }

    var normalizedUsername: String {
        var value = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: value), let host = url.host,
           host.lowercased() == "t.me" || host.lowercased() == "telegram.me" {
            value = url.pathComponents.dropFirst().first ?? value
        }
        value = value.replacingOccurrences(of: "https://t.me/", with: "", options: .caseInsensitive)
        value = value.replacingOccurrences(of: "http://t.me/", with: "", options: .caseInsensitive)
        value = value.replacingOccurrences(of: "t.me/", with: "", options: [.anchored, .caseInsensitive])
        value = value.replacingOccurrences(of: "telegram.me/", with: "", options: [.anchored, .caseInsensitive])
        while value.hasPrefix("@") { value.removeFirst() }
        return value.split(separator: "?", maxSplits: 1).first.map(String.init) ?? value
    }

    var scheduleText: String {
        guard scheduleEnabled else { return "未启用定时" }
        let hour = max(0, min(23, scheduleMinute / 60))
        let minute = max(0, min(59, scheduleMinute % 60))
        let selected = Set(weekdays)
        let dayText: String
        if selected.count == 7 {
            dayText = "每天"
        } else if selected == Set([2, 3, 4, 5, 6]) {
            dayText = "工作日"
        } else if selected == Set([1, 7]) {
            dayText = "周末"
        } else {
            let labels = [1: "日", 2: "一", 3: "二", 4: "三", 5: "四", 6: "五", 7: "六"]
            dayText = weekdays.sorted().compactMap { labels[$0] }.map { "周\($0)" }.joined(separator: "、")
        }
        return String(format: "%@ %02d:%02d", dayText, hour, minute)
    }
}

struct TelegramCheckinHistory: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let botID: UUID
    let botName: String
    let username: String
    let command: String
    let trigger: TelegramCheckinTrigger
    let status: TelegramCheckinRunStatus
    let response: String
    let createdAt: Foundation.Date
    let duration: TimeInterval
    let attemptCount: Int
    let steps: [TelegramCheckinStep]?
}

struct TelegramCheckinCounter: Codable, Equatable {
    var runs = 0
    var attempts = 0
    var successes = 0
    var failures = 0
    var timeouts = 0
    var unmatched = 0
    var manualRuns = 0
    var scheduledRuns = 0

    var successRate: Double {
        guard runs > 0 else { return 0 }
        return Double(successes) / Double(runs)
    }

    mutating func include(_ record: TelegramCheckinHistory) {
        runs += 1
        attempts += max(1, record.attemptCount)
        switch record.status {
        case .success: successes += 1
        case .failure: failures += 1
        case .timeout: timeouts += 1
        case .unmatched: unmatched += 1
        case .idle, .queued, .running, .uncertain, .skipped: break
        }
        switch record.trigger {
        case .manual: manualRuns += 1
        case .scheduled: scheduledRuns += 1
        }
    }
}

struct TelegramBotsPanel: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.openURL) private var openURL
    @ObservedObject var controller: TelegramSessionController

    @State private var showAccount = false
    @State private var showAdd = false
    @State private var showDiscovery = false
    @State private var editingBot: TelegramCheckinBot?
    @State private var historyBot: TelegramCheckinBot?
    @State private var deletingBot: TelegramCheckinBot?
    @State private var avatarRefreshGeneration = 0

    var body: some View {
        VStack(spacing: 0) {
            accountStrip
            if controller.bots.isEmpty {
                EmptyState(
                    icon: "paperplane.circle",
                    title: controller.isConfigured ? (controller.isReady ? "还没有 TG Bot" : controller.phase.label) : "配置 TG 签到服务",
                    detail: controller.lastError ?? (controller.isReady ? "添加 Bot 后即可提交签到" : "在账号中连接服务并完成 Telegram 授权"),
                    actionTitle: controller.isReady ? "添加 TG Bot" : "账号设置"
                ) {
                    if controller.isReady { showAdd = true } else { showAccount = true }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(controller.bots) { bot in
                        TelegramBotCard(
                            bot: bot,
                            statistics: controller.statistics(for: bot.id),
                            canRun: controller.isReady,
                            isRunning: controller.isRunning(bot.id),
                            canFetchAvatar: controller.isReady,
                            avatarRefreshGeneration: avatarRefreshGeneration,
                            onRun: { Task { await run(bot) } },
                            onHistory: { historyBot = bot },
                            onOpen: { openTelegram(bot) },
                            onToggle: { enabled in
                                var edited = bot
                                edited.isEnabled = enabled
                                Task { await changeBot { try await controller.saveBot(edited) } }
                            }
                        )
                        .contextMenu {
                            Button { Task { await run(bot) } } label: {
                                Label("立即签到", systemImage: "checkmark.seal")
                            }
                            .disabled(!controller.isReady || controller.isRunning(bot.id) || !bot.isEnabled)
                            Button { editingBot = bot } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            Button { historyBot = bot } label: {
                                Label("执行记录", systemImage: "clock.arrow.circlepath")
                            }
                            Button(role: .destructive) { deletingBot = bot } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button { Task { await run(bot) } } label: {
                                Label("签到", systemImage: "checkmark.seal")
                            }
                            .tint(HarvestTheme.green)
                            .disabled(!controller.isReady || controller.isRunning(bot.id) || !bot.isEnabled)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button { editingBot = bot } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            .tint(HarvestTheme.amber)
                            Button(role: .destructive) { deletingBot = bot } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .listRowSpacing(0)
                .contentMargins(.vertical, 3, for: .scrollContent)
                .scrollDismissesKeyboard(.immediately)
                .scrollContentBackground(.hidden)
                .background(Color(uiColor: .systemGroupedBackground))
                .refreshable {
                    avatarRefreshGeneration &+= 1
                    await controller.refresh()
                }
            }
        }
        .task(id: appState.sessionGeneration) {
            await controller.bindHarvestSession(appState)
            await controller.refresh()
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(controller.runningBotIDs.isEmpty ? 15 : 3))
                } catch { return }
                guard !Task.isCancelled else { return }
                if UIApplication.shared.applicationState == .active {
                    await controller.refreshJobs()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task {
                await controller.bindHarvestSession(appState)
                await controller.refresh()
            }
        }
        .sheet(isPresented: $showAccount) {
            TelegramAccountSheet(controller: controller)
                .environmentObject(appState)
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showAdd) {
            TelegramBotEditorSheet(bot: TelegramCheckinBot()) { try await controller.saveBot($0) }
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showDiscovery) {
            TelegramBotDiscoverySheet(controller: controller)
                .presentationDetents([.large])
        }
        .sheet(item: $editingBot) { bot in
            TelegramBotEditorSheet(bot: bot) { try await controller.saveBot($0) }
                .presentationDetents([.large])
        }
        .sheet(item: $historyBot) { bot in
            TelegramBotHistorySheet(controller: controller, bot: bot)
                .presentationDetents([.large])
        }
        .confirmationDialog(
            "确定删除 TG Bot「\(deletingBot?.displayName ?? "")」？",
            isPresented: Binding(get: { deletingBot != nil }, set: { if !$0 { deletingBot = nil } }),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                guard let bot = deletingBot else { return }
                deletingBot = nil
                Task { await changeBot { try await controller.deleteBot(bot) } }
            }
            Button("取消", role: .cancel) { deletingBot = nil }
        }
    }

    private var accountStrip: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(controller.isReady ? HarvestTheme.green : HarvestTheme.amber)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(controller.isReady && !controller.accountName.isEmpty ? controller.accountName : controller.phase.label)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(controller.bots.filter(\.isEnabled).count) 个启用 · \(controller.bots.filter { $0.isEnabled && $0.scheduleEnabled }.count) 个定时")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            tgActionToolbar
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .overlay(alignment: .bottom) { Divider() }
    }

    private var tgActionToolbar: some View {
        HStack(spacing: 0) {
            Button {
                guard controller.runningBotIDs.isEmpty else { return }
                Task { await runAll() }
            } label: {
                if controller.runningBotIDs.isEmpty {
                    tgToolbarLabel(icon: "checkmark.seal.fill", title: "签到", color: HarvestTheme.green)
                } else {
                    VStack(spacing: 2) {
                        ProgressView().controlSize(.mini).tint(HarvestTheme.green)
                        Text("执行中").font(.system(size: 8, weight: .semibold))
                    }
                    .foregroundStyle(HarvestTheme.green)
                    .frame(width: 48, height: 40)
                }
            }
            .buttonStyle(.plain)
            .disabled(!controller.isReady || controller.bots.isEmpty || !controller.runningBotIDs.isEmpty)
            .accessibilityLabel("全部 TG Bot 签到")

            tgToolbarDivider

            Button { showAccount = true } label: {
                tgToolbarLabel(icon: "person.crop.circle.fill", title: "账号", color: HarvestTheme.blue)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Telegram 账号")

            tgToolbarDivider

            Menu {
                Button { showAdd = true } label: {
                    Label("手动添加", systemImage: "square.and.pencil")
                }
                Button { showDiscovery = true } label: {
                    Label("自动识别 Bot", systemImage: "magnifyingglass.circle")
                }
                .disabled(!controller.isReady)
            } label: {
                tgToolbarLabel(icon: "plus", title: "添加", color: HarvestTheme.blue)
            }
            .buttonStyle(.plain)
            .disabled(!controller.isConfigured)
            .accessibilityLabel("添加 TG Bot")
        }
        .frame(height: 40)
        .background(
            .regularMaterial,
            in: RoundedRectangle(cornerRadius: HarvestDesignSystem.Radius.medium, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: HarvestDesignSystem.Radius.medium, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: HarvestDesignSystem.Layout.hairline)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func tgToolbarLabel(icon: String, title: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
            Text(title)
                .font(.system(size: 9, weight: .semibold))
        }
        .foregroundStyle(color)
        .frame(width: 48, height: 40)
        .contentShape(Rectangle())
    }

    private var tgToolbarDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(width: 1, height: 22)
            .accessibilityHidden(true)
    }

    private func run(_ bot: TelegramCheckinBot) async {
        let feedbackID = appState.beginManualTask("正在向 \(bot.displayName) 发送签到命令")
        do {
            let jobID = try await controller.submit(bot)
            appState.finishManualTask(feedbackID, success: true, message: "\(bot.displayName) 已提交签到 #\(jobID)")
        } catch {
            appState.finishManualTask(
                feedbackID,
                success: false,
                message: error.localizedDescription
            )
        }
    }

    private func runAll() async {
        let enabled = controller.bots.filter(\.isEnabled)
        guard !enabled.isEmpty else { return }
        let feedbackID = appState.beginManualTask("正在执行 \(enabled.count) 个 TG Bot 签到")
        guard controller.isReady else {
            appState.finishManualTask(feedbackID, success: false, message: "请先登录 Telegram")
            return
        }
        do {
            let result = try await controller.submitAll()
            let pending = result.pending_confirmation.count
            let suffix = pending > 0 ? "，\(pending) 项待确认" : ""
            appState.finishManualTask(feedbackID, success: true, message: "已提交 \(result.jobs.count) 项签到\(suffix)")
        } catch {
            appState.presentedError = error.localizedDescription
            appState.finishManualTask(feedbackID, success: false, message: error.localizedDescription)
        }
    }

    private func changeBot(_ operation: () async throws -> Void) async {
        do { try await operation() }
        catch { if !isRequestCancellation(error) { appState.presentedError = error.localizedDescription } }
    }

    private func openTelegram(_ bot: TelegramCheckinBot) {
        guard let url = URL(string: "https://t.me/\(bot.normalizedUsername)") else { return }
        openURL(url)
    }
}

private struct TelegramBotDiscoverySheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: TelegramSessionController

    @State private var bots: [TelegramDiscoveredBot] = []
    @State private var selectedIDs: Set<Int64> = []
    @State private var query = ""
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var isSaving = false

    private var configuredUsernames: Set<String> {
        Set(controller.bots.map { $0.normalizedUsername.lowercased() })
    }

    private var filteredBots: [TelegramDiscoveredBot] {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return bots }
        return bots.filter {
            $0.name.localizedCaseInsensitiveContains(value)
                || $0.username.localizedCaseInsensitiveContains(value)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text("正在读取 Telegram Bot")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title)
                            .foregroundStyle(HarvestTheme.coral)
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重新识别") { Task { await load() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filteredBots.isEmpty {
                    ContentUnavailableView(
                        query.isEmpty ? "未识别到 Bot" : "没有匹配 Bot",
                        systemImage: "magnifyingglass"
                    )
                } else {
                    List(filteredBots) { bot in
                        Button { toggle(bot) } label: {
                            HStack(spacing: 11) {
                                TelegramDiscoveredBotAvatar(bot: bot, controller: controller)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(bot.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("@\(bot.username)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isConfigured(bot) {
                                    Text("已添加")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                } else {
                                    Image(systemName: selectedIDs.contains(bot.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(selectedIDs.contains(bot.id) ? HarvestTheme.blue : Color.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isConfigured(bot))
                    }
                    .listStyle(.plain)
                }
            }
            .searchable(text: $query, prompt: "搜索 Bot")
            .navigationTitle("自动识别 Bot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button { Task { await load() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                    .accessibilityLabel("重新识别")
                    Button("添加 \(selectedIDs.count)") { Task { await addSelected() } }
                        .disabled(selectedIDs.isEmpty || isSaving)
                }
            }
            .task { await load() }
        }
    }

    private func isConfigured(_ bot: TelegramDiscoveredBot) -> Bool {
        configuredUsernames.contains(bot.username.lowercased())
    }

    private func toggle(_ bot: TelegramDiscoveredBot) {
        guard !isConfigured(bot) else { return }
        if selectedIDs.contains(bot.id) { selectedIDs.remove(bot.id) }
        else { selectedIDs.insert(bot.id) }
    }

    private func load() async {
        guard !isLoading || bots.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        do {
            bots = try await controller.discoverBots()
            selectedIDs = selectedIDs.intersection(Set(bots.map(\.id)))
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func addSelected() async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let selected = bots.filter { selectedIDs.contains($0.id) && !isConfigured($0) }
            _ = try await controller.importDiscovered(selected)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct TelegramDiscoveredBotAvatar: View {
    let bot: TelegramDiscoveredBot
    let controller: TelegramSessionController
    @State private var avatar: UIImage?

    var body: some View {
        let identity = bot.avatarPath.map { "\(controller.serverAddress)|\($0)" }
        ZStack {
            if let avatar {
                Image(uiImage: avatar)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle().fill(HarvestTheme.blue.opacity(0.12))
                Image(systemName: "paperplane.fill")
                    .foregroundStyle(HarvestTheme.blue)
            }
        }
        .frame(width: 38, height: 38)
        .clipShape(Circle())
        .accessibilityHidden(true)
        .task(id: identity) {
            guard let identity else {
                avatar = nil
                return
            }
            let cached = await RemoteImageDataCache.shared.telegramBotAvatar(for: identity)
            guard !Task.isCancelled else { return }
            avatar = cached
            if cached == nil,
               let image = await controller.fetchDiscoveredBotAvatar(bot, identity: identity),
               !Task.isCancelled {
                avatar = image
            }
        }
    }
}

private struct TelegramBotAvatar: View {
    private struct LoadRequest: Equatable {
        let canFetch: Bool
        let refreshGeneration: Int
    }

    let bot: TelegramCheckinBot
    let canFetch: Bool
    let refreshGeneration: Int
    @State private var avatar: UIImage?
    @State private var lastRefreshGeneration = 0

    var body: some View {
        ZStack {
            if let avatar {
                Image(uiImage: avatar)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
            } else {
                Circle().fill(Color.white)
                Circle().fill(HarvestTheme.blue.opacity(0.12)).padding(2)
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(HarvestTheme.blue)
            }
            FlowingCircleBorder(color: bot.isEnabled ? HarvestTheme.blue : Color.secondary, lineWidth: 1.8)
        }
        .frame(width: 48, height: 48)
        .opacity(bot.isEnabled ? 1 : 0.55)
        .accessibilityHidden(true)
        .task(id: LoadRequest(canFetch: canFetch, refreshGeneration: refreshGeneration)) {
            await loadAvatar()
        }
    }

    @MainActor private func loadAvatar() async {
        let username = bot.normalizedUsername.lowercased()
        guard !username.isEmpty else { return }
        let controller = TelegramSessionController.shared
        let identity = "\(controller.serverAddress)|\(bot.id.uuidString)|\(username)"
        let cached = await RemoteImageDataCache.shared.telegramBotAvatar(for: identity)
        guard !Task.isCancelled else { return }
        avatar = cached
        guard canFetch, cached == nil || lastRefreshGeneration != refreshGeneration else { return }
        lastRefreshGeneration = refreshGeneration
        if let fetched = await controller.fetchBotAvatar(bot, identity: identity),
           !Task.isCancelled {
            avatar = fetched
        }
    }
}

private struct TelegramBotCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let bot: TelegramCheckinBot
    let statistics: TelegramCheckinCounter
    let canRun: Bool
    let isRunning: Bool
    let canFetchAvatar: Bool
    let avatarRefreshGeneration: Int
    let onRun: () -> Void
    let onHistory: () -> Void
    let onOpen: () -> Void
    let onToggle: (Bool) -> Void

    private static let replySeparators = Set("─━═—⎯_-＝=┄┅┈┉")
    private var status: TelegramCheckinRunStatus {
        isRunning && bot.lastStatus != .queued ? .running : bot.lastStatus
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            checkinConfiguration
            botStatistics
            recentActivity
        }
        .padding(HarvestDesignSystem.Layout.compactCardInset)
        .harvestGlassSurface(cornerRadius: HarvestTheme.cardCornerRadius)
        .padding(.horizontal, HarvestDesignSystem.Layout.pageInset)
        .padding(.vertical, 1)
    }

    private var header: some View {
        HStack(spacing: 9) {
            TelegramBotAvatar(bot: bot, canFetch: canFetchAvatar, refreshGeneration: avatarRefreshGeneration)
                .id(bot.normalizedUsername.lowercased())

            VStack(alignment: .leading, spacing: 4) {
                Text(bot.displayName)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                Text("@\(bot.normalizedUsername)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 4) {
                Label(status.label, systemImage: status.icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(status.color)
                    .lineLimit(1)

                Toggle("启用 \(bot.displayName)", isOn: Binding(get: { bot.isEnabled }, set: onToggle))
                    .labelsHidden()
                    .controlSize(.mini)
                    .tint(HarvestTheme.blue)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var checkinConfiguration: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Label(bot.commands.joined(separator: " → "), systemImage: "terminal")
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Label(bot.scheduleText, systemImage: "calendar.badge.clock")
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .layoutPriority(1)
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.secondary)
        .padding(.horizontal, 3)
    }

    private var botStatistics: some View {
        let columnCount = dynamicTypeSize.isAccessibilitySize ? 2 : 4
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: columnCount)
        return LazyVGrid(columns: columns, spacing: 5) {
            SiteCardMetric(
                icon: "arrow.triangle.2.circlepath", label: "执行", value: "\(statistics.runs)",
                color: HarvestDesignSystem.Palette.siteTransfer
            )
            SiteCardMetric(
                icon: "checkmark.seal.fill", label: "成功", value: "\(statistics.successes)",
                color: HarvestDesignSystem.Palette.siteActivity
            )
            SiteCardMetric(
                icon: "exclamationmark.circle.fill", label: "失败", value: "\(statistics.failures + statistics.timeouts)",
                color: HarvestTheme.coral
            )
            SiteCardMetric(
                icon: "percent", label: "成功率", value: "\(Int((statistics.successRate * 100).rounded()))%",
                color: HarvestDesignSystem.Palette.siteSecondary
            )
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 7)
        .harvestSiteCardPanel()
    }

    private var responsePreview: String {
        bot.lastResponse.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                !line.isEmpty && !(line.count >= 3 && line.allSatisfy { Self.replySeparators.contains($0) || $0.isWhitespace })
            }
            .joined(separator: " ")
    }

    private var recentActivity: some View {
        let preview = responsePreview
        return VStack(alignment: .leading, spacing: 2) {
            if !preview.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "text.bubble")
                        .foregroundStyle(HarvestDesignSystem.Palette.siteSecondary)
                        .accessibilityHidden(true)
                    Text(preview)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }
                .font(.caption)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("最近回复 \(preview)")
                .padding(.horizontal, 4)
                .padding(.top, 4)
            }
            HStack(spacing: 2) {
                Label(
                    bot.lastRunAt?.formatted(.relative(presentation: .named)) ?? "暂无执行记录",
                    systemImage: "clock.arrow.circlepath"
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.leading, 4)
                Spacer(minLength: 2)
                Button(action: onHistory) {
                    actionIcon("clock.arrow.circlepath")
                }
                .accessibilityLabel("执行记录")
                Button(action: onOpen) {
                    actionIcon("arrow.up.right.square")
                }
                .accessibilityLabel("打开 Telegram")
                Button(action: onRun) {
                    if isRunning {
                        ProgressView().controlSize(.small)
                            .frame(width: 36, height: 34)
                    } else {
                        actionIcon("checkmark.seal.fill")
                    }
                }
                .tint(HarvestTheme.green)
                .disabled(!canRun || isRunning || !bot.isEnabled)
                .accessibilityLabel("立即签到")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .harvestSiteCardPanel()
    }

    private func actionIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .frame(width: 36, height: 34)
            .contentShape(Rectangle())
    }
}

private struct TelegramAccountSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: TelegramSessionController
    @State private var selectedMode: TelegramConnectionMode = .integrated
    @State private var address = ""
    @State private var token = ""
    @State private var phone = ""
    @State private var code = ""
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("连接模式") {
                    Picker("签到服务模式", selection: $selectedMode) {
                        ForEach(TelegramConnectionMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if selectedMode == .integrated {
                    Section {
                        LabeledContent("主服务地址", value: appState.baseURL.isEmpty ? "未登录" : appState.baseURL)
                        LabeledContent("认证方式", value: "复用主服务会话（免独立令牌）")
                        Button(controller.isIntegratedMode && controller.isConfigured ? "刷新内置服务连接" : "连接内置 TG 签到服务") {
                            Task { await perform {
                                try await controller.switchToIntegrated(appState: appState)
                                address = controller.serverAddress
                                message = "已连接内置 TG 签到服务"
                            } }
                        }
                        .disabled(!appState.isAuthenticated || appState.baseURL.isEmpty)
                    } header: {
                        Text("内置 TG 签到服务")
                    } footer: {
                        Text("适配新版 newptools-go，自动复用当前登录会话连接 /api/v1 接口，无需配置额外令牌。")
                    }
                } else {
                    Section {
                        TextField("http://服务器地址:8787", text: $address)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField(controller.hasSavedToken ? "访问令牌已保存（留空沿用）" : "访问令牌（免认证服务可留空）", text: $token)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("连接并保存") {
                            Task { await perform {
                                try await controller.connect(address: address, token: token)
                                address = controller.serverAddress
                                token = ""
                            } }
                        }
                        if controller.isConfigured && !controller.isIntegratedMode {
                            Button("断开服务", role: .destructive) {
                                controller.disconnect()
                                token = ""
                            }
                        }
                    } header: {
                        Text("独立 TG 签到服务")
                    } footer: {
                        Text("用于独立部署的 tg-checkin 服务；若远端关闭令牌认证，访问令牌可留空。")
                    }
                }
                if controller.isConfigured {
                    Section("Telegram 授权") {
                        LabeledContent("状态", value: controller.phase.label)
                        if !controller.accountName.isEmpty {
                            LabeledContent("账号", value: controller.accountName)
                        }
                        loginFields
                    }
                }
                if controller.isConfigured && controller.hasLegacyBots {
                    Section("迁移配置") {
                        Button("导入本机 Bot 配置") {
                            Task { await perform {
                                message = try await controller.importLegacyBots()
                            } }
                        }
                        Text("导入命令和定时计划，并跳过服务端已经添加的同名 Bot。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if busy { ProgressView() }
                if let text = message ?? controller.lastError { Text(text).font(.footnote) }
            }
            .disabled(busy)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("TG 签到账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.disabled(busy)
                }
            }
            .onAppear {
                selectedMode = controller.connectionMode
                address = controller.serverAddress
            }
        }
    }

    @ViewBuilder private var loginFields: some View {
        if controller.phase == .needsPhone || controller.phase == .needsCode {
            TextField("国际格式手机号", text: $phone).keyboardType(.phonePad)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(ceil(controller.codeRetryAt?.timeIntervalSince(context.date) ?? 0)))
                Button(remaining > 0 ? "\(remaining) 秒后可重新发送" : "发送验证码") {
                    Task { await perform { try await controller.login(phone: phone) } }
                }
                .disabled(remaining > 0 || phone.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        if controller.phase == .needsCode {
            Text(controller.codeHint).font(.caption).foregroundStyle(.secondary)
            TextField("验证码", text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode)
            Button("验证并登录") {
                Task { await perform {
                    let submittedCode = code
                    code = ""
                    try await controller.submitCode(submittedCode)
                } }
            }.disabled(code.isEmpty)
        }
        if controller.phase == .needsPassword {
            SecureField("两步验证密码", text: $password)
            Button("登录") {
                Task { await perform {
                    let submittedPassword = password
                    password = ""
                    try await controller.submitPassword(submittedPassword)
                } }
            }.disabled(password.isEmpty)
        }
    }

    @MainActor private func perform(_ operation: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do { try await operation() }
        catch { if !isRequestCancellation(error) { message = error.localizedDescription } }
    }
}

private struct TelegramBotEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TelegramCheckinBot
    @State private var commands: [String]
    @State private var successKeywords: String
    @State private var failureKeywords: String
    @State private var automaticallyPressPanelButton: Bool
    @State private var panelButtonKeywords: String
    @State private var validationMessage: String?
    @State private var isSaving = false
    let onSave: (TelegramCheckinBot) async throws -> Void
    private let weekdayOptions = [(2, "一"), (3, "二"), (4, "三"), (5, "四"), (6, "五"), (7, "六"), (1, "日")]

    init(bot: TelegramCheckinBot, onSave: @escaping (TelegramCheckinBot) async throws -> Void) {
        _draft = State(initialValue: bot)
        _commands = State(initialValue: bot.commands.isEmpty ? ["/checkin"] : bot.commands)
        _successKeywords = State(initialValue: bot.successKeywords.joined(separator: "，"))
        _failureKeywords = State(initialValue: bot.failureKeywords.joined(separator: "，"))
        _automaticallyPressPanelButton = State(initialValue: bot.pressesPanelButton)
        _panelButtonKeywords = State(initialValue: bot.effectivePanelButtonKeywords.joined(separator: "，"))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Bot") {
                    TextField("名称", text: $draft.name)
                    TextField("用户名，例如 checkin_bot", text: $draft.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("启用", isOn: $draft.isEnabled)
                }

                Section {
                    ForEach(commands.indices, id: \.self) { index in
                        HStack(spacing: 8) {
                            TextField("命令 \(index + 1)", text: commandBinding(at: index))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            if commands.count > 1 {
                                Button(role: .destructive) {
                                    commands.remove(at: index)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("删除命令 \(index + 1)")
                            }
                        }
                    }
                    Button {
                        commands.append("")
                    } label: {
                        Label("增加命令", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("签到命令")
                } footer: {
                    Text("多条命令按当前顺序逐条执行，每条命令都会等待 Bot 回复。")
                }

                Section {
                    Toggle("自动点击签到按钮", isOn: $automaticallyPressPanelButton)
                    if automaticallyPressPanelButton {
                        TextField("按钮关键词，用逗号分隔", text: $panelButtonKeywords)
                    }
                } header: {
                    Text("面板签到")
                } footer: {
                    Text("收到 Bot 键盘后自动点击匹配按钮；默认匹配包含“签到”的按钮。")
                }

                Section {
                    TextField("成功关键词，用逗号分隔", text: $successKeywords)
                    TextField("失败关键词，用逗号分隔", text: $failureKeywords)
                } header: {
                    Text("结果判断")
                } footer: {
                    Text("未填写成功关键词时，收到任意回复即记为成功；失败关键词优先。")
                }

                Section("执行策略") {
                    Stepper("等待回复：\(draft.timeoutSeconds) 秒", value: $draft.timeoutSeconds, in: 5...120, step: 5)
                    Stepper("发送前重试：\(draft.retryCount) 次", value: $draft.retryCount, in: 0...3)
                }

                Section {
                    Toggle("启用定时签到", isOn: $draft.scheduleEnabled)
                    if draft.scheduleEnabled {
                        DatePicker("执行时间", selection: scheduleDate, displayedComponents: .hourAndMinute)
                        HStack(spacing: 6) {
                            ForEach(weekdayOptions, id: \.0) { value, label in
                                Button {
                                    toggleWeekday(value)
                                } label: {
                                    Text(label)
                                        .font(.caption.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 30)
                                        .foregroundStyle(draft.weekdays.contains(value) ? Color.white : Color.primary)
                                        .background(
                                            draft.weekdays.contains(value) ? HarvestTheme.blue : Color.secondary.opacity(0.10),
                                            in: Circle()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } header: {
                    Text("定时签到")
                } footer: {
                    Text("按服务端时区执行。到点后每天最多自动执行一次，当天手动签到成功会跳过定时签到。")
                }

                if let validationMessage {
                    Section {
                        Label(validationMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(HarvestTheme.coral)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(draft.name.isEmpty ? "添加 TG Bot" : "编辑 TG Bot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "保存中…" : "保存") { Task { await save() } }.disabled(isSaving)
                }
            }
        }
    }

    private func commandBinding(at index: Int) -> Binding<String> {
        Binding {
            commands.indices.contains(index) ? commands[index] : ""
        } set: { value in
            guard commands.indices.contains(index) else { return }
            commands[index] = value
        }
    }

    private var scheduleDate: Binding<Foundation.Date> {
        Binding {
            let hour = draft.scheduleMinute / 60
            let minute = draft.scheduleMinute % 60
            return Calendar.current.date(
                bySettingHour: hour,
                minute: minute,
                second: 0,
                of: Foundation.Date()
            ) ?? Foundation.Date()
        } set: { date in
            let values = Calendar.current.dateComponents([.hour, .minute], from: date)
            draft.scheduleMinute = (values.hour ?? 0) * 60 + (values.minute ?? 0)
        }
    }

    private func toggleWeekday(_ value: Int) {
        if draft.weekdays.contains(value) { draft.weekdays.removeAll { $0 == value } }
        else { draft.weekdays.append(value) }
    }

    private func save() async {
        guard !isSaving else { return }
        let username = draft.normalizedUsername
        guard !username.isEmpty else {
            validationMessage = "请输入 Bot 用户名"
            return
        }
        let normalizedCommands = commands
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !normalizedCommands.isEmpty else {
            validationMessage = "至少输入一条签到命令"
            return
        }
        guard !draft.scheduleEnabled || !draft.weekdays.isEmpty else {
            validationMessage = "启用定时签到时至少选择一天"
            return
        }
        draft.username = username
        draft.command = normalizedCommands[0]
        draft.additionalCommands = normalizedCommands.count > 1 ? Array(normalizedCommands.dropFirst()) : nil
        draft.successKeywords = keywordList(successKeywords)
        draft.failureKeywords = keywordList(failureKeywords)
        draft.automaticallyPressPanelButton = automaticallyPressPanelButton
        draft.panelButtonKeywords = keywordList(panelButtonKeywords)
        if draft.scheduleEnabled { draft.isEnabled = true }
        isSaving = true
        validationMessage = nil
        defer { isSaving = false }
        do {
            try await onSave(draft)
            dismiss()
        } catch {
            validationMessage = error.localizedDescription
        }
    }

    private func keywordList(_ value: String) -> [String] {
        value
            .replacingOccurrences(of: "，", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
