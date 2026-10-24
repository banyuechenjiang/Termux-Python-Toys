import concurrent.futures
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import urllib.parse
import winreg
from pathlib import Path

# ==========================================
# 配置文件与全局常量
# ==========================================
CONFIG_FILE = Path(__file__).parent / "ssh_config.json"


def load_or_create_config():
    """配置加载与自动模版生成"""
    default_template = {
        "SSH_BASE_DIR": str(Path.home() / ".ssh"),
        "SSH_CONFIG_NAME": "config",
        "SSH_PORT": 8022,
        "HOME_WIFI_PREFIX": "192.168.1.",
        "HOME_PHONE_IP": "192.168.1.100",
        "DYNAMIC_TARGETS": ["phone", "phone-rev", "tablet"],
        "HOST_DESCRIPTIONS": {
            "phone": "Termux 默认连接",
            "phone-rev": "Termux 逆向端口转发模式",
            "tablet": "平板 Termux 连接",
        },
        "WINSCP": {
            "ENABLED": True,
            "SITE_NAME": "Termux_SFTP",
            "WINSCP_PATH": "",
            "HOST_KEY": "",
        },
        "SCAN_WORKERS": 60,
        "SCAN_TIMEOUT": 0.15,
        "PREFER_WINDOWS_TERMINAL": True,  # 是否优先使用现代 Windows Terminal (wt.exe) 打开 SSH
    }

    if not CONFIG_FILE.exists():
        try:
            with open(CONFIG_FILE, "w", encoding="utf-8") as f:
                json.dump(default_template, f, indent=4, ensure_ascii=False)
            print(f"\n[!] 首次运行：已生成配置文件模版 -> {CONFIG_FILE.name}")
            print("[!] 请按需微调该 JSON 文件中的设置。")
            input("\n按回车键退出...")
            sys.exit(0)
        except Exception as e:
            print(f"[!] 无法写入配置文件: {e}")
            input()
            sys.exit(1)

    try:
        with open(CONFIG_FILE, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception as e:
        print(f"[!] 读取配置文件失败，请检查 JSON 格式是否有误: {e}")
        input()
        sys.exit(1)


CFG = load_or_create_config()

SSH_BASE_DIR = Path(CFG.get("SSH_BASE_DIR", Path.home() / ".ssh"))
SSH_CONFIG_FILE = SSH_BASE_DIR / CFG.get("SSH_CONFIG_NAME", "config")
SSH_PORT = int(CFG.get("SSH_PORT", 8022))
HOME_WIFI_PREFIX = CFG.get("HOME_WIFI_PREFIX", "")
HOME_PHONE_IP = CFG.get("HOME_PHONE_IP", "")
DYNAMIC_TARGETS = set(CFG.get("DYNAMIC_TARGETS", ["phone"]))
HOST_DESCRIPTIONS = CFG.get("HOST_DESCRIPTIONS", {})
WINSCP_CFG = CFG.get("WINSCP", {})
SCAN_WORKERS = int(CFG.get("SCAN_WORKERS", 60))
SCAN_TIMEOUT = float(CFG.get("SCAN_TIMEOUT", 0.15))
PREFER_WT = bool(CFG.get("PREFER_WINDOWS_TERMINAL", True))


# ==========================================
# 核心网络嗅探模块
# ==========================================
def _run_cmd_silent(cmd):
    """安全静默执行系统命令，防止黑框闪烁与阻塞"""
    startupinfo = None
    if sys.platform == "win32":
        startupinfo = subprocess.STARTUPINFO()
        startupinfo.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    try:
        res = subprocess.check_output(
            cmd, shell=True, startupinfo=startupinfo, timeout=3
        )
        return res.decode("gbk", errors="ignore")
    except Exception:
        return ""


def get_local_ip_and_gateway():
    """获取本机 WLAN IP 和默认网关，完全脱机可用"""
    out = _run_cmd_silent("ipconfig")
    if out:
        sections = re.split(r"\r?\n(?=[^\s])", out)
        fallback = None
        for sec in sections:
            has_gw = ("默认网关" in sec) or ("Default Gateway" in sec)
            is_wlan = any(k in sec.lower() for k in ["wlan", "wi-fi", "无线", "wireless"])

            if has_gw:
                ip_match = re.search(r"IPv4.*?:\s*([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)", sec)
                gw_part = re.split(r"默认网关|Default Gateway", sec)[-1]
                gw_ips = re.findall(r"\b(?:[0-9]{1,3}\.){3}[0-9]{1,3}\b", gw_part)
                gw = gw_ips[0] if gw_ips else None

                if ip_match and gw:
                    ip = ip_match.group(1)
                    if not ip.startswith("127.") and not ip.startswith("169.254."):
                        if is_wlan:
                            return ip, gw
                        fallback = (ip, gw)
        if fallback:
            return fallback

    # 离线广播反射探针
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("192.168.255.255", 9))
        ip = s.getsockname()[0]
        prefix = ".".join(ip.split(".")[:-1]) + "."
        return ip, prefix + "1"
    except Exception:
        return "127.0.0.1", None
    finally:
        s.close()


