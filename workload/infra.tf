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

resource "azurerm_resource_group" rg {
  name = "DevSecOps-RG"
  location = "North Europe"
}

resource "azurerm_virtual_network" "vnet" {
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  name                = "demo_vnet"
  address_space       = ["10.0.0.0/16"]
}

locals {
  subnets = {
    "subnet1" = {
      address_prefix = "10.0.0.0/24"
      delegate = true
    }
    "subnet2" = {
      address_prefix = "10.0.1.0/24"
      delegate = false
    }
  }
}

resource "azurerm_subnet" "vnet_subnets" {
  for_each             = local.subnets
  name                 = each.key
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = [each.value.address_prefix]

  # Conditionally add delegation block using dynamic
  dynamic "delegation" {
    for_each = each.value.delegate ? [1] : []

    content {
      name = "app-service-delegation"

      service_delegation {
        name    = "Microsoft.Web/serverFarms"
        actions = ["Microsoft.Network/virtualNetworks/subnets/action"]
      }
    }
  }
}

#resource "azurerm_container_registry" "acr" {
  #name                          = "myghrunneracr123"
  #resource_group_name           = azurerm_resource_group.rg.name
  #location                      = azurerm_resource_group.rg.location
  #sku                           = "Standard"
  #admin_enabled                 = false
  #public_network_access_enabled = false
  #anonymous_pull_enabled        = false
#}

#resource "azurerm_key_vault" "kv" {
  #name                      = "Deeamo-kv213"
  #location                  = azurerm_resource_group.rg.location
  #resource_group_name       = azurerm_resource_group.rg.name
  #tenant_id                 = data.azurerm_client_config.current.tenant_id
  #sku_name                  = "standard"
  #rbac_authorization_enabled  = true 
  #public_network_access_enabled = false
#}

resource "azurerm_user_assigned_identity" "ACI" {
  name                = "ACI-identity"
  location                  = azurerm_resource_group.rg.location
  resource_group_name       = azurerm_resource_group.rg.name
}

resource "azurerm_role_assignment" "ACI-id" {
  scope                = azurerm_resource_group.rg.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.ACI.principal_id
  principal_type       = "ServicePrincipal"
}

#resource "azurerm_storage_account" "tfstate" {
  #name                = "demounique123425"
  #resource_group_name = azurerm_resource_group.rg.name
  #location            = azurerm_resource_group.rg.location

  #account_tier             = "Standard"
  #account_replication_type = "LRS"
  #shared_access_key_enabled = false
  #default_to_oauth_authentication = true

  #allow_nested_items_to_be_public = false
  #min_tls_version                  = "TLS1_2"

  #blob_properties {
    #versioning_enabled = true
 #}
#}

#resource "azurerm_storage_container" "tfstate" {
  #name                  = "mi-unique0098"
  #storage_account_id    = azurerm_storage_account.tfstate.id
  #container_access_type = "private"
#}

resource "azurerm_service_plan" "demo_plan" {
  name                = "bearclaw-plan"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  os_type             = "Linux"
  sku_name            = "P0v3"
}

resource "azurerm_linux_web_app" "webapp" {
  name                = "bearclaw"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  service_plan_id     = azurerm_service_plan.demo_plan.id

  site_config {
    always_on                         = true
    minimum_tls_version               = "1.2"
    ftps_state                        = "Disabled"
    http2_enabled                     = true
    health_check_path                 = "/healthz"
    health_check_eviction_time_in_min = 5
    vnet_route_all_enabled            = true

    application_stack {
      node_version = "24-lts"
    }
    
  }


  https_only                                     = true
  public_network_access_enabled                  = false
  virtual_network_subnet_id                      = azurerm_subnet.vnet_subnets["subnet1"].id
  ftp_publish_basic_authentication_enabled       = false
  webdeploy_publish_basic_authentication_enabled = false

  identity {
    type = "SystemAssigned"
  }
  app_settings = {
    "SCM_DO_BUILD_DURING_DEPLOYMENT"             = "false"
  }

}