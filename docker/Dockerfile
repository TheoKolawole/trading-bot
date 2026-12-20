FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=UTC \
    DISPLAY=:99 \
    WINEPREFIX=/config/.wine \
    WINEARCH=win64 \
    WINEDEBUG=-all \
    WINEDLLOVERRIDES="mscoree,mshtml="

# 1. Base utilities, Xvfb, lightweight Fluxbox WM, x11vnc, websockify & modern noVNC v1.5.0
RUN dpkg --add-architecture i386 && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        wget \
        gnupg \
        cabextract \
        xvfb \
        fluxbox \
        x11vnc \
        websockify \
        procps \
        tini \
        winbind \
        fonts-dejavu-core \
        fonts-liberation && \
    mkdir -p /usr/share/novnc && \
    curl -fsSL https://github.com/novnc/noVNC/archive/refs/tags/v1.5.0.tar.gz \
        | tar -xz --strip-components=1 -C /usr/share/novnc && \
    rm -rf /var/lib/apt/lists/*

# 2. Install WineHQ Staging (recommended by MetaQuotes mt5linux.sh; avoids Wine 10/11 stable anti-debug trap)
ARG WINE_VER=12.0~rc3~jammy-1
RUN mkdir -pm755 /etc/apt/keyrings && \
    wget -qO /etc/apt/keyrings/winehq-archive.key https://dl.winehq.org/wine-builds/winehq.key && \
    wget -qNP /etc/apt/sources.list.d/ https://dl.winehq.org/wine-builds/ubuntu/dists/jammy/winehq-jammy.sources && \
    apt-get update && \
    apt-get install -y --install-recommends \
        winehq-staging=${WINE_VER} \
        wine-staging=${WINE_VER} \
        wine-staging-amd64=${WINE_VER} \
        wine-staging-i386=${WINE_VER} && \
    apt-mark hold winehq-staging wine-staging wine-staging-amd64 wine-staging-i386 && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

# 3. Create non-root trader user & workspace directories
RUN useradd -m -s /bin/bash -u 1000 trader && \
    mkdir -p /config /installers /workspace/strategies && \
    chown -R trader:trader /config /installers /workspace

COPY --chmod=755 start.sh /usr/local/bin/start.sh

USER trader
WORKDIR /home/trader

EXPOSE 5900 6080

ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/usr/local/bin/start.sh"]
