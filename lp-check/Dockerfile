# lp-check image. Build from the repo root: docker build -f lp-check/Dockerfile .
# shortcut: linux/amd64 only, add per-arch sha256 args when arm64 users need a native image
ARG ALPINE=alpine:3.25.0@sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc

FROM ${ALPINE} AS fetch
# KUBE_VERSION must match LP_KUBE_VERSION in lp-check/render.sh (asserted by hack/check.sh)
ARG KUBE_VERSION=1.36.6
ARG KUBE_APISERVER_SHA256=88619f24329ace76d9c2f7c2fbdd5a8a28831e711df403d7aaca93ece51254fb
ARG KUBECTL_SHA256=29818b6729dc9262b692307470d0558d027725e738be5dd47c760261868a2634
ARG ETCD_VERSION=3.6.17
ARG ETCD_SHA256=5c6365e03d0c81f605458f3f9a115f6daaebca08d1fb42d3ab0f1a38fd30909c
ARG HELM_VERSION=4.3.3
ARG HELM_SHA256=6cdf79e68da335e67f615c89c9ff090ff4733dbfef5ee8fd5f93ffbdd7460656
RUN apk add --no-cache bash coreutils curl yq-go
WORKDIR /dl
RUN set -eu \
  && curl -fsSLo kube-apiserver "https://dl.k8s.io/v${KUBE_VERSION}/bin/linux/amd64/kube-apiserver" \
  && curl -fsSLo kubectl "https://dl.k8s.io/v${KUBE_VERSION}/bin/linux/amd64/kubectl" \
  && curl -fsSLo etcd.tgz "https://github.com/etcd-io/etcd/releases/download/v${ETCD_VERSION}/etcd-v${ETCD_VERSION}-linux-amd64.tar.gz" \
  && curl -fsSLo helm.tgz "https://get.helm.sh/helm-v${HELM_VERSION}-linux-amd64.tar.gz" \
  && printf '%s  %s\n' "$KUBE_APISERVER_SHA256" kube-apiserver "$KUBECTL_SHA256" kubectl \
    "$ETCD_SHA256" etcd.tgz "$HELM_SHA256" helm.tgz | sha256sum -c - \
  && mkdir bin \
  && tar -xzf etcd.tgz -C bin --strip-components 1 "etcd-v${ETCD_VERSION}-linux-amd64/etcd" \
  && tar -xzf helm.tgz -C bin --strip-components 1 linux-amd64/helm \
  && install -m 0755 kube-apiserver kubectl bin/
COPY lp-check/crds.txt lp-check/fetch-crds.sh /opt/lp-check/
RUN /opt/lp-check/fetch-crds.sh

FROM ${ALPINE}
LABEL org.opencontainers.image.source=https://github.com/RocketPadPlatforms/launchpad-hub \
  org.opencontainers.image.licenses=Apache-2.0
# coreutils: the scripts use GNU options (realpath -m, base64 -w0)
RUN apk add --no-cache bash ca-certificates coreutils git jq openssl yq-go
COPY --from=fetch /dl/bin/ /usr/local/bin/
COPY lp-check/ /opt/lp-check/
COPY policies/ /opt/policies/
COPY --from=fetch /opt/lp-check/crds/ /opt/lp-check/crds/
# lp-check writes only below $TMPDIR, so it runs with --read-only and a tmpfs /tmp
ENV HOME=/tmp TMPDIR=/tmp
USER 65532:65532
ENTRYPOINT ["/opt/lp-check/lp-check"]
