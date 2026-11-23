cat << 'EOF' > termux_doctor.sh
#!/data/data/com.termux/files/usr/bin/bash

# 终端彩色输出定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${BLUE}======================================================${NC}"
echo -e "${CYAN}      Termux 深度环境诊断报告 (专为当前 .zshrc 定制)      ${NC}"
echo -e "${BLUE}======================================================${NC}\n"

# ----------------------------------------------------------
# 1. 解释器与运行库多版本残留排查 (Python / Node / Go)
# ----------------------------------------------------------
echo -e "${PURPLE}[1/6] 检查多版本解释器/运行库残留${NC}"
CURRENT_PY_VER=$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")' 2>/dev/null)
echo -e "  当前活动 Python: ${GREEN}${CURRENT_PY_VER:-未安装}${NC}"

PY_DIRS=($PREFIX/lib/python*)
FOUND_OLD_PY=0
for pydir in "${PY_DIRS[@]}"; do
    if [ -d "$pydir" ]; then
        base=$(basename "$pydir")
        if [ "$base" != "python$CURRENT_PY_VER" ]; then
            sz=$(du -sh "$pydir" 2>/dev/null | awk '{print $1}')
            echo -e "  ${RED}[!] 发现废弃旧版本 Python: ${base} (占用: $sz)${NC} -> 可清理: $pydir"
            FOUND_OLD_PY=1
        fi
    fi
done
[ $FOUND_OLD_PY -eq 0 ] && echo -e "  ${GREEN}✓ 无多余 Python 运行时残留${NC}"

# Node.js 全局库排查
if [ -d "$PREFIX/lib/node_modules" ]; then
    node_mod_sz=$(du -sh "$PREFIX/lib/node_modules" 2>/dev/null | awk '{print $1}')
    echo -e "  系统级全局 node_modules 占用: ${YELLOW}${node_mod_sz}${NC}"
fi
echo ""

# ----------------------------------------------------------
# 2. XDG 迁移后遗留的“家目录旧孤儿”排查
# ----------------------------------------------------------
echo -e "${PURPLE}[2/6] 检查 XDG 收敛前遗留在 HOME 的旧文件${NC}"
echo -e "  (你已在 .zshrc 配置了 XDG，检查原默认路径是否仍存有未删除的旧垃圾)"

LEGACY_CHECK=(
    "$HOME/.npm:旧 NPM 缓存"
    "$HOME/go:旧 GOPATH 目录"
    "$HOME/.pm2:旧 PM2 运行目录"
    "$HOME/.python_history:旧 Python 历史"
    "$HOME/.zsh_history:旧 Zsh 历史"
    "$HOME/.lesshst:旧 Less 历史"
    "$HOME/.warprc:旧 wd 配置文件"
)

FOUND_LEGACY=0
for item in "${LEGACY_CHECK[@]}"; do
    path="${item%%:*}"
    desc="${item##*:}"
    if [ -e "$path" ]; then
        sz=$(du -sh "$path" 2>/dev/null | awk '{print $1}')
        echo -e "  ${YELLOW}[?] 发现孤儿遗留: ${path} (${desc}, 占用: $sz)${NC}"
        FOUND_LEGACY=1
    fi
done
[ $FOUND_LEGACY -eq 0 ] && echo -e "  ${GREEN}✓ 家目录极度干净，无迁移前残留的孤儿配置文件${NC}"
echo ""

# ----------------------------------------------------------
# 3. APT / Dpkg 系统残留与失效软链接排查
# ----------------------------------------------------------
echo -e "${PURPLE}[3/6] 检查 APT/Dpkg 包状态与失效链接${NC}"
# 查找 rc 状态包
RC_PKGS=$(dpkg -l 2>/dev/null | grep '^rc' | awk '{print $2}')
if [ -n "$RC_PKGS" ]; then
    echo -e "  ${RED}[!] 存在残留配置的软件包 (已卸载但配置未 purge):${NC}"
    echo "      $RC_PKGS"
else
    echo -e "  ${GREEN}✓ 无残留配置包 (无 rc 状态)${NC}"
fi

# 检查不再需要的孤儿包
ORPHANS=$(apt-get autoremove -s 2>/dev/null | grep -E '^Remv')
if [ -n "$ORPHANS" ]; then
    echo -e "  ${YELLOW}[!] 存在系统不再需要的底层孤儿依赖:${NC}"
    echo "$ORPHANS" | awk '{print "      - "$2}'
else
    echo -e "  ${GREEN}✓ 无孤儿依赖包${NC}"
fi

# 检查 bin 下因为升级断掉的死链 (Broken Symlinks)
BROKEN_LINKS=$(find $PREFIX/bin -xtype l 2>/dev/null)
if [ -n "$BROKEN_LINKS" ]; then
    echo -e "  ${RED}[!] 发现 $PREFIX/bin 中失效的死软链接 (目标已不存在):${NC}"
    for blk in $BROKEN_LINKS; do
        echo -e "      $blk -> $(readlink "$blk")"
    done
else
    echo -e "  ${GREEN}✓ \$PREFIX/bin 软链接健康${NC}"
fi
echo ""

