import gc
import os
import sys
import time
import traceback
import psutil
import win32com.client


def is_wps_user_running():
    """检测用户当前是否已经在用 WPS（前台已有 WPS 核心进程）"""
    target_names = {"wps.exe", "kwps.exe"}
    for proc in psutil.process_iter(["name"]):
        try:
            name = proc.info["name"]
            if name and name.lower() in target_names:
                return True
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue
    return False


def get_office_pids():
    """获取核心 Office 进程 PID"""
    pids = set()
    target_names = {"wps.exe", "kwps.exe", "winword.exe", "kso.exe"}
    for proc in psutil.process_iter(["pid", "name"]):
        try:
            name = proc.info["name"]
            if name and name.lower() in target_names:
                pids.add(proc.info["pid"])
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            continue
    return pids


def kill_spawned_pids(pids_to_kill):
    """仅强杀本次脚本拉起的新增后台 PID"""
    if not pids_to_kill:
        return
    for pid in pids_to_kill:
        try:
            proc = psutil.Process(pid)
            if proc.is_running():
                proc.kill()
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            pass


def force_kill_cloud_service_safely():
    """安全强杀 wpscloudsvr.exe（严禁使用 /T，防止株连主程序）"""
    # 1. psutil 精准定点清除
    for proc in psutil.process_iter(["name"]):
        try:
            name = proc.info["name"]
            if name and name.lower() == "wpscloudsvr.exe":
                proc.kill()
        except (psutil.NoSuchProcess, psutil.AccessDenied):
            pass

    # 2. 系统命令补刀（不带 /T，只杀云服务本身，绝不牵连任何关联进程）
    os.system("taskkill /F /IM wpscloudsvr.exe >nul 2>&1")


def get_wps_app(is_already_running):
    """获取 WPS COM 实例"""
    for prog_id in ["kwps.application", "wps.application", "Word.Application"]:
        try:
            app = win32com.client.Dispatch(prog_id)
            # 如果用户没开 WPS，才设置不可见；如果用户开着，绝不修改 Visible，防止主窗口消失
            if not is_already_running:
                app.Visible = False
            app.DisplayAlerts = False
            return app
        except Exception:
            continue
    raise RuntimeError("未检测到可用的 WPS 或 Word，请确认已安装 WPS！")


def process_target(target_path):
    target_path = os.path.abspath(target_path)
    if not os.path.exists(target_path):
        print(f"【错误】路径不存在: {target_path}")
        return

    # 收集待转换的 docx
    docx_list = []
    if os.path.isfile(target_path):
        if target_path.lower().endswith(".docx") and not os.path.basename(target_path).startswith("~$"):
            docx_list.append(target_path)
        else:
            print("【提示】拖入的文件不是 .docx 格式！")
            return
    elif os.path.isdir(target_path):
        for f in os.listdir(target_path):
            if f.lower().endswith(".docx") and not f.startswith("~$"):
                docx_list.append(os.path.join(target_path, f))

    if not docx_list:
        print("【提示】未发现可转换的 .docx 文件。")
        return

    # 核心判断：脚本运行前，用户是否已经在用 WPS
    user_was_using_wps = is_wps_user_running()
    if user_was_using_wps:
        print("【状态感知】检测到您正开着 WPS，已开启【静默防干扰 & 保护文档模式】...")
    else:
        print("【状态感知】未检测到正在运行的 WPS，将启动后台独立引擎...")

    pids_before = get_office_pids()
    wps = None
    spawned_pids = set()
    wdExportFormatPDF = 17

    try:
        wps = get_wps_app(user_was_using_wps)
        
        # 记录本次额外产生的 PID（如果有）
        time.sleep(0.3)
        pids_after = get_office_pids()
        spawned_pids = pids_after - pids_before

        for docx_path in docx_list:
            pdf_path = os.path.splitext(docx_path)[0] + ".pdf"
            print(f"正在转换: {os.path.basename(docx_path)} ...")

            doc = None
            try:
                # 无论你是否开着 WPS，打开时 Visible=False，不弹窗抢你当前打字的焦点
                doc = wps.Documents.Open(docx_path, ReadOnly=True, Visible=False)
                doc.ExportAsFixedFormat(pdf_path, wdExportFormatPDF)
                print(f"  └─ 成功: {os.path.basename(pdf_path)}")
            except Exception as e:
                print(f"  └─ 转换失败: {e}")
            finally:
                # 只关闭我们脚本打开的这一个文档，绝不碰你自己的文档
                if doc:
                    doc.Close(SaveChanges=False)
                    del doc

    finally:
        # 核心保护逻辑：如果原本用户就没开 WPS，我们负责彻底关掉它
        if not user_was_using_wps:
            if wps:
                try:
                    wps.Quit()
                except Exception:
                    pass
            if spawned_pids:
                time.sleep(0.2)
                kill_spawned_pids(spawned_pids)
            print("【清理完成】已自动关闭本次转换拉起的后台主程序。")
        else:
            # 如果原本用户就开着 WPS，只释放 COM 变量，绝不 Quit，绝不杀主进程
            print("【保护生效】您原本打开的文档和 WPS 主窗口已完整保留，不受影响！")

        if wps:
            del wps
        gc.collect()

        # 无论哪种情况，安全切除云服务托盘进程
        force_kill_cloud_service_safely()
        print("【清理完成】wpscloudsvr.exe 已清除。")


if __name__ == '__main__':
    try:
        if len(sys.argv) > 1:
            process_target(sys.argv[1])
        else:
            print("【提示】请直接将【DOCX文件夹】或【单个DOCX文件】拖拽到本 .py 脚本图标上运行！")
    except Exception:
        traceback.print_exc()
    finally:
        print("\n" + "-" * 50)
        input("按【回车键 (Enter)】退出窗口...")
