#!/usr/bin/env bash
# One-time schema bootstrap: run the backend as a short-lived Fargate task *inside*
# the VPC (same security group as the real service) with ddl-auto=update so Hibernate
# creates the tables from the JPA entities, then stop it. No RDS public exposure needed
# -- the task reaches RDS via the already-authorized ECS-SG -> RDS-SG path (see 01-network.sh).
source "$(dirname "$0")/00-vars.sh"
source "$(dirname "$0")/lib-ecs-setup.sh"
source "$(dirname "$0")/lib-taskdef.sh"

: "${SUBNET_IDS:?Run 01-network.sh first}"
: "${ECS_SG_ID:?Run 01-network.sh first}"
: "${ECR_URI:?Run 05-ecr-build-push.sh first}"
: "${IMAGE_TAG:?Run 05-ecr-build-push.sh first}"

ensure_ecs_foundation
# Placeholder CORS origin: the ALB/CloudFront domains don't exist yet at this point in the
# pipeline. 06-ecs-alb.sh and 07-cloudfront.sh re-register the task definition with the
# real values before the long-lived service ever serves traffic.
register_task_definition "*"

IFS=',' read -ra SUBNET_ARR <<< "$SUBNET_IDS"
SUBNET_JSON="$(printf '"%s",' "${SUBNET_ARR[@]}")"
SUBNET_JSON="[${SUBNET_JSON%,}]"

log "Starting one-off ECS task with SPRING_JPA_HIBERNATE_DDL_AUTO=update to create the schema..."
TASK_ARN="$(aws ecs run-task \
  --cluster "$CLUSTER_NAME" \
  --task-definition "$TASK_DEF_ARN" \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=${SUBNET_JSON},securityGroups=[${ECS_SG_ID}],assignPublicIp=ENABLED}" \
  --overrides '{"containerOverrides":[{"name":"backend","environment":[{"name":"SPRING_JPA_HIBERNATE_DDL_AUTO","value":"update"}]}]}' \
  --query 'tasks[0].taskArn' --output text)"

if [[ -z "$TASK_ARN" || "$TASK_ARN" == "None" ]]; then
  echo "Failed to start schema-init task." >&2
  exit 1
fi
TASK_ID="${TASK_ARN##*/}"
log "Task started: $TASK_ID"

LOG_STREAM="backend/backend/${TASK_ID}"
log "Waiting for the app to start (polling CloudWatch Logs, up to ~3 min)..."
STARTED="false"
for i in $(seq 1 45); do
  if aws logs get-log-events --log-group-name "$LOG_GROUP" --log-stream-name "$LOG_STREAM" --output text 2>/dev/null \
      | grep -q "Started BidverseApplication"; then
    STARTED="true"
    break
  fi
  LAST_STATUS="$(aws ecs describe-tasks --cluster "$CLUSTER_NAME" --tasks "$TASK_ARN" --query 'tasks[0].lastStatus' --output text 2>/dev/null || true)"
  if [[ "$LAST_STATUS" == "STOPPED" ]]; then
    log "Task stopped early. Log tail:"
    aws logs get-log-events --log-group-name "$LOG_GROUP" --log-stream-name "$LOG_STREAM" --output text 2>/dev/null | tail -50
    exit 1
  fi
  sleep 4
done

if [[ "$STARTED" != "true" ]]; then
  echo "Timed out waiting for schema creation. Check CloudWatch Logs group $LOG_GROUP, stream $LOG_STREAM." >&2
  exit 1
fi
log "Schema created/validated successfully."

log "Stopping the one-off task..."
aws ecs stop-task --cluster "$CLUSTER_NAME" --task "$TASK_ARN" --reason "schema bootstrap complete" >/dev/null
aws ecs wait tasks-stopped --cluster "$CLUSTER_NAME" --tasks "$TASK_ARN"

log "Schema init complete."
