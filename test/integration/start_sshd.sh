#!/usr/bin/env bash
# Starts the sshd container for test/integration/sshd_test.dart and prints
# the environment the test reads. CI appends it to $GITHUB_ENV.
# Needs docker and ssh-keygen; meant for CI, not for a laptop.
set -euo pipefail
cd "$(dirname "$0")/../.."

NAME=aveska-sshd
docker rm -f "$NAME" >/dev/null 2>&1 || true
docker build -q -t "$NAME" test/integration/sshd >/dev/null
docker run -d --name "$NAME" \
	-e PHONE_KEY="$(cat test/fixtures/keys/ed25519.pub)" \
	-p 127.0.0.1:2222:22 -p 127.0.0.1:2223:2223 "$NAME" >/dev/null

for _ in $(seq 30); do
	if ssh-keyscan -p 2222 127.0.0.1 >/dev/null 2>&1 && ssh-keyscan -p 2223 127.0.0.1 >/dev/null 2>&1; then
		break
	fi
	sleep 1
done

fp() { docker exec "$NAME" ssh-keygen -l -E sha256 -f "$1" | awk '{print $2}'; }
echo "AVESKA_SSHD_CONTAINER=$NAME"
echo "AVESKA_SSHD_HOST=127.0.0.1"
echo "AVESKA_SSHD_PORT=2222"
echo "AVESKA_SSHD_ALT_PORT=2223"
echo "AVESKA_SSHD_FP=$(fp /etc/ssh/ssh_host_ed25519_key.pub)"
echo "AVESKA_SSHD_ALT_FP=$(fp /etc/ssh/alt/ssh_host_ed25519_key.pub)"
