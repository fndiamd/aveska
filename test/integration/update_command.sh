#!/usr/bin/env bash
# Runs the exact command the app types, in a container with an older
# collector, and checks that it updates and that a bad download stops it.
# Needs docker and the Flutter SDK. CI only: never run an installer on a
# laptop.
set -euo pipefail
cd "$(dirname "$0")/../.."

NAME=aveska-update
OLD=${OLD:-0.3.0}
NEW=${NEW:-0.4.0}
trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true' EXIT

fail() { echo "FAIL - $*" >&2; exit 1; }
c() { docker exec "$NAME" "$@"; }
as_user() { docker exec -u deploy -w /home/deploy "$NAME" bash -lc "$1"; }
version() { c /usr/local/bin/aveska version; }

new_command=$(dart run tool/print_update_command.dart "$NEW")

docker build -q -t "$NAME" test/integration/update >/dev/null
docker rm -f "$NAME" >/dev/null 2>&1 || true
docker run -d --name "$NAME" --privileged --cgroupns=private \
	--tmpfs /run --tmpfs /run/lock "$NAME" >/dev/null
for _ in $(seq 60); do
	case "$(c systemctl is-system-running 2>/dev/null || true)" in running | degraded) break ;; esac
	sleep 1
done

ssh_key=$(cut -d' ' -f1,2 test/fixtures/keys/ed25519.pub)
as_user "cd \$(mktemp -d) && curl -fsSLO https://github.com/fndiamd/aveska-collector/releases/download/v$OLD/aveska-linux-\$(dpkg --print-architecture) && chmod +x aveska-linux-* && sudo ./aveska-linux-* install --key '$ssh_key tes' --services ssh"
version | grep -q "\"$OLD\"" || fail "old version is $(version)"
keys=$(c aveska key list)

echo "# a download with the wrong checksum is not installed"
bad=${new_command/sha256sum -c/echo x >>\"\$F\"; sha256sum -c}
[ "$bad" != "$new_command" ] || fail "could not break the command"
if as_user "$bad"; then fail "bad checksum was accepted"; fi
version | grep -q "\"$OLD\"" || fail "bad download was installed"

echo "# the command from the app"
as_user "$new_command" || fail "update command failed"
version | grep -q "\"$NEW\"" || fail "version is $(version)"
c systemctl is-active --quiet aveska || fail "collector is not running"
[ "$(c aveska key list)" = "$keys" ] || fail "keys changed"
[ -z "$(c find /tmp -maxdepth 2 -user deploy -name 'aveska-linux-*' -newer /usr/local/bin/aveska)" ] || fail "download left behind"
echo "ok   - $OLD to $NEW with the command from the app"
