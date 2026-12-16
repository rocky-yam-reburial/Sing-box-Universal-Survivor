#!/bin/sh
# ==========================================================
# Sing-box 核心面板 v4.6 Pro (全功能生存版：双栈监听 + GeoIP智能SNI + 15项运维工具箱)
# Author: rocky-yam-reburial
# Repo: Sing-box-Universal-Survivor
# ==========================================================

if [ "$(id -u)" != "0" ]; then
    echo "[-] 请使用 root 权限运行此脚本"
    exit 1
fi

DIR="/etc/sing-box"
CFG="$DIR/config.json"
ENV="$DIR/node_info.env"
BIN="/usr/bin/sing-box"
LOG="/var/log/sing-box.log"

# 操作系统判定与依赖补丁注入
if [ -f /etc/os-release ]; then
    . /etc/os-release
else
    echo "[-] 无法检测系统"
    exit 1
fi

case "$ID" in
    debian|ubuntu)
        export DEBIAN_FRONTEND=noninteractive
        CMD="apt-get install -y --no-install-recommends"
        ;;
    centos|rhel|almalinux|rocky|fedora|amzn)
        CMD="yum install -y"
        ;;
    *)
        CMD="apk add --no-cache"
        $CMD libc6-compat gcompat >/dev/null 2>&1
        ;;
esac

init_env() {
    mkdir -p "$DIR" /var/log
    [ "$ID" = "debian" ] || [ "$ID" = "ubuntu" ] && apt-get update -y >/dev/null 2>&1
    $CMD wget curl openssl socat git tar gzip >/dev/null 2>&1
}

detect_mem_and_geo() {
    # 1. 探测物理内存或容器 Cgroup 内存上限 (MB)
    MEM_KB=$(awk '/MemTotal/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
    MEM_MB=$((MEM_KB / 1024))

    if [ -f /sys/fs/cgroup/memory.max ]; then
        CG_MAX=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo "max")
        case "$CG_MAX" in
            ''|*[!0-9]*) ;;
            *)
                CG_MB=$((CG_MAX / 1024 / 1024))
                [ "$CG_MB" -gt 0 ] && [ "$CG_MB" -lt "$MEM_MB" ] && MEM_MB="$CG_MB"
                ;;
        esac
    elif [ -f /sys/fs/cgroup/memory/memory.limit_in_bytes ]; then
        CG_MAX=$(cat /sys/fs/cgroup/memory/memory.limit_in_bytes 2>/dev/null || echo 0)
        case "$CG_MAX" in
            ''|*[!0-9]*) ;;
            *)
                if [ "$CG_MAX" -gt 0 ] && [ "$CG_MAX" -lt 1099511627776 ]; then
                    CG_MB=$((CG_MAX / 1024 / 1024))
                    [ "$CG_MB" -gt 0 ] && [ "$CG_MB" -lt "$MEM_MB" ] && MEM_MB="$CG_MB"
                fi
                ;;
        esac
    fi

    COUNTRY_CODE="UNKNOWN"
    GEO_SNI="www.apple.com"

    # 内存小于 128MB 时直接将 SNI 写死为 www.apple.com
    if [ "$MEM_MB" -gt 0 ] && [ "$MEM_MB" -lt 128 ]; then
        echo "[*] 检测到当前可用内存 ${MEM_MB}MB (<128MB)，SNI 直接锁定为 www.apple.com"
        return 0
    fi

    # 内存 >= 128MB 时探测 VPS 所属地区并匹配当地热门 TLS 1.3 域名
    echo "[*] 检测到可用内存 ${MEM_MB}MB，正在探测 VPS 归属地以匹配本地热门 SNI..."
    COUNTRY_CODE=$(curl -4 -fsS --max-time 3 https://ipinfo.io/country 2>/dev/null | tr -d ' \r\n')
    [ -z "$COUNTRY_CODE" ] && COUNTRY_CODE=$(curl -4 -fsS --max-time 3 https://ifconfig.co/country-iso 2>/dev/null | tr -d ' \r\n')
    [ -z "$COUNTRY_CODE" ] && COUNTRY_CODE=$(curl -4 -fsS --max-time 3 https://api.country.is 2>/dev/null | grep -oE '"country":"[A-Z]{2}"' | cut -d'"' -f4)
    COUNTRY_CODE=$(echo "${COUNTRY_CODE:-UNKNOWN}" | tr '[:lower:]' '[:upper:]')

    case "$COUNTRY_CODE" in
        JP) GEO_SNI="www.nintendo.co.jp" ;;
        CA) GEO_SNI="www.shaw.ca" ;;
        US) GEO_SNI="www.apple.com" ;;
        HK) GEO_SNI="www.pccw.com" ;;
        TW) GEO_SNI="www.cht.com.tw" ;;
        MO) GEO_SNI="www.ctm.net" ;;
        SG) GEO_SNI="www.singtel.com" ;;
        KR) GEO_SNI="www.samsung.com" ;;
        GB) GEO_SNI="www.bbc.co.uk" ;;
        DE) GEO_SNI="www.telekom.de" ;;
        FR) GEO_SNI="www.orange.fr" ;;
        NL) GEO_SNI="www.kpn.com" ;;
        AU) GEO_SNI="www.telstra.com.au" ;;
        IN) GEO_SNI="www.airtel.in" ;;
        BR) GEO_SNI="www.globo.com" ;;
        RU) GEO_SNI="www.yandex.ru" ;;
        *)  GEO_SNI="www.apple.com" ;;
    esac

    echo "✅ 归属地识别: ${COUNTRY_CODE} -> 自动匹配本地热门 SNI: ${GEO_SNI}"
}

