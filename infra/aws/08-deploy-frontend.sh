#!/usr/bin/env bash
# Build the frontend against the deployed backend, sync to S3, invalidate CloudFront.
source "$(dirname "$0")/00-vars.sh"

: "${CF_DOMAIN:?Run 07-cloudfront.sh first}"
: "${FRONTEND_BUCKET:?Run 03-s3-buckets.sh first}"
: "${DIST_ID:?Run 07-cloudfront.sh first}"

FRONTEND_DIR="$REPO_ROOT/frontend"

# API/WS calls are routed through the same CloudFront distribution (see 07-cloudfront.sh)
# rather than straight to the ALB, so the page (https) never makes a plain-http call (mixed content).
API_BASE_URL="https://${CF_DOMAIN}"

log "Building frontend with VITE_API_BASE_URL=${API_BASE_URL} ..."
(cd "$FRONTEND_DIR" && npm install && VITE_API_BASE_URL="${API_BASE_URL}" npm run build)

log "Syncing dist/ to s3://${FRONTEND_BUCKET} ..."
aws s3 sync "$FRONTEND_DIR/dist" "s3://${FRONTEND_BUCKET}" --delete

log "Invalidating CloudFront cache..."
aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths "/*" >/dev/null

log "Frontend deployed. Visit: https://${CF_DOMAIN}"
