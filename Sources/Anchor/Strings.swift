import Foundation

enum AnchorLang: String, CaseIterable {
    case zh, en

    /// Label of the toggle: the language you switch *to*.
    var switchLabel: String { self == .zh ? "EN" : "中文" }
}

/// Every user-facing string goes through here. The table is keyed by a stable
/// identifier so events can be stored untranslated and rendered in whichever
/// language is active when they are displayed.
enum L {
    private static let defaultsKey = "AnchorLang.v1"
    private static var override: AnchorLang?

    /// UserDefaults is thread-safe, so probing off the main thread can read it.
    static var lang: AnchorLang {
        if let override { return override }
        if let raw = UserDefaults.standard.string(forKey: defaultsKey),
           let l = AnchorLang(rawValue: raw) { return l }
        return (Locale.preferredLanguages.first ?? "en").hasPrefix("zh") ? .zh : .en
    }

    static func set(_ l: AnchorLang) {
        override = nil
        UserDefaults.standard.set(l.rawValue, forKey: defaultsKey)
    }

    /// Offscreen previews must not rewrite the user's persisted choice.
    static func preview(_ l: AnchorLang) { override = l }

    static func t(_ key: String, _ args: [String] = []) -> String {
        guard let entry = table[key] else { return key }
        var s = lang == .zh ? entry.0 : entry.1
        for (i, a) in args.enumerated() {
            // Arguments may themselves be keys (e.g. an eject verb stored on an
            // event), so history re-renders correctly after a language switch.
            let v = table[a].map { lang == .zh ? $0.0 : $0.1 } ?? a
            s = s.replacingOccurrences(of: "{\(i)}", with: v)
        }
        return s
    }

