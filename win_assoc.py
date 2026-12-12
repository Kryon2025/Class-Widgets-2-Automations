# -*- coding: utf-8 -*-
r"""Windows 文件关联工具：把某个扩展名的默认打开方式改成指定程序。

Windows 8 起，每个用户的文件关联被 HKCU\...\FileExts\<ext>\UserChoice
里的 Hash 保护：Hash 与「键的最后写入时间」绑定，算法可从 Firefox 的实现
还原（见 WindowsUserChoice.cpp）。Windows 11 24H2 起，部分机器启用了新的
UserChoiceLatest 保护（AppDefaultHashRotation），旧 Hash 会被无视——这种
机器上普通程序改不了默认应用，只能返回明确的失败原因。

这里的实现只写 HKCU（当前用户），不需要管理员权限。
"""
from __future__ import annotations

import base64
import ctypes
import hashlib
import os
import re
import struct
import subprocess
import time
import winreg
from ctypes import wintypes
from pathlib import Path
from typing import Optional

USER_EXPERIENCE = ("User Choice set via Windows User Experience "
                   "{D18B6DD5-6124-4341-9318-804003BAFA0B}")
MASK32 = 0xFFFFFFFF
_FILEEXTS = r"Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts"
_CLASSES = r"Software\Classes"
_TOASTS = r"Software\Microsoft\Windows\CurrentVersion\ApplicationAssociationToasts"
_SYSTEM_PROTECTED = ("SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\"
                     "SystemProtectedUserData\\%s\\AnyoneRead\\AppDefaults")
_SHCNE_ASSOCCHANGED = 0x08000000


# ── 基础工具 ────────────────────────────────────────────────

def normalize_ext(value) -> Optional[str]:
    """把 txt / .TXT / 图片 之类归一化成「.txt」；不合法返回 None。"""
    s = str(value or "").strip()
    if not s:
        return None
    if not s.startswith("."):
        s = "." + s
    if not re.match(r"^\.[A-Za-z0-9_+-]+$", s):
        return None
    return s.lower()


def normalize_exe(value, must_exist: bool = True) -> Optional[str]:
    s = str(value or "").strip().strip('"')
    if not s:
        return None
    path = Path(os.path.expandvars(s))
    if must_exist and not path.is_file():
        return None
    return str(path)


def _shcn_changed() -> None:
    """通知外壳「关联变了」，否则资源管理器继续用缓存。"""
    try:
        ctypes.windll.shell32.SHChangeNotify(_SHCNE_ASSOCCHANGED, 0, None, None)
    except Exception:                                        # noqa: BLE001
        pass


def _sid() -> Optional[str]:
    """当前用户的字符串 SID（UserChoice Hash 的一部分）。"""
    try:
        k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        adv = ctypes.WinDLL("advapi32", use_last_error=True)
        k32.GetCurrentProcess.restype = wintypes.HANDLE
        adv.OpenProcessToken.argtypes = [wintypes.HANDLE, wintypes.DWORD,
                                         ctypes.POINTER(wintypes.HANDLE)]
        adv.OpenProcessToken.restype = wintypes.BOOL
        adv.GetTokenInformation.argtypes = [wintypes.HANDLE, ctypes.c_int,
                                            ctypes.c_void_p, wintypes.DWORD,
                                            ctypes.POINTER(wintypes.DWORD)]
        adv.GetTokenInformation.restype = wintypes.BOOL
        adv.ConvertSidToStringSidW.argtypes = [ctypes.c_void_p,
                                               ctypes.POINTER(ctypes.c_wchar_p)]
        adv.ConvertSidToStringSidW.restype = wintypes.BOOL
        handle = wintypes.HANDLE()
        if not adv.OpenProcessToken(k32.GetCurrentProcess(), 0x0008, ctypes.byref(handle)):
            return None
        try:
            size = wintypes.DWORD(0)
            adv.GetTokenInformation(handle, 1, None, 0, ctypes.byref(size))
            buf = ctypes.create_string_buffer(size.value)
            if not adv.GetTokenInformation(handle, 1, buf, size.value, ctypes.byref(size)):
                return None
            sid_ptr = ctypes.cast(buf, ctypes.POINTER(ctypes.c_void_p))[0]
            out = ctypes.c_wchar_p()
            if not adv.ConvertSidToStringSidW(sid_ptr, ctypes.byref(out)):
                return None
            return out.value
        finally:
            k32.CloseHandle(handle)
    except Exception:                                        # noqa: BLE001
        return None


