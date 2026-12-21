# Build separately with networking, then use its immutable image ID offline.
FROM instructure/ruby-passenger:3.4-jammy@sha256:be95975e26bd60c8ba3c615a438a0071ac0a4c821af1dfe879de83be9f0bacc7
USER root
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
      build-essential=12.9ubuntu3 git=1:2.34.1-1ubuntu1.20 libidn11-dev=1.38-4ubuntu1.1 \
      libxmlsec1-dev=1.2.33-1build2 libxmlsec1-openssl=1.2.33-1build2; \
    dpkg-query -W > /usr/local/share/contesthub-system-packages.tsv; \
    rm -rf /var/lib/apt/lists/*
USER docker
