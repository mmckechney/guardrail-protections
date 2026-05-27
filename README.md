# Foundry guardrail protection


**NOTE:** This is anever changing area. Please also take a look at the growing library of built-in Foundry policies: 
[Built-in policy definitions for Foundry Tools](https://learn.microsoft.com/en-us/azure/ai-services/policy-reference)


This package creates and assigns custom Azure Policies that:

- prevent direct deletion of the Azure AI Foundry guardrail / Responsible AI policy named `MyDefaultPolicy`
- prevent direct modification of that guardrail
- require Azure AI model deployments to assign `MyDefaultPolicy` as their RAI policy

The policies target the Azure resource type `Microsoft.CognitiveServices/accounts/raiPolicies`:

- `policy-definition.json` uses Azure Policy's `denyAction` effect with `actionNames: ["delete"]` to block direct delete requests.
- `policy-definition-deny-write.json` uses Azure Policy's `deny` effect to block create or update requests for the matching guardrail name.
- `policy-definition-require-deployment-guardrail.json` uses Azure Policy's `deny` effect to block `Microsoft.CognitiveServices/accounts/deployments` resources when `raiPolicyName` is missing or is not `MyDefaultPolicy`.

Assign the policies after `MyDefaultPolicy` already exists. The modification-protection policy also blocks creating a guardrail with the protected name, because Azure Policy evaluates the resulting resource state for create and update requests.

After assignment, new or updated model deployments must include:

```json
{
  "properties": {
    "raiPolicyName": "MyDefaultPolicy"
  }
}
```

## Apply with PowerShell

```powershell
.\apply-policy.ps1 -SubscriptionId "<subscription-id>" -GuardrailName "<name>"
```

To assign at a narrower scope:

```powershell
.\apply-policy.ps1 `
  -SubscriptionId "<subscription-id>" `
  -GuardrailName "<name>" `
  -AssignmentScope "/subscriptions/<subscription-id>/resourceGroups/<resource-group-name>"
```

## Apply with Bash

```bash
./apply-policy.sh --subscription-id "<subscription-id>"  --guardrail-name  "<name>"
```

To assign at a narrower scope:

```bash
./apply-policy.sh \
  --subscription-id "<subscription-id>" \
  --guardrail-name  "<name>" \
  --assignment-scope "/subscriptions/<subscription-id>/resourceGroups/<resource-group-name>"
```

## Important limitation

These policies block direct deletion and direct modification of the `MyDefaultPolicy` guardrail resource, and block model deployments that do not reference it. Azure Policy `denyAction` does not prevent a child resource from being removed if its parent Azure AI account is deleted. To protect against parent-resource cascade deletion, also apply a `CanNotDelete` management lock to the parent `Microsoft.CognitiveServices/accounts` resource that contains the guardrail.