def _scramble(raw: bytes) -> Optional[str]:
    """Windows UserChoice 的「乱序 MD5」：返回 base64 的 8 字节 Hash。"""
    if len(raw) < 8:
        return None
    md5 = hashlib.md5(raw).digest()
    m = struct.unpack("<4I", md5)
    c0s = ((m[0] | 1, 0xCF98B111, 0x87085B9F, 0x12CEB96D, 0x257E1D83),
           (m[1] | 1, 0xA27416F5, 0xD38396FF, 0x7C932B89, 0xBFA49F69))
    c1s = ((m[0] | 1, 0xEF0569FB, 0x689B6B9F, 0x79F8A395, 0xC3EFEA97),
           (m[1] | 1, 0xC31713DB, 0xDDCD1F0F, 0x59C3AF2D, 0x35BD1EC9))
    blocks = len(raw) // 8
    words = struct.unpack("<%dI" % (blocks * 2), raw[:blocks * 8])

    def swap(v: int) -> int:
        return ((v >> 16) | (v << 16)) & MASK32

    h0 = h1 = acc0 = acc1 = 0
    i = 0
    for _ in range(blocks):
        for j in (0, 1):
            c0, c1 = c0s[j], c1s[j]
            word = words[i]
            i += 1
            h0 = (h0 + word) & MASK32
            h0 = (h0 * c0[0]) & MASK32
            h0 = (swap(h0) * c0[1]) & MASK32
            h0 = (swap(h0) * c0[2]) & MASK32
            h0 = (swap(h0) * c0[3]) & MASK32
            h0 = (swap(h0) * c0[4]) & MASK32
            acc0 = (acc0 + h0) & MASK32

            h1 = (h1 + word) & MASK32
            h1 = (swap(h1) * c1[1] + h1 * c1[0]) & MASK32
            h1 = (((h1 >> 16) * c1[2]) + h1 * c1[3]) & MASK32
            h1 = ((swap(h1) * c1[4]) + h1) & MASK32
            acc1 = (acc1 + h1) & MASK32
    return base64.b64encode(struct.pack("<II", h0 ^ h1, acc0 ^ acc1)).decode("ascii")


def user_choice_hash(ext: str, sid: str, progid: str, filetime: int) -> str:
    """按经典 UserChoice 算法算 Hash；ext 需带点、progid 原样。"""
    text = "%s%s%s%08x%08x%s" % (ext, sid, progid,
                                 (filetime >> 32) & MASK32,
                                 filetime & MASK32, USER_EXPERIENCE)
    return _scramble(text.lower().encode("utf-16-le") + b"\x00\x00")


def query_executable(ext: str) -> str:
    """用 AssocQueryString 问系统「这个扩展名现在用什么程序打开」。"""
    try:
        need = wintypes.DWORD(1024)
        buf = ctypes.create_unicode_buffer(1024)
        hr = ctypes.windll.shlwapi.AssocQueryStringW(
            0, 2, ext, None, buf, ctypes.byref(need))       # ASSOCSTR_EXECUTABLE
        return buf.value if hr == 0 else ""
    except Exception:                                        # noqa: BLE001
        return ""


# ── 保护状态 ────────────────────────────────────────────────

