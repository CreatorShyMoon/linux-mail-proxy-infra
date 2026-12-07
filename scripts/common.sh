#!/usr/bin/env bash
# Shared helper functions for loading .env and rendering config templates.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${REPO_ROOT}/.env"

if [ ! -f "${ENV_FILE}" ]; then
    echo "ERROR: ${ENV_FILE} not found. Copy .env.example to .env and fill it out." >&2
    exit 1
fi

set -a
# shellcheck source=/dev/null
source "${ENV_FILE}"
set +a

# Compute LDAP Base DN from DOMAIN (e.g. example.com -> dc=example,dc=com)
BASE_DN="dc=${DOMAIN//./,dc=}"

render_template() {
    local src="$1"
    local dst="$2"
    local cert_file="${3:-}"
    local key_file="${4:-}"
    local webroot="${5:-}"

    python3 - "$src" "$dst" "$DOMAIN" "$BASE_DN" "$VPS_IP" "$SLAVE_NS_HOST" "$SNMP_COMMUNITY" "$cert_file" "$key_file" "$webroot" <<'PYEOF'
import sys

src, dst, domain, base_dn, vps_ip, slave_ns, snmp_comm, cert_file, key_file, webroot = sys.argv[1:11]
with open(src, "r", encoding="utf-8") as f:
    content = f.read()

replacements = {
    "__DOMAIN__": domain,
    "__BASE_DN__": base_dn,
    "__VPS_IP__": vps_ip,
    "__SLAVE_NS_HOST__": slave_ns,
    "__SNMP_COMMUNITY__": snmp_comm,
    "__CERT_FILE__": cert_file,
    "__KEY_FILE__": key_file,
    "__WEBROOT__": webroot,
}
for k, v in replacements.items():
    content = content.replace(k, v)

with open(dst, "w", encoding="utf-8") as f:
    f.write(content)
PYEOF
}
