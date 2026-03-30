<#
.SYNOPSIS
    Health Check Script for Multi-Region DR Demo
.DESCRIPTION
    Checks the health of both primary and secondary regions
    and reports status for DR readiness assessment.
#>

param(
    [string]$ResourceGroupPrimary = "rg-dr-demo-primary",
    [string]$ResourceGroupSecondary = "rg-dr-demo-secondary"
)

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Multi-Region Health Check" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""

function Test-RegionHealth {
    param(
        [string]$ResourceGroup,
        [string]$RegionName
    )
    
    Write-Host "Checking $RegionName region ($ResourceGroup)..." -ForegroundColor Yellow
    $results = @{
        Region = $RegionName
        WebApp = "Unknown"
        SQL = "Unknown"
        Storage = "Unknown"
        Overall = "Unknown"
    }
    
    try {
        # Check Web App
        $webApps = Get-AzWebApp -ResourceGroupName $ResourceGroup -ErrorAction SilentlyContinue
        if ($webApps) {
            foreach ($app in $webApps) {
                $healthUrl = "https://$($app.DefaultHostName)/health"
                try {
                    $response = Invoke-WebRequest -Uri $healthUrl -UseBasicParsing -TimeoutSec 10
                    if ($response.StatusCode -eq 200) {
                        $results.WebApp = "Healthy"
                        Write-Host "  [OK] Web App: $($app.Name)" -ForegroundColor Green
                    }
                } catch {
                    $results.WebApp = "Unhealthy"
                    Write-Host "  [X] Web App: $($app.Name) - Not responding" -ForegroundColor Red
                }
            }
        } else {
            $results.WebApp = "Not Found"
            Write-Host "  [?] Web App: Not found" -ForegroundColor Yellow
        }
        
        # Check SQL Server
        $sqlServers = Get-AzSqlServer -ResourceGroupName $ResourceGroup -ErrorAction SilentlyContinue
        if ($sqlServers) {
            $results.SQL = "Healthy"
            Write-Host "  [OK] SQL Server: $($sqlServers[0].ServerName)" -ForegroundColor Green
        } else {
            $results.SQL = "Not Found"
            Write-Host "  [?] SQL Server: Not found" -ForegroundColor Yellow
        }
        
        # Check Storage
        $storageAccounts = Get-AzStorageAccount -ResourceGroupName $ResourceGroup -ErrorAction SilentlyContinue
        if ($storageAccounts) {
            $results.Storage = "Healthy"
            Write-Host "  [OK] Storage: $($storageAccounts[0].StorageAccountName)" -ForegroundColor Green
        } else {
            $results.Storage = "Not Found"
            Write-Host "  [?] Storage: Not found" -ForegroundColor Yellow
        }
        
        # Calculate overall
        if ($results.WebApp -eq "Healthy" -and $results.SQL -eq "Healthy") {
            $results.Overall = "Healthy"
        } elseif ($results.WebApp -eq "Unhealthy" -or $results.SQL -eq "Unhealthy") {
            $results.Overall = "Degraded"
        } else {
            $results.Overall = "Unknown"
        }
        
    } catch {
        Write-Host "  [ERROR] Failed to check region: $_" -ForegroundColor Red
        $results.Overall = "Error"
    }
    
    return $results
}

# Check both regions
$primaryHealth = Test-RegionHealth -ResourceGroup $ResourceGroupPrimary -RegionName "Primary"
Write-Host ""
$secondaryHealth = Test-RegionHealth -ResourceGroup $ResourceGroupSecondary -RegionName "Secondary"

# Summary
Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Health Summary" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Primary Region:   $($primaryHealth.Overall)" -ForegroundColor $(if ($primaryHealth.Overall -eq "Healthy") { "Green" } else { "Red" })
Write-Host "  Secondary Region: $($secondaryHealth.Overall)" -ForegroundColor $(if ($secondaryHealth.Overall -eq "Healthy") { "Green" } else { "Red" })

# DR Readiness
if ($primaryHealth.Overall -eq "Healthy" -and $secondaryHealth.Overall -eq "Healthy") {
    Write-Host ""
    Write-Host "  DR Status: READY" -ForegroundColor Green
    Write-Host "  Both regions operational. Failover available if needed." -ForegroundColor Gray
} elseif ($secondaryHealth.Overall -eq "Healthy") {
    Write-Host ""
    Write-Host "  DR Status: FAILOVER RECOMMENDED" -ForegroundColor Yellow
    Write-Host "  Primary degraded. Consider failing over to secondary." -ForegroundColor Gray
} else {
    Write-Host ""
    Write-Host "  DR Status: AT RISK" -ForegroundColor Red
    Write-Host "  Secondary region not fully operational." -ForegroundColor Gray
}

Write-Host "========================================" -ForegroundColor Cyan