def check_ip_port(ip, port=SSH_PORT):
    """单端口快速探测"""
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.settimeout(SCAN_TIMEOUT)
        return ip if s.connect_ex((ip, port)) == 0 else None


def get_active_ips_from_arp():
    """从系统 ARP 提取近期内网活跃节点"""
    out = _run_cmd_silent("arp -a")
    return list(set(re.findall(r"(192\.168\.\d+\.\d+|172\.\d+\.\d+\.\d+|10\.\d+\.\d+\.\d+)", out)))


def _scan_concurrent(ips, port=SSH_PORT):
    """支持提前熔断的并发扫描器（一旦发现首个有效 IP 立即终止）"""
    if not ips:
        return None
    with concurrent.futures.ThreadPoolExecutor(max_workers=min(len(ips), SCAN_WORKERS)) as executor:
        futures = {executor.submit(check_ip_port, ip, port): ip for ip in ips}
        for future in concurrent.futures.as_completed(futures):
            res = future.result()
            if res:
                # 命中立即取消后续未开跑的子任务
                for f in futures:
                    f.cancel()
                return res
    return None


def discover_target_ip(local_ip, gateway_ip):
    """四阶自适应定位设备 IP"""
    prefix = ".".join(local_ip.split(".")[:-1]) + "."
    target_gw = gateway_ip if gateway_ip else (prefix + "1")

    print(f" [*] 本机局域网 IP : {local_ip}")

    # 1. 家庭 WiFi 模式检测
    if (
        HOME_WIFI_PREFIX
        and not HOME_WIFI_PREFIX.startswith("x.")
        and local_ip.startswith(HOME_WIFI_PREFIX)
        and HOME_PHONE_IP
    ):
        print(f" [*] 识别到家庭局域网，呼叫静态配置地址 {HOME_PHONE_IP} ...")
        if check_ip_port(HOME_PHONE_IP):
            print(f" [+] 命中家庭静态设备: {HOME_PHONE_IP}")
            return HOME_PHONE_IP, "家庭 WiFi (固定静态 IP)"
        print(" [!] 静态 IP 未应答，转入动态自适应嗅探...")

    # 2. 手机热点模式（网关直通）
    print(f" [*] 正在探测网关地址 ({target_gw})...")
    if target_gw != local_ip and check_ip_port(target_gw):
        print(f" [+] 命中热点网关 IP: {target_gw}")
        return target_gw, "手机热点 (网关直连)"

    # 3. 检索 ARP 表
    arp_ips = [ip for ip in get_active_ips_from_arp() if ip.startswith(prefix) and ip != local_ip]
    if arp_ips:
        print(f" [*] 正在并发检索 ARP 缓存 ({len(arp_ips)} 个活跃设备)...")
        found = _scan_concurrent(arp_ips)
        if found:
            print(f" [+] 从 ARP 缓存快速定位: {found}")
            return found, "局域网 (ARP 快速命中)"

    # 4. 全子网扫段
    print(f" [*] 正在全网段并发探测 ({prefix}0/24)...")
    subnet_ips = [prefix + str(i) for i in range(1, 255) if prefix + str(i) != local_ip]
    found = _scan_concurrent(subnet_ips)
    if found:
        print(f" [+] 全网段扫描成功定位: {found}")
        return found, "局域网 (子网并发扫描)"

    print(f" [!] 全网未见响应，强行回退网关: {target_gw}")
    return target_gw, "回退默认网关 (未应答)"


