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
                Text(L.t("setup.title"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AnchorPalette.text)
                Text(L.t("setup.subtitle"))
                    .font(.system(size: 11))
                    .foregroundStyle(AnchorPalette.faint)
            }
            Spacer()
            Button(action: a.toggleLang) { Text(L.lang.switchLabel) }
                .buttonStyle(LangButtonStyle())
                .help(L.t("panel.lang"))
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
                    stepTitle(1, L.t("setup.step1.title"), L.t("setup.step1.sub"))
                    Button(L.t("setup.rescan"), action: a.rescan)
                        .buttonStyle(SecondaryButtonStyle(tint: AnchorPalette.muted, compact: true))
                        .disabled(s.scanning)
                }
                if s.scanning {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L.t("setup.scanning"))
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
                            Text(L.t("setup.noDisk.title"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(AnchorPalette.text)
                            Text(L.t("setup.noDisk.sub"))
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
                stepTitle(2, L.t("setup.step2.title"), L.t("setup.step2.sub"))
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
                    Button(L.t("setup.choose"), action: a.pickFolder)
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
                Text(L.t("setup.preset.hint"))
                    .font(.system(size: 10))
                    .foregroundStyle(AnchorPalette.faint)
            }
        }
    }

    private var privacyStep: some View {
        GlassCard(padding: 14, glow: s.helperFDA ? AnchorPalette.success : AnchorPalette.warning) {
            VStack(alignment: .leading, spacing: 11) {
                stepTitle(3, L.t("setup.step3.title"), L.t("setup.step3.sub"))

                Text(L.t("setup.step3.body"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(AnchorPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)

                subStep(done: s.helperInstalled,
                        title: L.t("setup.install.title"),
                        detail: s.helperInstalled ? L.t("setup.install.done")
                                                  : L.t("setup.install.todo")) {
                    Button(s.installing ? L.t("setup.install.btnBusy")
                                        : (s.helperInstalled ? L.t("setup.install.btnAgain")
                                                             : L.t("setup.install.btn")), action: a.install)
                        .buttonStyle(SecondaryButtonStyle(tint: AnchorPalette.accent, compact: true))
                        .disabled(s.installing)
                }

                subStep(done: s.helperFDA,
                        title: L.t("setup.fda.title"),
                        detail: s.helperFDA ? L.t("setup.fda.done")
                                            : L.t("setup.fda.todo")) {
                    HStack(spacing: 6) {
                        Button(L.t("setup.fda.open"), action: a.openFDA)
                            .buttonStyle(SecondaryButtonStyle(tint: AnchorPalette.accent2, compact: true))
                        Button(L.t("setup.fda.reveal"), action: a.revealHelper)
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
                    Text(L.t("setup.safety"))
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
                      title: L.t("setup.login.title"),
                      subtitle: L.t("setup.login.sub"),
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
                        Text(s.didSetup ? L.t("setup.save") : L.t("setup.enable"))
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(s.selectedUUID.isEmpty || s.working)

                Button(L.t("setup.done"), action: a.close)
                    .buttonStyle(SecondaryButtonStyle(compact: true))
            }
            HStack {
                Button(L.t("setup.uninstall"), action: a.uninstall)
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(AnchorPalette.faint)
                Spacer()
                Text(s.helperFDA ? L.t("setup.footerReady") : L.t("setup.footerNotReady"))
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