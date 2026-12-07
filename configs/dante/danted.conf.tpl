logoutput: syslog
internal: __VPS_IP__ port = 1080
external: __VPS_IP__

socksmethod: pam.username
clientmethod: none

user.privileged: root
user.unprivileged: nobody

client pass {
    from: 0.0.0.0/0 to: 0.0.0.0/0
    log: connect disconnect error
}

# Prevent SSRF against localhost, RFC1918 & cloud metadata
socks block {
    from: 0.0.0.0/0 to: 127.0.0.0/8
    log: connect error
}
socks block {
    from: 0.0.0.0/0 to: 10.0.0.0/8
    log: connect error
}
socks block {
    from: 0.0.0.0/0 to: 172.16.0.0/12
    log: connect error
}
socks block {
    from: 0.0.0.0/0 to: 192.168.0.0/16
    log: connect error
}
socks block {
    from: 0.0.0.0/0 to: 169.254.0.0/16
    log: connect error
}

# Prevent SSH & outbound SMTP bounce abuse
socks block {
    from: 0.0.0.0/0 to: 0.0.0.0/0 port = 22
    log: connect error
}
socks block {
    from: 0.0.0.0/0 to: 0.0.0.0/0 port = 25
    log: connect error
}

socks pass {
    from: 0.0.0.0/0 to: 0.0.0.0/0
    command: connect udpassociate
    socksmethod: pam.username
    log: connect disconnect error
}
