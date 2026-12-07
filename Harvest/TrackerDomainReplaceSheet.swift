import SwiftUI

struct TrackerDomainReplaceSheet: View {
    private struct Target: Identifiable {
        let id: Int
        let name: String
        let type: String

        init?(_ downloader: DownloaderItem) {
            // DownloaderItem can generate a local ID when the server omits one.
            guard let serverID = downloader.raw.int("id"), serverID > 0 else { return nil }
            id = serverID
            name = downloader.name
            type = downloaderIsTransmission(downloader.category) ? "TR" : "qB"
        }
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    @State private var oldDomain = ""
    @State private var newDomain = ""
    @State private var selectedIDs: Set<Int>
    @State private var confirming = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var submitted: TrackerDomainReplacement?
    @State private var taskID: String?
    @State private var copied = false
    @FocusState private var newDomainFocused: Bool
    private let targets: [Target]
    private let fixedDownloader: Bool

    init(downloaders: [DownloaderItem], fixedDownloader: Bool = false) {
        var seen = Set<Int>()
        let targets = downloaders.compactMap { Target($0) }.filter { seen.insert($0.id).inserted }
        self.targets = targets
        self.fixedDownloader = fixedDownloader
        _selectedIDs = State(initialValue: Set(targets.map(\.id)))
    }

    private var replacement: TrackerDomainReplacement? {
        TrackerDomainReplacement(oldDomain: oldDomain, newDomain: newDomain, downloaderIDs: activeSelection)
    }

    private var activeSelection: Set<Int> {
        selectedIDs.intersection(targets.map(\.id))
    }

    var body: some View {
        NavigationStack {
            Form {
                if let submitted {
                    receipt(submitted)
                } else {
                    fields
                    scope
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.circle")
                            .foregroundStyle(HarvestTheme.coral)
                    }
                    if isSubmitting {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在提交任务…")
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("替换 Tracker 域名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if submitted == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { dismiss() }.disabled(isSubmitting)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if submitted != nil {
                        Button("完成") { dismiss() }
                    } else {
                        Button("提交", action: requestConfirmation)
                            .disabled(replacement == nil || isSubmitting)
                    }
                }
            }
            .confirmationDialog("确认替换 Tracker 域名？", isPresented: $confirming, titleVisibility: .visible) {
                Button("确认替换", role: .destructive) {
                    guard let replacement else { return }
                    Task { await submit(replacement) }
                }
                Button("取消", role: .cancel) {}
            } message: {
                if let replacement {
                    Text("将对\(scopeLabel(replacement.downloaderIDs))的全部种子执行 \(replacement.oldDomain) → \(replacement.newDomain)。仅修改匹配的 Tracker，操作不可撤销。")
                }
            }
        }
        .interactiveDismissDisabled(isSubmitting)
    }

    private var fields: some View {
        Section {
            TextField("旧域名", text: $oldDomain, prompt: Text("tracker.old.example"))
                .submitLabel(.next)
                .onSubmit { newDomainFocused = true }
            TextField("新域名", text: $newDomain, prompt: Text("tracker.new.example"))
                .focused($newDomainFocused)
                .submitLabel(.go)
                .onSubmit(requestConfirmation)
        } header: {
            Text("旧域名 → 新域名")
        } footer: {
            Text("填写两个不同的域名，省略协议、端口和路径。")
        }
        .keyboardType(.URL)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .disabled(isSubmitting)
    }

    private var scope: some View {
        Section {
            if targets.isEmpty {
                Text("暂无可用下载器").foregroundStyle(.secondary)
            } else if fixedDownloader, let target = targets.first {
                targetLabel(target)
            } else {
                Button(activeSelection.count == targets.count ? "取消全选" : "全选") {
                    selectedIDs = activeSelection.count == targets.count ? [] : Set(targets.map(\.id))
                }
                ForEach(targets) { target in
                    Toggle(isOn: Binding(
                        get: { selectedIDs.contains(target.id) },
                        set: { enabled in
                            if enabled { selectedIDs.insert(target.id) }
                            else { selectedIDs.remove(target.id) }
                        }
                    )) {
                        targetLabel(target)
                    }
                    .tint(HarvestTheme.green)
                }
            }
        } header: {
            Text(fixedDownloader ? "当前下载器" : "适用下载器（\(activeSelection.count)/\(targets.count)）")
        } footer: {
            if !fixedDownloader, !targets.isEmpty, activeSelection.isEmpty {
                Text("请至少选择一个下载器。")
            }
        }
        .disabled(isSubmitting)
    }