    private static let table: [String: (String, String)] = [
        // MARK: status item
        "status.tooltip": ("Anchor · {0}", "Anchor · {0}"),
        "health.unconfigured": ("待配置", "Not configured"),
        "health.offline": ("硬盘离线", "Disk offline"),
        "health.anchored": ("已内置化", "Internalized"),
        "health.visible": ("仍在访达中可见", "Still visible in Finder"),
        "health.misplaced": ("挂载位置待整理", "Mount needs tidying"),
        "health.busy": ("正在处理", "Working"),

        // MARK: status menu
        "menu.openDisk": ("打开数据盘", "Open Data Disk"),
        "menu.allowEject": ("允许本次弹出（120 秒）", "Allow Eject Once (120 s)"),
        "menu.remount": ("立即重新挂载", "Remount Now"),
        "menu.setup": ("设置与安装…", "Settings & Setup…"),
        "menu.quit": ("退出 Anchor", "Quit Anchor"),
        "menu.lang": ("切换语言 / Switch language", "Switch language / 切换语言"),

        // MARK: alerts
        "alert.pick.prompt": ("选择", "Choose"),
        "alert.pick.message": ("选择常驻挂载位置（建议为空文件夹）",
                               "Choose a permanent mount location (an empty folder works best)"),
        "alert.cancel": ("取消", "Cancel"),
        "alert.safeRemove.title": ("安全移除 {0}？", "Safely remove {0}?"),
        "alert.safeRemove.info": ("将解除保护并推出硬盘。重新连接后 Anchor 会自动恢复挂载。",
                                  "This releases protection and ejects the disk. Anchor restores the mount when you reconnect it."),
        "alert.safeRemove.ok": ("安全移除", "Remove"),
        "alert.uninstall.title": ("完全卸载 Anchor？", "Uninstall Anchor completely?"),
        "alert.uninstall.info": ("将移除常驻挂载规则、后台服务与登录启动，并把硬盘恢复为系统默认挂载方式。硬盘上的数据不会被删除。",
                                 "This removes the mount rule, the background service and the login item, and restores the disk to the default macOS mount. Your data is not touched."),
        "alert.uninstall.ok": ("卸载并还原", "Uninstall & Restore"),

        // MARK: panel
        "panel.tagline": ("外置盘 · 内置化", "External disk · Internalized"),
        "panel.settings": ("设置与安装", "Settings & Setup"),
        "panel.lang": ("切换语言", "Switch language"),
        "panel.retry": ("重试还原", "Retry Restore"),
        "panel.gbFree": ("GB 可用", "GB free"),
        "panel.used": ("已用", "Used"),
        "panel.total": ("总容量", "Total"),
        "panel.mountPath": ("常驻位置", "Mounted at"),
        "panel.hidden": ("已隐藏", "Hidden"),
        "panel.change": ("更改", "Change"),
        "panel.policy": ("常驻策略", "Policies"),
        "panel.protect.title": ("防止误推出", "Block accidental eject"),
        "panel.protect.sub": ("拦截访达 ⌘E、推出按钮与第三方卸载请求",
                              "Blocks Finder ⌘E, eject buttons and third-party unmounts"),
        "panel.hide.title": ("隐藏桌面与访达图标", "Hide from Desktop and Finder"),
        "panel.hide.sub.ok": ("卷不再出现在桌面、侧边栏与推出列表",
                              "The volume disappears from Desktop, sidebar and eject lists"),
        "panel.hide.sub.need": ("需要安装后台服务并授予磁盘权限",
                                "Needs the background service and Full Disk Access"),
        "panel.hide.badge": ("需授权", "Needs grant"),
        "panel.autoMount.title": ("开机自动挂载", "Mount at login"),
        "panel.autoMount.sub": ("登录即挂载到常驻位置，睡眠期间保持在线",
                                "Mounts at the permanent location on login and stays online through sleep"),
        "panel.autoRecover.title": ("异常自动恢复", "Auto-recover"),
        "panel.autoRecover.sub": ("掉线、重新连接或唤醒后自动恢复挂载",
                                  "Restores the mount after disconnects, reconnects or wake"),
        "panel.activity": ("动态", "Activity"),
        "panel.clear": ("清空", "Clear"),
        "panel.empty": ("暂无动态，一切安静", "Nothing yet — all quiet"),
        "panel.allowance": ("已放行弹出 · {0} 秒", "Eject allowed · {0} s"),
        "panel.revoke": ("立即恢复保护", "Restore protection"),
        "panel.openDisk": ("打开数据盘", "Open Data Disk"),
        "panel.menu.safeRemove": ("安全移除硬盘…", "Safely Remove Disk…"),
        "panel.volumeNone": ("未选择硬盘", "No disk selected"),
        "panel.mediaNone": ("在设置中选择一块外置硬盘", "Pick an external disk in Settings"),

        // MARK: setup window
        "setup.windowTitle": ("Anchor · 设置与安装", "Anchor · Settings & Setup"),
        "setup.title": ("把外置 SSD 变成第二块内置盘", "Turn your external SSD into a second internal disk"),
        "setup.subtitle": ("原生机制 · 不改系统安全设置 · 全程可还原",
                           "Native mechanisms · No security settings changed · Fully reversible"),
        "setup.step1.title": ("选择要内置化的硬盘", "Pick the disk to internalize"),
        "setup.step1.sub": ("只影响这一块卷，其他 U 盘照常使用",
                            "Only this volume is affected; other drives keep working"),
        "setup.rescan": ("重新扫描", "Rescan"),
        "setup.scanning": ("正在扫描外置硬盘…", "Scanning external disks…"),
        "setup.noDisk.title": ("没有检测到外置硬盘", "No external disk detected"),
        "setup.noDisk.sub": ("请连接硬盘，并确认它已格式化为 APFS 或 HFS+",
                             "Connect a disk and make sure it is formatted as APFS or HFS+"),
        "setup.step2.title": ("常驻挂载位置", "Permanent mount location"),
        "setup.step2.sub": ("脱离 /Volumes，像内置盘一样有一个固定入口",
                            "Leaves /Volumes behind and gets a fixed entry like an internal disk"),
        "setup.choose": ("选择…", "Choose…"),
        "setup.preset.hint": ("提示：启用后可把该文件夹拖到访达侧边栏，作为长期入口。",
                              "Tip: after enabling, drag the folder to the Finder sidebar as a permanent entry."),
        "setup.step3.title": ("隐藏桌面与访达图标", "Hide from Desktop and Finder"),
        "setup.step3.sub": ("可选。需要一次系统授权，之后长期免打扰",
                            "Optional. One system authorization, then it stays out of the way"),
        "setup.step3.body": ("macOS 27 要求修改挂载配置的进程自身持有「完全磁盘访问权限」。安装一个极小的后台服务并授权一次，这块卷就会彻底不出现在桌面和访达里。",
                             "macOS 27 requires the process that changes mount configuration to hold Full Disk Access. Install a tiny background service and grant it once, and this volume stops appearing on the Desktop and in Finder."),
        "setup.install.title": ("安装后台服务", "Install the background service"),
        "setup.install.done": ("com.anchor.helper 已就位", "com.anchor.helper is in place"),
        "setup.install.todo": ("约 110 KB，仅按需运行，空闲自动退出",
                               "About 110 KB, runs on demand and exits when idle"),
        "setup.install.btn": ("安装", "Install"),
        "setup.install.btnAgain": ("重新安装", "Reinstall"),
        "setup.install.btnBusy": ("安装中…", "Installing…"),
        "setup.fda.title": ("授予完全磁盘访问权限", "Grant Full Disk Access"),
        "setup.fda.done": ("已授权，可写入常驻挂载规则", "Granted — the mount rule can be written"),
        "setup.fda.todo": ("在系统设置中把 anchord 加入列表并打开开关",
                           "Add anchord to the list in System Settings and switch it on"),
        "setup.fda.open": ("打开设置", "Open Settings"),
        "setup.fda.reveal": ("显示文件", "Reveal File"),
        "setup.safety": ("不关闭 SIP、不安装驱动、不合并卷；卸载即完全还原。",
                         "No SIP changes, no drivers, no volume merging — uninstalling restores everything."),
        "setup.login.title": ("登录时自动启动 Anchor", "Launch Anchor at login"),
        "setup.login.sub": ("保护与自动恢复需要在登录后运行",
                            "Protection and auto-recovery need it running after login"),
        "setup.enable": ("启用内置化", "Enable Internalization"),
        "setup.save": ("保存并应用", "Save & Apply"),
        "setup.done": ("完成", "Done"),
        "setup.uninstall": ("完全卸载并还原…", "Uninstall & Restore…"),
        "setup.footerReady": ("隐藏能力已就绪", "Hiding is ready"),
        "setup.footerNotReady": ("未授权时其余功能照常工作", "Everything else works without the grant"),

        // MARK: events
        "ev.select": ("已选择目标硬盘", "Disk selected"),
        "ev.protect.on": ("已开启防误推出", "Eject protection on"),
        "ev.protect.on.detail": ("访达与快捷键的弹出请求将被拦截",
                                 "Finder and shortcut eject requests will be blocked"),
        "ev.protect.off": ("已关闭防误推出", "Eject protection off"),
        "ev.protect.off.detail": ("现在可以正常推出硬盘", "The disk can be ejected normally now"),
        "ev.autoMount.on": ("已开启自动挂载", "Auto-mount on"),
        "ev.autoMount.off": ("已关闭自动挂载", "Auto-mount off"),
        "ev.autoRecover.on": ("已开启异常自动恢复", "Auto-recovery on"),
        "ev.autoRecover.off": ("已关闭异常自动恢复", "Auto-recovery off"),
        "ev.hide.on": ("请求隐藏桌面与访达图标", "Hiding from Desktop and Finder"),
        "ev.hide.off": ("恢复访达中可见", "Visible in Finder again"),
        "ev.mountPoint": ("挂载位置已更改", "Mount location changed"),
        "ev.login.on": ("已加入登录启动", "Added to login items"),
        "ev.login.off": ("已取消登录启动", "Removed from login items"),
        "ev.login.fail": ("登录启动设置失败", "Login item failed"),
        "ev.fstab.ok": ("常驻挂载规则已写入", "Mount rule written"),
        "ev.fstab.detail": ("{0} · nobrowse={1}", "{0} · nobrowse={1}"),
        "ev.fstab.fail": ("写入挂载规则失败", "Failed to write the mount rule"),
        "ev.hideNotEffective": ("隐藏未生效", "Hiding not in effect"),
        "ev.hideNotEffective.detail": ("后台服务未安装或未获授权",
                                       "The background service is missing or not authorized"),
        "ev.hiding": ("正在隐藏桌面与访达图标", "Hiding from Desktop and Finder"),
        "ev.tidy": ("整理挂载状态", "Tidying the mount"),
        "ev.tidy.detail": ("{0} → {1}", "{0} → {1}"),
        "ev.tidy.fail": ("暂时无法整理挂载", "Cannot tidy the mount right now"),
        "ev.autoMount.fail": ("自动挂载未成功", "Auto-mount failed"),
        "ev.mounted": ("已挂载到常驻位置", "Mounted at the permanent location"),
        "ev.mounted.detail": ("{0} · 已隐藏", "{0} · hidden"),
        "ev.mounted.detailPlain": ("{0}", "{0}"),
        "ev.anchored": ("已按内置盘方式挂载", "Mounted as an internal disk"),
        "ev.anchored.detail": ("{0} · 桌面与访达已隐藏", "{0} · hidden from Desktop and Finder"),
        "ev.hideMount.fail": ("隐藏挂载失败", "Hidden mount failed"),
        "ev.enabled": ("内置化已启用", "Internalization enabled"),
        "ev.allowEject": ("已临时放行弹出", "Eject allowed temporarily"),
        "ev.allowEject.detail": ("120 秒内可正常推出", "You can eject for 120 seconds"),
        "ev.revoke": ("已恢复防误推出保护", "Eject protection restored"),
        "ev.safeRemoved": ("已安全移除", "Safely removed"),
        "ev.safeRemoved.detail": ("重新连接后会自动恢复", "It restores automatically when reconnected"),
        "ev.safeRemove.fail": ("安全移除失败", "Safe removal failed"),
        "ev.wake": ("系统已唤醒", "System woke up"),
        "ev.wake.detail": ("检查挂载状态", "Checking the mount"),
        "ev.helper.ok": ("后台服务已安装", "Background service installed"),
        "ev.helper.fail": ("后台服务安装失败", "Background service installation failed"),
        "ev.restore.fail": ("还原挂载未完成", "Restore not finished"),
        "ev.restored": ("已还原到系统默认位置", "Restored to the default location"),
        "ev.fstabDrop.fail": ("清除开机挂载规则失败", "Failed to remove the boot mount rule"),
        "ev.uninstall.fail": ("卸载未完成", "Uninstall not finished"),
        "ev.uninstalled": ("Anchor 已还原", "Anchor restored"),
        "ev.uninstalled.detail": ("硬盘恢复系统默认挂载方式", "The disk is back to the default macOS mount"),
        "ev.guard.allowed": ("已放行本次{0}", "Allowed this {0}"),
        "ev.guard.allowed.detail": ("临时授权窗口内", "Inside the temporary allowance window"),
        "ev.guard.blocked": ("拦截了一次{0}请求", "Blocked a {0} request"),
        "ev.guard.blocked.detail": ("常驻保护生效中", "Permanent protection is active"),
        "ev.guard.reason": ("Anchor 正在把此卷作为内置数据盘保护。如需移除，请在 Anchor 中选择「允许本次弹出」。",
                            "Anchor protects this volume as an internal data disk. To remove it, choose “Allow Eject Once” in Anchor."),
        "ev.launch": ("Anchor 已启动", "Anchor launched"),
        "ev.launch.detail": ("登录启动：{0}", "Login item: {0}"),
        "ev.statusIcon.rebuilt": ("状态栏图标已重建", "Menu bar icon rebuilt"),
        "ev.statusIcon.rebuilt.detail": ("系统未保留图标，已自动恢复", "The system dropped the icon; it was restored"),
        "verb.eject": ("推出", "eject"),
        "verb.unmount": ("卸载", "unmount"),
        "login.state.enabled": ("已启用", "enabled"),
        "login.state.disabled": ("未注册", "not registered"),
        "login.state.approval": ("待批准", "needs approval"),
        "login.state.unknown": ("未知", "unknown"),
        "login.approvalNeeded": ("请在系统设置 › 通用 › 登录项中允许 Anchor",
                                 "Allow Anchor in System Settings › General › Login Items"),

        // MARK: installer
        "installer.helperOk": ("后台服务已安装", "Background service installed"),
        "installer.helperRemoved": ("后台服务已移除", "Background service removed"),
        "installer.cancelled": ("已取消授权", "Authorization cancelled"),
        "installer.authFailed": ("授权失败", "Authorization failed"),
        "installer.noHelper": ("应用包内缺少 anchord", "anchord is missing from the app bundle"),

        // MARK: banners
        "banner.pickDisk": ("请先选择一块硬盘", "Pick a disk first"),
        "banner.hideNeedsHelper": ("隐藏图标需要后台服务与完全磁盘访问权限",
                                   "Hiding needs the background service and Full Disk Access"),
        "banner.hideNeedsGrant": ("已挂载，但隐藏图标需要授权后台服务",
                                  "Mounted, but hiding needs the authorized background service"),
        "banner.fstabFail": ("写入挂载规则失败", "Failed to write the mount rule"),
        "banner.loginFail": ("开机启动设置失败：{0}", "Login item failed: {0}"),
        "banner.uninstallHelperFail": ("卸载后台服务失败：{0}", "Failed to remove the background service: {0}"),
        "banner.safeRemoved": ("硬盘已安全移除，重新连接后自动恢复",
                               "Disk removed safely — it restores when reconnected"),
        "banner.safeRemoveFail": ("移除失败，可能有程序正在使用该硬盘",
                                  "Removal failed — something may be using the disk"),
        "restore.msg.unmounted": ("硬盘已卸载：重新连接或点此挂载",
                                  "Disk is unmounted: reconnect it or click to mount"),
        "restore.msg.still": ("还原未完成：硬盘仍在 {0}，点此重试",
                              "Restore incomplete: the disk is still at {0} — click to retry"),

        // MARK: system
        "vol.unnamed": ("未命名卷", "Untitled volume"),
        "vol.ssd": ("外置 SSD", "External SSD"),
        "vol.hdd": ("外置硬盘", "External disk"),
        "vol.unknown": ("未知", "Unknown"),
        "sys.timeout": ("超时 {0}s ", "timeout {0}s "),
        "helper.notRunning": ("后台服务未运行", "The background service is not running"),
        "helper.interrupted": ("后台服务连接中断", "Background service connection interrupted"),
        "helper.timedOut": ("后台服务响应超时", "Background service timed out"),
        "restore.trace.current": ("当前 {0} nobrowse={1}", "currently {0} nobrowse={1}"),
        "restore.trace.unmounted": ("未挂载", "not mounted")
    ]
}
