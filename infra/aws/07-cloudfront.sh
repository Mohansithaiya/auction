#!/usr/bin/env bash
# Create an Origin Access Control + CloudFront distribution in front of the frontend S3 bucket,
# then re-register the backend task definition so CORS allows the CloudFront domain.
source "$(dirname "$0")/00-vars.sh"
source "$(dirname "$0")/lib-taskdef.sh"

: "${FRONTEND_BUCKET:?Run 03-s3-buckets.sh first}"
: "${ALB_DNS:?Run 06-ecs-alb.sh first}"

OAC_NAME="${PROJECT}-frontend-oac"
OAC_ID="$(aws cloudfront list-origin-access-controls --query "OriginAccessControlList.Items[?Name=='${OAC_NAME}'].Id" --output text)"
if [[ -z "$OAC_ID" || "$OAC_ID" == "None" ]]; then
  OAC_ID="$(aws cloudfront create-origin-access-control --origin-access-control-config "Name=${OAC_NAME},SigningProtocol=sigv4,SigningBehavior=always,OriginAccessControlOriginType=s3" \
    --query 'OriginAccessControl.Id' --output text)"
  log "Created Origin Access Control $OAC_ID"
else
  log "Origin Access Control $OAC_NAME already exists ($OAC_ID)."
fi
save_var OAC_ID "$OAC_ID"

# The frontend is served over HTTPS by CloudFront, but the ALB has no custom domain/ACM cert
# so it only speaks plain HTTP. A browser will block "mixed content" (fetch/XHR/WebSocket) from
# an https page to an http origin, so the API and WS traffic are routed *through* this same
# CloudFront distribution (as a second origin) instead of hitting the ALB directly from the browser.
# CachingDisabled + AllViewerExceptHostHeader managed policies so auth headers/cookies/WS upgrade pass through untouched.
CACHING_DISABLED="4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
ALL_VIEWER_EXCEPT_HOST="b689b0a8-53d0-40ab-baf2-68738e2966ac"

backend_behavior() {
  local pattern="$1"
  cat <<EOF
    {
      "PathPattern": "${pattern}",
      "TargetOriginId": "backend-alb-origin",
      "ViewerProtocolPolicy": "redirect-to-https",
      "AllowedMethods": {"Quantity": 7, "Items": ["GET","HEAD","OPTIONS","PUT","POST","PATCH","DELETE"], "CachedMethods": {"Quantity": 2, "Items": ["GET","HEAD"]}},
      "CachePolicyId": "${CACHING_DISABLED}",
      "OriginRequestPolicyId": "${ALL_VIEWER_EXCEPT_HOST}",
      "Compress": true
    }
EOF
}

EXISTING_DIST_ID="$(aws cloudfront list-distributions --query "DistributionList.Items[?Comment=='${PROJECT}-frontend'].Id" --output text 2>/dev/null || true)"
if [[ -n "$EXISTING_DIST_ID" && "$EXISTING_DIST_ID" != "None" ]]; then
  DIST_ID="$EXISTING_DIST_ID"
  log "CloudFront distribution already exists ($DIST_ID)."
else
  cat > /tmp/bidverse-cf-dist.json <<EOF
{
  "CallerReference": "${PROJECT}-frontend-$(date +%s)",
  "Comment": "${PROJECT}-frontend",
  "Enabled": true,
  "DefaultRootObject": "index.html",
  "Origins": {
    "Quantity": 2,
    "Items": [
      {
        "Id": "frontend-s3-origin",
        "DomainName": "${FRONTEND_BUCKET}.s3.${AWS_REGION}.amazonaws.com",
        "S3OriginConfig": {"OriginAccessIdentity": ""},
        "OriginAccessControlId": "${OAC_ID}"
      },
      {
        "Id": "backend-alb-origin",
        "DomainName": "${ALB_DNS}",
        "CustomOriginConfig": {
          "HTTPPort": 80,
          "HTTPSPort": 443,
          "OriginProtocolPolicy": "http-only",
          "OriginSslProtocols": {"Quantity": 1, "Items": ["TLSv1.2"]},
          "OriginReadTimeout": 30,
          "OriginKeepaliveTimeout": 5
        }
      }
    ]
  },
  "DefaultCacheBehavior": {
    "TargetOriginId": "frontend-s3-origin",
    "ViewerProtocolPolicy": "redirect-to-https",
    "AllowedMethods": {"Quantity": 2, "Items": ["GET", "HEAD"]},
    "CachePolicyId": "658327ea-f89d-4fab-a63d-7e88639e58f6"
  },
  "CacheBehaviors": {
    "Quantity": 7,
    "Items": [
$(backend_behavior "/auth/*"),
$(backend_behavior "/buyer/*"),
$(backend_behavior "/host/*"),
$(backend_behavior "/seller/*"),
$(backend_behavior "/health"),
$(backend_behavior "/ws"),
$(backend_behavior "/ws-sockjs/*")
    ]
  },
  "CustomErrorResponses": {
    "Quantity": 2,
    "Items": [
      {"ErrorCode": 404, "ResponseCode": "200", "ResponsePagePath": "/index.html", "ErrorCachingMinTTL": 10},
      {"ErrorCode": 403, "ResponseCode": "200", "ResponsePagePath": "/index.html", "ErrorCachingMinTTL": 10}
    ]
  }
}
EOF
  DIST_ID="$(aws cloudfront create-distribution --distribution-config file:///tmp/bidverse-cf-dist.json --query 'Distribution.Id' --output text)"
  log "Created CloudFront distribution $DIST_ID (frontend + backend origins)"
fi
save_var DIST_ID "$DIST_ID"

CF_DOMAIN="$(aws cloudfront get-distribution --id "$DIST_ID" --query 'Distribution.DomainName' --output text)"
save_var CF_DOMAIN "$CF_DOMAIN"

# Allow only this distribution to read frontend bucket objects.
cat > /tmp/bidverse-frontend-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowCloudFrontServicePrincipalReadOnly",
      "Effect": "Allow",
      "Principal": {"Service": "cloudfront.amazonaws.com"},
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::${FRONTEND_BUCKET}/*",
      "Condition": {
        "StringEquals": {"AWS:SourceArn": "arn:aws:cloudfront::${ACCOUNT_ID}:distribution/${DIST_ID}"}
      }
    }
  ]
}
EOF
aws s3api put-bucket-policy --bucket "$FRONTEND_BUCKET" --policy file:///tmp/bidverse-frontend-policy.json
log "Frontend bucket policy scoped to CloudFront distribution $DIST_ID"

log "Waiting for CloudFront distribution to deploy (can take 5-15 minutes)..."
aws cloudfront wait distribution-deployed --id "$DIST_ID"

log "CloudFront ready at https://${CF_DOMAIN}"
log "Re-registering backend task definition with CORS allowing the CloudFront domain..."
register_task_definition "https://${CF_DOMAIN}"
aws ecs wait services-stable --cluster "$CLUSTER_NAME" --services "${PROJECT}-service"

log "Done. Frontend origin: https://${CF_DOMAIN}  Backend: http://${ALB_DNS}"
