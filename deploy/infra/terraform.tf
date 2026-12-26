terraform {
  required_version = ">= 1.14"

  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.14"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.9"
    }
  }

  # Values come from backend.hcl, which the bootstrap step tells you how to create.
  backend "azurerm" {}
}
