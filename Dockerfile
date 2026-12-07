# 9Router gateway, deployable straight from this repository on Railway.
# The base image already answers on 20128 and stores its data in /app/data,
# so the only thing Railway needs from us is a volume on that path.
FROM decolua/9router:latest

ENV DATA_DIR=/app/data
ENV PORT=20128

EXPOSE 20128