    private func targetLabel(_ target: Target) -> some View {
        HStack(spacing: 8) {
            Text(target.type)
                .font(.caption2.weight(.semibold).monospaced())
                .foregroundStyle(target.type == "TR" ? HarvestTheme.orange : HarvestTheme.blue)
            Text(target.name)
        }
    }

    private func scopeLabel(_ ids: [Int]) -> String {
        if ids.count == 1, let target = targets.first(where: { $0.id == ids[0] }) {
            return "「\(target.name)」"
        }
        return "选中的 \(ids.count) 个下载器"
    }

    private func receipt(_ replacement: TrackerDomainReplacement) -> some View {
        Section {
            Label("任务已提交", systemImage: "checkmark.circle.fill")
                .foregroundStyle(HarvestTheme.green)
            LabeledContent("域名", value: "\(replacement.oldDomain) → \(replacement.newDomain)")
            LabeledContent("范围", value: scopeLabel(replacement.downloaderIDs))
            if let taskID {
                Button {
                    copyPrivateText(taskID)
                    copied = true
                } label: {
                    LabeledContent {
                        Text(taskID).font(.caption.monospaced()).multilineTextAlignment(.trailing)
                    } label: {
                        Label(copied ? "已复制" : "任务 ID", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                }
                .accessibilityHint("复制任务 ID")
            }
        } footer: {
            Text("任务由服务端执行，完成后通过已配置的通知渠道发送逐下载器结果。")
        }
    }

    private func requestConfirmation() {
        guard replacement != nil, !isSubmitting, submitted == nil else { return }
        newDomainFocused = false
        confirming = true
    }

    @MainActor private func submit(_ replacement: TrackerDomainReplacement) async {
        guard !isSubmitting, submitted == nil else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        if appState.isNewPToolsBackend {
            do {
                taskID = try await submitPerDownloader(replacement)
                submitted = replacement
            } catch {
                if !isRequestCancellation(error) { errorMessage = error.localizedDescription }
            }
            return
        }
        do {
            let raw = try await appState.api(
                APIPath.downloaderReplaceTrackerDomain,
                method: .put,
                body: replacement.body,
                timeoutInterval: 15
            )
            let payload = jsonPayloadDictionary(raw)
            taskID = payload?.string("task_id", "taskId") ?? jsonDictionary(raw)?.string("task_id", "taskId")
            submitted = replacement
        } catch let apiError as APIError where [404, 405].contains(apiError.statusCode) {
            do {
                taskID = try await submitPerDownloader(replacement)
                submitted = replacement
            } catch {
                if !isRequestCancellation(error) { errorMessage = error.localizedDescription }
            }
        } catch {
            if !isRequestCancellation(error) { errorMessage = error.localizedDescription }
        }
    }

    @MainActor private func submitPerDownloader(_ replacement: TrackerDomainReplacement) async throws -> String? {
        var totalUpdated = 0
        for downloaderID in replacement.downloaderIDs {
            let raw = try await appState.api(
                "\(APIPath.downloaderReplaceTrackers)\(downloaderID)",
                method: .put,
                body: [
                    "old_domain": replacement.oldDomain,
                    "new_domain": replacement.newDomain
                ],
                timeoutInterval: 30
            )
            let payload = jsonPayloadDictionary(raw)
            totalUpdated += payload?.int("updated") ?? 0
        }
        return "已替换 \(totalUpdated) 个种子 Tracker"
    }
}
