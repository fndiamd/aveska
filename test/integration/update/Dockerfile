# Ubuntu 24.04 with systemd as PID 1 and a login user with sudo, like a VPS.
# Used only by test/integration/update_command.sh, in CI.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
 && apt-get install -y --no-install-recommends systemd systemd-sysv openssh-server dbus procps ca-certificates curl sudo \
 && ssh-keygen -A \
 && systemctl enable ssh \
 && systemctl mask getty.target console-getty.service \
 && useradd -m -s /bin/bash deploy \
 && echo 'deploy ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/deploy

STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
