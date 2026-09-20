#!/usr/bin/env bash
# Reverse-order deletion of everything the numbered scripts created.
# Safe to re-run: every step tolerates "already gone" errors.
source "$(dirname "$0")/00-vars.sh"

read -r -p "This will permanently delete all bidverse AWS resources (RDS data included). Type 'yes' to continue: " CONFIRM
if [[ "$CONFIRM" != "yes" ]]; then
  echo "Aborted."
  exit 1
fi

SERVICE_NAME="${PROJECT}-service"

log "Deleting CloudFront distribution..."
if [[ -n "${DIST_ID:-}" ]]; then
  DIST_CONFIG="$(aws cloudfront get-distribution-config --id "$DIST_ID" 2>/dev/null || true)"
  if [[ -n "$DIST_CONFIG" ]]; then
    ETAG="$(echo "$DIST_CONFIG" | python3 -c 'import json,sys; print(json.load(sys.stdin)["ETag"])')"
    IS_ENABLED="$(echo "$DIST_CONFIG" | python3 -c 'import json,sys; print(json.load(sys.stdin)["DistributionConfig"]["Enabled"])')"
    if [[ "$IS_ENABLED" == "True" ]]; then
      echo "$DIST_CONFIG" | python3 -c 'import json,sys; c=json.load(sys.stdin)["DistributionConfig"]; c["Enabled"]=False; print(json.dumps(c))' > /tmp/bidverse-cf-disable.json
      ETAG="$(aws cloudfront update-distribution --id "$DIST_ID" --distribution-config file:///tmp/bidverse-cf-disable.json --if-match "$ETAG" --query 'ETag' --output text)"
      log "Disabled distribution $DIST_ID, waiting for it to deploy before deletion (can take several minutes)..."
      aws cloudfront wait distribution-deployed --id "$DIST_ID"
    fi
    aws cloudfront delete-distribution --id "$DIST_ID" --if-match "$ETAG" 2>/dev/null || log "Distribution already deleted or delete failed (may need another pass)."
  fi
fi
if [[ -n "${OAC_ID:-}" ]]; then
  OAC_ETAG="$(aws cloudfront get-origin-access-control --id "$OAC_ID" --query 'ETag' --output text 2>/dev/null || true)"
  [[ -n "$OAC_ETAG" ]] && aws cloudfront delete-origin-access-control --id "$OAC_ID" --if-match "$OAC_ETAG" 2>/dev/null || true
fi

log "Deleting ECS service and cluster..."
if aws ecs describe-services --cluster "$CLUSTER_NAME" --services "$SERVICE_NAME" --query 'services[0].status' --output text 2>/dev/null | grep -q ACTIVE; then
  aws ecs update-service --cluster "$CLUSTER_NAME" --service "$SERVICE_NAME" --desired-count 0 >/dev/null
  aws ecs delete-service --cluster "$CLUSTER_NAME" --service "$SERVICE_NAME" >/dev/null
fi
aws ecs delete-cluster --cluster "$CLUSTER_NAME" >/dev/null 2>&1 || true

log "Deleting load balancer, target group, listener..."
if [[ -n "${ALB_ARN:-}" ]]; then
  for l in $(aws elbv2 describe-listeners --load-balancer-arn "$ALB_ARN" --query 'Listeners[].ListenerArn' --output text 2>/dev/null); do
    aws elbv2 delete-listener --listener-arn "$l" 2>/dev/null || true
  done
  aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN" 2>/dev/null || true
  log "Waiting for ALB deletion before removing target group..."
  sleep 20
fi
[[ -n "${TG_ARN:-}" ]] && aws elbv2 delete-target-group --target-group-arn "$TG_ARN" 2>/dev/null || true

log "Deleting IAM roles..."
for role in "$TASK_EXEC_ROLE_NAME" "$TASK_ROLE_NAME"; do
  for policy in $(aws iam list-role-policies --role-name "$role" --query 'PolicyNames[]' --output text 2>/dev/null); do
    aws iam delete-role-policy --role-name "$role" --policy-name "$policy" 2>/dev/null || true
  done
  for arn in $(aws iam list-attached-role-policies --role-name "$role" --query 'AttachedPolicies[].PolicyArn' --output text 2>/dev/null); do
    aws iam detach-role-policy --role-name "$role" --policy-arn "$arn" 2>/dev/null || true
  done
  aws iam delete-role --role-name "$role" 2>/dev/null || true
done

log "Deleting ECR repo..."
aws ecr delete-repository --repository-name "$ECR_REPO_NAME" --force 2>/dev/null || true

log "Emptying and deleting S3 buckets..."
for b in "${IMAGES_BUCKET:-}" "${FRONTEND_BUCKET:-}"; do
  [[ -z "$b" ]] && continue
  aws s3 rm "s3://${b}" --recursive 2>/dev/null || true
  aws s3api delete-bucket --bucket "$b" 2>/dev/null || true
done

log "Deleting RDS instance (final snapshot skipped, this is a teardown)..."
if [[ -n "${RDS_INSTANCE_ID:-}" ]]; then
  aws rds delete-db-instance --db-instance-identifier "$RDS_INSTANCE_ID" --skip-final-snapshot >/dev/null 2>&1 || true
  log "Waiting for RDS deletion..."
  aws rds wait db-instance-deleted --db-instance-identifier "$RDS_INSTANCE_ID" 2>/dev/null || true
fi
[[ -n "${SUBNET_GROUP_NAME:-}" ]] && aws rds delete-db-subnet-group --db-subnet-group-name "$SUBNET_GROUP_NAME" 2>/dev/null || true

log "Deleting Secrets Manager secret..."
aws secretsmanager delete-secret --secret-id "$SECRET_NAME" --force-delete-without-recovery >/dev/null 2>&1 || true

log "Deleting CloudWatch log group..."
aws logs delete-log-group --log-group-name "$LOG_GROUP" 2>/dev/null || true

log "Deleting security groups..."
for sg in "${ALB_SG_ID:-}" "${ECS_SG_ID:-}" "${RDS_SG_ID:-}"; do
  [[ -z "$sg" ]] && continue
  aws ec2 delete-security-group --group-id "$sg" 2>/dev/null || log "Could not delete $sg yet (dependencies may still be releasing) - re-run teardown.sh in a minute."
done

log "Teardown complete. You may want to manually review the AWS Console for any leftovers before trusting this is fully clean."
