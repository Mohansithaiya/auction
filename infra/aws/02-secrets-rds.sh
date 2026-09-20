#!/usr/bin/env bash
# Create the DB credentials secret and the RDS Postgres instance.
source "$(dirname "$0")/00-vars.sh"

: "${VPC_ID:?Run 01-network.sh first}"
: "${SUBNET_IDS:?Run 01-network.sh first}"
: "${RDS_SG_ID:?Run 01-network.sh first}"

# --- Secrets Manager: DB password ---
if aws secretsmanager describe-secret --secret-id "$SECRET_NAME" >/dev/null 2>&1; then
  log "Secret $SECRET_NAME already exists."
  DB_PASSWORD="$(aws secretsmanager get-secret-value --secret-id "$SECRET_NAME" --query SecretString --output text | python3 -c 'import json,sys; print(json.load(sys.stdin)["password"])')"
  EXISTING_HOST_ADMIN_PASSWORD="$(aws secretsmanager get-secret-value --secret-id "$SECRET_NAME" --query SecretString --output text | python3 -c 'import json,sys; print(json.load(sys.stdin).get("host_admin_password",""))')"
  HOST_ADMIN_PASSWORD="${HOST_ADMIN_PASSWORD:-$EXISTING_HOST_ADMIN_PASSWORD}"
  if [[ -z "$HOST_ADMIN_PASSWORD" ]]; then
    HOST_ADMIN_PASSWORD="$(aws secretsmanager get-random-password --password-length 20 --exclude-punctuation --require-each-included-type --output text --query RandomPassword)"
  fi
  if [[ "$HOST_ADMIN_PASSWORD" != "$EXISTING_HOST_ADMIN_PASSWORD" ]]; then
    SECRET_JSON=$(python3 -c "import json; print(json.dumps({'username':'${DB_USERNAME}','password':'${DB_PASSWORD}','host_admin_password':'${HOST_ADMIN_PASSWORD}'}))")
    aws secretsmanager put-secret-value --secret-id "$SECRET_NAME" --secret-string "$SECRET_JSON" >/dev/null
    log "Updated secret $SECRET_NAME with host_admin_password."
  fi
else
  DB_PASSWORD="$(aws secretsmanager get-random-password --password-length 32 --exclude-punctuation --require-each-included-type --output text --query RandomPassword)"
  HOST_ADMIN_PASSWORD="${HOST_ADMIN_PASSWORD:-$(aws secretsmanager get-random-password --password-length 20 --exclude-punctuation --require-each-included-type --output text --query RandomPassword)}"
  SECRET_JSON=$(python3 -c "import json; print(json.dumps({'username':'${DB_USERNAME}','password':'${DB_PASSWORD}','host_admin_password':'${HOST_ADMIN_PASSWORD}'}))")
  aws secretsmanager create-secret --name "$SECRET_NAME" --description "bidverse RDS credentials" --secret-string "$SECRET_JSON" >/dev/null
  log "Created secret $SECRET_NAME"
fi
SECRET_ARN="$(aws secretsmanager describe-secret --secret-id "$SECRET_NAME" --query ARN --output text)"
save_var SECRET_ARN "$SECRET_ARN"
log "Host admin password (save this, shown only now if newly generated): ${HOST_ADMIN_PASSWORD}"

# --- DB subnet group ---
SUBNET_GROUP_NAME="${PROJECT}-db-subnets"
if ! aws rds describe-db-subnet-groups --db-subnet-group-name "$SUBNET_GROUP_NAME" >/dev/null 2>&1; then
  IFS=',' read -ra SUBNET_ARR <<< "$SUBNET_IDS"
  aws rds create-db-subnet-group \
    --db-subnet-group-name "$SUBNET_GROUP_NAME" \
    --db-subnet-group-description "bidverse RDS subnet group" \
    --subnet-ids "${SUBNET_ARR[@]}" >/dev/null
  log "Created DB subnet group $SUBNET_GROUP_NAME"
else
  log "DB subnet group $SUBNET_GROUP_NAME already exists."
fi
save_var SUBNET_GROUP_NAME "$SUBNET_GROUP_NAME"

# --- RDS instance ---
if aws rds describe-db-instances --db-instance-identifier "$RDS_INSTANCE_ID" >/dev/null 2>&1; then
  log "RDS instance $RDS_INSTANCE_ID already exists."
else
  log "Creating RDS instance $RDS_INSTANCE_ID (this takes several minutes)..."
  aws rds create-db-instance \
    --db-instance-identifier "$RDS_INSTANCE_ID" \
    --db-instance-class db.t4g.micro \
    --engine postgres \
    --engine-version 16.4 \
    --allocated-storage 20 \
    --storage-type gp3 \
    --db-name "$DB_NAME" \
    --master-username "$DB_USERNAME" \
    --master-user-password "$DB_PASSWORD" \
    --vpc-security-group-ids "$RDS_SG_ID" \
    --db-subnet-group-name "$SUBNET_GROUP_NAME" \
    --backup-retention-period 1 \
    --no-publicly-accessible \
    --no-multi-az \
    --storage-encrypted \
    --tags Key=project,Value="$PROJECT" >/dev/null
fi

log "Waiting for RDS instance to become available..."
aws rds wait db-instance-available --db-instance-identifier "$RDS_INSTANCE_ID"

RDS_ENDPOINT="$(aws rds describe-db-instances --db-instance-identifier "$RDS_INSTANCE_ID" --query 'DBInstances[0].Endpoint.Address' --output text)"
RDS_PORT="$(aws rds describe-db-instances --db-instance-identifier "$RDS_INSTANCE_ID" --query 'DBInstances[0].Endpoint.Port' --output text)"
save_var RDS_ENDPOINT "$RDS_ENDPOINT"
save_var RDS_PORT "$RDS_PORT"
save_var DB_JDBC_URL "jdbc:postgresql://${RDS_ENDPOINT}:${RDS_PORT}/${DB_NAME}"

log "RDS ready at ${RDS_ENDPOINT}:${RDS_PORT}, db=${DB_NAME}"
