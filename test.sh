#!/usr/bin/env bash

# Smoke test for the image. Builds it unless IMAGE names an existing one.

set -o errexit
set -o nounset
set -o pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${root}"

image="${IMAGE:-}"
if test -z "${image}"; then
    image="ts3-docker:test"
    docker build --quiet --tag "${image}" . > /dev/null
fi

name="ts3-smoke-$$"
tmp="$(mktemp --directory)"
pass="smoke-test-pass"

cleanup() {
    docker rm --force "${name}" "${name}-default" > /dev/null 2>&1 || true
    docker volume rm --force "${name}-data" "${name}-snapshots" > /dev/null 2>&1 || true
    rm -rf "${tmp}"
}
trap cleanup EXIT

fail() {
    echo "FAIL: $*" >&2
    docker logs "${name}" >&2 || true
    exit 1
}

# wait_for <seconds> <command...> retries the command until it succeeds.
wait_for() {
    local deadline="$((SECONDS + $1))"
    shift
    until "$@" > /dev/null 2>&1; do
        if test "${SECONDS}" -ge "${deadline}"; then
            return 1
        fi
        sleep 1
    done
}

# query <command> logs in, runs the command and prints its response. Each
# command waits for its error line, since the server drops commands that are
# still unanswered when the connection closes.
query() {
    local line cmd out="" status=0
    coproc NC { docker exec --interactive "${name}" nc localhost 10011; }
    # The server greets with two lines.
    read -r -t 10 line <&"${NC[0]}" || return 1
    read -r -t 10 line <&"${NC[0]}" || return 1
    for cmd in "login serveradmin ${pass}" "use 1" "$1"; do
        printf '%s\n' "${cmd}" >&"${NC[1]}"
        out=""
        while read -r -t 10 line <&"${NC[0]}"; do
            line="${line//$'\r'/}"
            case "${line}" in
                "error id=0 "*) break ;;
                "error "*)
                    status=1
                    break
                    ;;
                *) out="${out}${line}"$'\n' ;;
            esac
        done
        if test "${status}" -ne 0; then
            break
        fi
    done
    printf 'quit\n' >&"${NC[1]}"
    # docker exec only exits once its stdin is closed.
    local fd="${NC[1]}"
    exec {fd}>&-
    wait "${NC_PID}" || true
    printf '%s' "${out}"
    return "${status}"
}

# matches reads all of its input. grep --quiet exits at the first match, and with
# pipefail the writer's broken pipe would then look like a missing match.
matches() {
    grep "$1" > /dev/null
}

has_channel() {
    query "channelfind pattern=$1" | matches "channel_name=$1"
}

snapshots() {
    docker exec "${name}" ls /snapshots | grep --count '^localhost-.*\.json$'
}

has_snapshot() {
    test "$(snapshots)" -ge 1
}

echo "start" >&2
docker run --detach --name "${name}" --read-only \
    --env TS3SERVER_LICENSE=accept \
    --env TS3SNAP_PASS="${pass}" \
    --env TS3SNAP_SECRET=smoke-test-secret \
    --volume "${name}-data:/data" \
    --volume "${name}-snapshots:/snapshots" \
    "${image}" --query-raw-enable=1 > /dev/null
wait_for 30 query "whoami" || fail "query does not answer"

echo "rootless" >&2
uid="$(docker exec "${name}" id -u)"
test "${uid}" = "1000" || fail "server runs as uid ${uid}"

echo "first snapshot" >&2
wait_for 120 has_snapshot || fail "no snapshot after 120s"

echo "restore" >&2
query "channelcreate channel_name=smoke channel_flag_permanent=1" > /dev/null
has_channel smoke || fail "channel not created"
docker exec "${name}" ts3snap-local create /snapshots/taken.json > /dev/null 2>&1
docker exec "${name}" cat /snapshots/taken.json > "${tmp}/placed.json"
query "channeldelete cid=$(query "channelfind pattern=smoke" | grep -o 'cid=[0-9]*' | cut -d = -f 2) force=1" > /dev/null
! has_channel smoke || fail "channel not deleted"
# Places the file the way the README shows.
docker exec --interactive "${name}" sh -c 'cat > /snapshots/placed.json' < "${tmp}/placed.json"
if docker exec --env TS3SNAP_SECRET= "${name}" restore /snapshots/placed.json > /dev/null 2>&1; then
    fail "restore without TS3SNAP_SECRET succeeded, snapshot is not encrypted"
fi
docker exec "${name}" restore /snapshots/placed.json > /dev/null 2>&1 || fail "restore failed"
wait_for 30 has_channel smoke || fail "channel missing after restore"

echo "restart" >&2
restarted="$(date +%s)"
docker restart "${name}" > /dev/null
wait_for 30 query "whoami" || fail "query does not answer after restart"
docker exec "${name}" snapshot > /dev/null 2>&1 || fail "snapshot failed after restart"
test "$(snapshots)" = "1" || fail "expected one snapshot after restart, found $(snapshots)"

# The server prints the password itself once, when it creates the account.
echo "password stays out of the logs" >&2
if docker logs --since "${restarted}" "${name}" 2>&1 | matches "${pass}"; then
    fail "password in container logs"
fi

echo "defaults: only ssh query, generated password" >&2
default="${name}-default"
docker run --detach --name "${default}" --env TS3SERVER_LICENSE=accept "${image}" > /dev/null
listening() {
    docker exec "${default}" nc -z localhost "$1"
}
wait_for 30 listening 10022 || fail "no ssh query by default"
for port in 10011 10080; do
    if listening "${port}"; then
        fail "port ${port} listens by default"
    fi
done
docker exec "${default}" snapshot > /dev/null 2>&1 || fail "snapshot with generated password failed"
docker rm --force "${default}" > /dev/null

# A generated password would replace the one an existing server's tools use.
echo "no generated password for an existing server" >&2
docker rm --force "${name}" > /dev/null
docker run --detach --name "${default}" --env TS3SERVER_LICENSE=accept \
    --volume "${name}-data:/data" "${image}" > /dev/null
wait_for 30 listening 10022 || fail "existing server does not start"
if docker exec "${default}" test -e /data/serveradmin_password; then
    fail "password generated for an existing server"
fi
docker logs "${default}" 2>&1 | matches "snapshots disabled: set TS3SNAP_PASS" \
    || fail "no hint to set TS3SNAP_PASS"
docker rm --force "${default}" > /dev/null

echo "prune" >&2
# Daily snapshots from July to Sunday 2026-11-29, plus a foreign file.
kept="$(docker run --rm --tmpfs /snapshots:uid=1000,gid=1000 --entrypoint sh "${image}" -c '
    cd /snapshots
    day="$(date -d 2026-07-01 +%s)"
    end="$(date -d 2026-11-29 +%s)"
    while test "${day}" -le "${end}"; do
        touch "localhost-$(date -d "@${day}" +%F).json"
        day="$((day + 86400))"
    done
    touch ts.hub.lol-2026-01-01.json
    prune 2> /dev/null
    ls | sort | tr "\n" " "
')"
want="localhost-2026-08-31.json localhost-2026-09-30.json localhost-2026-10-31.json localhost-2026-11-22.json localhost-2026-11-28.json localhost-2026-11-29.json ts.hub.lol-2026-01-01.json "
test "${kept}" = "${want}" || fail "prune kept: ${kept}"

echo "ok" >&2
