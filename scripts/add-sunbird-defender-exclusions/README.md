# Exclusões do Microsoft Defender para arquivos do Sunbird

`Add-SunbirdDefenderExclusions.ps1` adiciona exclusões de **caminho** no Microsoft Defender para exatamente os 5 arquivos listados na [issue 318 do Sunbird](https://github.com/sunbird-tools/sunbird/issues/318). Trata-se de uma mitigação temporária para um falso positivo em que o Defender remove ou coloca em quarentena arquivos do Sunbird.

> [!CAUTION]
> Cada exclusão reduz a proteção do Defender. Este script exclui somente os 5 arquivos nomeados abaixo: nenhuma pasta ampla, nenhuma extensão (`.exe`/`.lnk`) e nenhum processo é excluído. Políticas de grupo (GPO), Intune/MDM e Proteção contra Violação (Tamper Protection) podem impedir ou sobrescrever alterações locais. Exclusões não corrigem a detecção: envie o falso positivo à Microsoft para que o problema seja resolvido na definição de segurança.

## O que o script faz

Adiciona, de forma idempotente (itens já presentes não são duplicados), exclusões para estes caminhos do perfil da sessão elevada:

- `%USERPROFILE%\AppData\Local\Sunbird\sunbird.exe`;
- `%USERPROFILE%\Downloads\sunbird-windows-x86_64.exe`;
- `%USERPROFILE%\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Sunbird (access gate only).lnk`;
- `%USERPROFILE%\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Sunbird.lnk`;
- `%USERPROFILE%\OneDrive\Área de Trabalho\Sunbird.lnk` (nome da pasta resolvido automaticamente, conforme explicado abaixo).

O quinto caminho da issue usa `Escritorio`, o nome em espanhol da pasta Desktop. Em Windows pt-BR, a pasta dentro do OneDrive normalmente se chama `Área de Trabalho` (ou `Desktop`). O script procura `Área de Trabalho`, `Desktop`, `Escritorio` e também o nome localizado informado pelo Windows, priorizando a pasta onde `Sunbird.lnk` já existe; se nenhuma for encontrada, usa `Área de Trabalho` com aviso. `Escritorio` é mantido apenas como referência da issue. Os outros quatro caminhos seguem a issue literalmente. Nenhum arquivo ou pasta é criado automaticamente.

Antes de alterar qualquer coisa, o script exige sessão elevada, verifica os cmdlets do Defender e a validade de `$env:USERPROFILE` (evitando que a exclusão seja registrada no perfil `systemprofile` do LocalSystem). Ao final, relê as exclusões, lista o estado final e avisa se algum dos 5 alvos ficou fora do estado esperado — o que pode indicar interferência de GPO, Intune ou Proteção contra Violação. Exclusões antigas de `Sunbird.lnk` em outros nomes da pasta OneDrive são detectadas e avisadas, sem alteração automática no modo de adição.

## Requisitos

- Windows 11 com Microsoft Defender Antivírus e os cmdlets `Get-MpComputerStatus`, `Get-MpPreference`, `Add-MpPreference` e `Remove-MpPreference` disponíveis;
- Windows PowerShell 5.1 ou superior, executado como Administrador;
- sessão elevada com `$env:USERPROFILE` apontando para o perfil onde os arquivos do Sunbird estão instalados;
- permissão de alteração nas exclusões do Defender (sem bloqueio por GPO, Intune/MDM ou Proteção contra Violação).

## Uso

Abra o Windows PowerShell como Administrador, entre na pasta do script e execute:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\Add-SunbirdDefenderExclusions.ps1
```

Se a política de execução bloquear o arquivo, também é possível usar `powershell -ExecutionPolicy Bypass -File ".\Add-SunbirdDefenderExclusions.ps1"`. A política afetada por `Set-ExecutionPolicy -Scope Process` vale apenas para o processo atual.

## Segurança

O script não baixa nada, não desativa o Defender, não encerra processos e não concede permissões de pasta. Cada uma das 5 exclusões reduz a proteção do Defender, portanto use apenas enquanto o falso positivo não for corrigido e remova as exclusões assim que possível. Se o dispositivo for gerenciado, confirme com o administrador: GPO, Intune/MDM e Proteção contra Violação podem impedir a alteração ou restaurá-la na próxima sincronização. Para uma solução definitiva, envie o falso positivo à Microsoft pelos canais oficiais de envio de arquivos/Servicing criteria, informando os hashes dos arquivos e o link da issue.

## Reversão

Em uma sessão elevada, execute o mesmo script com `-Remove`:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\Add-SunbirdDefenderExclusions.ps1 -Remove
```

O modo `-Remove` remove as exclusões presentes dos 5 caminhos e também resíduos antigos de `Sunbird.lnk` em outros nomes de pasta do OneDrive (como `Escritorio`). Ao final, o script verifica novamente o estado das exclusões.

## Referências

- [Issue 318 do Sunbird — falso positivo no Microsoft Defender](https://github.com/sunbird-tools/sunbird/issues/318)
- [Microsoft Defender — critérios de serviço e envio de arquivos](https://www.microsoft.com/en-us/msrc/windows-security-servicing-criteria)

## Aviso

Este script é fornecido "como está", sem garantias. Exclusões de antivírus diminuem a proteção do sistema: leia o código, entenda o impacto e teste em um ambiente controlado antes de usar. O uso é de responsabilidade exclusiva de quem o executa. Consulte também o [`SECURITY.md`](../../SECURITY.md) do repositório.
