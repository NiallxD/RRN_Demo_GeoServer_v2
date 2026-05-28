#!/bin/bash
set -e

/opt/startup.sh &
GEOSERVER_PID=$!

echo "Waiting for GeoServer to start..."
READY=0
for i in $(seq 1 36); do
  if curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/geoserver/ows?service=wms\&version=1.1.1\&request=GetCapabilities | grep -q "200"; then
    echo "GeoServer is up after $((i * 5)) seconds"
    READY=1
    break
  fi
  echo "Still waiting... ($((i * 5))s)"
  sleep 5
done

if [ "$READY" -eq 0 ]; then
  echo "ERROR: GeoServer did not start within 3 minutes."
  kill $GEOSERVER_PID
  exit 1
fi

echo "Starting XYZ proxy on port 8090..."
python3 /xyz_proxy.py &

echo "Running configuration..."
/configure.sh

echo "Ready."
wait $GEOSERVER_PID
