[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)]
    [string] $SubscriptionId,

    [Parameter(Mandatory = $true)]
    [string] $GuardrailName,

    [Parameter()]
    [string] $AssignmentScope,

    [Parameter()]
    [string] $PolicyDefinitionName = "deny-delete-foundry-guardrail",

    [Parameter()]
    [string] $AssignmentName = "deny-delete-foundry-guardrail-MyDefaultPolicy",

    [Parameter()]
    [string] $WritePolicyDefinitionName = "deny-modify-foundry-guardrail",

    [Parameter()]
    [string] $WriteAssignmentName = "deny-modify-foundry-guardrail-MyDefaultPolicy",

    [Parameter()]
    [string] $RequireDeploymentPolicyDefinitionName = "require-foundry-guardrail-on-deployments",

    [Parameter()]
    [string] $RequireDeploymentAssignmentName = "require-foundry-guardrail-on-deployments"
)

$ErrorActionPreference = "Stop"

function Invoke-AzCli {
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $Arguments
    )

    $commandText = "az " + ($Arguments -join " ")
    Write-Host $commandText
    & az @Arguments

    if ($LASTEXITCODE -ne 0) {
        throw "Azure CLI command failed with exit code $($LASTEXITCODE): $commandText"
    }
}

if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
    throw "Azure CLI is required. Install it from https://learn.microsoft.com/cli/azure/install-azure-cli and run 'az login'."
}

if (-not $SubscriptionId) {
    $SubscriptionId = (& az account show --query id -o tsv)
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($SubscriptionId)) {
        throw "Could not determine the active Azure subscription. Pass -SubscriptionId or run 'az login' and select a subscription."
    }
}

if (-not $AssignmentScope) {
    $AssignmentScope = "/subscriptions/$SubscriptionId"
}

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$policyPath = Join-Path $scriptRoot "policy-definition.json"
$writePolicyPath = Join-Path $scriptRoot "policy-definition-deny-write.json"
$requireDeploymentPolicyPath = Join-Path $scriptRoot "policy-definition-require-deployment-guardrail.json"
$assignmentParametersPath = Join-Path ([System.IO.Path]::GetTempPath()) "$AssignmentName.parameters.json"
$writeAssignmentParametersPath = Join-Path ([System.IO.Path]::GetTempPath()) "$WriteAssignmentName.parameters.json"
$requireDeploymentAssignmentParametersPath = Join-Path ([System.IO.Path]::GetTempPath()) "$RequireDeploymentAssignmentName.parameters.json"
$policyDefinitionId = "/subscriptions/$SubscriptionId/providers/Microsoft.Authorization/policyDefinitions/$PolicyDefinitionName"
$policyDefinitionUri = "https://management.azure.com${policyDefinitionId}?api-version=2023-04-01"
$writePolicyDefinitionId = "/subscriptions/$SubscriptionId/providers/Microsoft.Authorization/policyDefinitions/$WritePolicyDefinitionName"
$writePolicyDefinitionUri = "https://management.azure.com${writePolicyDefinitionId}?api-version=2023-04-01"
$requireDeploymentPolicyDefinitionId = "/subscriptions/$SubscriptionId/providers/Microsoft.Authorization/policyDefinitions/$RequireDeploymentPolicyDefinitionName"
$requireDeploymentPolicyDefinitionUri = "https://management.azure.com${requireDeploymentPolicyDefinitionId}?api-version=2023-04-01"

if (-not (Test-Path $policyPath)) {
    throw "Policy definition file not found: $policyPath"
}

if (-not (Test-Path $writePolicyPath)) {
    throw "Policy definition file not found: $writePolicyPath"
}

if (-not (Test-Path $requireDeploymentPolicyPath)) {
    throw "Policy definition file not found: $requireDeploymentPolicyPath"
}

$assignmentParameters = @{
    guardrailName = @{
        value = $GuardrailName
    }
    effect = @{
        value = "denyAction"
    }
} | ConvertTo-Json -Depth 10

$writeAssignmentParameters = @{
    guardrailName = @{
        value = $GuardrailName
    }
    effect = @{
        value = "deny"
    }
} | ConvertTo-Json -Depth 10

