#requires -version 5.1

<#
Add-SunbirdDefenderExclusions.ps1

Finalidade:
    Adiciona como exclusões de CAMINHO do Microsoft Defender exatamente os 5 arquivos
    listados na issue abaixo (relato de falso positivo em que o Defender remove ou
    coloca em quarentena arquivos do Sunbird). O script é idempotente: itens já
    presentes na lista de exclusões não são adicionados novamente.

Fonte dos caminhos (transcrição fiel da issue):
    https://github.com/sunbird-tools/sunbird/issues/318

Aviso de segurança:
    - Cada exclusão reduz a proteção do Defender. Este script exclui SOMENTE os 5
      arquivos nomeados abaixo: nenhuma pasta ampla, nenhuma extensão (.exe/.lnk)
      e nenhum processo é excluído.
    - Políticas de grupo (GPO), Intune/MDM ou Proteção contra Violação (Tamper
      Protection) podem impedir ou sobrescrever alterações locais. Se a mudança
      não persistir, verifique essas políticas com o administrador da organização.
    - Exclusões não são a solução definitiva: continue enviando o falso positivo
      à Microsoft (https://www.microsoft.com/en-us/msrc/windows-security-servicing-criteria
      ou o portal de envio de arquivos do Defender) para que a detecção seja corrigida.

Como executar como Administrador (Windows 11):
    1) Clique com o botão direito em "Iniciar" > "Terminal (Admin)" / "Windows PowerShell (Admin)".
    2) Navegue até a pasta deste script e execute:
           .\Add-SunbirdDefenderExclusions.ps1
       Se a política de execução bloquear o arquivo, use:
           powershell -ExecutionPolicy Bypass -File ".\Add-SunbirdDefenderExclusions.ps1"
    O script exige sessão elevada e encerra com mensagem clara se não for administrador.

Como remover depois:
    Em uma sessão elevada, execute o mesmo script com o parâmetro -Remove:
           .\Add-SunbirdDefenderExclusions.ps1 -Remove
    Remove as exclusões presentes dos 5 caminhos e também resíduos antigos de
    'Sunbird.lnk' em outros nomes de pasta do OneDrive (como 'Escritorio').

Observação sobre o 5º caminho:
    A issue lista 'Escritorio' (nome em espanhol da pasta Desktop). Em Windows pt-BR,
    o script resolve automaticamente o nome localizado dentro do OneDrive:
    'Área de Trabalho' ou 'Desktop', priorizando a pasta onde 'Sunbird.lnk' existe;
    'Escritorio' é mantido como referência da issue. Se nenhuma pasta for encontrada,
    é usado 'Área de Trabalho' com aviso. Os outros 4 caminhos seguem a issue
    literalmente. Nenhum caminho é criado automaticamente. No modo normal, exclusões
    antigas em outros nomes apenas são detectadas/avisadas; use -Remove para limpá-las.
#>

[CmdletBinding()]
param(
    [switch]$Remove
)

# Validação de privilégios de administrador.
$windowsIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$windowsPrincipal = New-Object Security.Principal.WindowsPrincipal($windowsIdentity)
if (-not $windowsPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error 'É necessário executar este script em uma sessão elevada (Administrador). Abra o Terminal/Windows PowerShell como Administrador e tente novamente.'
    exit 1
}

# Validação dos cmdlets necessários do módulo do Defender.
$requiredCommands = @('Get-MpComputerStatus', 'Get-MpPreference', 'Add-MpPreference', 'Remove-MpPreference')
$missingCommands = @()
foreach ($commandName in $requiredCommands) {
    if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
        $missingCommands += $commandName
    }
}
if ($missingCommands.Count -gt 0) {
    Write-Error ("Cmdlets do Microsoft Defender não disponíveis neste sistema: {0}. Verifique se o Microsoft Defender Antivírus está instalado e habilitado." -f ($missingCommands -join ', '))
    exit 1
}

