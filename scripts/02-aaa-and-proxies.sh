#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(dirname "$0")/common.sh"

echo "=== 1. Installing OpenLDAP, FreeRADIUS, Squid & Dante ==="
debconf-set-selections <<< "slapd slapd/no_configuration boolean false"
debconf-set-selections <<< "slapd slapd/domain string ${DOMAIN}"
debconf-set-selections <<< "slapd shared/organization string Infrastructure"
debconf-set-selections <<< "slapd slapd/password1 password ${LDAP_ADMIN_PASS}"
debconf-set-selections <<< "slapd slapd/password2 password ${LDAP_ADMIN_PASS}"
debconf-set-selections <<< "slapd slapd/backend select MDB"

DEBIAN_FRONTEND=noninteractive apt-get install -y \
    slapd freeradius freeradius-utils squid dante-server libpam-radius-auth

echo "=== 2. Binding OpenLDAP to localhost & seeding user ==="
sed -i 's|^SLAPD_SERVICES=.*|SLAPD_SERVICES="ldap://127.0.0.1:389/ ldapi:///"|' /etc/default/slapd
systemctl enable --now slapd
systemctl restart slapd

USER_HASH=$(slappasswd -s "${MAIL_USER_PASS}")
cat <<EOF > /tmp/init-people.ldif
dn: ou=People,${BASE_DN}
objectClass: organizationalUnit
ou: People

dn: uid=${MAIL_USER},ou=People,${BASE_DN}
objectClass: inetOrgPerson
objectClass: organizationalPerson
objectClass: person
objectClass: top
uid: ${MAIL_USER}
cn: ${MAIL_USER}
sn: User
mail: ${MAIL_USER}@${DOMAIN}
userPassword: ${USER_HASH}
EOF
ldapadd -x -D "cn=admin,${BASE_DN}" -w "${LDAP_ADMIN_PASS}" -c -f /tmp/init-people.ldif || true
rm -f /tmp/init-people.ldif

echo "=== 3. Configuring FreeRADIUS (for SOCKS5) ==="
cat <<EOF > /etc/freeradius/3.0/clients.conf
client localhost {
    ipaddr = 127.0.0.1
    proto = *
    secret = ${RADIUS_SECRET}
    require_message_authenticator = no
    nas_type = other
}
EOF
chown freerad:freerad /etc/freeradius/3.0/clients.conf
chmod 0640 /etc/freeradius/3.0/clients.conf

cat <<EOF > /etc/freeradius/3.0/mods-config/files/authorize
${MAIL_USER} Cleartext-Password := "${MAIL_USER_PASS}"
EOF
chown freerad:freerad /etc/freeradius/3.0/mods-config/files/authorize
chmod 0640 /etc/freeradius/3.0/mods-config/files/authorize

freeradius -XC >/dev/null
systemctl enable --now freeradius
systemctl restart freeradius

echo "=== 4. Configuring Dante SOCKS5 -> FreeRADIUS ==="
cat <<EOF > /etc/pam_radius_auth.conf
127.0.0.1:1812 ${RADIUS_SECRET} 5
EOF
chmod 0600 /etc/pam_radius_auth.conf

cat <<'EOF' > /etc/pam.d/sockd
auth    required pam_radius_auth.so
account required pam_permit.so
EOF

render_template "${REPO_ROOT}/configs/dante/danted.conf.tpl" /etc/danted.conf
danted -V
systemctl enable --now danted
systemctl restart danted

echo "=== 5. Configuring Squid -> OpenLDAP (with snakeoil placeholder until Stage 03 TLS) ==="
mkdir -p /etc/squid/certs
if [ ! -f /etc/squid/certs/fullchain.pem ]; then
    cp /etc/ssl/certs/ssl-cert-snakeoil.pem /etc/squid/certs/fullchain.pem
    cp /etc/ssl/private/ssl-cert-snakeoil.key /etc/squid/certs/privkey.pem
    chown root:proxy /etc/squid/certs/fullchain.pem /etc/squid/certs/privkey.pem
    chmod 0640 /etc/squid/certs/fullchain.pem /etc/squid/certs/privkey.pem
fi
render_template "${REPO_ROOT}/configs/squid/squid.conf.tpl" /etc/squid/squid.conf
squid -k parse
systemctl enable --now squid
systemctl restart squid

echo "=== Stage 02 complete ==="
