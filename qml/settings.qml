import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import RinUI
import ClassWidgets.Plugins

/*!
    Kryon 自动化 —— 自动化规则编辑界面。

    模型：自动化 = 触发器列表（任一触发）+ 规则集（全部/任一满足，可取反）
           + 行动列表（顺序执行）+ 恢复开关。
    每种触发器 / 规则 / 行动都有专属字段（下拉 / 开关 / 数字 / 文本 / 时间），
    选择类型后自动显示对应选项，不再使用通用参数框。
*/

PluginPage {
    id: page
    pluginId: "com.kryon.automations"
    title: "丰富的自动化"

    // 页头只留工具按钮：「随机点名联动 / 系统通知」两个开关已收进
    // 主界面的「扩展功能」折叠列表（见下方 SettingsLayout）。
    extraHeaderItems: RowLayout {
        spacing: 8

        Button {
            text: "全屏播放文字"
            onClicked: if (backend && backend.openScrollTextEditor) backend.openScrollTextEditor()
        }

        Button {
            text: "窗口调试"
            onClicked: if (backend) backend.openWindowDebugger()
        }
    }

    // ── 类型清单（顺序 = 后端常量表）────────────────────────
    // 扩展功能开关：关闭时三个模块都不出现对应项
    property bool rollcallExt: false      // 随机点名联动（依赖 com.rollcall）
    property bool sysNotifyExt: true      // 系统通知（发系统通知 / 收到通知时 / 通知条件）
    // 已被用户关掉的界面提示（key → true），由引擎持久化
    property var hintDismissed: ({})

    function dismissHint(key) {
        var h = {}
        var cur = page.hintDismissed || ({})
        for (var k in cur) h[k] = cur[k]
        h[key] = true
        page.hintDismissed = h
        if (backend && backend.dismissHint) backend.dismissHint(key)
    }

    readonly property var trigTypes: {
        var a = ["time", "interval", "class_start", "class_end", "break_start",
            "after_school", "status_change", "before_class", "app_start", "signal", "alarm", "sys_change", "boot",
            "idle", "time_range"]
        if (page.sysNotifyExt) a = a.concat(["notif_new"])
        if (page.rollcallExt) a = a.concat(["rollcall_start", "rollcall_picked"])
        return a
    }
    readonly property var trigLabels: {
        var a = ["定时", "间隔触发", "上课时", "下课时", "课间休息时",
            "放学时", "时间状态变化时", "上课前", "应用启动时", "收到信号", "闹钟", "系统设置变化时", "开机后",
            "长时间未触碰电脑", "时间段内"]
        if (page.sysNotifyExt) a = a.concat(["收到系统通知时"])
        if (page.rollcallExt) a = a.concat(["随机点名开始", "随机点名出结果后"])
        return a
    }

    readonly property var ruleTypes: {
        var a = ["always_true", "always_false", "today_is", "later_than", "earlier_than", "idle",
            "current_subject", "next_subject", "prev_subject", "current_status",
            "foreground_window", "flag_is", "current_teacher", "next_teacher", "sys_setting", "media",
            "time_between"]
        if (page.sysNotifyExt) a = a.concat(["notif"])
        if (page.rollcallExt) a = a.concat(["rollcall_config"])
        return a
    }

    // 系统设置条件（与 win_settings.SYS_RULE_KEYS 一致）
    property var sysKeys: ["theme_apps", "theme_system", "ac_power", "battery_percent", "network"]
    property var sysKeyLabels: ["应用主题（深/浅）", "系统主题（深/浅）", "电源（接电/电池）",
        "电池电量 %", "网络"]
    property var sysValueMap: {
        "theme_apps": ["light", "dark"],
        "theme_system": ["light", "dark"],
        "ac_power": ["ac", "battery"],
        "network": ["online", "offline"]
    }
    property var sysValueLabelMap: {
        "theme_apps": ["浅色", "深色"],
        "theme_system": ["浅色", "深色"],
        "ac_power": ["接电源", "用电池"],
        "network": ["已连接", "未连接"]
    }
    function sysValueOptions(k) { return sysValueMap[k] || [] }
    function sysValueLabels(k) { return sysValueLabelMap[k] || [] }
    function sysIsNumber(k) { return k === "battery_percent" }
    property var sysOps: ["==", "!=", ">", ">=", "<", "<="]
    property var sysOpLabels: ["是", "不是", "大于", "大于等于", "小于", "小于等于"]
    readonly property var ruleLabels: {
        var a = ["总是为真", "总是为假", "今天是…", "时间晚于…", "时间早于…", "电脑空闲…",
            "当前科目是", "下节课科目是", "上节课科目是", "当前时间状态是", "前台窗口…", "读标志…",
            "当前教师是", "下节课教师是", "系统设置…", "媒体状态", "时间在…之间"]
        if (page.sysNotifyExt) a = a.concat(["系统通知…"])
        if (page.rollcallExt) a = a.concat(["随机点名配置…"])
        return a
    }

    readonly property var actTypes: {
        var a = ["run", "notify", "wait", "broadcast", "set_flag",
            "set_config", "lock", "restart", "open_settings", "open_url", "set_default_app",
            "set_theme", "power", "volume", "media", "app",
            "countdown"]
        if (page.sysNotifyExt) a = a.concat(["sys_notify"])
        if (page.rollcallExt) a = a.concat(["rollcall_roll", "rollcall_set", "rollcall_close"])
        a = a.concat(["lesson_mode"])
        a = a.concat(["scroll_text"])
        a = a.concat(["confirm"])
        return a
    }
    readonly property var actLabels: {
        var a = ["运行命令/程序", "自动化提醒", "等待", "广播信号", "设标志",
            "设置配置项", "锁定配置项", "重启主程序", "打开系统设置页", "打开网页",
            "设置默认打开方式", "切换深/浅色主题", "电源", "音量", "媒体控制", "应用管理", "倒计时提醒"]
        if (page.sysNotifyExt) a = a.concat(["发系统通知"])
        if (page.rollcallExt) a = a.concat(["触发随机点名", "设置随机点名", "关闭点名窗口"])
        a = a.concat(["课程展示模式"])
        a = a.concat(["全屏播放文字"])
        a = a.concat(["确认/取消弹窗"])
        return a
    }
    // 全屏播放文字的速度 / 字号档位（与 scroll_text.py 保持一致）
    property var scrollSpeeds: ["slow", "normal", "fast"]
    property var scrollSpeedLabels: ["慢", "正常", "快"]
    property var scrollSizes: ["small", "normal", "large"]
    property var scrollSizeLabels: ["小", "中", "大"]
    property var scrollModes: ["full", "banner"]
    property var scrollModeLabels: ["全屏", "顶部横幅"]
    // 课程展示模式（联动 com.yersmagit.lessonsdisplayer）
    property var lessonModes: ["whiteboard", "blackboard", "exit"]
    property var lessonModeLabels: ["白板模式", "息屏模式", "退出特殊模式"]

    // ── 随机点名（com.rollcall）配置项清单（顺序 = 后端 ROLLCALL_SETTERS）
    property var rollcallKeys: ["luck_enabled", "no_repeat", "animation_seconds",
        "notify_duration", "window_visible", "float_mode", "click_hide",
        "button_width", "button_height", "mode"]
    property var rollcallLabels: ["概率抽点（按权重）", "一轮之内不重复", "滚动动画时长（秒）",
        "播报停留时长（秒）", "显示悬浮按钮", "浮窗模式", "点击后隐藏",
        "按钮宽度", "按钮高度", "表现形式"]
    property var rollcallBoolKeys: ["luck_enabled", "no_repeat", "window_visible",
                                    "float_mode", "click_hide"]
    function rollcallIsBool(k) { return page.rollcallBoolKeys.indexOf(k) >= 0 }

    // 主题模式 / 范围（与 win_settings.THEME_MODES / THEME_SCOPES 一致）
    // 电源 / 音量（与 win_settings.POWER_MODES / VOLUME_MODES 一致）
    property var powerModes: ["poweroff", "restart", "logoff", "sleep", "hibernate"]
    property var powerLabels: ["关机", "重启", "注销", "睡眠", "休眠"]
    // 媒体控制 / 媒体状态（与 media.py 一致）
    property var mediaActions: ["toggle", "play", "pause", "prev", "next", "stop"]
    property var mediaActionLabels: ["播放 / 暂停", "播放", "暂停", "上一首", "下一首", "停止"]
    property var mediaKeys: ["playing", "title", "artist"]
    property var mediaKeyLabels: ["是否在播放", "曲名", "歌手"]
    // 系统通知（与 notify.py 一致）
    property var notifKeys: ["app", "text"]
    property var notifKeyLabels: ["应用名", "内容"]
    property var notifOps: ["==", "!="]
    property var notifOpLabels: ["包含", "不包含"]
    property var volumeModes: ["up", "down", "mute", "set"]
    property var volumeLabels: ["增大", "减小", "静音（切换）", "设为指定值 %"]
    property var themeModes: ["light", "dark", "toggle"]
    property var themeModeLabels: ["浅色", "深色", "切换"]
    property var themeScopes: ["both", "apps", "system"]
    property var themeScopeLabels: ["全部（应用+系统）", "仅应用", "仅系统"]

    // 系统设置页（值 = ms-settings: 后面那段，与 win_settings.SETTINGS_PAGES 一致）
    property var settingsPages: ["personalization", "colors", "themes", "display",
        "sound", "notifications", "powersleep", "batterysaver", "network",
        "network-wifi", "bluetooth", "datetime", "language", "appsfeatures",
        "defaultapps", "windowsupdate", "privacy", "gaming-gamebar",
        "easeofaccess", "about"]
    property var settingsPageLabels: ["个性化", "颜色", "主题", "显示", "声音",
        "通知", "电源和睡眠", "电池", "网络状态", "WLAN", "蓝牙", "日期和时间",
        "语言", "应用", "默认应用", "Windows 更新", "隐私", "游戏栏",
        "辅助功能", "关于"]

    // ── 下拉选项（值数组与后端约定一致）────────────────────
    property var statusLabels: ["上课", "课间休息", "放学后", "活动", "预备"]
    property var statusValues: ["class", "break", "free", "activity", "preparation"]

    property var weekLabels: ["周一", "周二", "周三", "周四", "周五", "周六", "周日", "周末", "工作日"]
    property var weekValues: ["1", "2", "3", "4", "5", "6", "7", "weekend", "weekday"]

    property var winStateLabels: ["任意", "最大化", "全屏"]
    property var winStateValues: ["", "maximized", "fullscreen"]

    property var matchLabels: ["包含", "等于"]
    property var matchValues: ["contains", "equals"]

    property var levelLabels: ["普通提示", "上下课/状态", "警告", "系统"]
    property var levelValues: ["0", "1", "2", "3"]

    property var anchorLabels: ["左上", "中上", "右上", "左下", "中下", "右下"]
    property var anchorValues: ["top_left", "top_center", "top_right",
        "bottom_left", "bottom_center", "bottom_right"]

    property var layerLabels: ["置顶", "置底", "普通"]
    property var layerValues: ["top", "bottom", "normal"]

    property var precisionLabels: ["秒", "分"]
    property var precisionValues: ["second", "minute"]

    property var tapLabels: ["隐藏", "切换迷你模式", "浮窗"]
    property var tapValues: ["hide", "mini_mode", "floating_widget"]

    property var lockLabels: ["锁定", "解锁"]
    property var lockValues: ["lock", "unlock"]

    // ── 配置键（设置配置项 / 锁定配置项）────────────────────
    property var configKeys: [
        {"key": "preferences.mini_mode", "label": "迷你模式", "kind": "bool"},
        {"key": "preferences.lighting_effect", "label": "光影效果", "kind": "bool"},
        {"key": "interactions.hide.state", "label": "隐藏小组件", "kind": "bool"},
        {"key": "interactions.hide.in_class", "label": "课堂中隐藏", "kind": "bool"},
        {"key": "interactions.hide.maximized", "label": "最大化时隐藏", "kind": "bool"},
        {"key": "interactions.hide.fullscreen", "label": "全屏时隐藏", "kind": "bool"},
        {"key": "interactions.hover_fade", "label": "悬停淡出", "kind": "bool"},
        {"key": "notifications.enabled", "label": "通知开关", "kind": "bool"},
        {"key": "preferences.current_theme", "label": "主题", "kind": "theme"},
        {"key": "preferences.widgets_anchor", "label": "停靠位置", "kind": "anchor"},
        {"key": "preferences.widgets_layer", "label": "层级", "kind": "layer"},
        {"key": "preferences.countdown_precision", "label": "倒计时精度", "kind": "precision"},
        {"key": "interactions.hide.action", "label": "隐藏行为", "kind": "tap"},
        {"key": "interactions.tapped_action", "label": "点击行为", "kind": "tap"},
        {"key": "preferences.current_preset", "label": "组件方案", "kind": "preset"},
        {"key": "preferences.opacity", "label": "不透明度", "kind": "float01"},
        {"key": "notifications.volume", "label": "通知音量", "kind": "float01"},
        {"key": "preferences.scale_factor", "label": "缩放", "kind": "floatScale"},
        {"key": "preferences.widgets_offset_x", "label": "水平偏移", "kind": "int"},
        {"key": "preferences.widgets_offset_y", "label": "垂直偏移", "kind": "int"}
    ]
    property var keyLabels: configKeys.map(function (e) { return e.label })

    // ── 数据 ────────────────────────────────────────────────
    property var rules: []
    property int current: -1
    property int trigVersion: 0
    property int ruleVersion: 0
    property int actVersion: 0
    property int trigCount: 0
    property int ruleCount: 0
    property int actCount: 0
    property string statusText: ""
    // 保存结果用 InfoBar 表达（RinUI 的写法），标题/正文/成败分开存
    property string statusTitle: ""
    property bool statusOk: true
    // 导入流程：选中文件的路径，以及文件里的条数（供确认框显示）
    property string importPath: ""
    property int importCount: 0
    property var flags: ({})
    property var subjects: []
    property var teachers: []
    property var themeIds: []
    property var themeNames: []
    property var presets: []

    // ── 已安装应用（「打开应用」行动用，首次需要时枚举一次）──
    property var apps: []
    property var appTargets: []
    property var appLabels: []
    property bool appsLoaded: false

    // ── 卡片外观（圆角取主题窗口圆角的两倍；主题默认只有 3，太方了）──
    readonly property int cardRadius: {
        var t = Theme.currentTheme
        if (t && t.appearance && t.appearance.windowRadius) return t.appearance.windowRadius * 2
        return 14
    }
    // 卡片宽度按页面内容宽度算，不依赖 Flow 自身宽度（避免布局循环）
    readonly property real gridWidth: Math.min(page.width - (page.horizontalPadding || 56) * 2,
                                               page.wrapperWidth || 1000)
    readonly property real cardWidth: Math.max(200, Math.min(280, (gridWidth - 14) / 2))
    readonly property int cardHeight: 120

    // 应用挑选弹窗：appPicking 控制显隐，appPickNonce 用于通知编辑器接收结果
    // （用计数器而不是直接监听值，避免连续选同一个值时不再触发）
    property bool appPicking: false
    property var appPickValue: ""
    // 谁发起的挑选：弹窗结果只回填这一行，避免多行一起被改写
    property var appPickOwner: null
    property int appPickNonce: 0

    // 多个规则集（rulesets）：rsCount 是外层行数，rsVersion 变更时各规则集重算自己的行数
    property int rsCount: 0
    property int rsVersion: 0

    // 通用列表挑选（科目/教师/主题/预设/配置项…）：与「选择应用」同一套写法
    property bool listPicking: false
    property var listPickCombo: null
    property var listPickLabels: []
    property string listPickTitle: ""
    property int listPickIndex: -1
    property string listPickValue: ""

    function acceptAppPick() {
        appPickNonce++
        appPicking = false
    }

    function openListPick(combo, labels, title) {
        page.listPickCombo = combo
        page.listPickLabels = labels || []
        page.listPickTitle = title || "选择"
        page.listPickIndex = -1
        page.listPickValue = ""
        if (combo && combo.currentIndex >= 0 && combo.currentIndex < page.listPickLabels.length) {
            page.listPickIndex = combo.currentIndex
            page.listPickValue = String(page.listPickLabels[combo.currentIndex])
        }
        listPickSearch.text = ""
        listPickFilter.refresh()
        page.listPicking = true
    }
    function acceptListPick(i) {
        if (!page.listPickCombo) { page.listPicking = false; return }
        if (i < 0) return
        page.listPickCombo.currentIndex = i
        page.listPickCombo.activated(i)      // 下拉原本的处理逻辑照常执行
        page.listPicking = false
    }

    // ── 编辑草稿（点卡片打开上浮编辑页，取消即丢弃）─────────
    property bool editing: false
    property var draft: null
    property bool draftIsNew: false
    property int draftIndex: -1
    property bool closing: false
    // 卡片状态点数据：引擎当前「已生效」的 uid 列表（红=停用 / 绿=运行中 / 蓝=待命）
    property var activeUids: []

    // 页面构造期不做任何取数：不启动「加载后自动枚举应用」的定时器，
    // 也不在构造中调用 Python 槽。等宿主把 backend 绑定
    // （PluginBackendBridge.get_backend(pluginId)）求值稳定、整页建好之后，
    // 再回到事件循环里取数——避免「构造中重入 Python/QML 边界」。
    Component.onCompleted: firstLoad.start()
    // backend 一到也不马上取数：同样推到页面完全建好之后（与 firstLoad 合并成一次）。
    onBackendChanged: { if (backend) firstLoad.restart() }
    // 编辑面板被挂到窗口根节点（见 editorDialog 的 parent），不会随本页一起销毁；
    // 离开本页时把它收掉，避免残留一层全屏遮罩。
    Component.onDestruction: {
        if (editorDialog) {
            editorDialog.visible = false
            editorDialog.parent = page
        }
    }

    function cur() {
        // 编辑页打开时，所有字段写进草稿；点「保存」才写回配置，取消即丢弃。
        if (page.editing && page.draft) return page.draft
        return (page.current >= 0 && page.current < page.rules.length) ? page.rules[page.current] : null
    }

    function cloneRule(r) {
        try { return JSON.parse(JSON.stringify(r)) } catch (e) { return r }
    }


    function reload() {
        if (!backend) return
        try { page.rules = JSON.parse(backend.getRulesJson() || "[]") } catch (e) { page.rules = [] }
        try { page.flags = JSON.parse(backend.getFlagsJson() || "{}") } catch (e) { page.flags = ({}) }
        try { page.presets = JSON.parse(backend.getPresetsJson() || "[]") } catch (e) { page.presets = [] }
        try {
            var sub = JSON.parse(backend.getSubjectsJson() || "{}")
            page.subjects = sub.subjects || []
            page.teachers = sub.teachers || []
        } catch (e) { page.subjects = []; page.teachers = [] }
        try {
            var th = JSON.parse(backend.getThemesJson() || "[]")
            page.themeIds = th.map(function (e) { return e[0] })
            page.themeNames = th.map(function (e) { return e[1] || e[0] })
        } catch (e) { page.themeIds = []; page.themeNames = [] }
        try {
            var hints = JSON.parse(backend.getHintsJson ? backend.getHintsJson() : "{}")
            page.hintDismissed = (hints && typeof hints === "object") ? hints : ({})
        } catch (e) { page.hintDismissed = ({}) }
        statusText = ""
        statusTitle = ""
        if (page.visible) page.pollActive()
    }

    function loadRule() {
        var r = page.cur()
        if (!r) return
        nameField.text = r.name || ""
        descField.text = r.description || ""
        enabledSwitch.checked = !!r.enabled
        revertSwitch.checked = !!r.revert
        // 兼容旧数据：以前是单个 ruleset，现在统一迁移成 rulesets 数组
        if (!r.rulesets || !r.rulesets.length) {
            r.rulesets = [ r.ruleset || {"enabled": false, "mode": "all", "reversed": false, "rules": []} ]
        }
        if (!r.rulesetMode) r.rulesetMode = "all"
        rsGroupMode.currentIndex = (r.rulesetMode === "any") ? 1 : 0
        var totalRules = 0
        for (var ri = 0; ri < r.rulesets.length; ri++)
            totalRules += (((r.rulesets[ri] || {}).rules) || []).length
        page.trigCount = (r.triggers || []).length
        page.ruleCount = totalRules
        page.actCount = (r.actions || []).length
        page.rsCount = r.rulesets.length
        page.trigVersion++
        page.rsVersion++          // 先让外层重算行数（内层 Repeater 因此建行）
        page.ruleVersion++        // 再让每一行回填字段
        page.actVersion++
    }

    function save() {
        if (!backend) return false
        // 一次保存只做一件事：把整份规则交给引擎（去重、合并落盘都由引擎负责）。
        // 以前这里还留了一段「把每条 notify 行动的 p5/p6 打印出来」的诊断循环，
        // 每次保存都把全部规则翻一遍写日志 —— 调完那个 bug 就该删掉的死代码。
        var ok = backend.saveRulesJson(JSON.stringify(page.rules))
        page.statusOk = ok
        page.statusTitle = ok ? "已保存" : "保存失败"
        statusText = ok ? ("共 " + page.rules.length + " 条自动化，已写入配置。")
                        : "写入配置失败，详见主程序日志。"
        if (ok) saveTimer.restart()
        return ok
    }

    // ── 导出 / 导入（规则可以在机器之间搬）──────────────────
    // 文件选择框由 Python 侧打开；这里只管按钮、确认框和结果提示。

    function setStatus(title, text, ok) {
        page.statusOk = !!ok
        page.statusTitle = title || ""
        statusText = text || ""
        if (ok) saveTimer.restart()
    }

    function beginExport() {
        if (!backend || !backend.pickExportPath || !backend.exportRules) return
        if (page.rules.length === 0) {
            page.setStatus("没有可导出的规则", "先新建一条自动化，再点「导出」。", false)
            return
        }
        var path = backend.pickExportPath()
        if (!path) return                       // 用户取消了
        var res = {}
        try { res = JSON.parse(backend.exportRules(path) || "{}") } catch (e) { res = {} }
        if (res.ok)
            page.setStatus("已导出", "共 " + res.count + " 条自动化已写入文件。", true)
        else
            page.setStatus("导出失败", res.message || "详见主程序日志。", false)
    }

    function beginImport() {
        if (!backend || !backend.pickImportPath || !backend.importRules) return
        page.importPath = ""                    // 先清掉上一次的残留
        var path = backend.pickImportPath()
        if (!path) return                       // 用户取消了
        var info = {}
        try { info = JSON.parse(backend.previewImport(path) || "{}") } catch (e) { info = {} }
        if (!info.ok) {
            page.setStatus("导入失败", info.message || "这个文件读不出来。", false)
            return
        }
        page.importPath = path
        page.importCount = info.count || 0
        var names = info.names || []
        var preview = names.length > 0
                      ? ("例如：" + names.join("、") + (page.importCount > names.length ? " …" : ""))
                      : ""
        importSummary.text = "文件里有 " + page.importCount + " 条自动化。" + (preview ? "\n" + preview : "")
        importMerge.checked = true            // 每次打开都回到最常用的默认值
        importDisable.checked = false
        importDialog.open()
    }

    function doImport() {
        var path = page.importPath
        page.importPath = ""
        if (!path || !backend || !backend.importRules) return
        var mode = importReplace.checked ? "replace" : "merge"
        var disabled = importDisable.checked
        var res = {}
        try { res = JSON.parse(backend.importRules(path, mode, disabled) || "{}") } catch (e) { res = {} }
        if (!res.ok) {
            page.setStatus("导入失败", res.message || "详见主程序日志。", false)
            return
        }
        page.reload()                           // 规则变了：卡片重新读一遍
        if (res.added > 0) {
            var extra = res.skipped > 0 ? ("，跳过 " + res.skipped + " 条重复/无效的") : ""
            if (disabled) extra += "，并已设为停用"
            if (res.warning) extra += "（注意：" + res.warning + "）"
            page.setStatus("已导入",
                           "新增 " + res.added + " 条" + extra + "，当前共 " + res.total + " 条自动化。",
                           !res.warning)
        } else {
            page.setStatus("没有导入", res.message || "全部重复，未做改动。", true)
        }
    }

    // ── 卡片：右下角开关 & 右上角状态点 ────────────────────────
    function setRuleEnabled(i, on) {
        if (i < 0 || i >= page.rules.length) return
        // 用副本替换整个数组：让卡片的开关 / 状态点绑定重新求值
        var list = page.rules.slice()
        var item = page.cloneRule(list[i]) || {}
        item.enabled = !!on
        list[i] = item
        page.rules = list
        page.save()
    }

    // 状态点颜色一律取主题里的 System 色（与 RinUI 保持一致），不写死色值，
    // 深/浅主题切换时自动跟着变。
    function cardStateColor(ruleObj) {
        var c = Theme.currentTheme.colors
        if (!ruleObj) return c.systemNeutralColor
        if (!ruleObj.enabled) return c.systemCriticalColor        // 红：已停用
        var uids = page.activeUids || []
        for (var i = 0; i < uids.length; i++)
            if (uids[i] === ruleObj.uid) return c.systemSuccessColor  // 绿：运行中
        return c.primaryColor                                     // 蓝：待命
    }

    // 轮询引擎「当前已生效」的自动化，驱动卡片绿点
    // 引擎在后台自动停用某条自动化时，只重载规则列表，不碰编辑中的草稿
    Connections {
        target: backend
        function onRulesChanged() {
            if (!backend)
                return
            try {
                page.rules = JSON.parse(backend.getRulesJson() || "[]")
            } catch (e) {
                // 解析失败就保持原样
            }
        }
    }

    function pollActive() {
        if (!backend) { page.activeUids = []; return }
        try { page.activeUids = JSON.parse(backend.activeRuleUidsJson() || "[]") }
        catch (e) { page.activeUids = [] }
    }

    // 只在页面真的显示时轮询：以前不管页面在不在前台都每秒跨一次
    // QML/Python 边界、把整页卡片的状态点重算一遍 —— 切开页面后纯属空转。
    Timer {
        id: activePoll
        interval: 1000
        repeat: true
        running: page.visible && !!backend
        onTriggered: page.pollActive()
    }

    Connections {
        target: page
        function onVisibleChanged() { if (page.visible) page.pollActive() }
    }

    // ── 编辑页开合（草稿式：改动先落在草稿上）────────────────
    function openEditor(i) {
        if (i < 0 || i >= page.rules.length) return
        page.current = i
        page.draftIndex = i
        page.draftIsNew = false
        page.draft = page.cloneRule(page.rules[i])
        page.editing = true
        statusText = ""
        statusTitle = ""
        // 先只把面板建出来，数据留到下一个事件循环再填。
        // 否则 Repeater 会在「创建 delegate 的过程中」被要求换 Loader 组件、
        // 写字段，属于视图构建中途改数据，主程序会在这条路径上崩溃。
        editorDialog.open()
        Qt.callLater(page.loadRule)
    }

    function applyDraft() {
        if (page.draftIndex < 0 || page.draftIndex >= page.rules.length) return false
        var list = page.rules.slice()
        list[page.draftIndex] = page.draft
        page.rules = list
        return page.save()
    }

    function closeEditor(saveIt) {
        if (page.closing) return          // 面板收起时也会走到这里，防重入
        page.closing = true
        var ok = true
        if (saveIt) {
            ok = page.applyDraft()        // 保存失败就留在编辑页，别悄悄丢掉改动
        } else if (page.draftIsNew && page.draftIndex >= 0 && page.draftIndex < page.rules.length) {
            var keep = page.rules.slice()            // 新建后取消 → 不留空壳
            keep.splice(page.draftIndex, 1)
            page.rules = keep
            page.save()
        }
        if (ok) {
            page.editing = false
            page.draft = null
            page.draftIsNew = false
            page.draftIndex = -1
            page.current = -1
            editorDialog.close()
        }
        page.closing = false
    }

    function testDraft() {
        if (!backend) return
        var i = page.draftIndex
        if (!page.applyDraft()) return
        backend.fireRuleNow(i)
        page.statusOk = true
        page.statusTitle = "已试运行"
        statusText = "已试运行一次，详情见主程序日志。"
    }

    function askDelete() {
        if (page.draftIndex < 0 || page.draftIndex >= page.rules.length) return
        var nm = page.rules[page.draftIndex].name || "未命名"
        confirmText.text = "确定要删除「" + nm + "」吗？删除后无法撤销。"
        confirmDialog.open()
    }

    function doDelete() {
        var i = page.draftIndex
        if (i >= 0 && i < page.rules.length) {
            var keep = page.rules.slice()
            keep.splice(i, 1)
            page.rules = keep
        }
        page.editing = false
        page.draft = null
        page.draftIsNew = false
        page.draftIndex = -1
        page.current = -1
        page.save()
        confirmDialog.close()
        editorDialog.close()
    }

    function addRule() {
        var fresh = {
            "uid": "", "name": "新自动化", "description": "", "enabled": true, "revert": false,
            "triggers": [{"type": "class_start", "p1": "", "p2": "", "p3": "", "p4": ""}],
            "rulesets": [{"enabled": false, "mode": "all", "reversed": false, "rules": []}],
            "rulesetMode": "all",
            "actions": [{"type": "set_config", "p1": "interactions.hide.state", "p2": "true", "p3": "", "p4": ""}]
        }
        // 注意：一律重新赋值一个新数组，不用原地 push/splice。
        // 原地改不会触发属性变更通知，而且会让 Repeater 在事件派发中途重建 item。
        var list = page.rules.slice()
        list.push(fresh)
        page.rules = list
        var i = list.length - 1
        page.current = i
        page.draftIndex = i
        page.draftIsNew = true
        page.draft = page.cloneRule(fresh)
        page.editing = true
        statusText = ""
        statusTitle = ""
        // 先只把面板建出来，数据留到下一个事件循环再填。
        // 否则 Repeater 会在「创建 delegate 的过程中」被要求换 Loader 组件、
        // 写字段，属于视图构建中途改数据，主程序会在这条路径上崩溃。
        editorDialog.open()
        Qt.callLater(page.loadRule)
    }

    function commit(key, value) {
        var r = page.cur()
        if (r) r[key] = value
    }

    // ── 卡片摘要与工具（全部只读，用来在卡片上说明每条自动化）──
    function labelOf(values, labels, v) {
        var i = values.indexOf(v)
        return i >= 0 ? labels[i] : String(v || "")
    }
    function keyLabelOf(key) {
        for (var i = 0; i < page.configKeys.length; i++)
            if (page.configKeys[i].key === key) return page.configKeys[i].label
        return String(key || "")
    }
    function appNameOf(target) {
        for (var i = 0; i < page.apps.length; i++)
            if (page.apps[i] && page.apps[i].target === target) return page.apps[i].name || target
        return String(target || "")
    }
    function subjectOptions() { return ["（任意课）"].concat(page.subjects) }
    function trigSubjectSummary(t) {
        var parts = []
        if (t.p1) parts.push("仅「" + t.p1 + "」")
        var n = parseInt(t.p2, 10)
        if (n > 0) parts.push("第 " + n + " 节")
        return parts.join(" · ")
    }
    function lessonOrdinalOptions() {
        var a = ["（不限节次）"]
        for (var i = 1; i <= 20; i++) a.push("第 " + i + " 节")
        return a
    }
    function detailOf(t) {
        if (!t) return ""
        switch (t.type) {
            case "time": return t.p1 || ""
            case "interval": return t.p1 ? (t.p1 + " 秒") : ""
            case "sys_change": return page.sysKeyLabels[Math.max(0, page.sysKeys.indexOf(t.p1))]
                + " 变化" + (t.p2 ? ("为 " + t.p2) : "")
            case "boot": return "开机后 " + (t.p1 || "120") + " 秒内"
            case "notif_new": return "收到系统通知" + (t.p1 ? (" · 应用含「" + t.p1 + "」") : "") + (t.p2 ? (" · 内容含「" + t.p2 + "」") : "")
            case "before_class": return t.p1 ? (t.p1 + " 秒前") : ""
            case "signal": return t.p1 || ""
            case "today_is": return page.labelOf(page.weekValues, page.weekLabels, t.p1)
            case "later_than": return t.p1 || ""
            case "earlier_than": return t.p1 || ""
            case "idle": {
                var idleN = parseInt(t.p1 || "60") || 60
                return "未触碰 " + idleN + " 秒"
            }
            case "time_range": return (t.p1 || "") + " ~ " + (t.p2 || "")
            case "time_between": return "在 " + (t.p1 || "") + " 与 " + (t.p2 || "") + " 之间"
            case "countdown": return (t.p1 || "") + " · " + (t.p3 || "60") + " 秒"
            case "current_subject":
            case "next_subject":
            case "prev_subject": return t.p1 || ""
            case "current_status": return page.labelOf(page.statusValues, page.statusLabels, t.p1)
            case "current_teacher":
            case "next_teacher": return t.p1 || ""
            case "foreground_window": return t.p1 || ""
            case "sys_setting": return page.sysKeyLabels[Math.max(0, page.sysKeys.indexOf(t.p1))]
                + " " + page.sysOpLabels[Math.max(0, page.sysOps.indexOf(t.p2))] + " " + (t.p3 || "")
            case "media": return page.mediaKeyLabels[Math.max(0, page.mediaKeys.indexOf(t.p1))]
                + " " + page.sysOpLabels[Math.max(0, page.sysOps.indexOf(t.p2))] + " " + (t.p3 || "")
            case "notif": return page.notifKeyLabels[Math.max(0, page.notifKeys.indexOf(t.p1))]
                + " " + page.notifOpLabels[Math.max(0, page.notifOps.indexOf(t.p2))] + " " + (t.p3 || "")
            case "flag_is": return t.p1 || ""
            case "run": return t.p1 || ""
            case "app": return (t.p4 === "close" ? "关闭 " : "打开 ") + page.appNameOf(t.p1)
            case "notify": return t.p1 || ""
            case "wait": {
                var w = parseInt(t.p1 || "0") || 0
                if (!w) return ""
                return (w >= 60 ? (Math.floor(w / 60) + " 分 " + (w % 60) + " 秒") : (w + " 秒"))
            }
            case "broadcast": return t.p1 || ""
            case "set_flag": return t.p1 || ""
            case "set_config": return page.keyLabelOf(t.p1)
            case "lock": return page.keyLabelOf(t.p1) + (t.p2 === "unlock" ? "（解锁）" : "（锁定）")
            case "open_settings": return page.settingsPageLabels[Math.max(0, page.settingsPages.indexOf(t.p1))]
            case "open_url": return t.p1 || ""
            case "set_default_app": {
                var p = String(t.p2 || "")
                var k = p.lastIndexOf("\\")
                return (t.p1 || "") + (p ? (" → " + p.substring(k + 1)) : "")
            }
            case "set_theme": return page.themeModeLabels[Math.max(0, page.themeModes.indexOf(t.p1))]
                + " · " + page.themeScopeLabels[Math.max(0, page.themeScopes.indexOf(t.p2))]
            case "power": return "电源：" + page.powerLabels[Math.max(0, page.powerModes.indexOf(t.p1))]
            case "volume": return "音量：" + page.volumeLabels[Math.max(0, page.volumeModes.indexOf(t.p1))]
                + (t.p1 === "set" ? (" " + (t.p2 || "50") + "%") : "")
            case "media": return "媒体控制：" + page.mediaActionLabels[Math.max(0, page.mediaActions.indexOf(t.p1))]
            case "sys_notify": return "发系统通知：" + (t.p1 || "")
            case "rollcall_start": return "随机点名开始"
            case "rollcall_picked": return "随机点名出结果后"
            case "rollcall_roll": return "随机点名 " + (t.p1 || "1") + " 人"
            case "rollcall_set":
            case "rollcall_config": return page.labelOf(page.rollcallKeys, page.rollcallLabels, t.p1)
                + " = " + (t.p2 || "")
            case "rollcall_close": return "关闭点名窗口"
            case "class_start": return trigSubjectSummary(t)
            case "class_end": return trigSubjectSummary(t)
            case "lesson_mode": return page.lessonModeLabels[Math.max(0, page.lessonModes.indexOf(t.p1))]
            case "scroll_text": {
                var s1 = String(t.p1 || "")
                if (!s1) return "（未填文字）"
                return "「" + (s1.length > 12 ? s1.slice(0, 12) + "…" : s1) + "」"
            }
            case "confirm": {
                var tt = String(t.p1 || "自动化确认")
                var to = parseInt(t.p4 || "0")
                var tos = to > 0 ? " " + to + "s" : ""
                var j1 = parseInt(t.p7 || "0")
                var j2 = parseInt(t.p8 || "0")
                var js = ""
                if (j1 > 0) js += " 是→第" + j1 + "步"
                if (j2 > 0) js += " 否→第" + j2 + "步"
                return "「" + (tt.length > 10 ? tt.slice(0, 10) + "…" : tt) + "」" + tos + js
            }
            default: return ""
        }
    }
    function summarize(list, types, labels) {
        if (!list || !list.length) return "无"
        var out = []
        for (var i = 0; i < list.length; i++) {
            var t = list[i]
            if (!t) continue
            var name = page.labelOf(types, labels, t.type)
            var extra = page.detailOf(t)
            var s = extra ? (name + " " + extra) : name
            if (t.reversed) s = "非 " + s
            out.push(s)
        }
        return out.length ? out.join(" / ") : "无"
    }
    function trigSummary(r) { return page.summarize(r ? r.triggers : [], page.trigTypes, page.trigLabels) }
    function actSummary(r) { return page.summarize(r ? r.actions : [], page.actTypes, page.actLabels) }
    function cardTitle(r) {
        var n = (r && r.name) ? String(r.name) : "未命名"
        return (r && !r.enabled) ? (n + "（已停用）") : n
    }
    function cardDesc(r) {
        if (!r) return ""
        var out = []
        if (r.description) out.push(String(r.description))
        out.push("触发器：" + page.trigSummary(r))
        out.push("条件：" + page.rulesSummary(r))
        out.push("行动：" + page.actSummary(r))
        return out.join("\n")
    }

    function rulesSummary(r) {
        if (!r) return "无"
        var list = r.rulesets
        if (!list || !list.length) list = r.ruleset ? [r.ruleset] : []
        var on = []
        for (var i = 0; i < list.length; i++) if (list[i] && list[i].enabled) on.push(list[i])
        if (!on.length) return "无条件（直接执行）"
        var parts = []
        for (var j = 0; j < on.length; j++) {
            var rs = on[j]
            parts.push("规则集" + (j + 1) + "（" + ((rs.mode === "any") ? "任一满足" : "全部满足")
                       + "·" + (((rs.rules) || []).length) + "条）")
        }
        return parts.join((r.rulesetMode === "any") ? " 或 " : " 且 ")
    }

    // ── 已安装应用（「打开应用」行动的下拉来源）────────────────
    function ensureApps(force) {
        if (page.appsLoaded && !force) return
        if (!backend) return
        try {
            // 优先读主程序后台线程预先枚举好的缓存：瞬时返回，绝不阻塞图形线程
            var raw = force ? "" : backend.getCachedAppsJson()
            if (!raw || raw === "[]") {
                // 没有缓存时才同步枚举（只在用户明确打开「打开应用」下拉 / 点「刷新列表」时发生）
                raw = force ? backend.refreshInstalledAppsJson() : backend.getInstalledAppsJson()
            }
            var list = JSON.parse(raw || "[]")
            var targets = [], labels = []
            for (var i = 0; i < list.length; i++) {
                var a = list[i]
                if (!a || !a.target) continue
                targets.push(String(a.target))
                labels.push(String(a.name || a.target))
            }
            targets.push("")
            labels.push("（手动输入路径 / 网址）")
            page.apps = list
            page.appTargets = targets
            page.appLabels = labels
            page.appsLoaded = true
        } catch (e) {
            page.apps = []
            page.appTargets = [""]
            page.appLabels = ["（手动输入路径 / 网址）"]
            page.appsLoaded = false
        }
    }

    // ── 子项操作 ────────────────────────────────────────────
    function addTrigger() {
        var r = page.cur(); if (!r) return
        if (!r.triggers) r.triggers = []
        r.triggers.push({"type": "class_start", "p1": "", "p2": "", "p3": "", "p4": ""})
        page.trigCount = r.triggers.length; page.trigVersion++
    }
    function removeTrigger(i) {
        var r = page.cur(); if (!r || !r.triggers) return
        r.triggers.splice(i, 1); page.trigCount = r.triggers.length; page.trigVersion++
    }
    function addRuleset() {
        var r = page.cur(); if (!r) return
        if (!r.rulesets) r.rulesets = []
        r.rulesets.push({"enabled": true, "mode": "all", "reversed": false, "rules": []})
        page.rsCount = r.rulesets.length
        page.rsVersion++      // 外层建新卡 → 内层据此建行
        page.ruleVersion++
    }
    function removeRuleset(i) {
        var r = page.cur(); if (!r || !r.rulesets) return
        if (r.rulesets.length <= 1) return          // 至少留一个
        r.rulesets.splice(i, 1)
        page.rsCount = r.rulesets.length
        page.rsVersion++
        page.ruleVersion++
    }
    function addRuleItem(ri) {
        var r = page.cur(); if (!r || !r.rulesets || !r.rulesets[ri]) return
        var rs = r.rulesets[ri]
        if (!rs.rules) rs.rules = []
        rs.rules.push({"type": "current_status", "p1": "class", "p2": "", "p3": "", "p4": "", "reversed": false})
        page.rsVersion++      // 该卡重算行数
        page.ruleVersion++    // 新行回填
    }
    function removeRuleItem(ri, i) {
        var r = page.cur(); if (!r || !r.rulesets || !r.rulesets[ri]) return
        var rs = r.rulesets[ri]
        if (!rs.rules) return
        rs.rules.splice(i, 1)
        page.rsVersion++
        page.ruleVersion++
    }
    function addAction() {
        var r = page.cur(); if (!r) return
        if (!r.actions) r.actions = []
        r.actions.push({"type": "notify", "p1": "自动化提醒", "p2": "", "p3": "4000", "p4": "0"})
        page.actCount = r.actions.length; page.actVersion++
    }
    function removeAction(i) {
        var r = page.cur(); if (!r || !r.actions) return
        r.actions.splice(i, 1); page.actCount = r.actions.length; page.actVersion++
    }
    function moveAction(i, dir) {
        var r = page.cur(); if (!r || !r.actions) return
        var j = i + dir
        if (j < 0 || j >= r.actions.length) return
        var t = r.actions[i]; r.actions[i] = r.actions[j]; r.actions[j] = t
        page.actVersion++
    }

    // ── 类型 → 字段编辑器组件 ──────────────────────────────
    function trigFieldComp(t) {
        switch (t) {
            case "time": return trigTimeComp
            case "interval": return trigIntervalComp
            case "sys_change": return trigSysComp
            case "boot": return trigBootComp
            case "notif_new": return trigNotifComp
            case "before_class": return trigBeforeComp
            case "signal": return trigSignalComp
            case "alarm": return trigAlarmComp
            case "rollcall_start": return trigRollcallStartComp
            case "rollcall_picked": return trigRollcallPickedComp
            case "class_start":
            case "class_end": return trigSubjectComp
            case "idle": return trigIdleComp
            case "time_range": return trigTimeRangeComp
            default: return null
        }
    }
    function ruleFieldComp(t) {
        switch (t) {
            case "today_is": return ruleTodayComp
            case "later_than": return ruleLaterComp
            case "earlier_than": return ruleEarlierComp
            case "idle": return ruleIdleComp
            case "current_subject":
            case "next_subject":
            case "prev_subject": return ruleSubjectComp
            case "current_status": return ruleStatusComp
            case "foreground_window": return ruleForegroundComp
            case "sys_setting": return ruleSysComp
            case "media": return ruleMediaComp
            case "notif": return ruleNotifComp
            case "flag_is": return ruleFlagComp
            case "current_teacher":
            case "next_teacher": return ruleTeacherComp
            case "time_between": return ruleTimeBetweenComp
            case "rollcall_config": return ruleRollcallComp
            default: return null
        }
    }
    function actFieldComp(t) {
        switch (t) {
            case "run": return actRunComp
            case "notify": return actNotifyComp
            case "wait": return actWaitComp
            case "broadcast": return actBroadcastComp
            case "set_flag": return actSetFlagComp
            case "set_config": return actSetConfigComp
            case "lock": return actLockComp
            case "app": return actAppComp
            case "open_settings": return actOpenSettingsComp
            case "open_url": return actOpenUrlComp
            case "set_default_app": return actSetDefaultAppComp
            case "set_theme": return actSetThemeComp
            case "power": return actPowerComp
            case "volume": return actVolumeComp
            case "media": return actMediaComp
            case "sys_notify": return actSysNotifyComp
            case "rollcall_roll": return actRollcallRollComp
            case "rollcall_set": return actRollcallSetComp
            case "rollcall_close": return actRollcallCloseComp
            case "lesson_mode": return actLessonModeComp
            case "scroll_text": return actScrollTextComp
            case "confirm": return actConfirmComp
            case "countdown": return actCountdownComp
            default: return null
        }
    }

    function keyIndexOf(key) {
        for (var i = 0; i < page.configKeys.length; i++)
            if (page.configKeys[i].key === key) return i
        return 0
    }

    function defaultFor(meta) {
        if (!meta) return ""
        switch (meta.kind) {
            case "bool": return "true"
            case "theme": return page.themeIds.length ? page.themeIds[0] : ""
            case "anchor": return "top_center"
            case "layer": return "top"
            case "precision": return "second"
            case "tap": return "hide"
            case "preset": return page.presets.length ? page.presets[0] : "default"
            case "int": return "0"
            case "float01": return "1"
            case "floatScale": return "1"
            default: return ""
        }
    }

    // ══════════════ 触发器字段组件 ══════════════
    Component {
        id: trigRollcallStartComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) { it = item }
            Text { text: "随机点名开始滚动时（无需参数）" }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: trigRollcallPickedComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) { it = item }
            Text { text: "随机点名出结果后（无需参数）" }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: trigTimeComp
        ColumnLayout {
            id: timeRoot
            spacing: 6
            property var it: null
            property bool loading: false
            function load(item) {
                it = item
                loading = true
                var m = /^(\d{2}):(\d{2})(?::(\d{2}))?$/.exec(String(item.p1 || ""))
                var hh = m ? m[1] : "08"
                var mm = m ? m[2] : "00"
                var ss = (m && m[3]) ? m[3] : "00"
                item.p1 = hh + ":" + mm + ":" + ss
                timeF.setTime(hh + ":" + mm)
                secF.value = parseInt(ss, 10)
                weekBox.load(item)
                skipSw.checked = (item.p4 === "1")
                loading = false
            }
            function save() {
                if (loading || !it) return
                var hm = timeF.time
                if (!/^\d{2}:\d{2}$/.test(hm)) return
                it.p1 = hm + ":" + ("0" + Math.round(secF.value)).slice(-2)
            }
            // Flow 而非 RowLayout：窄窗口下自动换行，不会溢出压住「移除」按钮
            Flow {
                Layout.fillWidth: true
                spacing: 8
                TimePicker {
                    id: timeF
                    Layout.preferredWidth: 150
                    use24Hour: true
                    onTimeChanged: timeRoot.save()
                }
                // 时:分:秒 —— 秒跟在时间后面，不要跑到前面去
                RowLayout {
                    spacing: 4
                    SpinBox {
                        id: secF
                        from: 0
                        to: 59
                        editable: true
                        Layout.preferredWidth: 92
                        onValueModified: timeRoot.save()
                    }
                    Text { text: "秒"; opacity: 0.72 }
                }
                // 「星期 + 七个圆点」绑成一组，换行时一起下去
                RowLayout {
                    spacing: 6
                    Text { text: "星期"; opacity: 0.72 }
                    WeekdayPicker { id: weekBox }
                }
            }
            PillButton {
                id: skipSw
                text: "跳过非上课日"
                onClicked: if (it) it.p4 = (checked ? "1" : "")
            }
        }
    }

    Component {
        id: trigAlarmComp
        ColumnLayout {
            id: alarmRoot
            spacing: 6
            property var it: null
            property bool loading: false

            readonly property var soundLabels: ["系统提示音", "警告音", "询问音", "闹钟铃声", "自定义文件…"]
            readonly property var soundValues: ["", "exclamation", "question", "alarm", "custom"]

            function save() {
                if (loading || !it) return
                var hm = alarmTime.time
                if (!/^\d{2}:\d{2}$/.test(hm)) return
                it.p1 = hm + ":" + ("0" + Math.round(alarmSec.value)).slice(-2)
            }
            function load(item) {
                it = item
                loading = true
                var m = /^(\d{2}):(\d{2})(?::(\d{2}))?$/.exec(String(item.p1 || ""))
                var hh = m ? m[1] : "07"
                var mm = m ? m[2] : "00"
                var ss = (m && m[3]) ? m[3] : "00"
                item.p1 = hh + ":" + mm + ":" + ss
                alarmTime.setTime(hh + ":" + mm)
                alarmSec.value = parseInt(ss, 10)
                alarmWeek.load(item)
                alarmSkip.checked = (item.p4 === "1")
                var s = String(item.p3 || "")
                var idx = soundValues.indexOf(s)
                if (idx < 0) idx = s ? 4 : 0        // 不是预设值 → 当自定义文件
                soundCombo.currentIndex = idx
                customF.text = (idx === 4) ? s : ""
                loading = false
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8
                TimePicker {
                    id: alarmTime
                    Layout.preferredWidth: 150
                    use24Hour: true
                    onTimeChanged: alarmRoot.save()
                }
                RowLayout {
                    spacing: 4
                    SpinBox {
                        id: alarmSec
                        from: 0
                        to: 59
                        editable: true
                        Layout.preferredWidth: 92
                        onValueModified: alarmRoot.save()
                    }
                    Text { text: "秒"; opacity: 0.72 }
                }
                RowLayout {
                    spacing: 6
                    Text { text: "星期"; opacity: 0.72 }
                    WeekdayPicker { id: alarmWeek }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text { text: "铃音" }
                ComboBox {
                    id: soundCombo
                    Layout.preferredWidth: 140
                    model: soundLabels
                    onActivated: {
                        if (loading || !it) return
                        if (index === 4) it.p3 = (customF.text || "alarm")
                        else it.p3 = soundValues[index]
                    }
                }
                TextField {
                    id: customF
                    Layout.fillWidth: true
                    visible: soundCombo.currentIndex === 4
                    placeholderText: "自定义铃声文件（.wav）"
                    onTextEdited: if (it) it.p3 = text
                }
                Button {
                    text: "选择铃声…"
                    visible: soundCombo.currentIndex === 4
                    onClicked: {
                        var p = backend ? backend.pickSoundFile() : ""
                        if (!p) return
                        customF.text = p
                        if (it) it.p3 = p
                    }
                }
            }
            PillButton {
                id: alarmSkip
                text: "跳过非上课日"
                onClicked: if (it) it.p4 = (checked ? "1" : "")
            }
            Text {
                text: "到点会弹出「系统」级通知（标题 = 自动化名称）并响铃；不需要另外添加行动。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                opacity: 0.62
            }
        }
    }

    Component {
        id: trigIntervalComp
        RowLayout {
            spacing: 6
            property var it: null
            property bool loading: false
            function load(item) {
                it = item
                loading = true
                secSpin.value = parseInt(item.p1 || "60")
                loading = false
            }
            SpinBox {
                id: secSpin
                Layout.preferredWidth: 120
                from: 1; to: 86400; stepSize: 1; editable: true
                onValueChanged: if (it) it.p1 = String(Math.round(value))
            }
            Text { text: "秒" }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: trigSubjectComp
        ColumnLayout {
            spacing: 6
            property var it: null
            property bool loading: false
            function load(item) {
                it = item
                loading = true
                var opts = page.subjectOptions()
                subjCombo.currentIndex = Math.max(0, opts.indexOf(item.p1 || ""))
                var n = parseInt(item.p2, 10)
                nthCombo.currentIndex = (n > 0 && n <= 20) ? n : 0
                loading = false
            }
            RowLayout {
                spacing: 6
                Layout.fillWidth: true
                ComboBox {
                    id: subjCombo
                    Layout.preferredWidth: 150
                    model: page.subjectOptions()
                    onActivated: if (it && !loading) it.p1 = (index === 0 ? "" : page.subjectOptions()[index])
                }
                ComboBox {
                    id: nthCombo
                    Layout.preferredWidth: 150
                    model: page.lessonOrdinalOptions()
                    onActivated: if (it && !loading) it.p2 = (index === 0 ? "" : String(index))
                }
                Text {
                    text: "科目留「任意课」=每节都触发；节次留「不限」=每节都触发"
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    opacity: 0.62
                }
            }
        }
    }

    Component {
        id: trigBeforeComp
        RowLayout {
            spacing: 6
            property var it: null
            property bool loading: false
            function load(item) {
                it = item
                loading = true
                secSpin.value = parseInt(item.p1 || "30")
                loading = false
            }
            SpinBox {
                id: secSpin
                Layout.preferredWidth: 120
                from: 0; to: 3600; stepSize: 5; editable: true
                onValueChanged: if (it) it.p1 = String(Math.round(value))
            }
            Text { text: "秒前（上课/课间开始前触发）" }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: trigSignalComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                sigF.text = item.p1 || ""
            }
            TextField {
                id: sigF
                Layout.fillWidth: true
                placeholderText: "信号名（配合「广播信号」行动使用）"
                onTextEdited: if (it) it.p1 = text
            }
        }
    }

    // ══════════════ 规则字段组件 ══════════════
    Component {
        id: ruleTodayComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                var i = page.weekValues.indexOf(item.p1 || "")
                weekCombo.currentIndex = Math.max(0, i)
            }
            ComboBox {
                id: weekCombo
                Layout.fillWidth: true
                model: page.weekLabels
                onActivated: if (it) it.p1 = page.weekValues[index]
            }
            Button {
                text: "列表…"
                implicitWidth: 68
                implicitHeight: 30
                onClicked: page.openListPick(weekCombo, page.weekLabels, "选择星期")
            }
        }
    }

    Component {
        id: ruleLaterComp
        RowLayout {
            id: ruleLaterRoot
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                var m = /^(\d{2}):(\d{2})(?::(\d{2}))?$/.exec(String(item.p1 || ""))
                var hh = m ? m[1] : "08"
                var mm = m ? m[2] : "00"
                var ss = (m && m[3]) ? m[3] : "00"
                item.p1 = hh + ":" + mm + ":" + ss
                timeF.setTime(hh + ":" + mm)
                secF.value = parseInt(ss, 10)
            }
            function save() {
                if (!it) return
                var hm = timeF.time
                if (!/^\d{2}:\d{2}$/.test(hm)) return
                var ss = ("0" + Math.round(secF.value)).slice(-2)
                it.p1 = hm + ":" + ss
            }
            TimePicker {
                id: timeF
                Layout.preferredWidth: 150
                use24Hour: true
                onTimeChanged: ruleLaterRoot.save()
            }
            SpinBox {
                id: secF
                from: 0
                to: 59
                editable: true
                Layout.preferredWidth: 96
                onValueModified: ruleLaterRoot.save()
            }
            Text {
                text: qsTr("秒")
            }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: ruleEarlierComp
        RowLayout {
            id: ruleEarlierRoot
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                var m = /^(\d{2}):(\d{2})(?::(\d{2}))?$/.exec(String(item.p1 || ""))
                var hh = m ? m[1] : "08"
                var mm = m ? m[2] : "00"
                var ss = (m && m[3]) ? m[3] : "00"
                item.p1 = hh + ":" + mm + ":" + ss
                timeF.setTime(hh + ":" + mm)
                secF.value = parseInt(ss, 10)
            }
            function save() {
                if (!it) return
                var hm = timeF.time
                if (!/^\d{2}:\d{2}$/.test(hm)) return
                var ss = ("0" + Math.round(secF.value)).slice(-2)
                it.p1 = hm + ":" + ss
            }
            TimePicker {
                id: timeF
                Layout.preferredWidth: 150
                use24Hour: true
                onTimeChanged: ruleEarlierRoot.save()
            }
            SpinBox {
                id: secF
                from: 0
                to: 59
                editable: true
                Layout.preferredWidth: 96
                onValueModified: ruleEarlierRoot.save()
            }
            Text {
                text: qsTr("秒")
            }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: ruleIdleComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                var n = parseInt(String(item.p1 == null ? "" : item.p1), 10)
                if (isNaN(n) || n < 0) { n = 60; item.p1 = "60" }
                sp.value = n
            }
            SpinBox {
                id: sp
                from: 0
                to: 86400
                editable: true
                Layout.preferredWidth: 140
                onValueModified: if (it) it.p1 = String(Math.round(value))
            }
            Text {
                text: qsTr("秒内无键鼠操作即满足")
            }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: ruleSubjectComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                var i = page.subjects.indexOf(item.p1 || "")
                subCombo.currentIndex = Math.max(0, i)
            }
            ComboBox {
                id: subCombo
                Layout.fillWidth: true
                model: page.subjects
                onActivated: if (it) it.p1 = page.subjects[index]
            }
            Button {
                text: "列表…"
                implicitWidth: 68
                implicitHeight: 30
                onClicked: page.openListPick(subCombo, page.subjects, "选择科目")
            }
            Text { text: "（在课表设置中维护科目）"; visible: page.subjects.length === 0; opacity: 0.62 }
        }
    }

    Component {
        id: ruleStatusComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                var i = page.statusValues.indexOf(item.p1 || "")
                stCombo.currentIndex = Math.max(0, i)
            }
            ComboBox {
                id: stCombo
                Layout.fillWidth: true
                model: page.statusLabels
                onActivated: if (it) it.p1 = page.statusValues[index]
            }
            Button {
                text: "列表…"
                implicitWidth: 68
                implicitHeight: 30
                onClicked: page.openListPick(stCombo, page.statusLabels, "选择时间状态")
            }
        }
    }

    Component {
        id: trigSysComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                if (!it.p1) it.p1 = "theme_apps"   // 补默认（p2 留空 = 任意变化）
                keyCombo.currentIndex = Math.max(0, page.sysKeys.indexOf(item.p1 || "theme_apps"))
                refresh()
                wantCombo.currentIndex = Math.max(0, page.sysValueOptions(item.p1 || "theme_apps").indexOf(item.p2 || "") + 1)
            }

            function refresh() {
                var k = it ? (it.p1 || "theme_apps") : "theme_apps"
                wantCombo.model = ["（任意变化）"].concat(page.sysValueLabels(k))
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                ComboBox {
                    id: keyCombo
                    Layout.fillWidth: true
                    model: page.sysKeyLabels
                    onActivated: {
                        if (!it) return
                        it.p1 = page.sysKeys[index]
                        it.p2 = ""
                        refresh()
                        wantCombo.currentIndex = 0
                    }
                }
                ComboBox {
                    id: wantCombo
                    Layout.fillWidth: true
                    model: ["（任意变化）"]
                    onActivated: if (it) it.p2 = (index === 0 ? "" : page.sysValueOptions(it.p1)[index - 1])
                }
            }
        }
    }

    Component {
        id: trigBootComp
        ColumnLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                if (!it.p1) it.p1 = "120"
                secF.text = it.p1
            }
            TextField {
                id: secF
                Layout.fillWidth: true
                placeholderText: "开机多少秒内算「刚开机」（默认 120）"
                onTextEdited: if (it) it.p1 = text
            }
        }
    }

    Component {
        id: trigNotifComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                page.ensureApps(false)
                rebuild()
                textF.text = item.p2 || ""
            }

            // 来源下拉：用「已安装应用列表」（去掉末尾的「手动输入路径」哨兵）
            function rebuild() {
                var all = page.appLabels || []
                var labels = all.slice(0, Math.max(0, all.length - 1))
                appCombo.model = ["（任意应用）"].concat(labels)
                var v = it ? String(it.p1 || "") : ""
                var i = labels.indexOf(v)
                appCombo.currentIndex = (v === "" ? 0 : (i >= 0 ? i + 1 : 0))
                customF.text = v
                customF.visible = (v !== "" && i < 0)
            }

            Connections {
                target: page
                function onAppLabelsChanged() { if (it) rebuild() }
            }
            Connections {
                target: page
                function onAppPickNonceChanged() {
                    if (!page.appPickValue || !it || page.appPickOwner !== it) return
                    var i = page.appTargets.indexOf(String(page.appPickValue))
                    it.p1 = (i >= 0 ? String(page.appLabels[i]) : String(page.appPickValue))
                    rebuild()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                ComboBox {
                    id: appCombo
                    Layout.fillWidth: true
                    model: ["（任意应用）"]
                    onActivated: {
                        if (!it) return
                        it.p1 = (index === 0 ? "" : String(appCombo.model[index]))
                        customF.text = it.p1
                        customF.visible = false
                    }
                }
                Button {
                    text: "从列表选择…"
                    onClicked: {
                        page.appPickValue = ""
                        page.appPickOwner = it
                        page.appPicking = true
                    }
                }
            }
            TextField {
                id: customF
                Layout.fillWidth: true
                visible: false
                placeholderText: "或手输应用名（按「包含」匹配，可空 = 任意应用）"
                onTextEdited: if (it) it.p1 = text
            }
            TextField {
                id: textF
                Layout.fillWidth: true
                placeholderText: "通知内容包含（可空 = 任意内容）"
                onTextEdited: if (it) it.p2 = text
            }
        }
    }

    Component {
        id: ruleMediaComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                if (!it.p1) it.p1 = "playing"
                if (!it.p2) it.p2 = "=="
                keyCombo.currentIndex = Math.max(0, page.mediaKeys.indexOf(it.p1))
                opCombo.currentIndex = Math.max(0, page.sysOps.indexOf(it.p2))
                if (it.p3 === undefined || it.p3 === null || it.p3 === "") it.p3 = (it.p1 === "playing" ? "yes" : "")
                valF.text = it.p3
                valF.visible = (it.p1 !== "playing")
                yesCombo.visible = (it.p1 === "playing")
                yesCombo.currentIndex = (it.p3 === "no" ? 1 : 0)
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                ComboBox {
                    id: keyCombo
                    Layout.fillWidth: true
                    model: page.mediaKeyLabels
                    onActivated: {
                        if (!it) return
                        it.p1 = page.mediaKeys[index]
                        it.p3 = (it.p1 === "playing" ? "yes" : "")
                        valF.text = it.p3
                        valF.visible = (it.p1 !== "playing")
                        yesCombo.visible = (it.p1 === "playing")
                        yesCombo.currentIndex = 0
                    }
                }
                ComboBox {
                    id: opCombo
                    Layout.preferredWidth: 96
                    model: ["是", "不是"]
                    visible: (it && it.p1 === "playing")
                    onActivated: {
                        if (!it) return
                        it.p2 = (index === 0 ? "==" : "!=")
                        yesCombo.currentIndex = index
                    }
                }
                ComboBox {
                    id: yesCombo
                    Layout.preferredWidth: 96
                    model: ["在播放", "未播放"]
                    visible: (it && it.p1 === "playing")
                    onActivated: {
                        if (!it) return
                        it.p3 = (index === 0 ? "yes" : "no")
                    }
                }
            }
            TextField {
                id: valF
                Layout.fillWidth: true
                visible: false
                placeholderText: "内容（按「包含」匹配，如 歌名片段 / 歌手）"
                onTextEdited: if (it) it.p3 = text
            }
        }
    }

    Component {
        id: ruleNotifComp
        ColumnLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                if (!it.p1) it.p1 = "app"
                if (!it.p2) it.p2 = "=="
                if (!it.p4) it.p4 = "60"
                keyCombo.currentIndex = Math.max(0, page.notifKeys.indexOf(it.p1))
                opCombo.currentIndex = Math.max(0, page.notifOps.indexOf(it.p2))
                valF.text = it.p3 || ""
                winF.text = it.p4
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                ComboBox {
                    id: keyCombo
                    Layout.fillWidth: true
                    model: page.notifKeyLabels
                    onActivated: if (it) it.p1 = page.notifKeys[index]
                }
                ComboBox {
                    id: opCombo
                    Layout.preferredWidth: 96
                    model: page.notifOpLabels
                    onActivated: if (it) it.p2 = page.notifOps[index]
                }
            }
            TextField {
                id: valF
                Layout.fillWidth: true
                placeholderText: "匹配内容"
                onTextEdited: if (it) it.p3 = text
            }
            TextField {
                id: winF
                Layout.fillWidth: true
                placeholderText: "最近多少秒内（默认 60）"
                onTextEdited: if (it) it.p4 = text
            }
        }
    }

    Component {
        id: ruleSysComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                if (!it.p1) it.p1 = "theme_apps"   // 补默认
                if (!it.p2) it.p2 = "=="           // 补默认
                keyCombo.currentIndex = Math.max(0, page.sysKeys.indexOf(item.p1 || "theme_apps"))
                opCombo.currentIndex = Math.max(0, page.sysOps.indexOf(item.p2 || "=="))
                refreshValue()
            }

            function refreshValue() {
                var k = it ? (it.p1 || "theme_apps") : "theme_apps"
                var num = page.sysIsNumber(k)
                valueCombo.visible = !num
                valF.visible = num
                var opts = page.sysValueOptions(k)
                valueCombo.model = page.sysValueLabels(k)
                var i = opts.indexOf(it ? (it.p3 || "") : "")
                valueCombo.currentIndex = i >= 0 ? i : 0
                if (num) { valF.text = it ? (it.p3 || "") : "" }
                else if (it && it.p3 !== opts[valueCombo.currentIndex]) { it.p3 = opts[valueCombo.currentIndex] || "" }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                ComboBox {
                    id: keyCombo
                    Layout.fillWidth: true
                    model: page.sysKeyLabels
                    onActivated: {
                        if (!it) return
                        it.p1 = page.sysKeys[index]
                        it.p3 = ""
                        refreshValue()
                    }
                }
                ComboBox {
                    id: opCombo
                    Layout.preferredWidth: 110
                    model: page.sysOpLabels
                    onActivated: if (it) it.p2 = page.sysOps[index]
                }
            }
            ComboBox {
                id: valueCombo
                Layout.fillWidth: true
                onActivated: if (it) it.p3 = page.sysValueOptions(it.p1)[index]
            }
            TextField {
                id: valF
                Layout.fillWidth: true
                visible: false
                placeholderText: "数值（如 30）"
                onTextEdited: if (it) it.p3 = text
            }
        }
    }

    Component {
        id: ruleForegroundComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                procF.text = item.p1 || ""
                var mi = page.matchValues.indexOf(item.p2 || "")
                matchCombo.currentIndex = Math.max(0, mi)
                var wi = page.winStateValues.indexOf(item.p3 || "")
                winCombo.currentIndex = Math.max(0, wi)
            }
            TextField {
                id: procF
                Layout.fillWidth: true
                placeholderText: "窗口进程名或标题"
                onTextEdited: if (it) it.p1 = text
            }
            ComboBox {
                id: matchCombo
                Layout.preferredWidth: 90
                model: page.matchLabels
                onActivated: if (it) it.p2 = page.matchValues[index]
            }
            ComboBox {
                id: winCombo
                Layout.preferredWidth: 110
                model: page.winStateLabels
                onActivated: if (it) it.p3 = page.winStateValues[index]
            }
        }
    }

    Component {
        id: ruleRollcallComp
        RowLayout {
            spacing: 6
            property var it: null
            property bool loading: false

            function keyOf() { return page.rollcallKeys[rrKey.currentIndex] || page.rollcallKeys[0] }
            function isBoolKey() { return page.rollcallIsBool(keyOf()) }

            function write() {
                if (loading || !it)
                    return
                it.p1 = keyOf()
                it.p2 = isBoolKey() ? (rrBool.checked ? "true" : "false") : String(Math.round(rrNum.value))
            }

            function load(item) {
                it = item
                loading = true
                var idx = page.rollcallKeys.indexOf(item.p1)
                rrKey.currentIndex = idx >= 0 ? idx : 0
                var raw = String(item.p2 === undefined || item.p2 === null ? "" : item.p2).trim().toLowerCase()
                rrBool.checked = ["1", "true", "on", "yes", "是", "开", "开启"].indexOf(raw) >= 0
                rrNum.value = parseInt(raw) || 0
                loading = false
            }

            Text { text: "随机点名" }
            ComboBox {
                id: rrKey
                Layout.preferredWidth: 180
                model: page.rollcallLabels
                onActivated: write()
            }
            PillButton {
                id: rrBool
                text: "是"
                visible: isBoolKey()
                onClicked: write()
            }
            SpinBox {
                id: rrNum
                Layout.preferredWidth: 110
                from: 0; to: 3600; stepSize: 1; editable: true
                visible: !isBoolKey()
                onValueChanged: write()
            }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: ruleFlagComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                nameF.text = item.p1 || ""
                valF.text = item.p2 || ""
            }
            TextField {
                id: nameF
                Layout.fillWidth: true
                placeholderText: "标志名（配合「设标志」行动）"
                onTextEdited: if (it) it.p1 = text
            }
            TextField {
                id: valF
                Layout.fillWidth: true
                placeholderText: "期望值"
                onTextEdited: if (it) it.p2 = text
            }
        }
    }

    Component {
        id: ruleTeacherComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                var i = page.teachers.indexOf(item.p1 || "")
                teaCombo.currentIndex = Math.max(0, i)
            }
            ComboBox {
                id: teaCombo
                Layout.fillWidth: true
                model: page.teachers
                onActivated: if (it) it.p1 = page.teachers[index]
            }
            Button {
                text: "列表…"
                implicitWidth: 68
                implicitHeight: 30
                onClicked: page.openListPick(teaCombo, page.teachers, "选择教师")
            }
            Text { text: "（在课表设置中维护教师）"; visible: page.teachers.length === 0; opacity: 0.62 }
        }
    }

    // ══════════════ 行动字段组件 ══════════════
    Component {
        id: actAppComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                if (item.p4 !== "close") item.p4 = "open"
                modeCombo.currentIndex = (item.p4 === "close" ? 1 : 0)
                refreshSub()
            }

            function refreshSub() {
                if (!it) return
                sub.sourceComponent = (it.p4 === "close" ? actCloseComp : actLaunchComp)
                if (sub.item && sub.item.load) sub.item.load(it)
            }

            ComboBox {
                id: modeCombo
                Layout.fillWidth: true
                model: ["打开应用", "关闭应用"]
                onActivated: {
                    if (!it) return
                    it.p4 = (index === 1 ? "close" : "open")
                    refreshSub()
                }
            }
            Loader {
                id: sub
                Layout.fillWidth: true
            }
        }
    }

    Component {
        id: actRunComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                cmdF.text = item.p1 || ""
            }
            TextField {
                id: cmdF
                Layout.fillWidth: true
                placeholderText: "命令/程序/网址（如 notepad.exe 或 https://…）"
                onTextEdited: if (it) it.p1 = text
            }
        }
    }

    Component {
        id: actNotifyComp
        RowLayout {
            Layout.fillWidth: true
            // it / loading / load() 必须挂在【组件根节点】上：
            // 父级是对 Loader.item（即根节点）调用 load()，
            // 放进内层容器会导致 load 永远不被调用、数据加载不出来。
            property var it: null
            property bool loading: false
            function load(item) {
                it = item
                loading = true
                console.log("[automations] notify load p3=" + item.p3 + " p5=" + item.p5
                            + " p6=" + item.p6 + " keys=" + Object.keys(item).join(","))
                try {
                    titleF.text = item.p1 || ""
                    bodyF.text = item.p2 || ""
                    durSpin.value = parseInt(item.p3 || "4000") / 1000
                    var li = page.levelValues.indexOf(item.p4 || "")
                    lvlCombo.currentIndex = Math.max(0, li)
                    // p5 缺省视为开：老规则没写 p5，按「显示完后执行下一步」处理
                    seqSw.checked = String(item.p5 === undefined || item.p5 === null ? "1" : item.p5) !== "0"
                    revealSw.checked = String(item.p6 || "") === "1"
                } catch (e) {
                    console.warn("[automations] notify load 异常:", e)
                } finally {
                    // 必须复位：loading 卡在 true 会让 Switch.onToggled / SpinBox.onValueChanged 全部失效
                    loading = false
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    TextField {
                        id: titleF
                        Layout.fillWidth: true
                        placeholderText: "标题"
                        onTextEdited: if (it) it.p1 = text
                    }
                    TextField {
                        id: bodyF
                        Layout.fillWidth: true
                        placeholderText: "正文（可空）"
                        onTextEdited: if (it) it.p2 = text
                    }
                    SpinBox {
                        id: durSpin
                        Layout.preferredWidth: 100
                        from: 0; to: 60; stepSize: 1; editable: true
                        // 不设 loading 守卫：load() 里赋值时写回的是同一个值（幂等），
                        // 而 loading 一旦卡在 true 会让此控件永久失效（已实际踩到）
                        onValueChanged: if (it) it.p3 = String(Math.round(value * 1000))
                    }
                    Text { text: "秒" }
                    ComboBox {
                        id: lvlCombo
                        Layout.preferredWidth: 130
                        model: page.levelLabels
                        onActivated: if (it) it.p4 = page.levelValues[index]
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    PillButton {
                        id: seqSw
                        text: "播完再走"
                        onClicked: if (it) it.p5 = (checked ? "1" : "0")
                    }
                    PillButton {
                        id: revealSw
                        text: "隐藏时恢复显示"
                        onClicked: if (it) it.p6 = (checked ? "1" : "0")
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }
    }

    Component {
        id: actWaitComp
        RowLayout {
            spacing: 6
            property var it: null
            property bool loading: false
            // p1 仍存「总秒数」，老规则直接兼容；界面上拆成 分 + 秒
            function total() { return Math.max(0, Math.round(minSpin.value) * 60 + Math.round(secSpin.value)) }
            function save() { if (it) it.p1 = String(total()) }
            function load(item) {
                it = item
                loading = true
                var t = Math.max(0, parseInt(item.p1 || "1") || 0)
                minSpin.value = Math.floor(t / 60)
                secSpin.value = t % 60
                loading = false
            }
            SpinBox {
                id: minSpin
                Layout.preferredWidth: 104
                from: 0; to: 1440; stepSize: 1; editable: true
                onValueChanged: if (!loading) save()
            }
            Text { text: "分" }
            SpinBox {
                id: secSpin
                Layout.preferredWidth: 104
                from: 0; to: 59; stepSize: 1; editable: true
                onValueChanged: if (!loading) save()
            }
            Text { text: "秒（暂停后再执行下一条行动）" }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: actBroadcastComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                sigF.text = item.p1 || ""
            }
            TextField {
                id: sigF
                Layout.fillWidth: true
                placeholderText: "信号名（触发其它自动化的「收到信号」）"
                onTextEdited: if (it) it.p1 = text
            }
        }
    }

    Component {
        id: actSetFlagComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                nameF.text = item.p1 || ""
                valF.text = item.p2 || ""
            }
            TextField {
                id: nameF
                Layout.fillWidth: true
                placeholderText: "标志名"
                onTextEdited: if (it) it.p1 = text
            }
            TextField {
                id: valF
                Layout.fillWidth: true
                placeholderText: "值"
                onTextEdited: if (it) it.p2 = text
            }
        }
    }

    Component {
        id: actRollcallRollComp
        RowLayout {
            spacing: 6
            property var it: null
            property bool loading: false
            function load(item) {
                it = item
                loading = true
                cntSpin.value = parseInt(item.p1 || "1")
                loading = false
            }
            SpinBox {
                id: cntSpin
                Layout.preferredWidth: 120
                from: 1; to: 5; stepSize: 1; editable: true
                onValueChanged: if (it) it.p1 = String(Math.round(value))
            }
            Text { text: "人（一次点名抽几人）" }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: actRollcallSetComp
        RowLayout {
            spacing: 6
            property var it: null
            property bool loading: false

            function keyOf() { return page.rollcallKeys[rcKey.currentIndex] || page.rollcallKeys[0] }
            function isBoolKey() { return page.rollcallIsBool(keyOf()) }

            function write() {
                if (loading || !it)
                    return
                it.p1 = keyOf()
                it.p2 = isBoolKey() ? (rcBool.checked ? "true" : "false") : String(Math.round(rcNum.value))
            }

            function load(item) {
                it = item
                loading = true
                var idx = page.rollcallKeys.indexOf(item.p1)
                rcKey.currentIndex = idx >= 0 ? idx : 0
                var raw = String(item.p2 === undefined || item.p2 === null ? "" : item.p2).trim().toLowerCase()
                rcBool.checked = ["1", "true", "on", "yes", "是", "开", "开启"].indexOf(raw) >= 0
                rcNum.value = parseInt(raw) || 0
                loading = false
            }

            ComboBox {
                id: rcKey
                Layout.preferredWidth: 180
                model: page.rollcallLabels
                onActivated: write()
            }
            PillButton {
                id: rcBool
                text: "开"
                visible: isBoolKey()
                onClicked: write()
            }
            SpinBox {
                id: rcNum
                Layout.preferredWidth: 110
                from: 0; to: 3600; stepSize: 1; editable: true
                visible: !isBoolKey()
                onValueChanged: write()
            }
            Item { Layout.fillWidth: true }
        }
    }

    Component {
        id: actRollcallCloseComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) { it = item }
            Text {
                text: "关闭点名结果窗口（滚动中或已定格都能关）"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
        }
    }

    Component {
        id: actLessonModeComp
        ColumnLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                if (!item.p1) item.p1 = "whiteboard"
                modeCombo.currentIndex = Math.max(0, page.lessonModes.indexOf(item.p1))
            }
            ComboBox {
                id: modeCombo
                Layout.fillWidth: true
                model: page.lessonModeLabels
                onActivated: if (it) it.p1 = page.lessonModes[index]
            }
            Text {
                text: "需要安装并启用「全量展示课程」插件（com.yersmagit.lessonsdisplayer）。白板模式 = 白底全屏，息屏模式 = 黑底全屏。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                opacity: 0.62
            }
        }
    }

    Component {
        id: actConfirmComp
        ColumnLayout {
            id: confirmRoot
            Layout.fillWidth: true
            spacing: 6
            property var it: null
            property var buttons: []
            property bool loading: false
            // 文本是原地改 buttons[i].text（不重建 Repeater，否则打字打一个字符就丢焦点）；
            // rev 只用来让「超时后按哪个按钮」的下拉框刷新选项文字。
            property int rev: 0
            property int timeoutIdx: 0

            // 行动列表里的「第 N 步」标签（和行动排头的序号一致）
            function stepName(a) {
                if (!a) return ""
                var li = page.actTypes.indexOf(a.type || "")
                return li >= 0 ? page.actLabels[li] : (a.type || "")
            }

            // 跳转下拉：0 = 继续下一步，1 = 结束整条链，2+ = 第 N 步
            function jumpLabels() {
                var r = page.cur()
                var acts = (r && r.actions) || []
                var m = ["继续下一步", "结束整条链"]
                for (var i = 0; i < acts.length; i++)
                    m.push("第 " + (i + 1) + " 步 · " + stepName(acts[i]))
                return m
            }
            function jumpToIndex(jump) {
                var j = parseInt(jump)
                if (isNaN(j)) j = 0
                if (j === -1) return 0
                if (j === 0) return 1
                return j + 1
            }
            function indexToJump(idx) {
                if (idx === 0) return -1
                if (idx === 1) return 0
                return idx - 1
            }

            function save() {
                if (!it || loading) return
                it.p9 = JSON.stringify(buttons)
                // 兼容旧字段：前两个按钮镜像到 p3/p5/p7/p8
                it.p3 = buttons.length > 0 ? (buttons[0].text || "") : ""
                it.p5 = buttons.length > 1 ? (buttons[1].text || "") : ""
                it.p7 = buttons.length > 0 ? String(buttons[0].jump) : ""
                it.p8 = buttons.length > 1 ? String(buttons[1].jump) : ""
                it.p10 = String(timeoutIdx + 1)
                // 旧的「超时视为确认」镜像：超时按第 1 个按钮 = on
                it.p6 = timeoutIdx === 0 ? "on" : "off"
            }

            function load(item) {
                it = item
                loading = true
                // 旧数据没有 p9：用 p3/p5/p7/p8 拼两个按钮
                var arr = []
                var raw = String(item.p9 || "")
                if (raw) { try { arr = JSON.parse(raw) } catch (e) { arr = [] } }
                if (!Array.isArray(arr) || arr.length === 0) {
                    var j7 = parseInt(item.p7 || "0") || 0
                    arr = [
                        { text: item.p3 || "确认", jump: (j7 > 0 ? j7 : -1), bg: "", fg: "" },
                        { text: item.p5 || "取消", jump: parseInt(item.p8 || "0") || 0, bg: "", fg: "" }
                    ]
                }
                var clean = []
                for (var i = 0; i < arr.length; i++) {
                    var b = arr[i] || {}
                    clean.push({
                        text: String(b.text || ("按钮 " + (i + 1))),
                        jump: (typeof b.jump === "number" ? b.jump : (parseInt(b.jump || "0") || 0)),
                        bg: String(b.bg || ""),
                        fg: String(b.fg || "")
                    })
                }
                buttons = clean
                // 默认 30 秒要写回数据（和之前的修复一致）
                if (item.p4 === undefined || item.p4 === null || item.p4 === "")
                    item.p4 = "30"
                titleF.text = item.p1 || ""
                bodyF.text = item.p2 || ""
                toSpin.value = parseInt(item.p4)
                var ti = parseInt(item.p10 || "0")
                if (ti >= 1 && ti <= clean.length)
                    timeoutIdx = ti - 1
                else {
                    var legacy = String(item.p6 || "").toLowerCase() === "on" ? 0 : Math.min(1, clean.length - 1)
                    timeoutIdx = legacy
                }
                rev++
                loading = false
                save()
            }

            function addButton() {
                if (buttons.length >= 6) return
                var arr = buttons.slice()
                arr.push({ text: "按钮 " + (arr.length + 1), jump: 0, bg: "", fg: "" })
                buttons = arr
                save()
            }
            function removeButton(i) {
                if (buttons.length <= 1) return
                var arr = buttons.slice()
                arr.splice(i, 1)
                buttons = arr
                if (timeoutIdx >= buttons.length)
                    timeoutIdx = Math.max(0, buttons.length - 1)
                rev++
                save()
            }
            function updateColor(i, key, value) {
                if (loading || i < 0 || i >= buttons.length) return
                var arr = buttons.slice()
                var b = arr[i]
                arr[i] = { text: b.text, jump: b.jump, bg: b.bg, fg: b.fg }
                arr[i][key] = value
                buttons = arr
                save()
            }

            TextField {
                id: titleF
                Layout.fillWidth: true
                placeholderText: "弹窗标题（如：眼操时间到了）"
                onTextChanged: if (it) it.p1 = text
            }
            TextField {
                id: bodyF
                Layout.fillWidth: true
                placeholderText: "正文说明（可留空）"
                onTextChanged: if (it) it.p2 = text
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text { text: "超时"; opacity: 0.75 }
                SpinBox {
                    id: toSpin
                    from: 0; to: 3600
                    Layout.preferredWidth: 110
                    ToolTip.visible: hovered
                    ToolTip.text: "超时秒数，0 = 不限时"
                    onValueModified: if (it) it.p4 = String(value)
                }
                Text { text: "秒后自动按"; opacity: 0.75 }
                ComboBox {
                    id: timeoutCombo
                    Layout.preferredWidth: 180
                    model: { confirmRoot.rev; return confirmRoot.buttons.map(function (b) { return b.text || "按钮" }) }
                    currentIndex: confirmRoot.timeoutIdx
                    onActivated: {
                        confirmRoot.timeoutIdx = index
                        if (it) it.p10 = String(index + 1)
                    }
                }
                Item { Layout.fillWidth: true }
            }

            Text {
                text: "按钮（最多 6 个）；「点击后」按行动列表排头的序号选。背景 / 文字色留空 = 跟随主题，颜色支持透明度。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                opacity: 0.62
            }

            Repeater {
                model: confirmRoot.buttons

                delegate: RowLayout {
                    id: btnRow
                    Layout.fillWidth: true
                    spacing: 6
                    property int rowIndex: index

                    TextField {
                        id: btnTextF
                        Layout.preferredWidth: 130
                        placeholderText: "按钮文字"
                        text: modelData.text
                        // 原地改文字：不替换 buttons 数组、不重建这一行，否则每打一个字
                        // Repeater 就重建 delegate、输入框丢焦点（只剩最后一次按键）。
                        onTextEdited: {
                            var b = confirmRoot.buttons[btnRow.rowIndex]
                            if (!b) return
                            b.text = text
                            confirmRoot.rev++
                            confirmRoot.save()
                        }
                    }
                    ComboBox {
                        Layout.fillWidth: true
                        model: confirmRoot.jumpLabels()
                        currentIndex: confirmRoot.jumpToIndex(modelData.jump)
                        onActivated: {
                            var arr = confirmRoot.buttons.slice()
                            var b = arr[btnRow.rowIndex]
                            arr[btnRow.rowIndex] = {
                                text: b.text,
                                jump: confirmRoot.indexToJump(index),
                                bg: b.bg,
                                fg: b.fg
                            }
                            confirmRoot.buttons = arr
                            confirmRoot.save()
                        }
                    }
                    DropDownColorPicker {
                        id: bgPicker
                        Layout.preferredWidth: 52
                        property bool ready: false
                        // 保留透明感：颜色带 alpha 存储（#AARRGGBB），初始值就是主题的半透明底色
                        alphaEnabled: true
                        ToolTip.visible: hovered
                        ToolTip.text: "背景色（可调透明度，留空跟随主题）"
                        Component.onCompleted: {
                            // 第一次选色时保持半透明（0.55 alpha），选出来的按钮仍然有透明感
                            color = (modelData.bg && String(modelData.bg).length)
                                ? modelData.bg
                                : Qt.alpha(Theme.currentTheme.colors.primaryColor, 0.55)
                            ready = true
                        }
                        onColorChanged: if (ready && !confirmRoot.loading)
                            confirmRoot.updateColor(btnRow.rowIndex, "bg", color.toString())
                    }
                    DropDownColorPicker {
                        id: fgPicker
                        Layout.preferredWidth: 52
                        property bool ready: false
                        alphaEnabled: true
                        ToolTip.visible: hovered
                        ToolTip.text: "文字色（可调透明度，留空跟随主题）"
                        Component.onCompleted: {
                            color = (modelData.fg && String(modelData.fg).length)
                                ? modelData.fg
                                : Theme.currentTheme.colors.textColor
                            ready = true
                        }
                        onColorChanged: if (ready && !confirmRoot.loading)
                            confirmRoot.updateColor(btnRow.rowIndex, "fg", color.toString())
                    }
                    Button {
                        text: "默认色"
                        implicitWidth: 64
                        implicitHeight: 30
                        ToolTip.visible: hovered
                        ToolTip.text: "清掉这个按钮的自定义背景 / 文字色"
                        onClicked: {
                            var arr = confirmRoot.buttons.slice()
                            var b = arr[btnRow.rowIndex]
                            arr[btnRow.rowIndex] = { text: b.text, jump: b.jump, bg: "", fg: "" }
                            confirmRoot.buttons = arr
                            confirmRoot.save()
                        }
                    }
                    Button {
                        text: "移除"
                        implicitWidth: 52
                        implicitHeight: 30
                        enabled: confirmRoot.buttons.length > 1
                        onClicked: confirmRoot.removeButton(btnRow.rowIndex)
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Button {
                    text: "+ 添加按钮"
                    implicitHeight: 30
                    enabled: confirmRoot.buttons.length < 6
                    onClicked: confirmRoot.addButton()
                }
                Item { Layout.fillWidth: true }
            }
        }
    }

    Component {
        id: actScrollTextComp
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                textF.text = item.p1 || ""
                durSpin.value = parseInt(item.p2 || "0")
                var si = page.scrollSpeeds.indexOf(item.p3 || "normal")
                speedCombo.currentIndex = Math.max(0, si)
                var zi = page.scrollSizes.indexOf(item.p4 || "normal")
                sizeCombo.currentIndex = Math.max(0, zi)
                var mi = page.scrollModes.indexOf(item.p5 || "full")
                modeCombo.currentIndex = Math.max(0, mi)
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                TextField {
                    id: textF
                    Layout.fillWidth: true
                    placeholderText: "要显示的文字"
                    onTextEdited: if (it) it.p1 = text
                }
            }
            // Flow：窗口变窄时「速度」「字号」自动折到下一行
            Flow {
                Layout.fillWidth: true
                spacing: 12
                RowLayout {
                    spacing: 4
                    Text { text: "停留"; height: 30; verticalAlignment: Text.AlignVCenter }
                    SpinBox {
                        id: durSpin
                        Layout.preferredWidth: 96
                        from: 0; to: 3600; stepSize: 1; editable: true
                        onValueChanged: if (it) it.p2 = String(value)
                    }
                    Text { text: "秒"; height: 30; verticalAlignment: Text.AlignVCenter }
                }
                RowLayout {
                    spacing: 4
                    Text { text: "速度"; height: 30; verticalAlignment: Text.AlignVCenter }
                    ComboBox {
                        id: speedCombo
                        Layout.preferredWidth: 110
                        model: page.scrollSpeedLabels
                        onActivated: if (it) it.p3 = page.scrollSpeeds[index]
                    }
                }
                RowLayout {
                    spacing: 4
                    Text { text: "字号"; height: 30; verticalAlignment: Text.AlignVCenter }
                    ComboBox {
                        id: sizeCombo
                        Layout.preferredWidth: 96
                        model: page.scrollSizeLabels
                        onActivated: if (it) it.p4 = page.scrollSizes[index]
                    }
                }
                RowLayout {
                    spacing: 4
                    Text { text: "显示"; height: 30; verticalAlignment: Text.AlignVCenter }
                    ComboBox {
                        id: modeCombo
                        Layout.preferredWidth: 120
                        model: page.scrollModeLabels
                        onActivated: if (it) it.p5 = page.scrollModes[index]
                    }
                }
            }
            Text {
                text: "停留 0 秒 = 一直显示到手动退出；文字不超屏时按此停留。顶部横幅只在屏幕上方占一条，不挡下面的内容。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                opacity: 0.62
            }
            Text {
                text: "播放时右键（触屏长按 0.7 秒）弹出菜单：编辑文本 / 退出。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                opacity: 0.62
            }
        }
    }

    Component {
        id: actSetConfigComp
        RowLayout {
            spacing: 6
            property var it: null
            property var meta: null
            property bool loading: false

            function load(item) {
                it = item
                var ki = page.keyIndexOf(item.p1 || "")
                keyCombo.currentIndex = ki
                meta = page.configKeys[ki]
                applyValue()
            }
            function applyValue() {
                loading = true
                var v = it ? it.p2 : ""
                boolSw.checked = (v === "true" || v === "1" || v === "开" || v === "是")
                themeCombo.currentIndex = Math.max(0, page.themeIds.indexOf(v))
                anchorCombo.currentIndex = Math.max(0, page.anchorValues.indexOf(v))
                layerCombo.currentIndex = Math.max(0, page.layerValues.indexOf(v))
                precCombo.currentIndex = Math.max(0, page.precisionValues.indexOf(v))
                tapCombo.currentIndex = Math.max(0, page.tapValues.indexOf(v))
                presetCombo.currentIndex = Math.max(0, page.presets.indexOf(v))
                numSpin.value = parseFloat(v) || 0
                textF.text = v || ""
                loading = false
            }

            ComboBox {
                id: keyCombo
                Layout.preferredWidth: 140
                model: page.keyLabels
                onActivated: {
                    meta = page.configKeys[index]
                    if (it) { it.p1 = meta.key; it.p2 = page.defaultFor(meta) }
                    applyValue()
                }
            }
            Button {
                text: "列表…"
                implicitWidth: 68
                implicitHeight: 30
                onClicked: page.openListPick(keyCombo, page.keyLabels, "选择配置项")
            }
            PillButton {
                id: boolSw
                visible: meta && meta.kind === "bool"
                text: "开"
                onClicked: if (it) it.p2 = checked ? "true" : "false"
            }
            ComboBox {
                id: themeCombo
                Layout.fillWidth: true
                visible: meta && meta.kind === "theme"
                model: page.themeNames
                onActivated: if (it) it.p2 = page.themeIds[index]
            }
            Button {
                text: "列表…"
                visible: meta && meta.kind === "theme"
                implicitWidth: 68
                implicitHeight: 30
                onClicked: page.openListPick(themeCombo, page.themeNames, "选择主题")
            }
            ComboBox {
                id: anchorCombo
                Layout.fillWidth: true
                visible: meta && meta.kind === "anchor"
                model: page.anchorLabels
                onActivated: if (it) it.p2 = page.anchorValues[index]
            }
            Button {
                text: "列表…"
                visible: meta && meta.kind === "anchor"
                implicitWidth: 68
                implicitHeight: 30
                onClicked: page.openListPick(anchorCombo, page.anchorLabels, "选择锚点")
            }
            ComboBox {
                id: layerCombo
                Layout.fillWidth: true
                visible: meta && meta.kind === "layer"
                model: page.layerLabels
                onActivated: if (it) it.p2 = page.layerValues[index]
            }
            ComboBox {
                id: precCombo
                Layout.fillWidth: true
                visible: meta && meta.kind === "precision"
                model: page.precisionLabels
                onActivated: if (it) it.p2 = page.precisionValues[index]
            }
            ComboBox {
                id: tapCombo
                Layout.fillWidth: true
                visible: meta && meta.kind === "tap"
                model: page.tapLabels
                onActivated: if (it) it.p2 = page.tapValues[index]
            }
            ComboBox {
                id: presetCombo
                Layout.fillWidth: true
                visible: meta && meta.kind === "preset"
                model: page.presets
                onActivated: if (it) it.p2 = page.presets[index]
            }
            Button {
                text: "列表…"
                visible: meta && meta.kind === "preset"
                implicitWidth: 68
                implicitHeight: 30
                onClicked: page.openListPick(presetCombo, page.presets, "选择预设方案")
            }
            SpinBox {
                id: numSpin
                Layout.preferredWidth: 140
                visible: meta && (meta.kind === "int" || meta.kind === "float01" || meta.kind === "floatScale")
                editable: true
                from: meta && meta.kind === "floatScale" ? 0.1 : (meta && meta.kind === "int" ? -2000 : 0)
                to: meta && meta.kind === "int" ? 2000 : (meta && meta.kind === "floatScale" ? 4 : 1)
                stepSize: meta && meta.kind === "int" ? 4 : 0.05
                onValueChanged: {
                    if (it) {
                        if (meta && meta.kind === "int") it.p2 = String(Math.round(value))
                        else it.p2 = String(Math.round(value * 100) / 100)
                    }
                }
            }
            TextField {
                id: textF
                Layout.fillWidth: true
                visible: meta && (meta.kind === "text" || meta.kind === undefined)
                placeholderText: "值"
                onTextEdited: if (it) it.p2 = text
            }
        }
    }

    Component {
        id: actLockComp
        RowLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                var ki = page.keyIndexOf(item.p1 || "")
                keyCombo.currentIndex = ki
                var li = page.lockValues.indexOf(item.p2 || "lock")
                lockCombo.currentIndex = Math.max(0, li)
            }
            ComboBox {
                id: keyCombo
                Layout.fillWidth: true
                model: page.keyLabels
                onActivated: if (it) it.p1 = page.configKeys[index].key
            }
            Button {
                text: "列表…"
                implicitWidth: 68
                implicitHeight: 30
                onClicked: page.openListPick(keyCombo, page.keyLabels, "选择配置项")
            }
            ComboBox {
                id: lockCombo
                Layout.preferredWidth: 100
                model: page.lockLabels
                onActivated: if (it) it.p2 = page.lockValues[index]
            }
        }
    }

    Component {
        id: actCloseComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                exeF.text = item.p1 || ""
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                TextField {
                    id: exeF
                    Layout.fillWidth: true
                    placeholderText: "要关闭的程序（进程名或 .exe 路径，例如 chrome.exe）"
                    onTextEdited: if (it) it.p1 = text
                }
                Button {
                    text: "从列表选择…"
                    onClicked: {
                        page.appPickValue = exeF.text
                        page.appPickOwner = it
                        page.appPicking = true
                    }
                }
                Button {
                    text: "选择程序…"
                    onClicked: {
                        var p = backend ? backend.pickExeFile() : ""
                        if (!p) return
                        exeF.text = p
                        if (it) it.p1 = p
                    }
                }
            }
            Connections {
                target: page
                function onAppPickNonceChanged() {
                    if (!page.appPickValue || !it || page.appPickOwner !== it) return
                    exeF.text = page.appPickValue
                    it.p1 = page.appPickValue
                }
            }
            Text {
                text: "按进程名强制结束（taskkill /F）。UWP / 商店应用没有独立进程名，关不掉。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                opacity: 0.62
            }
        }
    }

    Component {
        id: actMediaComp
        ColumnLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                if (!it.p1) it.p1 = "toggle"
                cmdCombo.currentIndex = Math.max(0, page.mediaActions.indexOf(it.p1))
            }
            ComboBox {
                id: cmdCombo
                Layout.fillWidth: true
                model: page.mediaActionLabels
                onActivated: if (it) it.p1 = page.mediaActions[index]
            }
        }
    }

    Component {
        id: actSysNotifyComp
        ColumnLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                titleF.text = item.p1 || ""
                bodyF.text = item.p2 || ""
            }
            TextField {
                id: titleF
                Layout.fillWidth: true
                placeholderText: "通知标题"
                onTextEdited: if (it) it.p1 = text
            }
            TextField {
                id: bodyF
                Layout.fillWidth: true
                placeholderText: "通知内容"
                onTextEdited: if (it) it.p2 = text
            }
        }
    }

    Component {
        id: actPowerComp
        ColumnLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                if (!it.p1) it.p1 = "poweroff"
                modeCombo.currentIndex = Math.max(0, page.powerModes.indexOf(it.p1))
            }
            ComboBox {
                id: modeCombo
                Layout.fillWidth: true
                model: page.powerLabels
                onActivated: if (it) it.p1 = page.powerModes[index]
            }
        }
    }

    Component {
        id: actVolumeComp
        ColumnLayout {
            spacing: 6
            property var it: null
            function load(item) {
                it = item
                if (!it.p1) it.p1 = "up"
                modeCombo.currentIndex = Math.max(0, page.volumeModes.indexOf(it.p1))
                if (!it.p2) it.p2 = "50"
                valF.text = it.p2
                valF.visible = (it.p1 === "set")
            }
            ComboBox {
                id: modeCombo
                Layout.fillWidth: true
                model: page.volumeLabels
                onActivated: {
                    if (!it) return
                    it.p1 = page.volumeModes[index]
                    valF.visible = (it.p1 === "set")
                }
            }
            TextField {
                id: valF
                Layout.fillWidth: true
                visible: false
                placeholderText: "音量 0-100"
                onTextEdited: if (it) it.p2 = text
            }
        }
    }

    Component {
        id: actSetThemeComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                if (!it.p1) it.p1 = "dark"      // 补默认
                if (!it.p2) it.p2 = "both"      // 补默认
                modeCombo.currentIndex = Math.max(0, page.themeModes.indexOf(item.p1 || "dark"))
                scopeCombo.currentIndex = Math.max(0, page.themeScopes.indexOf(item.p2 || "both"))
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                ComboBox {
                    id: modeCombo
                    Layout.fillWidth: true
                    model: page.themeModeLabels
                    onActivated: if (it) it.p1 = page.themeModes[index]
                }
                ComboBox {
                    id: scopeCombo
                    Layout.fillWidth: true
                    model: page.themeScopeLabels
                    onActivated: if (it) it.p2 = page.themeScopes[index]
                }
            }
        }
    }

    Component {
        id: actOpenSettingsComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                if (!it.p1) it.p1 = "personalization"   // 补默认：显示即已存
                var t = item.p1 || "personalization"
                var i = page.settingsPages.indexOf(t)
                pageCombo.currentIndex = i >= 0 ? i : 0
                manualF.text = t
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                ComboBox {
                    id: pageCombo
                    Layout.fillWidth: true
                    model: page.settingsPageLabels
                    onActivated: {
                        if (!it) return
                        it.p1 = page.settingsPages[index]
                        manualF.text = it.p1
                    }
                }
            }
            TextField {
                id: manualF
                Layout.fillWidth: true
                placeholderText: "或手输页 id（如 colors / display / bluetooth）"
                onTextEdited: if (it) it.p1 = text
            }
        }
    }

    Component {
        id: actOpenUrlComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                urlF.text = item.p1 || ""
                browF.text = item.p2 || ""
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                TextField {
                    id: urlF
                    Layout.fillWidth: true
                    placeholderText: "网址（没写 https:// 会自动补上）"
                    onTextEdited: if (it) it.p1 = text
                }
                Button {
                    text: "打开测试"
                    onClicked: if (backend) backend.launchApp(urlF.text, "", "")
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                TextField {
                    id: browF
                    Layout.fillWidth: true
                    placeholderText: "浏览器路径（留空 = 系统默认浏览器）"
                    onTextEdited: if (it) it.p2 = text
                }
                Button {
                    text: "浏览…"
                    onClicked: {
                        var p = backend ? backend.pickExeFile() : ""
                        if (!p) return
                        browF.text = p
                        if (it) it.p2 = p
                    }
                }
            }
        }
    }

    Component {
        id: actSetDefaultAppComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                extF.text = item.p1 || ""
                exeF.text = item.p2 || ""
                openSettings.checked = (String(item.p3 || "") === "1")
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                TextField {
                    id: extF
                    Layout.preferredWidth: 140
                    placeholderText: "扩展名，如 .txt"
                    onTextEdited: if (it) it.p1 = text
                }
                TextField {
                    id: exeF
                    Layout.fillWidth: true
                    placeholderText: "打开这种文件的程序（.exe）"
                    onTextEdited: if (it) it.p2 = text
                }
                Button {
                    text: "浏览…"
                    onClicked: {
                        var p = backend ? backend.pickExeFile() : ""
                        if (!p) return
                        exeF.text = p
                        if (it) it.p2 = p
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                PillButton {
                    id: openSettings
                    text: "失败时打开「默认应用」设置页"
                    onClicked: if (it) it.p3 = (checked ? "1" : "0")
                }
                Item { Layout.fillWidth: true }
            }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                opacity: 0.7
                font.pixelSize: 12
                text: "把某个扩展名的默认打开方式改成上面的程序。Windows 11 24H2 起部分机器启用了新的默认应用保护（UserChoiceLatest），这类系统上普通程序改不了，日志里会写明原因——可以勾上「失败时打开设置页」手动改。"
            }
        }
    }

    Component {
        id: actLaunchComp
        ColumnLayout {
            spacing: 6
            property var it: null

            function load(item) {
                it = item
                page.ensureApps(false)
                var t = item.p1 || ""
                var i = page.appTargets.indexOf(t)
                appCombo.currentIndex = i >= 0 ? i : Math.max(0, page.appTargets.length - 1)
                manualF.text = t
                argsF.text = item.p2 || ""
                cwdF.text = item.p3 || ""
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                ComboBox {
                    id: appCombo
                    Layout.fillWidth: true
                    model: page.appLabels
                    onActivated: {
                        if (index >= page.appTargets.length - 1) return   // 选中「手动输入」时不动已有内容
                        var t = page.appTargets[index]
                        manualF.text = t
                        if (it) it.p1 = t
                    }
                }
                Button {
                    text: "从列表选择…"
                    onClicked: {
                        page.appPickValue = manualF.text
                        page.appPickOwner = it
                        page.appPicking = true
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                TextField {
                    id: manualF
                    Layout.fillWidth: true
                    placeholderText: "应用路径 / 网址 / shell:AppsFolder\\…（上面下拉选，或在这里手输）"
                    onTextEdited: if (it) it.p1 = text
                }
                Connections {
                    target: page
                    function onAppPickNonceChanged() {
                        if (!page.appPickValue || !it || page.appPickOwner !== it) return
                        it.p1 = page.appPickValue
                        load(it)                     // 整行回填：下拉 + 程序框 + 参数 + 目录
                        var v = String(page.appPickValue)
                        if (v.toLowerCase().slice(-4) === ".exe" && !(it.p3 || "")) {
                            var k = v.lastIndexOf("\\")
                            if (k > 0) { cwdF.text = v.substring(0, k); it.p3 = cwdF.text }
                        }
                    }
                }
                Button {
                    text: "浏览…"
                    onClicked: {
                        var p = backend ? backend.pickExeFile() : ""
                        if (!p) return
                        manualF.text = p
                        if (!it) return
                        it.p1 = p
                        // 选了 .exe 就把它所在目录填进工作目录（工作目录原本为空时）
                        var k = p.lastIndexOf("\\")
                        if (k > 0 && !(it.p3 || "")) {
                            var dir = p.substring(0, k)
                            cwdF.text = dir
                            it.p3 = dir
                        }
                    }
                }
                TextField {
                    id: argsF
                    Layout.preferredWidth: 150
                    placeholderText: "启动参数"
                    onTextEdited: if (it) it.p2 = text
                }
                Button {
                    text: "试运行"
                    onClicked: if (backend) backend.launchApp(manualF.text, argsF.text, cwdF.text)
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                TextField {
                    id: cwdF
                    Layout.fillWidth: true
                    placeholderText: "工作目录（留空 = 应用自身目录）"
                    onTextEdited: if (it) it.p3 = text
                }
                Button {
                    text: "选择目录…"
                    onClicked: {
                        var d = backend ? backend.pickFolder() : ""
                        if (!d) return
                        cwdF.text = d
                        if (it) it.p3 = d
                    }
                }
            }
        }
    }

    // ══════════════ 界面 ══════════════
    // ── 长时间未触碰电脑（触发器）─────────────────────────────
    Component {
        id: trigIdleComp
        RowLayout {
            spacing: 6
            property var it: null
            property bool loading: false
            function total() {
                return Math.max(1, Math.round(minSpin.value) * 60 + Math.round(secSpin.value))
            }
            function save() { if (!loading && it) it.p1 = String(total()) }
            function load(item) {
                it = item
                loading = true
                var t = Math.max(1, parseInt(String(item.p1 == null ? "" : item.p1), 10) || 300)
                minSpin.value = Math.floor(t / 60)
                secSpin.value = t % 60
                loading = false
            }
            SpinBox {
                id: minSpin
                Layout.preferredWidth: 104
                from: 0; to: 1440; stepSize: 1; editable: true
                onValueChanged: if (!loading) save()
            }
            Text { text: "分" }
            SpinBox {
                id: secSpin
                Layout.preferredWidth: 104
                from: 0; to: 59; stepSize: 1; editable: true
                onValueChanged: if (!loading) save()
            }
            Text { text: "秒（一直没有键鼠操作就触发一次）" }
            Item { Layout.fillWidth: true }
        }
    }

    // ── 时间段内：开始 — 结束（进入触发，开「恢复」离开还原）────
    Component {
        id: trigTimeRangeComp
        ColumnLayout {
            id: rangeRoot
            spacing: 6
            property var it: null
            property bool loading: false
            function load(item) {
                it = item
                loading = true
                var m1 = /^(\d{2}):(\d{2})(?::(\d{2}))?$/.exec(String(item.p1 || ""))
                var m2 = /^(\d{2}):(\d{2})(?::(\d{2}))?$/.exec(String(item.p2 || ""))
                var aH = m1 ? m1[1] : "08", aM = m1 ? m1[2] : "00", aS = (m1 && m1[3]) ? m1[3] : "00"
                var bH = m2 ? m2[1] : "17", bM = m2 ? m2[2] : "00", bS = (m2 && m2[3]) ? m2[3] : "00"
                item.p1 = aH + ":" + aM + ":" + aS
                item.p2 = bH + ":" + bM + ":" + bS
                startF.setTime(aH + ":" + aM)
                startSec.value = parseInt(aS, 10)
                endF.setTime(bH + ":" + bM)
                endSec.value = parseInt(bS, 10)
                weekBox.load(item)
                skipSw.checked = (item.p4 === "1")
                loading = false
            }
            function save() {
                if (loading || !it) return
                var a = startF.time
                if (/^\d{2}:\d{2}$/.test(a))
                    it.p1 = a + ":" + ("0" + Math.round(startSec.value)).slice(-2)
                var b = endF.time
                if (/^\d{2}:\d{2}$/.test(b))
                    it.p2 = b + ":" + ("0" + Math.round(endSec.value)).slice(-2)
            }
            Flow {
                Layout.fillWidth: true
                spacing: 8
                RowLayout {
                    spacing: 4
                    Text { text: "开始"; height: 30; verticalAlignment: Text.AlignVCenter }
                    TimePicker {
                        id: startF
                        Layout.preferredWidth: 150
                        use24Hour: true
                        onTimeChanged: rangeRoot.save()
                    }
                    SpinBox {
                        id: startSec
                        from: 0; to: 59; editable: true
                        Layout.preferredWidth: 92
                        onValueModified: rangeRoot.save()
                    }
                    Text { text: "秒"; opacity: 0.72 }
                }
                RowLayout {
                    spacing: 4
                    Text { text: "结束"; height: 30; verticalAlignment: Text.AlignVCenter }
                    TimePicker {
                        id: endF
                        Layout.preferredWidth: 150
                        use24Hour: true
                        onTimeChanged: rangeRoot.save()
                    }
                    SpinBox {
                        id: endSec
                        from: 0; to: 59; editable: true
                        Layout.preferredWidth: 92
                        onValueModified: rangeRoot.save()
                    }
                    Text { text: "秒"; opacity: 0.72 }
                }
                RowLayout {
                    spacing: 6
                    Text { text: "星期"; opacity: 0.72 }
                    WeekdayPicker { id: weekBox; field: "p3" }
                }
            }
            PillButton {
                id: skipSw
                text: "跳过非上课日"
                onClicked: if (it) it.p4 = (checked ? "1" : "")
            }
        }
    }

    // ── 时间在…与…之间（判定条件，支持跨零点）──────────────────
    Component {
        id: ruleTimeBetweenComp
        RowLayout {
            spacing: 6
            property var it: null
            property bool loading: false
            function load(item) {
                it = item
                loading = true
                if (!/^\d{1,2}:\d{2}/.test(String(item.p1 || ""))) item.p1 = "08:00"
                if (!/^\d{1,2}:\d{2}/.test(String(item.p2 || ""))) item.p2 = "12:00"
                aF.setTime(String(item.p1).slice(0, 5))
                bF.setTime(String(item.p2).slice(0, 5))
                loading = false
            }
            function save() {
                if (loading || !it) return
                if (/^\d{2}:\d{2}$/.test(aF.time)) it.p1 = aF.time
                if (/^\d{2}:\d{2}$/.test(bF.time)) it.p2 = bF.time
            }
            Text { text: "时间在"; height: 30; verticalAlignment: Text.AlignVCenter }
            TimePicker {
                id: aF
                Layout.preferredWidth: 150
                use24Hour: true
                onTimeChanged: save()
            }
            Text { text: "与"; height: 30; verticalAlignment: Text.AlignVCenter }
            TimePicker {
                id: bF
                Layout.preferredWidth: 150
                use24Hour: true
                onTimeChanged: save()
            }
            Text { text: "之间"; height: 30; verticalAlignment: Text.AlignVCenter }
            Item { Layout.fillWidth: true }
        }
    }

    // ── 倒计时提醒：灵动通知，正文显示「还剩 N 秒」并每秒刷新 ──────
    Component {
        id: actCountdownComp
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6
            property var it: null
            property bool loading: false
            function load(item) {
                it = item
                loading = true
                titleF.text = item.p1 || "倒计时提醒"
                secSpin.value = Math.max(1, parseInt(item.p3 || "60") || 60)
                var li = page.levelValues.indexOf(item.p4 || "")
                lvlCombo.currentIndex = Math.max(0, li)
                revealSw.checked = String(item.p5 || "") === "1"
                loading = false
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                TextField {
                    id: titleF
                    Layout.fillWidth: true
                    placeholderText: "标题"
                    onTextEdited: if (it) it.p1 = text
                }
                SpinBox {
                    id: secSpin
                    Layout.preferredWidth: 100
                    from: 1; to: 3600; stepSize: 1; editable: true
                    onValueChanged: if (!loading && it) it.p3 = String(Math.round(value))
                }
                Text { text: "秒" }
                ComboBox {
                    id: lvlCombo
                    Layout.preferredWidth: 130
                    model: page.levelLabels
                    onActivated: if (it) it.p4 = page.levelValues[index]
                }
            }
            PillButton {
                id: revealSw
                text: "隐藏时恢复显示"
                onClicked: if (it) it.p5 = (checked ? "1" : "")
            }
        }
    }

    SettingsLayout {
        width: parent.width
        spacing: 12

        Frame {
            Layout.fillWidth: true
            radius: page.cardRadius

            ColumnLayout {
                anchors.fill: parent
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        typography: Typography.BodyStrong
                        text: "自动化"
                        Layout.fillWidth: true
                    }
                    Button {
                        text: "导入"
                        icon.name: "ic_fluent_arrow_import_20_regular"
                        onClicked: page.beginImport()
                    }
                    Button {
                        text: "导出"
                        icon.name: "ic_fluent_arrow_export_20_regular"
                        onClicked: page.beginExport()
                    }
                    Button { text: "刷新"; onClicked: Qt.callLater(page.reload) }
                }
                Text {
                    text: "触发器触发 → 规则集过滤 → 依次执行行动；开启「恢复」后，逆事件（如下课）或规则集不再满足时会自动还原被修改的配置。点任意卡片从下方拉出编辑页，或点「＋」新建。"
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
        }

        // 「恢复」提示：原先挂在新建 / 编辑页顶部，现在挪到主界面；
        // 右上角可关闭，关掉后记进配置，下次不再出现。
        InfoBar {
            id: revertHint
            Layout.fillWidth: true
            severity: Severity.Info
            title: "关于「恢复」"
            text: "未开启「恢复」的自动化只会执行一次，执行完毕后会自动停用。需要反复触发请开启「恢复」。"
            closable: true
            visible: !(page.hintDismissed || {}).revert
            onVisibleChanged: if (!visible && !(page.hintDismissed || {}).revert)
                                  page.dismissHint("revert")
        }

        // 旧插件并存提示：检测到 org.cslblog.betterautomations 仍启用时显示
        InfoBar {
            id: oldPluginHint
            Layout.fillWidth: true
            severity: Severity.Warning
            title: "检测到旧插件「Kryon的自动化」仍在启用"
            text: "两套自动化引擎同时运行，同一条规则会触发两次。请到插件广场停用或卸载「Kryon的自动化」——本插件的规则已自动迁移，无需重新配置。"
            closable: true
            visible: backend && backend.oldPluginConflict && backend.oldPluginConflict()
                     && !(page.hintDismissed || {}).oldplugin
            onVisibleChanged: if (!visible && backend && backend.oldPluginConflict
                                  && backend.oldPluginConflict()
                                  && !(page.hintDismissed || {}).oldplugin)
                                  page.dismissHint("oldplugin")
        }

        // 扩展功能：两个开关收进折叠列表，默认收起
        SettingExpander {
            id: extExpander
            Layout.fillWidth: true
            icon.name: "ic_fluent_settings_20_regular"
            title: "扩展功能"
            description: "按需开启；关掉后对应模块不会出现在触发器 / 规则 / 行动的下拉里。"
            expanded: false

            // 直接放 SettingItem：让它直接挂在 Expander 的内容布局下，
            // 圆角、分隔线与宿主的其它设置页保持一致。
            SettingItem {
                title: "系统通知"
                description: "显示「发系统通知 / 收到系统通知时 / 系统通知条件」"
                showDivider: true

                action: PillButton {
                    id: sysNotifySwitch
                    checked: page.sysNotifyExt
                    enabled: backend && backend.setSysNotifyExtEnabled
                    Component.onCompleted: if (backend && backend.sysNotifyExtEnabled)
                                               page.sysNotifyExt = backend.sysNotifyExtEnabled()
                    onToggled: {
                        page.sysNotifyExt = checked
                        if (backend && backend.setSysNotifyExtEnabled)
                            backend.setSysNotifyExtEnabled(checked)
                    }
                }
            }

            SettingItem {
                title: "随机点名联动"
                description: (backend && backend.rollcallAvailable && backend.rollcallAvailable())
                             ? "显示随机点名（com.rollcall）相关项"
                             : "未检测到随机点名插件（com.rollcall），开启后相关项也不会出现"
                showDivider: false

                action: PillButton {
                    id: rollcallSwitch
                    checked: page.rollcallExt
                    enabled: backend && backend.setRollcallExtEnabled
                    Component.onCompleted: if (backend && backend.rollcallExtEnabled)
                                               page.rollcallExt = backend.rollcallExtEnabled()
                    onToggled: {
                        page.rollcallExt = checked
                        if (backend && backend.setRollcallExtEnabled)
                            backend.setRollcallExtEnabled(checked)
                    }
                }
            }
        }

        // 保存结果按 RinUI 的方式表达（InfoBar，与主程序保存日程同一套）
        InfoBar {
            Layout.fillWidth: true
            severity: page.statusOk ? Severity.Success : Severity.Error
            title: page.statusTitle
            text: page.statusText
            closable: false
            visible: page.statusText.length > 0
        }

        Text {
            id: emptyHint
            Layout.fillWidth: true
            visible: page.rules.length === 0
            opacity: 0.62
            wrapMode: Text.Wrap
            text: "还没有自动化规则，点上方「新建自动化」创建第一条。\n例如「上课隐藏小组件并自动恢复」：触发器选「上课时」，行动选「设置配置项」→「隐藏小组件」→ 开，再打开「恢复」开关，下课时即自动还原。"
        }

        Flow {
            id: cardFlow
            Layout.fillWidth: true
            spacing: 14

            // 每条自动化一张大卡片：状态圆点 + 名称 + 触发器/行动摘要
            Repeater {
                model: page.rules.length
                delegate: Frame {
                    id: ruleCard
                    property var ruleObj: page.rules[index]
                    width: page.cardWidth
                    height: page.cardHeight
                    radius: page.cardRadius
                    hoverable: true

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        // 推迟到本次点击派发结束再执行：否则会一边派发一边重建列表 item。
                        // 直接传下标，不闭包捕获委托作用域。
                        onClicked: Qt.callLater(page.openEditor, index)
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 10
                        anchors.bottomMargin: 10
                        spacing: 4

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignTop
                            spacing: 8
                            Text {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                typography: Typography.BodyStrong
                                text: page.cardTitle(ruleCard.ruleObj)
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                Layout.preferredWidth: 10
                                Layout.preferredHeight: 10
                                Layout.alignment: Qt.AlignVCenter
                                radius: 5
                                color: page.cardStateColor(ruleCard.ruleObj)
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.alignment: Qt.AlignTop
                            Layout.bottomMargin: 44
                            typography: Typography.Caption
                            opacity: 0.75
                            text: page.cardDesc(ruleCard.ruleObj)
                            wrapMode: Text.WordWrap
                            elide: Text.ElideRight
                            maximumLineCount: 4
                            verticalAlignment: Text.AlignTop
                        }
                    }

                    PillButton {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.rightMargin: 10
                        anchors.bottomMargin: 6
                        text: "启用"
                        checked: !!(ruleCard.ruleObj && ruleCard.ruleObj.enabled)
                        onClicked: page.setRuleEnabled(index, checked)
                    }
                }
            }

            // 新建卡片：和规则卡片一样大，放在最后
            Frame {
                id: newCard
                width: page.cardWidth
                height: page.cardHeight
                radius: page.cardRadius
                hoverable: true
                color: newCard.hovered ? Theme.currentTheme.colors.controlSecondaryColor
                                       : Theme.currentTheme.colors.cardSecondaryColor
                border.color: newCard.hovered ? Utils.primaryColor
                                              : Theme.currentTheme.colors.cardBorderColor

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Qt.callLater(page.addRule)
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 8
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "＋"
                        font.pixelSize: 30
                        color: Utils.primaryColor
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        typography: Typography.Body
                        text: "新建自动化"
                    }
                }
            }
        }
    }

    // ══════════════ 编辑页：从下方向上拉出，盖住插件页原来的区域 ══════════════
    Item {
        // 编辑面板刻意不用 Popup：
        // Popup.open() 会把内容重父级到窗口 Overlay 上并顺带跑几何/布局，而这块内容很大
        // （三张卡 + 三个 Repeater + 三个 Loader），宽高又绑在 Overlay.overlay 上——
        // 等于「一边被搬进 overlay、一边读 overlay」。实测这就是一点击就崩、
        // 且崩溃偏移每次都相同的现场。改成本页内的普通 Item，彻底不进那套机制。
        id: editorDialog
        // 几何分两步：
        //   1) 挂到窗口根节点（不参与插件页的滚动内容，页面不会被撑高、不会多出滚动条）；
        //   2) 但位置和大小取「本页在窗口里的可见区域」，所以不会盖住左侧侧边栏。
        // 之前直接 anchors.fill 窗口，整块设置界面（含侧边栏）都被盖住了。
        parent: (page.Window && page.Window.contentItem) ? page.Window.contentItem : page

        // 本页左上角在窗口里的位置（场景坐标）→ 可见区域
        readonly property real areaX: page.mapToItem(null, 0, 0).x
        readonly property real areaY: Math.max(0, page.mapToItem(null, 0, 0).y)
        readonly property real areaW: page.width
        readonly property real areaH: {
            var winH = parent ? parent.height : page.height
            var h = winH - areaY
            if (!(h > 200)) h = Math.max(320, page.height)
            return h
        }

        x: areaX
        width: areaW
        y: areaY
        height: Math.max(320, areaH - 16)   // 面板内再减 32（y=16 + 底部 16），底边不出窗口
        z: 1000

        // 关闭时不能立刻隐藏：那张纸还要往下滑 200ms，一隐藏动画就白做了。
        // 所以关掉之后再保留可见 260ms。
        property bool closing: false
        visible: page.editing || closing

        Connections {
            target: page
            function onEditingChanged() {
                if (page.editing) {
                    editorDialog.closing = false
                } else {
                    editorDialog.closing = true
                    closeHold.restart()
                }
            }
        }

        Timer {
            id: closeHold
            interval: 260
            onTriggered: editorDialog.closing = false
        }

        // 保持原有调用方式，openEditor / addRule 一行都不用改
        function open() { page.editing = true }
        function close() { page.editing = false }

        // 遮罩：淡入淡出（原来由 Popup 自带的背景承担）
        Rectangle {
            anchors.fill: parent
            color: Theme.currentTheme.colors.backgroundSmokeColor
            opacity: page.editing ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 200 } }
        }

        Rectangle {
            // 面板 = 一张「从下方升起的卡片」：四周留边距 + 圆角 + 滑入动画。
            // 里面再放三张模块卡（触发器 / 规则集 / 行动），层级和卡片列表页保持一致。
            id: sheet
            width: parent.width - 32
            // 高度封顶到一个窗口：内容区可滚动，不封顶的话面板会比视口还高。
            height: parent.height - 32      // 上下各留 16，面板底边（圆角）完整可见
            x: 16
            radius: page.cardRadius
            // 颜色一律跟随主程序主题，不写死颜色值。
            // （试过写死浅灰 #F1F2F4：白卡片叠在白面板上对比度太低，设置项看不清。）
            color: Theme.currentTheme.colors.backgroundAcrylicColor
            border.width: Theme.currentTheme.appearance.borderWidth
            border.color: Theme.currentTheme.colors.windowBorderColor

            // 收起时停在屏幕外，展开时升到 y = 16
            y: page.editing ? 16 : parent.height
            Behavior on y {
                NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                // 四边统一 22：内容铺满整张纸，随窗口等比变大。
                // （探出的那 6% 交给 ScrollView 的 bottomPadding 处理，不在这里挤内容。）
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Text {
                        Layout.fillWidth: true
                        typography: Typography.Subtitle
                        text: page.draftIsNew ? "新建自动化" : "编辑自动化"
                    }
                }

                RowLayout {
                    // 按钮行放在页头下方，而不是面板底部。
                    // 原因：设置页的内容区本身可滚动，面板底部会落到视口之外，
                    // 按钮就"看不见"了（之前找不到删除按钮就是这个原因）。
                    Layout.fillWidth: true
                    spacing: 8
                    Button {
                        text: page.draftIsNew ? "放弃新建" : "删除此自动化"
                        flat: true
                        contentItem: Text {
                            text: parent.text
                            // 颜色跟随主题：放弃新建=次要文字色，删除=系统错误色
                            color: page.draftIsNew
                                   ? Theme.currentTheme.colors.textSecondaryColor
                                   : Theme.currentTheme.colors.systemCriticalColor
                            font: parent.font
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        onClicked: page.draftIsNew ? page.closeEditor(false) : page.askDelete()
                    }
                    Button { text: "测试执行"; onClicked: page.testDraft() }
                    Item { Layout.fillWidth: true }
                    Button { text: "取消"; onClicked: page.closeEditor(false) }
                    // 与主程序的「保存」按钮同一写法：高亮 + 保存图标
                    Button {
                        text: "保存"
                        highlighted: true
                        icon.name: "ic_fluent_save_20_regular"
                        onClicked: page.closeEditor(true)
                    }
                }

                InfoBar {
                    Layout.fillWidth: true
                    severity: page.statusOk ? Severity.Success : Severity.Error
                    title: page.statusTitle
                    text: page.statusText
                    closable: false
                    visible: page.statusText.length > 0
                }

                // 用 Flickable + contentWidth 而不是 ScrollView：
                // 本版本 ScrollView 的 availableWidth 取不到有效值（绑定失效后退回 implicitWidth），
                // 会导致内容列只按「最宽子项」排版、右侧空出一大片。
                // Flickable 的 contentWidth 显式等于视口宽度，内容必然铺满，滚动条浮在内容上不占位。
                Flickable {
                    id: sheetScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: sheetContentCol.implicitHeight + 24   // 底部留白，最后一项不贴边
                    boundsBehavior: Flickable.StopAtBounds
                    flickableDirection: Flickable.VerticalFlick
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    ColumnLayout {
                        id: sheetContentCol
                        // 父级是 Flickable 的 contentItem，contentWidth = Flickable.width，
                        // 所以这里直接等于视口宽度，内容必然铺满整张纸。
                        width: parent.width
                        spacing: 12

                        Frame {
                            Layout.fillWidth: true
                            radius: page.cardRadius

                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 12

                                Text {
                                    typography: Typography.BodyStrong
                                    text: "基础设置"
                                }

                                // 名称 / 描述 / 开关各占一行：窗口变窄时输入框只变短、不互相挤压
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: "名称"
                                            Layout.preferredWidth: 36
                                            Layout.minimumWidth: 36
                                        }
                                        TextField {
                                            id: nameField
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 120
                                            placeholderText: "自动化名称"
                                            onTextEdited: page.commit("name", text)
                                        }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            text: "描述"
                                            Layout.preferredWidth: 36
                                            Layout.minimumWidth: 36
                                        }
                                        TextField {
                                            id: descField
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 120
                                            placeholderText: "显示在卡片上的说明（可空）"
                                            onTextEdited: page.commit("description", text)
                                        }
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 16
                                        PillButton { id: enabledSwitch; text: "启用"; onClicked: page.commit("enabled", checked) }
                                        PillButton { id: revertSwitch; text: "恢复"; onClicked: page.commit("revert", checked) }
                                        Item { Layout.fillWidth: true }
                                    }
                                }
                            }
                        }

                    Frame {
                        Layout.fillWidth: true
                        radius: page.cardRadius

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 12

                            Text {
                                typography: Typography.BodyStrong
                                text: "触发器（任一触发即可）"
                            }
                            Text {
                                text: "定时、间隔、上课/下课/课间/放学/状态变化、上课前、应用启动、收到信号。"
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Repeater {
                                            model: page.trigCount
                                            // ColumnLayout：第一行是类型选择 + 移除，第二行参数占满整行，
                                            // 这样窗口窄到只剩半屏也不会把参数框挤成一条缝
                                            delegate: ColumnLayout {
                                                id: trigRow
                                                Layout.fillWidth: true
                                                spacing: 6
                                                property int idx: index
                                                property int ver: page.trigVersion
                                                property var obj: null
                                                onVerChanged: initRow()

                                                function arr() { var r = page.cur(); return r ? (r.triggers || []) : [] }
                                                function initRow() {
                                                    var a = arr()
                                                    if (idx >= a.length) { obj = null; return }
                                                    obj = a[idx]
                                                    trigType.currentIndex = Math.max(0, page.trigTypes.indexOf(obj.type || ""))
                                                    refreshFields()
                                                }
                                                function refreshFields() {
                                                    if (obj && trigFld.item && trigFld.item.load) trigFld.item.load(obj)
                                                }
                                                // 刻意不在构造期 initRow()：初始化统一由上面
                                                // 那次延后的版本号变更（onVerChanged）驱动，
                                                // 保证发生在 delegate 建好之后。

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    ComboBox {
                                                        id: trigType
                                                        Layout.fillWidth: true
                                                        Layout.preferredWidth: 170
                                                        Layout.minimumWidth: 110
                                                        Layout.maximumWidth: 280
                                                        model: page.trigLabels
                                                        onActivated: {
                                                            var r = page.cur(); if (!r || !r.triggers) return
                                                            r.triggers[trigRow.idx] = {"type": page.trigTypes[index], "p1": "", "p2": "", "p3": "", "p4": ""}
                                                            trigRow.obj = r.triggers[trigRow.idx]
                                                        }
                                                    }
                                                    Item { Layout.fillWidth: true }
                                                    Button { text: "移除"; implicitWidth: 52; implicitHeight: 30; onClicked: page.removeTrigger(trigRow.idx) }
                                                }
                                                Loader {
                                                    id: trigFld
                                                    Layout.fillWidth: true
                                                    sourceComponent: page.trigFieldComp(trigRow.obj ? trigRow.obj.type : "")
                                                    onLoaded: trigRow.refreshFields()
                                                }
                                            }
                                        }
                                        Button { text: "+ 添加触发器"; onClicked: page.addTrigger() }
                                    }
                        }
                    }

                    Frame {
                        Layout.fillWidth: true
                        radius: page.cardRadius

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 12

                            Text {
                                typography: Typography.BodyStrong
                                text: "规则集（条件，满足才执行）"
                            }
                            Text {
                                text: "规则集关闭时无条件执行；开启后按下方规则过滤。"
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Flow {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            Text {
                                                text: "多个规则集之间"
                                                height: 32
                                                verticalAlignment: Text.AlignVCenter
                                            }
                                            ComboBox {
                                                id: rsGroupMode
                                                width: 130
                                                model: ["全部满足", "满足其一"]
                                                onActivated: {
                                                    var r = page.cur()
                                                    if (r) r.rulesetMode = (index === 1 ? "any" : "all")
                                                }
                                            }
                                            Button { text: "+ 添加规则集"; implicitHeight: 30; onClicked: page.addRuleset() }
                                        }

                                        Repeater {
                                            model: page.rsCount
                                            delegate: Frame {
                                                id: rsRow
                                                Layout.fillWidth: true
                                                radius: page.cardRadius
                                                property int idx: index
                                                property int ver: page.rsVersion
                                                property int rowCount: 0
                                                property var obj: null
                                                onVerChanged: sync()
                                                // 刻意不在构造期读数据/动数据：初始化统一由
                                                // rsVersion 变更驱动，保证发生在 delegate 建好之后。

                                                function rsArr() {
                                                    var r = page.cur()
                                                    if (!r || !r.rulesets) return null
                                                    return (idx < r.rulesets.length) ? r.rulesets[idx] : null
                                                }
                                                function sync() {
                                                    obj = rsArr()
                                                    if (!obj) { rowCount = 0; return }
                                                    rsEnabled.checked = !!obj.enabled
                                                    rsModeC.currentIndex = (obj.mode === "any") ? 1 : 0
                                                    rsReversed.checked = !!obj.reversed
                                                    rowCount = (obj.rules || []).length
                                                }

                                                ColumnLayout {
                                                    anchors.fill: parent
                                                    spacing: 6

                                                    // Flow：窗口变窄时开关和按钮自动折到下一行
                                                    Flow {
                                                        Layout.fillWidth: true
                                                        spacing: 8
                                                        Text {
                                                            typography: Typography.BodyStrong
                                                            text: "规则集"
                                                            height: 32
                                                            verticalAlignment: Text.AlignVCenter
                                                        }
                                                        PillButton {
                                                            id: rsEnabled
                                                            text: "启用"
                                                            onClicked: { var o = rsRow.rsArr(); if (o) o.enabled = checked }
                                                        }
                                                        ComboBox {
                                                            id: rsModeC
                                                            width: 120
                                                            model: ["全部满足", "任一满足"]
                                                            onActivated: { var o = rsRow.rsArr(); if (o) o.mode = (index === 1 ? "any" : "all") }
                                                        }
                                                        PillButton {
                                                            id: rsReversed
                                                            text: "取反"
                                                            onClicked: { var o = rsRow.rsArr(); if (o) o.reversed = checked }
                                                        }
                                                        Button {
                                                            text: "移除该规则集"
                                                            implicitHeight: 30
                                                            enabled: page.rsCount > 1
                                                            onClicked: page.removeRuleset(rsRow.idx)
                                                        }
                                                    }

                                                    Repeater {
                                                        model: rsRow.rowCount
                                                        delegate: ColumnLayout {
                                                            id: ruleRow
                                                            Layout.fillWidth: true
                                                            spacing: 6
                                                            property int idx: index
                                                            property int ver: page.ruleVersion
                                                            property var obj: null
                                                            onVerChanged: initRow()

                                                            function arr() {
                                                                var o = rsRow.rsArr()
                                                                return o ? (o.rules || []) : []
                                                            }
                                                            function initRow() {
                                                                var a = arr()
                                                                if (idx >= a.length) { obj = null; return }
                                                                obj = a[idx]
                                                                ruleType.currentIndex = Math.max(0, page.ruleTypes.indexOf(obj.type || ""))
                                                                revSw.checked = !!obj.reversed
                                                                refreshFields()
                                                            }
                                                            function refreshFields() {
                                                                if (obj && ruleFld.item && ruleFld.item.load) ruleFld.item.load(obj)
                                                            }
                                                            // 同样：构造期不动数据，等 ruleVersion 变更。

                                                            RowLayout {
                                                                Layout.fillWidth: true
                                                                spacing: 6
                                                                ComboBox {
                                                                    id: ruleType
                                                                    Layout.fillWidth: true
                                                                    Layout.preferredWidth: 170
                                                                    Layout.minimumWidth: 110
                                                                    Layout.maximumWidth: 280
                                                                    model: page.ruleLabels
                                                                    onActivated: {
                                                                        var o = rsRow.rsArr(); if (!o) return
                                                                        if (!o.rules) o.rules = []
                                                                        o.rules[ruleRow.idx] = {"type": page.ruleTypes[index], "p1": "", "p2": "", "p3": "", "p4": "", "reversed": false}
                                                                        ruleRow.obj = o.rules[ruleRow.idx]
                                                                        revSw.checked = false
                                                                    }
                                                                }
                                                                Item { Layout.fillWidth: true }
                                                                PillButton {
                                                                    id: revSw
                                                                    text: "取反"
                                                                    onClicked: if (obj) obj.reversed = checked
                                                                }
                                                            }
                                                            Loader {
                                                                id: ruleFld
                                                                Layout.fillWidth: true
                                                                sourceComponent: page.ruleFieldComp(ruleRow.obj ? ruleRow.obj.type : "")
                                                                onLoaded: ruleRow.refreshFields()
                                                            }
                                                            Button {
                                                                text: "移除"
                                                                implicitWidth: 52
                                                                implicitHeight: 30
                                                                onClicked: page.removeRuleItem(rsRow.idx, ruleRow.idx)
                                                            }
                                                        }
                                                    }
                                                    Button { text: "+ 添加规则"; onClicked: page.addRuleItem(rsRow.idx) }
                                                }
                                            }
                                        }
                                    }
                        }
                    }

                    Frame {
                        Layout.fillWidth: true
                        radius: page.cardRadius

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 12

                            Text {
                                typography: Typography.BodyStrong
                                text: "行动（顺序执行，可排序）"
                            }
                            Text {
                                text: "运行命令、自动化提醒、打开应用、等待、广播信号、设标志、设置配置项、锁定配置项、重启主程序。"
                                wrapMode: Text.Wrap
                                Layout.fillWidth: true
                            }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Repeater {
                                            model: page.actCount
                                            delegate: ColumnLayout {
                                                id: actRow
                                                Layout.fillWidth: true
                                                spacing: 6
                                                property int idx: index
                                                property int ver: page.actVersion
                                                property var obj: null
                                                onVerChanged: initRow()

                                                function arr() { var r = page.cur(); return r ? (r.actions || []) : [] }
                                                function initRow() {
                                                    var a = arr()
                                                    if (idx >= a.length) { obj = null; return }
                                                    obj = a[idx]
                                                    actType.currentIndex = Math.max(0, page.actTypes.indexOf(obj.type || ""))
                                                    refreshFields()
                                                }
                                                function refreshFields() {
                                                    if (obj && actFld.item && actFld.item.load) actFld.item.load(obj)
                                                }
                                                // 刻意不在构造期 initRow()：初始化统一由上面
                                                // 那次延后的版本号变更（onVerChanged）驱动，
                                                // 保证发生在 delegate 建好之后。

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6
                                                    Text {
                                                        text: (actRow.idx + 1) + "."
                                                        Layout.preferredWidth: 16
                                                        Layout.alignment: Qt.AlignVCenter
                                                        opacity: 0.6
                                                    }
                                                    ComboBox {
                                                        id: actType
                                                        Layout.fillWidth: true
                                                        Layout.preferredWidth: 170
                                                        Layout.minimumWidth: 110
                                                        Layout.maximumWidth: 280
                                                        model: page.actLabels
                                                        onActivated: {
                                                            var r = page.cur(); if (!r || !r.actions) return
                                                            r.actions[actRow.idx] = {"type": page.actTypes[index], "p1": "", "p2": "", "p3": "", "p4": ""}
                                                            actRow.obj = r.actions[actRow.idx]
                                                        }
                                                    }
                                                    Item { Layout.fillWidth: true }
                                                    Button { text: "↑"; implicitWidth: 30; implicitHeight: 30; onClicked: page.moveAction(actRow.idx, -1) }
                                                    Button { text: "↓"; implicitWidth: 30; implicitHeight: 30; onClicked: page.moveAction(actRow.idx, 1) }
                                                    Button { text: "移除"; implicitWidth: 52; implicitHeight: 30; onClicked: page.removeAction(actRow.idx) }
                                                }
                                                Loader {
                                                    id: actFld
                                                    Layout.fillWidth: true
                                                    sourceComponent: page.actFieldComp(actRow.obj ? actRow.obj.type : "")
                                                    onLoaded: actRow.refreshFields()
                                                }
                                            }
                                        }
                                        Button { text: "+ 添加行动"; onClicked: page.addAction() }
                                    }
                        }
                    }

                    }
                }


            }
        }
    }


    /*!
        选择应用（RinUI Dialog）

        以前是「本页覆盖层 Item」：编辑面板挂到窗口根节点之后，它会被面板整个盖住，
        点了「列表…」看起来像没反应。改成 Dialog（Popup 走窗口 overlay，天然在最上层），
        标题栏 / 遮罩 / 层级都和主程序自己的弹窗一致。
    */
    Dialog {
        id: appPickDialog
        modal: true
        title: "选择应用"
        width: Math.min(560, Math.max(380, (page.Window && page.Window.width ? page.Window.width : 900) * 0.6))
        height: Math.min(520, Math.max(340, (page.Window && page.Window.height ? page.Window.height : 700) * 0.72))
        closePolicy: Popup.NoAutoClose

        onOpened: {
            appPickSearch.text = ""
            // 读一次缓存即可：getCachedAppsJson() 内部在缓存为空时会触发
            // app_index.prefetch_async()（后台线程枚举，不阻塞图形线程）。
            page.ensureApps(false)
            appPickList.refresh()
            appPoll.restart()          // 抓到之前每隔 800ms 自动重读一次
        }
        visible: page.appPicking
        onClosed: if (page.appPicking) page.appPicking = false

        // 后台枚举完成后自动把列表补上，用户不需要点任何按钮
        Timer {
            id: appPoll
            interval: 800
            repeat: true
            property int tries: 0
            onTriggered: {
                if (page.appLabels.length > 0 || tries++ > 25) {
                    appPoll.stop()
                    tries = 0
                }
                page.ensureApps(false)
                appPickList.refresh()
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            TextField {
                id: appPickSearch
                Layout.fillWidth: true
                placeholderText: "输入关键字筛选（例如 chrome、微信、记事本）"
                onTextChanged: appPickList.refresh()
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 6
                color: "transparent"
                border.width: Theme.currentTheme.appearance.borderWidth
                border.color: Theme.currentTheme.colors.windowBorderColor

                ListView {
                    id: appPickList
                    anchors.fill: parent
                    anchors.rightMargin: 14          // 给滚动条留位置
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    currentIndex: -1

                    function refresh() {
                        var kw = String(appPickSearch.text || "").toLowerCase()
                        var out = []
                        for (var i = 0; i < page.appLabels.length; i++) {
                            if (!kw || String(page.appLabels[i]).toLowerCase().indexOf(kw) >= 0)
                                out.push(i)
                        }
                        appPickList.model = out
                    }

                    Text {
                        anchors.centerIn: parent
                        width: parent.width - 40
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        visible: appPickList.count === 0
                        text: page.appLabels.length === 0
                              ? "正在获取应用列表…（首次约 3 秒，后台完成会自动出现；不用点任何按钮）"
                              : "没有匹配的应用，换个关键字试试。"
                    }

                    delegate: ItemDelegate {
                        width: appPickList.width
                        text: page.appLabels[modelData]
                        onClicked: {
                            appPickList.currentIndex = index
                            page.appPickValue = page.appTargets[modelData]
                        }
                    }

                    // 常驻、可直接拖的右侧滚动条
                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AlwaysOn
                        width: 12
                        minimumSize: 0.08
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideMiddle
                    text: page.appPickValue ? ("已选：" + page.appPickValue) : "未选择（在上面的列表里点一项）"
                }
                Button {
                    text: "重新抓取"
                    onClicked: {
                        if (backend) backend.prefetchAppsAsync()
                        page.appLabels = []
                        appPickList.refresh()
                        appPoll.restart()
                    }
                }
                Button {
                    text: "取消"
                    onClicked: page.appPicking = false
                }
                Button {
                    text: "确定"
                    highlighted: true
                    enabled: !!page.appPickValue
                    onClicked: page.acceptAppPick()
                }
            }
        }
    }

    /* 通用列表挑选（科目 / 教师 / 主题 / 预设 / 配置项 …）：RinUI Dialog

       同样从「本页覆盖层 Item」改成 Dialog：Popup 在窗口 overlay 上，
       不会被编辑面板盖住；标题栏、遮罩、按钮都跟主程序弹窗一致。 */
    Dialog {
        id: listPickDialog
        modal: true
        title: page.listPickTitle
        width: Math.min(560, Math.max(380, (page.Window && page.Window.width ? page.Window.width : 900) * 0.6))
        height: Math.min(520, Math.max(340, (page.Window && page.Window.height ? page.Window.height : 700) * 0.72))
        closePolicy: Popup.NoAutoClose

        visible: page.listPicking
        onClosed: if (page.listPicking) page.listPicking = false

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            TextField {
                id: listPickSearch
                Layout.fillWidth: true
                placeholderText: "输入关键字筛选"
                onTextChanged: listPickFilter.refresh()
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: 6
                color: "transparent"
                border.width: Theme.currentTheme.appearance.borderWidth
                border.color: Theme.currentTheme.colors.windowBorderColor

                ListView {
                    id: listPickFilter
                    anchors.fill: parent
                    anchors.rightMargin: 14          // 给滚动条留位置
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds

                    function refresh() {
                        var kw = String(listPickSearch.text || "").toLowerCase()
                        var out = []
                        for (var i = 0; i < page.listPickLabels.length; i++) {
                            if (!kw || String(page.listPickLabels[i]).toLowerCase().indexOf(kw) >= 0)
                                out.push(i)
                        }
                        listPickFilter.model = out
                    }

                    Text {
                        anchors.centerIn: parent
                        width: parent.width - 40
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        visible: listPickFilter.count === 0
                        text: page.listPickLabels.length === 0
                              ? "这个列表现在是空的（主程序里还没有对应内容）。"
                              : "没有匹配的项，换个关键字试试。"
                    }

                    delegate: ItemDelegate {
                        width: listPickFilter.width
                        text: page.listPickLabels[modelData]
                        onClicked: {
                            page.listPickIndex = modelData
                            page.listPickValue = String(page.listPickLabels[modelData])
                        }
                    }

                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AlwaysOn
                        width: 12
                        minimumSize: 0.08
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideMiddle
                    text: page.listPickValue
                          ? ("已选：" + page.listPickValue)
                          : "未选择（在上面的列表里点一项）"
                }
                Button {
                    text: "取消"
                    onClicked: page.listPicking = false
                }
                Button {
                    text: "确定"
                    highlighted: true
                    enabled: page.listPickIndex >= 0
                    onClicked: page.acceptListPick(page.listPickIndex)
                }
            }
        }
    }

    // ══════════════ 导入确认：合并 or 替换 ══════════════
    ButtonGroup { id: importModeGroup }

    Dialog {
        id: importDialog
        modal: true
        title: "导入自动化"
        standardButtons: Dialog.Ok | Dialog.Cancel
        width: Math.min(480, Math.max(320, page.width - 96))

        onOpened: {
            if (footer && footer.okButton) footer.okButton.text = "导入"
            if (footer && footer.cancelButton) footer.cancelButton.text = "取消"
        }
        onAccepted: page.doImport()
        onRejected: page.importPath = ""      // 取消：清掉待导入路径

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            Text {
                id: importSummary
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: ""
            }
            RadioButton {
                id: importMerge
                text: "合并到现有规则（重复的自动跳过）"
                ButtonGroup.group: importModeGroup
                checked: true
            }
            RadioButton {
                id: importReplace
                text: "替换全部现有规则（现有规则会被清空）"
                ButtonGroup.group: importModeGroup
            }
            PillButton {
                id: importDisable
                // 从别的机器拿来的规则可能带「关机 / 重启」这类行动：
                // 默认让它导入后先停着，用户确认过再启用。
                text: "导入后先停用"
            }
        }
    }

    // ══════════════ 删除确认 ══════════════
    Dialog {
        id: confirmDialog
        modal: true
        title: "删除自动化"
        standardButtons: Dialog.Ok | Dialog.Cancel
        width: Math.min(420, Math.max(300, page.width - 96))

        onOpened: {
            if (footer && footer.okButton) footer.okButton.text = "删除"
            if (footer && footer.cancelButton) footer.cancelButton.text = "取消"
        }
        onAccepted: page.doDelete()

        Text {
            id: confirmText
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: ""
        }
    }


    // 刻意不做「页面加载后自动预枚举」：
    // 枚举要起一次 PowerShell（约 3 秒），若在图形线程的 Timer 回调里同步执行，
    // 会把事件循环卡住 3 秒，实测会让主程序在 QML 引擎层崩溃（Qt6Qml.dll / 0xc0000005）。
    // 现在改为主程序后台线程预先枚举并落盘缓存，QML 只读缓存（瞬时返回）。

    Timer {
        id: firstLoad
        interval: 300
        repeat: false
        onTriggered: page.reload()
    }

    Timer {
        id: saveTimer
        interval: 1500
        onTriggered: { statusText = "" }
    }
}
