import SwiftUI

struct SoftwareUpdateSettingsCard: View {
    @EnvironmentObject private var model: QuickDocSettingsModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsSectionTitle(title: L("软件更新"), systemImage: "arrow.triangle.2.circlepath")
            GlassSection {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("检查更新"))
                            .font(.body)
                        Text(LF("当前版本 v%@", model.appVersion))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    Button(model.softwareUpdateButtonTitle) {
                        model.checkForSoftwareUpdate()
                    }
                    .disabled(model.isSoftwareUpdateInProgress)
                    .glassButtonStyle(prominent: true)
                }

                if model.isSoftwareUpdateInProgress {
                    ProgressView()
                        .controlSize(.small)
                }

                Text(model.softwareUpdateStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if model.isInstalledViaHomebrew {
                    HStack(alignment: .center, spacing: 10) {
                        Label {
                            Text(LF("当前由 Homebrew 管理，建议使用 %@ 升级。", model.homebrewUpgradeCommand))
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "terminal")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Spacer(minLength: 8)

                        Button(L("复制命令")) {
                            model.copyHomebrewUpgradeCommand()
                        }
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.accentColor.opacity(colorScheme == .dark ? 0.12 : 0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.accentColor.opacity(colorScheme == .dark ? 0.25 : 0.18), lineWidth: 1)
                    }
                }

                Label {
                    Text(L("QuickDoc 托管于 GitHub，可下载 DMG 覆盖安装或点击上方按钮自动更新；请确保网络可稳定访问 GitHub，否则可能超时。"))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(warningColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.yellow.opacity(colorScheme == .dark ? 0.10 : 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.yellow.opacity(colorScheme == .dark ? 0.22 : 0.30), lineWidth: 1)
                }
            }
            }
        }
    }

    private var warningColor: Color {
        colorScheme == .dark
            ? Color(red: 1.0, green: 0.79, blue: 0.20)
            : Color(red: 0.66, green: 0.39, blue: 0.00)
    }
}
