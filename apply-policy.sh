#!/usr/bin/env bash
set -euo pipefail

subscription_id="${SUBSCRIPTION_ID:-}"
assignment_scope="${ASSIGNMENT_SCOPE:-}"
guardrail_name="${GUARDRAIL_NAME:-MyDefaultPolicy}"
policy_definition_name="${POLICY_DEFINITION_NAME:-deny-delete-foundry-guardrail}"
assignment_name="${ASSIGNMENT_NAME:-deny-delete-foundry-guardrail-MyDefaultPolicy}"
write_policy_definition_name="${WRITE_POLICY_DEFINITION_NAME:-deny-modify-foundry-guardrail}"
write_assignment_name="${WRITE_ASSIGNMENT_NAME:-deny-modify-foundry-guardrail-MyDefaultPolicy}"
require_deployment_policy_definition_name="${REQUIRE_DEPLOYMENT_POLICY_DEFINITION_NAME:-require-foundry-guardrail-on-deployments}"
require_deployment_assignment_name="${REQUIRE_DEPLOYMENT_ASSIGNMENT_NAME:-require-foundry-guardrail-on-deployments}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --subscription-id)
      subscription_id="$2"
      shift 2
      ;;
    --assignment-scope)
      assignment_scope="$2"
      shift 2
      ;;
    --guardrail-name)
      guardrail_name="$2"
      shift 2
      ;;
    --policy-definition-name)
      policy_definition_name="$2"
      shift 2
      ;;
    --assignment-name)
      assignment_name="$2"
      shift 2
      ;;
    --write-policy-definition-name)
      write_policy_definition_name="$2"
      shift 2
      ;;
    --write-assignment-name)
      write_assignment_name="$2"
      shift 2
      ;;
    --require-deployment-policy-definition-name)
      require_deployment_policy_definition_name="$2"
      shift 2
      ;;
    --require-deployment-assignment-name)
      require_deployment_assignment_name="$2"
      shift 2
      ;;
    -h|--help)
      cat <<'EOF'
Usage: ./apply-policy.sh [options]

Options:
  --subscription-id <id>           Azure subscription where the custom policy definition is created.
  --assignment-scope <scope>       Assignment scope. Defaults to /subscriptions/<subscription-id>.
  --guardrail-name <name>          Guardrail / RAI policy name to protect. Defaults to MyDefaultPolicy.
  --policy-definition-name <name>  Custom delete-protection policy definition name.
  --assignment-name <name>         Delete-protection policy assignment name.
  --write-policy-definition-name <name>
                                  Custom modification-protection policy definition name.
  --write-assignment-name <name>   Modification-protection policy assignment name.
  --require-deployment-policy-definition-name <name>
                                  Custom deployment guardrail policy definition name.
  --require-deployment-assignment-name <name>
                                  Deployment guardrail policy assignment name.

Environment variables with matching uppercase names are also supported:
SUBSCRIPTION_ID, ASSIGNMENT_SCOPE, GUARDRAIL_NAME, POLICY_DEFINITION_NAME, ASSIGNMENT_NAME,
WRITE_POLICY_DEFINITION_NAME, WRITE_ASSIGNMENT_NAME, REQUIRE_DEPLOYMENT_POLICY_DEFINITION_NAME,
REQUIRE_DEPLOYMENT_ASSIGNMENT_NAME.
EOF
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if ! command -v az >/dev/null 2>&1; then
  echo "Azure CLI is required. Install it and run 'az login'." >&2
  exit 1
fi

if [[ -z "$subscription_id" ]]; then
  subscription_id="$(az account show --query id -o tsv)"
fi

if [[ -z "$subscription_id" ]]; then
  echo "Could not determine the active Azure subscription. Pass --subscription-id or run 'az login'." >&2
  exit 1
fi

