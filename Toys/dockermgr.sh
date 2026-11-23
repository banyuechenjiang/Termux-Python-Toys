#!/usr/bin/env bash

# 颜色定义
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
GRAY='\033[0;90m'
PLAIN='\033[0m'

# 自动扫描 ~ 下所有含 compose 文件的目录
SERVICES=()
scan_services() {
    SERVICES=()
    local old_nullglob
    old_nullglob=$(shopt -p nullglob)
    shopt -s nullglob
    local found=()
    for f in "$HOME"/*/docker-compose.yml "$HOME"/*/docker-compose.yaml "$HOME"/*/compose.yml "$HOME"/*/compose.yaml; do
        found+=("$(basename "$(dirname "$f")")")
    done
    eval "$old_nullglob"
    # 去重并按字母排序
    mapfile -t SERVICES < <(printf "%s\n" "${found[@]}" | sort -u)
}

# 获取服务目录中的 compose 文件路径
get_compose_file() {
    local dir="$HOME/$1"
    for name in docker-compose.yml docker-compose.yaml compose.yml compose.yaml; do
        [ -f "$dir/$name" ] && echo "$dir/$name" && return 0
    done
    return 1
}

# 提取第一个映射的宿主机端口（通常为 Web UI 端口）
get_web_port() {
    local yml
    yml=$(get_compose_file "$1") || return
    sed -nE 's/^[[:space:]]*-[[:space:]]*"?([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:)?([0-9]+):[0-9]+.*/\2/p' "$yml" | head -n 1
}

# 提取所有映射端口用于展示
get_all_ports() {
    local yml
    yml=$(get_compose_file "$1") || return
    sed -nE 's/^[[:space:]]*-[[:space:]]*"?([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:)?([0-9]+:[0-9]+(\/[a-z]+)?).*/\2/p' "$yml" | tr '\n' ',' | sed 's/,$//'
}

# 获取运行状态
get_state() {
    local dir="$HOME/$1"
    local state
    state=$(cd "$dir" && docker compose ps --format '{{.State}}' 2>/dev/null | head -n 1)
    if [ -z "$state" ]; then
        echo "stopped"
    else
        echo "$state"
    fi
}

# 解析目标（支持输序号 1,2,3 或服务名 alist）
resolve_name() {
    local input=$1
    if [[ "$input" =~ ^[0-9]+$ ]]; then
        local idx=$((input - 1))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "${#SERVICES[@]}" ]; then
            echo "${SERVICES[$idx]}"
            return 0
        fi
    else
        for s in "${SERVICES[@]}"; do
            if [ "$s" == "$input" ]; then
                echo "$s"
                return 0
            fi
        done
    fi
    return 1
}

# 仪表盘展示
show_dashboard() {
    scan_services
    echo -e "\n${YELLOW}==========================================================================${PLAIN}"
    echo -e "${BLUE}  WSL Docker 服务中枢${PLAIN}  ${GRAY}(提示: 终端中按住 Ctrl+左键 可直接点开链接)${PLAIN}"
    echo -e "${YELLOW}==========================================================================${PLAIN}"
    if [ "${#SERVICES[@]}" -eq 0 ]; then
        echo -e "  ${GRAY}未在 ~/ 下检测到任何含 docker-compose.yml 的项目目录${PLAIN}"
        return
    fi

    printf "  %-4s %-14s %-12s %-18s %s\n" "序号" "项目名称" "状态" "映射端口" "快捷访问地址"
    echo -e "  ${GRAY}----------------------------------------------------------------------${PLAIN}"
    local i=1
    for name in "${SERVICES[@]}"; do
        local state port all_ports state_str url_str
        state=$(get_state "$name")
        port=$(get_web_port "$name")
        all_ports=$(get_all_ports "$name")
        [ -z "$all_ports" ] && all_ports="-"

        if [ "$state" == "running" ]; then
            state_str="${GREEN}● 运行中${PLAIN}  "
            [ -n "$port" ] && url_str="${CYAN}http://localhost:${port}${PLAIN}" || url_str="${GRAY}无Web端口${PLAIN}"
        else
            state_str="${GRAY}○ 未启动${PLAIN}  "
            [ -n "$port" ] && url_str="${GRAY}http://localhost:${port}${PLAIN}" || url_str="${GRAY}-${PLAIN}"
        fi

        printf "  [%-1d]  %-14s %b   %-18s %b\n" "$i" "$name" "$state_str" "$all_ports" "$url_str"
        ((i++))
    done
    echo -e "${YELLOW}==========================================================================${PLAIN}"
}

