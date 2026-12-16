# Sing-box Universal Survivor (全能生存版 v4.6 Pro)

**Author:** [@rocky-yam-reburial](https://github.com/rocky-yam-reburial)

专为全平台环境（独立服务器 / 独立 IP VPS / NAT KVM / NAT LXC / Alpine 极限小鸡）打造的 **Sing-box 六协议生存面板**。向上完美发挥主流机型多协议并发性能，向下兼容极其恶劣的极限环境（无 `bash`、严苛 Disk I/O 与 64MB–128MB 内存限制）。

---

## 🌟 核心突破

* **全平台自适应与流式直写防 OOM**：100% POSIX 纯 `sh` 编写，兼容 Debian / Ubuntu (`systemd`) 与 Alpine Linux (`OpenRC`)；核心下载采用管道流式直写解压（零硬盘临时文件落地），配合多源镜像容灾，彻底避免小内存容器解压爆内存。
* **抗母鸡 QoS 惩罚**：深度压制 Go 运行时内存上限（`GOMEMLIMIT=30MiB`、`GOGC=25`），杜绝突发 GC 触发宿主机 OOM 杀进程。
* **双轨 SNI 与 GeoIP 地区感知引擎**：
  * **内存 `< 128 MB`**：自动识别物理内存与 Cgroup 容器配额，低于 `128 MB` 时跳过外部查询并将默认 SNI 直接锁定为 `www.apple.com`。
  * **内存 `>= 128 MB`**：自动探测 VPS 所属国家/地区匹配当地热门 TLS 1.3 大厂域名（如日本 `www.nintendo.co.jp`、加拿大 `www.shaw.ca`、美国 `www.apple.com` 等）。
* **免域黑科技与双轨证书**：无域名 / 无 80 端口环境下自动生成高强度 ECC 自签证书并附加 `insecure=1`；绑定自有域名时自动申请 Let's Encrypt 真实证书，TLS 类协议优先使用自有域名，`VLESS-Reality` 独立使用当地热门大厂域名借壳。
* **双擎 Keeper 智能守护 + 配置智能继承**：自动对接 `systemd` / `OpenRC` 并部署每分钟巡检的 `keeper.sh` 内存熔断脚本；重装或切换模式时自动识别 `/etc/sing-box/node_info.env` 历史凭据，一键无感继承 UUID、公钥与端口。

---

## 🚀 极速部署

以 `root` 权限执行以下命令即可拉取最新版本并启动交互式管理面板（已自动处理 CRLF 换行符与 GitHub CDN 缓存）：

```sh
wget --no-check-certificate -O install.sh "[https://raw.githubusercontent.com/rocky-yam-reburial/Sing-box-Universal-Survivor/main/install.sh?t=$(date](https://raw.githubusercontent.com/rocky-yam-reburial/Sing-box-Universal-Survivor/main/install.sh?t=$(date) +%s)" && sed -i 's/\r$//' install.sh && chmod +x install.sh && ./install.sh
```

---

## 🛠️ 支持的协议组合（无缝热切换）

面板内置 5 种部署模式，支持随时在 `0–9` 交互菜单中一键切换或热修改端口、UUID、混淆密码与双轨 SNI：

| 菜单模式 | 包含协议 | 证书与 SNI 策略 | 适用场景 |
| :--- | :--- | :--- | :--- |
| **1. 正规全量包** | `SS` + `VLESS-Reality` + `AnyTLS` + `TUIC` + `NaiveProxy` + `Hysteria2` | 绑定自有域名申请 Let's Encrypt 证书；TLS 协议用自有域名，Reality 用当地热门域名 | 拥有独立公网 IP 且 80 端口可用的主力 VPS |
| **2. 免域全家桶** *(推荐)* | `SS` + `VLESS-Reality` + `AnyTLS` + `TUIC` + `Hysteria2` | 免域名 / 免 80 端口，按 VPS 地区生成 ECC 自签证书（链接自动附带 `insecure=1`） | 绝大多数独立 IP VPS 及端口映射完整的 NAT 机器 |
| **3. 精简包** | `SS` + `VLESS-Reality` + `AnyTLS` | 纯 TCP 协议组合，免域名即开即用 | 运营商限制或严重 QOS 丢包 UDP 的网络环境 |
| **4. HY2 独立包** | `Hysteria2` (`Salamander` 混淆) | 免域名 ECC 自签证书 | 专攻跨境高丢包链路的暴力吞吐加速 |
| **5. TUIC 独立包** | `TUIC v5` (`cubic` + `h3`) | 免域名 ECC 自签证书 | 低延迟多路复用与稳定 UDP 转发 |

---

## 📊 默认端口序列（起始端口默认 `37841`，支持自定义顺延）

| 端口偏移 | 默认端口 | 协议 | 核心特性与备注 |
| :---: | :---: | :--- | :--- |
| `Base + 0` | **`37841`** | **Shadowsocks** | `chacha20-ietf-poly1305` + TCP Fast Open |
| `Base + 1` | **`37842`** | **VLESS-Reality** | `xtls-rprx-vision`，自动匹配 VPS 当地热门 SNI |
| `Base + 2` | **`37843`** | **AnyTLS** | 消除嵌套 TLS 握手特征（`v1.10.x` 核心下自动兼容回退为 `Trojan-Reality`） |
| `Base + 3` | **`37844`** | **TUIC v5** | 原生 QUIC 多路复用，`cubic` 拥塞控制 |
| `Base + 4` | **`37845`** | **NaiveProxy** | 基于 HTTP/2 TCP，仅在模式 1（真实 CA 证书）下启用 |
| `Base + 5` | **`37846`** | **Hysteria2** | 开启 `Salamander` 流量混淆消除 QUIC 包头特征 |

---

## 🌍 归属地自动匹配 SNI 映射表（内存 `>= 128 MB`）

| VPS 归属地 | 代码 | 默认匹配 SNI | VPS 归属地 | 代码 | 默认匹配 SNI |
| :--- | :---: | :--- | :--- | :---: | :--- |
| 日本 | `JP` | `www.nintendo.co.jp` | 英国 | `GB` | `www.bbc.co.uk` |
| 加拿大 | `CA` | `www.shaw.ca` | 德国 | `DE` | `www.telekom.de` |
| 美国 | `US` | `www.apple.com` | 法国 | `FR` | `www.orange.fr` |
| 中国香港 | `HK` | `www.pccw.com` | 荷兰 | `NL` | `www.kpn.com` |
| 中国台湾 | `TW` | `www.cht.com.tw` | 澳大利亚 | `AU` | `www.telstra.com.au` |
| 新加坡 | `SG` | `www.singtel.com` | 韩国 | `KR` | `www.samsung.com` |
| 内存 `< 128 MB` | — | **`www.apple.com`** *(强制锁定)* | 其他地区 | `*` | `www.apple.com` |

---

## 💡 常见问题与客户端提示

1. **LXC / KVM NAT 机器端口映射**：若使用 NAT VPS，部署时起始端口可直接填写商家分配的**连续可用内部端口**（或保持 `37841` 并做好内外端口一一映射），导出链接后将连接地址与端口修改为 NAT 面板提供的公网入口 IP 与映射端口即可。
2. **OpenWrt / iStoreOS PassWall 使用 `NaiveProxy` (`37845`)**：部分精简软路由固件内置的 `sing-box` 未编译 `with_naive_outbound` 客户端模块；若导入后无法连接，请在软路由执行 `opkg update && opkg install naiveproxy` 安装独立客户端，并在 PassWall 节点设置中将**类型**改为 `NaiveProxy`（其余 5 个协议均直接使用 `Sing-Box` 类型）。
