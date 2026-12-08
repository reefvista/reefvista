# ReefVista server as a container image (linux/amd64 and linux/arm64).
#   docker build -t reefvista .            then see compose.yaml and docs/installation.md, section 9
# Build stage with the Swift toolchain (Ubuntu 22.04, the oldest supported base, so the program also runs on newer libraries);
# the image itself only carries the program, the web app and the catalogs.
FROM swift:6.4-jammy AS build
RUN export DEBIAN_FRONTEND=noninteractive && apt-get update -qq && apt-get install -y -qq --no-install-recommends libsqlite3-dev zlib1g-dev && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY ReefCore ReefCore
COPY Server Server
# C locale: SwiftPM cannot read the translated version output of GNU ld
RUN cd Server && LANGUAGE=en LC_ALL=C.UTF-8 swift build -c release --product reefserver --static-swift-stdlib \
    && mkdir -p /out && install -m 755 .build/release/reefserver /out/reefserver && strip /out/reefserver \
    && cp -R Public Data /out/

FROM ubuntu:24.04 AS runtime
ARG VERSION=dev
LABEL org.opencontainers.image.title="ReefVista" \
      org.opencontainers.image.description="Water values, history and dosing for the marine reef aquarium" \
      org.opencontainers.image.licenses="GPL-3.0-or-later" \
      org.opencontainers.image.version="${VERSION}"
# runtime libraries of the program (SQLite, zlib, libcurl for the ICP lab links) and curl for the health check
# user 1000 (ubuntu:24.04 brings „ubuntu“ with that number): files in a bind-mounted folder belong to the usual first user of the host
RUN export DEBIAN_FRONTEND=noninteractive \
    && apt-get update -qq && apt-get install -y -qq --no-install-recommends libsqlite3-0 zlib1g libcurl4t64 ca-certificates tzdata curl \
    && rm -rf /var/lib/apt/lists/* \
    && (userdel --remove ubuntu 2>/dev/null || true) \
    && groupadd --system --gid 1000 reefvista && useradd --system --uid 1000 --gid 1000 --home-dir /data --no-create-home reefvista \
    && mkdir -p /data && chown reefvista:reefvista /data
COPY --from=build /out /opt/reefvista
COPY LICENSE /opt/reefvista/LICENSE
# Everything that changes lives in /data: database and backups (daily at 03:00 local time, TZ, 30 kept)
ENV REEFVISTA_HOST=0.0.0.0 \
    REEFVISTA_PORT=8585 \
    REEFVISTA_DB=/data/reefvista.sqlite \
    REEFVISTA_BACKUP_DIR=/data/backups \
    TZ=UTC
VOLUME /data
USER reefvista
EXPOSE 8585
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 CMD curl -fsS http://127.0.0.1:8585/api/health || exit 1
STOPSIGNAL SIGTERM
ENTRYPOINT ["/opt/reefvista/reefserver"]
CMD ["serve"]

# Home Assistant add-on (docker build --target addon; homeassistant/reefvista): the Supervisor mounts /data owned by root, so the
# add-on runs as root inside its container (as add-ons do). Home Assistant's ingress proxy (always 172.30.32.2) needs no login of
# ReefVista (its users are signed in to Home Assistant); everything else, e.g. the add-on port opened for the Mac app, does.
FROM runtime AS addon
USER root
ENV REEFVISTA_INGRESS_PROXY=172.30.32.2
LABEL io.hass.type="addon" io.hass.name="ReefVista"
# announces the add-on to Home Assistant (Supervisor discovery) and then runs the server, see docker/addon-start.sh
COPY --chmod=755 docker/addon-start.sh /opt/reefvista/addon-start.sh
ENTRYPOINT ["/opt/reefvista/addon-start.sh"]
# a new ENTRYPOINT clears the CMD of the base stage
CMD ["serve"]

# default target: the plain server image
FROM runtime
