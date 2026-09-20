#!/usr/bin/env bash
# Create the two S3 buckets: public-read product images, private frontend (served via CloudFront).
source "$(dirname "$0")/00-vars.sh"

create_bucket_if_missing() {
  local bucket="$1"
  if aws s3api head-bucket --bucket "$bucket" >/dev/null 2>&1; then
    log "Bucket $bucket already exists."
    return
  fi
  if [[ "$AWS_REGION" == "us-east-1" ]]; then
    aws s3api create-bucket --bucket "$bucket" >/dev/null
  else
    aws s3api create-bucket --bucket "$bucket" --create-bucket-configuration LocationConstraint="$AWS_REGION" >/dev/null
  fi
  log "Created bucket $bucket"
}

# --- Product images bucket: public-read objects under seller-*/ ---
create_bucket_if_missing "$IMAGES_BUCKET"

aws s3api put-public-access-block --bucket "$IMAGES_BUCKET" --public-access-block-configuration \
  BlockPublicAcls=false,IgnorePublicAcls=false,BlockPublicPolicy=false,RestrictPublicBuckets=false >/dev/null

cat > /tmp/bidverse-images-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "PublicReadProductImages",
      "Effect": "Allow",
      "Principal": "*",
      "Action": "s3:GetObject",
      "Resource": "arn:aws:s3:::${IMAGES_BUCKET}/*"
    }
  ]
}
EOF
aws s3api put-bucket-policy --bucket "$IMAGES_BUCKET" --policy file:///tmp/bidverse-images-policy.json
aws s3api put-bucket-cors --bucket "$IMAGES_BUCKET" --cors-configuration '{
  "CORSRules": [{"AllowedOrigins": ["*"], "AllowedMethods": ["GET"], "AllowedHeaders": ["*"]}]
}'
log "Configured public-read policy on $IMAGES_BUCKET"

# --- Frontend bucket: private, CloudFront-only (OAC policy added in 07-cloudfront.sh once the distribution exists) ---
create_bucket_if_missing "$FRONTEND_BUCKET"
aws s3api put-public-access-block --bucket "$FRONTEND_BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true >/dev/null
log "Frontend bucket $FRONTEND_BUCKET is private (bucket policy for CloudFront OAC added in step 07)."

save_var IMAGES_BUCKET "$IMAGES_BUCKET"
save_var FRONTEND_BUCKET "$FRONTEND_BUCKET"
log "S3 buckets ready."
