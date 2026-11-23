# -*- coding: utf-8 -*-
"""
Stata RTF -> 纯文本 -> 按文件顺序合并，供 AI 阅读。
输出路径强制固定为：与本 Python 脚本同级目录下。
"""

import os
import sys
import re
import traceback

try:
    from striprtf.striprtf import rtf_to_text
except ImportError:
    print("缺少依赖：striprtf")
    print("请先运行：pip install striprtf")
    input("\n按回车键退出...")
    sys.exit(1)


def natural_sort_key(s):
    """自然排序：Table1, Table2, ..., Table10"""
    return [int(text) if text.isdigit() else text.lower()
            for text in re.split(r'(\d+)', s)]


def read_file_safely(file_path):
    """多编码回退读取 RTF 文件"""
    for enc in ['utf-8', 'gb18030', 'gbk', 'cp1252', 'latin-1']:
        try:
            with open(file_path, 'r', encoding=enc) as f:
                return f.read()
        except UnicodeDecodeError:
            continue
    with open(file_path, 'r', encoding='utf-8', errors='ignore') as f:
        return f.read()


def process_target(target_path, debug=False):
    target_path = os.path.abspath(target_path.strip('"').strip("'"))

    # 锁定输出目录为当前 py 脚本所在文件夹
    script_dir = os.path.dirname(os.path.abspath(__file__))

    # 1. 判断是单个 RTF 文件，还是文件夹
    if os.path.isfile(target_path) and target_path.lower().endswith('.rtf'):
        folder_path = os.path.dirname(target_path)
        rtf_files = [os.path.basename(target_path)]
        output_name = os.path.splitext(os.path.basename(target_path))[0]

    elif os.path.isdir(target_path):
        folder_path = target_path
        output_name = os.path.basename(folder_path.rstrip(os.sep)) or "merged"
        rtf_files = [f for f in os.listdir(folder_path) if f.lower().endswith('.rtf')]
        rtf_files.sort(key=natural_sort_key)

    else:
        print(f"【错误】路径无效，或不是 RTF / 文件夹：{target_path}")
        return

    if not rtf_files:
        print(f"【提示】未找到 .rtf 文件：{folder_path}")
        return

    # 输出路径严格置于 py 所在同级目录
    output_txt = os.path.join(script_dir, f"{output_name}_纯文本_for_AI.txt")

    merged_parts = []
    merged_parts.append(
        "> 【提示 AI】以下文本由 Stata RTF 表格直接转纯文本并按文件顺序合并。\n"
        "> 未做列对齐；空行、空格、制表符保留了原始转换结果。\n\n"
    )

    print("=" * 60)
    print(f"处理目标：{target_path}")
    print(f"输出路径：{output_txt}")
    print(f"RTF 数量：{len(rtf_files)}")
    print("=" * 60)

    for rtf_file in rtf_files:
        file_path = os.path.join(folder_path, rtf_file)
        try:
            rtf_content = read_file_safely(file_path)
            raw_text = rtf_to_text(rtf_content)

            if debug:
                print(f"\n----- DEBUG: {rtf_file} 前 2000 字符 -----")
                print(raw_text[:2000])
                print("----- DEBUG END -----\n")

            header = (
                f"\n{'=' * 60}\n"
                f"### 【表单来源: {rtf_file}】\n"
                f"{'=' * 60}\n\n"
            )
            merged_parts.append(header + raw_text + "\n")
            print(f"[+] 已转换：{rtf_file}")

        except Exception as e:
            print(f"[!] 处理失败：{rtf_file} | {e}")

    with open(output_txt, 'w', encoding='utf-8') as f:
        f.writelines(merged_parts)

    print(f"\n[OK] 合并完成 -> {output_txt}")


if __name__ == '__main__':
    raw_args = sys.argv[1:]
    debug_mode = any(a in ('--debug', '-d') for a in raw_args)
    args = [a for a in raw_args if a not in ('--debug', '-d')]

    try:
        if args:
            for p in args:
                process_target(p, debug=debug_mode)
        else:
            print("【提示】请将包含 RTF 表格的文件夹直接拖拽到本脚本运行。")
            target = input("\n或者粘贴路径: ").strip()
            if target:
                process_target(target, debug=debug_mode)
    except Exception:
        traceback.print_exc()
    finally:
        input("\n按【回车键 (Enter)】退出程序...")
