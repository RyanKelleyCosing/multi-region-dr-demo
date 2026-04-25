<#
.SYNOPSIS
    Automated DR Failover Script for Multi-Region Azure Deployment
.DESCRIPTION
    Performs failover between primary and secondary regions by:
    1. Updating Traffic Manager endpoints
    2. Promoting SQL geo-replica (if applicable)
    3. Recording RTO/RPO metrics
.PARAMETER TargetRegion
    Target region: 'primary' or 'secondary'
.PARAMETER ResourceGroupPrimary
    Primary region resource group name
.PARAMETER ResourceGroupSecondary
    Secondary region resource group name
.EXAMPLE
    ./failover.ps1 -TargetRegion secondary
#>

param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('primary', 'secondary')]
    [string]$TargetRegion,

    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupPrimary,

    [Parameter(Mandatory = $true)]
    [string]$ResourceGroupSecondary,

    [Parameter(Mandatory = $true)]
    [string]$TrafficManagerProfile
)

# Start timing for RTO measurement
$startTime = Get-Date
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  DR Failover Script - Multi-Region" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "[$(Get-Date -Format 'HH:mm:ss')] Starting failover to: $TargetRegion" -ForegroundColor Yellow

# Step 1: Verify Azure connection
Write-Host "[$(Get-Date -Format 'HH:mm:ss')] Verifying Azure connection..." -ForegroundColor Gray
try {
    $context = Get-AzContext
    if (-not $context) {
        Write-Host "[ERROR] Not logged in to Azure. Run Connect-AzAccount first." -ForegroundColor Red
        exit 1
    }
    Write-Host "[OK] Connected to subscription: $($context.Subscription.Name)" -ForegroundColor Green
} catch {
    Write-Host "[ERROR] Failed to verify Azure connection: $_" -ForegroundColor Red
    exit 1
}

# Step 2: Update Traffic Manager priorities
Write-Host ""
Write-Host "[$(Get-Date -Format 'HH:mm:ss')] Updating Traffic Manager endpoints..." -ForegroundColor Yellow

try {
    $tmProfile = Get-AzTrafficManagerProfile -Name $TrafficManagerProfile -ResourceGroupName $ResourceGroupPrimary
    
    foreach ($endpoint in $tmProfile.Endpoints) {
        if ($TargetRegion -eq 'secondary') {
            # Failover to secondary
            if ($endpoint.Name -like '*primary*') {
                $endpoint.Priority = 2
                $endpoint.EndpointStatus = 'Disabled'
            } else {
                $endpoint.Priority = 1
                $endpoint.EndpointStatus = 'Enabled'
            }
        } else {
            # Failback to primary
            if ($endpoint.Name -like '*primary*') {
                $endpoint.Priority = 1
                $endpoint.EndpointStatus = 'Enabled'
            } else {
                $endpoint.Priority = 2
                $endpoint.EndpointStatus = 'Enabled'
            }
        }
    }
    
    Set-AzTrafficManagerProfile -TrafficManagerProfile $tmProfile | Out-Null
    Write-Host "[OK] Traffic Manager updated - routing to $TargetRegion" -ForegroundColor Green
} catch {
    Write-Host "[ERROR] Failed to update Traffic Manager: $_" -ForegroundColor Red
    exit 1
}

# Step 3: Handle SQL Geo-Replication (if failing over to secondary)
if ($TargetRegion -eq 'secondary') {
    Write-Host ""
    Write-Host "[$(Get-Date -Format 'HH:mm:ss')] Initiating SQL geo-replica promotion..." -ForegroundColor Yellow
    
    try {
        # Get SQL server and database info
        $sqlServers = Get-AzSqlServer -ResourceGroupName $ResourceGroupSecondary
        
        foreach ($server in $sqlServers) {
            $databases = Get-AzSqlDatabase -ServerName $server.ServerName -ResourceGroupName $ResourceGroupSecondary |
                Where-Object { $_.DatabaseName -ne 'master' }
            
            foreach ($db in $databases) {
                # Check if this is a geo-replica
                $links = Get-AzSqlDatabaseReplicationLink -ServerName $server.ServerName `
                    -DatabaseName $db.DatabaseName -ResourceGroupName $ResourceGroupSecondary -ErrorAction SilentlyContinue
                
                if ($links) {
                    Write-Host "  Promoting database: $($db.DatabaseName)" -ForegroundColor Gray
                    Set-AzSqlDatabaseSecondary -ServerName $server.ServerName `
                        -DatabaseName $db.DatabaseName -ResourceGroupName $ResourceGroupSecondary `
                        -Failover | Out-Null
                    Write-Host "[OK] Database promoted to primary" -ForegroundColor Green
                }
            }
        }
    } catch {
        Write-Host "[WARN] SQL promotion skipped or failed: $_" -ForegroundColor Yellow
    }
}

# Step 4: Verify health of target region
Write-Host ""
Write-Host "[$(Get-Date -Format 'HH:mm:ss')] Verifying target region health..." -ForegroundColor Yellow

$targetRg = if ($TargetRegion -eq 'primary') { $ResourceGroupPrimary } else { $ResourceGroupSecondary }

try {
    $webApps = Get-AzWebApp -ResourceGroupName $targetRg
    foreach ($app in $webApps) {
        $healthUrl = "https://$($app.DefaultHostName)/health"
        try {
            $response = Invoke-WebRequest -Uri $healthUrl -UseBasicParsing -TimeoutSec 30
            if ($response.StatusCode -eq 200) {
                Write-Host "[OK] $($app.Name) is healthy" -ForegroundColor Green
            }
        } catch {
            Write-Host "[WARN] $($app.Name) health check failed" -ForegroundColor Yellow
        }
    }
} catch {
    Write-Host "[WARN] Could not verify web app health: $_" -ForegroundColor Yellow
}

# Calculate and display RTO
$endTime = Get-Date
$rto = ($endTime - $startTime).TotalSeconds

Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Failover Complete!" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Target Region: $TargetRegion" -ForegroundColor White
Write-Host "  RTO Achieved:  $([math]::Round($rto, 2)) seconds" -ForegroundColor White
Write-Host "  Timestamp:     $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor White
Write-Host "========================================" -ForegroundColor Cyan

# Log the failover event
$logEntry = @{
    Timestamp = (Get-Date -Format 'o')
    TargetRegion = $TargetRegion
    RTOSeconds = [math]::Round($rto, 2)
    Status = 'Success'
} | ConvertTo-Json

$logFile = Join-Path $PSScriptRoot "failover-log.json"
Add-Content -Path $logFile -Value $logEntry

Write-Host ""
Write-Host "Failover logged to: $logFile" -ForegroundColor Gray

