#!/usr/bin/env bash
# Create the ECR repo (if missing), build the backend Docker image, and push it.
source "$(dirname "$0")/00-vars.sh"

if ! aws ecr describe-repositories --repository-names "$ECR_REPO_NAME" >/dev/null 2>&1; then
  aws ecr create-repository --repository-name "$ECR_REPO_NAME" --image-scanning-configuration scanOnPush=true >/dev/null
  log "Created ECR repo $ECR_REPO_NAME"
else
  log "ECR repo $ECR_REPO_NAME already exists."
fi

ECR_URI="${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com/${ECR_REPO_NAME}"
save_var ECR_URI "$ECR_URI"

IMAGE_TAG="$(cd "$REPO_ROOT" && git rev-parse --short HEAD 2>/dev/null || date +%s)"
save_var IMAGE_TAG "$IMAGE_TAG"

log "Logging in to ECR..."
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"

log "Building backend image (linux/arm64, native - Fargate task runs on Graviton) tag=$IMAGE_TAG..."
docker build --platform linux/arm64 -t "${ECR_URI}:${IMAGE_TAG}" -t "${ECR_URI}:latest" "$REPO_ROOT/backend"

log "Pushing image to ECR..."
docker push "${ECR_URI}:${IMAGE_TAG}"
docker push "${ECR_URI}:latest"

log "Image pushed: ${ECR_URI}:${IMAGE_TAG}"