$requireDeploymentAssignmentParameters = @{
    requiredGuardrailName = @{
        value = $GuardrailName
    }
    effect = @{
        value = "deny"
    }
} | ConvertTo-Json -Depth 10

Set-Content -Path $assignmentParametersPath -Value $assignmentParameters -Encoding utf8
Set-Content -Path $writeAssignmentParametersPath -Value $writeAssignmentParameters -Encoding utf8
Set-Content -Path $requireDeploymentAssignmentParametersPath -Value $requireDeploymentAssignmentParameters -Encoding utf8

try {
    Invoke-AzCli -Arguments @("account", "set", "--subscription", $SubscriptionId)

    if ($PSCmdlet.ShouldProcess($policyDefinitionId, "Create or update Azure Policy definition")) {
        Invoke-AzCli -Arguments @(
            "rest",
            "--method", "put",
            "--uri", $policyDefinitionUri,
            "--body", "@$policyPath"
        )
    }

    if ($PSCmdlet.ShouldProcess($writePolicyDefinitionId, "Create or update Azure Policy definition")) {
        Invoke-AzCli -Arguments @(
            "rest",
            "--method", "put",
            "--uri", $writePolicyDefinitionUri,
            "--body", "@$writePolicyPath"
        )
    }

    if ($PSCmdlet.ShouldProcess($requireDeploymentPolicyDefinitionId, "Create or update Azure Policy definition")) {
        Invoke-AzCli -Arguments @(
            "rest",
            "--method", "put",
            "--uri", $requireDeploymentPolicyDefinitionUri,
            "--body", "@$requireDeploymentPolicyPath"
        )
    }

    if ($PSCmdlet.ShouldProcess($AssignmentScope, "Assign Azure Policy definition for delete protection")) {
        Invoke-AzCli -Arguments @(
            "policy", "assignment", "create",
            "--name", $AssignmentName,
            "--display-name", "Deny deletion of Foundry guardrail $GuardrailName",
            "--description", "Prevents direct deletion of the Azure AI Foundry guardrail / RAI policy named $GuardrailName.",
            "--scope", $AssignmentScope,
            "--policy", $policyDefinitionId,
            "--params", "@$assignmentParametersPath",
            "--only-show-errors"
        )
    }

    if ($PSCmdlet.ShouldProcess($AssignmentScope, "Assign Azure Policy definition for modification protection")) {
        Invoke-AzCli -Arguments @(
            "policy", "assignment", "create",
            "--name", $WriteAssignmentName,
            "--display-name", "Deny modifications to Foundry guardrail $GuardrailName",
            "--description", "Prevents create or update operations against the Azure AI Foundry guardrail / RAI policy named $GuardrailName.",
            "--scope", $AssignmentScope,
            "--policy", $writePolicyDefinitionId,
            "--params", "@$writeAssignmentParametersPath",
            "--only-show-errors"
        )
    }

    if ($PSCmdlet.ShouldProcess($AssignmentScope, "Assign Azure Policy definition for model deployment guardrail enforcement")) {
        Invoke-AzCli -Arguments @(
            "policy", "assignment", "create",
            "--name", $RequireDeploymentAssignmentName,
            "--display-name", "Require Foundry guardrail $GuardrailName on model deployments",
            "--description", "Denies Azure AI model deployments unless their RAI policy is set to $GuardrailName.",
            "--scope", $AssignmentScope,
            "--policy", $requireDeploymentPolicyDefinitionId,
            "--params", "@$requireDeploymentAssignmentParametersPath",
            "--only-show-errors"
        )
    }

    Write-Host ""
    Write-Host "Policy assignments complete."
    Write-Host "Assignment scope: $AssignmentScope"
    Write-Host "Protected guardrail: $GuardrailName"
    Write-Host "Required deployment guardrail: $GuardrailName"
}
finally {
    Remove-Item -Path $assignmentParametersPath -Force -ErrorAction SilentlyContinue
    Remove-Item -Path $writeAssignmentParametersPath -Force -ErrorAction SilentlyContinue
    Remove-Item -Path $requireDeploymentAssignmentParametersPath -Force -ErrorAction SilentlyContinue
}