def protection_state(ext: Optional[str] = None) -> dict:
    """看这台机器是否启用了新的 UserChoiceLatest 保护。

    返回 {"latest": bool, "hash_version": int|None}：
      latest       —— True 时旧 UserChoice Hash 会被无视
      hash_version —— HKLM 里的 HashVersion（1 = 已迁移到新格式）
    """
    info = {"latest": False, "hash_version": None}
    sid = _sid()
    if sid:
        try:
            key = winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE,
                                 _SYSTEM_PROTECTED % sid, 0, winreg.KEY_READ)
            try:
                info["hash_version"] = int(winreg.QueryValueEx(key, "HashVersion")[0])
            finally:
                winreg.CloseKey(key)
        except OSError:
            pass
    if ext:
        try:
            winreg.OpenKey(winreg.HKEY_CURRENT_USER,
                           _FILEEXTS + "\\" + ext + "\\UserChoiceLatest",
                           0, winreg.KEY_READ).Close()
            info["latest"] = True
        except OSError:
            pass
    if info["hash_version"] == 1:
        info["latest"] = True
    return info


def _last_write(ext: str) -> int:
    key = winreg.OpenKey(winreg.HKEY_CURRENT_USER,
                         _FILEEXTS + "\\" + ext + "\\UserChoice", 0, winreg.KEY_READ)
    try:
        return int(winreg.QueryInfoKey(key)[2])
    finally:
        winreg.CloseKey(key)


def _write_user_choice(ext: str, progid: str, sid: str) -> Optional[str]:
    """写经典 UserChoice（Hash 与键最后写入时间绑定）。"""
    path = _FILEEXTS + "\\" + ext + "\\UserChoice"
    try:
        winreg.DeleteKey(winreg.HKEY_CURRENT_USER, path)
    except OSError:
        pass
    for _ in range(4):
        with winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER, path, 0, winreg.KEY_WRITE) as key:
            winreg.SetValueEx(key, "ProgId", 0, winreg.REG_SZ, progid)
        minute = _last_write(ext) // 60_000_000 * 60_000_000
        digest = user_choice_hash(ext, sid, progid, minute)
        with winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER, path, 0, winreg.KEY_WRITE) as key:
            winreg.SetValueEx(key, "Hash", 0, winreg.REG_SZ, digest)
        if _last_write(ext) // 60_000_000 == minute // 60_000_000:
            return digest
    return None


def _write_toast(progid: str, ext: str) -> None:
    try:
        with winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER, _TOASTS, 0,
                                winreg.KEY_WRITE) as key:
            winreg.SetValueEx(key, progid + "_" + ext, 0, winreg.REG_DWORD, 0)
    except OSError:
        pass


def _ensure_progid(progid: str, exe: str) -> None:
    """注册「这个程序能打开某种文件」所需的 ProgID（只写 HKCU）。"""
    base = _CLASSES + "\\" + progid
    with winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER, base + r"\shell\open\command",
                            0, winreg.KEY_WRITE) as key:
        winreg.SetValueEx(key, "", 0, winreg.REG_SZ, '"%s" "%%1"' % exe)
    with winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER, base, 0, winreg.KEY_WRITE) as key:
        name = Path(exe).stem
        winreg.SetValueEx(key, "", 0, winreg.REG_SZ, name)
        winreg.SetValueEx(key, "FriendlyTypeName", 0, winreg.REG_SZ, name)
    try:
        with winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER, base + r"\DefaultIcon",
                                0, winreg.KEY_WRITE) as key:
            winreg.SetValueEx(key, "", 0, winreg.REG_SZ, '"%s",0' % exe)
    except OSError:
        pass


def _set_classes_mapping(ext: str, progid: str) -> None:
    with winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER,
                            _CLASSES + "\\" + ext, 0, winreg.KEY_WRITE) as key:
        winreg.SetValueEx(key, "", 0, winreg.REG_SZ, progid)
    with winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER,
                            _CLASSES + "\\" + ext + r"\OpenWithProgids",
                            0, winreg.KEY_WRITE) as key:
        winreg.SetValueEx(key, progid, 0, winreg.REG_NONE, b"")


