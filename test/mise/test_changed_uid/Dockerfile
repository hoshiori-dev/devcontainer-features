FROM debian:12
# Pre-create an empty mise group to verify existing-group GID reuse alongside updateRemoteUserUID remapping.
RUN groupadd --system --gid 23458 mise && useradd --create-home --uid 23456 developer