# ==========================================
# 软件交互与注册表同步模块
# ==========================================
def get_ssh_hosts():
    """严谨提取 SSH 配置文件内的 Host 别名"""
    hosts = []
    if not SSH_CONFIG_FILE.exists():
        return hosts
    try:
        with open(SSH_CONFIG_FILE, "r", encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line.startswith("#") or not line:
                    continue
                match = re.match(r"^Host\s+(.+)$", line, re.IGNORECASE)
                if match:
                    candidates = match.group(1).split()
                    hosts.extend([h for h in candidates if "*" not in h and "?" not in h])
    except Exception:
        pass
    return hosts


def find_winscp():
    """查找 WinSCP.exe 路径"""
    custom = WINSCP_CFG.get("WINSCP_PATH", "")
    if custom and Path(custom).exists():
        return custom

    found = shutil.which("WinSCP.exe") or shutil.which("winscp.exe")
    if found:
        return found

    candidates = [
        Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)")) / "WinSCP" / "WinSCP.exe",
        Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "WinSCP" / "WinSCP.exe",
        Path(os.environ.get("LOCALAPPDATA", "")) / "Programs" / "WinSCP" / "WinSCP.exe",
    ]
    for p in candidates:
        if p.exists():
            return str(p)
    return None


def update_winscp_site_host(target_site, new_ip):
    """
    更新 WinSCP 目标会话的 HostName：
    优先尝试修改便携版的 WinSCP.ini，若无则尝试注册表
    """
    winscp_exe = find_winscp()
    # 1. 尝试修改便携版 ini
    if winscp_exe:
        ini_file = Path(winscp_exe).parent / "WinSCP.ini"
        if ini_file.exists():
            try:
                content = ini_file.read_text(encoding="utf-8", errors="ignore")
                # 寻找 [Sessions\<target_site>] 小节
                pattern = rf"(\[Sessions\\{re.escape(target_site)}\][^\[]*?HostName=)[^\r\n]*"
                if re.search(pattern, content):
                    new_content = re.sub(pattern, rf"\g<1>{new_ip}", content)
                    ini_file.write_text(new_content, encoding="utf-8")
                    print(f" [+] 已更新便携版 WinSCP.ini 站点 [{target_site}] -> {new_ip}")
                    return True
            except Exception as e:
                print(f" [!] 便携版 WinSCP.ini 写入跳过: {e}")

    # 2. 回退修改注册表
    reg_path = r"Software\Martin Prikryl\WinSCP 2\Sessions"
    try:
        with winreg.OpenKey(
            winreg.HKEY_CURRENT_USER, reg_path, 0, winreg.KEY_READ | winreg.KEY_WRITE
        ) as root_key:
            idx = 0
            while True:
                try:
                    subkey = winreg.EnumKey(root_key, idx)
                    if urllib.parse.unquote(subkey) == target_site or subkey == target_site:
                        with winreg.OpenKey(
                            root_key, subkey, 0, winreg.KEY_SET_VALUE
                        ) as site_key:
                            winreg.SetValueEx(site_key, "HostName", 0, winreg.REG_SZ, new_ip)
                            print(f" [+] 已将注册表 WinSCP 站点 [{target_site}] 地址同步为: {new_ip}")
                            return True
                    idx += 1
                except OSError:
                    break
    except Exception as e:
        print(f" [!] WinSCP 注册表同步跳过: {e}")
    return False


def launch_ssh(host_alias, target_ip=None):
    """启动独立 SSH 会话，优先拉起 Windows Terminal"""
    ssh_path = shutil.which("ssh")
    if not ssh_path:
        print("[!] 未找到 ssh.exe，请确保系统已安装 OpenSSH。")
        return False

    os.environ["HOME"] = str(SSH_BASE_DIR)
    os.environ["USERPROFILE"] = str(SSH_BASE_DIR)

    ssh_args = [ssh_path, "-F", str(SSH_CONFIG_FILE)]
    if target_ip:
        ssh_args.extend([
            "-p", str(SSH_PORT),
            "-o", f"HostName={target_ip}",
            "-o", "StrictHostKeyChecking=no",
            "-o", "UserKnownHostsFile=NUL",
            "-o", "LogLevel=ERROR",
        ])
    ssh_args.append(host_alias)

    wt_path = shutil.which("wt.exe") if PREFER_WT else None

    try:
        if wt_path:
            # 使用 Windows Terminal 启动独立会话
            subprocess.Popen([wt_path, "--title", f"Termux: {host_alias}"] + ssh_args)
        else:
            # 回退到经典单独控制台
            subprocess.Popen(ssh_args, creationflags=subprocess.CREATE_NEW_CONSOLE)
        return True
    except Exception as e:
        print(f"[!] 启动 SSH 会话失败: {e}")
        return False


