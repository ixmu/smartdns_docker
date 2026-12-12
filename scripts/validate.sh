#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

require_file() {
    [ -f "$1" ] || fail "missing required file: $1"
}

require_file docker-entrypoint.sh
require_file Dockerfile
require_file compose.yaml
require_file smartdns/smartdns.conf
require_file smartdns/direct-domain-list.conf
require_file smartdns/proxy-domain-list.conf
require_file .github/workflows/docker-build.yml
require_file .github/workflows/update-domain-list.yml

# Shell syntax checks.
sh -n docker-entrypoint.sh
bash -n scripts/validate.sh
if command -v shellcheck >/dev/null 2>&1; then
    shellcheck docker-entrypoint.sh scripts/validate.sh
fi

# YAML syntax and workflow serialization checks.
grep -Eq '^concurrency:$' .github/workflows/docker-build.yml || fail "docker-build.yml has no workflow concurrency"
grep -Eq '^[[:space:]]+group: repository-main-writer$' .github/workflows/docker-build.yml || fail "docker-build.yml concurrency group is not repository-main-writer"
grep -Eq '^concurrency:$' .github/workflows/update-domain-list.yml || fail "update-domain-list.yml has no workflow concurrency"
grep -Eq '^[[:space:]]+group: repository-main-writer$' .github/workflows/update-domain-list.yml || fail "update-domain-list.yml concurrency group is not repository-main-writer"
grep -Fq 'set -euo pipefail' .github/workflows/docker-build.yml || fail "docker-build.yml does not use strict shell mode"
grep -Fq 'set -euo pipefail' .github/workflows/update-domain-list.yml || fail "update-domain-list.yml does not use strict shell mode"
grep -Fq 'validate_version' .github/workflows/docker-build.yml || fail "docker-build.yml does not validate the version input"
grep -Fq '^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$' .github/workflows/docker-build.yml || fail "docker-build.yml version validation is not Docker-tag safe"
if grep -Fq 'curl -k' .github/workflows/update-domain-list.yml; then
    fail "update-domain-list.yml must not disable TLS certificate verification"
fi
if grep -Fq 'git pull origin main --rebase || echo' .github/workflows/update-domain-list.yml; then
    fail "update-domain-list.yml must fail when the rebase fails"
fi

if command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' >/dev/null 2>&1; then
    python3 - "$ROOT_DIR" <<'PY'
from pathlib import Path
import sys
import yaml

root = Path(sys.argv[1])
for path in sorted((root / ".github" / "workflows").glob("*.yml")):
    with path.open("r", encoding="utf-8") as stream:
        data = yaml.safe_load(stream)
    if not isinstance(data, dict):
        raise SystemExit(f"ERROR: {path.name} is not a YAML mapping")
    concurrency = data.get("concurrency")
    if not isinstance(concurrency, dict):
        raise SystemExit(f"ERROR: {path.name} has no workflow-level concurrency mapping")
    if concurrency.get("group") != "repository-main-writer":
        raise SystemExit(f"ERROR: {path.name} has an unexpected concurrency group")
    if concurrency.get("cancel-in-progress") is not False:
        raise SystemExit(f"ERROR: {path.name} must not cancel an in-progress main writer")
PY
else
    printf 'WARN: PyYAML is unavailable; only workflow text checks were performed\n'
fi

# The image and default configuration must not reference the removed UI.
if grep -RInE 'plugin[[:space:]]+smartdns_ui\.so|smartdns-ui\.|martdns-ui\.|--with-ui|:6080' \
    Dockerfile smartdns .github/workflows compose.yaml >/dev/null 2>&1; then
    grep -RInE 'plugin[[:space:]]+smartdns_ui\.so|smartdns-ui\.|martdns-ui\.|--with-ui|:6080' \
        Dockerfile smartdns .github/workflows compose.yaml >&2 || true
    fail "removed Web UI references are still present"
fi

