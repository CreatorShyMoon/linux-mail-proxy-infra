http_port 127.0.0.1:3128
https_port 3129 tls-cert=/etc/squid/certs/fullchain.pem tls-key=/etc/squid/certs/privkey.pem

cache_mem 16 MB
maximum_object_size_in_memory 64 KB
cache deny all
workers 1

access_log daemon:/var/log/squid/access.log squid
access_log syslog:daemon.info squid

# OpenLDAP authentication
auth_param basic program /usr/lib/squid/basic_ldap_auth -b "ou=People,__BASE_DN__" -u uid -h 127.0.0.1
auth_param basic children 3 startup=1 idle=1
auth_param basic realm Transit Proxy
auth_param basic credentialsttl 15 minutes

acl auth_users proxy_auth REQUIRED
acl SSL_ports port 443
acl Safe_ports port 80
acl Safe_ports port 443
acl CONNECT method CONNECT
acl local_net dst 127.0.0.0/8 ::1/128 169.254.0.0/16 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16

http_access deny !Safe_ports
http_access deny CONNECT !SSL_ports
http_access deny local_net
http_access allow auth_users
http_access deny all

forwarded_for delete
via off
dns_nameservers 127.0.0.1