# ----------------------------------------------------------
# 4. 专属项目 (TAV-X / SillyTavern) 膨胀检测
# ----------------------------------------------------------
echo -e "${PURPLE}[4/6] 检查 SillyTavern (TAV-X) 状态${NC}"
if [ -d "$HOME/TAV-X" ]; then
    tav_sz=$(du -sh "$HOME/TAV-X" 2>/dev/null | awk '{print $1}')
    echo -e "  TAV-X 总占用: ${YELLOW}$tav_sz${NC}"
    
    # 检查 .git 是否膨胀
    if [ -d "$HOME/TAV-X/.git" ]; then
        git_sz=$(du -sh "$HOME/TAV-X/.git" 2>/dev/null | awk '{print $1}')
        echo -e "  └─ Git 历史版本库占用: $git_sz (长期更新可用 git gc 瘦身)"
    fi
    # 检查依赖 node_modules
    if [ -d "$HOME/TAV-X/node_modules" ]; then
        nm_sz=$(du -sh "$HOME/TAV-X/node_modules" 2>/dev/null | awk '{print $1}')
        echo -e "  └─ node_modules 依赖占用: $nm_sz"
    fi
else
    echo -e "  ${CYAN}- 未在 $HOME/TAV-X 找到项目目录，跳过${NC}"
fi
echo ""

# ----------------------------------------------------------
# 5. 包管理器缓存与常驻日志检查
# ----------------------------------------------------------
echo -e "${PURPLE}[5/6] 检查各类工具缓存与系统日志${NC}"
# APT 归档缓存
deb_sz=$(du -sh $PREFIX/var/cache/apt/archives 2>/dev/null | awk '{print $1}')
echo -e "  APT deb 缓存: ${YELLOW}${deb_sz:-0B}${NC} ($PREFIX/var/cache/apt/archives)"

# Pip 缓存（检测 XDG 规范路径与旧路径）
pip_cache_sz=$(du -sh "${XDG_CACHE_HOME:-$HOME/.cache}/pip" 2>/dev/null | awk '{print $1}')
[ -z "$pip_cache_sz" ] && pip_cache_sz=$(du -sh "$HOME/.cache/pip" 2>/dev/null | awk '{print $1}')
echo -e "  Pip 下载缓存: ${YELLOW}${pip_cache_sz:-0B}${NC}"

# NPM 缓存
npm_cache_sz=$(du -sh "${XDG_CACHE_HOME:-$HOME/.cache}/npm" 2>/dev/null | awk '{print $1}')
echo -e "  NPM 缓存池: ${YELLOW}${npm_cache_sz:-0B}${NC}"

# Go 模块构建缓存
go_mod_sz=$(du -sh "${XDG_DATA_HOME:-$HOME/.local/share}/go/pkg/mod" 2>/dev/null | awk '{print $1}')
echo -e "  Go 依赖包 (mod): ${YELLOW}${go_mod_sz:-0B}${NC}"

# Termux Services 日志 (针对配置中的 sshd 等)
if [ -d "$PREFIX/var/log/sv" ]; then
    log_sz=$(du -sh $PREFIX/var/log/sv 2>/dev/null | awk '{print $1}')
    echo -e "  termux-services 服务日志总占用: ${YELLOW}${log_sz:-0B}${NC}"
fi

# 临时目录
tmp_sz=$(du -sh $TMPDIR 2>/dev/null | awk '{print $1}')
echo -e "  系统临时目录 (\$TMPDIR): ${YELLOW}${tmp_sz:-0B}${NC}"
echo ""

# ----------------------------------------------------------
# 6. $PREFIX/lib 与 $PREFIX/share 空间占用 TOP 5 排行
# ----------------------------------------------------------
echo -e "${PURPLE}[6/6] $PREFIX 系统库空间占用前 5 项${NC}"
du -hd 1 $PREFIX/lib 2>/dev/null | sort -hr | head -n 6 | tail -n 5 | awk '{printf "  - %-8s %s\n", $1, $2}'
echo ""

echo -e "${BLUE}======================================================${NC}"
echo -e "${GREEN}               诊断完成！针对性建议如下：             ${NC}"
echo -e "${BLUE}======================================================${NC}"

# 根据检测结果动态给出建议
[ $FOUND_OLD_PY -eq 1 ] && echo -e "👉 【清理旧 Python】确认当前能跑后，删除检测出的旧 pythonX.XX 目录。"
[ -n "$RC_PKGS" ] && echo -e "👉 【清理残留配置】运行: dpkg -l | grep '^rc' | awk '{print \$2}' | xargs -r dpkg --purge"
[ -n "$ORPHANS" ] && echo -e "👉 【清理孤儿依赖】运行: apt autoremove --purge"
[ "$deb_sz" != "0B" ] && [ "$deb_sz" != "4.0K" ] && echo -e "👉 【清理 deb 缓存】运行: pkg clean"
[ -n "$BROKEN_LINKS" ] && echo -e "👉 【清理失效链接】手动删除上述失效的 \$PREFIX/bin 死链接。"
[ $FOUND_LEGACY -eq 1 ] && echo -e "👉 【清理旧家目录】上述检测出的 HOME 孤儿项（如旧 ~/.zsh_history 等）已完全转移至 XDG，核对后可直接 rm 删除。"

EOF

chmod +x termux_doctor.sh
./termux_doctor.sh