options {
    directory "/var/cache/bind";

    listen-on { 127.0.0.1; __VPS_IP__; };
    listen-on-v6 { ::1; };

    recursion yes;
    allow-recursion { 127.0.0.1; ::1; };
    allow-query { 127.0.0.1; ::1; };
    allow-transfer { none; };

    forwarders {
        1.1.1.1;
        8.8.8.8;
    };

    dnssec-validation auto;
    version "not disclosed";
};
