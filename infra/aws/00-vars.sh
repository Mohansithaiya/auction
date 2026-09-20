#!/usr/bin/env bash
# Shared config + helpers for all bidverse AWS deploy scripts.
# Source this at the top of every numbered script: `source "$(dirname "$0")/00-vars.sh"`

set -euo pipefail

export AWS_PAGER=""
export PROJECT="bidverse"
export AWS_REGION="${AWS_REGION:-us-east-1}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE_FILE="$SCRIPT_DIR/.env.aws"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

# Load any previously saved resource IDs from earlier script runs.
if [[ -f "$STATE_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$STATE_FILE"
fi

ACCOUNT_ID="${ACCOUNT_ID:-$(aws sts get-caller-identity --query Account --output text)}"

# save_var NAME VALUE — persist a resource id/value into the shared state file,
# replacing any prior line for the same NAME. Also exports it in this shell.
save_var() {
  local name="$1" value="$2"
  export "$name=$value"
  touch "$STATE_FILE"
  if grep -q "^export ${name}=" "$STATE_FILE" 2>/dev/null; then
    local tmp
    tmp="$(mktemp)"
    grep -v "^export ${name}=" "$STATE_FILE" > "$tmp" || true
    mv "$tmp" "$STATE_FILE"
  fi
  echo "export ${name}=\"${value}\"" >> "$STATE_FILE"
}

log() { echo "[$(date +%H:%M:%S)] $*" >&2; }

save_var ACCOUNT_ID "$ACCOUNT_ID"
save_var AWS_REGION "$AWS_REGION"

VPC_ID_DEFAULT_LOOKUP=""
CLUSTER_NAME="${PROJECT}-cluster"
ECR_REPO_NAME="${PROJECT}-backend"
RDS_INSTANCE_ID="${PROJECT}-db"
DB_NAME="bidverse"
DB_USERNAME="bidverse_app"
SECRET_NAME="${PROJECT}/rds-credentials"
IMAGES_BUCKET="${PROJECT}-product-images-${ACCOUNT_ID}"
FRONTEND_BUCKET="${PROJECT}-frontend-${ACCOUNT_ID}"
ALB_NAME="${PROJECT}-alb"
TG_NAME="${PROJECT}-tg"
LOG_GROUP="/ecs/${PROJECT}-backend"
TASK_FAMILY="${PROJECT}-backend"
TASK_EXEC_ROLE_NAME="${PROJECT}-ecs-task-execution-role"
TASK_ROLE_NAME="${PROJECT}-ecs-task-role"

# Host (admin) account seeded on backend startup by HostAdminSeeder.
# Override by exporting HOST_ADMIN_EMAIL/HOST_ADMIN_NAME/HOST_ADMIN_PHONE before running the scripts.
export HOST_ADMIN_EMAIL="${HOST_ADMIN_EMAIL:-host@bidverse.local}"
export HOST_ADMIN_NAME="${HOST_ADMIN_NAME:-Admin}"
export HOST_ADMIN_PHONE="${HOST_ADMIN_PHONE:-0000000000}"
