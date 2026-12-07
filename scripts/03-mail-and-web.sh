#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(dirname "$0")/common.sh"

echo "=== 1. Installing Web, DB, Mail & ACME packages ==="
debconf-set-selections <<< "postfix postfix/main_mailer_type string Internet Site"
debconf-set-selections <<< "postfix postfix/mailname string mail.${DOMAIN}"

DEBIAN_FRONTEND=noninteractive apt-get install -y nginx php-fpm postgresql lego
DEBIAN_FRONTEND=noninteractive apt-get install -y \
    roundcube-pgsql roundcube postfix postfix-ldap dovecot-imapd dovecot-lmtpd dovecot-ldap

echo "=== 2. Low-RAM tuning for PostgreSQL 18 & PHP 8.5-FPM ==="
mkdir -p /etc/postgresql/18/main/conf.d
cat <<'EOF' > /etc/postgresql/18/main/conf.d/99-lowram.conf
shared_buffers = 32MB
work_mem = 2MB
maintenance_work_mem = 16MB
max_connections = 20
EOF
systemctl restart postgresql

cat <<'EOF' > /etc/php/8.5/fpm/pool.d/zz-lowram.conf
[www]
pm = ondemand
pm.max_children = 3
pm.process_idle_timeout = 10s
pm.max_requests = 200
EOF
systemctl restart php8.5-fpm

echo "=== 3. Issuing Let's Encrypt TLS certificate via lego ==="
mkdir -p /var/www/html/.well-known/acme-challenge
rm -f /etc/nginx/sites-enabled/default

cat <<EOF > /etc/nginx/sites-available/webmail
server {
    listen 80;
    listen [::]:80;
    server_name ${DOMAIN} mail.${DOMAIN} webmail.${DOMAIN} proxy.${DOMAIN};
    location ^~ /.well-known/acme-challenge/ { root /var/www/html; allow all; }
    location / { return 404; }
}
EOF
ln -sf /etc/nginx/sites-available/webmail /etc/nginx/sites-enabled/webmail
nginx -t && systemctl enable --now nginx && systemctl reload nginx

lego --email="admin@${DOMAIN}" --accept-tos --path="/etc/lego" \
    --http --http.webroot="/var/www/html" \
    -d "${DOMAIN}" -d "mail.${DOMAIN}" -d "webmail.${DOMAIN}" -d "proxy.${DOMAIN}" run

CERT_FILE="/etc/lego/certificates/${DOMAIN}.crt"
KEY_FILE="/etc/lego/certificates/${DOMAIN}.key"

mkdir -p /etc/lego/hooks
cat <<EOF > /etc/lego/hooks/deploy.sh
#!/usr/bin/env bash
cp "${CERT_FILE}" /etc/squid/certs/fullchain.pem
cp "${KEY_FILE}" /etc/squid/certs/privkey.pem
chown root:proxy /etc/squid/certs/fullchain.pem /etc/squid/certs/privkey.pem
chmod 0640 /etc/squid/certs/fullchain.pem /etc/squid/certs/privkey.pem
systemctl reload nginx dovecot postfix squid || true
EOF
chmod +x /etc/lego/hooks/deploy.sh
/etc/lego/hooks/deploy.sh

echo "=== 4. Configuring Nginx HTTPS & Roundcube (PHP 8.5 guard + LDAP addressbook) ==="
WEBROOT="/var/lib/roundcube/public_html"
[ -f "${WEBROOT}/index.php" ] || WEBROOT="/var/lib/roundcube"

render_template "${REPO_ROOT}/configs/nginx/webmail.conf.tpl" /etc/nginx/sites-available/webmail \
    "${CERT_FILE}" "${KEY_FILE}" "${WEBROOT}"
nginx -t && systemctl reload nginx

# Guard array_first() for PHP 8.5 compatibility in Roundcube 1.6
python3 - <<'PYEOF'
p = "/usr/share/roundcube/program/lib/Roundcube/bootstrap.php"
s = open(p, encoding="utf-8").read()
target = """function array_first($array)
{
    if (is_array($array)) {
        reset($array);
        foreach ($array as $element) {
            return $element;
        }
    }
}"""
if "if (!function_exists('array_first'))" not in s and target in s:
    open(p, "w", encoding="utf-8").write(s.replace(target, f"if (!function_exists('array_first')) {{\n{target}\n}}"))
PYEOF

sed -i "s|\$config\['imap_host'\].*|\$config['imap_host'] = ['ssl://mail.${DOMAIN}:993'];|" /etc/roundcube/config.inc.php
sed -i "s|\$config\['smtp_host'\].*|\$config['smtp_host'] = 'tls://mail.${DOMAIN}:587';|" /etc/roundcube/config.inc.php
if ! grep -q "ldap_public" /etc/roundcube/config.inc.php; then
    cat <<EOF >> /etc/roundcube/config.inc.php
\$config['mail_domain'] = '${DOMAIN}';
\$config['product_name'] = 'Webmail';
\$config['ldap_public']['directory'] = [
    'name'          => 'Directory LDAP',
    'hosts'         => ['127.0.0.1'],
    'port'          => 389,
    'use_tls'       => false,
    'user_specific' => false,
    'base_dn'       => 'ou=People,${BASE_DN}',
    'search_fields' => ['mail', 'cn', 'uid'],
    'name_field'    => 'cn',
    'email_field'   => 'mail',
    'scope'         => 'sub',
    'filter'        => '(objectClass=inetOrgPerson)',
];
\$config['autocomplete_addressbooks'] = ['sql', 'directory'];
EOF
fi

