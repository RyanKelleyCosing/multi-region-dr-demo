// Traffic Manager Profile for Multi-Region DR
// Global load balancer with health probing and automatic failover

@description('Environment name')
param environment string = 'demo'

@description('Primary region web app hostname')
param primaryWebAppHostname string

@description('Secondary region web app hostname')
param secondaryWebAppHostname string

// Variables
var trafficManagerName = 'tm-dr-${environment}'
var dnsName = 'dr-demo-${uniqueString(resourceGroup().id)}'

// Tags
var tags = {
  Environment: environment
  Project: 'Multi-Region-DR-Demo'
  ManagedBy: 'Bicep'
}

// Traffic Manager Profile
resource trafficManagerProfile 'Microsoft.Network/trafficmanagerprofiles@2022-04-01' = {
  name: trafficManagerName
  location: 'global'
  tags: tags
  properties: {
    profileStatus: 'Enabled'
    trafficRoutingMethod: 'Priority'
    dnsConfig: {
      relativeName: dnsName
      ttl: 60
    }
    monitorConfig: {
      protocol: 'HTTPS'
      port: 443
      path: '/health'
      intervalInSeconds: 10
      timeoutInSeconds: 5
      toleratedNumberOfFailures: 3
    }
    endpoints: [
      {
        name: 'primary-endpoint'
        type: 'Microsoft.Network/trafficManagerProfiles/externalEndpoints'
        properties: {
          target: primaryWebAppHostname
          endpointStatus: 'Enabled'
          priority: 1
          weight: 1
          endpointLocation: 'East US'
        }
      }
      {
        name: 'secondary-endpoint'
        type: 'Microsoft.Network/trafficManagerProfiles/externalEndpoints'
        properties: {
          target: secondaryWebAppHostname
          endpointStatus: 'Enabled'
          priority: 2
          weight: 1
          endpointLocation: 'West US'
        }
      }
    ]
  }
}

// Outputs
output trafficManagerFqdn string = trafficManagerProfile.properties.dnsConfig.fqdn
output trafficManagerName string = trafficManagerProfile.name
output primaryEndpoint string = primaryWebAppHostname
output secondaryEndpoint string = secondaryWebAppHostname

