# OpenSSH with the real aveska collector, for test/integration/sshd_test.dart.
# Runs in CI only (test/integration/start_sshd.sh); never on a laptop.
# No systemd: the collector runs as a plain process, set up the way
# `aveska install` leaves a server (restricted key, user aveska).
FROM ubuntu:24.04

ARG COLLECTOR_VERSION=v0.2.0
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
 && apt-get install -y --no-install-recommends openssh-server curl ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && ssh-keygen -A \
 && mkdir -p /run/sshd /etc/ssh/alt \
 && ssh-keygen -q -t ed25519 -N '' -f /etc/ssh/alt/ssh_host_ed25519_key

WORKDIR /tmp/aveska
RUN curl -fsSL --remote-name-all \
      "https://github.com/fndiamd/aveska-collector/releases/download/${COLLECTOR_VERSION}/{aveska-linux-amd64,SHA256SUMS}" \
 && sha256sum -c --ignore-missing SHA256SUMS \
 && install -m 755 aveska-linux-amd64 /usr/local/bin/aveska \
 && rm -rf /tmp/aveska

RUN useradd --system --home-dir /opt/aveska --create-home --shell /bin/sh aveska \
 && install -d -m 755 -o root -g root /opt/aveska/.ssh /etc/aveska \
 && install -d -m 750 -o aveska -g aveska /var/lib/aveska \
 && printf '{"services": [], "watchers": []}\n' > /etc/aveska/config.json \
 && useradd --create-home --shell /bin/bash plain \
 && install -d -m 700 -o plain -g plain /home/plain/.ssh

COPY entrypoint.sh /entrypoint.sh
EXPOSE 22 2223
CMD ["/entrypoint.sh"]
