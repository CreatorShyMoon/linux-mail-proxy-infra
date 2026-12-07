# Linux Mail, DNS & Proxy Infrastructure Lab (Ubuntu 26.04 LTS)

Производственный учебный стек сетевых сервисов на базе одного VPS (`1 vCPU`, `512 MB RAM` + `1 GB swap`, `Ubuntu 26.04 LTS`), развёрнутый с нуля с упором на изоляцию сервисов, разделение AAA-аутентификации и низкое потребление памяти.

## Архитектура

```mermaid
flowchart LR
    Client["Клиент (Browser / Mail Client / CLI)"]

    subgraph Edge["Внешний периметр (iptables INPUT DROP)"]
        DNS["BIND 9 (:53)<br/>Master DNS + AXFR"]
        Squid["Squid (:3129 HTTPS)<br/>Transit HTTP/HTTPS Proxy"]
        Dante["Dante (:1080 SOCKS5)<br/>Transit SOCKS5 Proxy"]
        Nginx["Nginx (:80 / :443)<br/>Roundcube Webmail"]
        Postfix["Postfix (:25 / :465 / :587)<br/>MTA + Submission"]
        Dovecot["Dovecot 2.4 (:993 IMAPS)<br/>IMAP + LMTP"]
    end

    subgraph Internal["Локальный контур (127.0.0.1 only)"]
        LDAP["OpenLDAP (:389)<br/>dc=example,dc=com"]
        RADIUS["FreeRADIUS (:1812)<br/>AAA для SOCKS5"]
        PG["PostgreSQL 18 (:5432)<br/>БД Roundcube"]
        SNMP["snmpd (:161)<br/>Локальный мониторинг"]
        Rsyslog["rsyslogd<br/>Фильтры логов + logrotate"]
    end

    Client -->|DNS| DNS
    Client -->|HTTPS Proxy| Squid
    Client -->|SOCKS5 Proxy| Dante
    Client -->|HTTPS| Nginx
    Client -->|IMAPS / Submission| Dovecot
    Client -->|Submission| Postfix

    Squid -->|basic_ldap_auth| LDAP
    Postfix -->|virtual_mailbox_maps / SASL| LDAP
    Dovecot -->|passdb / userdb ldap| LDAP
    Nginx -->|PHP-FPM| PG
    Nginx -->|IMAP / SMTP| Dovecot
    Dante -->|pam_radius_auth| RADIUS
```

## Ключевые компоненты

- **DNS (`BIND 9`):** авторитетная зона домена (`A`, `MX`, `SPF`, `DMARC`), репликация на Secondary DNS (AXFR), рекурсия закрыта строго на `127.0.0.1` / `::1` (защита от DNS amplification).
- **Разделённая аутентификация (AAA):**
  - **`OpenLDAP` (`slapd`, `127.0.0.1:389`):** единый каталог для `Squid`, `Postfix`, `Dovecot` и корпоративной адресной книги `Roundcube`.
  - **`FreeRADIUS` (`127.0.0.1:1812`):** выделенная аутентификация для `Dante SOCKS5` через `pam_radius_auth`.
- **Прокси для транзитного трафика:**
  - **`Squid` (`https_port 3129`):** зашифрованный HTTPS-прокси поверх сертификатов Let's Encrypt (`lego`), `http_port 127.0.0.1:3128` только для SSH-туннеля.
  - **`Dante` (`:1080`):** SOCKS5-прокси с блокировкой приватных сетей (`RFC1918`, `127.0.0.0/8`, `169.254.0.0/16`) и служебных портов (`22`, `25`) для предотвращения SSRF и релей-абуза.
- **Почтовый стек:**
  - **`Postfix` + `Dovecot 2.4`:** виртуальные почтовые ящики (Maildir) с привязкой к LDAP, доставка через `LMTP`, TLS (Let's Encrypt), запрет open relay, поддержка опционального `relayhost` на порту `587` (для VPS с заблокированным исходящим портом `25`).
  - **`Roundcube` (`Nginx` + `PHP 8.5-FPM` + `PostgreSQL 18`):** веб-клиент с адресной книгой OpenLDAP и низкопамятевым тюнингом.
- **Безопасность, логи и мониторинг:**
  - `iptables` / `ip6tables` (`INPUT DROP`, сохранение через `netfilter-persistent`), key-only `SSH`, `fail2ban` (4 джейла: `sshd`, `postfix`, `postfix-sasl`, `dovecot`).
  - Фильтры `rsyslogd` (`/var/log/tz-{firewall,ssh,bind9,proxy,auth,mail}.log`) + `logrotate`.
  - `snmpd` на `127.0.0.1` + проверки через `snmpget`.

## Структура репозитория

- `scripts/01-base-hardening.sh` — SSH, `fail2ban`, фильтры `rsyslogd`, `snmpd`, `BIND 9`, `iptables`/`ip6tables`
- `scripts/02-aaa-and-proxies.sh` — `OpenLDAP`, `FreeRADIUS`, `Squid` (`basic_ldap_auth`), `Dante SOCKS5` (`pam_radius_auth`)
- `scripts/03-mail-and-web.sh` — `PostgreSQL`, `PHP-FPM`, `Nginx`, `lego` (Let's Encrypt), `Roundcube`, `Dovecot 2.4`, `Postfix`
- `scripts/verify.sh` — комплексная самопроверка сервисов, DNS, LDAP, RADIUS, SNMP и портов
- `configs/` — шаблоны конфигураций сервисов

## Быстрый старт (на чистой Ubuntu 26.04)

1. Скопируйте `.env.example` в `.env` и заполните своими значениями:
   ```bash
   cp .env.example .env
   chmod 600 .env
   ```
2. Запускайте этапы по очереди от `root`:
   ```bash
   bash scripts/01-base-hardening.sh
   bash scripts/02-aaa-and-proxies.sh
   bash scripts/03-mail-and-web.sh
   bash scripts/verify.sh
   ```

## Примеры проверки

```bash
# DNS
dig @203.0.113.10 example.com MX +short
dig @203.0.113.10 google.com +short          # Ожидается REFUSED снаружи

# Прокси (транзитный трафик)
curl -x "https://user1:PASS@proxy.example.com:3129" https://api.ipify.org
curl --socks5-hostname proxy.example.com:1080 --proxy-user "user1:PASS" https://api.ipify.org

# LDAP / RADIUS / SNMP (локально на сервере)
ldapsearch -x -H ldap://127.0.0.1 -b "ou=People,dc=example,dc=com" "(objectClass=inetOrgPerson)" uid mail
radtest user1 PASS 127.0.0.1 0 "$RADIUS_SECRET"
snmpget -v2c -c "$SNMP_COMMUNITY" 127.0.0.1 .1.3.6.1.2.1.1.5.0
```
