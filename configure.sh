#!/bin/bash
# Configures GeoServer via REST API on every startup.
set -e

GS_URL="http://localhost:8080/geoserver"
GS_USER="${GEOSERVER_ADMIN_USER:-admin}"
GS_PASS="${GEOSERVER_ADMIN_PASSWORD:-geoserver}"
WORKSPACE="${GS_WORKSPACE:-demo}"
DATASTORE="${GS_DATASTORE:-supabase}"
PUBLIC_URL="${PUBLIC_URL:-https://rrn-demo-geoserver-v2-production.up.railway.app}"

PG_HOST="${SUPABASE_PG_HOST}"
PG_PORT="${SUPABASE_PG_PORT:-5432}"
PG_DB="${SUPABASE_PG_DB:-postgres}"
PG_USER="${SUPABASE_PG_USER:-postgres}"
PG_PASS="${SUPABASE_PG_PASSWORD}"
LAYERS="${GS_LAYERS:-locations}"

AUTH="-u ${GS_USER}:${GS_PASS}"

rest() {
  local method="$1"
  local path="$2"
  local data="$3"
  if [ -n "$data" ]; then
    curl -s -X "$method" $AUTH \
      -H "Content-Type: application/json" \
      -d "$data" \
      "${GS_URL}/rest/${path}"
  else
    curl -s -X "$method" $AUTH "${GS_URL}/rest/${path}"
  fi
}

# ---- Remove built-in demo data ----
echo "--- Removing built-in demo workspaces ---"
for WS in sf topp it.geosolutions nurc tiger cite; do
  rest DELETE "workspaces/${WS}?recurse=true" || true
done

# ---- Workspace ----
echo "--- Creating workspace: $WORKSPACE ---"
rest POST "workspaces" "{\"workspace\":{\"name\":\"${WORKSPACE}\"}}" || true

# ---- Datastore ----
echo "--- Creating PostGIS datastore: $DATASTORE ---"
rest POST "workspaces/${WORKSPACE}/datastores" "{
  \"dataStore\": {
    \"name\": \"${DATASTORE}\",
    \"type\": \"PostGIS\",
    \"enabled\": true,
    \"connectionParameters\": {
      \"entry\": [
        {\"@key\": \"host\",                  \"$\": \"${PG_HOST}\"},
        {\"@key\": \"port\",                  \"$\": \"${PG_PORT}\"},
        {\"@key\": \"database\",              \"$\": \"${PG_DB}\"},
        {\"@key\": \"user\",                  \"$\": \"${PG_USER}\"},
        {\"@key\": \"passwd\",                \"$\": \"${PG_PASS}\"},
        {\"@key\": \"dbtype\",                \"$\": \"postgis\"},
        {\"@key\": \"SSL mode\",              \"$\": \"require\"},
        {\"@key\": \"ssl\",                   \"$\": \"true\"},
        {\"@key\": \"schema\",                \"$\": \"public\"},
        {\"@key\": \"Expose primary keys\",   \"$\": \"true\"}
      ]
    }
  }
}" || true

# ---- Layers ----
echo "--- Publishing layers ---"
IFS=',' read -ra LAYER_LIST <<< "$LAYERS"
for LAYER in "${LAYER_LIST[@]}"; do
  LAYER=$(echo "$LAYER" | xargs)
  echo "  Publishing: $LAYER"

  rest POST "workspaces/${WORKSPACE}/datastores/${DATASTORE}/featuretypes" "{
    \"featureType\": {
      \"name\": \"${LAYER}\",
      \"nativeName\": \"${LAYER}\",
      \"title\": \"${LAYER}\",
      \"srs\": \"EPSG:4326\",
      \"enabled\": true,
      \"projectionPolicy\": \"FORCE_DECLARED\",
      \"responsesSRS\": {\"string\": [\"EPSG:4326\", \"EPSG:3857\"]},
      \"overridingServiceSRS\": true
    }
  }" || echo "  (layer ${LAYER} may already exist, skipping)"

  rest PUT "workspaces/${WORKSPACE}/datastores/${DATASTORE}/featuretypes/${LAYER}?recalculate=nativebbox,latlonbbox" "{
    \"featureType\": {\"name\": \"${LAYER}\"}
  }" || true

  # Configure GWC: enable EPSG:900913 (XYZ/TMS) and EPSG:4326 (WMTS) gridsets
  curl -s -X PUT $AUTH \
    -H "Content-Type: application/xml" \
    -d "<GeoServerLayer>
          <enabled>true</enabled>
          <mimeFormats>
            <string>image/png</string>
            <string>image/jpeg</string>
          </mimeFormats>
          <gridSubsets>
            <gridSubset><gridSetName>EPSG:900913</gridSetName></gridSubset>
            <gridSubset><gridSetName>EPSG:4326</gridSetName></gridSubset>
          </gridSubsets>
          <metaWidthHeight><int>4</int><int>4</int></metaWidthHeight>
          <gutter>0</gutter>
        </GeoServerLayer>" \
    "${GS_URL}/gwc/rest/layers/${WORKSPACE}:${LAYER}.xml" || true

done

# ---- Proxy base URL (fixes GeoServer web UI behind proxy) ----
echo "--- Setting proxy base URL: $PUBLIC_URL ---"
rest PUT "settings" "{\"global\":{\"settings\":{\"proxyBaseUrl\":\"${PUBLIC_URL}\"}}}" || true

echo "--- Configuration complete ---"
echo "WFS:   ${PUBLIC_URL}/geoserver/${WORKSPACE}/ows?service=WFS&version=1.0.0&request=GetFeature&typeName=${WORKSPACE}:{layer}&outputFormat=application/json"
echo "WMS:   ${PUBLIC_URL}/geoserver/${WORKSPACE}/wms?service=WMS&version=1.1.1&request=GetCapabilities"
echo "WMTS:  ${PUBLIC_URL}/geoserver/gwc/service/wmts?SERVICE=WMTS&REQUEST=GetCapabilities"
echo "XYZ:   ${PUBLIC_URL}/tms/${WORKSPACE}/{layer}/{z}/{x}/{y}.png"
