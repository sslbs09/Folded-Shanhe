# -*- coding: utf-8 -*-
"""生成学生端入口二维码：http://<局域网IP>:<port>/s -> student-qr.png

用法：python make_qr.py [port] [ip]
不传 ip 时按网卡名与网段挑一个最像“教室 WiFi”的地址（排除代理 TUN / 虚拟机 / Tailscale）。
没装 qrcode 时清理旧图并以退出码 2 退出，教师页退化为文字网址（不投出过期码）。
"""
import re
import socket
import subprocess
import sys
from pathlib import Path

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
FORCED_IP = sys.argv[2] if len(sys.argv) > 2 else ""
OUT = Path(__file__).with_name("student-qr.png")

SKIP_NAME = re.compile(r"vmware|virtualbox|vbox|vethernet|tailscale|meta|loopback|bluetooth|蓝牙|本地连接|以太网 4", re.I)
SKIP_IP = re.compile(r"^(169\.254\.|198\.1[89]\.|192\.168\.56\.|192\.168\.(164|194)\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.|127\.)")


def score(name: str, ip: str) -> int:
    s = 0
    if re.search(r"wi-?fi|wlan|无线", name, re.I):
        s += 3
    if re.search(r"ethernet|以太网", name):
        s += 2
    if ip.startswith("192.168."):
        s += 1
    return s


def parse_ipconfig() -> list:
    """从 ipconfig 里读“适配器名 + IPv4”，兼容中英文输出。"""
    out = []
    try:
        txt = subprocess.run(["ipconfig"], capture_output=True, text=True, encoding="gbk", errors="ignore").stdout
    except Exception:
        return out
    name = ""
    for line in txt.splitlines():
        m = re.match(r"^(\S.*?)\s*(adapter|适配器)\s", line, re.I)
        if m:
            name = m.group(1)
            continue
        m = re.search(r"(IPv4[^:：]*|IPv4 Address[^:]*)[:：]\s*([0-9.]+)", line, re.I)
        if m:
            out.append((name, m.group(2)))
    return out


def pick_ip() -> str:
    cands = [(n, ip) for n, ip in parse_ipconfig() if not SKIP_IP.match(ip) and not SKIP_NAME.search(n)]
    cands.sort(key=lambda x: score(*x), reverse=True)
    if cands:
        return cands[0][1]
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("223.5.5.5", 80))
        return s.getsockname()[0]
    except Exception:
        return "127.0.0.1"
    finally:
        s.close()


def remove_stale() -> None:
    try:
        if OUT.exists():
            OUT.unlink()
    except Exception:
        pass


def main() -> None:
    try:
        import qrcode
    except Exception:
        remove_stale()
        print("qrcode not installed; skip", file=sys.stderr)
        sys.exit(2)
    ip = FORCED_IP or pick_ip()
    url = f"http://{ip}:{PORT}/s"
    qr = qrcode.QRCode(border=2, box_size=8, error_correction=qrcode.constants.ERROR_CORRECT_M)
    qr.add_data(url)
    qr.make(fit=True)
    img = qr.make_image(fill_color="#141B1E", back_color="#F3EFE4").convert("RGB")
    img.save(OUT)
    print(f"qr -> {url}")


if __name__ == "__main__":
    main()