def launch_winscp(target_ip):
    """启动 WinSCP 客户端"""
    winscp_path = find_winscp()
    if not winscp_path:
        print("[!] 错误: 未能在系统中找到 WinSCP.exe。")
        return False

    target_site = WINSCP_CFG.get("SITE_NAME", "")
    host_key = WINSCP_CFG.get("HOST_KEY", "")

    if target_site:
        update_winscp_site_host(target_site, target_ip)
        winscp_args = [winscp_path, target_site]
    else:
        winscp_args = [winscp_path, f"sftp://{target_ip}:{SSH_PORT}/"]

    if host_key:
        winscp_args.append(f"/hostkey={host_key}")

    try:
        subprocess.Popen(winscp_args)
        return True
    except Exception as e:
        print(f"[!] 启动 WinSCP 失败: {e}")
        return False


# ==========================================
# 主流程
# ==========================================
def main():
    os.system("chcp 65001 >nul")
    if sys.platform == "win32":
        os.system("title Termux 智能调度中枢 (SSH / WinSCP)")

    all_hosts = get_ssh_hosts()
    winscp_enabled = WINSCP_CFG.get("ENABLED", False)

    menu_items = []
    for h in all_hosts:
        desc = HOST_DESCRIPTIONS.get(h, "动态设备" if h in DYNAMIC_TARGETS else "静态远程主机")
        menu_items.append(("SSH", h, desc))

    if winscp_enabled:
        site_name = WINSCP_CFG.get("SITE_NAME", "默认站点")
        menu_items.append(("WINSCP", site_name, f"启动 WinSCP 管理 ({site_name})"))
        if all_hosts:
            menu_items.append(("BOTH", all_hosts[0], f"一键联动: SSH [{all_hosts[0]}] + WinSCP"))

    if not menu_items:
        print(f"[!] 错误: 未在 {SSH_CONFIG_FILE} 发现 Host，且未开启 WinSCP。")
        input("\n回车退出...")
        return

    print("\n" + " Termux 快速直连中枢 ".center(50, "="))
    for i, (m_type, key, desc) in enumerate(menu_items, 1):
        tag = "[SSH]" if m_type == "SSH" else ("[SCP]" if m_type == "WINSCP" else "[ALL]")
        mark = " (默认)" if i == 1 else ""
        print(f"  [{i}] {tag} {key:<14} -> {desc}{mark}")
    print("=" * 54)

    raw = input(f" 请选择操作 (1-{len(menu_items)}, 默认 [1]): ").strip()
    try:
        idx = int(raw) if raw else 1
        if not (1 <= idx <= len(menu_items)):
            idx = 1
    except ValueError:
        idx = 1

    action_type, target_key, action_desc = menu_items[idx - 1]
    print(f"\n[*] 选中操作: {target_key} - {action_desc}")

    need_discovery = (
        action_type in ("WINSCP", "BOTH")
        or (action_type == "SSH" and target_key in DYNAMIC_TARGETS)
    )

    target_ip = None
    mode_str = "普通静态主机 (直连)"

    if need_discovery:
        local_ip, gateway_ip = get_local_ip_and_gateway()
        if local_ip == "127.0.0.1":
            print("[!] 未检测到局域网连接，请检查电脑网卡状态！")
            input("\n回车退出...")
            return
        print("-" * 54)
        target_ip, mode_str = discover_target_ip(local_ip, gateway_ip)

    print("\n" + " 会话详情 ".center(48, "-"))
    print(f"  [ 连接模式 ]  {mode_str}")
    print(f"  [ 目标标识 ]  {target_key}")
    if target_ip:
        print(f"  [ 实时地址 ]  {target_ip}:{SSH_PORT}")
    print("-" * 54)

    if action_type == "SSH":
        launch_ssh(target_key, target_ip)
    elif action_type == "WINSCP":
        launch_winscp(target_ip)
    elif action_type == "BOTH":
        launch_ssh(target_key, target_ip)
        launch_winscp(target_ip)

    sys.exit(0)


if __name__ == "__main__":
    main()