# 核心执行函数
run_action() {
    local action=$1
    local target=$2
    local name
    name=$(resolve_name "$target")
    if [ -z "$name" ]; then
        echo -e "${RED}[错误]${PLAIN} 找不到项目: '$target'"
        return 1
    fi

    local dir="$HOME/$name"
    case "$action" in
        up)
            echo -e "${BLUE}>>> 启动 [$name]...${PLAIN}"
            (cd "$dir" && docker compose up -d)
            ;;
        down)
            echo -e "${BLUE}>>> 停止并移除容器 [$name]...${PLAIN}"
            (cd "$dir" && docker compose down)
            ;;
        restart)
            echo -e "${BLUE}>>> 重启 [$name]...${PLAIN}"
            (cd "$dir" && docker compose restart)
            ;;
        update)
            echo -e "${BLUE}>>> 拉取最新镜像并重建 [$name]...${PLAIN}"
            (cd "$dir" && docker compose pull && docker compose up -d)
            docker image prune -f >/dev/null 2>&1
            ;;
        rmi)
            echo -e "${RED}>>> 彻底清理 [$name] 容器及镜像（保留 yml 和数据）...${PLAIN}"
            (cd "$dir" && docker compose down --rmi all)
            ;;
        logs)
            echo -e "${BLUE}>>> 查看 [$name] 实时日志 (按 Ctrl+C 退出查看，不会停止服务)...${PLAIN}"
            (cd "$dir" && docker compose logs -f --tail=100)
            ;;
        sh)
            local cid
            cid=$(cd "$dir" && docker compose ps -q | head -n 1)
            if [ -z "$cid" ]; then
                echo -e "${RED}[错误]${PLAIN} [$name] 当前未运行，无法进入终端"
                return 1
            fi
            echo -e "${BLUE}>>> 正在进入 [$name] 容器终端 (输入 exit 退出)...${PLAIN}"
            docker exec -it "$cid" sh -c "command -v bash >/dev/null && exec bash || exec sh"
            ;;
        open)
            local port
            port=$(get_web_port "$name")
            if [ -z "$port" ]; then
                echo -e "${RED}[错误]${PLAIN} [$name] 未配置端口映射"
                return 1
            fi
            echo -e "${GREEN}>>> 正在从 Windows 默认浏览器打开 http://localhost:$port ...${PLAIN}"
            explorer.exe "http://localhost:$port" 2>/dev/null || true
            ;;
    esac
}

# 批量操作
run_all() {
    scan_services
    local action=$1
    for s in "${SERVICES[@]}"; do
        run_action "$action" "$s"
    done
}

# 实时资源与空间监控
show_stats() {
    echo -e "\n${YELLOW}=== 容器实时资源占用 (CPU / 内存 / 网络) ===${PLAIN}"
    if [ -z "$(docker ps -q)" ]; then
        echo -e "  ${GRAY}当前没有正在运行的容器${PLAIN}"
    else
        docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.NetIO}}"
    fi
    echo -e "\n${YELLOW}=== Docker 虚拟磁盘占用统计 ===${PLAIN}"
    docker system df
    echo ""
}

# 系统瘦身清理
clean_docker() {
    echo -e "${YELLOW}>>> 清理前磁盘占用:${PLAIN}"
    docker system df
    echo -e "\n${BLUE}>>> 正在清理未使用的悬空镜像、孤立网络与构建缓存...${PLAIN}"
    docker system prune -f
    echo -e "\n${GREEN}>>> 清理完成！当前磁盘占用:${PLAIN}"
    docker system df
}

