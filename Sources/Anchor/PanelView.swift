import SwiftUI

struct PanelView: View {
    let s: PanelSnapshot
    let a: PanelActions

    private var healthColor: Color {
        switch s.health {
        case .anchored: return AnchorPalette.accent
        case .offline: return AnchorPalette.faint
        case .visible, .misplaced: return AnchorPalette.warning
        case .busy: return AnchorPalette.info
        case .unconfigured: return AnchorPalette.accent2
        }
    }

    private var bigNumber: String {
        guard s.hasMount else { return "—" }
        let gb = Double(s.availBytes) / 1_000_000_000
        return gb >= 100 ? String(format: "%.0f", gb.rounded(.down)) : String(format: "%.1f", gb)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let banner = s.banner { bannerStrip(banner) }
            if s.restorePending { restoreStrip }
            VStack(spacing: 12) {
                heroCard
                policyCard
                activityCard
                    .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxHeight: .infinity)
            footer
        }
        .frame(width: 380, height: 730)
        .background(
            ZStack {
                AnchorPalette.backdrop
                RadialGradient(colors: [AnchorPalette.accent2.opacity(0.16), .clear],
                               center: .topLeading, startRadius: 10, endRadius: 320)
                RadialGradient(colors: [AnchorPalette.accent.opacity(0.09), .clear],
                               center: .bottomTrailing, startRadius: 10, endRadius: 300)
            }
        )
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(AnchorPalette.heroGradient)
                    .frame(width: 27, height: 27)
                    .shadow(color: AnchorPalette.accent.opacity(0.4), radius: 6, y: 1)
                Image(systemName: "internaldrive.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color(hex: 0x06231F))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Anchor")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AnchorPalette.text)
                Text("外置盘 · 内置化")
                    .font(.system(size: 9.5, weight: .medium))
                    .tracking(0.4)
                    .foregroundStyle(AnchorPalette.faint)
            }
            Spacer()
            Button(action: a.openSetup) { Image(systemName: "slider.horizontal.3") }
                .buttonStyle(IconButtonStyle())
                .help("设置与安装")
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .padding(.bottom, 11)
    }

    private func bannerStrip(_ text: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10, weight: .bold))
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(2)
            Spacer(minLength: 0)
            Button(action: a.dismissBanner) { Image(systemName: "xmark") }
                .buttonStyle(.plain)
                .font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(AnchorPalette.warning)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(AnchorPalette.warning.opacity(0.10))
        .overlay(Rectangle().fill(AnchorPalette.warning.opacity(0.25)).frame(height: 1), alignment: .bottom)
    }

    private var restoreStrip: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.uturn.backward.circle.fill")
                .font(.system(size: 12, weight: .bold))
            Text(s.restoreMessage)
                .font(.system(size: 10.5, weight: .medium))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("重试还原", action: a.retryRestore)
                .buttonStyle(SecondaryButtonStyle(compact: true))
        }
        .foregroundStyle(AnchorPalette.warning)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(AnchorPalette.warning.opacity(0.12))
        .overlay(Rectangle().fill(AnchorPalette.warning.opacity(0.3)).frame(height: 1), alignment: .bottom)
    }

    private var heroCard: some View {
        GlassCard(padding: 14, glow: healthColor) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.volumeName)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(AnchorPalette.text)
                        Text(s.mediaName)
                            .font(.system(size: 10.5))
                            .foregroundStyle(AnchorPalette.faint)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    StatusPill(text: s.health.label, color: healthColor,
                               pulsing: s.live && (s.health == .anchored || s.health == .busy))
                }

                HStack(spacing: 15) {
                    ZStack {
                        CapacityRing(fraction: s.ringFraction)
                        VStack(spacing: 0) {
                            Text(bigNumber)
                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                .foregroundStyle(AnchorPalette.text)
                                .monospacedDigit()
                            Text("GB 可用")
                                .font(.system(size: 8.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(AnchorPalette.faint)
                        }
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        metaLine("已用", s.hasMount ? formatBytes(s.usedBytes) : "—")
                        metaLine("总容量", s.totalBytes > 0 ? formatBytes(s.totalBytes) : "—")
                        HStack(spacing: 5) {
                            MetaChip(symbol: "bolt.fill", text: s.busProtocol, tint: AnchorPalette.accent2)
                            MetaChip(symbol: "shippingbox.fill", text: s.fileSystem, tint: AnchorPalette.accent)
                        }
                    }
                    Spacer(minLength: 0)
                }

                HairlineDivider()

                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AnchorPalette.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("常驻位置")
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(0.5)
                            .foregroundStyle(AnchorPalette.faint)
                        Text(shortPath(s.desiredPath))
                            .font(.system(size: 11.5, weight: .medium).monospaced())
                            .foregroundStyle(AnchorPalette.text.opacity(0.9))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    if s.nobrowse {
                        MetaChip(symbol: "eye.slash.fill", text: "已隐藏", tint: AnchorPalette.accent)
                    }
                    Button("更改", action: a.chooseMountPoint)
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                }
            }
        }
    }

    private func metaLine(_ k: String, _ v: String) -> some View {
        HStack(spacing: 6) {
            Text(k)
                .font(.system(size: 10.5))
                .foregroundStyle(AnchorPalette.faint)
                .frame(width: 38, alignment: .leading)
            Text(v)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(AnchorPalette.text.opacity(0.92))
        }
    }

    private var policyCard: some View {
        GlassCard(padding: 10) {
            VStack(alignment: .leading, spacing: 1) {
                SectionLabel(text: "常驻策略")
                    .padding(.horizontal, 8)
                    .padding(.bottom, 3)
                ToggleRow(symbol: "lock.shield.fill", tint: AnchorPalette.accent,
                          title: "防止误推出",
                          subtitle: "拦截访达 ⌘E、推出按钮与第三方卸载请求",
                          isOn: s.protect, set: a.setProtect)
                ToggleRow(symbol: "eye.slash.fill", tint: AnchorPalette.accent2,
                          title: "隐藏桌面与访达图标",
                          subtitle: s.helperReady ? "卷不再出现在桌面、侧边栏与推出列表"
                                                  : "需要安装后台服务并授予磁盘权限",
                          isOn: s.hide, badge: s.helperReady ? nil : "需授权",
                          set: a.setHide)
                ToggleRow(symbol: "power.circle.fill", tint: AnchorPalette.info,
                          title: "开机自动挂载",
                          subtitle: "登录即挂载到常驻位置，睡眠期间保持在线",
                          isOn: s.autoMount, set: a.setAutoMount)
                ToggleRow(symbol: "arrow.triangle.2.circlepath.circle.fill", tint: AnchorPalette.success,
                          title: "异常自动恢复",
                          subtitle: "掉线、重新连接或唤醒后自动恢复挂载",
                          isOn: s.autoRecover, set: a.setAutoRecover)
            }
        }
    }

    private var activityCard: some View {
        GlassCard(padding: 12) {
            VStack(alignment: .leading, spacing: 2) {
                SectionLabel(text: "动态", trailing: s.events.isEmpty ? nil : "清空", action: a.clearEvents)
                    .padding(.bottom, 3)
                ScrollView(.vertical, showsIndicators: true) {
                if s.events.isEmpty {
                    HStack(spacing: 7) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 11))
                            .foregroundStyle(AnchorPalette.faint)
                        Text("暂无动态，一切安静")
                            .font(.system(size: 11))
                            .foregroundStyle(AnchorPalette.faint)
                    }
                    .padding(.vertical, 8)
                } else {
                    ForEach(Array(s.events.enumerated()), id: \.element.id) { idx, e in
                        EventRow(event: e)
                        if idx < s.events.count - 1 { HairlineDivider().opacity(0.5) }
                    }
                }
                }
                .frame(maxHeight: .infinity)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                             .init(color: .black, location: 0.88),
                                             .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if s.allowanceRemaining > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "lock.open.fill").font(.system(size: 9.5, weight: .bold))
                    Text("已放行弹出 · \(s.allowanceRemaining) 秒")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    Spacer()
                    Button("立即恢复保护", action: a.revokeAllowance)
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AnchorPalette.accent)
                }
                .foregroundStyle(AnchorPalette.warning)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(AnchorPalette.warning.opacity(0.10)))
            }
            HStack(spacing: 8) {
                Button(action: a.openDisk) {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.fill").font(.system(size: 11, weight: .bold))
                        Text("打开数据盘")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())

                Menu {
                    Button("允许本次弹出（120 秒）", action: a.allowEject)
                    Button("立即重新挂载", action: a.remount)
                    Divider()
                    Button("安全移除硬盘…", action: a.safeRemove)
                    Button("设置与安装…", action: a.openSetup)
                    Divider()
                    Button("退出 Anchor", action: a.quit)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AnchorPalette.muted)
                        .frame(width: 40, height: 36)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(AnchorPalette.surfaceHi.opacity(0.7)))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(AnchorPalette.stroke, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 13)
        .background(AnchorPalette.bg.opacity(0.55))
        .overlay(Rectangle().fill(AnchorPalette.stroke.opacity(0.6)).frame(height: 1), alignment: .top)
    }
}