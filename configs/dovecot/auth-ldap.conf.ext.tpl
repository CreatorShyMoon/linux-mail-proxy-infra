ldap_uris = ldap://127.0.0.1
ldap_base = ou=People,__BASE_DN__

passdb ldap {
  ldap_filter = (&(objectClass=inetOrgPerson)(mail=%{user | lower}))
  ldap_bind = yes
}

userdb ldap {
  ldap_filter = (&(objectClass=inetOrgPerson)(mail=%{user | lower}))
  fields {
    uid = vmail
    gid = vmail
    home = /var/mail/vhosts/__DOMAIN__/%{ldap:uid}
  }
}
