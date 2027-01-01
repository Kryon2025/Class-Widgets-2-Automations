"""Kryon 自动化 —— 为 Class Widgets 2 提供自动化能力。

实现「自动化」（触发器 + 规则集 + 行动 + 恢复）引擎，
注册为官方 AutomationTask 进入主程序调度。
"""

from __future__ import annotations

import datetime
import json
from pathlib import Path

from ClassWidgets.SDK import CW2Plugin, PluginAPI
from loguru import logger
from PySide6.QtCore import Signal, Slot

from automations import RuleEngine
from widget_backend import AutomationsWidgetBackend
import deps
import scroll_text

CFG_NAME = "com.kryon.automations.json"

# 官方自动化任务框架（主程序运行时可用；降级则用引擎自带的每秒定时器）
try:
    from src.core.automations.base import AutomationTask
    HAS_OFFICIAL_TASK = True
except Exception:
    AutomationTask = object
    HAS_OFFICIAL_TASK = False


class RuleEngineTask(AutomationTask):
    """把 RuleEngine 包装为官方 AutomationTask，纳入主程序每秒调度。"""

    def __init__(self, central, engine: RuleEngine):
        super().__init__(central)
        self._engine = engine

    @property
    def name(self) -> str:
        return "com.kryon.automations.engine"

    def update(self) -> None:
        self._engine.update()


def _app_root() -> Path:
    # <主程序根>/plugins/com.kryon.automations/main.py -> 主程序根
    return Path(__file__).resolve().parent.parent.parent