pull_core() {
    echo "[*] 正在动态探测官方版本库..."
    init_env

    VER_LATEST=$(curl -sIL -m 5 -o /dev/null -w '%{url_effective}' https://github.com/SagerNet/sing-box/releases/latest 2>/dev/null | sed 's#.*/v##' | tr -d '\r\n')
    [ -z "$VER_LATEST" ] || echo "$VER_LATEST" | grep -q "releases" && VER_LATEST="1.14.2"

    RELS=$(curl -s -m 5 https://api.github.com/repos/SagerNet/sing-box/releases 2>/dev/null)
    
    VER_110=$(echo "$RELS" | grep -oE 'v1\.10\.[0-9]+' | head -n 1 | tr -d 'v')
    [ -z "$VER_110" ] && VER_110="1.10.1"

    VER_MID=$(echo "$RELS" | grep -oE 'v1\.1[34]\.[0-9]+' | head -n 1 | tr -d 'v')
    [ -z "$VER_MID" ] && VER_MID="1.14.2"

    echo "=========================================================="
    echo "       📦 请选择部署的 Sing-box 核心版本 (流式直写防 OOM)  "
    echo "=========================================================="
    echo "  1. v${VER_110} (64M ~ 128M 容器首选，极度轻量约 28MB)"
    echo "  2. v${VER_MID} (128M ~ 256M 容器首选，原生支持 AnyTLS)"
    echo "  3. v${VER_LATEST} (Latest 官方最新正式版，适合 256MB+ 或 KVM)"
    echo "  4. 自定义输入版本号"
    if [ -x "$BIN" ]; then
        echo "  0. 保持当前已安装核心 ($("$BIN" version 2>/dev/null | head -n1))"
    fi
    echo "----------------------------------------------------------"
    printf "请选择核心版本 [默认 2]: "
    read c_choice
    case "$c_choice" in
        0)
            if [ -x "$BIN" ]; then
                echo "[*] 沿用现有已安装核心"
                return 0
            fi
            VER="$VER_MID"
            ;;
        1) VER="$VER_110" ;;
        3) VER="$VER_LATEST" ;;
        4)
            printf "请输入指定的官方版本号 (如 1.13.12): "
            read custom_ver
            VER="${custom_ver:-$VER_MID}"
            ;;
        *) VER="$VER_MID" ;;
    esac
    VER=$(echo "$VER" | sed 's/^v//' | tr -d ' \r\n')
    
    if [ -n "$(pidof sing-box)" ]; then
        killall sing-box 2>/dev/null
    fi
    
    ARCH=$(uname -m)
    [ "$ARCH" = "aarch64" ] && A="arm64" || A="amd64"
    
    URL="https://github.com/SagerNet/sing-box/releases/download/v${VER}/sing-box-${VER}-linux-${A}.tar.gz"

    echo "[*] 正在管道流式直写拉取 v${VER} 核心 (零硬盘落地防 OOM)..."
    DL_OK=0
    for MIRROR in "" "https://ghproxy.net/" "https://mirror.ghproxy.com/" "https://fastgh.js.org/"; do
        if curl -sL --connect-timeout 8 -m 60 "${MIRROR}${URL}" 2>/dev/null | tar -xz -C /usr/bin/ --strip-components=1 "sing-box-${VER}-linux-${A}/sing-box" 2>/dev/null; then
            DL_OK=1
            chmod +x "$BIN"
            echo "✅ 内核下载并解压成功！"
            break
        elif wget --no-check-certificate -qO- -T 10 "${MIRROR}${URL}" 2>/dev/null | tar -xz -C /usr/bin/ --strip-components=1 "sing-box-${VER}-linux-${A}/sing-box" 2>/dev/null; then
            DL_OK=1
            chmod +x "$BIN"
            echo "✅ 内核下载并解压成功！"
            break
        fi
    done
    
    if [ "$DL_OK" = "0" ] || ! "$BIN" version >/dev/null 2>&1; then
        echo "[-] 核心拉取或执行校验失败，请检查网络。"
        return 1
    fi
    
    CORE_V=$("$BIN" version | head -n1)
    echo "OK: $CORE_V"
    return 0
}

get_cert() {
    D=$1
    echo "[*] 安装环境并准备申请证书..."
    init_env
    
    if [ ! -f ~/.acme.sh/acme.sh ]; then
        echo "[*] 正在安装 acme.sh..."
        curl -s https://get.acme.sh | sh -s email="admin@$D" >/dev/null 2>&1
        if [ ! -f ~/.acme.sh/acme.sh ]; then
            echo "[!] 官方源连接失败，正在切换至 Gitee 镜像..."
            rm -rf /tmp/acme.sh
            git clone https://gitee.com/neilpang/acme.sh.git /tmp/acme.sh >/dev/null 2>&1
            cd /tmp/acme.sh && ./acme.sh --install -m "admin@$D" >/dev/null 2>&1
            cd - >/dev/null 2>&1
        fi
    fi
    
    command -v fuser >/dev/null 2>&1 && fuser -k 80/tcp >/dev/null 2>&1
    
    if [ -f ~/.acme.sh/acme.sh ]; then
        echo "[*] 正在向 Let's Encrypt 申请证书..."
        ~/.acme.sh/acme.sh --issue -d "$D" --standalone --server letsencrypt --insecure
        RET=$?
        if [ "$RET" = "0" ] || [ "$RET" = "2" ]; then
            mkdir -p "$DIR"
            ~/.acme.sh/acme.sh --install-cert -d "$D" --key-file "$DIR/key.pem" --fullchain-file "$DIR/cert.pem"
            [ -f "$DIR/cert.pem" ] && return 0
        fi
    fi
    echo "[-] 证书申请失败！请检查 80 端口或域名解析。"
    return 1
}

gen_self_cert() {
    CERT_DOMAIN="${1:-www.apple.com}"
    echo "[*] 正在生成本地自签证书 (CN=${CERT_DOMAIN}，免域名 / 免 80 端口)..."
    mkdir -p "$DIR"
    if ! command -v openssl >/dev/null 2>&1; then
        $CMD openssl >/dev/null 2>&1
    fi
    openssl ecparam -genkey -name prime256v1 -out "$DIR/key.pem" >/dev/null 2>&1
    openssl req -new -x509 -days 36500 -key "$DIR/key.pem" -out "$DIR/cert.pem" -subj "/CN=${CERT_DOMAIN}" >/dev/null 2>&1
    echo "✅ 自签证书生成完毕！"
}

