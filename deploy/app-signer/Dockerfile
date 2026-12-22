# What app.sh signs the phone app with. It runs for a few seconds, with no
# network, and is gone again.
FROM ubuntu:24.04
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      apksigner zipalign zip unzip qrencode \
 && rm -rf /var/lib/apt/lists/*
COPY sign.sh /sign.sh
CMD ["sh", "/sign.sh"]
