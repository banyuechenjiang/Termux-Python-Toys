import os
import re
import shutil
import sys
import tempfile
from datetime import datetime
from pathlib import Path

# 1. 保守且安全的文件后缀；若确需处理代码/网页，脚本内部也会检查编码声明
TEXT_EXTS = {".txt", ".md", ".log", ".csv", ".ini", ".json", ".xml", ".html", ".htm", ".py", ".sh"}
MAX_SIZE = 50 * 1024 * 1024  # 50MB

# 匹配常见的文件头编码声明，防止改完编码后与内部声明冲突
CODING_HEADER_RE = re.compile(
    rb"(?:coding[:=]\s*|charset\s*=\s*[\"']?|encoding\s*=\s*[\"'])([a-zA-Z0-9_-]+)",
    re.IGNORECASE,
)


def is_probably_damaged_utf8(raw: bytes) -> bool:
    """检测是不是只坏了极少数字节的 UTF-8 文件，避免误当成 GBK 双重乱码。"""
    non_ascii = re.sub(rb"[\x00-\x7f]+", b"", raw)
    # 样本太小时统计无意义
    if len(non_ascii) < 50:
        return False
    decoded = non_ascii.decode("utf-8", errors="replace")
    if not decoded:
        return False
    bad_count = decoded.count("\ufffd")
    # 如果非 ASCII 字符中，无法按 UTF-8 解析的比例低于 5%，高度疑似受损 UTF-8
    return (bad_count / len(decoded)) < 0.05


def is_likely_gb_text(text: str) -> tuple[bool, float]:
    """
    通过 GB2312 常用汉字覆盖率，过滤 Big5 / 日韩编码 / 乱码。
    正常简体中文 GBK/GB18030 小说覆盖率通常 > 95%；Big5 误解后通常 < 65%。
    """
    non_ascii = re.sub(r"[\x00-\x7f]+", "", text)
    if len(non_ascii) < 50:
        return True, 1.0
    gb2312_part = non_ascii.encode("gb2312", errors="ignore").decode("gb2312")
    ratio = len(gb2312_part) / len(non_ascii)
    return ratio >= 0.85, ratio


def has_non_utf8_declaration(path: Path, raw: bytes) -> str | None:
    """检查网页/脚本头部是否硬编码声明了 GBK/GB2312 等编码。"""
    if path.suffix.lower() not in {".py", ".html", ".htm", ".xml"}:
        return None
    head = raw[:1024]
    match = CODING_HEADER_RE.search(head)
    if match:
        declared = match.group(1).decode("ascii", errors="ignore").lower()
        if declared not in {"utf-8", "utf8", "ascii"}:
            return declared
    return None


def make_safe_backup(path: Path) -> Path:
    """生成不覆盖既有备份的备份文件。"""
    backup = path.with_name(path.name + ".gbk.bak")
    if backup.exists():
        ts = datetime.now().strftime("%Y%m%d_%H%M%S")
        backup = path.with_name(f"{path.name}.{ts}.gbk.bak")
    shutil.copy2(path, backup)
    return backup


def atomic_write_utf8(path: Path, text: str):
    """先写入同目录临时文件，再原子替换原文件，防止断电/中断导致文件变 0KB。"""
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=path.parent)
    tmp_path = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        shutil.copymode(path, tmp_path)
        os.replace(tmp_path, path)
    except Exception:
        if tmp_path.exists():
            tmp_path.unlink(missing_ok=True)
        raise


def convert_file(path: Path):
    # 跳过自己生成的备份文件，防止重复处理
    if path.name.endswith(".gbk.bak"):
        return
    if path.suffix.lower() not in TEXT_EXTS:
        return

    try:
        size = path.stat().st_size
        if size == 0:
            print(f"[跳过] 空文件: {path.name}")
            return
        if size > MAX_SIZE:
            print(f"[跳过] 文件过大(>50MB): {path.name}")
            return
        raw = path.read_bytes()
    except Exception as e:
        print(f"[失败] 读取错误 {path.name}: {e}")
        return

    # 1. BOM 检查（UTF-8 / UTF-16 / UTF-32）
    if raw.startswith(b"\xef\xbb\xbf"):
        print(f"[跳过] 已带 UTF-8 BOM: {path.name}")
        return
    if raw.startswith((b"\xff\xfe\x00\x00", b"\x00\x00\xfe\xff")):
        print(f"[跳过] 检测到 UTF-32 编码: {path.name}")
        return
    if raw.startswith((b"\xff\xfe", b"\xfe\xff")):
        print(f"[跳过] 检测到 UTF-16 编码: {path.name}")
        return

    # 2. 空字节检查（拦截二进制文件或无 BOM 的 UTF-16）
    if b"\x00" in raw:
        print(f"[跳过] 含有空字节(疑似二进制或无 BOM UTF-16): {path.name}")
        return

    # 3. 合法 UTF-8 检查
    try:
        raw.decode("utf-8")
        print(f"[跳过] 已是合法 UTF-8: {path.name}")
        return
    except UnicodeDecodeError:
        pass

    # 4. 拦截轻微受损的 UTF-8 文件
    if is_probably_damaged_utf8(raw):
        print(f"[安全拦截] 疑似轻微受损的 UTF-8 文件，已阻止按 GBK 误转: {path.name}")
        return

    # 5. 检查脚本/网页编码声明
    declared = has_non_utf8_declaration(path, raw)
    if declared:
        print(f"[安全拦截] 文件内声明了 '{declared}' 编码，为防报错已跳过: {path.name}")
        return

    # 6. 尝试 GB18030 解码
    try:
        text = raw.decode("gb18030")
    except UnicodeDecodeError:
        print(f"[跳过] 非 GB18030 编码，无法安全识别: {path.name}")
        return

    # 7. Big5 / 繁体 / 日韩编码安全拦截
    is_gb, ratio = is_likely_gb_text(text)
    if not is_gb:
        print(
            f"[安全拦截] {path.name} 常用简体字符占比仅 {ratio:.1%}，"
            f"疑似 Big5/繁体GBK/其他编码，为防乱码已跳过"
        )
        return

    # 8. 先确保备份成功，再原子写入
    try:
        backup = make_safe_backup(path)
    except Exception as e:
        print(f"[失败] 无法创建备份，已取消修改 {path.name}: {e}")
        return

    try:
        atomic_write_utf8(path, text)
        print(f"[完成] {path.name}  GB18030 -> UTF-8（备份: {backup.name}）")
    except Exception as e:
        print(f"[失败] 写入失败，原文件未受损 {path.name}: {e}")


def main():
    args = sys.argv[1:]
    if not args:
        print("用法：把文本文件/文件夹拖到本脚本图标上，或命令行传入路径。")
        input("按回车退出...")
        return

    files = []
    for a in args:
        p = Path(a)
        if p.is_dir():
            files.extend([f for f in p.rglob("*") if f.is_file()])
        elif p.is_file():
            files.append(p)
        else:
            print(f"[跳过] 路径不存在: {a}")

    if not files:
        print("没有可处理的文件。")
        input("按回车退出...")
        return

    for f in files:
        convert_file(f)

    print("\n全部处理完毕。")
    input("按回车退出...")


if __name__ == "__main__":
    main()
