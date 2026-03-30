// Multi-Region DR Demo - Main Infrastructure
// Deploys: App Service + SQL + Storage with DR capabilities

@description('Is this the primary region?')
param isPrimary bool = true

@description('Azure region')
param location string = resourceGroup().location

@description('Environment name')
param environment string = 'demo'

@description('Primary region resource group (for secondary deployment)')
param primaryResourceGroup string = 'rg-dr-demo-primary'

// Variables
var suffix = uniqueString(resourceGroup().id)
var regionPrefix = isPrimary ? 'primary' : 'secondary'
var appServicePlanName = 'asp-dr-${regionPrefix}-${environment}'
var webAppName = 'app-dr-${regionPrefix}-${environment}-${suffix}'
var sqlServerName = 'sql-dr-${regionPrefix}-${environment}-${suffix}'
var sqlDatabaseName = 'sqldb-dr-${environment}'
var storageAccountName = 'stdr${regionPrefix}${suffix}'

// Tags
var tags = {
  Environment: environment
  Region: regionPrefix
  Project: 'Multi-Region-DR-Demo'
  ManagedBy: 'Bicep'
}

// Storage Account with GRS (Geo-Redundant Storage)
resource storageAccount 'Microsoft.Storage/storageAccounts@2023-01-01' = {
  name: storageAccountName
  location: location
  tags: tags
  sku: {
    name: isPrimary ? 'Standard_GRS' : 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    accessTier: 'Hot'
  }
}

// App Service Plan
resource appServicePlan 'Microsoft.Web/serverfarms@2023-01-01' = {
  name: appServicePlanName
  location: location
  tags: tags
  sku: {
    name: isPrimary ? 'S1' : 'B1'
    tier: isPrimary ? 'Standard' : 'Basic'
  }
  properties: {
    reserved: true
  }
}

// Web App
resource webApp 'Microsoft.Web/sites@2023-01-01' = {
  name: webAppName
  location: location
  tags: tags
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    siteConfig: {
      linuxFxVersion: 'DOTNETCORE|8.0'
      alwaysOn: isPrimary
      healthCheckPath: '/health'
      appSettings: [
        { name: 'REGION', value: regionPrefix }
        { name: 'IS_PRIMARY', value: string(isPrimary) }
        { name: 'STORAGE_CONNECTION', value: 'DefaultEndpointsProtocol=https;AccountName=${storageAccount.name};EndpointSuffix=${az.environment().suffixes.storage};AccountKey=${storageAccount.listKeys().keys[0].value}' }
      ]
    }
  }
}

// SQL Server
resource sqlServer 'Microsoft.Sql/servers@2023-05-01-preview' = {
  name: sqlServerName
  location: location
  tags: tags
  properties: {
    administratorLogin: 'sqladmin'
    administratorLoginPassword: 'P@ssw0rd${uniqueString(resourceGroup().id)}!'
    version: '12.0'
  }
}

// SQL Database (Primary) or Geo-Replica (Secondary)
resource sqlDatabase 'Microsoft.Sql/servers/databases@2023-05-01-preview' = if (isPrimary) {
  parent: sqlServer
  name: sqlDatabaseName
  location: location
  tags: tags
  sku: {
    name: 'S0'
    tier: 'Standard'
  }
  properties: {
    collation: 'SQL_Latin1_General_CP1_CI_AS'
    maxSizeBytes: 2147483648
    zoneRedundant: false
  }
}

// Firewall rule to allow Azure services
resource sqlFirewallRule 'Microsoft.Sql/servers/firewallRules@2023-05-01-preview' = {
  parent: sqlServer
  name: 'AllowAzureServices'
  properties: {
    startIpAddress: '0.0.0.0'
    endIpAddress: '0.0.0.0'
  }
}

// Outputs
output webAppName string = webApp.name
output webAppUrl string = 'https://${webApp.properties.defaultHostName}'
output webAppHostName string = webApp.properties.defaultHostName
output sqlServerName string = sqlServer.name
output sqlServerFqdn string = sqlServer.properties.fullyQualifiedDomainName
output storageAccountName string = storageAccount.name
output regionPrefix string = regionPrefix