class Plugin(CW2Plugin):
    """Kryon 自动化：引擎 + 设置页后端。"""

    # 依赖安装进度（供设置页进度条用）：done, total, name
    depsProgress = Signal(int, int, str)
    rulesChanged = Signal()          # 引擎在后台改动了规则（如自动停用）

    def __init__(self, api: PluginAPI):
        super().__init__(api)
        self._engine: RuleEngine | None = None
        self._task: RuleEngineTask | None = None
        self._debugger = None
        self._widget_backend: AutomationsWidgetBackend | None = None
        self._quick_manager = None          # 快捷面板「快捷管理自动化」小窗
        self._old_plugin_on = False      # 旧的「Kryon的自动化」是否仍在启用

    def on_load(self):
        super().on_load()
        # 地基：先把插件自带的依赖解包就绪，后面的能力（SMTC/通知等）才可用
        try:
            r = deps.ensure()
            logger.info("[automations] 自带依赖: {}/{}", r.get("done"), r.get("total"))
        except Exception as e:
            logger.warning("[automations] 自带依赖初始化失败: {}", e)

        # 通知 provider 必须在这里注册：主程序只在插件回调（on_load 等）期间设置
        # current_plugin，等自动化触发时再注册会被拒绝
        # （components.py:107 → No plugin context available），灵动通知就发不出去。
        provider = None
        try:
            provider = self.api.notification.register_provider(
                provider_id=getattr(self, "pid", None) or "com.kryon.automations",
                name="丰富的自动化 / Automations",
                icon="icon.png",
                # 必须为 False：True 会让宿主把每条灵动通知【自动镜像】成一条
                # 系统通知，用户会看到"灵动通知结束后又响一声另一种样式"的重复打扰。
                # 系统通知由「发送系统通知」行动单独负责（notify.send）。
                use_system_notify=False,
            )
            logger.info("[automations] 通知 provider 已注册")
        except Exception as e:
            logger.warning("[automations] 注册通知 provider 失败: {}", e)

        storage = _app_root() / "configs" / "plugins" / CFG_NAME
        try:
            self._engine = RuleEngine(self.api, storage, getattr(self, "pid", None))
            # 自动停用发生在引擎内部，界面不知道；接个回调让设置页刷新
            self._engine.on_rules_changed = self.rulesChanged.emit
            if provider is not None:
                self._engine.set_notification_provider(provider)
            self._engine.load()
            if HAS_OFFICIAL_TASK:
                try:
                    self._engine._tick_timer.stop()  # 由官方调度驱动
                except Exception:
                    pass
                self._task = RuleEngineTask(self.api._app, self._engine)
                self.api.automation.register(self._task)
                logger.info("[automations] 已注册官方自动化任务")
            logger.info("[automations] 引擎已启动, 规则数: {}", len(self._engine.get_rules()))
        except Exception as e:
            logger.warning("[automations] 引擎启动失败: {}", e)
            self._engine = None

        # 全屏文字播放窗口的 GUI 桥（必须在这里建立，on_load 处于 GUI 线程）
        try:
            scroll_text.init()
        except Exception as e:
            logger.warning("[automations] 全屏文字模块初始化失败: {}", e)

        # 确认弹窗的 GUI 桥（同上，必须在 GUI 线程建立）
        try:
            import confirm_dialog
            confirm_dialog.init(getattr(self.api, "_app", None))
        except Exception as e:
            logger.warning("[automations] 确认弹窗模块初始化失败: {}", e)

        # 检测旧插件是否还在启用：两套引擎并存会让同一条规则触发两次
        try:
            self._old_plugin_on = self._detect_old_plugin()
        except Exception as e:
            logger.warning("[automations] 旧插件检测失败: {}", e)

        try:
            self.api.ui.register_settings_page(
                qml_path=str(Path(__file__).parent / "qml" / "settings.qml"),
                title="丰富的自动化",
                icon="ic_fluent_arrow_autofit_height_20_regular",
            )
            logger.info("[automations] 设置页注册成功")
        except Exception as e:
            logger.warning("[automations] 注册设置页失败: {}", e)

        try:
            self._widget_backend = AutomationsWidgetBackend(self)
            self.api.widgets.register(
                widget_id="com.kryon.automations.status",
                name="自动化",
                qml_path=str(Path(__file__).parent / "qml" / "widget.qml"),
                backend_obj=self._widget_backend,
                default_settings={},
            )
            logger.info("[automations] 小组件注册成功")
        except Exception as e:
            logger.warning("[automations] 注册小组件失败: {}", e)

        # 快捷面板（托盘面板）里的「快捷管理自动化」
        try:
            self.api.ui.register_shortcut(
                "quick_manage",
                "快捷管理自动化",
                "icon.png",
                self.openQuickManager,
            )
            logger.info("[automations] 快捷面板条目已注册")
        except Exception as e:                           # noqa: BLE001
            logger.warning("[automations] 注册快捷面板条目失败: {}", e)

        if self._engine is not None:
            try:
                self._engine.app_started()
            except Exception as e:
                logger.warning("[automations] 启动触发失败: {}", e)

    def on_unload(self):
        super().on_unload()
        if self._task is not None:
            try:
                self.api._app.automation_manager.remove_task(self._task.name)
            except Exception:
                pass
            self._task = None
        if self._engine is not None:
            try:
                self._engine.shutdown()
            except Exception as e:
                logger.warning("[automations] 引擎停止异常: {}", e)
            self._engine = None
        if self._debugger is not None:
            try:
                self._debugger.close()
                self._debugger.deleteLater()
            except Exception:
                pass
            self._debugger = None
        if self._quick_manager is not None:
            try:
                self._quick_manager.close()
                self._quick_manager.deleteLater()
            except Exception:
                pass
            self._quick_manager = None
        logger.info("[automations] 插件已卸载")

    # ── 设置页槽 ─────────────────────────────────────────────

    @Slot(result=str)
    def getDepsStatusJson(self) -> str:
        """自带依赖的状态（设置页「附加选项」用）。"""
        try:
            return json.dumps(deps.status(), ensure_ascii=False)
        except Exception as e:
            logger.warning("[automations] 读依赖状态失败: {}", e)
            return "{}"

    @Slot(result=bool)
    def installDeps(self) -> bool:
        """（重）安装随插件分发的依赖，过程中发 depsProgress 信号刷进度条。"""
        def cb(done, total, name):
            try:
                self.depsProgress.emit(int(done), int(total), str(name))
            except Exception:
                pass
        try:
            deps.ensure(progress=cb)
            return True
        except Exception as e:
            logger.warning("[automations] 安装依赖失败: {}", e)
            return False

    @Slot(str, result=bool)
    def canImport(self, module: str) -> bool:
        """某项能力是否可用（依赖是否就绪）。"""
        return deps.can_import(str(module or ""))

    @Slot(result=bool)
    def rollcallAvailable(self) -> bool:
        """随机点名插件是否在场。"""
        try:
            return self._engine is not None and self._engine._rollcall() is not None
        except Exception:
            return False

    @Slot(result=bool)
    def rollcallExtEnabled(self) -> bool:
        try:
            if self._engine is None:
                return False
            self._engine.ensure_ext_defaults()   # 首次读取时按插件是否在场定默认值
            return bool(self._engine.ext_enabled("rollcall"))
        except Exception:
            return False

    @Slot(bool, result=bool)
    def setRollcallExtEnabled(self, on: bool) -> bool:
        try:
            return bool(self._engine.set_ext("rollcall", on)) if self._engine else False
        except Exception:
            return False

    @Slot(result=bool)
    def sysNotifyExtEnabled(self) -> bool:
        try:
            if self._engine is None:
                return True
            self._engine.ensure_ext_defaults()
            return bool(self._engine.ext_enabled("sys_notify"))
        except Exception:
            return True

    @Slot(bool, result=bool)
    def setSysNotifyExtEnabled(self, on: bool) -> bool:
        try:
            return bool(self._engine.set_ext("sys_notify", on)) if self._engine else False
        except Exception:
            return False

    @Slot(result=str)
    def getHintsJson(self) -> str:
        """已被用户关掉的设置页提示（key → true）。"""
        try:
            hints = self._engine.get_hints() if self._engine else {}
            return json.dumps(hints, ensure_ascii=False)
        except Exception as e:
            logger.warning("[automations] 读取提示状态失败: {}", e)
            return "{}"

    @Slot(str, result=bool)
    def dismissHint(self, key: str) -> bool:
        """记住某个提示已被关闭，下次不再显示。"""
        try:
            return bool(self._engine.dismiss_hint(key)) if self._engine else False
        except Exception as e:
            logger.warning("[automations] 记录提示状态失败: {}", e)
            return False


    # ── 旧插件并存检测 ──────────────────────────────────────
    def _detect_old_plugin(self) -> bool:
        """3.0.x 的「更好的自动化」若仍在本机且处于启用状态，返回 True。

        3.1.0 起回归 com.kryon.automations，规则已自动迁移；
        两套引擎同时跑会让同一条规则触发两次，所以检测到就提示一次。
        """
        root = _app_root()
        old_id = "org.cslblog.betterautomations"
        if not (root / "plugins" / old_id).exists():
            return False
        enabled = []
        try:
            cfg = json.loads((root / "configs" / "configs.json").read_text(encoding="utf-8"))
            enabled = ((cfg.get("plugins") or {}).get("enabled") or [])
        except Exception as e:                            # noqa: BLE001
            logger.debug("[automations] 读 configs.json 失败，按已启用处理: {}", e)
            enabled = [old_id]
        if old_id not in enabled:
            return False
        # 只弹一次系统通知，避免每次开机都打扰
        flag = root / "configs" / "plugins" / f"{getattr(self, 'pid', '') or CFG_NAME[:-5]}.old_plugin_notified"
        if not flag.exists():
            try:
                import notify
                notify.send(
                    "丰富的自动化",
                    "检测到旧插件「更好的自动化」仍在启用。请停用或卸载它，否则同一条规则会触发两次；规则已自动迁移，无需重新配置。",
                )
            except Exception as e:                        # noqa: BLE001
                logger.warning("[automations] 旧插件提示通知发送失败: {}", e)
            try:
                flag.parent.mkdir(parents=True, exist_ok=True)
                flag.write_text("1", encoding="utf-8")
            except Exception:                             # noqa: BLE001
                pass
        logger.warning("[automations] 旧插件 org.cslblog.betterautomations 仍在启用，已提示用户停用")
        return True

    # ── 全屏播放文字 ────────────────────────────────────────
    @Slot()
    def openScrollTextEditor(self) -> None:
        """手动触发：打开输入窗口，输入后直接全屏播放。"""
        try:
            scroll_text.open_editor()
        except Exception as e:                        # noqa: BLE001
            logger.warning("[automations] 打开全屏文字输入窗口失败: {}", e)

    @Slot(str, int, str, str)
    def playScrollText(self, text: str, duration: int, speed: str, size: str) -> None:
        try:
            scroll_text.show_scroll_text(text, duration, speed, size)
        except Exception as e:                        # noqa: BLE001
            logger.warning("[automations] 全屏文字播放失败: {}", e)

    # 上课 / 活动期间一律不准推送（远程横幅也不许弹）
    BLOCKING_STATUS = ("class", "activity")

    def _blocking_status(self) -> str:
        """当前是否落在「不准推送」的状态里；是则返回状态名，否则返回空串。"""
        try:
            status = str(self._engine._safe_status() or "") if self._engine else ""
        except Exception:                             # noqa: BLE001
            status = ""
        return status if status in self.BLOCKING_STATUS else ""

    @Slot(result=str)
    def bannerBlockReason(self) -> str:
        """给别的插件问「现在能不能推横幅」：能推返回空串，不能推返回原因。"""
        status = self._blocking_status()
        if not status:
            return ""
        return "正在上课，禁止推送横幅" if status == "class" else "正在活动，禁止推送横幅"

    @Slot(str, int, result=bool)
    def playBanner(self, text: str, duration: int) -> bool:
        """供其它插件（如「课表同步」远程推送）调用：只以顶部横幅模式显示一段文字。

        duration 为秒，0 = 一直显示到手动退出。返回是否成功弹出。
        上课 / 活动中直接拒绝，不弹也不排队。
        """
        try:
            body = str(text or "").strip()
            if not body:
                return False
            status = self._blocking_status()
            if status:
                logger.warning("[automations] 当前状态 {}，拒绝远程横幅", status)
                return False
            scroll_text.show_scroll_text(body, max(0, int(duration or 0)),
                                         "normal", "normal", "banner", external=True)
            logger.info("[automations] 外部调用播放横幅: {} 字, {}s", len(body), duration)
            return True
        except Exception as e:                        # noqa: BLE001
            logger.warning("[automations] 播放横幅失败: {}", e)
            return False

    @Slot(result=bool)
    def oldPluginConflict(self) -> bool:
        return bool(self._old_plugin_on)

    @Slot(result=str)
    def getRulesJson(self) -> str:
        rules = self._engine.get_rules() if self._engine else []
        return json.dumps(rules, ensure_ascii=False)

    @Slot(result=str)
    def activeRuleUidsJson(self) -> str:
        """当前已生效（运行中）的自动化 uid 列表，供设置页卡片状态点使用。"""
        try:
            uids = list(getattr(self._engine, "_active", {}).keys()) if self._engine else []
        except Exception:
            uids = []
        return json.dumps(uids, ensure_ascii=False)

    @Slot(str, result=bool)
    def saveRulesJson(self, rules_json: str) -> bool:
        if self._engine is None:
            return False
        try:
            data = json.loads(rules_json or "[]")
        except Exception:
            return False
        return self._engine.set_rules(data)

    @Slot(int, result=bool)
    def fireRuleNow(self, index: int) -> bool:
        if self._engine is None:
            return False
        return self._engine.fire_now(index)

    # ── 快捷面板：快捷管理自动化 ────────────────────────────

    def _settings_page_uri(self) -> str:
        """本插件注册给主程序的设置页 URL（file:// 形式）；拿不到时按文件路径拼。"""
        pid = getattr(self, "pid", None) or "com.kryon.automations"
        try:
            pages = getattr(self.api.ui, "pages", None) or []
            for p in pages:
                if isinstance(p, dict) and p.get("id") == pid and p.get("page"):
                    return str(p.get("page"))
        except Exception as e:                           # noqa: BLE001
            logger.debug("[automations] 读已注册设置页失败: {}", e)
        try:
            return (Path(__file__).resolve().parent / "qml" / "settings.qml").as_uri()
        except Exception:                                # noqa: BLE001
            return ""

    @Slot(result=bool)
    def open_settings_page(self) -> bool:
        """打开主程序设置窗口并直接导航到本插件的设置页。

        主程序的设置窗口是 FluentWindow：导航视图的 navigationView.safePush(page)
        就是点左侧导航项走的那条路（RinUI 的 NavigationItem 里也是这么调的）。
        调不到就返回 False，由调用方提示，不影响主程序。
        """
        try:
            app = getattr(self.api, "_app", None)
            wm = getattr(app, "window_manager", None)
            if wm is None:
                logger.warning("[automations] 打开设置页失败：拿不到主程序窗口管理器")
                return False
            wm.open("settings")
            window = wm.ensure("settings")
            root = getattr(window, "root_window", None)
            if root is None:
                logger.warning("[automations] 打开设置页失败：设置窗口还没就绪")
                return False
            uri = self._settings_page_uri()
            if not uri:
                return False
            nav = None
            try:
                nav = root.property("navigationView")
            except Exception as e:                       # noqa: BLE001
                logger.debug("[automations] 读 navigationView 失败: {}", e)
            if nav is None:
                logger.warning("[automations] 打开设置页失败：设置窗口里没有 navigationView")
                return False
            engine = getattr(window, "engine", None)
            if engine is None:
                return False
            from PySide6.QtQml import QQmlExpression
            expr = QQmlExpression(engine.rootContext(), nav,
                                  "safePush(%s, false, false)" % json.dumps(uri))
            expr.evaluate()
            if expr.hasError():
                logger.warning("[automations] 导航到插件设置页失败: {}",
                               expr.error().toString())
                return False
            logger.info("[automations] 已导航到插件设置页: {}", uri)
            return True
        except Exception as e:                           # noqa: BLE001
            logger.warning("[automations] 打开插件设置页失败: {}", e)
            return False

    @Slot()
    def openQuickManager(self) -> None:
        """打开「快捷管理自动化」小窗（快捷面板条目触发）。"""
        try:
            if self._quick_manager is None:
                from quick_manager import QuickRuleWindow
                self._quick_manager = QuickRuleWindow(self)
            self._quick_manager.show()
        except Exception as e:                           # noqa: BLE001
            logger.warning("[automations] 打开「快捷管理自动化」失败: {}", e)

    @Slot(result=bool)
    def reloadRules(self) -> bool:
        if self._engine is None:
            return False
        self._engine.load()
        return True

    # ── 规则导出 / 导入 ─────────────────────────────────────
    # 文件选择框只在用户点按钮时打开（主动触发的模态框，不参与 QML 布局）。

    @staticmethod
    def _default_file_dir() -> str:
        """给文件框一个像样的默认目录：桌面 → 文档 → 家目录。"""
        try:
            from PySide6.QtCore import QStandardPaths
            for loc in (QStandardPaths.StandardLocation.DesktopLocation,
                        QStandardPaths.StandardLocation.DocumentsLocation,
                        QStandardPaths.StandardLocation.HomeLocation):
                d = QStandardPaths.writableLocation(loc)
                if d and Path(d).is_dir():
                    return d
        except Exception:                                # noqa: BLE001
            pass
        return str(Path.home())

    @Slot(result=str)
    def pickExportPath(self) -> str:
        """选导出位置，返回文件路径（取消返回空串）。"""
        try:
            from PySide6.QtWidgets import QFileDialog
            name = "自动化规则-%s.json" % datetime.datetime.now().strftime("%Y%m%d-%H%M")
            default = str(Path(self._default_file_dir()) / name)
            path, _ = QFileDialog.getSaveFileName(
                None, "导出自动化规则", default,
                "JSON 文件 (*.json);;所有文件 (*.*)")
            path = (path or "").strip()
            if path and not path.lower().endswith(".json"):
                path += ".json"
            return path
        except Exception as e:                           # noqa: BLE001
            logger.warning("[automations] 打开导出对话框失败: {}", e)
            return ""

    @Slot(str, result=str)
    def exportRules(self, path: str) -> str:
        """把全部规则写到 path；返回结果 JSON（ok / count / message）。"""
        if self._engine is None:
            return json.dumps({"ok": False, "message": "引擎未就绪"}, ensure_ascii=False)
        try:
            return json.dumps(self._engine.export_rules(path), ensure_ascii=False)
        except Exception as e:                           # noqa: BLE001
            logger.warning("[automations] 导出规则失败: {}", e)
            return json.dumps({"ok": False, "message": str(e)}, ensure_ascii=False)

    @Slot(result=str)
    def pickImportPath(self) -> str:
        """选要导入的文件，返回路径（取消返回空串）。"""
        try:
            from PySide6.QtWidgets import QFileDialog
            path, _ = QFileDialog.getOpenFileName(
                None, "导入自动化规则", self._default_file_dir(),
                "JSON 文件 (*.json);;所有文件 (*.*)")
            return (path or "").strip()
        except Exception as e:                           # noqa: BLE001
            logger.warning("[automations] 打开导入对话框失败: {}", e)
            return ""

    @Slot(str, result=str)
    def previewImport(self, path: str) -> str:
        """导入前预览：只读文件，返回条数与名称（不改规则）。"""
        if self._engine is None:
            return json.dumps({"ok": False, "message": "引擎未就绪"}, ensure_ascii=False)
        try:
            return json.dumps(self._engine.preview_import(path), ensure_ascii=False)
        except Exception as e:                           # noqa: BLE001
            logger.warning("[automations] 预览导入文件失败: {}", e)
            return json.dumps({"ok": False, "message": str(e)}, ensure_ascii=False)

    @Slot(str, str, bool, result=str)
    def importRules(self, path: str, mode: str, disable: bool) -> str:
        """按 mode（merge / replace）导入规则；disable=True 时导入的规则先设为停用。"""
        if self._engine is None:
            return json.dumps({"ok": False, "message": "引擎未就绪"}, ensure_ascii=False)
        try:
            return json.dumps(self._engine.import_rules(path, mode, bool(disable)),
                              ensure_ascii=False)
        except Exception as e:                           # noqa: BLE001
            logger.warning("[automations] 导入规则失败: {}", e)
            return json.dumps({"ok": False, "message": str(e)}, ensure_ascii=False)

    @Slot(result=str)
    def getFlagsJson(self) -> str:
        """当前已设标志（供设标志/读标志参考）。"""
        flags = self._engine.get_flags() if self._engine else {}
        return json.dumps(flags, ensure_ascii=False)

    @Slot(result=str)
    def getPresetsJson(self) -> str:
        """组件方案列表（供"切换组件方案"使用）。"""
        try:
            presets = self.api.globalconfig.configs.preferences.widgets_presets or {}
            return json.dumps(sorted(str(k) for k in presets), ensure_ascii=False)
        except Exception:
            return "[]"

    @Slot(result=str)
    def getSubjectsJson(self) -> str:
        """科目名与教师名列表（供"科目是/教师是"下拉）。"""
        try:
            schedule = self.api.schedule.get()
            subjects: list[str] = []
            teachers: list[str] = []
            seen: set[str] = set()
            for s in (getattr(schedule, "subjects", None) or []):
                name = getattr(s, "name", None) or (s.get("name") if isinstance(s, dict) else None)
                simplified = getattr(s, "simplifiedName", None) or (s.get("simplifiedName") if isinstance(s, dict) else None)
                teacher = getattr(s, "teacher", None) or (s.get("teacher") if isinstance(s, dict) else None)
                label = str(name or simplified or "").strip()
                if label and label not in seen:
                    seen.add(label)
                    subjects.append(label)
                t = str(teacher or "").strip()
                if t and t not in teachers:
                    teachers.append(t)
            return json.dumps({"subjects": subjects, "teachers": teachers}, ensure_ascii=False)
        except Exception as e:
            logger.warning("[automations] 读取科目失败: {}", e)
            return json.dumps({"subjects": [], "teachers": []})

    @Slot(result=str)
    def getThemesJson(self) -> str:
        """主题列表 [[id, name], ...]（供"设置主题"下拉）。"""
        try:
            tm = getattr(self.api._app, "themeManager", None) or getattr(self.api._app, "theme_manager", None)
            themes = []
            if tm is not None:
                # 不同版本里 themes 可能是 list 属性，也可能是方法
                for name in ("themes", "theme_list", "themes_list", "list"):
                    val = getattr(tm, name, None)
                    if val is None:
                        continue
                    themes = val() if callable(val) else val
                    if themes:
                        break
                if not themes:
                    for name in ("get_themes", "getThemes", "all_themes"):
                        fn = getattr(tm, name, None)
                        if callable(fn):
                            themes = fn() or []
                            if themes:
                                break

            def field(t, key, default=""):
                if isinstance(t, dict):
                    return t.get(key, default)
                return getattr(t, key, default)

            out = []
            for t in themes or []:
                tid = field(t, "id") or field(t, "name") or ""
                name = field(t, "name") or tid
                if tid:
                    out.append([str(tid), str(name)])
            return json.dumps(out, ensure_ascii=False)
        except Exception as e:
            logger.warning("[automations] 读取主题失败: {}", e)
            return "[]"

    @Slot(result=str)
    def getCachedAppsJson(self) -> str:
        """已安装应用的磁盘缓存（瞬时返回）。没有缓存时顺手启动后台预枚举。

        绝不在图形线程上同步枚举：那要起一次 PowerShell（约 3 秒），
        会卡住事件循环，并会让主程序在 QML 引擎层崩溃。
        """
        try:
            import app_index
            cached = app_index.cached_apps_json()
            if not cached:
                app_index.prefetch_async()
            return cached
        except Exception as e:
            logger.warning("[automations] 读取应用缓存失败: {}", e)
            return ""

    @Slot(result=str)
    def pickExeFile(self) -> str:
        """系统原生文件选择框：挑一个 .exe，返回完整路径（取消则返回空串）。

        只在用户点「浏览…」时调用，是主动触发的模态框，
        不参与 QML 布局，也不触碰任何界面对象，因此没有崩溃风险。
        """
        try:
            from PySide6.QtWidgets import QFileDialog
            path, _ = QFileDialog.getOpenFileName(
                None, "选择程序", "", "可执行文件 (*.exe);;所有文件 (*.*)")
            return path or ""
        except Exception as e:  # noqa: BLE001
            logger.warning("[automations] 打开文件选择框失败: {}", e)
            return ""

    @Slot(result=str)
    def pickSoundFile(self) -> str:
        """系统原生文件选择框：挑一个铃声文件（.wav），取消返回空串。"""
        try:
            from PySide6.QtWidgets import QFileDialog
            path, _ = QFileDialog.getOpenFileName(
                None, "选择铃声", "", "声音文件 (*.wav);;所有文件 (*.*)")
            return path or ""
        except Exception as e:  # noqa: BLE001
            logger.warning("[automations] 打开铃声选择框失败: {}", e)
            return ""

    @Slot(result=str)
    def pickFolder(self) -> str:
        """系统原生目录选择框：返回目录，取消则返回空串。"""
        try:
            from PySide6.QtWidgets import QFileDialog
            return QFileDialog.getExistingDirectory(None, "选择工作目录", "") or ""
        except Exception as e:  # noqa: BLE001
            logger.warning("[automations] 打开目录选择框失败: {}", e)
            return ""

    @Slot(result=bool)
    def prefetchAppsAsync(self) -> bool:
        """后台线程强制重枚举安装应用（不阻塞界面）。

        QML 侧轮询 getCachedAppsJson() 取结果即可，不要用会同步跑
        PowerShell 的 refreshInstalledAppsJson()。
        """
        import app_index
        app_index.prefetch_async(force=True)
        return True

    @Slot(result=str)
    def getInstalledAppsJson(self) -> str:
        """已安装应用列表（开始菜单 + App Paths + UWP/商店应用），供「打开应用」选用。"""
        try:
            import app_index
            return app_index.list_apps_json()
        except Exception as e:
            logger.warning("[automations] 枚举已安装应用失败: {}", e)
            return "[]"

    @Slot(result=str)
    def refreshInstalledAppsJson(self) -> str:
        """强制重新枚举已安装应用（设置页的「刷新列表」）。"""
        try:
            import app_index
            return app_index.list_apps_json(force=True)
        except Exception as e:
            logger.warning("[automations] 刷新已安装应用失败: {}", e)
            return "[]"

    @Slot(str, str, str, result=bool)
    def launchApp(self, target: str, args: str, cwd: str) -> bool:
        """立刻启动一次（设置页里的「试运行」）。"""
        try:
            import app_index
            return app_index.launch(target, args, cwd)
        except Exception as e:
            logger.warning("[automations] 试运行应用失败: {}", e)
            return False

    @Slot()
    def openWindowDebugger(self) -> None:
        """打开窗口规则调试工具（置顶小窗，显示前台窗口信息）。"""
        try:
            if self._debugger is None:
                from window_debugger import WindowDebugger
                self._debugger = WindowDebugger()
            self._debugger.show()
            self._debugger.raise_()
            self._debugger.activateWindow()
        except Exception as e:
            logger.warning("[automations] 打开窗口调试工具失败: {}", e)