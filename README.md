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

Arguments after the image name are passed to the server, see its
[options](https://github.com/teamspeak/teamspeak3-server/blob/HEAD/CONFIG.md).
ServerQuery listens only on ssh by default, `--query-raw-enable=1` and
`--query-http-enable=1` enable raw query and WebQuery as well.

The server runs as uid and gid 1000. A bind mount needs that owner:

```shell
mkdir data snapshots && chown 1000:1000 data snapshots
```

Docker passes IPv4 clients through with their own address. IPv6 clients
arrive through a Docker proxy, and the server sees the proxy's address for
all of them. Bans by IP and the server's per-IP limits then hit every IPv6
user at once. Publishing the ports for IPv4 only, for example
`0.0.0.0:9987:9987/udp`, avoids that, but IPv6-only clients can no longer
connect. Without an IPv6 (AAAA) record for the server's hostname, clients
connect over IPv4 anyway.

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

`restore` replaces the server's configuration and restarts the virtual server.
Avatars, privilege keys and the virtual server's API keys are deleted, see the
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

### moving from a native install

Copying the server's data keeps everything, including bans, avatars and all
ids. Stop the native server first, then copy its data next to the compose
file:

```shell
sudo systemctl stop teamspeak
mkdir data
sudo cp -a /opt/ts3/ts3server.sqlitedb* /opt/ts3/files /opt/ts3/query_ip_allowlist.txt \
    /opt/ts3/query_ip_denylist.txt /opt/ts3/ssh_host_rsa_key data/
sudo chown -R 1000:1000 data
```

Use the paths of your install. Copy `licensekey.dat` as well if the server has
one, and move any server parameters into the compose `command`. Set
`TS3SNAP_PASS` to the existing `serveradmin` password, since no password is
generated for an existing server.

---

### upgrading from 3.13

The first start of 3.15 updates the database, and 3.13 cannot read it
afterwards. Stop the container and back up `/data` before the upgrade:

```shell
docker compose down
sudo cp -a data data-3.13
```

Arguments in the 3.13 form (`name=value`) stop the server from starting. The
[upgrade guide](https://github.com/teamspeak/teamspeak3-server/blob/HEAD/UPGRADE.md)
lists the new names. Of the `TS3SERVER_*` variables only `TS3SERVER_LICENSE`
still works.

To go back, restore the backup and pin the image to `n0thub/ts3:3.13`.

---

### migrating from the root image

- Give existing data to uid 1000 once:
  `docker run --rm --user 0 --entrypoint chown -v <volume>:/data n0thub/ts3 -R 1000:1000 /data`
- `PUID`, `PGID` and `QUERY_CLIENT` are gone. Remove the Docker gateway line
  that earlier images added to `/data/query_ip_allowlist.txt`.
- Raw query (10011) and WebQuery (10080) are off unless enabled, see
  above.
- No password is generated for an existing server, since that would replace
  the one its tools use. Snapshots need `TS3SNAP_PASS` there.

---

### tags

- `latest`, `3.15`, `3.15.0` - newest build
- `3.15.0-r<n>` - one build, never moves

---

### server ports

- 9987/udp - Voice
- 10011/tcp - ServerQuery (raw), off by default
- 10022/tcp - ServerQuery (ssh)
- 10080/tcp - WebQuery (http), off by default
- 10443/tcp - WebQuery (https), off by default
- 30033/tcp - Filetransfer
