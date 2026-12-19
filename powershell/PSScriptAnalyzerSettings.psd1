@{
    Severity     = @('Error', 'Warning', 'Information')
    IncludeDefaultRules = $true
    # The toolkit requires PowerShell 7.2+, which reads UTF-8 without a BOM; names
    # with accents (Aïcha, Kaboré) are normal in the code and the tests.
    ExcludeRules = @('PSUseBOMForUnicodeEncodedFile')
    Rules        = @{
        PSUseCompatibleSyntax      = @{ Enable = $true; TargetVersions = @('7.2') }
        PSPlaceOpenBrace           = @{ Enable = $true; OnSameLine = $true }
        PSUseConsistentIndentation = @{ Enable = $true; IndentationSize = 4; Kind = 'space' }
        PSAvoidUsingCmdletAliases  = @{ Enable = $true }
    }
}
