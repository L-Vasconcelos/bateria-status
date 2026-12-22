# Bateria na Bandeja

Mostra na barra de tarefas do Windows a bateria do teclado e do mouse Bluetooth, logo à esquerda da
seta `^` da bandeja.

![Tamanho real na barra](mockup-tamanho-real.png)

Cores: azul = mouse, lilás = teclado, verde = fone de ouvido, vermelho = 20% ou menos. Ao chegar a 20% aparece também um aviso
do Windows, uma vez por dispositivo.

| Ação | Resultado |
|---|---|
| Passar o mouse | Nome do dispositivo e porcentagem |
| Clique | Painel com todos os dispositivos, inclusive os desconectados |
| Botão direito | Atualizar agora · Sair |

A leitura é refeita a cada 2 minutos. Na barra só aparecem dispositivos conectados; no painel, os
pareados que estão desligados aparecem em cinza como "Desconectado". Só entram dispositivos que informam o nível de
bateria ao Windows (a maioria dos teclados e mouses Bluetooth informa; receptores USB proprietários,
como o Logi Bolt, geralmente não).

## Instalar

1. Baixe o `BateriaBandeja-Setup-x.y.z.exe` na aba
   [Releases](https://github.com/L-Vasconcelos/bateria-status/releases/latest) e execute.
   Não pede administrador: instala só para o seu usuário.
2. O Windows pode mostrar "O Windows protegeu o computador" (SmartScreen), porque o instalador não
   tem assinatura digital. Clique em **Mais informações → Executar assim mesmo**.
3. Deixe marcado "Iniciar junto com o Windows" e conclua. As baterias aparecem ao lado da bandeja.

Para abrir o painel a qualquer momento, procure **Bateria na Bandeja** no menu Iniciar.

Para desinstalar: Configurações → Aplicativos → Bateria na Bandeja.

Requisitos: Windows 10 (1809 ou mais novo) ou Windows 11. Foi feito e testado no Windows 11 com escala
de tela de 100%; em escalas maiores o desenho fica menor que os ícones da bandeja.

## Como funciona

É um script PowerShell (`bateria-bandeja.ps1`) que lê o nível de bateria que o próprio Windows
guarda para cada dispositivo Bluetooth e desenha uma janela transparente sobre a barra de tarefas.
Somente leitura: não instala driver, não precisa de internet e não muda nenhuma configuração.

O instalador copia os scripts para `%LOCALAPPDATA%\Programs\BateriaBandeja` e cria o atalho de
inicialização. O atalho roda o PowerShell com `-ExecutionPolicy Bypass`, que vale só para esse
processo; a política de execução do computador não é alterada. Em computadores da empresa, uma
política definida pela TI pode impedir o script de abrir.

Para ver as porcentagens no terminal: `powershell -File bateria.ps1`.

## Desenvolvimento

- `bateria-bandeja.ps1`: o indicador. `-Teste` lê uma vez, mostra o resultado e sai;
  `-Teste -PastaTeste <pasta>` salva também uma imagem ampliada da barra.
- `instalar.ps1`: instalação manual a partir desta pasta, sem o instalador (veja `LEIA-ME.txt`).
- `installer/BateriaBandeja.iss`: instalador ([Inno Setup 6](https://jrsoftware.org/isinfo.php)).

Gerar uma versão:

```powershell
powershell -File scripts/release.ps1 -Version 0.2.0            # só gera dist\BateriaBandeja-Setup-0.2.0.exe
powershell -File scripts/release.ps1 -Version 0.2.0 -Publish   # gera e publica na aba Releases
```
