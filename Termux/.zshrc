# ==========================================================
#  1. Oh My Zsh 设置与更新、系统环境变量
# ==========================================================
# 【XDG 基础目录规范】
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_CACHE_HOME="$HOME/.cache"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"

# 收敛 Oh My Zsh 缓存与补全 dump
export ZSH_CACHE_DIR="$XDG_CACHE_HOME/oh-my-zsh"
export ZSH_COMPDUMP="$ZSH_CACHE_DIR/.zcompdump"

# 收敛其他常见工具的日志/记录
export LESSHISTFILE="$XDG_STATE_HOME/less/history"

# 【用户工具 XDG 收敛】
# 1. Node.js REPL 历史记录
export NODE_REPL_HISTORY="$XDG_DATA_HOME/node/repl_history"

# 2. Go 语言工作区与依赖收敛
export GOPATH="$XDG_DATA_HOME/go"

# 3. NPM 配置与缓存收敛
export NPM_CONFIG_USERCONFIG="$XDG_CONFIG_HOME/npm/npmrc"
export NPM_CONFIG_CACHE="$XDG_CACHE_HOME/npm"

# 4. PM2 家目录收敛
export PM2_HOME="$XDG_DATA_HOME/pm2"

# 5. Python 历史记录收敛 (Python 3.13+ 支持)
export PYTHON_HISTORY="$XDG_STATE_HOME/python/history"

# 6. wd (Warp Directory) 目录跳转书签收敛
export WD_CONFIG="$XDG_DATA_HOME/wd/warprc"

# 7. Zsh 本身的历史记录
export HISTFILE="$XDG_STATE_HOME/zsh/history"


# ==========================================================
# 【XDG 目录批量收敛与创建】
# ==========================================================
# 1. 收集所有需要保证存在的目录
local -a _target_xdg_dirs=(
    "$XDG_CONFIG_HOME"
    "$XDG_CACHE_HOME"
    "$XDG_DATA_HOME"
    "$XDG_STATE_HOME"
    "$ZSH_CACHE_DIR"
    "${LESSHISTFILE:h}"
    "${NODE_REPL_HISTORY:h}"
    "$GOPATH"
    "${NPM_CONFIG_USERCONFIG:h}"
    "$NPM_CONFIG_CACHE"
    "$PM2_HOME"
    "${PYTHON_HISTORY:h}"
    "${WD_CONFIG:h}"
    "${HISTFILE:h}"
)

# 2. 筛选出当前不存在的目录
local -a _missing_dirs=()
for _dir in $_target_xdg_dirs; do
    [[ -d "$_dir" ]] || _missing_dirs+=("$_dir")
done

