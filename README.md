### 启动容器

你可以通过映射端口的方式启动，或者直接使用 `host` 网络模式（推荐在软路由或网关设备上使用 host 模式以避免 NAT 影响 DNS 解析效率）。

镜像仅提供 DNS 服务，不包含 Web UI。首次启动时会自动把内置配置复制到空的 `/etc/smartdns` 挂载目录，已有文件不会被覆盖。

从带 UI 的旧镜像升级时，请先删除挂载配置中的 `plugin smartdns_ui.so` 以及所有 `smartdns-ui.*`、`martdns-ui.*` 配置行，否则容器会给出明确错误并拒绝启动。

**方案 A: 端口映射模式 (推荐常规环境)**

```
podman run -d \
  --name smartdns \
  --restart on-failure \
  -p 53:53/udp \
  -p 53:53/tcp \
  -v /etc/smartdns:/etc/smartdns \
  -v /var/lib/smartdns:/var/lib/smartdns \
  -v /var/log/smartdns:/var/log/smartdns \
  docker.io/xlousp/smartdns:latest
```

**方案 B: Host 网络模式 (推荐网关/旁路由环境)**

```
podman run -d \
  --name smartdns \
  --network host \
  --restart on-failure \
  -v /etc/smartdns:/etc/smartdns \
  -v /var/lib/smartdns:/var/lib/smartdns \
  -v /var/log/smartdns:/var/log/smartdns \
  docker.io/xlousp/smartdns:latest
```
