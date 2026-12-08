param(
  [Parameter(Mandatory)] [ValidateSet('Package','Check')] [string] $Mode,
  [Parameter(Mandatory)] [string] $EnvUrl,
  [string] $Solution = '',
  [string] $DepsName = '',
  [string] $ZipPath = '',
  [string] $Tag = 'x',
  [string] $KnownSolutions = '',
  [string] $Apply = 'false'
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$EnvUrl = $EnvUrl.TrimEnd('/')
$doApply = ([string]$Apply -ieq 'true')

$body = @{ grant_type = 'client_credentials'; client_id = $env:APP_ID; client_secret = $env:APP_SECRET; scope = "$EnvUrl/.default" }
$token = (Invoke-RestMethod -Method Post -Uri "https://login.microsoftonline.com/$($env:TENANT_ID)/oauth2/v2.0/token" -Body $body).access_token
$H = @{ Authorization = "Bearer $token"; 'OData-Version' = '4.0'; Accept = 'application/json' }
function Get-Dv([string]$Path) { Invoke-RestMethod -Uri "$EnvUrl/api/data/v9.2/$Path" -Headers $H }
function Post-Dv([string]$Path, $Body) { Invoke-RestMethod -Method Post -Uri "$EnvUrl/api/data/v9.2/$Path" -Headers $H -ContentType 'application/json' -Body ($Body | ConvertTo-Json -Depth 6 -Compress) }

if ($Mode -eq 'Package') {
  $known = @($KnownSolutions -split ',' | Where-Object { $_ })
  $sol = @((Get-Dv "solutions?`$select=solutionid,uniquename,_publisherid_value&`$filter=uniquename eq '$Solution'").value)[0]
  if (-not $sol) { throw "Solution $Solution not found in the source" }
  $baseCache = @{}
  $external = @{}

  for ($pass = 1; $pass -le 5; $pass++) {
    $deps = @((Get-Dv "solutions?`$select=solutionid&`$filter=uniquename eq '$DepsName'").value)[0]
    $targets = @($Solution)
    if ($deps) { $targets += $DepsName }
    $toAdd = @{}
    foreach ($t in $targets) {
      $rows = @((Get-Dv "RetrieveMissingDependencies(SolutionUniqueName='$t')").value)
      foreach ($r in $rows) {
        if (-not $r.requiredcomponentobjectid -or -not $r.requiredcomponentbasesolutionid) {
          Write-Host "##[warning]Unexpected row shape: $($r | ConvertTo-Json -Compress -Depth 3)"
          continue
        }
        $bid = [string]$r.requiredcomponentbasesolutionid
        if (-not $baseCache.ContainsKey($bid)) { $baseCache[$bid] = Get-Dv "solutions($bid)?`$select=uniquename,ismanaged" }
        $base = $baseCache[$bid]
        $key = "$($r.requiredcomponenttype)|$($r.requiredcomponentobjectid)"
        # items that live in no named solution are called Default or Active: these are the ones we can add to the _Deps solution
        if ($base.uniquename -in @('Default', 'Active')) { $toAdd[$key] = $r }
        elseif ($known -contains $base.uniquename) { }
        else { $external[$base.uniquename] = [bool]$base.ismanaged }
      }
    }
    Write-Host "Pass ${pass}: $($toAdd.Count) component(s) can be added to $DepsName"
    if ($toAdd.Count -eq 0) { break }
    if (-not $doApply) {
      $toAdd.Values | ForEach-Object { Write-Host "  would add: type $($_.requiredcomponenttype) id $($_.requiredcomponentobjectid)" }
      break
    }
    if (-not $deps) {
      Post-Dv 'solutions' @{ uniquename = $DepsName; friendlyname = "$Solution dependencies"; version = '1.0.0.0'; 'publisherid@odata.bind' = "/publishers($($sol._publisherid_value))" } | Out-Null
      Write-Host "Created solution $DepsName"
    }
    foreach ($r in $toAdd.Values) {
      Post-Dv 'AddSolutionComponent' @{ ComponentId = $r.requiredcomponentobjectid; ComponentType = [int]$r.requiredcomponenttype; SolutionUniqueName = $DepsName; AddRequiredComponents = $false } | Out-Null
      Write-Host "  added: type $($r.requiredcomponenttype) id $($r.requiredcomponentobjectid)"
    }
  }

  $n = 0
  $deps = @((Get-Dv "solutions?`$select=solutionid&`$filter=uniquename eq '$DepsName'").value)[0]
  if ($deps) { $n = @((Get-Dv "solutioncomponents?`$select=objectid&`$filter=_solutionid_value eq $($deps.solutionid)").value).Count }
  if ($n -gt 0) { Write-Host "##vso[task.setvariable variable=hasDeps_$Solution]true" }
  Write-Host "Dependency solution $DepsName holds $n component(s)"
  if ($external.Count -gt 0) {
    Write-Host '##[warning]Also required from solutions that are not in this run. They must be in the target first:'
    $external.Keys | ForEach-Object { Write-Host "  $_ (managed: $($external[$_]))" }
  }
}

if ($Mode -eq 'Check') {
  if (-not (Test-Path $ZipPath)) { throw "Zip not found: $ZipPath" }
  $bytes = [IO.File]::ReadAllBytes($ZipPath)
  $res = Post-Dv 'StageSolution' @{ CustomizationFile = [Convert]::ToBase64String($bytes) }
  $r = $res.StageSolutionResults
  $valErrors = 0
  foreach ($v in @($r.SolutionValidationResults)) {
    $msg = "$($v.Message)"
    if ($msg.Length -gt 300) { $msg = $msg.Substring(0, 300) + ' ...' }
    Write-Host "  validation [$($v.SolutionValidationResultType)] $msg"
    if ("$($v.SolutionValidationResultType)" -eq 'Error') { $valErrors++ }
  }
  $groups = @(@($r.MissingDependencies) | Group-Object { "$($_.RequiredComponentDisplayName)".Trim() })
  Write-Host "Missing: $($groups.Count) distinct component(s)"
  foreach ($g in ($groups | Sort-Object Name)) {
    Write-Host "##[warning]MISSING $($g.Name) - needed by $($g.Count) item(s), for example $($g.Group[0].DependentComponentDisplayName)"
  }
  if ($groups.Count -gt 0 -or $valErrors -gt 0) {
    Write-Host "##vso[task.setvariable variable=checkFailed_$Tag]true"
    Write-Host "##vso[task.logissue type=warning]$Tag will be skipped: the target cannot import it yet."
    Write-Host '##vso[task.complete result=SucceededWithIssues;]'
    exit 0
  }
  Write-Host "No missing dependencies in the target for $ZipPath"
}