check_anytls_support() {
    CORE_VER_NUM=$("$BIN" version 2>/dev/null | head -n1 | awk '{print $3}')
    case "$CORE_VER_NUM" in
        1.10.*|1.11.*) return 1 ;;
        *) return 0 ;;
    esac
}

gen_json() {
    mkdir -p "$DIR"
    BIND_IP="::"
    TLS_SERVER_NAME="${C_SNI:-$SNI}"
    
    add_basic=0; add_tuic=0; add_hy2=0; add_naive=0
    case "$MODE" in
        "full")  add_basic=1; add_tuic=1; add_hy2=1; add_naive=1 ;;
        "combo") add_basic=1; add_tuic=1; add_hy2=1 ;;
        "lite")  add_basic=1 ;;
        "hy2")   add_hy2=1 ;;
        "tuic")  add_tuic=1 ;;
    esac

    cat <<CFGEOF > "$CFG"
{
  "log": {"level": "warn", "timestamp": true},
  "inbounds": [
CFGEOF
    
    FIRST=1
    add_inbound() {
        if [ "$FIRST" = "0" ]; then echo "    ," >> "$CFG"; else FIRST=0; fi
        cat >> "$CFG"
    }

    if [ "$add_basic" = "1" ]; then
        if check_anytls_support; then
            add_inbound <<CFGEOF
    {
      "type": "anytls", "tag": "anytls-in", "listen": "$BIND_IP", "listen_port": $P_ANYTLS,
      "users": [{"name": "$N_USER", "password": "$UUID"}],
      "tls": {"enabled": true, "server_name": "$SNI", "reality": {"enabled": true, "handshake": {"server": "$SNI", "server_port": 443}, "private_key": "$PK", "short_id": ["$SID"]}}
    }
CFGEOF
        else
            add_inbound <<CFGEOF
    {
      "type": "trojan", "tag": "trojan-in", "listen": "$BIND_IP", "listen_port": $P_ANYTLS, "tcp_fast_open": true,
      "users": [{"password": "$UUID"}],
      "tls": {"enabled": true, "server_name": "$SNI", "reality": {"enabled": true, "handshake": {"server": "$SNI", "server_port": 443}, "private_key": "$PK", "short_id": ["$SID"]}}
    }
CFGEOF
        fi
        add_inbound <<CFGEOF
    {
      "type": "vless", "tag": "vless-in", "listen": "$BIND_IP", "listen_port": $P_VLESS, "tcp_fast_open": true,
      "users": [{"uuid": "$UUID", "flow": "xtls-rprx-vision"}],
      "tls": {"enabled": true, "server_name": "$SNI", "reality": {"enabled": true, "handshake": {"server": "$SNI", "server_port": 443}, "private_key": "$PK", "short_id": ["$SID"]}}
    }
CFGEOF
        add_inbound <<CFGEOF
    {
      "type": "shadowsocks", "tag": "ss-in", "listen": "$BIND_IP", "listen_port": $P_SS, "tcp_fast_open": true, "method": "$SS_M", "password": "$SS_P"
    }
CFGEOF
    fi

    if [ "$add_tuic" = "1" ]; then
        add_inbound <<CFGEOF
    {
      "type": "tuic", "tag": "tuic-in", "listen": "$BIND_IP", "listen_port": $P_TUIC,
      "users": [{"uuid": "$UUID", "password": "$UUID"}],
      "congestion_control": "cubic",
      "tls": {"enabled": true, "alpn": ["h3"], "server_name": "$TLS_SERVER_NAME", "certificate_path": "$DIR/cert.pem", "key_path": "$DIR/key.pem"}
    }
CFGEOF
    fi

    if [ "$add_naive" = "1" ]; then
        add_inbound <<CFGEOF
    {
      "type": "naive", "tag": "naive-in", "listen": "$BIND_IP", "listen_port": $P_NAIVE, "network": "tcp",
      "users": [{"username": "$N_USER", "password": "$UUID"}],
      "tls": {"enabled": true, "server_name": "$TLS_SERVER_NAME", "certificate_path": "$DIR/cert.pem", "key_path": "$DIR/key.pem"}
    }
CFGEOF
    fi

    if [ "$add_hy2" = "1" ]; then
        add_inbound <<CFGEOF
    {
      "type": "hysteria2", "tag": "hy2-in", "listen": "$BIND_IP", "listen_port": $P_HY2,
      "users": [{"password": "$UUID"}],
      "obfs": {"type": "salamander", "password": "$OBFS_PWD"},
      "tls": {"enabled": true, "alpn": ["h3"], "server_name": "$TLS_SERVER_NAME", "certificate_path": "$DIR/cert.pem", "key_path": "$DIR/key.pem"}
    }
CFGEOF
    fi

    cat <<'CFGEOF' >> "$CFG"
  ],
  "outbounds": [{"type": "direct", "tag": "direct"}, {"type": "block", "tag": "block"}],
  "route": {"rules": [{"port": [22], "outbound": "direct"}, {"ip_cidr": ["127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "::1/128"], "outbound": "block"}]}
}
CFGEOF
}

init_service() {
    if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
        cat << 'SRV' > /etc/systemd/system/sing-box.service
[Unit]
Description=sing-box service
After=network.target
StartLimitIntervalSec=0
[Service]
ExecStart=/usr/bin/sing-box run -c /etc/sing-box/config.json
Restart=always
RestartSec=5
LimitNOFILE=512000
Environment="GOMEMLIMIT=30MiB"
Environment="GOGC=25"
[Install]
WantedBy=multi-user.target
SRV
        systemctl daemon-reload >/dev/null 2>&1
    elif command -v rc-service >/dev/null 2>&1; then
        cat << 'SRV' > /etc/init.d/sing-box
#!/sbin/openrc-run
name="sing-box"
command="/usr/bin/sing-box"
command_args="run -c /etc/sing-box/config.json"
command_background=true
pidfile="/var/run/sing-box.pid"
depend() { need net; }
start_pre() {
    export GOMEMLIMIT=30MiB
    export GOGC=25
    ulimit -n 512000
}
SRV
        chmod +x /etc/init.d/sing-box
    fi
}

restart_svc() {
    echo "[*] 应用配置并重启服务..."
    chmod -R 755 "$DIR"
    [ -f "$DIR/key.pem" ] && chmod 644 "$DIR"/*.pem
    chmod 644 "$CFG"

    if ! "$BIN" check -c "$CFG" >/tmp/sb_check.log 2>&1; then
        echo "❌ 配置文件校验未通过！具体错误如下："
        cat /tmp/sb_check.log
        printf "按回车键返回菜单..."
        read d
        return
    fi

    killall sing-box >/dev/null 2>&1
    sleep 1

    if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
        systemctl daemon-reload >/dev/null 2>&1
        systemctl enable sing-box >/dev/null 2>&1
        systemctl restart sing-box >/dev/null 2>&1
        sleep 2
        if systemctl is-active --quiet sing-box; then 
            echo "✅ 服务已通过 systemd 成功运行！"
            printf "按回车键返回菜单..."
            read d
            return
        fi
    fi

    if command -v rc-service >/dev/null 2>&1; then
        rc-update add sing-box default >/dev/null 2>&1
        rc-service sing-box restart >/dev/null 2>&1
        sleep 2
        if rc-service sing-box status 2>/dev/null | grep -q "started"; then
            echo "✅ 服务已通过 OpenRC 成功运行！"
            printf "按回车键返回菜单..."
            read d
            return
        fi
    fi

    echo "⚠️ 启用底层进程强跑模式..."
    export GOMEMLIMIT=30MiB
    export GOGC=25
    nohup /usr/bin/sing-box run -c "$CFG" </dev/null >/tmp/sing-box.log 2>&1 &
    sleep 2
    if pgrep -f "sing-box run" >/dev/null; then
        echo "✅ 服务已通过底层进程(nohup)强制运行成功！"
    else
        echo "❌ 启动完全失败！请使用 '/usr/bin/sing-box check -c $CFG' 检查。"
    fi
    printf "按回车键返回菜单..."
    read d
}

do_install() {
    REQ_MODE=$1
    MODE=$1
    REAL="none"
    killall sing-box >/dev/null 2>&1
    mkdir -p "$DIR"

    # 1. 核心检测与流式拉取
    if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ ! -x "$BIN" ]; then
        pull_core || { printf "按回车返回菜单..."; read d; return; }
    fi

    # 2. 内存容量 (<128MB 锁定 apple) 与归属地热门域名探测
    detect_mem_and_geo

    # 3. 历史配置智能继承检测
    SKIP_GEN=0
    if [ -s "$ENV" ]; then
        sed -i 's/\r//g' "$ENV" 2>/dev/null 
        . "$ENV"
        if [ -n "$UUID" ] && [ -n "$P_SS" ]; then
            echo "=========================================================="
            echo "[*] 侦测到本机存在旧版配置文件且内容有效！"
            printf "[?] 是否继续沿用原有的 UUID、端口及相关参数？(y/n) [默认: y]: "
            read keep
            keep=${keep:-y}
            if [ "$keep" = "y" ] || [ "$keep" = "Y" ]; then
                SKIP_GEN=1
                MODE=$REQ_MODE
                echo "✅ 已成功加载旧配置参数 (当前 UUID: $UUID)"
                
                if [ -z "$OBFS_PWD" ] || [ "$OBFS_PWD" = "Not_Enabled_Please_Reinstall" ]; then
                    OBFS_PWD=$(sing-box generate rand 8 --hex 2>/dev/null || echo "$UUID" | cut -c 1-8)
                    echo "[*] 侦测到旧版缺失 OBFS 密码，已自动补齐: $OBFS_PWD"
                fi
                [ -z "$P_ANYTLS" ] && P_ANYTLS=$((P_SS+2))
                [ -z "$P_NAIVE" ] && P_NAIVE=$((P_SS+4))
                [ -z "$N_USER" ] && N_USER="nv${SID:-default}"
            else
                echo "[*] 收到重置指令，即将销毁旧配置，生成全新参数..."
                rm -f "$ENV" "$CFG"
                MODE=$REQ_MODE
            fi
        else
            echo "[-] ⚠️ 发现配置文件，但关键数据空白！已自动作废。"
            rm -f "$ENV" "$CFG"
            MODE=$REQ_MODE
        fi
    else
        if [ -f "$ENV" ]; then echo "[-] ⚠️ 侦测到 0 字节的损坏配置文件，已清理..."; fi
        rm -f "$ENV" "$CFG"
    fi

    # 4. 证书与分协议 SNI 决策
    #    - 有自有域名 (full): TUIC / Naive / HY2 优先使用自有域名; VLESS / AnyTLS Reality 使用当地热门域名
    #    - 无自有域名 (!=full): 统一使用当地热门域名 (<128MB 写死 www.apple.com) + insecure=1
    if [ "$MODE" = "full" ]; then
        if [ "$SKIP_GEN" -eq 1 ] && [ -n "$REAL" ] && [ "$REAL" != "none" ] && [ "$REAL" != "www.apple.com" ] && [ -f "$DIR/cert.pem" ]; then
            echo "[*] 沿用原真实域名: $REAL"
            C_SNI="$REAL"
        else
            printf "[?] 是否立刻申请真实证书(需绑定域名)? (y/n): "
            read y
            if [ "$y" = "y" ] || [ "$y" = "Y" ]; then
                printf "请输入你的域名: "
                read d
                if get_cert "$d"; then
                    REAL="$d"
                    C_SNI="$d"
                else
                    echo "[-] 证书失败，降级为免域全家桶"
                    MODE="combo"
                    REAL="none"
                    C_SNI="$GEO_SNI"
                    printf "按回车继续..."
                    read d
                fi
            else
                echo "[-] 用户取消申请真实证书，自动降级为免域全家桶模式"
                MODE="combo"
                REAL="none"
                C_SNI="$GEO_SNI"
                printf "按回车继续..."
                read d
            fi
        fi
    else
        REAL="none"
        C_SNI="$GEO_SNI"
    fi
    
    if [ "$MODE" != "full" ]; then
        gen_self_cert "$C_SNI"
    fi

    init_service
    if ! command -v qrencode >/dev/null 2>&1; then
        [ "$ID" = "centos" ] && yum install -y epel-release >/dev/null 2>&1
        $CMD qrencode >/dev/null 2>&1
    fi

    if [ "$SKIP_GEN" -eq 0 ]; then
        printf "请输入起始端口 [默认 37841]: "
        read PORT
        PORT=${PORT:-37841}
        P_SS=$PORT; P_VLESS=$((PORT+1)); P_ANYTLS=$((PORT+2)); P_TUIC=$((PORT+3)); P_NAIVE=$((PORT+4)); P_HY2=$((PORT+5))
        
        UUID=$(sing-box generate uuid)
        KEYS=$(sing-box generate reality-keypair)
        PK=$(echo "$KEYS" | awk '/PrivateKey/ {print $2}'); PUB=$(echo "$KEYS" | awk '/PublicKey/ {print $2}')
        SID=$(sing-box generate rand 8 --hex)
        OBFS_PWD=$(sing-box generate rand 8 --hex)
        
        IP=$(curl -s4m8 https://api.ipify.org | tr -d '\r\n' || echo "IP获取失败")
        SNI="$GEO_SNI"
        N_USER="nv$SID"
        SS_M="chacha20-ietf-poly1305"
        SS_P=$(openssl rand -base64 32 2>/dev/null | tr -d '\n\r')
        [ -z "$SS_P" ] && SS_P="$UUID"
    else
        [ -z "$SNI" ] && SNI="$GEO_SNI"
    fi

    cat <<EOF > "$ENV"
IP="$IP"; SNI="$SNI"; C_SNI="$C_SNI"; PK="$PK"; PUB="$PUB"; SID="$SID"; UUID="$UUID"; SS_M="$SS_M"; SS_P="$SS_P"; REAL="$REAL"; MODE="$MODE"; OBFS_PWD="$OBFS_PWD"; MEM_MB="$MEM_MB"; COUNTRY_CODE="$COUNTRY_CODE"
P_SS=$P_SS; P_VLESS=$P_VLESS; P_ANYTLS=$P_ANYTLS; P_TUIC=$P_TUIC; P_NAIVE=$P_NAIVE; P_HY2=$P_HY2; N_USER="$N_USER"
EOF
    gen_json
    restart_svc
}

load_env() {
    [ ! -f "$ENV" ] && { echo "[-] 未安装配置！"; printf "按回车返回..."; read d; return 1; }
    . "$ENV"
    [ -z "$OBFS_PWD" ] && OBFS_PWD="Not_Enabled_Please_Reinstall"
    
    SSB=$(printf "%s:%s" "$SS_M" "$SS_P" | base64 | tr -d '\n\r')
    SEC_HY=""; SEC_TC=""
    if [ "$MODE" != "full" ]; then
        SEC_HY="&insecure=1"; SEC_TC="&allow_insecure=1"
    fi

    if [ "$REAL" = "none" ] || [ "$REAL" = "www.apple.com" ] || [ -z "$REAL" ]; then
        case "$IP" in
            *:*) URL_HOST="[$IP]" ;;
            *)   URL_HOST="$IP" ;;
        esac
        C_SNI="${C_SNI:-$SNI}"
    else
        URL_HOST="$REAL"
        C_SNI="$REAL"
    fi

    L_SS="ss://${SSB}@${URL_HOST}:${P_SS}#SingBox-SS"
    L_VL="vless://${UUID}@${URL_HOST}:${P_VLESS}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=${SNI}&fp=chrome&pbk=${PUB}&sid=${SID}&type=tcp&headerType=none#SingBox-VLESS"
    if check_anytls_support; then
        L_AT="anytls://${UUID}@${URL_HOST}:${P_ANYTLS}?sni=${SNI}&pbk=${PUB}&sid=${SID}#SingBox-AnyTLS"
        AT_LABEL="AnyTLS"
    else
        L_AT="trojan://${UUID}@${URL_HOST}:${P_ANYTLS}?security=reality&sni=${SNI}&pbk=${PUB}&sid=${SID}&type=tcp&headerType=none#SingBox-Trojan"
        AT_LABEL="Trojan(1.10兼容)"
    fi
    L_TC="tuic://${UUID}:${UUID}@${URL_HOST}:${P_TUIC}?sni=${C_SNI}&alpn=h3${SEC_TC}#SingBox-TUIC"
    L_NV="naive+https://${N_USER}:${UUID}@${URL_HOST}:${P_NAIVE}#SingBox-Naive"
    L_HY="hy2://${UUID}@${URL_HOST}:${P_HY2}?sni=${C_SNI}&obfs=salamander&obfs-password=${OBFS_PWD}${SEC_HY}#SingBox-HY2"
    return 0
}

view_params() {
    load_env || return
    clear; echo "=========================================================="
    echo "                 📝 当前运行参数明细清单                 "
    echo "=========================================================="
    echo "【硬件与地区】 内存: ${MEM_MB:-未知}MB | 归属地: ${COUNTRY_CODE:-UNKNOWN}"
    if [ "$MODE" = "full" ]; then
        echo "【双轨 SNI 策略】 真实证书域名 (TUIC / Naive / HY2)    : $C_SNI"
        echo "                  Reality 借壳域名 (VLESS / AnyTLS)    : $SNI"
        echo "                  Reality 公钥(PBK): $PUB | Short ID: $SID"
    elif [ "$MODE" = "lite" ] || [ "$MODE" = "combo" ]; then
        echo "【免域自签策略】 连接地址: $URL_HOST | 当地热门 SNI: $SNI"
        echo "                  Reality 公钥(PBK): $PUB | Short ID: $SID"
        [ "$MODE" = "combo" ] && echo "                  自签证书 SNI (TUIC / HY2)   : $C_SNI (附带 insecure=1)"
    else
        echo "【单协议自签策略】 连接地址: $URL_HOST | 当地热门 SNI: $C_SNI (附带 insecure=1)"
    fi
    echo "----------------------------------------------------------"
    echo "【密码凭证】 统一UUID : $UUID"
    echo "             👉 SS 独立密码: $SS_P"
    if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ "$MODE" = "hy2" ]; then
        echo "             👉 HY2 混淆密码(OBFS): $OBFS_PWD"
    fi
    echo "----------------------------------------------------------"
    case "$MODE" in
        "full")  echo "【端口分布】 SS: $P_SS | VLESS: $P_VLESS | ${AT_LABEL}: $P_ANYTLS | TUIC: $P_TUIC | Naive: $P_NAIVE | HY2: $P_HY2" ;;
        "combo") echo "【端口分布】 SS: $P_SS | VLESS: $P_VLESS | ${AT_LABEL}: $P_ANYTLS | TUIC: $P_TUIC | HY2: $P_HY2" ;;
        "lite")  echo "【端口分布】 SS: $P_SS | VLESS: $P_VLESS | ${AT_LABEL}: $P_ANYTLS" ;;
        "hy2")   echo "【端口分布】 Hysteria2: $P_HY2" ;;
        "tuic")  echo "【端口分布】 TUIC: $P_TUIC" ;;
    esac
    echo "=========================================================="
    printf "按回车键返回菜单..."
    read dummy
}

do_edit() {
    [ ! -f "$ENV" ] && { echo "[-] 尚未配置！"; printf "按回车返回..."; read d; return; }
    . "$ENV"
    clear; echo "=== ⚙️ 直接回车则该项保持不变 ==="
    printf "👉 新 Reality 伪装域名 (VLESS / AnyTLS) [$SNI]: "
    read i_sni; [ -n "$i_sni" ] && SNI="$i_sni"
    printf "👉 新 TLS 证书/SNI域名 (TUIC / Naive / HY2) [${C_SNI:-$SNI}]: "
    read i_csni
    if [ -n "$i_csni" ]; then
        C_SNI="$i_csni"
        [ "$MODE" != "full" ] && gen_self_cert "$C_SNI"
    fi
    printf "👉 新大一统密码/UUID (输入 auto 随机生成) [$UUID]: "
    read i_id
    if [ "$i_id" = "auto" ]; then
        UUID=$(sing-box generate uuid); echo "已生成新密码: $UUID"
    elif [ -n "$i_id" ]; then
        UUID="$i_id"
    fi
    printf "👉 修改 SS 独立密码 [$SS_P]: "
    read i_ssp; [ -n "$i_ssp" ] && SS_P="$i_ssp"
    if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ "$MODE" = "hy2" ]; then
        printf "👉 修改 HY2 OBFS 密码 [$OBFS_PWD]: "
        read i_obfs; [ -n "$i_obfs" ] && OBFS_PWD="$i_obfs"
    fi
    printf "👉 修改 AnyTLS 端口 [$P_ANYTLS]: "
    read i_at; [ -n "$i_at" ] && P_ANYTLS=$i_at
    printf "👉 修改 VLESS 端口 [$P_VLESS]: "
    read i_vl; [ -n "$i_vl" ] && P_VLESS=$i_vl
    printf "👉 修改 SS 端口 [$P_SS]: "
    read i_ss; [ -n "$i_ss" ] && P_SS=$i_ss
    if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ "$MODE" = "hy2" ]; then
        printf "👉 修改 HY2 端口 [$P_HY2]: "
        read i_hy; [ -n "$i_hy" ] && P_HY2=$i_hy
    fi
    if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ "$MODE" = "tuic" ]; then
        printf "👉 修改 TUIC 端口 [$P_TUIC]: "
        read i_tc; [ -n "$i_tc" ] && P_TUIC=$i_tc
    fi
    if [ "$MODE" = "full" ]; then
        printf "👉 修改 Naive 端口 [$P_NAIVE]: "
        read i_nv; [ -n "$i_nv" ] && P_NAIVE=$i_nv
    fi
    cat <<EOF > "$ENV"
IP="$IP"; SNI="$SNI"; C_SNI="${C_SNI:-$SNI}"; PK="$PK"; PUB="$PUB"; SID="$SID"; UUID="$UUID"; SS_M="$SS_M"; SS_P="$SS_P"; REAL="$REAL"; MODE="$MODE"; OBFS_PWD="$OBFS_PWD"; MEM_MB="$MEM_MB"; COUNTRY_CODE="$COUNTRY_CODE"
P_SS=$P_SS; P_VLESS=$P_VLESS; P_ANYTLS=$P_ANYTLS; P_TUIC=$P_TUIC; P_NAIVE=$P_NAIVE; P_HY2=$P_HY2; N_USER="$N_USER"
EOF
    gen_json; restart_svc
}

do_watchdog() {
    clear; echo "=========================================================="
    echo "             🛡️ 进程防假死 & 防崩溃守护系统               "
    echo "=========================================================="
    echo "  1. 🟢 开启【每分钟崩溃检测】(进程死后/假死 60 秒内强制复活)"
    echo "  2. 🟢 开启【每日凌晨4点重启】(强制清空内存)"
    echo "  3. 🚀 【推荐】两者全部开启 (稳如泰山)"
    echo "  4. ❌ 关闭并清理所有守护任务"
    echo "  0. 返回主菜单"
    echo "=========================================================="
    printf "请选择 [0-4]: "
    read wc

    if ! command -v crontab >/dev/null 2>&1; then
        echo "[*] 正在安装 cron 守护组件..."
        if echo "$ID" | grep -Eq 'debian|ubuntu'; then
            apt-get install -y cron >/dev/null 2>&1; systemctl enable --now cron >/dev/null 2>&1
        elif echo "$ID" | grep -Eq 'centos|rhel|almalinux|rocky|fedora|amzn'; then
            yum install -y cronie >/dev/null 2>&1; systemctl enable --now crond >/dev/null 2>&1
        else
            apk add --no-cache busybox-suid >/dev/null 2>&1
        fi
    fi

    cat << 'EOF' > /etc/sing-box/watchdog.sh
#!/bin/sh
export GOMEMLIMIT=30MiB
export GOGC=25
. /etc/sing-box/node_info.env
PORT=${P_SS:-37841}
BIN="/usr/bin/sing-box"
CONFIG="/etc/sing-box/config.json"

restart_svc_local() {
    if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
        systemctl reset-failed sing-box >/dev/null 2>&1
        systemctl restart sing-box >/dev/null 2>&1
    elif command -v rc-service >/dev/null 2>&1; then 
        rc-service sing-box restart >/dev/null 2>&1
    else 
        pkill -9 -f "sing-box" 2>/dev/null
        sleep 1
        nohup "$BIN" run -c "$CONFIG" </dev/null >/tmp/sing-box.log 2>&1 & 
    fi
}

# 1. 基础存在性检测
PID=$(pgrep -f "sing-box run" | head -n 1)
if [ -z "$PID" ]; then
    restart_svc_local
    exit 0
fi

# 2. 内存熔断防线
PAGES=$(awk '{print $2}' "/proc/$PID/statm" 2>/dev/null)
if [ -n "$PAGES" ] && [ "$PAGES" -gt 11520 ]; then
    restart_svc_local
    exit 0
fi

# 3. 核心业务探针 (针对 SS 端口进行握手测试)
IS_ALIVE=0
if command -v nc >/dev/null 2>&1; then
    nc -z -w 2 127.0.0.1 "$PORT" >/dev/null 2>&1 && IS_ALIVE=1
elif command -v bash >/dev/null 2>&1; then
    bash -c "exec 3<>/dev/tcp/127.0.0.1/$PORT" 2>/dev/null && IS_ALIVE=1
else
    IS_ALIVE=1
fi

# 4. 端口无响应处理
if [ "$IS_ALIVE" -eq 0 ]; then
    restart_svc_local
fi
EOF
    chmod +x /etc/sing-box/watchdog.sh

    crontab -l 2>/dev/null | grep -v "sing-box" > /tmp/cron_bak
    case "$wc" in
        1) echo "* * * * * /etc/sing-box/watchdog.sh >/dev/null 2>&1" >> /tmp/cron_bak; echo "✅ 【每分钟探活守护】已开启！" ;;
        2) echo "0 4 * * * /etc/sing-box/watchdog.sh >/dev/null 2>&1" >> /tmp/cron_bak; echo "✅ 【每日凌晨4点强制重启】已开启！" ;;
        3) echo "* * * * * /etc/sing-box/watchdog.sh >/dev/null 2>&1" >> /tmp/cron_bak; echo "0 4 * * * /etc/sing-box/watchdog.sh >/dev/null 2>&1" >> /tmp/cron_bak; echo "✅ 崩溃守护 + 定时重启 已全部开启！" ;;
        4) echo "❌ 已清理所有守护任务！" ;;
        0) rm -f /tmp/cron_bak; return ;;
        *) echo "无效选项"; rm -f /tmp/cron_bak; sleep 1; return ;;
    esac
    crontab /tmp/cron_bak; rm -f /tmp/cron_bak; printf "按回车返回菜单..."; read d
}

do_root_login() {
    clear; echo "=== 🔑 开启 Root 密码登录 ==="
    if [ ! -f /etc/ssh/sshd_config ]; then
        echo "[-] 无法找到 sshd_config 文件，此系统可能未安装标准的 OpenSSH 服务。"
    else
        sed -i -E 's/^#?PermitRootLogin.*/PermitRootLogin yes/g' /etc/ssh/sshd_config
        sed -i -E 's/^#?PasswordAuthentication.*/PasswordAuthentication yes/g' /etc/ssh/sshd_config
        if command -v systemctl >/dev/null 2>&1; then systemctl restart sshd 2>/dev/null || systemctl restart ssh 2>/dev/null
        elif command -v rc-service >/dev/null 2>&1; then rc-service sshd restart 2>/dev/null
        else /etc/init.d/ssh restart 2>/dev/null || /etc/init.d/sshd restart 2>/dev/null; fi
        echo "✅ Root 密码登录已开启！从此告别龟毛的公钥限制。"
    fi
    printf "按回车返回菜单..."; read d
}

do_ssh_port() {
    clear; echo "=== 🚪 修改 SSH 登录端口 ==="
    if [ ! -f /etc/ssh/sshd_config ]; then
        echo "[-] 无法找到 sshd_config 文件！"
    else
        printf "请输入你想设置的新 SSH 端口号 [1024-65535]: "
        read np
        if echo "$np" | grep -qE '^[0-9]+$' && [ "$np" -ge 1024 ] 2>/dev/null && [ "$np" -le 65535 ] 2>/dev/null; then
            sed -i -E "s/^#?Port.*/Port $np/g" /etc/ssh/sshd_config
            if command -v systemctl >/dev/null 2>&1; then systemctl restart sshd 2>/dev/null || systemctl restart ssh 2>/dev/null
            elif command -v rc-service >/dev/null 2>&1; then rc-service sshd restart 2>/dev/null
            else /etc/init.d/ssh restart 2>/dev/null || /etc/init.d/sshd restart 2>/dev/null; fi
            echo "✅ SSH 端口已成功修改为 $np ！"
        else
            echo "[-] 端口格式错误，请确保在安全的 [1024-65535] 范围内。"
        fi
    fi
    printf "按回车返回菜单..."; read d
}

do_install_tools() {
    clear; echo "=== 🧰 一键安装系统必备工具 ==="
    echo "[*] 正在识别当前系统，并自动安装必备工具..."
    if echo "$ID" | grep -Eq 'debian|ubuntu'; then
        apt-get update -y >/dev/null 2>&1
        apt-get install -y wget curl tar gzip unzip socat git vim htop >/dev/null 2>&1
    elif echo "$ID" | grep -Eq 'centos|rhel|almalinux|rocky|fedora|amzn'; then
        yum install -y epel-release >/dev/null 2>&1
        yum install -y wget curl tar gzip unzip socat git vim htop >/dev/null 2>&1
    else
        apk add --no-cache wget curl tar gzip unzip socat git vim htop >/dev/null 2>&1
    fi
    echo "✅ 工具安装完成！"
    printf "按回车返回菜单..."; read d
}

do_bbr_kernel() {
    clear; echo "=== 🚀 内核网络优化 (BBR) ==="
    echo "⚠️ 容器防砖警告："
    echo "  LXC 容器无法更换内核，强行更换会变砖，仅限独立服务器/KVM。"
    echo "---------------------------------------------------------"
    echo " 1. 运行【ylx2016 内核加速脚本】(仅限独立内核/KVM)"
    echo " 2. 强开当前系统原生 BBR (支持部分有权限的 LXC 容器)"
    echo " 0. 返回"
    echo "---------------------------------------------------------"
    printf "请选择 [0-2]: "
    read bk
    case "$bk" in
        1)
            if ! command -v wget >/dev/null 2>&1; then do_install_tools; fi
            wget -O tcpx.sh "https://github.com/ylx2016/Linux-NetSpeed/raw/master/tcpx.sh" && chmod +x tcpx.sh && ./tcpx.sh
            ;;
        2)
            echo "net.core.default_qdisc=fq" >> /etc/sysctl.conf 2>/dev/null
            echo "net.ipv4.tcp_congestion_control=bbr" >> /etc/sysctl.conf 2>/dev/null
            if sysctl -p; then echo "✅ 原生 BBR 已成功写入并生效！"; else echo "❌ 你的 LXC 严格限制了内核参数修改。"; fi
            printf "按回车返回..."; read d
            ;;
        *) return ;;
    esac
}

