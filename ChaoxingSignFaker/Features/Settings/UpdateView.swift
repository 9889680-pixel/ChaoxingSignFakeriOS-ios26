import SwiftUI

struct UpdateView: View {
    @State private var latestRelease: AppRelease?
    @State private var isChecking = false
    @State private var hasChecked = false
    @State private var errorMessage: String?

    private var hasUpdate: Bool {
        guard let latestRelease else { return false }
        return UpdateService.isNewer(
            latestRelease.version,
            than: AppInfo.version,
            candidateBuild: latestRelease.build,
            currentBuild: Int(AppInfo.build)
        )
    }

    private var isAheadOfLatest: Bool {
        guard let latestRelease else { return false }
        return UpdateService.isAhead(
            AppInfo.version,
            of: latestRelease.version,
            currentBuild: Int(AppInfo.build),
            releaseBuild: latestRelease.build
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                currentVersionCard
                if isChecking {
                    LoadingStateView(text: "正在检查更新").card()
                } else if let errorMessage {
                    errorCard(errorMessage)
                } else if let latestRelease {
                    statusCard(latestRelease)
                    if hasUpdate {
                        releaseNotesCard(latestRelease)
                        updateActions(latestRelease)
                    } else {
                        releasePageButton(latestRelease)
                    }
                }
                if hasChecked && !isChecking {
                    Button("重新检查") {
                        Task { await check() }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                distributionCard
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.vertical, 14)
            .padding(.bottom, 24)
        }
        .background { AppBackdrop() }
        .navigationTitle("检查更新")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await check()
        }
    }

    private var currentVersionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "当前版本")
            HStack {
                Text("版本")
                Spacer()
                Text("\(AppInfo.version) (\(AppInfo.build))")
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
        }
        .card()
    }

    private func statusCard(_ release: AppRelease) -> some View {
        VStack(spacing: 12) {
            Image(systemName: statusIcon)
                .font(.system(size: 42))
                .foregroundStyle(statusColor)
            if hasUpdate {
                Text("发现新版本 \(releaseDisplayVersion(release))")
                    .font(.system(.headline, design: .rounded))
            } else if isAheadOfLatest {
                Text("当前版本高于最新发布")
                    .font(.system(.headline, design: .rounded))
            } else {
                Text("已是最新版本")
                    .font(.system(.headline, design: .rounded))
            }
            Text(
                hasUpdate
                    ? "当前 \(AppInfo.version) (\(AppInfo.build))，最新 \(releaseDisplayVersion(release))"
                    : "当前 \(AppInfo.version) (\(AppInfo.build))，最新 Release \(release.tagName)\(releaseBuildSuffix(release))"
            )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .card(padding: 0)
    }

    private var statusIcon: String {
        if hasUpdate { return "arrow.down.circle.fill" }
        if isAheadOfLatest { return "arrow.up.circle.fill" }
        return "checkmark.circle.fill"
    }

    private var statusColor: Color {
        if hasUpdate { return .appAccent }
        if isAheadOfLatest { return .appWarning }
        return .appSuccess
    }

    private func releaseDisplayVersion(_ release: AppRelease) -> String {
        if let build = release.build {
            return "\(release.version) (\(build))"
        }
        return release.version
    }

    private func releaseBuildSuffix(_ release: AppRelease) -> String {
        guard let build = release.build else { return "" }
        return " (\(build))"
    }

    private func releaseNotesCard(_ release: AppRelease) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "更新内容")
            Text(release.notes.isEmpty ? "这个版本没有填写更新说明" : release.notes)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineSpacing(2)
        }
        .card()
    }

    private func updateActions(_ release: AppRelease) -> some View {
        VStack(spacing: 10) {
            if let ipaURL = release.ipaDownloadURL {
                Link(destination: ipaURL) {
                    Label("下载未签名 IPA", systemImage: "arrow.down.circle")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            Link(destination: release.releasePageURL) {
                Label("打开 GitHub Release", systemImage: "link")
            }
            .buttonStyle(SecondaryButtonStyle())
            Text("如果 IPA 下载链接失效，请从 Release 页面手动下载")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func releasePageButton(_ release: AppRelease) -> some View {
        Link(destination: release.releasePageURL) {
            Label("打开 GitHub Release", systemImage: "link")
        }
        .buttonStyle(SecondaryButtonStyle())
    }

    private func errorCard(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 36))
                .foregroundStyle(Color.appDanger)
            Text("检查更新失败")
                .font(.system(.headline, design: .rounded))
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .card(padding: 0)
    }

    private var distributionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("分发方式", systemImage: "shippingbox")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("当前版本通过 GitHub Release 分发，不经过 App Store。iOS 不能自动安装未签名 IPA。下载后请用与当前安装相同的证书重新签名，保持 Bundle ID 不变并覆盖安装，不要先卸载旧版本。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineSpacing(2)
            Text("检查更新只在你进入本页时访问 GitHub，不会在后台上传设备信息。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineSpacing(2)
        }
        .card()
    }

    private func check() async {
        isChecking = true
        errorMessage = nil
        defer {
            isChecking = false
            hasChecked = true
        }
        do {
            latestRelease = try await UpdateService.latestStableRelease()
        } catch let error as UpdateServiceError {
            latestRelease = nil
            errorMessage = error.errorDescription ?? "更新信息解析失败"
        } catch {
            latestRelease = nil
            errorMessage = "无法连接 GitHub，请检查网络后重试"
        }
        if let errorMessage {
            AccessibilityAnnouncement.announce("检查更新失败，\(errorMessage)")
        } else if let release = latestRelease {
            if hasUpdate {
                AccessibilityAnnouncement.announce("发现新版本 \(releaseDisplayVersion(release))")
            } else if isAheadOfLatest {
                AccessibilityAnnouncement.announce("当前版本高于最新发布")
            } else {
                AccessibilityAnnouncement.announce("已是最新版本")
            }
        }
    }
}
