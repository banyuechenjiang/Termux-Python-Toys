from pathlib import Path

BAT_CONTENT = r"""@echo off
chcp 936 >nul
setlocal EnableDelayedExpansion

set "LOG_FILE=%TEMP%\clash_verge_perm_diag.log"
set "BACKUP_DIR=%USERPROFILE%\Desktop\ClashVerge_ACL_Backup"
set "INST_DIR="

if exist "C:\Program Files\Clash Verge\clash-verge.exe" set "INST_DIR=C:\Program Files\Clash Verge"
if exist "C:\Program Files\Clash Verge Rev\clash-verge.exe" set "INST_DIR=C:\Program Files\Clash Verge Rev"

echo ======================================================== > "%LOG_FILE%"
echo Clash Verge 权限与 Sidecar 回退检测日志 >> "%LOG_FILE%"
echo 时间: %DATE% %TIME% >> "%LOG_FILE%"
echo 当前用户: %USERDOMAIN%\%USERNAME% >> "%LOG_FILE%"
echo ======================================================== >> "%LOG_FILE%"

echo [1/5] 检查管理员权限...
net session >nul 2>&1
if errorlevel 1 (
    echo [错误] 当前不是管理员会话！
    echo 请右键点击本 .bat 文件，选择“以管理员身份运行”。
    echo [ERROR] Not running as Administrator. >> "%LOG_FILE%"
    pause
    exit /b 1
)
echo [OK] 已具备管理员权限。
echo [OK] Administrator privileges confirmed. >> "%LOG_FILE%"

echo.
echo [2/5] 检测安装目录与服务状态...
if defined INST_DIR (
    echo [OK] 检测到目录: "%INST_DIR%"
    echo [OK] Install dir: "%INST_DIR%" >> "%LOG_FILE%"
) else (
    echo [提示] 未在默认 Program Files 找到主程序。
    set /p "INST_DIR=请输入安装目录（可直接回车跳过）: "
)

echo --- 服务查询 --- >> "%LOG_FILE%"
sc query type= service state= all | findstr /i "verge" >> "%LOG_FILE%"
sc query type= service state= all | findstr /i "verge"

echo.
echo [3/5] 导出关键目录 ACL 权限...
for %%D in (
    "%INST_DIR%"
    "%LOCALAPPDATA%\clash-verge"
    "%LOCALAPPDATA%\clash-verge-rev"
    "%APPDATA%\clash-verge"
    "%APPDATA%\clash-verge-rev"
    "C:\ProgramData\clash-verge-service"
) do (
    if not "%%~D"=="" (
        if exist "%%~D" (
            echo [检查] %%~D
            echo --- ACL: %%~D --- >> "%LOG_FILE%"
            icacls "%%~D" >> "%LOG_FILE%" 2>&1
        )
    )
)

echo.
echo 请选择操作:
echo   [1] 仅查看检测日志
echo   [2] 备份 ACL + 结束残留进程 + 清理旧服务 + 重装服务
echo   [3] 备份 ACL + 修复目录权限 + 清理旧服务 + 重装服务
echo   [4] 清理 ACL 备份目录（需输入 yes 确认）
set /p "CHOICE=输入 1 / 2 / 3 / 4 后回车: "

if "%CHOICE%"=="2" goto DO_REINSTALL
if "%CHOICE%"=="3" goto DO_FIX_ALL
if "%CHOICE%"=="4" goto DO_CLEAN_BACKUP
goto DO_LOG_ONLY

:DO_REINSTALL
call :STOP_AND_CLEAN
goto DO_INSTALL_SVC

:DO_FIX_ALL
call :STOP_AND_CLEAN
echo.
echo [4/5] 重置并授予目录权限...
for %%D in (
    "%INST_DIR%"
    "%LOCALAPPDATA%\clash-verge"
    "%LOCALAPPDATA%\clash-verge-rev"
    "%APPDATA%\clash-verge"
    "%APPDATA%\clash-verge-rev"
) do (
    if not "%%~D"=="" (
        if exist "%%~D" (
            icacls "%%~D" /reset /t >nul 2>&1
            icacls "%%~D" /grant "NT AUTHORITY\SYSTEM:(OI)(CI)F" /t >nul 2>&1
            icacls "%%~D" /grant "BUILTIN\Administrators:(OI)(CI)F" /t >nul 2>&1
            icacls "%%~D" /grant "%USERDOMAIN%\%USERNAME%:(OI)(CI)M" /t >nul 2>&1
            echo [OK] 已更新权限: %%~D
        )
    )
)
goto DO_INSTALL_SVC

:DO_INSTALL_SVC
echo.
echo [5/5] 查找并运行服务安装程序...
set "SVC_INST="
if defined INST_DIR (
    if exist "%INST_DIR%\resources\clash-verge-service-install.exe" set "SVC_INST=%INST_DIR%\resources\clash-verge-service-install.exe"
    if exist "%INST_DIR%\clash-verge-service-install.exe" set "SVC_INST=%INST_DIR%\clash-verge-service-install.exe"
)
if defined SVC_INST (
    echo [执行] "%SVC_INST%"
    "%SVC_INST%"
    echo 服务安装程序退出码: %errorlevel%
) else (
    echo [提示] 未找到自动服务安装器，请在软件设置中手动安装/修复服务。
)
echo.
echo --- 最终服务状态 ---
sc query type= service state= all | findstr /i "verge"
goto DO_LOG_ONLY

:DO_CLEAN_BACKUP
echo.
echo [清理备份] 目标目录: "%BACKUP_DIR%"
if not exist "%BACKUP_DIR%" (
    echo [提示] 未发现备份目录，无需清理。
    goto DO_LOG_ONLY
)
set "CONFIRM_DEL="
set /p "CONFIRM_DEL=确认永久删除上述 ACL 备份目录吗？请输入 yes 确认: "
if /i not "%CONFIRM_DEL%"=="yes" (
    echo [已取消] 未输入 yes，已保留备份目录。
    goto DO_LOG_ONLY
)
rmdir /s /q "%BACKUP_DIR%" >nul 2>&1
if exist "%BACKUP_DIR%" (
    echo [失败] 备份目录仍存在，可能被占用或权限受限: "%BACKUP_DIR%"
) else (
    echo [OK] 已删除 ACL 备份目录。
)
goto DO_LOG_ONLY

:DO_LOG_ONLY
echo.
echo 日志文件: "%LOG_FILE%"
if exist "%BACKUP_DIR%" echo 备份目录: "%BACKUP_DIR%"
start "" notepad "%LOG_FILE%"
pause
exit /b 0

:STOP_AND_CLEAN
echo.
echo [清理] 备份 ACL 并结束残留进程/旧服务...
if not exist "%BACKUP_DIR%" mkdir "%BACKUP_DIR%" >nul 2>&1
if defined INST_DIR (
    if exist "%INST_DIR%" icacls "%INST_DIR%" /save "%BACKUP_DIR%\inst_acl.txt" /t >nul 2>&1
)
if exist "%LOCALAPPDATA%\clash-verge-rev" (
    icacls "%LOCALAPPDATA%\clash-verge-rev" /save "%BACKUP_DIR%\local_rev_acl.txt" /t >nul 2>&1
)
taskkill /f /im "clash-verge.exe" >nul 2>&1
taskkill /f /im "verge-mihomo.exe" >nul 2>&1
taskkill /f /im "clash-verge-service.exe" >nul 2>&1

for %%S in (clash-verge-service clash_verge_service) do (
    sc query "%%S" >nul 2>&1
    if not errorlevel 1 (
        sc stop "%%S" >nul 2>&1
        timeout /t 2 /nobreak >nul
        sc delete "%%S" >nul 2>&1
        echo [清理] 已删除服务 %%S
    )
)
exit /b 0
"""


def main() -> None:
    out_path = Path(__file__).resolve().parent / "check_fix_clash_verge.bat"
    out_path.write_text(BAT_CONTENT.lstrip("\r\n"), encoding="gbk", newline="\r\n")
    print(f"已生成 BAT 文件: {out_path}")
    print("下一步：右键点击该 .bat 文件，选择“以管理员身份运行”。")


if __name__ == "__main__":
    main()
