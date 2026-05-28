FROM docker.osgeo.org/geoserver:2.25.x

USER root
RUN chmod 1777 /tmp \
    && apt-get update \
    && apt-get install -y --no-install-recommends python3 \
    && rm -rf /var/lib/apt/lists/*

COPY entrypoint.sh /entrypoint.sh
COPY configure.sh /configure.sh
COPY xyz_proxy.py /xyz_proxy.py

RUN chmod +x /entrypoint.sh /configure.sh

ENTRYPOINT ["/entrypoint.sh"]
