[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$VMName,
    [Parameter(Mandatory)][pscredential]$Credential,
    [string]$OutputRoot=(Join-Path (Get-Location) 'LabResults'),
    [string[]]$CaseIds=@(),
    [switch]$IncludeHighRisk,
    [ValidateRange(60,1800)][int]$BootTimeout=300,
    [ValidateRange(60,1800)][int]$PhaseTimeout=180
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Common.ps1"
. "$PSScriptRoot\Host.ps1"
$productRoot=Split-Path $PSScriptRoot -Parent
$matrix=Get-Content "$PSScriptRoot\Matrix.json" -Raw -Encoding UTF8 | ConvertFrom-Json
if($CaseIds.Count -eq 0){$CaseIds=@($matrix.Pilot)}
# Read the catalog AST/data without loading the mutating engine on the host.
. "$productRoot\Engine\Catalog.ps1"
foreach($id in $CaseIds){if($id -notin @($script:Catalog | ForEach-Object Id)){throw "Unknown catalog case: $id"}}
foreach($command in @('Get-VM','Checkpoint-VM','Get-VMSnapshot','Restore-VMSnapshot')){[void](Get-Command $command -ErrorAction Stop)}
[void](Resolve-LabVM $VMName)
$runId=[guid]::NewGuid().ToString()
$runOutput=Join-Path ([IO.Path]::GetFullPath($OutputRoot)) ([guid]$runId).ToString('N')
$payload=Join-Path $runOutput 'payload'
$payloadHash=New-LabPayload $productRoot $payload
$context=@{RunId=$runId;VMName=$VMName;Credential=$Credential;Payload=$payload;PayloadHash=$payloadHash;IncludeHighRisk=[bool]$IncludeHighRisk;BootTimeout=$BootTimeout;PhaseTimeout=$PhaseTimeout;Checkpoint=$null;Session=$null;UUID='';Restored=$false}
$report=Invoke-LabMatrix -CaseIds $CaseIds -Backend (New-HyperVLabBackend) -Context $context -EvidenceRoot $runOutput
$report | Select-Object RunId,Status,VMRestored,CheckpointId,Error,RestoreError
Write-Host "Evidence: $runOutput"
if($report.Status -in @('Blocked','Failed','NoCasesValidated')){exit 1}
