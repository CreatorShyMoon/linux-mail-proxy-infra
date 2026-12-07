#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(dirname "$0")/common.sh"

echo "=== 1. Installing base packages ==="
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    bind9 bind9utils dnsutils iptables-persistent netfilter-persistent \
    rsyslog snmpd snmp curl fail2ban net-tools ldap-utils

echo "=== 2. Hardening SSH ==="
cat <<'EOF' > /etc/ssh/sshd_config.d/99-infra-hardening.conf
PermitRootLogin prohibit-password
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
X11Forwarding no
AllowTcpForwarding yes
EOF
sshd -t
systemctl reload ssh

echo "=== 3. Configuring fail2ban ==="
cat <<'EOF' > /etc/fail2ban/jail.local
[DEFAULT]
bantime = 1h
findtime = 10m
maxretry = 5
backend = systemd
banaction = iptables-multiport

[sshd]
enabled = true
port = ssh
EOF
systemctl enable --now fail2ban

echo "=== 4. Configuring rsyslog filters & logrotate ==="
cp "${REPO_ROOT}/configs/rsyslog/10-infra-filters.conf" /etc/rsyslog.d/10-infra-filters.conf
cat <<'EOF' > /etc/logrotate.d/infra-stand
/var/log/tz-*.log {
    daily
    missingok
    rotate 7
    compress
    delaycompress
    notifempty
    create 0640 syslog adm
    sharedscripts
    postrotate
        /usr/lib/rsyslog/rsyslog-rotate || true
    endscript
}
EOF
rsyslogd -N1
systemctl restart rsyslog

echo "=== 5. Configuring snmpd (localhost only) ==="
render_template "${REPO_ROOT}/configs/snmp/snmpd.conf.tpl" /etc/snmp/snmpd.conf
systemctl enable --now snmpd
systemctl restart snmpd

echo "=== 6. Configuring systemd-resolved & BIND 9 ==="
mkdir -p /etc/systemd/resolved.conf.d /etc/bind/zones
cat <<'EOF' > /etc/systemd/resolved.conf.d/bind9.conf
[Resolve]
DNS=127.0.0.1
DNSStubListener=no
EOF
ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
systemctl restart systemd-resolved

render_template "${REPO_ROOT}/configs/bind/named.conf.options.tpl" /etc/bind/named.conf.options
render_template "${REPO_ROOT}/configs/bind/db.example.com.tpl" "/etc/bind/zones/db.${DOMAIN}"

cat <<EOF > /etc/bind/named.conf.local
zone "${DOMAIN}" {
    type master;
    file "/etc/bind/zones/db.${DOMAIN}";
    allow-query { any; };
    allow-transfer { ${SLAVE_NS_IP}; };
    also-notify { ${SLAVE_NS_IP}; };
    notify yes;
};
EOF
chown -R root:bind /etc/bind/zones
named-checkconf
named-checkzone "${DOMAIN}" "/etc/bind/zones/db.${DOMAIN}"
systemctl enable --now named
systemctl restart named

echo "=== 7. Applying iptables & ip6tables ==="
render_template "${REPO_ROOT}/configs/iptables/rules.v4.tpl" /etc/iptables/rules.v4
render_template "${REPO_ROOT}/configs/iptables/rules.v6.tpl" /etc/iptables/rules.v6
iptables-restore < /etc/iptables/rules.v4
ip6tables-restore < /etc/iptables/rules.v6
systemctl restart fail2ban

echo "=== Stage 01 complete ==="
