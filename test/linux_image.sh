# The Linux tests source this file to build their containers. The digest
# pins the Debian base image and the snapshots pin the packages apt installs.
# The tag includes the base digest and the main snapshot date.

LINUX_BASE=docker.io/library/debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979
LINUX_SNAPSHOT=20261225T083048Z
LINUX_SECURITY_SNAPSHOT=20261224T154318Z
LINUX_TAG=trixie-${LINUX_BASE##*sha256:}
LINUX_TAG=${LINUX_TAG:0:19}-$LINUX_SNAPSHOT

# A Dockerfile for the pinned base with the Debian packages named, from the
# snapshot.  The base image's apt has no CA certificates, so the archive is
# read over http; apt checks it against the release's signature either way.
linux_dockerfile() {
  local s=http://snapshot.debian.org/archive
  cat <<EOF
FROM $LINUX_BASE
RUN rm -f /etc/apt/sources.list.d/debian.sources && \\
    { echo 'deb [check-valid-until=no] $s/debian/$LINUX_SNAPSHOT trixie main'; \\
      echo 'deb [check-valid-until=no] $s/debian/$LINUX_SNAPSHOT trixie-updates main'; \\
      echo 'deb [check-valid-until=no] $s/debian-security/$LINUX_SECURITY_SNAPSHOT trixie-security main'; \\
    } > /etc/apt/sources.list && \\
    apt-get -qq update && \\
    apt-get -qq install -y --no-install-recommends $* && \\
    rm -rf /var/lib/apt/lists/*
EOF
}
