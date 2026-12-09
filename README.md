# U60 Pro 蜂窝本机代理（绕过运营商 Hotspot / 热点限制）

基于 **ZTE U60 Pro**（OpenWrt / Qualcomm `rmnet_data0`）的透明本机出口代理方案：通过本机 **Mihomo `gvisor` 用户态 TUN 网卡（`u60cell0`）** 终结下游客户端连接，再由 U60 本机进程重新从蜂窝网卡发出，并配合全局禁 IPv6 与策略路由防泄露，使下游设备流量在运营商侧表现为 U60 本机原生流量。

## 原理说明

运营商识别热点共享（Hotspot / Tethering）主要依赖：
1. **TTL 减 1**（下游设备经过路由器转发后 TTL 变为 63 而非 64）；
2. **TCP 协议栈指纹**（不同系统的 MSS / Window / TCP Options）；
3. **IPv6 分配与透传**（下游设备拿到运营商 IPv6 地址后绕过 IPv4 转发规则）。

本方案**不依赖**单纯的 `iptables --ttl-set 64`，而是采用更彻底的 **L4 终结 + 本机重发**：
- 策略路由（`ip rule priority 1300` → `table 32301`）将 `192.168.130.0/24`（`br-lan`）流量导入 `u60cell0`；
- Mihomo 的 `gvisor` TUN 协议栈在用户态终结下游 TCP/UDP 连接，并由 U60 本机通过 `cellular-direct`（绑定 `rmnet_data0`）发起全新外连；
- 防火墙 `U60C_FWD` 显式 `REJECT` `br-lan → rmnet_data0` 直出路径，防止任何流量绕过 `u60cell0`；
- `sysctl` + `ip6tables` + `odhcpd` 联动禁 IPv6 并丢弃 LAN 侧 RA，彻底阻断 IPv6 旁路泄露。

## 目录结构

```text
.
├── README.md
├── mihomo.json.example            # Mihomo 透明 TUN + 显式 SOCKS/HTTP 配置模板（已脱敏）
├── init/
│   └── u60-cellular-proxy.init    # OpenWrt procd 服务脚本（/etc/init.d/u60-cellular-proxy）
└── transparent/
    ├── state.sh                   # 模式与开关判定（SIM / Wi-Fi / 出口偏好）
    ├── apply.sh                   # 策略路由、iptables/ip6tables 防泄露与 TCPMSS 规则应用
    ├── watch.sh                   # 每 15 秒巡检守护，防止基带重连后原厂固件重置路由/IPv6
    └── cleanup.sh                 # 停止服务时的规则清理脚本
```

## 部署路径（U60 Pro）

1. 将适用于 ARM64 的 `mihomo` 二进制放到 `/data/u60-cellular-proxy/bin/mihomo`（`chmod 755`）。
2. 复制 `mihomo.json.example` 到 `/data/u60-cellular-proxy/mihomo.json`，并把其中的 `CHANGE_ME` 替换为自定义密码（若不需要显式 `1080` 端口监听，也可删去 `cellular-lan` / `cellular-local` 两个 listener，仅保留 `cellular-transparent`）。
3. 将 `transparent/*.sh` 放到 `/data/u60-cellular-proxy/transparent/`，赋予可执行权限（`chmod 755`）。
4. 将 `init/u60-cellular-proxy.init` 放到 `/etc/init.d/u60-cellular-proxy`（`chmod 755`），启用并启动：
   ```sh
   /etc/init.d/u60-cellular-proxy enable
   /etc/init.d/u60-cellular-proxy start
   ```

## 开关语义

- 偏好文件：`/data/u60-admin/cellular-proxy`（`1` = 开启本机代理，`0` = 关闭并退回原生 `rmnet_data0` 转发）。
- 上游模式：`/data/u60-admin/mode`（`cellular` 时生效；切至 `wifi` 上游时自动停用并改走 `u60sta0` 原生路由）。
- 出口模式：`/data/u60-admin/egress-mode`（`direct` 时由 `cellular-proxy` 控制是否走 `u60cell0`）。
