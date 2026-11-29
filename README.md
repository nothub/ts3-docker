## ts3-docker

[docker hub](https://hub.docker.com/r/n0thub/ts3)

A TeamSpeak 3 server with daily snapshots by
[ts3snap](https://github.com/nothub/ts3snap).

---

### run example

```yaml
services:
  ts3:
    image: n0thub/ts3
    restart: unless-stopped
    environment:
      TS3SERVER_LICENSE: accept
    ports:
      - 9987:9987/udp
      - 30033:30033
      - 127.0.0.1:10022:10022
    volumes:
      - data:/data
      - snapshots:/snapshots
volumes:
  data:
  snapshots:
```

The ServerQuery password of `serveradmin` is generated on the first start:

```shell
docker compose exec ts3 cat /data/serveradmin_password
```

Arguments after the image name are passed to the server. ServerQuery listens
only on ssh by default, `query_protocols=raw,ssh,http` enables raw query and
WebQuery as well.

The server runs as uid and gid 1000. A bind mount needs that owner:

```shell
mkdir data snapshots && chown 1000:1000 data snapshots
```

---

### environment

- `TS3SERVER_LICENSE` - set to `accept` to accept the TeamSpeak license
- `TS3SNAP_PASS` - ServerQuery password of `serveradmin`, set on every start,
  generated if unset
- `TS3SNAP_SECRET` - encrypts snapshots with this password
- `SNAPSHOT_KEEP_DAILY` - default `2`
- `SNAPSHOT_KEEP_WEEKLY` - default `2`
- `SNAPSHOT_KEEP_MONTHLY` - default `4`

---

### snapshots

With a volume on `/snapshots`, the container writes
`localhost-<YYYY-MM-DD>.json` once a day, dated in UTC. Pruning keeps the
newest snapshot of each of the last 2 days, 2 ISO weeks and 4 months, the
current ones included: today, yesterday, last week and the last 3 months.
Other files in `/snapshots` are left alone.

```shell
docker compose exec ts3 snapshot
docker compose exec ts3 restore /snapshots/localhost-2026-11-29.json
```

`restore` replaces the server's configuration and restarts the virtual
server. Avatars and privilege keys are deleted, see the
[ts3snap docs](https://github.com/nothub/ts3snap/blob/trunk/USAGE.txt).
`ts3snap-local` runs any other ts3snap command against the server.

---

### start from an existing snapshot

Copy a snapshot from another server into the volume and restore it:

```shell
docker compose up --detach
docker compose exec -T ts3 sh -c 'cat > /snapshots/ts.example.org-2026-11-27.json' < ts.example.org-2026-11-27.json
docker compose exec ts3 restore /snapshots/ts.example.org-2026-11-27.json
```

`cat` writes the file as uid 1000, so the container can read it. An encrypted
snapshot needs its password in `TS3SNAP_SECRET`.

---

### migrating from the root image

- Give existing data to uid 1000 once:
  `docker run --rm --user 0 --entrypoint chown -v <volume>:/data n0thub/ts3 -R 1000:1000 /data`
- `PUID`, `PGID` and `QUERY_CLIENT` are gone. Remove the Docker gateway line
  that earlier images added to `/data/query_ip_allowlist.txt`.
- Raw query (10011) and WebQuery (10080) are off unless enabled with
  `query_protocols`.
- No password is generated for an existing server, since that would replace
  the one its tools use. Snapshots need `TS3SNAP_PASS` there.

---

### tags

- `latest`, `3.13`, `3.13.9` - newest build
- `3.13.9-r<n>` - one build, never moves

---

### server ports

- 9987/udp - Voice
- 10011/tcp - ServerQuery (raw), off by default
- 10022/tcp - ServerQuery (ssh)
- 10080/tcp - WebQuery (http), off by default
- 10443/tcp - WebQuery (https), off by default
- 30033/tcp - Filetransfer
