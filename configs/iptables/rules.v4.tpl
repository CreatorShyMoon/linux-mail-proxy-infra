*filter
:INPUT DROP [0:0]
:FORWARD DROP [0:0]
:OUTPUT ACCEPT [0:0]

-A INPUT -i lo -j ACCEPT
-A INPUT -m conntrack --ctstate INVALID -j DROP
-A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

# ICMP (rate-limited ping)
-A INPUT -p icmp --icmp-type echo-request -m limit --limit 5/sec --limit-burst 10 -j ACCEPT

# SSH
-A INPUT -p tcp --dport 22 -m conntrack --ctstate NEW -j ACCEPT

# DNS (BIND 9)
-A INPUT -p udp --dport 53 -j ACCEPT
-A INPUT -p tcp --dport 53 -j ACCEPT

# Webmail & ACME
-A INPUT -p tcp --dport 80 -j ACCEPT
-A INPUT -p tcp --dport 443 -j ACCEPT

# Transit proxies (Squid HTTPS + Dante SOCKS5)
-A INPUT -p tcp --dport 3129 -j ACCEPT
-A INPUT -p tcp --dport 1080 -j ACCEPT

# Mail services (SMTP, SMTPS, Submission, IMAPS)
-A INPUT -p tcp --dport 25 -j ACCEPT
-A INPUT -p tcp --dport 465 -j ACCEPT
-A INPUT -p tcp --dport 587 -j ACCEPT
-A INPUT -p tcp --dport 993 -j ACCEPT

# Log and drop everything else (LDAP, RADIUS, PostgreSQL, SNMP, 3128 remain localhost-only)
-A INPUT -m limit --limit 5/min --limit-burst 10 -j LOG --log-prefix "IPT_DROP: " --log-level 4
-A INPUT -j DROP
COMMIT
