#!/usr/bin/env bash
# Shared helper to (re)register the ECS task definition and roll the service if it exists.
# Requires 00-vars.sh to already be sourced. Usage: register_task_definition "<cors-origins-csv>"

register_task_definition() {
  local cors_origins="$1"
  : "${ECR_URI:?Run 05-ecr-build-push.sh first}"
  : "${IMAGE_TAG:?Run 05-ecr-build-push.sh first}"
  : "${SECRET_ARN:?Run 02-secrets-rds.sh first}"
  : "${TASK_EXEC_ROLE_ARN:?}"
  : "${TASK_ROLE_ARN:?}"

  cat > /tmp/bidverse-taskdef.json <<EOF
{
  "family": "${TASK_FAMILY}",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "512",
  "memory": "1024",
  "runtimePlatform": {"cpuArchitecture": "ARM64", "operatingSystemFamily": "LINUX"},
  "executionRoleArn": "${TASK_EXEC_ROLE_ARN}",
  "taskRoleArn": "${TASK_ROLE_ARN}",
  "containerDefinitions": [
    {
      "name": "backend",
      "image": "${ECR_URI}:${IMAGE_TAG}",
      "portMappings": [{"containerPort": 8080, "protocol": "tcp"}],
      "essential": true,
      "environment": [
        {"name": "SPRING_PROFILES_ACTIVE", "value": "production"},
        {"name": "SERVER_SERVLET_CONTEXT_PATH", "value": "/api"},
        {"name": "PORT", "value": "8080"},
        {"name": "SPRING_DATASOURCE_URL", "value": "${DB_JDBC_URL}"},
        {"name": "AWS_S3_BUCKET", "value": "${IMAGES_BUCKET}"},
        {"name": "AWS_REGION", "value": "${AWS_REGION}"},
        {"name": "APP_CORS_ALLOWED_ORIGINS", "value": "${cors_origins}"},
        {"name": "HOST_ADMIN_EMAIL", "value": "${HOST_ADMIN_EMAIL}"},
        {"name": "HOST_ADMIN_NAME", "value": "${HOST_ADMIN_NAME}"},
        {"name": "HOST_ADMIN_PHONE", "value": "${HOST_ADMIN_PHONE}"}
      ],
      "secrets": [
        {"name": "SPRING_DATASOURCE_USERNAME", "valueFrom": "${SECRET_ARN}:username::"},
        {"name": "SPRING_DATASOURCE_PASSWORD", "valueFrom": "${SECRET_ARN}:password::"},
        {"name": "HOST_ADMIN_PASSWORD", "valueFrom": "${SECRET_ARN}:host_admin_password::"}
      ],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "${LOG_GROUP}",
          "awslogs-region": "${AWS_REGION}",
          "awslogs-stream-prefix": "backend"
        }
      }
    }
  ]
}
EOF

  local revision_arn
  revision_arn="$(aws ecs register-task-definition --cli-input-json file:///tmp/bidverse-taskdef.json --query 'taskDefinition.taskDefinitionArn' --output text)"
  save_var TASK_DEF_ARN "$revision_arn"
  log "Registered task definition: $revision_arn"

  if aws ecs describe-services --cluster "$CLUSTER_NAME" --services "${PROJECT}-service" --query 'services[0].status' --output text 2>/dev/null | grep -q ACTIVE; then
    log "Rolling ECS service to new task definition..."
    aws ecs update-service --cluster "$CLUSTER_NAME" --service "${PROJECT}-service" --task-definition "$revision_arn" --force-new-deployment >/dev/null
  fi
}