echo "=== 5. Configuring Dovecot 2.4 -> OpenLDAP ==="
getent group vmail >/dev/null || groupadd -g 5000 vmail
id -u vmail >/dev/null 2>&1 || useradd -g vmail -u 5000 vmail -d /var/mail/vhosts -m -s /usr/sbin/nologin
mkdir -p "/var/mail/vhosts/${DOMAIN}/${MAIL_USER}/Maildir"
chown -R vmail:vmail /var/mail/vhosts && chmod -R 770 /var/mail/vhosts

sed -i 's|^!include auth-system.conf.ext|#!include auth-system.conf.ext|' /etc/dovecot/conf.d/10-auth.conf
sed -i 's|^#!include auth-ldap.conf.ext|!include auth-ldap.conf.ext|' /etc/dovecot/conf.d/10-auth.conf
grep -q '^!include auth-ldap.conf.ext' /etc/dovecot/conf.d/10-auth.conf || echo '!include auth-ldap.conf.ext' >> /etc/dovecot/conf.d/10-auth.conf
sed -i 's#auth_username_format = .*#auth_username_format = %{user | lower}#' /etc/dovecot/conf.d/20-lmtp.conf

render_template "${REPO_ROOT}/configs/dovecot/auth-ldap.conf.ext.tpl" /etc/dovecot/conf.d/auth-ldap.conf.ext
render_template "${REPO_ROOT}/configs/dovecot/local.conf.tpl" /etc/dovecot/local.conf "${CERT_FILE}" "${KEY_FILE}"
doveconf -n >/dev/null
systemctl enable --now dovecot && systemctl restart dovecot

echo "=== 6. Configuring Postfix -> OpenLDAP (+ optional SMTP relayhost) ==="
render_template "${REPO_ROOT}/configs/postfix/ldap-vmailbox.cf.tpl" /etc/postfix/ldap-vmailbox.cf
chown root:postfix /etc/postfix/ldap-vmailbox.cf && chmod 0640 /etc/postfix/ldap-vmailbox.cf

cat <<EOF > /etc/postfix/virtual
postmaster@${DOMAIN} ${MAIL_USER}@${DOMAIN}
admin@${DOMAIN} ${MAIL_USER}@${DOMAIN}
EOF
postmap /etc/postfix/virtual

postconf -e "myhostname = mail.${DOMAIN}"
postconf -e "mydomain = ${DOMAIN}"
postconf -e "myorigin = \$mydomain"
postconf -e "mydestination = localhost"
postconf -e "inet_interfaces = all"
postconf -e "inet_protocols = ipv4"
postconf -e "virtual_mailbox_domains = ${DOMAIN}"
postconf -e "virtual_mailbox_maps = ldap:/etc/postfix/ldap-vmailbox.cf"
postconf -e "virtual_alias_maps = hash:/etc/postfix/virtual"
postconf -e "virtual_transport = lmtp:unix:private/dovecot-lmtp"
postconf -e "smtpd_sasl_type = dovecot"
postconf -e "smtpd_sasl_path = private/auth"
postconf -e "smtpd_sasl_auth_enable = yes"
postconf -e "smtpd_sasl_security_options = noanonymous"
postconf -e "smtpd_tls_cert_file = ${CERT_FILE}"
postconf -e "smtpd_tls_key_file = ${KEY_FILE}"
postconf -e "smtpd_tls_security_level = may"
postconf -e "smtp_tls_security_level = may"
postconf -e "smtpd_tls_auth_only = yes"
postconf -e "smtpd_relay_restrictions = permit_mynetworks, permit_sasl_authenticated, reject_unauth_destination"
postconf -e "smtpd_recipient_restrictions = permit_mynetworks, permit_sasl_authenticated, reject_unauth_destination"
postconf -e "disable_vrfy_command = yes"
postconf -e "smtpd_helo_required = yes"

if [ -n "${SMTP_RELAY_HOST:-}" ]; then
    echo "[${SMTP_RELAY_HOST}]:${SMTP_RELAY_PORT} ${SMTP_RELAY_USER}:${SMTP_RELAY_PASS}" > /etc/postfix/sasl_passwd
    chmod 0600 /etc/postfix/sasl_passwd
    postmap /etc/postfix/sasl_passwd
    chmod 0600 /etc/postfix/sasl_passwd.db
    postconf -e "relayhost = [${SMTP_RELAY_HOST}]:${SMTP_RELAY_PORT}"
    postconf -e "smtp_sasl_auth_enable = yes"
    postconf -e "smtp_sasl_password_maps = hash:/etc/postfix/sasl_passwd"
    postconf -e "smtp_sasl_security_options = noanonymous"
    postconf -e "smtp_tls_security_level = encrypt"
fi

postconf -M submission/inet="submission inet n - y - - smtpd"
postconf -P "submission/inet/syslog_name=postfix/submission"
postconf -P "submission/inet/smtpd_tls_security_level=encrypt"
postconf -P "submission/inet/smtpd_sasl_auth_enable=yes"
postconf -P "submission/inet/smtpd_client_restrictions=permit_sasl_authenticated,reject"

postconf -M smtps/inet="smtps inet n - y - - smtpd"
postconf -P "smtps/inet/syslog_name=postfix/smtps"
postconf -P "smtps/inet/smtpd_tls_wrappermode=yes"
postconf -P "smtps/inet/smtpd_sasl_auth_enable=yes"
postconf -P "smtps/inet/smtpd_client_restrictions=permit_sasl_authenticated,reject"

postfix check
systemctl enable --now postfix && systemctl restart postfix

echo "=== 7. Updating fail2ban jails ==="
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

[postfix]
enabled = true
port = smtp,465,587

[postfix-sasl]
enabled = true
port = smtp,465,587

[dovecot]
enabled = true
port = imap,imaps,submission,465,587
EOF
systemctl restart fail2ban

echo "=== Stage 03 complete ==="
