#!/bin/sh
# PHONE_KEY: the phone's public key line. It is registered for aveska with
# the same restriction `aveska install` writes, and unrestricted for the
# user plain, who has no collector in reach of its commands.
set -eu
: "${PHONE_KEY:?PHONE_KEY is required}"
printf 'restrict,command="/usr/local/bin/aveska query" %s\n' "$PHONE_KEY" > /opt/aveska/.ssh/authorized_keys
chmod 644 /opt/aveska/.ssh/authorized_keys
printf '%s\n' "$PHONE_KEY" > /home/plain/.ssh/authorized_keys
chown plain:plain /home/plain/.ssh/authorized_keys
chmod 600 /home/plain/.ssh/authorized_keys

su -s /bin/sh aveska -c 'exec /usr/local/bin/aveska serve --interval 2s' &
# Same server, another host key: stands in for a reinstalled server or a
# machine in the middle.
/usr/sbin/sshd -p 2223 -h /etc/ssh/alt/ssh_host_ed25519_key
exec /usr/sbin/sshd -D -e
