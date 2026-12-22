# Provision once for both builds. The release records the resulting image ID.
FROM ruby:3.4-slim-bookworm@sha256:1485de241ece6ca3bab3b2c89c5ada167037b49c2e0ffa69e444bd2edba9c97c
RUN set -eu; \
    sed -i 's,http://deb.debian.org,https://deb.debian.org,g' /etc/apt/sources.list.d/debian.sources; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      bubblewrap=0.12.0-1~deb12u1 python3-lxml=4.9.2-1+deb12u1 unzip=6.0-28+deb12u1 file=1:5.44-3 \
      tzdata=2026f-0+deb12u1 postgresql-client-15=15.20-0+deb12u1 libpq-dev=15.20-0+deb12u1 \
      build-essential=12.9 git=1:2.39.5-0+deb12u3 curl=7.88.1-10+deb12u15 \
      pkg-config=1.8.1-1 libidn-dev=1.41-1 libyaml-dev=0.2.5-1 libffi-dev=3.4.4-1 \
      libssl-dev=3.0.22-1~deb12u2 zlib1g-dev=1:1.2.13.dfsg-1+deb12u1 \
      libxmlsec1-dev=1.2.37-2 libxmlsec1-openssl=1.2.37-2 shared-mime-info=2.2-1 \
      imagemagick=8:6.9.11.60+dfsg-1.6+deb12u16 \
      libreoffice-writer=4:7.4.7-1+deb12u14 libreoffice-calc=4:7.4.7-1+deb12u14 \
      libreoffice-draw=4:7.4.7-1+deb12u14 libreoffice-impress=4:7.4.7-1+deb12u14 \
      fonts-liberation=1:1.07.4-11 poppler-utils=22.12.0-2+deb12u3; \
    bwrap --version; \
    dpkg-query -W > /usr/local/share/contesthub-system-packages.tsv; \
    rm -rf /var/lib/apt/lists/*; \
    groupadd --gid 9999 docker; \
    useradd --uid 9999 --gid docker --create-home --shell /bin/bash docker; \
    install -d -o docker -g docker /usr/src/app /home/docker/.bundle
ENV HOME=/home/docker LANG=C.UTF-8 GEM_HOME=/home/docker/.gem/ruby/3.4.0 \
    BUNDLE_APP_CONFIG=/home/docker/.bundle \
    PATH=/home/docker/.gem/ruby/3.4.0/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
USER docker
