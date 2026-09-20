#!/usr/bin/env bash
# IAM roles, task definition, ALB/target group/listener, ECS cluster + service.
source "$(dirname "$0")/00-vars.sh"
source "$(dirname "$0")/lib-ecs-setup.sh"
source "$(dirname "$0")/lib-taskdef.sh"

: "${VPC_ID:?Run 01-network.sh first}"
: "${SUBNET_IDS:?Run 01-network.sh first}"
: "${ALB_SG_ID:?Run 01-network.sh first}"
: "${ECS_SG_ID:?Run 01-network.sh first}"
: "${SECRET_ARN:?Run 02-secrets-rds.sh first}"
: "${IMAGES_BUCKET:?Run 03-s3-buckets.sh first}"
: "${ECR_URI:?Run 05-ecr-build-push.sh first}"

ensure_ecs_foundation

# --- ALB ---
IFS=',' read -ra SUBNET_ARR <<< "$SUBNET_IDS"
ALB_ARN="$(aws elbv2 describe-load-balancers --names "$ALB_NAME" --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null || true)"
if [[ -z "$ALB_ARN" || "$ALB_ARN" == "None" ]]; then
  ALB_ARN="$(aws elbv2 create-load-balancer --name "$ALB_NAME" --type application --scheme internet-facing \
    --security-groups "$ALB_SG_ID" --subnets "${SUBNET_ARR[@]}" --query 'LoadBalancers[0].LoadBalancerArn' --output text)"
  log "Created ALB $ALB_NAME"
else
  log "ALB $ALB_NAME already exists."
fi
save_var ALB_ARN "$ALB_ARN"
ALB_DNS="$(aws elbv2 describe-load-balancers --load-balancer-arns "$ALB_ARN" --query 'LoadBalancers[0].DNSName' --output text)"
save_var ALB_DNS "$ALB_DNS"

TG_ARN="$(aws elbv2 describe-target-groups --names "$TG_NAME" --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null || true)"
if [[ -z "$TG_ARN" || "$TG_ARN" == "None" ]]; then
  TG_ARN="$(aws elbv2 create-target-group --name "$TG_NAME" --protocol HTTP --port 8080 --vpc-id "$VPC_ID" \
    --target-type ip --health-check-path "/health" --health-check-interval-seconds 30 \
    --healthy-threshold-count 2 --unhealthy-threshold-count 5 \
    --query 'TargetGroups[0].TargetGroupArn' --output text)"
  log "Created target group $TG_NAME"
else
  log "Target group $TG_NAME already exists."
fi
save_var TG_ARN "$TG_ARN"

if ! aws elbv2 describe-listeners --load-balancer-arn "$ALB_ARN" --query 'Listeners[?Port==`80`]' --output text | grep -q .; then
  aws elbv2 create-listener --load-balancer-arn "$ALB_ARN" --protocol HTTP --port 80 \
    --default-actions Type=forward,TargetGroupArn="$TG_ARN" >/dev/null
  log "Created ALB listener on port 80"
else
  log "ALB listener on port 80 already exists."
fi

# --- Task definition (initial CORS origin = ALB DNS; 07-cloudfront.sh re-registers with the CloudFront domain added) ---
register_task_definition "http://${ALB_DNS}"

# --- ECS service ---
SERVICE_NAME="${PROJECT}-service"
if aws ecs describe-services --cluster "$CLUSTER_NAME" --services "$SERVICE_NAME" --query 'services[0].status' --output text 2>/dev/null | grep -q ACTIVE; then
  log "ECS service $SERVICE_NAME already exists, it was rolled by register_task_definition above."
else
  aws ecs create-service \
    --cluster "$CLUSTER_NAME" \
    --service-name "$SERVICE_NAME" \
    --task-definition "$TASK_DEF_ARN" \
    --desired-count 1 \
    --launch-type FARGATE \
    --network-configuration "awsvpcConfiguration={subnets=[${SUBNET_IDS}],securityGroups=[${ECS_SG_ID}],assignPublicIp=ENABLED}" \
    --load-balancers "targetGroupArn=${TG_ARN},containerName=backend,containerPort=8080" \
    --health-check-grace-period-seconds 60 >/dev/null
  log "Created ECS service $SERVICE_NAME"
fi

log "Waiting for service to reach steady state (this can take a few minutes)..."
aws ecs wait services-stable --cluster "$CLUSTER_NAME" --services "$SERVICE_NAME"

log "Backend is live at: http://${ALB_DNS}"
