#!/usr/bin/env bash
# Shared helper: CloudWatch log group, IAM task execution/task roles, ECS cluster.
# Requires 00-vars.sh already sourced. Sets TASK_EXEC_ROLE_ARN / TASK_ROLE_ARN.

ensure_ecs_foundation() {
  : "${SECRET_ARN:?Run 02-secrets-rds.sh first}"
  : "${IMAGES_BUCKET:?Run 03-s3-buckets.sh first}"

  aws logs create-log-group --log-group-name "$LOG_GROUP" 2>/dev/null || log "Log group $LOG_GROUP already exists."

  if ! aws iam get-role --role-name "$TASK_EXEC_ROLE_NAME" >/dev/null 2>&1; then
    aws iam create-role --role-name "$TASK_EXEC_ROLE_NAME" --assume-role-policy-document '{
      "Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ecs-tasks.amazonaws.com"},"Action":"sts:AssumeRole"}]
    }' >/dev/null
    aws iam attach-role-policy --role-name "$TASK_EXEC_ROLE_NAME" --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
    log "Created IAM role $TASK_EXEC_ROLE_NAME"
  else
    log "IAM role $TASK_EXEC_ROLE_NAME already exists."
  fi
  aws iam put-role-policy --role-name "$TASK_EXEC_ROLE_NAME" --policy-name secrets-read --policy-document "{
    \"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":\"secretsmanager:GetSecretValue\",\"Resource\":\"${SECRET_ARN}\"}]
  }" >/dev/null
  TASK_EXEC_ROLE_ARN="$(aws iam get-role --role-name "$TASK_EXEC_ROLE_NAME" --query 'Role.Arn' --output text)"
  save_var TASK_EXEC_ROLE_ARN "$TASK_EXEC_ROLE_ARN"

  if ! aws iam get-role --role-name "$TASK_ROLE_NAME" >/dev/null 2>&1; then
    aws iam create-role --role-name "$TASK_ROLE_NAME" --assume-role-policy-document '{
      "Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ecs-tasks.amazonaws.com"},"Action":"sts:AssumeRole"}]
    }' >/dev/null
    log "Created IAM role $TASK_ROLE_NAME"
  else
    log "IAM role $TASK_ROLE_NAME already exists."
  fi
  aws iam put-role-policy --role-name "$TASK_ROLE_NAME" --policy-name s3-product-images --policy-document "{
    \"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":[\"s3:PutObject\",\"s3:GetObject\"],\"Resource\":\"arn:aws:s3:::${IMAGES_BUCKET}/*\"}]
  }" >/dev/null
  TASK_ROLE_ARN="$(aws iam get-role --role-name "$TASK_ROLE_NAME" --query 'Role.Arn' --output text)"
  save_var TASK_ROLE_ARN "$TASK_ROLE_ARN"

  if ! aws ecs describe-clusters --clusters "$CLUSTER_NAME" --query 'clusters[0].status' --output text 2>/dev/null | grep -q ACTIVE; then
    aws ecs create-cluster --cluster-name "$CLUSTER_NAME" >/dev/null
    log "Created ECS cluster $CLUSTER_NAME"
  else
    log "ECS cluster $CLUSTER_NAME already exists."
  fi
}
