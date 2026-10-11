# S3 gateway for Railway Buckets.
#
# Penpot's backend forces path-style S3 requests (https://host/bucket/key)
# whenever a custom endpoint is set, while Railway Buckets only accept
# virtual-hosted-style requests (https://bucket.host/key). This service runs
# `rclone serve s3`: the Penpot backend writes and presigns path-style URLs
# against it over Railway's private network, the frontend's nginx fetches
# presigned URLs from it, and rclone stores every object in the Railway Bucket
# with virtual-hosted addressing. Files end up in the Bucket under one folder
# per logical bucket (default: penpot/).
#
# The rclone version is pinned here; upgrade by changing this tag.
FROM rclone/rclone:1.75.2

COPY --chmod=755 s3-gateway.sh /usr/local/bin/s3-gateway

# All settings come from environment variables; an empty config file keeps
# rclone from logging a "config file not found" notice on every start.
RUN mkdir -p /config/rclone && touch /config/rclone/rclone.conf

ENV PORT=9000

EXPOSE 9000

ENTRYPOINT ["/usr/local/bin/s3-gateway"]
