import os
import sys
import zipfile
import datetime


def get_current_time_tuple():
    now = datetime.datetime.now()
    return (now.year, now.month, now.day, now.hour, now.minute, now.second)


def _write_cleaned_entry(zf: zipfile.ZipFile, arcname: str, current_time: tuple, data: bytes = b"", is_dir: bool = False):

    arcname = arcname.replace("\\", "/")
    if is_dir and not arcname.endswith("/"):
        arcname += "/"

    zinfo = zipfile.ZipInfo(filename=arcname)
    
    zinfo.date_time = current_time
    zinfo.compress_type = zipfile.ZIP_STORED if is_dir else zipfile.ZIP_DEFLATED

    zinfo.extra = b""

    # 规范系统属性标志
    if is_dir:
        zinfo.external_attr = 0o40775 << 16 | 0x10  # 目录标志
    else:
        zinfo.external_attr = 0o644 << 16  # 普通文件标志

    zf.writestr(zinfo, data)


def clean_compress(source_path):
    """
    动态清洗并压缩目标目录或文件（保留外层文件夹）
    """
    source_path = os.path.abspath(source_path.strip('\'"'))

    if not os.path.exists(source_path):
        print(f"❌ 路径不存在: {source_path}")
        return

    parent_dir = os.path.dirname(source_path)
    base_name = os.path.basename(source_path)

    # 自动生成对应的 zip 压缩包路径
    if os.path.isdir(source_path):
        output_zip = os.path.join(parent_dir, f"{base_name}.zip")
    else:
        name_without_ext = os.path.splitext(base_name)[0]
        output_zip = os.path.join(parent_dir, f"{name_without_ext}.zip")

    # 防止目标 zip 命名冲突自身
    if os.path.abspath(output_zip) == source_path:
        output_zip = os.path.join(parent_dir, f"{base_name}_clean.zip")

    # 获取执行此操作这一瞬间的时间
    pack_time = get_current_time_tuple()
    time_str = f"{pack_time[0]}-{pack_time[1]:02d}-{pack_time[2]:02d} {pack_time[3]:02d}:{pack_time[4]:02d}:{pack_time[5]:02d}"

    print(f"\n📂 目标路径: {source_path}")
    print(f"🕒 统一写入即时全新时间: {time_str}")
    print(f"📦 正在打包: {output_zip}")

    count = 0
    with zipfile.ZipFile(output_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        if os.path.isdir(source_path):
            # 1. 写入主文件夹节点
            _write_cleaned_entry(zf, arcname=base_name, current_time=pack_time, is_dir=True)

            # 2. 递归遍历目录并写入
            for root, dirs, files in os.walk(source_path):
                # 写入子目录节点（空目录也能保留）
                for d in dirs:
                    dir_path = os.path.join(root, d)
                    rel_dir = os.path.relpath(dir_path, parent_dir)
                    _write_cleaned_entry(zf, arcname=rel_dir, current_time=pack_time, is_dir=True)

                # 写入文件内容
                for f in files:
                    file_path = os.path.join(root, f)
                    rel_file = os.path.relpath(file_path, parent_dir)
                    with open(file_path, "rb") as fp:
                        _write_cleaned_entry(
                            zf,
                            arcname=rel_file,
                            current_time=pack_time,
                            data=fp.read(),
                            is_dir=False
                        )
                    count += 1
        else:
            # 针对单文件拖入
            with open(source_path, "rb") as fp:
                _write_cleaned_entry(
                    zf,
                    arcname=base_name,
                    current_time=pack_time,
                    data=fp.read(),
                    is_dir=False
                )
            count += 1

    print(f"✅ 处理完成！共归档 {count} 个文件。")
    print(f"📁 输出文件: {output_zip}")


def main():
    # 1. 拖拽文件到 .py 图标上直接运行
    if len(sys.argv) > 1:
        for target in sys.argv[1:]:
            clean_compress(target)
    else:
        # 2. 双击运行交互
        print("=" * 60)
        user_input = input("\n请把【文件夹】拖入此处并按回车: ").strip()
        if user_input:
            clean_compress(user_input)

    input("\n处理完成，按回车键退出...")


if __name__ == "__main__":
    main()
