#!/bin/sh
set -eu

DEFAULT_CONF_DIR="${SMARTDNS_DEFAULT_CONF_DIR:-/usr/share/smartdns/defaults}"
CONF_DIR="${SMARTDNS_CONF_DIR:-/etc/smartdns}"
CONF_FILE="${CONF_DIR}/smartdns.conf"

log() {
    printf '[smartdns-entrypoint] %s\n' "$*"
}

mkdir -p "$CONF_DIR" /var/lib/smartdns /var/log/smartdns

# A bind mount over /etc/smartdns hides the defaults baked into the image.
# Seed only missing files so user-provided configuration is never overwritten.
for file in smartdns.conf hosts.conf direct-domain-list.conf proxy-domain-list.conf; do
    source_file="${DEFAULT_CONF_DIR}/${file}"
    target_file="${CONF_DIR}/${file}"

    if [ -f "$source_file" ] && [ ! -e "$target_file" ]; then
        log "initializing ${target_file}"
        cp "$source_file" "$target_file"
    fi
done

if [ ! -f "$CONF_FILE" ]; then
    log "configuration file not found: ${CONF_FILE}"
    exit 1
fi

if grep -Eq '^[[:space:]]*(plugin[[:space:]]+.*smartdns_ui\.so([[:space:]]|$)|smartdns-ui\.|martdns-ui\.)' "$CONF_FILE"; then
    log "Web UI is no longer supported, but UI settings were found in ${CONF_FILE}"
    log "remove plugin smartdns_ui.so and smartdns-ui.*/martdns-ui.* lines, then restart"
    exit 1
fi

exec "$@"
