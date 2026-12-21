# Self-contained Render build: fetch official Mihomo/Caddy releases and build refresh.
FROM golang:1.24-alpine AS builder
RUN apk add --no-cache curl tar gzip ca-certificates
WORKDIR /src
COPY refresh/ ./refresh/
RUN mkdir -p /out && cd refresh && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o /out/refresh .
RUN curl -fsSL "https://api.github.com/repos/MetaCubeX/mihomo/releases/tags/v1.19.33" -o /tmp/m.json && grep -o 'https://[^"]*mihomo-linux-amd64-v1.19.33.gz' /tmp/m.json | head -1 > /tmp/url.txt && cat /tmp/url.txt && test -s /tmp/url.txt && xargs curl -fsSL -o /tmp/m.gz < /tmp/url.txt && gzip -dc /tmp/m.gz > /out/core && chmod +x /out/core && /out/core -v
RUN curl -fsSL "https://api.github.com/repos/caddyserver/caddy/releases/latest" -o /tmp/c.json && grep -o 'https://[^"]*linux_amd64.tar.gz' /tmp/c.json | head -1 > /tmp/url.txt && cat /tmp/url.txt && test -s /tmp/url.txt && xargs curl -fsSL -o /tmp/c.tgz < /tmp/url.txt && tar -xzf /tmp/c.tgz -C /tmp caddy && mv /tmp/caddy /out/edge && chmod +x /out/edge && /out/edge version
FROM alpine:3.20
RUN apk add --no-cache ca-certificates python3 curl tzdata
COPY rootfs/ /
COPY scripts/build_seeds.py scripts/make_feed.py /usr/local/bin/
COPY --from=builder /out/core /out/edge /out/refresh /usr/local/bin/
RUN chmod +x /usr/local/bin/start.sh /usr/local/bin/core /usr/local/bin/edge /usr/local/bin/refresh && mkdir -p /etc/app/feed /etc/app/seeds /tmp/lists
ENV PORT=8080
EXPOSE 8080
CMD ["/bin/sh", "/usr/local/bin/start.sh"]
