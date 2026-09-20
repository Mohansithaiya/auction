#!/usr/bin/env bash
# Look up the default VPC/subnets and create the 3 security groups bidverse needs.
source "$(dirname "$0")/00-vars.sh"

log "Looking up default VPC..."
VPC_ID="$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text)"
if [[ "$VPC_ID" == "None" || -z "$VPC_ID" ]]; then
  echo "No default VPC found in $AWS_REGION. Create one or edit this script to use an existing VPC." >&2
  exit 1
fi
save_var VPC_ID "$VPC_ID"
log "Using VPC $VPC_ID"

SUBNET_IDS="$(aws ec2 describe-subnets --filters Name=vpc-id,Values="$VPC_ID" Name=default-for-az,Values=true \
  --query 'Subnets[].SubnetId' --output text | tr '\t' ',')"
if [[ -z "$SUBNET_IDS" ]]; then
  echo "No default subnets found in VPC $VPC_ID." >&2
  exit 1
fi
save_var SUBNET_IDS "$SUBNET_IDS"
log "Using subnets: $SUBNET_IDS"

# create_sg NAME DESCRIPTION -> echoes the security group id (existing or newly created)
create_sg() {
  local name="$1" desc="$2"
  local sg_id
  sg_id="$(aws ec2 describe-security-groups --filters Name=group-name,Values="$name" Name=vpc-id,Values="$VPC_ID" \
    --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null || true)"
  if [[ "$sg_id" == "None" || -z "$sg_id" ]]; then
    sg_id="$(aws ec2 create-security-group --group-name "$name" --description "$desc" --vpc-id "$VPC_ID" --query 'GroupId' --output text)"
    log "Created security group $name ($sg_id)"
  else
    log "Security group $name already exists ($sg_id)"
  fi
  echo "$sg_id"
}

ALB_SG_ID="$(create_sg "${PROJECT}-alb-sg" "bidverse ALB: public HTTP in")"
save_var ALB_SG_ID "$ALB_SG_ID"

ECS_SG_ID="$(create_sg "${PROJECT}-ecs-sg" "bidverse ECS tasks: 8080 from ALB only")"
save_var ECS_SG_ID "$ECS_SG_ID"

RDS_SG_ID="$(create_sg "${PROJECT}-rds-sg" "bidverse RDS: 5432 from ECS tasks only")"
save_var RDS_SG_ID "$RDS_SG_ID"

# authorize_once SG_ID PROTOCOL PORT SOURCE_SG_OR_CIDR IS_CIDR
authorize_once() {
  local sg="$1" proto="$2" port="$3" source="$4" is_cidr="$5"
  local exists
  if [[ "$is_cidr" == "cidr" ]]; then
    exists="$(aws ec2 describe-security-groups --group-ids "$sg" \
      --query "SecurityGroups[0].IpPermissions[?FromPort==\`${port}\`] | [?IpRanges[?CidrIp=='${source}']] | length(@)" --output text)"
  else
    exists="$(aws ec2 describe-security-groups --group-ids "$sg" \
      --query "SecurityGroups[0].IpPermissions[?FromPort==\`${port}\`] | [?UserIdGroupPairs[?GroupId=='${source}']] | length(@)" --output text)"
  fi
  if [[ "$exists" != "0" ]]; then
    log "Rule already present on $sg for port $port from $source"
    return
  fi
  if [[ "$is_cidr" == "cidr" ]]; then
    aws ec2 authorize-security-group-ingress --group-id "$sg" --protocol "$proto" --port "$port" --cidr "$source" >/dev/null
  else
    aws ec2 authorize-security-group-ingress --group-id "$sg" --protocol "$proto" --port "$port" --source-group "$source" >/dev/null
  fi
  log "Authorized $sg: port $port from $source"
}

authorize_once "$ALB_SG_ID" tcp 80 "0.0.0.0/0" cidr
authorize_once "$ECS_SG_ID" tcp 8080 "$ALB_SG_ID" sg
authorize_once "$RDS_SG_ID" tcp 5432 "$ECS_SG_ID" sg

log "Network setup complete."