# 快捷命令行参数模式
if [ -n "$1" ]; then
    scan_services
    case "$1" in
        ls|status|ps) show_dashboard ;;
        stats|top)    show_stats ;;
        clean|prune)  clean_docker ;;
        up|u)         [ "$2" == "all" ] || [ -z "$2" ] && run_all "up" || run_action "up" "$2" ;;
        down|d)       [ "$2" == "all" ] || [ -z "$2" ] && run_all "down" || run_action "down" "$2" ;;
        restart|r)    [ "$2" == "all" ] || [ -z "$2" ] && run_all "restart" || run_action "restart" "$2" ;;
        update)       [ "$2" == "all" ] || [ -z "$2" ] && run_all "update" || run_action "update" "$2" ;;
        rmi|p)      [ -n "$2" ] && run_action "rmi" "$2" || echo "请指定项目名或序号，如: $0 rmi alist" ;;
        logs|l)       [ -n "$2" ] && run_action "logs" "$2" || echo "请指定项目名或序号，如: $0 logs alist" ;;
        sh|exec)      [ -n "$2" ] && run_action "sh" "$2" || echo "请指定项目名或序号，如: $0 sh alist" ;;
        open|o)       [ -n "$2" ] && run_action "open" "$2" || echo "请指定项目名或序号，如: $0 open alist" ;;
        *)
            echo "用法: $0 <指令> [项目名 或 序号]"
            echo "  ls / status       查看所有项目状态、端口和访问地址"
            echo "  up / u [名|all]   启动项目"
            echo "  down / d [名|all] 停止项目"
            echo "  open / o <名>     在 Windows 浏览器中直接打开网页"
            echo "  logs / l <名>     查看实时日志"
            echo "  sh <名>           进入容器内部命令行"
            echo "  update [名|all]   拉取最新镜像并重建"
            echo "  rmi / p <名>    停止并删除镜像 (保留 yml 和数据)"
            echo "  stats             查看 CPU/内存实时占用及磁盘占用"
            echo "  clean             清理 Docker 垃圾缓存瘦身"
            ;;
    esac
    exit 0
fi

# 交互式主界面
while true; do
    show_dashboard
    echo -e " ${GREEN}单项目指令${PLAIN} (可填序号或名字): ${CYAN}u${PLAIN} 启动 | ${CYAN}d${PLAIN} 停止 | ${CYAN}o${PLAIN} 浏览器打开 | ${CYAN}l${PLAIN} 日志 | ${CYAN}sh${PLAIN} 进终端 | ${CYAN}p${PLAIN} 卸镜像"
    echo -e " ${GREEN}全局指令${PLAIN}                   : ${CYAN}ua${PLAIN} 全启 | ${CYAN}da${PLAIN} 全停 | ${CYAN}upall${PLAIN} 全更新 | ${CYAN}st${PLAIN} 性能监控 | ${CYAN}cl${PLAIN} 清理垃圾 | ${CYAN}q${PLAIN} 退出"
    echo -e "${GRAY} 示例: 输入 'u 1' 启动第1个，'o 1' 浏览器打开第1个，'l alist' 看日志${PLAIN}"
    read -rp "请输入指令 > " cmd arg

    case "$cmd" in
        u|up)       [ -n "$arg" ] && run_action "up" "$arg" || echo -e "${RED}请加上序号或名字，例如: u 1${PLAIN}" ;;
        d|down)     [ -n "$arg" ] && run_action "down" "$arg" || echo -e "${RED}请加上序号或名字，例如: d 1${PLAIN}" ;;
        r|restart)  [ -n "$arg" ] && run_action "restart" "$arg" || echo -e "${RED}请加上序号或名字，例如: r 1${PLAIN}" ;;
        o|open)     [ -n "$arg" ] && run_action "open" "$arg" || echo -e "${RED}请加上序号或名字，例如: o 1${PLAIN}" ;;
        l|logs)     [ -n "$arg" ] && run_action "logs" "$arg" || echo -e "${RED}请加上序号或名字，例如: l 1${PLAIN}" ;;
        sh|exec)    [ -n "$arg" ] && run_action "sh" "$arg" || echo -e "${RED}请加上序号或名字，例如: sh 1${PLAIN}" ;;
        p|rmi)    [ -n "$arg" ] && run_action "rmi" "$arg" || echo -e "${RED}请加上序号或名字，例如: p 1${PLAIN}" ;;
        up1|update) [ -n "$arg" ] && run_action "update" "$arg" || run_all "update" ;;
        ua)         run_all "up" ;;
        da)         run_all "down" ;;
        upall)      run_all "update" ;;
        st|stats)   show_stats ;;
        cl|clean)   clean_docker ;;
        ""|ls)      continue ;;
        q|exit|0)   exit 0 ;;
        *)          echo -e "${RED}未知指令: $cmd${PLAIN}" ;;
    esac
done