# Verificação do estado do Defender (avisos, sem abortar).
try {
    $defenderStatus = Get-MpComputerStatus -ErrorAction Stop
    if ($defenderStatus.RealTimeProtectionEnabled -eq $false) {
        Write-Warning 'A Proteção em Tempo Real do Defender está DESATIVADA. Verifique o estado de segurança do dispositivo antes de continuar.'
    }
    if ([string]::IsNullOrEmpty($defenderStatus.AMRunningMode) -or
        ($defenderStatus.AMRunningMode -ine 'Normal')) {
        Write-Warning ("O modo de execução do antimalware é '{0}' (esperado: 'Normal'). Políticas ou outro produto podem estar controlando o Defender; exclusões locais podem não ter efeito." -f $defenderStatus.AMRunningMode)
    }
}
catch {
    Write-Warning ("Não foi possível consultar Get-MpComputerStatus: {0}" -f $_.Exception.Message)
}

# Leitura única da lista atual de exclusões de caminho.
try {
    $currentExclusions = @((Get-MpPreference -ErrorAction Stop).ExclusionPath)
}
catch {
    Write-Error ("Falha ao ler as exclusões atuais com Get-MpPreference: {0}" -f $_.Exception.Message)
    exit 1
}

# Hashtable do PowerShell compara chaves de texto sem diferenciar maiúsculas/minúsculas.
$existingPaths = @{}
foreach ($exclusion in $currentExclusions) {
    if (-not [string]::IsNullOrWhiteSpace($exclusion)) {
        $existingPaths[$exclusion] = $true
    }
}

# Os 5 caminhos do issue, expandidos para o perfil da SESSÃO ATUAL ($env:USERPROFILE),
# ou seja, o perfil da sessão elevada em que este script está sendo executado.
# Importante: não usar a notação literal da variável de ambiente nem caminhos relativos.
# O Defender avalia variáveis de ambiente no contexto LocalSystem, onde essa variável
# aponta para C:\Windows\System32\config\systemprofile, e não para o perfil da sessão atual.

# Aviso (não bloqueante): o usuário interativo pode ser diferente do usuário da sessão.
# Nenhuma troca de usuário ou de perfil é feita automaticamente.
try {
    $interactiveUser = (Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop).UserName
    if (-not [string]::IsNullOrWhiteSpace($interactiveUser) -and
        ($interactiveUser -ine $windowsIdentity.Name)) {
        Write-Warning ("O usuário interativo detectado é '{0}', mas este script usa o perfil da sessão atual ('{1}'). Os caminhos serão montados com o perfil da sessão atual; nenhuma troca automática será feita." -f $interactiveUser, $windowsIdentity.Name)
    }
}
catch {
    # Consulta CIM indisponível: seguir sem aviso.
}

# Validação do perfil da sessão antes de montar os 5 caminhos.
if ([string]::IsNullOrWhiteSpace($env:USERPROFILE) -or
    (-not [IO.Path]::IsPathRooted($env:USERPROFILE))) {
    Write-Error ("A variável USERPROFILE da sessão atual está vazia ou não é um caminho absoluto ('{0}'). Não é seguro continuar: se o Defender resolver a variável de ambiente no contexto LocalSystem, ele pode apontar para C:\Windows\System32\config\systemprofile e registrar a exclusão no alvo errado." -f $env:USERPROFILE)
    exit 1
}

# Resolução localizada do 5º caminho: a issue usa 'Escritorio' (espanhol),
# mas em pt-BR a pasta dentro do OneDrive costuma ser 'Área de Trabalho' ou 'Desktop'.
$oneDriveRoot = Join-Path -Path $env:USERPROFILE -ChildPath 'OneDrive'
$desktopFolderNames = @('Área de Trabalho', 'Desktop', 'Escritorio')
try {
    $localizedDesktopName = Split-Path -Path ([Environment]::GetFolderPath('Desktop')) -Leaf
    if (-not [string]::IsNullOrWhiteSpace($localizedDesktopName) -and
        ($localizedDesktopName -notin $desktopFolderNames)) {
        $desktopFolderNames += $localizedDesktopName
    }
}
catch {
    # Consulta não bloqueante: manter apenas os nomes conhecidos.
}

$desktopCandidates = @()
foreach ($folderName in $desktopFolderNames) {
    $desktopCandidates += (Join-Path -Path $oneDriveRoot -ChildPath $folderName)
}

