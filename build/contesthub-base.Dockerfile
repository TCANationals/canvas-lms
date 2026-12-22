# Provision once for both builds. The release records the resulting image ID.
# Take only the official Ruby prefix, not the older OS or its native libraries.
FROM ruby:3.4-slim-bookworm@sha256:1485de241ece6ca3bab3b2c89c5ada167037b49c2e0ffa69e444bd2edba9c97c AS ruby
FROM ubuntu:24.04@sha256:541f4bc68ba6724c7bbf055e3f8e9fd1be134f690a5521a22e7904249ed82f09
COPY --from=ruby /usr/local/ /usr/local/
RUN --mount=type=bind,from=ruby,source=/etc/ssl/certs/ca-certificates.crt,target=/tmp/bootstrap.crt \
    set -eu; \
    sed -i 's,http://,https://,g' /etc/apt/sources.list.d/ubuntu.sources; \
    apt-get -o Acquire::https::CaInfo=/tmp/bootstrap.crt update; \
    DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::https::CaInfo=/tmp/bootstrap.crt install -y --no-install-recommends \
      ca-certificates=20261130ubuntu0.24.04.1 curl=8.5.0-2ubuntu10.17 \
      login=1:4.13+dfsg1-4ubuntu3.4 passwd=1:4.13+dfsg1-4ubuntu3.4 \
      bubblewrap=0.9.0-1ubuntu0.3 python3-lxml=5.2.1-1ubuntu0.2 unzip=6.0-28ubuntu4.1 file=1:5.45-3build1 \
      tzdata=2026f-0ubuntu0.24.04.1 postgresql-client-16=16.16-0ubuntu0.24.04.1 libpq-dev=16.16-0ubuntu0.24.04.1 \
      build-essential=12.10ubuntu1 git=1:2.43.0-1ubuntu7.5 pkg-config=1.8.1-2build1 \
      libidn-dev=1.42-1ubuntu0.1 libyaml-dev=0.2.5-1build1 libffi-dev=3.4.6-1build1 \
      libssl-dev=3.0.13-0ubuntu3.18 zlib1g-dev=1:1.3.dfsg-3.1ubuntu2.3 \
      libxmlsec1-dev=1.2.39-5build2 libxmlsec1t64-openssl=1.2.39-5build2 shared-mime-info=2.4-4 \
      imagemagick=8:6.9.12.98+dfsg1-5.2build2 \
      libreoffice-writer=4:24.2.7-0ubuntu0.24.04.7 libreoffice-calc=4:24.2.7-0ubuntu0.24.04.7 \
      libreoffice-draw=4:24.2.7-0ubuntu0.24.04.7 libreoffice-impress=4:24.2.7-0ubuntu0.24.04.7 \
      fonts-liberation=1:2.1.5-3 poppler-utils=24.02.0-1ubuntu9.11; \
    ldconfig; \
    ruby -ropenssl -ryaml -rfiddle -rzlib -rbundler -e 'puts RUBY_DESCRIPTION'; \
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
