## ts3-docker

[docker hub](https://hub.docker.com/r/n0thub/ts3)

A TeamSpeak 3 server that runs as uid 1000, with daily snapshots by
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
      TS3SNAP_PASS: ${TS3SNAP_PASS}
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

Arguments after the image name are passed to the server. ServerQuery listens
only on ssh by default. To also enable raw query and WebQuery, pass for
example `query_protocols=raw,ssh,http`.

The server runs as uid and gid 1000. Named volumes get that owner
automatically. A bind mount needs it set by hand:

```shell
mkdir data snapshots && chown 1000:1000 data snapshots
```

---

### environment

- `TS3SERVER_LICENSE` - set to `accept` to accept the TeamSpeak license
- `TS3SNAP_PASS` - ServerQuery password of `serveradmin`, set on every start
- `TS3SNAP_SECRET` - encrypts snapshots with this password when set
- `SNAPSHOT_KEEP_DAILY` - default `2`
- `SNAPSHOT_KEEP_WEEKLY` - default `2`
- `SNAPSHOT_KEEP_MONTHLY` - default `4`

---

### snapshots

With `TS3SNAP_PASS` set and a volume mounted on `/snapshots`, the container
writes `localhost-<YYYY-MM-DD>.json` once a day. Old snapshots are pruned to the
newest of each of the last 2 days, 2 ISO weeks and 4 months, each count
including the current one. With the defaults that keeps today's and
yesterday's snapshot, the one from last week and one from each of the last
3 months. Other files in `/snapshots` are left alone.

Take and restore a snapshot by hand:

```shell
docker compose exec ts3 snapshot
docker compose exec ts3 restore /snapshots/localhost-2026-11-29.json
```

`restore` replaces the server's configuration and restarts the virtual
server. Avatars and privilege keys are deleted, see the
[ts3snap docs](https://github.com/nothub/ts3snap/blob/trunk/USAGE.txt).

`ts3snap-local` runs any ts3snap command against the server in the container,
for example `ts3snap-local create /snapshots/before-upgrade.json`.

---

### start from an existing snapshot

A snapshot taken by ts3snap on another server can seed a new one. Copy it into
the snapshots volume and restore it:

```shell
docker compose up --detach
docker compose exec -T ts3 sh -c 'cat > /snapshots/ts.example.org-2026-11-27.json' < ts.example.org-2026-11-27.json
docker compose exec ts3 restore /snapshots/ts.example.org-2026-11-27.json
```

Copying through `cat` writes the file as uid 1000, so the container can read
it. With a bind mount, copying the file into the directory works as well, as
long as uid 1000 can read it. An encrypted snapshot needs its password in
`TS3SNAP_SECRET`. The file stays in the volume, and pruning leaves it alone.

---

### ServerQuery flood protection

The server limits query commands per IP and bans clients that send too many.
Addresses in `/data/query_ip_allowlist.txt` are exempt. `snapshot`, `restore`
and `ts3snap-local` connect from the container itself, which is on that list
by default.

---

### migrating from the root image

Earlier images started as root and changed the owner of `/data` to `PUID` and
`PGID`. `PUID` and `PGID` are no longer read. Give existing data to uid 1000
once:

```shell
docker run --rm --user 0 --entrypoint chown -v <volume>:/data n0thub/ts3 -R 1000:1000 /data
```

Earlier images also added the Docker gateway to the query allowlist. Remove
that line from `/data/query_ip_allowlist.txt` unless you need it.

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
- 41144/tcp - TSDNS