# --- 主循环入口 ---
while true; do
    clear
    echo "=========================================================="
    echo "   🚀 Sing-box 面板 v4.6 Pro (终极生存版: 智能SNI+全运维) "
    echo "=========================================================="
    echo "  1. 📦 部署【正规全量包】(6大顶级协议，需真实域名+80端口)"
    echo "  2. 🦄 部署【免域全家桶】(包含 VLESS+SS+AnyTLS+HY2+TUIC，免域名)"
    echo "  3. 🍃 部署【精简包】(SS+VLESS+AnyTLS 3大TCP件，免域名)"
    echo "  4. ⚡ 部署【HY2 独立包】(徒手自签证书 + OBFS，免域名/免80端口)"
    echo "  5. 🚄 部署【TUIC 独立包】(徒手自签证书，降级抗压算法)"
    echo "  6. 📝 查看运行参数明细 (一目了然)"
    echo "  7. 🔗 导出快捷导入链接 (全部节点明文)"
    echo "  8. 📱 导出终端二维码 (支持扫码导入)"
    echo "  9. ⚙️ 修改 端口/UUID/密码/域名/OBFS (一键热修补)"
    echo " 10. 🛡️ 设置 崩溃防假死守护 & 定时重启"
    echo " 11. 🔄 重启并检查核心服务运行状态"
    echo "------------------- 🛠️ VPS 运维工具箱 -------------------"
    echo " 12. 🔑 开启 Root 密码登录"
    echo " 13. 🚪 修改 SSH 登录端口"
    echo " 14. 🧰 一键安装系统必备工具"
    echo " 15. 🚀 安装 XanMod / BBRplus 或开启原生 BBR"
    echo "----------------------------------------------------------"
    echo "  0. 🚪 退出面板"
    echo "=========================================================="
    printf "请输入选项 [0-15]: "
    read choice
    case "$choice" in
        1) do_install "full" ;;
        2) do_install "combo" ;;
        3) do_install "lite" ;;
        4) do_install "hy2" ;;
        5) do_install "tuic" ;;
        6) view_params ;;
        7) 
            load_env && { 
                clear
                if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ "$MODE" = "lite" ]; then
                    printf "%s:\n%s\n\nVLESS:\n%s\n\nSS:\n%s\n\n" "$AT_LABEL" "$L_AT" "$L_VL" "$L_SS"
                fi
                if [ "$MODE" = "full" ]; then
                    printf "Naive:\n%s\n\n" "$L_NV"
                fi
                if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ "$MODE" = "tuic" ]; then
                    printf "TUIC:\n%s\n\n" "$L_TC"
                fi
                if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ "$MODE" = "hy2" ]; then
                    printf "HY2:\n%s\n\n" "$L_HY"
                fi
                printf "按回车返回..."
                read d
            } 
            ;;
        8) 
            load_env && { 
                clear
                if command -v qrencode >/dev/null 2>&1; then 
                    if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ "$MODE" = "lite" ]; then
                        echo "【${AT_LABEL}】"
                        qrencode -t ANSIUTF8 "$L_AT"
                        printf "\n【VLESS】\n"
                        qrencode -t ANSIUTF8 "$L_VL"
                    fi
                    if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ "$MODE" = "hy2" ]; then
                        printf "\n【HY2】\n"
                        qrencode -t ANSIUTF8 "$L_HY"
                    fi
                    if [ "$MODE" = "full" ] || [ "$MODE" = "combo" ] || [ "$MODE" = "tuic" ]; then
                        printf "\n【TUIC】\n"
                        qrencode -t ANSIUTF8 "$L_TC"
                    fi
                else 
                    echo "[-] 未安装二维码组件，无法生成图形，请使用选项 7 获取明文。"
                fi
                printf "按回车返回..."
                read d
            } 
            ;;
        9) do_edit ;;
        10) do_watchdog ;;
        11) restart_svc ;;
        12) do_root_login ;;
        13) do_ssh_port ;;
        14) do_install_tools ;;
        15) do_bbr_kernel ;;
        0) clear; exit 0 ;;
        *) echo "[-] 输入无效"; sleep 1 ;;
    esac
done