def _machine_assoc(ext: str, progid: str) -> bool:
    """退路：用 assoc 改机器级关联（HKLM，需要管理员权限）。"""
    try:
        result = subprocess.run(["cmd", "/c", "assoc", ext + "=" + progid],
                                capture_output=True, timeout=8)
    except Exception:                                        # noqa: BLE001
        return False
    return result.returncode == 0


# ── 对外接口 ────────────────────────────────────────────────

def set_default_app(ext_value, exe_value) -> dict:
    """把某个扩展名的默认打开方式改成 exe。返回 {ok, message, mode, verified}。

    mode:
      userchoice  —— 经典 UserChoice（Win10 / 未启用新保护的 Win11）
      classes     —— 只写了 HKCU 的 Classes 映射（系统没有既有 UserChoice 时生效）
      blocked     —— 系统启用了 UserChoiceLatest 新保护，改不了
    """
    ext = normalize_ext(ext_value)
    if not ext:
        return {"ok": False, "message": "扩展名不合法（例如 .txt / txt）", "mode": "invalid"}
    exe = normalize_exe(exe_value)
    if not exe:
        return {"ok": False, "message": "程序路径不存在：%s" % exe_value, "mode": "invalid"}

    progid = "Kryon.Automations" + ext.replace(".", "_") + "." + Path(exe).stem.replace(" ", "_")
    try:
        _ensure_progid(progid, exe)
        _set_classes_mapping(ext, progid)
    except OSError as e:
        return {"ok": False, "message": "写注册表失败：%s" % e, "mode": "error"}

    st = protection_state(ext)
    if st["latest"]:
        # 新保护：旧 Hash 被无视，只能尝试机器级关联（需要管理员）
        if _machine_assoc(ext, progid):
            _shcn_changed()
            got = query_executable(ext)
            if got and Path(got).name.lower() == Path(exe).name.lower():
                return {"ok": True, "message": "已改成机器级默认打开方式（管理员权限）",
                        "mode": "machine", "verified": got}
        return {
            "ok": False,
            "mode": "blocked",
            "message": ("当前 Windows 启用了新的默认应用保护（UserChoiceLatest，"
                        "HashVersion=1），普通程序无法直接改默认打开方式；"
                        "请在「设置 → 应用 → 默认应用」里手动设置，"
                        "或者把行动换成「用指定程序打开」类做法。"),
        }

    sid = _sid()
    if sid:
        try:
            digest = _write_user_choice(ext, progid, sid)
            if digest:
                _write_toast(progid, ext)
                _shcn_changed()
                got = query_executable(ext)
                if got and Path(got).name.lower() == Path(exe).name.lower():
                    return {"ok": True, "message": "已设为默认打开方式", "mode": "userchoice",
                            "verified": got}
                return {"ok": True, "mode": "userchoice",
                        "message": ("已写入关联，但系统暂时还没刷新（当前仍是「%s」）；"
                                    "通常注销或重启资源管理器后生效" % (got or "未知")),
                        "verified": got}
        except OSError as e:
            return {"ok": False, "message": "写 UserChoice 失败：%s" % e, "mode": "error"}

    _shcn_changed()
    got = query_executable(ext)
    ok = bool(got) and Path(got).name.lower() == Path(exe).name.lower()
    return {"ok": ok, "mode": "classes",
            "message": "已写入 Classes 映射" if ok else "已写入 Classes 映射，但系统有其它默认关联，未生效",
            "verified": got}


def open_default_apps_settings() -> None:
    """打开 Windows「默认应用」设置页（失败时给用户手动改的入口）。"""
    try:
        os.startfile("ms-settings:defaultapps")
    except Exception:                                        # noqa: BLE001
        pass
