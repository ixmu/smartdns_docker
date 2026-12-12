# SmartDNS Docker

仅包含 SmartDNS DNS 服务的容器镜像，不包含 Web UI。镜像默认启用国内/国际域名分流、持久化缓存和 DoH 上游证书校验。

## 快速开始

推荐使用仓库内的 `compose.yaml` 管理启动、停止、升级和日志：

```bash
docker compose up -d
docker compose ps
docker compose logs -f smartdns
```

Podman 环境可使用：

```bash
podman compose up -d
podman compose ps
podman compose logs -f smartdns
```

停止服务：

```bash
docker compose down
```

升级镜像：

```bash
docker compose pull
docker compose up -d
```

Compose 默认使用仓库内的 `./smartdns` 作为配置目录，并使用命名卷保存缓存和日志。也可以覆盖配置路径或镜像地址：

```bash
SMARTDNS_CONFIG_DIR=/etc/smartdns \
SMARTDNS_IMAGE=docker.io/xlousp/smartdns:latest \
docker compose up -d
```

首次启动时，如果挂载的 `/etc/smartdns` 为空，entrypoint 会把镜像内置配置复制进去；已有文件不会被覆盖。

## 解析策略

- `direct-domain-list.conf` 中的国内域名使用 `private` 组（阿里 DNS、腾讯 DNS）。
- `proxy-domain-list.conf` 中的国际域名使用 `public` 组（Cloudflare/OpenDNS DoH）。
- 国际域名的 AAAA 查询返回 SOA，即仅使用 IPv4；该规则不缓存，保持原有模板行为。
- DNS 缓存保存在 `/var/lib/smartdns/smartdns.cache`，容器重启后仍可复用。
- 日志和审计日志写入 `/var/log/smartdns`。
- 主运行日志级别为 `warn`，仅记录警告和错误；审计日志由 `audit-enable` 独立控制。

域名清单由 GitHub Actions 每 4 小时更新；拉取最新仓库后重启容器即可加载新清单。

## 端口冲突

DNS 服务必须监听 53/udp 和 53/tcp。如果宿主机运行 `systemd-resolved`，它通常已经占用 `127.0.0.53:53`，会导致容器启动失败。

先检查端口占用：

```bash
sudo ss -lntup | grep ':53 '
```

在专用 DNS 网关上，可以关闭 `systemd-resolved` 的 stub listener，例如创建 `/etc/systemd/resolved.conf.d/smartdns.conf`：

```ini
[Resolve]
DNSStubListener=no
```

然后执行：

```bash
sudo systemctl restart systemd-resolved
```

修改前请确认宿主机自身仍有可用的 DNS 配置，避免影响系统解析。

## 手动 Podman 启动

端口映射模式：

```bash
podman run -d \
  --name smartdns \
  --restart unless-stopped \
  -p 53:53/udp \
  -p 53:53/tcp \
  -v /etc/smartdns:/etc/smartdns \
  -v /var/lib/smartdns:/var/lib/smartdns \
  -v /var/log/smartdns:/var/log/smartdns \
  docker.io/xlousp/smartdns:latest
```

网关/旁路由环境可使用 host 网络：

```bash
podman run -d \
  --name smartdns \
  --network host \
  --restart unless-stopped \
  -v /etc/smartdns:/etc/smartdns \
  -v /var/lib/smartdns:/var/lib/smartdns \
  -v /var/log/smartdns:/var/log/smartdns \
  docker.io/xlousp/smartdns:latest
```

## 从旧版 UI 镜像升级

旧配置中的以下内容已不再支持：

```text
plugin smartdns_ui.so
smartdns-ui.*
martdns-ui.*
```

升级前请删除这些配置行，否则 entrypoint 会给出明确错误并拒绝启动。

## 校验

提交或部署前运行静态检查：

```bash
./scripts/validate.sh
```

校验内容包括 shell/YAML 语法、工作流串行写入、域名清单大小与字符安全、配置项完整性以及 Web UI 残留引用。
