# syntax=docker/dockerfile:1.7
#
# Commit-image Dockerfile (SMALL form) for semblance — builds ON TOP of the org C/C++ base image
# (ghcr.io/savantenvs/base), which already provides debian + clang/llvm + libFuzzer/afl++ + the
# non-root identities + the build-contract ENV. semblance's `dump` CLI has no LLVMFuzzerTestOneInput
# harness; it is a raw file-input disassembler (Mayhem drives the sanitized binary directly on a
# file argument, same pattern as neper/asn1c's whole-binary targets), so there is no separate
# libFuzzer/standalone build step here — mayhem/build.sh produces /mayhem/dump directly.

FROM ghcr.io/savantenvs/base:20260621

ARG COMMIT
ARG REPO_URL
# SOURCE_DATE_EPOCH stays an ARG (available to build.sh); do NOT bake it as an ENV — an empty value
# breaks clang ("must be a non-negative decimal integer") both here and for any in-image rebuild.
# build.sh unsets it when empty.
ARG SOURCE_DATE_EPOCH

# Sanitizer override: the base exports SANITIZER_FLAGS (ASan+UBSan, halting) as the default.
# Declared WITHOUT a default (no '='): an undefaulted ARG lets the base ENV flow through to build.sh
# when not passed, and an explicit --build-arg overrides it.
ARG SANITIZER_FLAGS
# Coverage (optional, off by default): instrument the TEST build for source-coverage measurement.
ARG COVERAGE_FLAGS=
# Build parallelism (optional). build.sh falls back to nproc when unset.
ARG MAYHEM_JOBS=

# semblance is autotools-based (autogen.sh -> autoreconf --install); the base image already ships
# autoconf/automake/libtool for the fleet's many autotools ports, so no extra apt install is needed.

# Source enters from the build CONTEXT (the CI checkout): the FULL repo (incl. .git history) is
# copied to /mayhem as `mayhem`; build.sh builds in place.
USER mayhem
WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

RUN bash mayhem/build.sh

# Run semblance's own functional oracle (mayhem/test.sh) at build time. A failing suite fails the
# image build, so the commit image is guaranteed to build AND pass its own tests.
RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh — repo ships no functional tests"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
