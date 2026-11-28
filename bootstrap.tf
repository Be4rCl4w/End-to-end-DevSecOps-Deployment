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

resource "azurerm_storage_account" "tfstate" {
  name                = "sttfstate1unique123"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location

  account_tier             = "Standard"
  account_replication_type = "LRS"
  shared_access_key_enabled = false
  default_to_oauth_authentication = true

  allow_nested_items_to_be_public = false
  min_tls_version                  = "TLS1_2"

  blob_properties {
    versioning_enabled = true
  }
}

resource "azurerm_storage_container" "tfstate" {
  name                  = "tfstate"
  storage_account_id    = azurerm_storage_account.tfstate.id
  container_access_type = "private"
}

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
  application_id = azuread_application.plan.id
  display_name   = "github-main-branch"
  issuer         = local.issuer
  audiences      = local.audience
  subject        = "repo:${local.repo}:ref:refs/heads/main"
}

resource "azurerm_role_assignment" "plan_reader" {
  scope                            = data.azurerm_subscription.primary.id
  role_definition_name             = "Reader"
  principal_id                     = azuread_service_principal.plan.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

# terraform plan takes a state lock, which writes to the blob
resource "azurerm_role_assignment" "plan_state" {
  scope                            = azurerm_storage_account.tfstate.id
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

resource "azurerm_role_assignment" "deploy_contributor" {
  scope                            = data.azurerm_subscription.primary.id
  role_definition_name             = "Contributor"
  principal_id                     = azuread_service_principal.deploy.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "deploy_state" {
  scope                            = azurerm_storage_account.tfstate.id
  role_definition_name             = "Storage Blob Data Contributor"
  principal_id                     = azuread_service_principal.deploy.object_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