if [[ -z "$assignment_scope" ]]; then
  assignment_scope="/subscriptions/$subscription_id"
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
policy_path="$script_dir/policy-definition.json"
write_policy_path="$script_dir/policy-definition-deny-write.json"
require_deployment_policy_path="$script_dir/policy-definition-require-deployment-guardrail.json"
assignment_parameters_path="$(mktemp)"
write_assignment_parameters_path="$(mktemp)"
require_deployment_assignment_parameters_path="$(mktemp)"
policy_definition_id="/subscriptions/$subscription_id/providers/Microsoft.Authorization/policyDefinitions/$policy_definition_name"
policy_definition_uri="https://management.azure.com$policy_definition_id?api-version=2023-04-01"
write_policy_definition_id="/subscriptions/$subscription_id/providers/Microsoft.Authorization/policyDefinitions/$write_policy_definition_name"
write_policy_definition_uri="https://management.azure.com$write_policy_definition_id?api-version=2023-04-01"
require_deployment_policy_definition_id="/subscriptions/$subscription_id/providers/Microsoft.Authorization/policyDefinitions/$require_deployment_policy_definition_name"
require_deployment_policy_definition_uri="https://management.azure.com$require_deployment_policy_definition_id?api-version=2023-04-01"

cleanup() {
  rm -f "$assignment_parameters_path"
  rm -f "$write_assignment_parameters_path"
  rm -f "$require_deployment_assignment_parameters_path"
}
trap cleanup EXIT

if [[ ! -f "$policy_path" ]]; then
  echo "Policy definition file not found: $policy_path" >&2
  exit 1
fi

if [[ ! -f "$write_policy_path" ]]; then
  echo "Policy definition file not found: $write_policy_path" >&2
  exit 1
fi

if [[ ! -f "$require_deployment_policy_path" ]]; then
  echo "Policy definition file not found: $require_deployment_policy_path" >&2
  exit 1
fi

cat > "$assignment_parameters_path" <<EOF
{
  "guardrailName": {
    "value": "$guardrail_name"
  },
  "effect": {
    "value": "denyAction"
  }
}
EOF

cat > "$write_assignment_parameters_path" <<EOF
{
  "guardrailName": {
    "value": "$guardrail_name"
  },
  "effect": {
    "value": "deny"
  }
}
EOF

cat > "$require_deployment_assignment_parameters_path" <<EOF
{
  "requiredGuardrailName": {
    "value": "$guardrail_name"
  },
  "effect": {
    "value": "deny"
  }
}
EOF

az account set --subscription "$subscription_id"

az rest \
  --method put \
  --uri "$policy_definition_uri" \
  --body "@$policy_path"

az rest \
  --method put \
  --uri "$write_policy_definition_uri" \
  --body "@$write_policy_path"

az rest \
  --method put \
  --uri "$require_deployment_policy_definition_uri" \
  --body "@$require_deployment_policy_path"

az policy assignment create \
  --name "$assignment_name" \
  --display-name "Deny deletion of Foundry guardrail $guardrail_name" \
  --description "Prevents direct deletion of the Azure AI Foundry guardrail / RAI policy named $guardrail_name." \
  --scope "$assignment_scope" \
  --policy "$policy_definition_id" \
  --params "@$assignment_parameters_path" \
  --only-show-errors

az policy assignment create \
  --name "$write_assignment_name" \
  --display-name "Deny modifications to Foundry guardrail $guardrail_name" \
  --description "Prevents create or update operations against the Azure AI Foundry guardrail / RAI policy named $guardrail_name." \
  --scope "$assignment_scope" \
  --policy "$write_policy_definition_id" \
  --params "@$write_assignment_parameters_path" \
  --only-show-errors

az policy assignment create \
  --name "$require_deployment_assignment_name" \
  --display-name "Require Foundry guardrail $guardrail_name on model deployments" \
  --description "Denies Azure AI model deployments unless their RAI policy is set to $guardrail_name." \
  --scope "$assignment_scope" \
  --policy "$require_deployment_policy_definition_id" \
  --params "@$require_deployment_assignment_parameters_path" \
  --only-show-errors

echo
echo "Policy assignments complete."
echo "Assignment scope: $assignment_scope"
echo "Protected guardrail: $guardrail_name"
echo "Required deployment guardrail: $guardrail_name"
