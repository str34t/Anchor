import SwiftUI

struct SetupView: View {
    let s: SetupSnapshot
    let a: SetupActions

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 12) {
                    diskStep
                    pathStep
                    privacyStep
                    startupRow
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            footer
        }
        .frame(width: 540, height: 800)
        .background(
            ZStack {
                AnchorPalette.backdrop
                RadialGradient(colors: [AnchorPalette.accent2.opacity(0.18), .clear],
                               center: .topTrailing, startRadius: 20, endRadius: 380)
                RadialGradient(colors: [AnchorPalette.accent.opacity(0.10), .clear],
                               center: .bottomLeading, startRadius: 20, endRadius: 340)
            }
        )
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(AnchorPalette.heroGradient)
                    .frame(width: 38, height: 38)
                    .shadow(color: AnchorPalette.accent.opacity(0.45), radius: 10, y: 2)
                Image(systemName: "internaldrive.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color(hex: 0x06231F))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("把外置 SSD 变成第二块内置盘")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AnchorPalette.text)
                Text("原生机制 · 不改系统安全设置 · 全程可还原")
                    .font(.system(size: 11))
                    .foregroundStyle(AnchorPalette.faint)
            }
            Spacer()
            Button(action: a.close) { Image(systemName: "xmark") }
                .buttonStyle(IconButtonStyle())
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 14)
    }

    private var diskStep: some View {
        GlassCard(padding: 14, glow: AnchorPalette.accent2) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    stepTitle(1, "选择要内置化的硬盘", "只影响这一块卷，其他 U 盘照常使用")
                    Button("重新扫描", action: a.rescan)
                        .buttonStyle(SecondaryButtonStyle(tint: AnchorPalette.muted, compact: true))
                        .disabled(s.scanning)
                }
                if s.scanning {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在扫描外置硬盘…")
                            .font(.system(size: 11.5))
                            .foregroundStyle(AnchorPalette.faint)
                        Spacer()
                    }
                    .padding(.vertical, 10)
                } else if s.candidates.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "externaldrive.badge.questionmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AnchorPalette.warning)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("没有检测到外置硬盘")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AnchorPalette.text)
                            Text("请连接硬盘，并确认它已格式化为 APFS 或 HFS+")
                                .font(.system(size: 10))
                                .foregroundStyle(AnchorPalette.faint)
                        }
                        Spacer(minLength: 6)
                    }
                    .padding(.horizontal, 11).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AnchorPalette.warning.opacity(0.07)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(AnchorPalette.warning.opacity(0.28), lineWidth: 1))
                } else {
                    VStack(spacing: 6) {
                        ForEach(s.candidates) { v in diskRow(v) }
                    }
                }
            }
        }
    }

    private func diskRow(_ v: Volume) -> some View {
        let on = v.uuid == s.selectedUUID
        return Button { a.select(v.uuid) } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().strokeBorder(on ? AnchorPalette.accent : AnchorPalette.strokeHi, lineWidth: 1.5)
                        .frame(width: 17, height: 17)
                    if on { Circle().fill(AnchorPalette.accent).frame(width: 9, height: 9) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(v.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(AnchorPalette.text)
                    Text("\(v.mediaName) · \(formatBytes(v.totalBytes))")
                        .font(.system(size: 10))
                        .foregroundStyle(AnchorPalette.faint)
                        .lineLimit(1)
                }
                Spacer()
                MetaChip(symbol: "bolt.fill", text: v.busProtocol, tint: AnchorPalette.accent2)
            }
            .padding(.horizontal, 11).padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(on ? AnchorPalette.accent.opacity(0.09) : Color.white.opacity(0.025))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(on ? AnchorPalette.accent.opacity(0.45) : AnchorPalette.stroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var pathStep: some View {
        GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                stepTitle(2, "常驻挂载位置", "脱离 /Volumes，像内置盘一样有一个固定入口")
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AnchorPalette.accent)
                    Text(shortPath(s.mountPoint))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(AnchorPalette.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 6)
                    Button("选择…", action: a.pickFolder)
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                }
                .padding(.horizontal, 11).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(AnchorPalette.bg.opacity(0.6)))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(AnchorPalette.stroke, lineWidth: 1))

                HStack(spacing: 6) {
                    ForEach(["~/Data", "~/Storage", "~/Media"], id: \.self) { preset in
                        Button(preset) { a.preset(preset) }
                            .buttonStyle(SecondaryButtonStyle(tint: AnchorPalette.muted, compact: true))
                    }
                    Spacer()
                }
                Text("提示：启用后可把该文件夹拖到访达侧边栏，作为长期入口。")
                    .font(.system(size: 10))
                    .foregroundStyle(AnchorPalette.faint)
            }
        }
    }

    private var privacyStep: some View {
        GlassCard(padding: 14, glow: s.helperFDA ? AnchorPalette.success : AnchorPalette.warning) {
            VStack(alignment: .leading, spacing: 11) {
                stepTitle(3, "隐藏桌面与访达图标", "可选。需要一次系统授权，之后长期免打扰")

                Text("macOS 27 要求修改挂载配置的进程自身持有「完全磁盘访问权限」。安装一个极小的后台服务并授权一次，这块卷就会彻底不出现在桌面和访达里。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(AnchorPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)

                subStep(done: s.helperInstalled,
                        title: "安装后台服务",
                        detail: s.helperInstalled ? "com.anchor.helper 已就位"
                                                  : "约 110 KB，仅按需运行，空闲自动退出") {
                    Button(s.installing ? "安装中…" : (s.helperInstalled ? "重新安装" : "安装"), action: a.install)
                        .buttonStyle(SecondaryButtonStyle(tint: AnchorPalette.accent, compact: true))
                        .disabled(s.installing)
                }

                subStep(done: s.helperFDA,
                        title: "授予完全磁盘访问权限",
                        detail: s.helperFDA ? "已授权，可写入常驻挂载规则"
                                            : "在系统设置中把 anchord 加入列表并打开开关") {
                    HStack(spacing: 6) {
                        Button("打开设置", action: a.openFDA)
                            .buttonStyle(SecondaryButtonStyle(tint: AnchorPalette.accent2, compact: true))
                        Button("显示文件", action: a.revealHelper)
                            .buttonStyle(SecondaryButtonStyle(tint: AnchorPalette.muted, compact: true))
                            .disabled(!s.helperInstalled)
                    }
                }

                if let m = s.installMessage {
                    Text(m)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(AnchorPalette.warning)
                }

                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(AnchorPalette.success)
                    Text("不关闭 SIP、不安装驱动、不合并卷；卸载即完全还原。")
                        .font(.system(size: 10))
                        .foregroundStyle(AnchorPalette.faint)
                }
            }
        }
    }

    private func subStep<Actions: View>(done: Bool, title: String, detail: String,
                                        @ViewBuilder action: () -> Actions) -> some View {
        HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(done ? AnchorPalette.success : AnchorPalette.faint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AnchorPalette.text)
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(AnchorPalette.faint)
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            action()
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.white.opacity(0.025)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(AnchorPalette.stroke, lineWidth: 1))
    }

    private var startupRow: some View {
        GlassCard(padding: 10) {
            ToggleRow(symbol: "sunrise.fill", tint: AnchorPalette.info,
                      title: "登录时自动启动 Anchor",
                      subtitle: "保护与自动恢复需要在登录后运行",
                      isOn: s.loginItem, set: a.setLoginItem)
        }
    }

    private var footer: some View {
        VStack(spacing: 9) {
            HStack(spacing: 9) {
                Button(action: a.enable) {
                    HStack(spacing: 6) {
                        Image(systemName: s.didSetup ? "checkmark" : "anchor")
                            .font(.system(size: 11, weight: .bold))
                        Text(s.didSetup ? "保存并应用" : "启用内置化")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(s.selectedUUID.isEmpty || s.working)

                Button("完成", action: a.close)
                    .buttonStyle(SecondaryButtonStyle(compact: true))
            }
            HStack {
                Button("完全卸载并还原…", action: a.uninstall)
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(AnchorPalette.faint)
                Spacer()
                Text(s.helperFDA ? "隐藏能力已就绪" : "未授权时其余功能照常工作")
                    .font(.system(size: 10))
                    .foregroundStyle(s.helperFDA ? AnchorPalette.success : AnchorPalette.faint)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(AnchorPalette.bg.opacity(0.6))
        .overlay(Rectangle().fill(AnchorPalette.stroke.opacity(0.6)).frame(height: 1), alignment: .top)
    }

    private func stepTitle(_ n: Int, _ title: String, _ sub: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text("\(n)")
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color(hex: 0x06231F))
                .frame(width: 19, height: 19)
                .background(Circle().fill(AnchorPalette.heroGradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(AnchorPalette.text)
                Text(sub)
                    .font(.system(size: 10.5))
                    .foregroundStyle(AnchorPalette.faint)
            }
            Spacer()
        }
    }
}