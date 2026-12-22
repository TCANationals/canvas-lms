# Build separately with networking, then use its immutable image ID offline.
# Use Debian's signed Bookworm security build (glibc >= 2.34) on both architectures.
FROM node:22-bookworm@sha256:9e8b1147e80ab337b0f2f41bfac690fea276ca07260da6131096cee403152d63 AS sandbox
RUN set -eu; \
    sed -i 's,http://deb.debian.org,https://deb.debian.org,g' /etc/apt/sources.list.d/debian.sources; \
    apt-get update -qq; \
    cd /tmp; apt-get download bubblewrap=0.12.0-1~deb12u1; \
    mv bubblewrap_*.deb bubblewrap.deb

FROM instructure/ruby-passenger:3.4-jammy@sha256:be95975e26bd60c8ba3c615a438a0071ac0a4c821af1dfe879de83be9f0bacc7
USER root
COPY --from=sandbox /tmp/bubblewrap.deb /tmp/bubblewrap.deb
RUN set -eu; \
    case "$(dpkg --print-architecture)" in \
      amd64) mirror=https://archive.ubuntu.com/ubuntu ;; \
      arm64) mirror=https://ports.ubuntu.com/ubuntu-ports ;; \
      *) exit 1 ;; \
    esac; \
    for pocket in jammy jammy-updates jammy-security; do \
      echo "deb $mirror $pocket main universe"; \
    done >/etc/apt/sources.list; \
    apt-get -o Dir::Etc::SourceParts=- update; \
    DEBIAN_FRONTEND=noninteractive apt-get -o Dir::Etc::SourceParts=- install -y --no-install-recommends \
      python3-lxml=4.8.0-1ubuntu0.1 unzip=6.0-26ubuntu3.2 \
      tzdata=2026f-0ubuntu0.22.04.1 postgresql-client-14=14.25-0ubuntu0.22.04.2 \
      build-essential=12.9ubuntu3 git=1:2.34.1-1ubuntu1.20 libidn11-dev=1.38-4ubuntu1.1 \
      libxmlsec1-dev=1.2.33-1build2 libxmlsec1-openssl=1.2.33-1build2 \
      libreoffice-writer=1:7.3.7-0ubuntu0.22.04.13 libreoffice-calc=1:7.3.7-0ubuntu0.22.04.13 \
      libreoffice-draw=1:7.3.7-0ubuntu0.22.04.13 libreoffice-impress=1:7.3.7-0ubuntu0.22.04.13 \
      fonts-liberation=1:1.07.4-11 poppler-utils=22.02.0-2ubuntu0.15 /tmp/bubblewrap.deb; \
    bwrap --version; \
    rm /tmp/bubblewrap.deb; \
    dpkg-query -W > /usr/local/share/contesthub-system-packages.tsv; \
    rm -rf /var/lib/apt/lists/*
USER docker
