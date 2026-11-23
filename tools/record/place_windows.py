#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""课堂演示录制前：最小化其他窗口，把 Godot 与教师浏览器并排置顶。

仅用于本机录制，不修改任何应用设置。使用 Win32 API（ctypes），无第三方依赖。
用法：python -I tools/record/place_windows.py [--left-w 760] [--right-x 760] [--right-w 776] [--height 900]
"""
import argparse
import ctypes
import subprocess
import time
from ctypes import wintypes

user32 = ctypes.windll.user32
try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    user32.SetProcessDPIAware()
SW_RESTORE = 9
SWP_SHOWWINDOW = 0x0040
HWND_TOP = 0


def window_title(hwnd):
    n = user32.GetWindowTextLengthW(hwnd)
    if n <= 0:
        return ""
    buf = ctypes.create_unicode_buffer(n + 1)
    user32.GetWindowTextW(hwnd, buf, n + 1)
    return buf.value


def find_windows():
    found = {"godot": None, "browser": None}
    titles = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def cb(hwnd, _lparam):
        if not user32.IsWindowVisible(hwnd):
            return True
        t = window_title(hwnd)
        if not t:
            return True
        titles.append(t)
        if "折叠的山河" in t and "教师" not in t and found["godot"] is None:
            found["godot"] = hwnd
        elif "教师战役地图" in t and found["browser"] is None:
            found["browser"] = hwnd
        return True

    user32.EnumWindows(cb, 0)
    return found, titles


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--left-w", type=int, default=1536)
    ap.add_argument("--right-x", type=int, default=1536)
    ap.add_argument("--right-w", type=int, default=1536)
    ap.add_argument("--height", type=int, default=1800)
    ap.add_argument("--left-h", type=int, default=None)
    args = ap.parse_args()

    subprocess.run([
        "powershell", "-NoProfile", "-Command",
        "(New-Object -ComObject Shell.Application).MinimizeAll(); Start-Sleep -Milliseconds 500",
    ], check=False)
    time.sleep(0.9)

    found, titles = find_windows()
    if found["godot"]:
        h = found["godot"]
        user32.ShowWindow(h, SW_RESTORE)
        user32.SetWindowPos(h, HWND_TOP, 0, 0, args.left_w, args.left_h or args.height, SWP_SHOWWINDOW)
        print("Godot: %dx%d at 0,0" % (args.left_w, args.left_h or args.height))
    else:
        print("Godot window not found; titles:")
        for t in titles[:12]:
            print("  ", t)
    if found["browser"]:
        h = found["browser"]
        user32.ShowWindow(h, SW_RESTORE)
        user32.SetWindowPos(h, HWND_TOP, args.right_x, 0, args.right_w, args.height, SWP_SHOWWINDOW)
        print("Browser: %dx%d at %d,0" % (args.right_w, args.height, args.right_x))
    else:
        print("Browser window not found")
    if found["godot"]:
        user32.SetForegroundWindow(found["godot"])


if __name__ == "__main__":
    main()