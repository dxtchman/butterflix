# Butterflix Hub container. Build from the repository root:
#   podman build -f hub/Dockerfile -t localhost/butterflix-hub:latest .
FROM docker.io/library/dart:stable AS build
WORKDIR /src
COPY packages/butterflix_core packages/butterflix_core
COPY hub hub
WORKDIR /src/hub
RUN rm -rf .dart_tool data build && dart pub get && dart build cli -o /out

FROM docker.io/library/debian:stable-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends libsqlite3-0 ca-certificates \
 && ln -s "$(find /usr/lib -name 'libsqlite3.so.0' | head -1)" /usr/lib/libsqlite3.so \
 && rm -rf /var/lib/apt/lists/*
COPY --from=build /out/bundle /app
COPY hub/web /app/web
ENV HUB_DATA=/data HUB_WEB=/app/web HUB_HOST=127.0.0.1 HUB_PORT=8790
VOLUME /data
EXPOSE 8790
ENTRYPOINT ["/app/bin/hub"]