conf=smartdns/smartdns.conf
grep -Eq '^[[:space:]]*log-level[[:space:]]+warn$' "$conf" || fail "log-level must be warn"
grep -Eq '^[[:space:]]*audit-file-mode[[:space:]]+644$' "$conf" || fail "audit-file-mode is not configured"
[ "$(grep -cE '^[[:space:]]*log-file-mode[[:space:]]+' "$conf")" -eq 1 ] || fail "log-file-mode must be configured exactly once"
grep -Eq '^[[:space:]]*cache-persist[[:space:]]+yes$' "$conf" || fail "persistent cache is not enabled"
grep -Fqx 'cache-file /var/lib/smartdns/smartdns.cache' "$conf" || fail "cache file is not on the persistent volume"
grep -Fqx 'cache-checkpoint-time 86400' "$conf" || fail "cache checkpoint time is not configured"
grep -Fqx 'domain-set -name proxy-domain-list -type list -file /etc/smartdns/proxy-domain-list.conf' "$conf" || fail "proxy domain set is not enabled"
grep -Fqx 'domain-set -name direct-domain-list -type list -file /etc/smartdns/direct-domain-list.conf' "$conf" || fail "direct domain set is not enabled"
grep -Fqx 'domain-rules /domain-set:proxy-domain-list/ -nameserver public -speed-check-mode none -address #6 -no-cache' "$conf" || fail "proxy domain routing rule is missing or changed"
grep -Fqx 'domain-rules /domain-set:direct-domain-list/ -nameserver private' "$conf" || fail "direct domain routing rule is missing"

validate_domain_list() {
    file="$1"
    label="$2"
    minimum="$3"
    require_dot="${4:-yes}"
    count="$(wc -l < "$file")"
    invalid=""

    [ -s "$file" ] || fail "$label is empty"
    [ "$count" -ge "$minimum" ] || fail "$label has only $count entries; expected at least $minimum"

    invalid="$(grep -nEv '^[A-Za-z0-9._-]+$' "$file" || true)"
    if [ -n "$invalid" ]; then
        printf '%s\n' "$invalid" | sed -n '1,10p' >&2
        fail "$label contains unsafe entries"
    fi

    if [ "$require_dot" = "yes" ]; then
        invalid="$(grep -nEv '\.' "$file" || true)"
        if [ -n "$invalid" ]; then
            printf '%s\n' "$invalid" | sed -n '1,10p' >&2
            fail "$label contains entries without a dot"
        fi
    fi

    invalid="$(grep -nE '^([0-9]{1,3}\.){3}[0-9]{1,3}$' "$file" || true)"
    if [ -n "$invalid" ]; then
        printf '%s\n' "$invalid" | sed -n '1,10p' >&2
        fail "$label contains raw IP addresses"
    fi

    invalid="$(grep -nE '^\.|\.$|\.\.' "$file" || true)"
    if [ -n "$invalid" ]; then
        printf '%s\n' "$invalid" | sed -n '1,10p' >&2
        fail "$label contains malformed domain entries"
    fi

    [ "$(sort "$file" | uniq -d | wc -l)" -eq 0 ] || fail "$label contains duplicate entries"

    if ! awk 'length($0) > 253 { print FNR ": entry is longer than 253 characters" > "/dev/stderr"; bad=1 } END { exit bad }' "$file"; then
        fail "$label contains an overlong entry"
    fi

    printf 'OK: %s (%s entries)\n' "$label" "$count"
}

validate_domain_list smartdns/direct-domain-list.conf "direct domain list" 50000 no
validate_domain_list smartdns/proxy-domain-list.conf "proxy domain list" 1000 yes

# Basic Compose contract checks in addition to YAML parsing.
grep -Fq 'docker.io/xlousp/smartdns:latest' compose.yaml || fail "compose image is not the published image"
grep -Fq 'nslookup overbridgenet.com 127.0.0.1' compose.yaml || fail "compose healthcheck is missing"
grep -Fq '53:53/udp' compose.yaml || fail "compose UDP DNS port is missing"
grep -Fq '53:53/tcp' compose.yaml || fail "compose TCP DNS port is missing"

printf 'All static checks passed.\n'
