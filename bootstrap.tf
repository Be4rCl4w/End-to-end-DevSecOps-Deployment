terraform {
  required_providers {
    azurerm = {
      source = "hashicorp/azurerm"
      version = ">=4.81.0"
    }

    azuread = {
      source = "hashicorp/azuread"
      version = ">=3.5.0"
    }
  }
}

provider "azuread" {}
provider "azurerm" {
  features {}
}

data "azurerm_client_config" "current" {}

data "azurerm_subscription" "primary" {}

variable "github_org" {
  type    = string
  default = "Be4rCl4w@121987346"
}

variable "github_repo" {
  type    = string
  default = "End-to-end-DevSecOps-Deployment@1475524209"
}

variable "environment_name" {
  description = "GitHub environment used by the deploy and remediate jobs (case-sensitive)"
  type        = string
  default     = "production"
}

resource "azurerm_resource_group" rg {
  name = "rg-tfstate"
  location = "North Europe"
}

#resource "azurerm_storage_account" "tfstate" {
  #name                = "sttfstate1unique123"
  #resource_group_name = azurerm_resource_group.rg.name
  #location            = azurerm_resource_group.rg.location

  #account_tier             = "Standard"
  #account_replication_type = "LRS"
  #shared_access_key_enabled = false
  #default_to_oauth_authentication = true

  #allow_nested_items_to_be_public = false
  #min_tls_version                  = "TLS1_2"

  #blob_properties {
  #  versioning_enabled = true
  #}
#}

#resource "azurerm_storage_container" "tfstate" {
  #name                  = "tfstate"
  #storage_account_id    = azurerm_storage_account.tfstate.id
  #container_access_type = "private"
#}

locals {
  issuer   = "https://token.actions.githubusercontent.com"
  audience = ["api://AzureADTokenExchange"]
  repo     = "${var.github_org}/${var.github_repo}"
}

# ---------------------------------------------------------------------------
# Plan identity (read-only): PRs, pushes to main, scheduled drift detection
# ---------------------------------------------------------------------------
resource "azuread_application" "plan" {
  display_name = "gh-${var.github_repo}-terraform-plan"
  owners       = [data.azurerm_client_config.current.object_id]
}

resource "azuread_service_principal" "plan" {
  client_id = azuread_application.plan.client_id
  owners    = [data.azurerm_client_config.current.object_id]
}

resource "azuread_application_federated_identity_credential" "plan_pr" {
  application_id = azuread_application.plan.id
  display_name   = "github-pull-request"
  issuer         = local.issuer
  audiences      = local.audience
  subject        = "repo:${local.repo}:pull_request"
}

resource "azuread_application_federated_identity_credential" "plan_main" {
  application_id = azuread_application.deploy.id
  display_name   = "github-main-branch"
  issuer         = local.issuer
  audiences      = local.audience
  subject        = "repo:${local.repo}:ref:refs/heads/main"
}

resource "azurerm_role_definition" "cicd_plan" {
  name        = "DevSecOps Plan Reader"
  scope       = data.azurerm_subscription.primary.id
  description = "Read-only role for terraform plan and drift detection on the project's resource providers."

  permissions {
    actions = [
      "Microsoft.Resources/*/read",
      "Microsoft.Authorization/*/read",
      "Microsoft.ManagedIdentity/*/read",
      "Microsoft.Compute/*/read",
      "Microsoft.Network/*/read",
      "Microsoft.Storage/*/read",
      "Microsoft.Web/*/read",
      "Microsoft.KeyVault/*/read",
      "Microsoft.ContainerRegistry/*/read",
      "Microsoft.ContainerInstance/*/read",
      "Microsoft.PolicyInsights/*/read",
      "Microsoft.Insights/*/read",
      "Microsoft.OperationalInsights/*/read",
      # List actions are POST operations, so */read does not cover them.
      # The provider calls them while refreshing an App Service.
      "Microsoft.Web/sites/config/list/action",
      "Microsoft.Web/sites/backup/list/action"
    ]
    not_actions      = []
    data_actions     = []
    not_data_actions = []
  }

  assignable_scopes = [data.azurerm_subscription.primary.id]
}

