# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183

FROM alpine:3 AS fetch

ARG VERSION="3.13.9"
ARG DOWNLOAD_CHECKSUM="82f58acdb2cffafa993d43ecc884133b9c6d59d15ec0dafcd7bbcd0d476a8510"
ARG DOWNLOAD_URL="https://files.teamspeak-services.com/releases/server/${VERSION}/teamspeak3-server_linux_alpine-${VERSION}.tar.bz2"

ARG TS3SNAP_VERSION="0.5.0"
ARG TS3SNAP_URL="https://github.com/nothub/ts3snap/releases/download/v${TS3SNAP_VERSION}"

ADD --checksum=sha256:${DOWNLOAD_CHECKSUM} ${DOWNLOAD_URL} /tmp/server.tar.bz2
ADD ${TS3SNAP_URL}/ts3snap_${TS3SNAP_VERSION}_linux_amd64.tar.gz ${TS3SNAP_URL}/checksums.txt /tmp/

RUN mkdir /ts3                                                                        \
    && tar -xjf /tmp/server.tar.bz2 -C /ts3 --strip-components 1                      \
    && cd /tmp                                                                        \
    && grep " ts3snap_${TS3SNAP_VERSION}_linux_amd64.tar.gz$" checksums.txt >ts3snap.sum \
    && sha256sum -c ts3snap.sum                                                       \
    && tar -xzf ts3snap_${TS3SNAP_VERSION}_linux_amd64.tar.gz ts3snap

FROM alpine:3

RUN apk add --no-cache \
    ca-certificates    \
    libpq              \
    libstdc++          \
    tini

COPY --from=fetch /ts3 /opt/ts3
COPY --from=fetch /tmp/ts3snap /usr/local/bin/ts3snap
COPY bin/ /usr/local/bin/

# Docker gives a new named volume the owner of the image directory it is
# mounted on, so these must belong to the runtime user.
RUN install -d -o 1000 -g 1000 -m 0700 /data /snapshots

ENV TS3SERVER_LICENSE=view
ENV SNAPSHOT_KEEP_DAILY=2
ENV SNAPSHOT_KEEP_WEEKLY=2
ENV SNAPSHOT_KEEP_MONTHLY=4

USER 1000:1000
WORKDIR /data
VOLUME /data

EXPOSE 9987/udp 10011 10022 10080 10443 30033 41144

ENTRYPOINT ["/sbin/tini", "--", "/usr/local/bin/entrypoint"]
