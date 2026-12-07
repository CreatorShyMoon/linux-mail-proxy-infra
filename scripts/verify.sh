#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(dirname "$0")/common.sh"

echo "=== 1. Services ==="
for s in named slapd freeradius squid danted postfix dovecot nginx php8.5-fpm postgresql rsyslog snmpd fail2ban netfilter-persistent; do
    printf "%-22s %s\n" "${s}:" "$(systemctl is-active "${s}")"
done

echo "=== 2. DNS ==="
dig @127.0.0.1 "${DOMAIN}" MX +short

echo "=== 3. OpenLDAP & Squid auth ==="
ldapsearch -x -H ldap://127.0.0.1 -b "ou=People,${BASE_DN}" "(uid=${MAIL_USER})" uid mail | grep -E '^(uid|mail):'
printf "%s %s\n" "${MAIL_USER}" "${MAIL_USER_PASS}" | /usr/lib/squid/basic_ldap_auth -b "ou=People,${BASE_DN}" -u uid -h 127.0.0.1

echo "=== 4. FreeRADIUS ==="
radtest "${MAIL_USER}" "${MAIL_USER_PASS}" 127.0.0.1 0 "${RADIUS_SECRET}" | grep -E "Access-Accept|Access-Reject"

echo "=== 5. Postfix & Dovecot LDAP ==="
postmap -q "${MAIL_USER}@${DOMAIN}" ldap:/etc/postfix/ldap-vmailbox.cf
doveadm auth test "${MAIL_USER}@${DOMAIN}" "${MAIL_USER_PASS}" | head -n 1

echo "=== 6. SNMP & Firewall ==="
snmpget -v2c -c "${SNMP_COMMUNITY}" 127.0.0.1 .1.3.6.1.2.1.1.5.0
iptables -S INPUT | head -n 5
fail2ban-client status