# 3. 如果确实有缺失的目录，仅调用一次 mkdir 批量创建
if (( ${#_missing_dirs} > 0 )); then
    mkdir -p "${_missing_dirs[@]}"
fi

# 释放局部变量，避免污染环境
unset _target_xdg_dirs _missing_dirs _dir


# 语言与路径设置
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8

# 环境变量 PATH（增加了 $GOPATH/bin 以确保 Go 工具链正常调用）
export PATH="$PATH:$HOME/bin:$GOPATH/bin"

export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="random"
ENABLE_CORRECTION="true"
zstyle ':omz:update' mode reminder

# ==========================================================
#  2. 插件列表
# ==========================================================
plugins=(
    # 1. Oh My Zsh 官方内置插件
    git
    emoji
    extract
    pip

    # 2. 第三方外部增强插件 (高亮必须放在最后加载)
    zsh-autosuggestions
    zsh-syntax-highlighting
)

# ==========================================================
#  3. Oh My Zsh 核心加载 (必须在插件和主题之后)
# ==========================================================
source $ZSH/oh-my-zsh.sh

# ==========================================================
#  4. 系统网络代理
# ==========================================================
# 默认开启代理端口

# ==========================================================
#  5. Zsh 性能、行为优化 (History、Completion等)
# ==========================================================
setopt HIST_IGNORE_DUPS          # 忽略连续重复的命令
setopt HIST_IGNORE_SPACE         # 忽略以空格开头的命令
setopt HIST_FIND_NO_DUPS         # 搜索历史时不显示重复项
setopt HIST_EXPIRE_DUPS_FIRST    # 历史记录满时优先删除重复项
setopt HIST_IGNORE_ALL_DUPS      # 如果命令已存在于历史中，则删除旧的
setopt HIST_SAVE_NO_DUPS         # 保存历史到文件时不保存重复项
setopt SHARE_HISTORY             # 实时共享历史记录
setopt APPEND_HISTORY            # 以追加的形式保存历史


# 基于 Zsh 原生 zsh-add-history 钩子的无效命令实时过滤器
_zsh_history_filter() {
    # $1 传入的是带换行符的原始命令行内容
    local cmd="$1"

    # 1. 移除首尾空白字符
    cmd="${cmd#${cmd%%[![:space:]]*}}"
    cmd="${cmd%${cmd##*[![:space:]]}}"

    # 2. 如果是空命令行，直接允许
    [[ -z "$cmd" ]] && return 0

    # 2.5 【新增】如果是注释行（以 # 开头），直接允许保存
    if [[ "$cmd" =~ ^[[:space:]]*# ]]; then
        return 0
    fi

    # 3. 利用 Zsh 特有的 (z) 参数，将命令行安全地拆分为单词数组
    local -a tokens
    tokens=( ${(z)cmd} )
    local first_word="${tokens[1]}"

    # 4. 循环跳过前置的环境变量赋值
    local idx=1
    while [[ "$first_word" == *=* && "$first_word" != -* && $idx -lt ${#tokens} ]]; do
        ((idx++))
        first_word="${tokens[$idx]}"
    done

    # 5. 如果整条命令仅包含变量赋值（例如单纯输入 "A=B"），则直接允许保存
    if [[ "$first_word" == *=* ]]; then
        return 0
    fi

    # 6. 核心有效性校验：
    if whence "$first_word" >/dev/null 2>&1; then
        return 0
    fi

    if [[ "$first_word" == */* && -e "$first_word" ]]; then
        return 0
    fi

    local control_pattern='^[{}()\[\]#;]+$'
    if [[ "$first_word" =~ $control_pattern ]]; then
        return 0
    fi

    # 若未通过有效性校验，仅保留在当前会话的内存中，不写入磁盘 $HISTFILE
    return 2
}

# 将过滤器注册到 Zsh 历史钩子函数数组中
zshaddhistory_functions+=(_zsh_history_filter)

# ==========================================================
#  6. 常用别名配置 (Aliases)
# ==========================================================
# 快速进入并运行 TAV-X (SillyTavern)
alias st='(cd "$HOME/TAV-X" && bash st.sh)'

# 执行项目监听构建并自动安装部署
alias BT='./Build_Watch.sh && ./install.sh'

# 启动 SSH Agent 密钥托管守护进程
alias start_ssh='eval "$(ssh-agent -s)"'

# 切换 Termux 终端配色方案
alias chcolor='~/.termux/colors.sh'

# 切换 Termux 终端显示字体
alias chfont='~/.termux/fonts.sh'

# 重启当前 Shell 并重新加载配置
alias reload='exec zsh'

# 替代默认命令 (eza 现代文件列表增强)
if (( $+commands[eza] )); then
    # 基础文件列表 (带图标)
    alias ls='eza --icons'
    # 详细属性列表 (权限/大小/修改时间/图标)
    alias ll='eza -l --icons'
    # 包含隐藏文件的完整详细列表
    alias la='eza -la --icons'
    # 树状层级浏览当前目录
    alias lt='eza --tree --icons'
else
    # 降级：基础详细列表
    alias ll='ls -l'
    # 降级：显示隐藏文件列表
    alias la='ls -A'
fi

# 分析家目录下占用磁盘最大的前 15 个文件/目录
alias see15='du -sh ~/*(D) 2>/dev/null | sort -rh | head -n 15'

# ==========================================================
#  7. 自定义函数 & Termux 服务管理参考
# ==========================================================
# 【Termux 服务管理备忘】
# ----------------------------------------------------------
# * 前提条件: 需已安装 pkg install termux-services (安装后需重启终端)
# * 服务配置路径: $PREFIX/var/service/ (可以通过 ls 查看有哪些可用服务)
# * 服务日志路径: $PREFIX/var/log/sv/<服务名>/current
# ----------------------------------------------------------
# [ 1. 开机自启管理 ]
#   sv-enable <服务名>                 # 启用服务并开启自启
#   sv-disable <服务名>                # 禁用服务并关闭自启
#
# [ 2. 即时状态控制 ]
#   sv up <服务名>         # 立即启动
#   sv down <服务名>      # 立即停止
#   sv restart <服务名>     # 重启服务
#   sv status <服务名>     # 查看单个服务状态 (运行中会显示 PID 和已运行时间)
#
# [ 3. 日志排错与全局查看 ]
#   sv status $PREFIX/var/service/*    # 一键查看所有已配置服务的运行状态
#   tail -f $PREFIX/var/log/sv/sshd/current  # 实时查看 sshd 服务的运行日志
# ----------------------------------------------------------

# 开启网络代理
proxy_on() {
    export http_proxy=http://127.0.0.1:7890
    export https_proxy=http://127.0.0.1:7890
    echo "✓ 代理已开启"
}

# 关闭网络代理
proxy_off() {
    unset http_proxy https_proxy
    echo "✗ 代理已关闭"
}

# 查看当前网络代理状态
proxy_show() {
    echo "当前代理状态："
    echo "  http_proxy  = ${http_proxy:-未设置}"
    echo "  https_proxy = ${https_proxy:-未设置}"
}

# SSH 无用进程清理
ssh_cleanup() {
    # 1. 精准寻找正在监听端口的主 sshd 进程 (Termux 下通过 lsof 查找监听端口的 PID)
    local main_pid
    main_pid=$(lsof -ti :8022 -sTCP:LISTEN 2>/dev/null | head -n 1)
    # 如果 lsof 没找到，再降级使用最早的 sshd
    [[ -z "$main_pid" ]] && main_pid=$(pgrep -o sshd)

    # 2. 递归查找当前 Shell 的所有祖先进程 PID，直到根节点
    local -a current_chain
    local cur_p=$$
    while [[ -n "$cur_p" && "$cur_p" -gt 1 ]]; do
        current_chain+=( "$cur_p" )
        cur_p=$(ps -o ppid= -p "$cur_p" 2>/dev/null | tr -d ' ')
    done

    # 3. 找出所有 sshd 进程
    local all_sshd_pids=( ${(f)"$(pgrep sshd)"} )

    # 4. 筛选出待清理的进程：排除主监听 PID，且不能在当前会话的祖先链路中
    local -a zombie_pids
    for pid in $all_sshd_pids; do
        if [[ "$pid" != "$main_pid" && ${current_chain[(r)$pid]} != "$pid" ]]; then
            zombie_pids+=( "$pid" )
        fi
    done

    if (( ${#zombie_pids} == 0 )); then
        echo "✓ 无僵尸进程，主监听进程 PID: ${main_pid:-未知}"
        return 0
    fi

    echo "主监听 PID: $main_pid"
    echo "当前保护链路 PID: ${current_chain[*]}"
    echo "清理僵尸进程: ${zombie_pids[*]}"
    kill "${zombie_pids[@]}" 2>/dev/null
    echo "✓ 清理完成"
}

# 重启 sshd 服务
ssh_restart() {
    sv restart sshd
    echo "✓ sshd 已重启，PID: $(pgrep -o sshd)"
}

# 查看 sshd 进程运行状态
ssh_status() {
    echo "=== sshd 进程 ==="
    pgrep sshd | while read pid; do
        echo "  PID $pid: $(ps -p $pid -o lstart= 2>/dev/null || echo '未知启动时间')"
    done
}

# 清理历史记录 (优化：适配 XDG 路径)
hclean() {
    local target_hist="${HISTFILE:-$HOME/.zsh_history}"
    cp "$target_hist" "${target_hist}.bak"
    tac "$target_hist" | LC_ALL=C awk -F";" '
        {
            cmd = substr($0, index($0, ";") + 1)
            if (!seen[cmd]++ && length(cmd) > 2) {
                print $0
            }
        }
    ' | tac > "${target_hist}.tmp"
    mv "${target_hist}.tmp" "$target_hist"
    fc -R
    echo "✓ History cleaned."
}

# 安全移除已有历史记录中所有在当前系统“未找到/无效”的命令
hclean_invalid() {
    local target_hist="${HISTFILE:-$HOME/.zsh_history}"
    if [[ ! -f "$target_hist" ]]; then
        echo "✗ 找不到历史记录文件: $target_hist"
        return 1
    fi

    # 1. 备份原历史记录文件，确保绝对安全
    cp "$target_hist" "${target_hist}.bak"
    echo "✓ 已安全备份当前历史到: ${target_hist}.bak"

    local temp_hist="${target_hist}.tmp"
    : > "$temp_hist"

    local line
    local total=0
    local removed=0
    local is_continuation=0

    # 提前定义正则模式，避免 Zsh 解析器对未捕获的括号产生语法歧义
    local control_pattern='^[{}()\[\]#;]+$'
    # 用于识别 EXTENDED_HISTORY 的时间戳正则
    local ts_pattern='^:[[:space:]]*[0-9]+:[0-9]+;'

    echo "正在扫描并过滤无效历史记录，请稍候..."
    
    # 2. 逐行读取历史文件
    while IFS= read -r line; do
        ((total++))
        
        # 探测是否为 Zsh 的 EXTENDED_HISTORY 格式的首行
        local cmd=""
        if [[ "$line" =~ $ts_pattern ]]; then
            cmd="${line#*;}"
            is_continuation=0
        else
            is_continuation=1
        fi

        # 多行命令的延续部分或空白行直接保留
        if [[ $is_continuation -eq 1 || -z "${cmd//[[:space:]]/}" ]]; then
            echo "$line" >> "$temp_hist"
            continue
        fi

        # 注释行判定为有效，原样保留
        if [[ "$cmd" =~ ^[[:space:]]*# ]]; then
            echo "$line" >> "$temp_hist"
            continue
        fi

        # 3. 将单行命令拆解为 shell 单词数组
        local -a tokens
        tokens=( ${(z)cmd} )
        local first_word="${tokens[1]}"

        # 4. 跳过前置环境变量赋值
        local idx=1
        while [[ "$first_word" == *=* && "$first_word" != -* && $idx -lt ${#tokens} ]]; do
            ((idx++))
            first_word="${tokens[$idx]}"
        done

        if [[ "$first_word" == *=* ]]; then
            echo "$line" >> "$temp_hist"
            continue
        fi

        # 5. 校验首字命令有效性
        local is_valid=0
        if [[ -z "$first_word" ]]; then
            is_valid=1
        elif whence "$first_word" >/dev/null 2>&1; then
            is_valid=1
        elif [[ "$first_word" == */* ]]; then
            is_valid=1
        elif [[ "$first_word" =~ $control_pattern ]]; then
            is_valid=1
        fi

        # 6. 分流写入
        if [[ $is_valid -eq 1 ]]; then
            echo "$line" >> "$temp_hist"
        else
            ((removed++))
            if [[ $removed -le 15 ]]; then
                echo "  [-] 已过滤无效历史: $cmd"
            elif [[ $removed -eq 16 ]]; then
                echo "  [...] 更多无效命令已在后台自动过滤..."
            fi
        fi
    done < "$target_hist"

    # 7. 覆写原历史文件并重新加载
    mv "$temp_hist" "$target_hist"
    fc -R "$target_hist"
    
    echo "✓ 历史记录深度清理完成！"
    echo "   总扫描行数: $total | 已过滤无效命令: $removed | 剩余有效行数: $((total - removed))"
}

# ==========================================================
#  XDG 专项管理工具
# ==========================================================

# 批量查看 XDG 状态与磁盘占用
xstat() {
    print "\n\e[1;34m❖ XDG 目录状态与磁盘占用 ❖\e[0m"
    print "--------------------------------------------------"

    local xdg_vars=(XDG_CONFIG_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_STATE_HOME)
    local -a valid_dirs=()
    local -A dir_sizes=()

    # 筛选已存在的目录
    for var in "${xdg_vars[@]}"; do
        local target_path="${(P)var}"
        [[ -d "$target_path" ]] && valid_dirs+=("$target_path")
    done

    # 仅 Fork 一次 du 进程批量获取体积
    if (( ${#valid_dirs} > 0 )); then
        while read -r sz pt; do
            dir_sizes[$pt]="$sz"
        done < <(du -sh "${valid_dirs[@]}" 2>/dev/null)
    fi

    # 格式化输出
    for var in "${xdg_vars[@]}"; do
        local target_path="${(P)var}"
        if [[ -n "${dir_sizes[$target_path]}" ]]; then
            local pretty_path="${target_path/#$HOME/~}"
            printf "  \e[1;32m%-16s\e[0m: %-25s [\e[1;33m%s\e[0m]\n" "$var" "$pretty_path" "${dir_sizes[$target_path]}"
        else
            printf "  \e[1;31m%-16s\e[0m: 未建立\n" "$var"
        fi
    done

    print "\n\e[1;34m❖ XDG 主要子目录树概览 ❖\e[0m"
    print "--------------------------------------------------"
    if (( ${#valid_dirs} > 0 )); then
        if (( $+commands[eza] )); then
            eza --tree --level=2 --icons --only-dirs "${valid_dirs[@]}" 2>/dev/null
        elif (( $+commands[tree] )); then
            tree -L 2 -d "${valid_dirs[@]}" 2>/dev/null
        fi
    fi
}

# 交互式安全清理缓存
xclean() {
    local cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}"
    if [ ! -d "$cache_dir" ]; then
        echo -e "\e[1;31m✗ 缓存目录不存在: $cache_dir\e[0m"
        return 1
    fi

    local du_out=$(du -sh "$cache_dir" 2>/dev/null)
    local total_size="${du_out%%[[:space:]]*}"
    echo -e "\n当前缓存总占用: \e[1;33m$total_size\e[0m ($cache_dir)"
    echo -e "--------------------------------------------------"
    
    du -sh "$cache_dir"/* 2>/dev/null | sort -rh | while read -r sz pt; do
        printf "  \e[1;32m%-6s\e[0m %s\n" "$sz" "${pt/#$HOME/~}"
    done
    echo -e "--------------------------------------------------"

    echo -n -e "\e[1;31m确定要清理这些缓存吗？(此操作无法撤销) (y/N): \e[0m"
    read -r choice
    if [[ "$choice" =~ ^[Yy]$ ]]; then
        echo "开始安全清理缓存..."
        find "$cache_dir" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
        if [ -n "$ZSH_CACHE_DIR" ]; then
            mkdir -p "$ZSH_CACHE_DIR"
        fi
        echo -e "\e[1;32m✓ 缓存清理完成！\e[0m"
    else
        echo "✗ 清理已取消。"
    fi
}

# 全局未用主题池
typeset -g -a _unused_themes

# 随机轮换并体验下一个未体验过的 Oh-My-Zsh 主题
function next_theme() {
    if [[ ${#_unused_themes} -eq 0 ]]; then
        local -a all_themes
        all_themes=( $ZSH/themes/*.zsh-theme )
        if [[ -d $ZSH_CUSTOM/themes ]]; then
            all_themes+=( $ZSH_CUSTOM/themes/*.zsh-theme )
        fi
        
        if [[ ${#ZSH_THEME_RANDOM_CANDIDATES} -gt 0 ]]; then
            all_themes=()
            for cand in $ZSH_THEME_RANDOM_CANDIDATES; do
                if [[ -f $ZSH_CUSTOM/themes/$cand.zsh-theme ]]; then
                    all_themes+=( $ZSH_CUSTOM/themes/$cand.zsh-theme )
                elif [[ -f $ZSH/themes/$cand.zsh-theme ]]; then
                    all_themes+=( $ZSH/themes/$cand.zsh-theme )
                fi
            done
        fi
        
        if [[ ${#ZSH_THEME_RANDOM_IGNORED} -gt 0 ]]; then
            local -a filtered
            for t in $all_themes; do
                local t_name="${t:t:r}"
                if [[ ${ZSH_THEME_RANDOM_IGNORED[(r)$t_name]} != "$t_name" ]]; then
                    filtered+=( "$t" )
                fi
            done
            _unused_themes=( "${filtered[@]}" )
        else
            _unused_themes=( "${all_themes[@]}" )
        fi
        
        echo "已为您初始化主题池，共计加载 ${#_unused_themes} 个主题。"
    fi

    local num_themes=${#_unused_themes[@]}
    if [[ $num_themes -eq 0 ]]; then
        echo "未找到任何可用主题！"
        return 1
    fi

    local rand_idx=$(( (RANDOM % num_themes) + 1 ))
    local selected_theme="${_unused_themes[$rand_idx]}"
    _unused_themes[$rand_idx]=()
    local theme_name="${selected_theme:t:r}"

    if [[ -f "$selected_theme" ]]; then
        unset RPROMPT
        source "$selected_theme"
        export RANDOM_THEME="$theme_name"
        echo "[主题已切换] 当前: $theme_name (剩余未体验主题: ${#_unused_themes} 个)"
    else
        echo "加载主题失败: $selected_theme"
    fi
}

# 自定义函数交互速查 (fzf 下分栏预览源码)
myfunc() {
    local zshrc_file="${ZDOTDIR:-$HOME}/.zshrc"
    if [[ ! -f "$zshrc_file" ]]; then
        echo "✗ 未找到配置文件: $zshrc_file"
        return 1
    fi

    local funcs_with_desc=$(awk '
        /^[[:space:]]*#[[:space:]]*/ {
            sub(/^[[:space:]]*#[[:space:]]*/, "");
            if ($0 !~ /^[=\-]{3,}/ && $0 !~ /^【.*】$/) {
                last_comment = $0;
            }
            next;
        }
        /^[[:space:]]*(function[[:space:]]+)?[a-zA-Z0-9_-]+[[:space:]]*\(\)[[:space:]]*\{/ {
            line = $0;
            sub(/^[[:space:]]*(function[[:space:]]+)?/, "", line);
            sub(/[[:space:]]*\(\).*/, "", line);
            if (line !~ /^_/ && line != "myfunc") {
                printf "%-18s │ %s\n", line, (last_comment ? last_comment : "暂无说明");
            }
            last_comment = "";
            next;
        }
        /^[[:space:]]*$/ { next; }
        { last_comment = ""; }
    ' "$zshrc_file")

    local selected=$(echo "$funcs_with_desc" | fzf \
        --height=65% \
        --reverse \
        --cycle \
        --prompt="🔍 搜索自定义函数 > " \
        --header="[Enter] 填入命令行 | [Esc] 退出" \
        --preview='whence -f {1}' \
        --preview-window=down:45%:wrap)

    if [[ -n "$selected" ]]; then
        local func_name=$(echo "$selected" | awk '{print $1}')
        print -z "$func_name "
    fi
}

# 自定义函数交互速查
alias mf="myfunc"

# 自定义别名交互速查 (输入 ma 呼出 fzf)
myalias() {
    local zshrc_file="${ZDOTDIR:-$HOME}/.zshrc"
    if [[ ! -f "$zshrc_file" ]]; then
        echo "✗ 未找到配置文件: $zshrc_file"
        return 1
    fi

    # 仅解析 .zshrc 中的用户 alias，避开 Oh-My-Zsh 插件自带的几百个全局别名
    local aliases_with_desc=$(awk '
        /^[[:space:]]*#[[:space:]]*/ {
            sub(/^[[:space:]]*#[[:space:]]*/, "");
            if ($0 !~ /^[=\-]{3,}/ && $0 !~ /^【.*】$/) {
                last_comment = $0;
            }
            next;
        }
        /^[[:space:]]*alias[[:space:]]+[a-zA-Z0-9_\.\-]+=/ {
            line = $0;
            sub(/^[[:space:]]*alias[[:space:]]+/, "", line);
            eq_idx = index(line, "=");
            if (eq_idx > 0) {
                name = substr(line, 1, eq_idx - 1);
                val = substr(line, eq_idx + 1);
                # 剥除前后包裹的单双引号
                sub(/^[\x27"]/, "", val);
                sub(/[\x27"]$/, "", val);
                if (name != "ma" && !seen[name]++) {
                    printf "%-12s │ %-32s │ %s\n", name, val, (last_comment ? last_comment : "无注释");
                }
            }
            last_comment = "";
            next;
        }
        /^[[:space:]]*$/ { next; }
        { last_comment = ""; }
    ' "$zshrc_file")

    local selected=$(echo "$aliases_with_desc" | fzf \
        --height=60% \
        --reverse \
        --cycle \
        --prompt="🔍 搜索自定义别名 > " \
        --header="[Enter] 填入命令行 | [Esc] 退出" \
        --preview='alias {1}' \
        --preview-window=down:35%:wrap)

    if [[ -n "$selected" ]]; then
        local alias_name=$(echo "$selected" | awk '{print $1}')
        print -z "$alias_name "
    fi
}

alias ma="myalias"

# ==========================================================
#  8. 第三方工具集成加载
# ==========================================================

proxy_on> /dev/null

# Zoxide 初始化
eval "$(zoxide init zsh)"

# FZF 键盘绑定与补全
[ -f "$PREFIX/share/fzf/key-bindings.zsh" ] && source "$PREFIX/share/fzf/key-bindings.zsh"
[ -f "$PREFIX/share/fzf/completion.zsh" ] && source "$PREFIX/share/fzf/completion.zsh"

# ==========================================================
#  9. 启动脚本与终端集成
# ==========================================================
# 替代默认启动问候语的欢迎脚本
if (( $+commands[python] )) && [ -f ~/幻想乡年历.py ]; then
        python ~/幻想乡年历.py
fi

# SSH 登录欢迎提示 (本地不显示)
if [ -n "$SSH_CONNECTION" ]; then
    echo -e "\e[1;32m \e[0m"
    echo -e "  已连接至 Termux | 用户: \e[1;33m$(whoami)\e[0m"
    echo -e "  远程地址: $(echo $SSH_CONNECTION | awk '{print $1}')"
    echo -e "  当前进程: sshd (PID: $PPID)"
    echo -e "\e[1;32m \e[0m"
fi

# 终端集成（用于 Tabby 等工具的 SFTP 路径同步）
_sync_tabby_dir() {
    printf "\033]1337;CurrentDir=%s\007" "$PWD"
}
autoload -U add-zsh-hook
add-zsh-hook precmd _sync_tabby_dir

# --- 配置文件结束 ---