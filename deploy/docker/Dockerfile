# syntax=docker/dockerfile:1
FROM dart:3.12.2 AS build
WORKDIR /src
COPY deploy/docker/pubspec.yaml deploy/docker/pubspec.lock ./
RUN dart pub get --enforce-lockfile
COPY host/bin/remotaisync_host.dart host/bin/
COPY host/lib/ host/lib/
COPY lib/src/domain/ lib/src/domain/
RUN mkdir -p /out \
    && dart compile exe host/bin/remotaisync_host.dart -o /out/remotaisync

FROM node:22-bookworm-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl git \
    && rm -rf /var/lib/apt/lists/* \
    && install -d -o node -g node -m 0750 /workspace /relay-data \
    && chmod 0700 /home/node
COPY --from=build /out/remotaisync /usr/local/bin/remotaisync
COPY --chmod=0755 deploy/docker/start.sh /usr/local/bin/ras-start
COPY --chmod=0755 deploy/docker/host-admin.sh /usr/local/bin/ras-host-admin
ENV HOME=/home/node \
    NPM_CONFIG_PREFIX=/home/node/.local \
    PATH=/home/node/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
USER node
WORKDIR /workspace
ENTRYPOINT ["ras-start"]
CMD ["host"]
