FROM debian:trixie-slim AS fetch

ARG VERSION="3.15.0"
ARG DOWNLOAD_CHECKSUM="3a5b79c1b921bdb1c1fcfe31595cb46c06ebdcd6de2e21456bfd648ea283e65c"
ARG DOWNLOAD_URL="https://files.teamspeak-services.com/releases/server/${VERSION}/teamspeak3-server_linux_amd64-${VERSION}.tar.gz"

ARG TS3SNAP_VERSION="0.6.0"
ARG TS3SNAP_URL="https://github.com/nothub/ts3snap/releases/download/v${TS3SNAP_VERSION}"

ADD --checksum=sha256:${DOWNLOAD_CHECKSUM} ${DOWNLOAD_URL} /tmp/server.tar.gz
ADD ${TS3SNAP_URL}/ts3snap_${TS3SNAP_VERSION}_linux_amd64.tar.gz ${TS3SNAP_URL}/checksums.txt /tmp/

RUN mkdir /ts3                                                                        \
    && tar -xzf /tmp/server.tar.gz -C /ts3 --strip-components 1                       \
    && cd /tmp                                                                        \
    && grep " ts3snap_${TS3SNAP_VERSION}_linux_amd64.tar.gz$" checksums.txt >ts3snap.sum \
    && sha256sum -c ts3snap.sum                                                       \
    && tar -xzf ts3snap_${TS3SNAP_VERSION}_linux_amd64.tar.gz ts3snap

# TeamSpeak has no musl build since 3.15.
FROM debian:trixie-slim

RUN apt-get update                                \
    && apt-get install --yes --no-install-recommends \
        ca-certificates                           \
        netcat-openbsd                            \
        tini                                      \
    && rm -rf /var/lib/apt/lists/*

COPY --from=fetch /ts3 /opt/ts3
COPY --from=fetch /tmp/ts3snap /usr/local/bin/ts3snap
COPY bin/ /usr/local/bin/

# Docker gives a new named volume the owner of the image directory it is
# mounted on, so these must belong to the runtime user.
RUN install -d -o 1000 -g 1000 -m 0700 /data /snapshots

# Variables have the lowest priority in the server, so tsserver.yaml and
# arguments from the user override these.
ENV TSSERVER_DATABASE_SQL_PATH=/opt/ts3/sql/
# The server enables no query by default, but snapshots need one. Raw query and
# WebQuery send passwords in plain text, so only ssh is on.
ENV TSSERVER_QUERY_SSH_ENABLED=1
# On by default up to 3.13.
ENV TSSERVER_HINTS_ENABLED=1
ENV SNAPSHOT_KEEP_DAILY=2
ENV SNAPSHOT_KEEP_WEEKLY=2
ENV SNAPSHOT_KEEP_MONTHLY=4

USER 1000:1000
WORKDIR /data
VOLUME /data

EXPOSE 9987/udp 10022 30033

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint"]