# Preferência: (a) atalho existente; (b) pasta existente; (c) fallback pt-BR com aviso.
$sunbirdLinkPath = $null
foreach ($candidate in $desktopCandidates) {
    $candidateLink = Join-Path -Path $candidate -ChildPath 'Sunbird.lnk'
    if (Test-Path -LiteralPath $candidateLink) {
        $sunbirdLinkPath = $candidateLink
        break
    }
}
if ($null -eq $sunbirdLinkPath) {
    foreach ($candidate in $desktopCandidates) {
        if (Test-Path -LiteralPath $candidate -PathType Container) {
            $sunbirdLinkPath = Join-Path -Path $candidate -ChildPath 'Sunbird.lnk'
            break
        }
    }
}
if ($null -eq $sunbirdLinkPath) {
    $sunbirdLinkPath = Join-Path -Path $desktopCandidates[0] -ChildPath 'Sunbird.lnk'
    Write-Warning ("Nenhuma pasta Desktop localizada foi encontrada no OneDrive. Usando o fallback em pt-BR '{0}'; se o nome da pasta for diferente, ajuste a lista de nomes no script." -f $sunbirdLinkPath)
}

$targetPaths = @(
    (Join-Path -Path $env:USERPROFILE -ChildPath 'AppData\Local\Sunbird\sunbird.exe'),
    (Join-Path -Path $env:USERPROFILE -ChildPath 'Downloads\sunbird-windows-x86_64.exe'),
    (Join-Path -Path $env:USERPROFILE -ChildPath 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Sunbird (access gate only).lnk'),
    (Join-Path -Path $env:USERPROFILE -ChildPath 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Sunbird.lnk'),
    $sunbirdLinkPath
)

# Resíduos: exclusões antigas do atalho em outros nomes de pasta do OneDrive.
# Usa a leitura inicial já feita; apenas itens presentes são considerados e nada novo é adicionado.
$legacyLinkPaths = @()
foreach ($candidate in $desktopCandidates) {
    $candidateLink = Join-Path -Path $candidate -ChildPath 'Sunbird.lnk'
    if (($candidateLink -ine $sunbirdLinkPath) -and $existingPaths.ContainsKey($candidateLink)) {
        $legacyLinkPaths += $candidateLink
    }
}

$added = 0
$removed = 0
$alreadyPresent = 0
$notPresent = 0
$failures = 0

if ($Remove) {
    Write-Host 'Modo REMOÇÃO: exclusões presentes dos 5 alvos e resíduos de Sunbird.lnk em outros nomes do OneDrive serão removidas.' -ForegroundColor Cyan
}
else {
    Write-Host 'Modo ADIÇÃO: apenas as exclusões destes 5 caminhos que faltam serão adicionadas.' -ForegroundColor Cyan
}

foreach ($targetPath in $targetPaths) {
    # Aviso informativo: caminho inexistente não impede a operação.
    if (-not (Test-Path -LiteralPath $targetPath)) {
        Write-Warning ("O caminho não existe neste computador: '{0}'. A operação seguirá conforme o modo selecionado (o arquivo/atalho pode ser criado depois)." -f $targetPath)
    }

    $isPresent = $existingPaths.ContainsKey($targetPath)

    if ($Remove) {
        if (-not $isPresent) {
            Write-Host ("NÃO ESTAVA PRESENTE: '{0}'" -f $targetPath) -ForegroundColor Yellow
            $notPresent++
            continue
        }
        try {
            Remove-MpPreference -ExclusionPath $targetPath -ErrorAction Stop
            Write-Host ("REMOVIDO: '{0}'" -f $targetPath) -ForegroundColor Green
            $removed++
        }
        catch {
            Write-Host ("FALHA AO REMOVER: '{0}' - {1}" -f $targetPath, $_.Exception.Message) -ForegroundColor Red
            $failures++
        }
    }
    else {
        if ($isPresent) {
            Write-Host ("JÁ PRESENTE: '{0}'" -f $targetPath) -ForegroundColor Yellow
            $alreadyPresent++
            continue
        }
        try {
            Add-MpPreference -ExclusionPath $targetPath -ErrorAction Stop
            Write-Host ("ADICIONADO: '{0}'" -f $targetPath) -ForegroundColor Green
            $added++
        }
        catch {
            Write-Host ("FALHA AO ADICIONAR: '{0}' - {1}" -f $targetPath, $_.Exception.Message) -ForegroundColor Red
            $failures++
        }
    }
}

# Remoção dos resíduos somente no modo -Remove (itens já confirmados como presentes).
if ($Remove) {
    foreach ($legacyPath in $legacyLinkPaths) {
        try {
            Remove-MpPreference -ExclusionPath $legacyPath -ErrorAction Stop
            Write-Host ("REMOVIDO (resíduo): '{0}'" -f $legacyPath) -ForegroundColor Green
            $removed++
        }
        catch {
            Write-Host ("FALHA AO REMOVER RESÍDUO: '{0}' - {1}" -f $legacyPath, $_.Exception.Message) -ForegroundColor Red
            $failures++
        }
    }
}

# Estado final das exclusões e resumo da execução.
$finalReadOk = $true
try {
    $finalExclusions = @((Get-MpPreference -ErrorAction Stop).ExclusionPath)
    Write-Host ''
    Write-Host 'Exclusões de caminho atualmente configuradas no Microsoft Defender:' -ForegroundColor Cyan
    if ($finalExclusions.Count -eq 0 -or [string]::IsNullOrWhiteSpace(($finalExclusions -join ''))) {
        Write-Host '  (nenhuma)'
    }
    else {
        foreach ($finalExclusion in $finalExclusions) {
            Write-Host ("  {0}" -f $finalExclusion)
        }
    }
}
catch {
    $finalReadOk = $false
    Write-Warning ("Não foi possível reler as exclusões finais: {0}" -f $_.Exception.Message)
}

# Conferência final: quantos dos 5 alvos ficaram fora do estado esperado.
# Isso evita reportar sucesso se GPO/Intune/Proteção contra Violação sobrescreveu a mudança.
if ($finalReadOk) {
    $finalPaths = @{}
    foreach ($finalExclusion in $finalExclusions) {
        if (-not [string]::IsNullOrWhiteSpace($finalExclusion)) {
            $finalPaths[$finalExclusion] = $true
        }
    }
    $pendingCount = 0
    foreach ($targetPath in $targetPaths) {
        if ($Remove) {
            if ($finalPaths.ContainsKey($targetPath)) { $pendingCount++ }
        }
        else {
            if (-not $finalPaths.ContainsKey($targetPath)) { $pendingCount++ }
        }
    }
    if ($pendingCount -gt 0) {
        if ($Remove) {
            Write-Warning ("{0} dos 5 caminhos solicitados AINDA ESTÃO presentes nas exclusões após a remoção. Verifique GPO/Intune/Proteção contra Violação." -f $pendingCount)
        }
        else {
            Write-Warning ("{0} dos 5 caminhos solicitados NÃO ESTÃO presentes nas exclusões após a adição. Verifique GPO/Intune/Proteção contra Violação." -f $pendingCount)
        }
    }
}
else {
    $pendingCount = $null
}

# Contador separado para resíduos em outros nomes; não altera $pendingCount dos 5 alvos.
if ($finalReadOk) {
    $legacyRemaining = 0
    foreach ($legacyPath in $legacyLinkPaths) {
        if ($finalPaths.ContainsKey($legacyPath)) { $legacyRemaining++ }
    }
    if ($legacyRemaining -gt 0) {
        if ($Remove) {
            Write-Warning ("{0} exclusão(ões) antiga(s) de Sunbird.lnk em outros nomes do OneDrive ainda estão presentes após a remoção. Verifique GPO/Intune/Proteção contra Violação." -f $legacyRemaining)
        }
        else {
            Write-Warning ("{0} exclusão(ões) antiga(s) de Sunbird.lnk em outros nomes do OneDrive ainda estão presentes. Use -Remove para limpar." -f $legacyRemaining)
        }
    }
}
else {
    $legacyRemaining = $null
}

if ($null -eq $pendingCount) {
    $pendingCountText = 'não verificável'
}
else {
    $pendingCountText = [string]$pendingCount
}

if ($null -eq $legacyRemaining) {
    $legacyRemainingText = 'não verificável'
}
else {
    $legacyRemainingText = [string]$legacyRemaining
}

Write-Host ''
Write-Host ('Resumo - adicionadas: {0}; removidas: {1}; já presentes: {2}; não estavam presentes: {3}; falhas: {4}; fora do estado esperado: {5}; exclusões antigas de Sunbird.lnk em outros nomes: {6}' -f $added, $removed, $alreadyPresent, $notPresent, $failures, $pendingCountText, $legacyRemainingText) -ForegroundColor Cyan
