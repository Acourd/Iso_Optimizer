param($Context,$Request,$State)
$ErrorActionPreference='Stop'
$script:RuntimeRoot=$Context.Root
$script:IsConsolidated=$Context.IsConsolidated
$script:EmbeddedContractsJson=$Context.Contracts
$script:EmbeddedLocalesJson=$Context.Locales
