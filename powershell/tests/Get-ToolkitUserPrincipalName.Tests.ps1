BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '../modules/AdminToolkit/AdminToolkit.psd1') -Force
}

AfterAll {
    Remove-Module -Name AdminToolkit -ErrorAction SilentlyContinue
}

Describe 'Get-ToolkitUserPrincipalName' {
    It 'builds <Expected> from <First> <Last>' -ForEach @(
        @{ First = 'Awa'; Last = 'Ouedraogo'; Expected = 'awa.ouedraogo@contoso.example' }
        @{ First = 'Aïcha'; Last = 'Zoungrana'; Expected = 'aicha.zoungrana@contoso.example' }
        @{ First = 'Jean-Marie'; Last = 'Somé'; Expected = 'jean-marie.some@contoso.example' }
        @{ First = 'Grâce'; Last = 'Nikiéma Sorgho'; Expected = 'grace.nikiema-sorgho@contoso.example' }
        @{ First = '  Inès '; Last = "Kafando-D'Almeida"; Expected = 'ines.kafando-d-almeida@contoso.example' }
    ) {
        Get-ToolkitUserPrincipalName -FirstName $First -LastName $Last -Domain 'Contoso.Example' | Should -Be $Expected
    }

    It 'refuses a name with no usable character' {
        { Get-ToolkitUserPrincipalName -FirstName '!!!' -LastName 'Zida' -Domain 'contoso.example' } | Should -Throw -ExpectedMessage '*Cannot build an address*'
    }

    It 'refuses an invalid domain' {
        { Get-ToolkitUserPrincipalName -FirstName 'Awa' -LastName 'Zida' -Domain 'not a domain' } | Should -Throw
    }
}