resource "azurerm_role_assignment" "plan_custom_role" {
  scope                            = data.azurerm_subscription.primary.id
  role_definition_id               = azurerm_role_definition.cicd_plan.role_definition_resource_id
  principal_id                     = azuread_service_principal.plan.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# terraform plan takes a state lock, which writes to the blob
resource "azurerm_role_assignment" "plan_state" {
  scope                            = data.azurerm_subscription.primary.id  #azurerm_storage_account.tfstate.id
  role_definition_name             = "Storage Blob Data Contributor"
  principal_id                     = azuread_service_principal.plan.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# ---------------------------------------------------------------------------
# Deploy identity: only jobs that use the GitHub environment
# ---------------------------------------------------------------------------
resource "azuread_application" "deploy" {
  display_name = "gh-${var.github_repo}-terraform-deploy"
  owners       = [data.azurerm_client_config.current.object_id]
}

resource "azuread_service_principal" "deploy" {
  client_id = azuread_application.deploy.client_id
  owners    = [data.azurerm_client_config.current.object_id]
}

resource "azuread_application_federated_identity_credential" "deploy_env" {
  application_id = azuread_application.deploy.id
  display_name   = "github-env-${var.environment_name}"
  issuer         = local.issuer
  audiences      = local.audience
  subject        = "repo:${local.repo}:environment:${var.environment_name}"
}

resource "azuread_application_federated_identity_credential" "deploy_env_auto" {
  application_id = azuread_application.deploy.id
  display_name   = "github-env-production-auto"
  issuer         = local.issuer
  audiences      = local.audience
  subject        = "repo:${local.repo}:environment:production-auto"
}

# ----------------------------------------------------
# Deploy role: manage the project's resource providers
# ----------------------------------------------------
resource "azurerm_role_definition" "enterprise_cicd_role" {
  name        = "DevSecOps CICD Role"
  scope       = data.azurerm_subscription.primary.id
  description = "Least-privilege custom role for Terraform/CI/CD pipelines to provision core infrastructure, excluding authorization and role assignment capabilities."

  permissions {
    actions = [
      "Microsoft.Resources/deployments/*",
      "Microsoft.Resources/subscriptions/resourceGroups/*",
      "Microsoft.Resources/subscriptions/read",
      "Microsoft.Resources/subscriptions/providers/read",
      "Microsoft.ManagedIdentity/*",
      "Microsoft.Compute/*",
      "Microsoft.Network/*",
      "Microsoft.Storage/*",
      "Microsoft.Web/*",
      "Microsoft.KeyVault/*",
      "Microsoft.ContainerService/*",
      "Microsoft.ContainerRegistry/*",
      "Microsoft.ContainerInstance/*",
      "Microsoft.Authorization/policyAssignments/*",
      "Microsoft.Authorization/policyDefinitions/*",
      "Microsoft.Authorization/policyExemptions/*",
      "Microsoft.Authorization/policySetDefinitions/*",
      "Microsoft.PolicyInsights/*",
      "Microsoft.Insights/*",
      "Microsoft.OperationalInsights/*"
    ]
    not_actions = [
      "Microsoft.Authorization/roleAssignments/*",
      "Microsoft.Authorization/roleDefinitions/*",
      "Microsoft.Authorization/locks/*"
    ]
    data_actions     = []
    not_data_actions = []
  }

  assignable_scopes = [
    data.azurerm_subscription.primary.id
  ]
}

resource "azurerm_role_assignment" "deploy_custom_role" {
  scope                            = data.azurerm_subscription.primary.id
  role_definition_id               = azurerm_role_definition.enterprise_cicd_role.role_definition_resource_id
  principal_id                     = azuread_service_principal.deploy.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# ---------------------------------------------------------------------------
# Delegated role assignments: RBAC Administrator limited by an ABAC condition
# ---------------------------------------------------------------------------
resource "azurerm_role_assignment" "delegated_cicd_assignment" {
  scope                            = data.azurerm_subscription.primary.id
  role_definition_name             = "Role Based Access Control Administrator"
  principal_id                     = azuread_service_principal.deploy.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true

  condition_version = "2.0"

  # The pipeline may CREATE or DELETE role assignments only for these roles,
  # and only for service principals:
  #   Storage Blob Data Contributor  ba92f5b4-2d11-453d-a403-e96b0029c9fe
  #   AcrPull                        7f951dda-4ed3-4680-a7ca-43fe172d538d
  condition = <<-EOT
  (
    (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})
    )
    OR
    (
      @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {ba92f5b4-2d11-453d-a403-e96b0029c9fe, 7f951dda-4ed3-4680-a7ca-43fe172d538d} 
      AND
      @Request[Microsoft.Authorization/roleAssignments:PrincipalType] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}
    )
  )
  AND
  (
    (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})
    )
    OR
    (
      @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {ba92f5b4-2d11-453d-a403-e96b0029c9fe, 7f951dda-4ed3-4680-a7ca-43fe172d538d} 
      AND
      @Resource[Microsoft.Authorization/roleAssignments:PrincipalType] ForAnyOfAnyValues:StringEqualsIgnoreCase {'ServicePrincipal'}
    )
  )
  EOT
}

resource "azurerm_role_assignment" "deploy_state" {
  scope                            = data.azurerm_subscription.primary.id  #azurerm_storage_account.tfstate.id
  role_definition_name             = "Storage Blob Data Contributor"
  principal_id                     = azuread_service_principal.deploy.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}


